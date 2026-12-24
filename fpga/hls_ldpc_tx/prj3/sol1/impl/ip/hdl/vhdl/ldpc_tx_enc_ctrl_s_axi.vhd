-- ==============================================================
-- Vitis HLS - High-Level Synthesis from C, C++ and OpenCL v2024.1.2 (64-bit)
-- Tool Version Limit: 2024.05
-- Copyright 1986-2022 Xilinx, Inc. All Rights Reserved.
-- Copyright 2022-2024 Advanced Micro Devices, Inc. All Rights Reserved.
-- 
-- ==============================================================
library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;

entity ldpc_tx_enc_ctrl_s_axi is
generic (
    C_S_AXI_ADDR_WIDTH    : INTEGER := 8;
    C_S_AXI_DATA_WIDTH    : INTEGER := 32);
port (
    ACLK                  :in   STD_LOGIC;
    ARESET                :in   STD_LOGIC;
    ACLK_EN               :in   STD_LOGIC;
    AWADDR                :in   STD_LOGIC_VECTOR(C_S_AXI_ADDR_WIDTH-1 downto 0);
    AWVALID               :in   STD_LOGIC;
    AWREADY               :out  STD_LOGIC;
    WDATA                 :in   STD_LOGIC_VECTOR(C_S_AXI_DATA_WIDTH-1 downto 0);
    WSTRB                 :in   STD_LOGIC_VECTOR(C_S_AXI_DATA_WIDTH/8-1 downto 0);
    WVALID                :in   STD_LOGIC;
    WREADY                :out  STD_LOGIC;
    BRESP                 :out  STD_LOGIC_VECTOR(1 downto 0);
    BVALID                :out  STD_LOGIC;
    BREADY                :in   STD_LOGIC;
    ARADDR                :in   STD_LOGIC_VECTOR(C_S_AXI_ADDR_WIDTH-1 downto 0);
    ARVALID               :in   STD_LOGIC;
    ARREADY               :out  STD_LOGIC;
    RDATA                 :out  STD_LOGIC_VECTOR(C_S_AXI_DATA_WIDTH-1 downto 0);
    RRESP                 :out  STD_LOGIC_VECTOR(1 downto 0);
    RVALID                :out  STD_LOGIC;
    RREADY                :in   STD_LOGIC;
    enable                :out  STD_LOGIC_VECTOR(31 downto 0);
    tb_bits               :out  STD_LOGIC_VECTOR(31 downto 0);
    num_cb                :out  STD_LOGIC_VECTOR(31 downto 0);
    cb_crc                :out  STD_LOGIC_VECTOR(31 downto 0);
    kprime                :out  STD_LOGIC_VECTOR(31 downto 0);
    zc                    :out  STD_LOGIC_VECTOR(31 downto 0);
    ils                   :out  STD_LOGIC_VECTOR(31 downto 0);
    fill_col              :out  STD_LOGIC_VECTOR(31 downto 0);
    fill_idx              :out  STD_LOGIC_VECTOR(31 downto 0);
    qm                    :out  STD_LOGIC_VECTOR(31 downto 0);
    n_floor               :out  STD_LOGIC_VECTOR(31 downto 0);
    eq_floor              :out  STD_LOGIC_VECTOR(31 downto 0);
    eq_ceil               :out  STD_LOGIC_VECTOR(31 downto 0);
    rows_floor            :out  STD_LOGIC_VECTOR(31 downto 0);
    rows_ceil             :out  STD_LOGIC_VECTOR(31 downto 0);
    total_words           :out  STD_LOGIC_VECTOR(31 downto 0);
    packets_done          :in   STD_LOGIC_VECTOR(31 downto 0);
    packets_done_ap_vld   :in   STD_LOGIC
);
end entity ldpc_tx_enc_ctrl_s_axi;

