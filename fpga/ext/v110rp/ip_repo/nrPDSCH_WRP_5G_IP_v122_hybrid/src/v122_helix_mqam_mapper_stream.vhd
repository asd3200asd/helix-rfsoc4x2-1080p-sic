-- Timing-safe, fixed-I+jQ HELIX mapper for the v122 RFSoC4x2 port.
--
-- Target/tool:
--   RFSoC4x2 xczu48dr-ffvg1517-2-e, Vivado 2024.1.x, 245.76 MHz.
-- Execute the direct Golden gate with:
--   powershell -ExecutionPolicy Bypass -File scripts/run_v121_tx02_mapper_all_profile_xsim.ps1
-- Expected:
--   18/18 official profiles plus the N_RE75 zero-wire-pad case are exact.
-- Next:
--   Run scripts/run_v121_tx02_mapper_ooc.tcl, package the isolated hybrid IP,
--   then run full implementation and active-BD no-RF gates.
--
-- The input contract is codedTrBlocks bit k in TDATA(k mod 64), LSB first.
-- The output contract is {Q1,I1,Q0,I0}, signed16, fixed I+jQ.  No I/Q swap,
-- conjugation, alignment, or latency search exists.
--
-- v121 removed the v120 68-level cfg_left-to-packet_left.CE path by:
--   * capturing packet configuration in a dedicated register process;
--   * calculating and validating the coded-bit inventory in separate stages;
--   * extracting symbols before a dedicated mapping stage; and
--   * retaining a one-entry AXIS output skid register for backpressure.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- v122 preserves that pipeline and fixes the active-BD physical word contract:
--   bits 15:0  = I0, bits 31:16 = I1,
--   bits 47:32 = Q0, bits 63:48 = Q1.
-- This is the contract consumed by the existing HELIX Split-7.2 sideband
-- adapter and the RX I/Q broadcaster.  It is a packing-boundary correction,
-- not an I/Q swap, conjugation, alignment, or latency search.

entity v122_helix_mqam_mapper is
    generic (
        MAX_INPUT_WORDS : positive := 4096
    );
    port (
        clk             : in  std_logic;
        resetn          : in  std_logic;
        cfg_qm          : in  std_logic_vector(3 downto 0);
        cfg_words       : in  std_logic_vector(11 downto 0);
        cfg_left_bits   : in  std_logic_vector(5 downto 0);
        s_tvalid        : in  std_logic;
        s_tready        : out std_logic;
        s_tdata         : in  std_logic_vector(63 downto 0);
        s_tkeep         : in  std_logic_vector(7 downto 0);
        s_tstrb         : in  std_logic_vector(7 downto 0);
        s_tlast         : in  std_logic;
        m_tvalid        : out std_logic;
        m_tready        : in  std_logic;
        m_tdata         : out std_logic_vector(63 downto 0);
        m_tkeep         : out std_logic_vector(7 downto 0);
        m_tstrb         : out std_logic_vector(7 downto 0);
        m_tlast         : out std_logic;
        packet_active   : out std_logic;
        protocol_error  : out std_logic
    );
end entity;

