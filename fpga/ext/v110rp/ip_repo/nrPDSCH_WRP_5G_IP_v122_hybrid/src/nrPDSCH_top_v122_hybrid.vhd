-- v122 timing-safe HELIX-compatible hybrid nrPDSCH wrapper.
--
-- Qm=2 uses the original HLS nrPDSCH_0 and the previously proven exact
-- three-beat internal drain below.  Qm=4/6/8 uses the fixed-I+jQ streaming
-- mapper.  AXI-Lite is still terminated by the original HLS IP; this wrapper
-- only snoops accepted writes to 0x10/0x18/0x20.  No transform search exists.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity helix_axis_internal_drain is
    generic (DATA_WIDTH : positive := 64; DRAIN_BEATS : positive := 3);
    port (
        aclk        : in  std_logic;
        aresetn     : in  std_logic;
        s_tvalid    : in  std_logic;
        s_tready    : out std_logic;
        s_tdata     : in  std_logic_vector(DATA_WIDTH - 1 downto 0);
        s_tlast     : in  std_logic;
        m_tvalid    : out std_logic;
        m_tready    : in  std_logic;
        m_tdata     : out std_logic_vector(DATA_WIDTH - 1 downto 0);
        m_tlast     : out std_logic;
        m_tfirst    : out std_logic;
        output_done : in  std_logic;
        packet_busy : out std_logic
    );
end entity;

architecture rtl of helix_axis_internal_drain is
    type state_type is (st_WAIT, st_FORWARD, st_DRAIN, st_OUTPUT_WAIT);
    signal state       : state_type := st_WAIT;
    signal drain_count : integer range 0 to DRAIN_BEATS - 1 := 0;
begin
    s_tready <= m_tready when state = st_WAIT or state = st_FORWARD else '0';
    m_tvalid <= '1' when state = st_DRAIN else
                s_tvalid when state = st_WAIT or state = st_FORWARD else '0';
    m_tdata <= (others => '0') when state = st_DRAIN else s_tdata;
    m_tlast <= '1' when state = st_DRAIN and drain_count = DRAIN_BEATS - 1 else '0';
    m_tfirst <= '1' when state = st_WAIT else '0';
    packet_busy <= '0' when state = st_WAIT else '1';

    process(aclk)
    begin
        if rising_edge(aclk) then
            if aresetn = '0' then
                state <= st_WAIT;
                drain_count <= 0;
            else
                case state is
                    when st_WAIT =>
                        if s_tvalid = '1' and m_tready = '1' then
                            if s_tlast = '1' then
                                state <= st_DRAIN;
                                drain_count <= 0;
                            else
                                state <= st_FORWARD;
                            end if;
                        end if;
                    when st_FORWARD =>
                        if s_tvalid = '1' and m_tready = '1' and s_tlast = '1' then
                            state <= st_DRAIN;
                            drain_count <= 0;
                        end if;
                    when st_DRAIN =>
                        if m_tready = '1' then
                            if drain_count = DRAIN_BEATS - 1 then
                                state <= st_OUTPUT_WAIT;
                                drain_count <= 0;
                            else
                                drain_count <= drain_count + 1;
                            end if;
                        end if;
                    when st_OUTPUT_WAIT =>
                        if output_done = '1' then state <= st_WAIT; end if;
                    when others =>
                        state <= st_WAIT;
                        drain_count <= 0;
                end case;
            end if;
        end if;
    end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity nrPDSCH_top is
    port (
        s_axi_BUS_A_AWADDR  : in  std_logic_vector(5 downto 0);
        s_axi_BUS_A_AWVALID : in  std_logic;
        s_axi_BUS_A_AWREADY : out std_logic;
        s_axi_BUS_A_WDATA   : in  std_logic_vector(31 downto 0);
        s_axi_BUS_A_WSTRB   : in  std_logic_vector(3 downto 0);
        s_axi_BUS_A_WVALID  : in  std_logic;
        s_axi_BUS_A_WREADY  : out std_logic;
        s_axi_BUS_A_BRESP   : out std_logic_vector(1 downto 0);
        s_axi_BUS_A_BVALID  : out std_logic;
        s_axi_BUS_A_BREADY  : in  std_logic;
        s_axi_BUS_A_ARADDR  : in  std_logic_vector(5 downto 0);
        s_axi_BUS_A_ARVALID : in  std_logic;
        s_axi_BUS_A_ARREADY : out std_logic;
        s_axi_BUS_A_RDATA   : out std_logic_vector(31 downto 0);
        s_axi_BUS_A_RRESP   : out std_logic_vector(1 downto 0);
        s_axi_BUS_A_RVALID  : out std_logic;
        s_axi_BUS_A_RREADY  : in  std_logic;
        ap_clk              : in  std_logic;
        ap_rst_n            : in  std_logic;
        triggerOut          : out std_logic;
        busyOut             : out std_logic;
        bitsIn_TVALID       : in  std_logic;
        bitsIn_TREADY       : out std_logic;
        bitsIn_TDATA        : in  std_logic_vector(63 downto 0);
        bitsIn_TKEEP        : in  std_logic_vector(7 downto 0);
        bitsIn_TSTRB        : in  std_logic_vector(7 downto 0);
        bitsIn_TLAST        : in  std_logic_vector(0 downto 0);
        symbolsOut_TVALID   : out std_logic;
        symbolsOut_TREADY   : in  std_logic;
        symbolsOut_TDATA    : out std_logic_vector(63 downto 0);
        symbolsOut_TKEEP    : out std_logic_vector(7 downto 0);
        symbolsOut_TSTRB    : out std_logic_vector(7 downto 0);
        symbolsOut_TLAST    : out std_logic_vector(0 downto 0)
    );