-- ------------------------Address Info-------------------
-- Protocol Used: ap_ctrl_none
--
-- 0x00 : reserved
-- 0x04 : reserved
-- 0x08 : reserved
-- 0x0c : reserved
-- 0x10 : Data signal of enable
--        bit 31~0 - enable[31:0] (Read/Write)
-- 0x14 : reserved
-- 0x18 : Data signal of tb_bits
--        bit 31~0 - tb_bits[31:0] (Read/Write)
-- 0x1c : reserved
-- 0x20 : Data signal of num_cb
--        bit 31~0 - num_cb[31:0] (Read/Write)
-- 0x24 : reserved
-- 0x28 : Data signal of cb_crc
--        bit 31~0 - cb_crc[31:0] (Read/Write)
-- 0x2c : reserved
-- 0x30 : Data signal of kprime
--        bit 31~0 - kprime[31:0] (Read/Write)
-- 0x34 : reserved
-- 0x38 : Data signal of zc
--        bit 31~0 - zc[31:0] (Read/Write)
-- 0x3c : reserved
-- 0x40 : Data signal of ils
--        bit 31~0 - ils[31:0] (Read/Write)
-- 0x44 : reserved
-- 0x48 : Data signal of fill_col
--        bit 31~0 - fill_col[31:0] (Read/Write)
-- 0x4c : reserved
-- 0x50 : Data signal of fill_idx
--        bit 31~0 - fill_idx[31:0] (Read/Write)
-- 0x54 : reserved
-- 0x58 : Data signal of qm
--        bit 31~0 - qm[31:0] (Read/Write)
-- 0x5c : reserved
-- 0x60 : Data signal of n_floor
--        bit 31~0 - n_floor[31:0] (Read/Write)
-- 0x64 : reserved
-- 0x68 : Data signal of eq_floor
--        bit 31~0 - eq_floor[31:0] (Read/Write)
-- 0x6c : reserved
-- 0x70 : Data signal of eq_ceil
--        bit 31~0 - eq_ceil[31:0] (Read/Write)
-- 0x74 : reserved
-- 0x78 : Data signal of rows_floor
--        bit 31~0 - rows_floor[31:0] (Read/Write)
-- 0x7c : reserved
-- 0x80 : Data signal of rows_ceil
--        bit 31~0 - rows_ceil[31:0] (Read/Write)
-- 0x84 : reserved
-- 0x88 : Data signal of total_words
--        bit 31~0 - total_words[31:0] (Read/Write)
-- 0x8c : reserved
-- 0x90 : Data signal of packets_done
--        bit 31~0 - packets_done[31:0] (Read)
-- 0x94 : Control signal of packets_done
--        bit 0  - packets_done_ap_vld (Read/COR)
--        others - reserved
-- (SC = Self Clear, COR = Clear on Read, TOW = Toggle on Write, COH = Clear on Handshake)

