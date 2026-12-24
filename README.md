# RFSoC4x2 sic12d — 雙向同頻全雙工視訊＋數位自干擾消除（SIC）＋FPGA 逐級觀測

兩片 RFSoC4x2 在**同一頻率、同一時間**互相傳送攝影機 H.264 視訊（1080p 或 4K）。兩片板子都用全數位 SIC 消掉自己發射的訊號，只收對方的；FPGA 內另有一套不影響資料路徑的逐級觀測，從 ADC 輸入一路看到解碼輸出。

## Demo

[Watch the live RFSoC4x2 OTA video demonstration on YouTube](https://www.youtube.com/watch?v=WX1ZLYbwIeA)

FPGA 映像在 [sic12d Release](../../releases/tag/sic12d)。波形：OFDM，QPSK、碼率 490/1024、N_RE 73，佔用頻寬約 210 MHz。

## 特色

- **雙向同頻全雙工**：兩個方向的頻帶完全重疊，沒有類比消除電路。
- **8 tap 複數 FIR 數位 SIC**，在 RF-ADC 之後、AGC 之前。
- **SIC 自動保護（guard）**：FPGA 內的 SIC 量測單元持續監看殘餘自干擾；轉換器增益或相位突然改變時，直接修正係數，不必停下來重新校準。
- **逐級觀測**：24 個被動觀測點，涵蓋 ADC、SIC、AGC、濾波、同步、OFDM 解調、等化、相位追蹤、解映射到 LDPC 輸出。
- **即時觀看**：PC 端板子用 DisplayPort 螢幕，Mac 端用 Safari，同一頁可以開關 SIC、看消除量。

## 結果

兩片板子同時雙向傳送，天線相距 10～15 cm，實機量測。數字是 TB（1337 位元組的視訊區塊）層級。

### 1080p，每次 1 小時

| 執行 | PC → Mac 漏收 | Mac → PC 漏收 | 備註 |
|---|---|---|---|
| LH1 | **0** / 2,876,570 | **0** / 2,882,068 | 每方向約 8.3 Mbit/s |
| LV21 | 4 | 1 | 同時記錄排隊時間與串流雜湊 |
| LV31 | 1 | **0** / 2,888,370 | Mac → PC 整條 3.78 GB 串流逐位元組一致 |

### 4K（3840×2160），5 分鐘

| 方向 | 收到 | 比例 |
|---|---|---|
| PC → Mac | 299,326 / 299,326 | **100 %** |
| Mac → PC | 298,721 / 298,727 | **99.998 %** |

### 延遲與恢復

| 項目 | 結果 |
|---|---|
| 攝影機寫出 → 對方主機收到（中位數） | 約 **6.7 ms**，1 小時不累積 |
| 攝影機寫出 → 發射（p99） | 21～24 ms |
| 增益或轉換器設定突變後的消除量（16 次事件） | guard 開 **30.9 dB**，關 8.4 dB |
| 同一測試 PC 端漏收 | guard 開 **0**，關 1,535 |
| SIC 消除量（30 分鐘，PC 端 p10／p50／p90） | 35.7／37.1／38.0 dB |

量測條件與更多數據見 [docs/results.md](docs/results.md)。

## 逐級觀測

觀測邏輯只接收訊號，不驅動任何功能電路；實作後的網表檢查確認，觀測邏輯接到功能電路的負載為 0（[報告](fpga/reports/netlist_passivity12d.txt)）。

| 位置 | 觀測點 | 內容 |
|---|---|---|
| ADC 輸出（SIC 之前） | B00 I／Q | 功率、峰值、削波 |
| SIC 輸出 | B01 I／Q | 功率、峰值、削波 |
| AGC 輸出 | B02 I／Q | 功率、峰值、削波 |
| 降取樣濾波輸出 | B04 四路 | 功率、峰值、削波 |
| 同步切槽輸出（SSB） | B05 I／Q | 每個時槽的功率 |
| OFDM 解調輸出 | B07 I／Q | 每個時槽的功率 |
| MMSE 等化輸出 | B10 I／Q | 每個時槽的功率 |
| 相位追蹤（PTRS）輸出 | B12 I／Q | 每個時槽的功率 |
| 接收尾端輸入 | B13 I／Q | 拍數、停頓 |
| LLR／封裝 | B14 兩點 | 拍數、停頓 |
| LDPC 解碼輸出 | B15 兩路 | CRC-32、TB 標頭 |
| SIC 量測單元 | 0x0C | 殘餘自干擾的 8 tap 相關與 SIC 前後功率 |

每筆紀錄 32 位元組，帶 245.76 MHz 時間戳與序號，經 DMA 寫到板上記憶體，可以逐時槽對齊，找出第一個出錯的級。

## 怎麼運作

- 兩片板子都載入 `helix_nlsg_sic9xc.bit`（sic12d 的部署檔名，程式依 `sic9` 開頭的名稱套用設定）。
- `board/host/src/examples/fdx_bidi_claude.cpp`：同時發自己的攝影機、收對方的。每個 TB 帶節點編號，收到自己的一律丟掉；預設每個 TB 送 2 次，分散在連續的 burst。
- 兩片板子發不同的同步序列（PSS0／PSS1），接收端只認對方的，避免鎖到自己。
- `board/sic/bidi/bidi_run.sh`：載入 bit、啟動服務、校準 SIC、啟動 guard 與即時檢視。攝影機等 SIC 打開後才開始送。
- `board/sic/bidi/sic_guard.py`：讀 SIC 量測單元；殘餘超過門檻時把係數乘上一個複數增益，修不回來才重新擬合。
- 發射端停住時，`recover.sh` 會自動重載並恢復。
- 頻率：PC 端 1649.985 MHz、Mac 端 1650 MHz。PC 端設低 15 kHz 是為了抵消兩片板子的晶振差；換板子要重量。

## 需要的東西

- 兩片 RFSoC4x2，PYNQ 3.1 映像，`xilinx` 帳號可免密碼 sudo；各接一支 UVC 攝影機（`/dev/video0`，H.264）與 ffmpeg。
- 每片板子的 DAC B、ADC B 各接一支天線。
- PC 端板子接 DisplayPort 螢幕；Mac 用 Safari。

## 安裝（兩片板子都做）

板端工作目錄固定為 `/home/xilinx/claude_nlsg_20261110`。把 `board/` 的內容整個放進去，再放入 Release 的 `helix_nlsg_sic9xc.bit`／`.hwh`：

    cd /home/xilinx/claude_nlsg_20261110
    gcc -O2 -shared -fPIC nl_bridge_core.c -o libnlbridge.so
    cd host
    cmake -S src -B build && cmake --build build --target HELIX
    g++ -O3 -std=c++17 src/examples/fdx_bidi_claude.cpp src/examples/helpers.cpp build/libHELIX.a -pthread -o build/fdx_bidi_claude

## 執行

從一台能 ssh 到兩片板子的電腦（PC 端板子＝節點 0，Mac 端板子＝節點 1）：

    B0='ssh xilinx@<PC 端板子>' B1='ssh xilinx@<Mac 端板子>' VIEW_DP=1 bash tools/run_pair.sh demo 600

4K：

    B0='...' B1='...' VSIZE=3840x2160 REPEAT=3 SIC_API=0 bash tools/run_pair.sh demo4k 300

`B0`／`B1` 是「在那片板子上執行 `bash -s`」的指令，要跳板就寫成 `B1='ssh user@跳板 ssh xilinx@<板子>'`。結果在每片板子的 `sic/bidi/<run>/`。

| 變數 | 預設 | 意思 |
|---|---|---|
| `REPEAT` | 2 | 每個 TB 送幾次 |
| `VSIZE` | 1920x1080 | 攝影機解析度 |
| `GUARD` | 1 | SIC 自動保護；0 關、`dry` 只記錄 |
| `VIEW_DP` | 0 | 1＝PC 端 DisplayPort 全螢幕播放 |
| `SAVE_VIDEO` | 1 | 長時間執行設 0，不保留攝影機原始檔 |
| `MHASH` | 0 | 1＝邊傳邊算串流雜湊，供逐位元組比對 |

### Mac 端展示頁

    ssh -N -L 18750:127.0.0.1:18750 -L 18751:127.0.0.1:18751 xilinx@<Mac 端板子>
    # Safari 開 http://localhost:18751/

左邊是經無線收到的畫面，右邊是 SIC 開關、自動 A/B、自干擾消除量、SIR 與壞封包比例。

### 讀逐級觀測

執行期間在板子上另開一個終端機。先設 `GUARD=0`，因為 guard 也在用同一個觀測 DMA：

    cd /home/xilinx/claude_nlsg_20261110/obs
    sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr /usr/local/share/pynq-venv/bin/python3 obs_reader.py --seconds 10 --out obs.bin
    python3 obs_join.py --help

只能在 bit 載入且時脈正常時讀取，否則處理器會停住。

## 重建 FPGA 映像

Vivado 2024.1，目標 xczu48dr-ffvg1517-2-e。在 repo 根目錄：

    vivado -mode batch -source fpga/scripts/build_sic12d.tcl

輸出在 `fpga/out/`。Release 的 bit：WNS +0.028 ns、WHS +0.001 ns；LUT 36.4 %、BRAM 61.9 %。原本的建置參考了前一次的布局結果；從乾淨下載的 repo 已確認可以產生全部 IP 並展開整個設計（無缺檔、無錯誤）；完整的合成與布線**還沒有跑過**，時序可能需要多試幾種實作策略。

## 目錄

| 路徑 | 內容 |
|---|---|
| `board/` | 板端工作目錄：服務、載入 bit、SIC 控制、時脈 |
| `board/sic/bidi/` | 執行腳本、SIC 校準與 guard、恢復、即時檢視、展示頁 |
| `board/obs/` | 逐級觀測的讀取、解碼、對齊與即時顯示 |
| `board/host/` | host 函式庫、`fdx_bidi_claude.cpp`、SSB 波形 |
| `tools/run_pair.sh` | 從控制電腦同時跑兩片板子 |
| `fpga/p_sic12b/` | Vivado 工程、RTL（`src/rtl/sic`、`src/rtl/obs`）、XDC |
| `fpga/` 其他資料夾 | 工程引用的 IP 與原始碼 |
| `fpga/reports/` | 時序、資源、被動性檢查報告 |

## 已知限制

- 偶爾有單一 TB 的兩份副本都沒被偵測到（1 小時 0～5 個），原因還沒查出來。
- 只在 10～15 cm、板子靜止時測過長時間執行。
- PC 端 DisplayPort 每兩幀顯示一幀；板子無法即時解碼 4K，只顯示關鍵幀。

## 授權

GPLv3，見 [LICENSE](LICENSE)。第三方來源見 [docs/HELIX-upstream.md](docs/HELIX-upstream.md)。AMD／Xilinx 的 IP 依其各自授權。