end entity;

architecture behavioral of nrPDSCH_top is
    component nrPDSCH_0 is
        port (
            s_axi_BUS_A_AWADDR  : in  std_logic_vector(5 downto 0);
            s_axi_BUS_A_AWVALID : in  std_logic;
            s_axi_BUS_A_AWREADY : out std_logic;
            s_axi_BUS_A_WDATA   : in  std_logic_vector(31 downto 0);
            s_axi_BUS_A_WSTRB   : in  std_logic_vector(3 downto 0);
            s_axi_BUS_A_WVALID  : in  std_logic;
            s_axi_BUS_A_WREADY  : out std_logic;
            s_axi_BUS_A_BRESP   : out std_logic_vector(1 downto 0);
            s_axi_BUS_A_BVALID  : out std_logic;
            s_axi_BUS_A_BREADY  : in  std_logic;
            s_axi_BUS_A_ARADDR  : in  std_logic_vector(5 downto 0);
            s_axi_BUS_A_ARVALID : in  std_logic;
            s_axi_BUS_A_ARREADY : out std_logic;
            s_axi_BUS_A_RDATA   : out std_logic_vector(31 downto 0);
            s_axi_BUS_A_RRESP   : out std_logic_vector(1 downto 0);
            s_axi_BUS_A_RVALID  : out std_logic;
            s_axi_BUS_A_RREADY  : in  std_logic;
            ap_clk              : in  std_logic;
            ap_rst_n            : in  std_logic;
            bitsIn_TVALID       : in  std_logic;
            bitsIn_TREADY       : out std_logic;
            bitsIn_TDATA        : in  std_logic_vector(71 downto 0);
            bitsIn_TKEEP        : in  std_logic_vector(8 downto 0);
            bitsIn_TSTRB        : in  std_logic_vector(8 downto 0);
            bitsIn_TLAST        : in  std_logic_vector(0 downto 0);
            symbolsOut_TVALID   : out std_logic;
            symbolsOut_TREADY   : in  std_logic;
            symbolsOut_TDATA    : out std_logic_vector(71 downto 0);
            symbolsOut_TKEEP    : out std_logic_vector(8 downto 0);
            symbolsOut_TSTRB    : out std_logic_vector(8 downto 0);
            symbolsOut_TLAST    : out std_logic_vector(0 downto 0)
        );
    end component;

    signal hls_awready, hls_wready, hls_bvalid : std_logic;
    signal hls_arready, hls_rvalid : std_logic;
    signal hls_bresp, hls_rresp : std_logic_vector(1 downto 0);
    signal hls_rdata : std_logic_vector(31 downto 0);
    signal hls_input_valid, hls_input_ready, hls_input_last : std_logic;
    signal hls_input_data : std_logic_vector(63 downto 0);
    signal hls_trigger_first, hls_trigger_unused : std_logic;
    signal hls_packet_busy : std_logic;
    signal hls_output_valid, hls_output_ready, hls_output_last : std_logic;
    signal hls_output_data : std_logic_vector(63 downto 0);
    signal hls_output_keep, hls_output_strb : std_logic_vector(8 downto 0);
    signal hls_output_dummy : std_logic_vector(6 downto 0);

    signal cfg_qm : std_logic_vector(3 downto 0) := (others => '0');
    signal cfg_words : std_logic_vector(11 downto 0) := (others => '0');
    signal cfg_left : std_logic_vector(5 downto 0) := (others => '0');
    signal aw_pending, w_pending : std_logic := '0';
    signal held_awaddr : std_logic_vector(5 downto 0) := (others => '0');
    signal held_wdata : std_logic_vector(31 downto 0) := (others => '0');
    signal held_wstrb : std_logic_vector(3 downto 0) := (others => '0');

    signal high_input_valid, high_input_ready : std_logic;
    signal high_output_valid, high_output_ready, high_output_last : std_logic;
    signal high_output_data : std_logic_vector(63 downto 0);
    signal high_output_keep, high_output_strb : std_logic_vector(7 downto 0);
    signal high_packet_active, high_protocol_error : std_logic;
    signal route_active, route_qpsk : std_logic := '0';
    signal select_qpsk, config_qpsk, config_high : std_logic;
    signal external_ready : std_logic;