architecture behave of ldpc_tx_enc_ctrl_s_axi is
    type states is (wridle, wrdata, wrresp, wrreset, rdidle, rddata, rdreset);  -- read and write fsm states
    signal wstate  : states := wrreset;
    signal rstate  : states := rdreset;
    signal wnext, rnext: states;
    constant ADDR_ENABLE_DATA_0       : INTEGER := 16#10#;
    constant ADDR_ENABLE_CTRL         : INTEGER := 16#14#;
    constant ADDR_TB_BITS_DATA_0      : INTEGER := 16#18#;
    constant ADDR_TB_BITS_CTRL        : INTEGER := 16#1c#;
    constant ADDR_NUM_CB_DATA_0       : INTEGER := 16#20#;
    constant ADDR_NUM_CB_CTRL         : INTEGER := 16#24#;
    constant ADDR_CB_CRC_DATA_0       : INTEGER := 16#28#;
    constant ADDR_CB_CRC_CTRL         : INTEGER := 16#2c#;
    constant ADDR_KPRIME_DATA_0       : INTEGER := 16#30#;
    constant ADDR_KPRIME_CTRL         : INTEGER := 16#34#;
    constant ADDR_ZC_DATA_0           : INTEGER := 16#38#;
    constant ADDR_ZC_CTRL             : INTEGER := 16#3c#;
    constant ADDR_ILS_DATA_0          : INTEGER := 16#40#;
    constant ADDR_ILS_CTRL            : INTEGER := 16#44#;
    constant ADDR_FILL_COL_DATA_0     : INTEGER := 16#48#;
    constant ADDR_FILL_COL_CTRL       : INTEGER := 16#4c#;
    constant ADDR_FILL_IDX_DATA_0     : INTEGER := 16#50#;
    constant ADDR_FILL_IDX_CTRL       : INTEGER := 16#54#;
    constant ADDR_QM_DATA_0           : INTEGER := 16#58#;
    constant ADDR_QM_CTRL             : INTEGER := 16#5c#;
    constant ADDR_N_FLOOR_DATA_0      : INTEGER := 16#60#;
    constant ADDR_N_FLOOR_CTRL        : INTEGER := 16#64#;
    constant ADDR_EQ_FLOOR_DATA_0     : INTEGER := 16#68#;
    constant ADDR_EQ_FLOOR_CTRL       : INTEGER := 16#6c#;
    constant ADDR_EQ_CEIL_DATA_0      : INTEGER := 16#70#;
    constant ADDR_EQ_CEIL_CTRL        : INTEGER := 16#74#;
    constant ADDR_ROWS_FLOOR_DATA_0   : INTEGER := 16#78#;
    constant ADDR_ROWS_FLOOR_CTRL     : INTEGER := 16#7c#;
    constant ADDR_ROWS_CEIL_DATA_0    : INTEGER := 16#80#;
    constant ADDR_ROWS_CEIL_CTRL      : INTEGER := 16#84#;
    constant ADDR_TOTAL_WORDS_DATA_0  : INTEGER := 16#88#;
    constant ADDR_TOTAL_WORDS_CTRL    : INTEGER := 16#8c#;
    constant ADDR_PACKETS_DONE_DATA_0 : INTEGER := 16#90#;
    constant ADDR_PACKETS_DONE_CTRL   : INTEGER := 16#94#;
    constant ADDR_BITS         : INTEGER := 8;

    signal waddr               : UNSIGNED(ADDR_BITS-1 downto 0);
    signal wmask               : UNSIGNED(C_S_AXI_DATA_WIDTH-1 downto 0);
    signal aw_hs               : STD_LOGIC;
    signal w_hs                : STD_LOGIC;
    signal rdata_data          : UNSIGNED(C_S_AXI_DATA_WIDTH-1 downto 0);
    signal ar_hs               : STD_LOGIC;
    signal raddr               : UNSIGNED(ADDR_BITS-1 downto 0);
    signal AWREADY_t           : STD_LOGIC;
    signal WREADY_t            : STD_LOGIC;
    signal ARREADY_t           : STD_LOGIC;
    signal RVALID_t            : STD_LOGIC;
    -- internal registers
    signal int_enable          : UNSIGNED(31 downto 0) := (others => '0');
    signal int_tb_bits         : UNSIGNED(31 downto 0) := (others => '0');
    signal int_num_cb          : UNSIGNED(31 downto 0) := (others => '0');
    signal int_cb_crc          : UNSIGNED(31 downto 0) := (others => '0');
    signal int_kprime          : UNSIGNED(31 downto 0) := (others => '0');
    signal int_zc              : UNSIGNED(31 downto 0) := (others => '0');
    signal int_ils             : UNSIGNED(31 downto 0) := (others => '0');
    signal int_fill_col        : UNSIGNED(31 downto 0) := (others => '0');
    signal int_fill_idx        : UNSIGNED(31 downto 0) := (others => '0');
    signal int_qm              : UNSIGNED(31 downto 0) := (others => '0');
    signal int_n_floor         : UNSIGNED(31 downto 0) := (others => '0');
    signal int_eq_floor        : UNSIGNED(31 downto 0) := (others => '0');
    signal int_eq_ceil         : UNSIGNED(31 downto 0) := (others => '0');
    signal int_rows_floor      : UNSIGNED(31 downto 0) := (others => '0');
    signal int_rows_ceil       : UNSIGNED(31 downto 0) := (others => '0');
    signal int_total_words     : UNSIGNED(31 downto 0) := (others => '0');
    signal int_packets_done_ap_vld : STD_LOGIC;
    signal int_packets_done    : UNSIGNED(31 downto 0) := (others => '0');


begin
-- ----------------------- Instantiation------------------


-- ----------------------- AXI WRITE ---------------------
    AWREADY_t <=  '1' when wstate = wridle else '0';
    AWREADY   <=  AWREADY_t;
    WREADY_t  <=  '1' when wstate = wrdata else '0';
    WREADY    <=  WREADY_t;
    BRESP     <=  "00";  -- OKAY
    BVALID    <=  '1' when wstate = wrresp else '0';
    wmask     <=  (31 downto 24 => WSTRB(3), 23 downto 16 => WSTRB(2), 15 downto 8 => WSTRB(1), 7 downto 0 => WSTRB(0));
    aw_hs     <=  AWVALID and AWREADY_t;
    w_hs      <=  WVALID and WREADY_t;

    -- write FSM
    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                wstate <= wrreset;
            elsif (ACLK_EN = '1') then
                wstate <= wnext;
            end if;
        end if;
    end process;

    process (wstate, AWVALID, WVALID, BREADY)
    begin
        case (wstate) is
        when wridle =>
            if (AWVALID = '1') then
                wnext <= wrdata;
            else
                wnext <= wridle;
            end if;
        when wrdata =>
            if (WVALID = '1') then
                wnext <= wrresp;
            else
                wnext <= wrdata;
            end if;
        when wrresp =>
            if (BREADY = '1') then
                wnext <= wridle;
            else
                wnext <= wrresp;
            end if;
        when others =>
            wnext <= wridle;
        end case;
    end process;

    waddr_proc : process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ACLK_EN = '1') then
                if (aw_hs = '1') then
                    waddr <= UNSIGNED(AWADDR(ADDR_BITS-1 downto 2) & (1 downto 0 => '0'));
                end if;
            end if;
        end if;
    end process;