architecture rtl of v122_helix_mqam_mapper is
    constant MAX_GOLD_WORDS : positive := 2734;
    constant MAX_CODED_BITS : positive := MAX_GOLD_WORDS * 64;
    constant COUNT_WIDTH     : positive := 18;

    type state_t is (
        st_IDLE,
        st_CFG_TOTAL,
        st_CFG_VALIDATE,
        st_INPUT,
        st_ROM_WAIT,
        st_PAD_WAIT,
        st_PREPARE,
        st_MAP,
        st_ERROR
    );

    signal state               : state_t := st_IDLE;
    signal cfg_capture_en      : std_logic;
    signal packet_qm           : unsigned(3 downto 0) := (others => '0');
    signal packet_qm_onehot    : std_logic_vector(3 downto 0) := (others => '0');
    signal packet_words        : unsigned(11 downto 0) := (others => '0');
    signal packet_left         : unsigned(5 downto 0) := (others => '0');
    signal total_bits_pending  : unsigned(COUNT_WIDTH - 1 downto 0) := (others => '0');
    signal semantic_index      : unsigned(11 downto 0) := (others => '0');
    signal pending_data        : std_logic_vector(63 downto 0) := (others => '0');
    signal read_address        : std_logic_vector(11 downto 0) := (others => '0');
    signal scrambler_read_data : std_logic_vector(63 downto 0) := (others => '0');
    signal reservoir           : std_logic_vector(127 downto 0) := (others => '0');
    signal reservoir_count     : unsigned(7 downto 0) := (others => '0');
    signal bits_remaining      : unsigned(COUNT_WIDTH - 1 downto 0) := (others => '0');
    signal pad_expected        : std_logic := '0';

    signal map_symbol0_bits    : std_logic_vector(7 downto 0) := (others => '0');
    signal map_symbol1_bits    : std_logic_vector(7 downto 0) := (others => '0');
    signal map_one_symbol      : std_logic := '0';
    signal map_consume_bits    : unsigned(4 downto 0) := (others => '0');
    signal map_last            : std_logic := '0';

    signal output_valid        : std_logic := '0';
    signal output_data         : std_logic_vector(63 downto 0) := (others => '0');
    signal output_last         : std_logic := '0';
    signal protocol_error_r    : std_logic := '0';
    signal s_tready_r          : std_logic := '0';

    function qm_onehot(qm_value : std_logic_vector(3 downto 0))
        return std_logic_vector is
    begin
        case qm_value is
            when "0010" => return "0001";
            when "0100" => return "0010";
            when "0110" => return "0100";
            when "1000" => return "1000";
            when others => return "0000";
        end case;
    end function;

    function total_is_divisible(
        total_value : unsigned;
        qm_select   : std_logic_vector(3 downto 0)
    ) return boolean is
    begin
        case qm_select is
            when "0001" =>
                return total_value(0) = '0';
            when "0010" =>
                return total_value(1 downto 0) = "00";
            when "0100" =>
                return to_integer(total_value) mod 6 = 0;
            when "1000" =>
                return total_value(2 downto 0) = "000";
            when others =>
                return false;
        end case;
    end function;

    function signed_level(sign_bit : std_logic; magnitude : integer) return signed is
    begin
        if sign_bit = '0' then
            return to_signed(magnitude, 16);
        end if;
        return to_signed(-magnitude, 16);
    end function;

    function map_component(
        sign_bit : std_logic;
        bit_2    : std_logic;
        bit_4    : std_logic;
        bit_6    : std_logic;
        qm_value : integer
    ) return signed is
        variable selector  : std_logic_vector(2 downto 0);
        variable magnitude : integer range 0 to 18848 := 0;
    begin
        selector := bit_2 & bit_4 & bit_6;
        case qm_value is
            when 2 =>
                magnitude := 11586;
            when 4 =>
                if bit_2 = '0' then magnitude := 5182;
                else magnitude := 15544;
                end if;
            when 6 =>
                case selector(2 downto 1) is
                    when "00" => magnitude := 7584;
                    when "01" => magnitude := 2528;
                    when "10" => magnitude := 12640;
                    when others => magnitude := 17696;
                end case;
            when 8 =>
                case selector is
                    when "000" => magnitude := 6282;
                    when "001" => magnitude := 8796;
                    when "010" => magnitude := 3770;
                    when "011" => magnitude := 1256;
                    when "100" => magnitude := 13822;
                    when "101" => magnitude := 11310;
                    when "110" => magnitude := 16336;
                    when others => magnitude := 18848;
                end case;
            when others =>
                magnitude := 0;
        end case;
        return signed_level(sign_bit, magnitude);
    end function;