begin
    s_axi_BUS_A_AWREADY <= hls_awready;
    s_axi_BUS_A_WREADY <= hls_wready;
    s_axi_BUS_A_BRESP <= hls_bresp;
    s_axi_BUS_A_BVALID <= hls_bvalid;
    s_axi_BUS_A_ARREADY <= hls_arready;
    s_axi_BUS_A_RDATA <= hls_rdata;
    s_axi_BUS_A_RRESP <= hls_rresp;
    s_axi_BUS_A_RVALID <= hls_rvalid;

    hls_u : nrPDSCH_0
        port map (
            s_axi_BUS_A_AWADDR => s_axi_BUS_A_AWADDR,
            s_axi_BUS_A_AWVALID => s_axi_BUS_A_AWVALID,
            s_axi_BUS_A_AWREADY => hls_awready,
            s_axi_BUS_A_WDATA => s_axi_BUS_A_WDATA,
            s_axi_BUS_A_WSTRB => s_axi_BUS_A_WSTRB,
            s_axi_BUS_A_WVALID => s_axi_BUS_A_WVALID,
            s_axi_BUS_A_WREADY => hls_wready,
            s_axi_BUS_A_BRESP => hls_bresp,
            s_axi_BUS_A_BVALID => hls_bvalid,
            s_axi_BUS_A_BREADY => s_axi_BUS_A_BREADY,
            s_axi_BUS_A_ARADDR => s_axi_BUS_A_ARADDR,
            s_axi_BUS_A_ARVALID => s_axi_BUS_A_ARVALID,
            s_axi_BUS_A_ARREADY => hls_arready,
            s_axi_BUS_A_RDATA => hls_rdata,
            s_axi_BUS_A_RRESP => hls_rresp,
            s_axi_BUS_A_RVALID => hls_rvalid,
            s_axi_BUS_A_RREADY => s_axi_BUS_A_RREADY,
            ap_clk => ap_clk,
            ap_rst_n => ap_rst_n,
            bitsIn_TVALID => hls_input_valid,
            bitsIn_TREADY => hls_input_ready,
            bitsIn_TDATA(63 downto 0) => hls_input_data,
            bitsIn_TDATA(64) => hls_trigger_first,
            bitsIn_TDATA(71 downto 65) => (others => '0'),
            bitsIn_TKEEP => (others => '1'),
            bitsIn_TSTRB => (others => '1'),
            bitsIn_TLAST(0) => hls_input_last,
            symbolsOut_TVALID => hls_output_valid,
            symbolsOut_TREADY => hls_output_ready,
            symbolsOut_TDATA(63 downto 0) => hls_output_data,
            symbolsOut_TDATA(64) => hls_trigger_unused,
            symbolsOut_TDATA(71 downto 65) => hls_output_dummy,
            symbolsOut_TKEEP => hls_output_keep,
            symbolsOut_TSTRB => hls_output_strb,
            symbolsOut_TLAST(0) => hls_output_last
        );

    qpsk_drain_u : entity work.helix_axis_internal_drain
        generic map (DATA_WIDTH => 64, DRAIN_BEATS => 3)
        port map (
            aclk => ap_clk,
            aresetn => ap_rst_n,
            s_tvalid => bitsIn_TVALID when select_qpsk = '1' else '0',
            s_tready => open,
            s_tdata => bitsIn_TDATA,
            s_tlast => bitsIn_TLAST(0),
            m_tvalid => hls_input_valid,
            m_tready => hls_input_ready,
            m_tdata => hls_input_data,
            m_tlast => hls_input_last,
            m_tfirst => hls_trigger_first,
            output_done => hls_output_last and hls_output_valid,
            packet_busy => hls_packet_busy
        );

    high_u : entity work.v122_helix_mqam_mapper
        port map (
            clk => ap_clk,
            resetn => ap_rst_n,
            cfg_qm => cfg_qm,
            cfg_words => cfg_words,
            cfg_left_bits => cfg_left,
            s_tvalid => high_input_valid,
            s_tready => high_input_ready,
            s_tdata => bitsIn_TDATA,
            s_tkeep => bitsIn_TKEEP,
            s_tstrb => bitsIn_TSTRB,
            s_tlast => bitsIn_TLAST(0),
            m_tvalid => high_output_valid,
            m_tready => high_output_ready,
            m_tdata => high_output_data,
            m_tkeep => high_output_keep,
            m_tstrb => high_output_strb,
            m_tlast => high_output_last,
            packet_active => high_packet_active,
            protocol_error => high_protocol_error
        );

    config_qpsk <= '1' when cfg_qm = x"2" else '0';
    config_high <= '1' when (cfg_qm = x"4" or cfg_qm = x"6" or cfg_qm = x"8") and
        unsigned(cfg_words) > 0 and unsigned(cfg_words) <= 2734 else '0';
    select_qpsk <= route_qpsk when route_active = '1' else config_qpsk;
    external_ready <= hls_input_ready when select_qpsk = '1' else
        high_input_ready when config_high = '1' else '0';
    bitsIn_TREADY <= external_ready;
    high_input_valid <= bitsIn_TVALID when select_qpsk = '0' and config_high = '1' else '0';
    hls_output_ready <= symbolsOut_TREADY when select_qpsk = '1' else '0';
    high_output_ready <= symbolsOut_TREADY when select_qpsk = '0' else '0';

    symbolsOut_TVALID <= hls_output_valid when select_qpsk = '1' else high_output_valid;
    symbolsOut_TDATA <= hls_output_data when select_qpsk = '1' else high_output_data;
    symbolsOut_TKEEP <= hls_output_keep(7 downto 0) when select_qpsk = '1' else high_output_keep;
    symbolsOut_TSTRB <= hls_output_strb(7 downto 0) when select_qpsk = '1' else high_output_strb;
    symbolsOut_TLAST(0) <= hls_output_last when select_qpsk = '1' else high_output_last;
    busyOut <= (hls_output_last and hls_output_valid) when select_qpsk = '1' else
        (high_output_last and high_output_valid);
    triggerOut <= (hls_output_last and hls_output_valid and symbolsOut_TREADY)
        when select_qpsk = '1' else
        (high_output_last and high_output_valid and symbolsOut_TREADY);

    route_lock : process(ap_clk)
    begin
        if rising_edge(ap_clk) then
            if ap_rst_n = '0' then
                route_active <= '0';
                route_qpsk <= '0';
            else
                if route_active = '0' and bitsIn_TVALID = '1' and external_ready = '1' then
                    route_active <= '1';
                    route_qpsk <= config_qpsk;
                elsif route_active = '1' then
                    if (route_qpsk = '1' and hls_output_valid = '1' and
                        hls_output_last = '1' and symbolsOut_TREADY = '1') or
                       (route_qpsk = '0' and high_output_valid = '1' and
                        high_output_last = '1' and symbolsOut_TREADY = '1') then
                        route_active <= '0';
                    end if;
                end if;
            end if;
        end if;
    end process;

    axil_write_snoop : process(ap_clk)
        variable next_aw_pending, next_w_pending : std_logic;
        variable next_awaddr : std_logic_vector(5 downto 0);
        variable next_wdata : std_logic_vector(31 downto 0);
        variable next_wstrb : std_logic_vector(3 downto 0);
        variable next_words : std_logic_vector(11 downto 0);
    begin
        if rising_edge(ap_clk) then
            if ap_rst_n = '0' then
                cfg_qm <= (others => '0');
                cfg_words <= (others => '0');
                cfg_left <= (others => '0');
                aw_pending <= '0';
                w_pending <= '0';
                held_awaddr <= (others => '0');
                held_wdata <= (others => '0');
                held_wstrb <= (others => '0');
            else
                next_aw_pending := aw_pending;
                next_w_pending := w_pending;
                next_awaddr := held_awaddr;
                next_wdata := held_wdata;
                next_wstrb := held_wstrb;
                if s_axi_BUS_A_AWVALID = '1' and hls_awready = '1' then
                    next_aw_pending := '1';
                    next_awaddr := s_axi_BUS_A_AWADDR;
                end if;
                if s_axi_BUS_A_WVALID = '1' and hls_wready = '1' then
                    next_w_pending := '1';
                    next_wdata := s_axi_BUS_A_WDATA;
                    next_wstrb := s_axi_BUS_A_WSTRB;
                end if;
                if next_aw_pending = '1' and next_w_pending = '1' then
                    case next_awaddr is
                        when "010000" =>
                            if next_wstrb(0) = '1' then cfg_qm <= next_wdata(3 downto 0); end if;
                        when "011000" =>
                            next_words := cfg_words;
                            if next_wstrb(0) = '1' then next_words(7 downto 0) := next_wdata(7 downto 0); end if;
                            if next_wstrb(1) = '1' then next_words(11 downto 8) := next_wdata(11 downto 8); end if;
                            cfg_words <= next_words;
                        when "100000" =>
                            if next_wstrb(0) = '1' then cfg_left <= next_wdata(5 downto 0); end if;
                        when others => null;
                    end case;
                    next_aw_pending := '0';
                    next_w_pending := '0';
                end if;
                aw_pending <= next_aw_pending;
                w_pending <= next_w_pending;
                held_awaddr <= next_awaddr;
                held_wdata <= next_wdata;
                held_wstrb <= next_wstrb;
            end if;
        end if;
    end process;
end architecture;