-- ----------------------- AXI READ ----------------------
    ARREADY_t <= '1' when (rstate = rdidle) else '0';
    ARREADY <= ARREADY_t;
    RDATA   <= STD_LOGIC_VECTOR(rdata_data);
    RRESP   <= "00";  -- OKAY
    RVALID_t  <= '1' when (rstate = rddata) else '0';
    RVALID    <= RVALID_t;
    ar_hs   <= ARVALID and ARREADY_t;
    raddr   <= UNSIGNED(ARADDR(ADDR_BITS-1 downto 0));

    -- read FSM
    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                rstate <= rdreset;
            elsif (ACLK_EN = '1') then
                rstate <= rnext;
            end if;
        end if;
    end process;

    process (rstate, ARVALID, RREADY, RVALID_t)
    begin
        case (rstate) is
        when rdidle =>
            if (ARVALID = '1') then
                rnext <= rddata;
            else
                rnext <= rdidle;
            end if;
        when rddata =>
            if (RREADY = '1' and RVALID_t = '1') then
                rnext <= rdidle;
            else
                rnext <= rddata;
            end if;
        when others =>
            rnext <= rdidle;
        end case;
    end process;

    rdata_proc : process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ACLK_EN = '1') then
                if (ar_hs = '1') then
                    rdata_data <= (others => '0');
                    case (TO_INTEGER(raddr)) is
                    when ADDR_ENABLE_DATA_0 =>
                        rdata_data <= RESIZE(int_enable(31 downto 0), 32);
                    when ADDR_TB_BITS_DATA_0 =>
                        rdata_data <= RESIZE(int_tb_bits(31 downto 0), 32);
                    when ADDR_NUM_CB_DATA_0 =>
                        rdata_data <= RESIZE(int_num_cb(31 downto 0), 32);
                    when ADDR_CB_CRC_DATA_0 =>
                        rdata_data <= RESIZE(int_cb_crc(31 downto 0), 32);
                    when ADDR_KPRIME_DATA_0 =>
                        rdata_data <= RESIZE(int_kprime(31 downto 0), 32);
                    when ADDR_ZC_DATA_0 =>
                        rdata_data <= RESIZE(int_zc(31 downto 0), 32);
                    when ADDR_ILS_DATA_0 =>
                        rdata_data <= RESIZE(int_ils(31 downto 0), 32);
                    when ADDR_FILL_COL_DATA_0 =>
                        rdata_data <= RESIZE(int_fill_col(31 downto 0), 32);
                    when ADDR_FILL_IDX_DATA_0 =>
                        rdata_data <= RESIZE(int_fill_idx(31 downto 0), 32);
                    when ADDR_QM_DATA_0 =>
                        rdata_data <= RESIZE(int_qm(31 downto 0), 32);
                    when ADDR_N_FLOOR_DATA_0 =>
                        rdata_data <= RESIZE(int_n_floor(31 downto 0), 32);
                    when ADDR_EQ_FLOOR_DATA_0 =>
                        rdata_data <= RESIZE(int_eq_floor(31 downto 0), 32);
                    when ADDR_EQ_CEIL_DATA_0 =>
                        rdata_data <= RESIZE(int_eq_ceil(31 downto 0), 32);
                    when ADDR_ROWS_FLOOR_DATA_0 =>
                        rdata_data <= RESIZE(int_rows_floor(31 downto 0), 32);
                    when ADDR_ROWS_CEIL_DATA_0 =>
                        rdata_data <= RESIZE(int_rows_ceil(31 downto 0), 32);
                    when ADDR_TOTAL_WORDS_DATA_0 =>
                        rdata_data <= RESIZE(int_total_words(31 downto 0), 32);
                    when ADDR_PACKETS_DONE_DATA_0 =>
                        rdata_data <= RESIZE(int_packets_done(31 downto 0), 32);
                    when ADDR_PACKETS_DONE_CTRL =>
                        rdata_data(0) <= int_packets_done_ap_vld;
                    when others =>
                        NULL;
                    end case;
                end if;
            end if;
        end if;
    end process;