begin
    scrambler_rom_u : entity work.v120_pdsch_scrambler_rom
        port map (clk => clk, addr => read_address, data => scrambler_read_data);

    read_address <= std_logic_vector(semantic_index);
    cfg_capture_en <= '1' when state = st_IDLE and s_tvalid = '1' else '0';
    s_tready_r <= '1' when (state = st_INPUT or state = st_PAD_WAIT) and
        protocol_error_r = '0' else '0';
    s_tready <= s_tready_r;
    m_tvalid <= output_valid;
    m_tdata <= output_data;
    m_tkeep <= (others => '1');
    m_tstrb <= (others => '0');
    m_tlast <= output_last;
    packet_active <= '0' when state = st_IDLE else '1';
    protocol_error <= protocol_error_r;

    -- Packet configuration is written in exactly one simple place.  Keeping
    -- these registers outside the FSM prevents Vivado from constructing the
    -- v120 68-level priority/enable chain back into packet_left.CE.
    packet_config_registers : process(clk)
    begin
        if rising_edge(clk) then
            if resetn = '0' then
                packet_qm <= (others => '0');
                packet_qm_onehot <= (others => '0');
                packet_words <= (others => '0');
                packet_left <= (others => '0');
            elsif cfg_capture_en = '1' then
                packet_qm <= unsigned(cfg_qm);
                packet_qm_onehot <= qm_onehot(cfg_qm);
                packet_words <= unsigned(cfg_words);
                packet_left <= unsigned(cfg_left_bits);
            end if;
        end if;
    end process;

    -- A separate registered arithmetic stage removes cfg/profile decoding
    -- from the packet input and mapping handshakes.
    total_bits_stage : process(clk)
        variable words_extended : unsigned(COUNT_WIDTH - 1 downto 0);
    begin
        if rising_edge(clk) then
            if resetn = '0' then
                total_bits_pending <= (others => '0');
            elsif state = st_CFG_TOTAL then
                words_extended := resize(packet_words, COUNT_WIDTH);
                if packet_words = 0 then
                    total_bits_pending <= (others => '0');
                elsif packet_left = 0 then
                    total_bits_pending <= shift_left(words_extended, 6);
                else
                    total_bits_pending <= shift_left(words_extended, 6) -
                        to_unsigned(64, COUNT_WIDTH) + resize(packet_left, COUNT_WIDTH);
                end if;
            end if;
        end if;
    end process;

    mapper_fsm : process(clk)
        variable qm_now          : integer range 0 to 15;
        variable total_now       : integer range 0 to (2 ** COUNT_WIDTH) - 1;
        variable load_bits       : integer range 0 to 64;
        variable count_now       : integer range 0 to 255;
        variable consume_symbols : integer range 0 to 2;
        variable consume_bits    : integer range 0 to 16;
        variable scrambled_word  : std_logic_vector(63 downto 0);
        variable next_reservoir  : std_logic_vector(127 downto 0);
        variable i0, q0, i1, q1 : signed(15 downto 0);
    begin
        if rising_edge(clk) then
            if resetn = '0' then
                state <= st_IDLE;
                semantic_index <= (others => '0');
                pending_data <= (others => '0');
                reservoir <= (others => '0');
                reservoir_count <= (others => '0');
                bits_remaining <= (others => '0');
                pad_expected <= '0';
                map_symbol0_bits <= (others => '0');
                map_symbol1_bits <= (others => '0');
                map_one_symbol <= '0';
                map_consume_bits <= (others => '0');
                map_last <= '0';
                output_valid <= '0';
                output_data <= (others => '0');
                output_last <= '0';
                protocol_error_r <= '0';
            elsif output_valid = '1' then
                -- One-entry AXIS skid register: output and all sidebands stay
                -- stable until the downstream transfer is accepted.
                if m_tready = '1' then
                    output_valid <= '0';
                    if output_last = '1' then
                        state <= st_IDLE;
                        semantic_index <= (others => '0');
                        reservoir <= (others => '0');
                        reservoir_count <= (others => '0');
                        bits_remaining <= (others => '0');
                        pad_expected <= '0';
                        map_last <= '0';
                        output_last <= '0';
                    else
                        consume_bits := to_integer(map_consume_bits);
                        case consume_bits is
                            when 4  => reservoir <= x"0" & reservoir(127 downto 4);
                            when 8  => reservoir <= x"00" & reservoir(127 downto 8);
                            when 12 => reservoir <= x"000" & reservoir(127 downto 12);
                            when 16 => reservoir <= x"0000" & reservoir(127 downto 16);
                            when others =>
                                protocol_error_r <= '1';
                                state <= st_ERROR;
                        end case;
                        if consume_bits = 4 or consume_bits = 8 or
                           consume_bits = 12 or consume_bits = 16 then
                            reservoir_count <= reservoir_count -
                                to_unsigned(consume_bits, reservoir_count'length);
                            bits_remaining <= bits_remaining -
                                to_unsigned(consume_bits, bits_remaining'length);
                            state <= st_PREPARE;
                        end if;
                    end if;
                end if;
            else
                case state is
                    when st_IDLE =>
                        -- Do not assert TREADY yet.  AXIS requires the source
                        -- to hold its first beat while the registered config
                        -- pipeline advances.
                        if s_tvalid = '1' then
                            state <= st_CFG_TOTAL;
                        end if;

                    when st_CFG_TOTAL =>
                        state <= st_CFG_VALIDATE;

                    when st_CFG_VALIDATE =>
                        total_now := to_integer(total_bits_pending);
                        if packet_qm_onehot = "0000" or packet_words = 0 or
                           to_integer(packet_words) > MAX_GOLD_WORDS or
                           total_now <= 0 or total_now > MAX_CODED_BITS or
                           not total_is_divisible(total_bits_pending, packet_qm_onehot) then
                            protocol_error_r <= '1';
                            state <= st_ERROR;
                        else
                            bits_remaining <= total_bits_pending;
                            semantic_index <= (others => '0');
                            reservoir <= (others => '0');
                            reservoir_count <= (others => '0');
                            pad_expected <= '0';
                            state <= st_INPUT;
                        end if;

                    when st_INPUT =>
                        if s_tvalid = '1' and s_tready_r = '1' then
                            if semantic_index >= packet_words or
                               (semantic_index < packet_words - 1 and s_tlast = '1') then
                                protocol_error_r <= '1';
                                state <= st_ERROR;
                            else
                                pending_data <= s_tdata;
                                semantic_index <= semantic_index + 1;
                                if semantic_index = packet_words - 1 and s_tlast = '0' then
                                    pad_expected <= '1';
                                else
                                    pad_expected <= '0';
                                end if;
                                state <= st_ROM_WAIT;
                            end if;
                        end if;

                    when st_ROM_WAIT =>
                        scrambled_word := pending_data xor scrambler_read_data;
                        if semantic_index = packet_words and packet_left /= 0 then
                            load_bits := to_integer(packet_left);
                        else
                            load_bits := 64;
                        end if;
                        count_now := to_integer(reservoir_count);
                        next_reservoir := reservoir;
                        if count_now = 0 then
                            next_reservoir := (others => '0');
                            next_reservoir(63 downto 0) := scrambled_word;
                        elsif packet_qm_onehot = "0100" and count_now = 4 then
                            next_reservoir(127 downto 68) := (others => '0');
                            next_reservoir(67 downto 4) := scrambled_word;
                        elsif packet_qm_onehot = "0100" and count_now = 8 then
                            next_reservoir(127 downto 72) := (others => '0');
                            next_reservoir(71 downto 8) := scrambled_word;
                        else
                            protocol_error_r <= '1';
                            state <= st_ERROR;
                        end if;
                        if count_now = 0 or
                           (packet_qm_onehot = "0100" and
                            (count_now = 4 or count_now = 8)) then
                            reservoir <= next_reservoir;
                            reservoir_count <= reservoir_count +
                                to_unsigned(load_bits, reservoir_count'length);
                            if semantic_index = packet_words and pad_expected = '1' then
                                state <= st_PAD_WAIT;
                            else
                                state <= st_PREPARE;
                            end if;
                        end if;

                    when st_PAD_WAIT =>
                        if s_tvalid = '1' and s_tready_r = '1' then
                            if s_tdata = x"0000000000000000" and s_tlast = '1' then
                                pad_expected <= '0';
                                state <= st_PREPARE;
                            else
                                protocol_error_r <= '1';
                                state <= st_ERROR;
                            end if;
                        end if;

                    when st_PREPARE =>
                        qm_now := to_integer(packet_qm);
                        total_now := to_integer(bits_remaining);
                        if total_now <= 0 or packet_qm_onehot = "0000" then
                            protocol_error_r <= '1';
                            state <= st_ERROR;
                        else
                            if total_now = qm_now then consume_symbols := 1;
                            else consume_symbols := 2;
                            end if;
                            consume_bits := consume_symbols * qm_now;
                            if to_integer(reservoir_count) < consume_bits then
                                if semantic_index < packet_words then
                                    state <= st_INPUT;
                                else
                                    protocol_error_r <= '1';
                                    state <= st_ERROR;
                                end if;
                            else
                                map_symbol0_bits <= (others => '0');
                                map_symbol1_bits <= (others => '0');
                                case packet_qm_onehot is
                                    when "0001" =>
                                        map_symbol0_bits(1 downto 0) <= reservoir(1 downto 0);
                                        map_symbol1_bits(1 downto 0) <= reservoir(3 downto 2);
                                    when "0010" =>
                                        map_symbol0_bits(3 downto 0) <= reservoir(3 downto 0);
                                        map_symbol1_bits(3 downto 0) <= reservoir(7 downto 4);
                                    when "0100" =>
                                        map_symbol0_bits(5 downto 0) <= reservoir(5 downto 0);
                                        map_symbol1_bits(5 downto 0) <= reservoir(11 downto 6);
                                    when "1000" =>
                                        map_symbol0_bits <= reservoir(7 downto 0);
                                        map_symbol1_bits <= reservoir(15 downto 8);
                                    when others =>
                                        protocol_error_r <= '1';
                                        state <= st_ERROR;
                                end case;
                                if packet_qm_onehot /= "0000" then
                                    if consume_symbols = 1 then map_one_symbol <= '1';
                                    else map_one_symbol <= '0';
                                    end if;
                                    map_consume_bits <= to_unsigned(consume_bits,
                                        map_consume_bits'length);
                                    if total_now <= 2 * qm_now then map_last <= '1';
                                    else map_last <= '0';
                                    end if;
                                    state <= st_MAP;
                                end if;
                            end if;
                        end if;

                    when st_MAP =>
                        -- The numerical mapper is isolated behind registered
                        -- symbol bits.  Only the stable one-hot Qm selection
                        -- and at most one constellation lookup feed this stage.
                        qm_now := to_integer(packet_qm);
                        i0 := map_component(map_symbol0_bits(0), map_symbol0_bits(2),
                            map_symbol0_bits(4), map_symbol0_bits(6), qm_now);
                        q0 := map_component(map_symbol0_bits(1), map_symbol0_bits(3),
                            map_symbol0_bits(5), map_symbol0_bits(7), qm_now);
                        if map_one_symbol = '0' then
                            i1 := map_component(map_symbol1_bits(0), map_symbol1_bits(2),
                                map_symbol1_bits(4), map_symbol1_bits(6), qm_now);
                            q1 := map_component(map_symbol1_bits(1), map_symbol1_bits(3),
                                map_symbol1_bits(5), map_symbol1_bits(7), qm_now);
                        else
                            i1 := (others => '0');
                            q1 := (others => '0');
                        end if;
                        output_data <= std_logic_vector(q1) & std_logic_vector(q0) &
                            std_logic_vector(i1) & std_logic_vector(i0);
                        output_last <= map_last;
                        output_valid <= '1';

                    when st_ERROR =>
                        state <= st_ERROR;

                    when others =>
                        protocol_error_r <= '1';
                        state <= st_ERROR;
                end case;
            end if;
        end if;
    end process;
end architecture;