-- ----------------------- Register logic ----------------
    enable               <= STD_LOGIC_VECTOR(int_enable);
    tb_bits              <= STD_LOGIC_VECTOR(int_tb_bits);
    num_cb               <= STD_LOGIC_VECTOR(int_num_cb);
    cb_crc               <= STD_LOGIC_VECTOR(int_cb_crc);
    kprime               <= STD_LOGIC_VECTOR(int_kprime);
    zc                   <= STD_LOGIC_VECTOR(int_zc);
    ils                  <= STD_LOGIC_VECTOR(int_ils);
    fill_col             <= STD_LOGIC_VECTOR(int_fill_col);
    fill_idx             <= STD_LOGIC_VECTOR(int_fill_idx);
    qm                   <= STD_LOGIC_VECTOR(int_qm);
    n_floor              <= STD_LOGIC_VECTOR(int_n_floor);
    eq_floor             <= STD_LOGIC_VECTOR(int_eq_floor);
    eq_ceil              <= STD_LOGIC_VECTOR(int_eq_ceil);
    rows_floor           <= STD_LOGIC_VECTOR(int_rows_floor);
    rows_ceil            <= STD_LOGIC_VECTOR(int_rows_ceil);
    total_words          <= STD_LOGIC_VECTOR(int_total_words);

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_enable(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_ENABLE_DATA_0) then
                    int_enable(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_enable(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_tb_bits(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_TB_BITS_DATA_0) then
                    int_tb_bits(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_tb_bits(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_num_cb(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_NUM_CB_DATA_0) then
                    int_num_cb(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_num_cb(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_cb_crc(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_CB_CRC_DATA_0) then
                    int_cb_crc(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_cb_crc(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_kprime(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_KPRIME_DATA_0) then
                    int_kprime(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_kprime(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_zc(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_ZC_DATA_0) then
                    int_zc(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_zc(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_ils(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_ILS_DATA_0) then
                    int_ils(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_ils(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_fill_col(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_FILL_COL_DATA_0) then
                    int_fill_col(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_fill_col(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_fill_idx(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_FILL_IDX_DATA_0) then
                    int_fill_idx(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_fill_idx(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_qm(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_QM_DATA_0) then
                    int_qm(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_qm(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_n_floor(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_N_FLOOR_DATA_0) then
                    int_n_floor(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_n_floor(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_eq_floor(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_EQ_FLOOR_DATA_0) then
                    int_eq_floor(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_eq_floor(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_eq_ceil(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_EQ_CEIL_DATA_0) then
                    int_eq_ceil(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_eq_ceil(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_rows_floor(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_ROWS_FLOOR_DATA_0) then
                    int_rows_floor(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_rows_floor(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_rows_ceil(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_ROWS_CEIL_DATA_0) then
                    int_rows_ceil(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_rows_ceil(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_total_words(31 downto 0) <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (w_hs = '1' and waddr = ADDR_TOTAL_WORDS_DATA_0) then
                    int_total_words(31 downto 0) <= (UNSIGNED(WDATA(31 downto 0)) and wmask(31 downto 0)) or ((not wmask(31 downto 0)) and int_total_words(31 downto 0));
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_packets_done <= (others => '0');
            elsif (ACLK_EN = '1') then
                if (packets_done_ap_vld = '1') then
                    int_packets_done <= UNSIGNED(packets_done);
                end if;
            end if;
        end if;
    end process;

    process (ACLK)
    begin
        if (ACLK'event and ACLK = '1') then
            if (ARESET = '1') then
                int_packets_done_ap_vld <= '0';
            elsif (ACLK_EN = '1') then
                if (packets_done_ap_vld = '1') then
                    int_packets_done_ap_vld <= '1';
                elsif (ar_hs = '1' and raddr = ADDR_PACKETS_DONE_CTRL) then
                    int_packets_done_ap_vld <= '0'; -- clear on read
                end if;
            end if;
        end if;
    end process;


-- ----------------------- Memory logic ------------------

end architecture behave;
