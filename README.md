# RFSoC4x2 sic12d — 雙向同頻全雙工視訊＋數位自干擾消除（SIC）＋FPGA 逐級觀測

兩片 RFSoC4x2 在**同一頻率、同一時間**互相傳送攝影機 H.264 視訊（1080p 或 4K）。兩片板子都用全數位 SIC 消掉自己發射的訊號，只收對方的；FPGA 內另有一套不影響資料路徑的逐級觀測，從 ADC 輸入一路看到解碼輸出。

## Demo

[Watch the live RFSoC4x2 OTA video demonstration on YouTube](https://www.youtube.com/watch?v=WX1ZLYbwIeA)

**請照[安裝](#安裝)的步驟下載**：程式用這裡的最新版（main），FPGA 映像用 [sic12d-1 Release](../../releases/tag/sic12d-1)。Release 附的原始碼壓縮檔是舊版腳本，不要用；舊的 sic12d Release 連編譯都會失敗。兩個 Release 的 FPGA 映像相同。

波形：OFDM，QPSK、碼率 490/1024、N_RE 73，佔用頻寬約 210 MHz。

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

量測條件與更多數據見 [docs/results.md](docs/results.md)，原始紀錄與圖在 [data/](data/README.md)。沒有板子也可以玩：[data/iq/](data/iq/README.md) 有真實的收發訊號，用 Python 就能自己消掉自干擾。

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
- 頻率：PC 端 1649.985 MHz、Mac 端 1650 MHz。PC 端設低 15 kHz 是為了抵消這兩片板子的晶振差；換板子要重量，做法見[換板子要重量頻率](#換板子要重量頻率)。

## 需要的東西

- **板子**：兩片 RFSoC4x2，SD 卡裝 PYNQ 3.1 映像，要能上網裝套件。[PYNQ 官網](https://www.pynq.io/)預設給的是 4.x，請在舊版裡選 RFSoC4x2 的 v3.1.1；sic12d 沒有在 4.x 上測過的紀錄。
- **攝影機**：每片板子一支 UVC 攝影機，接在 `/dev/video0`。攝影機要能**自己輸出 H.264**（1920×1080；跑 4K 要 3840×2160），只有 MJPEG 的不能用。測試時用過的型號有 j5create JVCU435。
- **天線**：每片板子的 DAC B、ADC B 各接一支，直接鎖在板子上，兩片板子相距 10～15 cm。測試時用的是 ADALM-PLUTO 附的天線（適用 824～894 MHz、1710～2170 MHz）。
- **螢幕**：PC 端板子接 DisplayPort 螢幕，而且板子的 X 桌面要在跑；Mac 用 Safari。沒有螢幕就不要設 `VIEW_DP=1`。
- **控制電腦**：能 ssh 到兩片板子的電腦，有 `bash`、`git`、`curl`（Linux、macOS，或 Windows 的 Git Bash）。

> **發射前請注意：** 中心頻率 1650 MHz、頻寬約 210 MHz，大約佔用 1545～1755 MHz，包含 GPS L1（1575.42 MHz）和行動通訊頻段。請先確認當地法規並取得許可，或在屏蔽環境裡測試。

## 安裝

> **真板安裝紀錄（2026-12-27）：** 從 GitHub 下載，照第 1、3、4 步裝到兩片板子，再用兩支攝影機同時雙向傳 1080p 60 秒，兩個方向都收到約 98%（漏 1.6%、2.1%）。當時天線相距約 35 cm，比建議的遠，用的是 `F0=1650.003 REPEAT=6 TXG=1.41 RECOVER=0 ONEWAY_STUCK_N=100000`。第 2 步的套件和 sudo 是板子原本就設好的，**不是全新 SD 卡**；10～15 cm 沒有重測。

### 1. 下載（控制電腦）

    git clone --depth 1 https://github.com/asd3200asd/helix-rfsoc4x2-1080p-sic.git
    cd helix-rfsoc4x2-1080p-sic/board
    R=https://github.com/asd3200asd/helix-rfsoc4x2-1080p-sic/releases/download/sic12d-1
    for f in helix_nlsg_sic9xc.bit helix_nlsg_sic9xc.hwh SHA256SUMS.txt; do curl -fL -o $f $R/$f; done
    sha256sum -c SHA256SUMS.txt      # macOS 用 shasum -a 256 -c SHA256SUMS.txt
    cd ..

最後兩個檔都要顯示 `OK`。

### 2. 設定板子（兩片都做一次）

先讓控制電腦不用密碼就能登入。腳本會連線很多次，每次都問密碼就跑不下去：

    ssh-keygen -t ed25519            # 已經有金鑰就跳過
    ssh-copy-id xilinx@<板子>

再登入板子，安裝工具，並讓 `xilinx` 帳號免密碼使用 sudo：

    sudo apt update && sudo apt install -y build-essential cmake ffmpeg v4l-utils
    echo 'xilinx ALL=(ALL) NOPASSWD:ALL' | sudo tee /etc/sudoers.d/xilinx-nopasswd
    sudo chmod 440 /etc/sudoers.d/xilinx-nopasswd && sudo visudo -c

免密碼 sudo 等於登入的人都有最高權限，板子請只放在自己的網路裡。

### 3. 複製並編譯（控制電腦，兩片都做一次）

板端工作目錄固定為 `/home/xilinx/claude_nlsg_20261110`，腳本裡寫死了，不要改名。在剛才下載的資料夾裡執行：

    B='ssh xilinx@<板子>'
    W=/home/xilinx/claude_nlsg_20261110
    $B "mkdir -p $W"
    COPYFILE_DISABLE=1 tar -C board -cf - . | $B "tar -C $W -xmf -"
    $B "bash $W/build_host.sh"

最後一行要是 `BUILD_OK`，大約 1 分鐘。要經過跳板的板子，`B` 就寫成 `B='ssh user@<跳板> ssh xilinx@<板子>'`。

### 4. 檢查（在板子上，還沒開始傳輸時）

    cd /home/xilinx/claude_nlsg_20261110
    ls -l libnlbridge.so host/build/fdx_bidi_claude helix_nlsg_sic9xc.bit helix_nlsg_sic9xc.hwh
    sudo -n true && echo SUDO_OK
    sudo ffmpeg -y -f v4l2 -input_format h264 -video_size 1920x1080 -framerate 30 -i /dev/video0 -c copy -t 3 -f h264 /tmp/cam.h264 && ls -l /tmp/cam.h264
    bash set_clocks.sh
    sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr /usr/local/share/pynq-venv/bin/python3 -B -u stepA_load_probe_sic9xc.py --load

| 看到什麼 | 代表 |
|---|---|
| 四個檔都列出來 | 編譯完成，FPGA 映像也在 |
| `SUDO_OK` | 免密碼 sudo 設好了 |
| `/tmp/cam.h264` 不是 0 | 攝影機能輸出 H.264。失敗時用 `v4l2-ctl -d /dev/video0 --list-formats-ext` 看它支援什麼 |
| `CLOCKS_SET` | 時脈設好了 |
| `LOADED` | FPGA 映像載入成功 |

最後一行印 `STOP` 而不是 `LOADED`，代表上一次執行留下的服務還在用 FPGA。這時硬載入會讓板子當機，要先停掉：

    sudo pkill -f '[h]elix_ctrl_service|[n]l_tap_bridge|[o]bs_reader|[s]ic_guard|[s]ic_api'

PC 端板子要接螢幕的話，再執行 `pgrep -a Xorg`，有輸出才表示桌面在跑。

## 執行

從一台能 ssh 到兩片板子的電腦（PC 端板子＝節點 0，Mac 端板子＝節點 1）：

    B0='ssh xilinx@<PC 端板子>' B1='ssh xilinx@<Mac 端板子>' VIEW_DP=1 bash tools/run_pair.sh demo 600

4K：

    B0='...' B1='...' VSIZE=3840x2160 REPEAT=3 SIC_API=0 bash tools/run_pair.sh demo4k 300

正常的話，兩片板子會先各印一行 `ONEWAY_READY`，跑完再各印一行 `ONEWAY_RESULT`。最多等 4 分鐘；**有一片沒準備好，腳本會印出那片板子的紀錄，把兩片都停下來再結束**。

**每次執行都要換一個名字**（例如 `demo1`、`demo2`）。名字用過了，腳本會提醒並停止，不會蓋掉舊的結果。

漏收數＝發送端那行的 `tx_unique` 減掉接收端那行的 `rx_good`。

`B0`／`B1` 是「在那片板子上執行 `bash -s`」的指令，要跳板就寫成 `B1='ssh user@跳板 ssh xilinx@<板子>'`。結果在每片板子的 `sic/bidi/<run>/`。

| 變數 | 預設 | 意思 |
|---|---|---|
| `F0`、`F1` | 1649.985、1650 | PC 端、Mac 端板子的頻率（MHz），見[換板子要重量頻率](#換板子要重量頻率) |
| `REPEAT` | 2 | 每個 TB 送幾次 |
| `VSIZE` | 1920x1080 | 攝影機解析度 |
| `GUARD` | 1 | SIC 自動保護；0 關、`dry` 只記錄 |
| `VIEW_DP` | 0 | 1＝PC 端 DisplayPort 全螢幕播放 |
| `SAVE_VIDEO` | 1 | 長時間執行設 0，不保留攝影機原始檔。這時沒有原始檔可以比對，最後會印 `nothing to compare`，是正常的 |
| `MHASH` | 0 | 1＝邊傳邊算串流雜湊，供逐位元組比對 |

### 換板子要重量頻率

每片板子的晶振都差一點點。預設的 1649.985 MHz 只適合測試用的那兩片，換板子就要自己找。做法是 Mac 端固定 1650 MHz，只改 PC 端，每個頻率跑 30 秒，挑壞封包最少的：

    export B0='ssh xilinx@<PC 端板子>' B1='ssh xilinx@<Mac 端板子>'
    for f in 1649.950 1649.960 1649.970 1649.980 1649.990 1650.000 1650.010 1650.020 1650.030 1650.040 1650.050; do
      echo "== PC $f MHz"
      F0=$f RECOVER=0 ONEWAY_STUCK_N=100000 bash tools/run_pair.sh cal_$(date +%m%d_%H%M%S) 30 | grep ONEWAY_RESULT
    done

1. 每個頻率會印兩行，第一行是 PC 端收到的，第二行是 Mac 端收到的。算 `rx_bad` ÷ `rx_packets`，**兩行都要低**才算好。出現 `STOP:` 或沒印滿兩行，就是那個頻率沒跑起來。
2. 最好的點如果在最旁邊，就再往外掃；找到後，在它前後每 2～5 kHz 再掃一次。
3. 之後每次執行都加上找到的值，例如 `F0=1649.990`。

可以容許差多少還沒有量過，所以請挑兩邊都低的中間點，不要挑邊緣。

**同樣兩片板子，隔一段時間也要重找。** 2026-12-27 用測試那兩片重裝，1649.985 MHz 時 Mac 端→PC 端完全收不到，改到 1650.000～1650.005 MHz 兩個方向才都收得到。

找頻率時的 `RECOVER=0` 會關掉自動重載。完全收不到對方時，程式會自動重載 FPGA；那次測試中，PC 端板子有兩次在差不多這個時間當機，關掉後沒有再發生（原因還沒確認）。板子連不上時請斷電重開。

### 訊號太弱時

先確認兩片板子的天線相距 10～15 cm，再試多送幾份和加大發射增益（`TXG=1.41` 是 +3 dB）。2026-12-27 在約 35 cm、頻率找好後，60 秒各跑一次：

| 設定 | PC → Mac 漏收 | Mac → PC 漏收 |
|---|---|---|
| `REPEAT=4 TXG=1.41` | 4.7% | 26.6% |
| `REPEAT=6 TXG=1.41` | 2.1% | 1.6% |

### Mac 端展示頁

在 Mac 上開兩條連線，展示期間不要關：

    ssh -N -L 18750:127.0.0.1:18750 -L 18751:127.0.0.1:18751 xilinx@<Mac 端板子>
    ssh -N -L 18761:127.0.0.1:18751 xilinx@<PC 端板子>      # 另開一個終端機；頁面上的 PC 端 SIC 開關要用
    # Safari 開 http://localhost:18751/

左邊是經無線收到的畫面，右邊是兩片板子的 SIC 開關、自干擾消除量、SIR 與壞封包比例。

### 讀逐級觀測

執行期間在板子上另開一個終端機。先設 `GUARD=0`，因為 guard 也在用同一個觀測 DMA：

    cd /home/xilinx/claude_nlsg_20261110/obs
    sudo env BOARD=RFSoC4x2 XILINX_XRT=/usr /usr/local/share/pynq-venv/bin/python3 obs_reader.py --seconds 10 --out obs.bin
    python3 obs_join.py --help

只能在 bit 載入且時脈正常時讀取，否則處理器會停住。

## 重建 FPGA 映像

只想跑起來的話不用重建，直接用 Release 的映像。要重建，先準備：

- **Vivado 2024.1.2**，Enterprise 版授權（Standard 版不支援 RFSoC）。
- **SD-FEC IP 授權**：可在 AMD 的授權網站免費申請。
- **RFSoC4x2 板子定義檔**：下載 [RealDigital 的 RFSoC4x2-BSP](https://github.com/RealDigitalOrg/RFSoC4x2-BSP)，在 `Vivado_init.tcl` 加一行 `set_param board.repoPaths [list "<RFSoC4x2-BSP 的位置>/board_files"]`。

目標晶片 xczu48dr-ffvg1517-2-e。在 repo 根目錄：

    vivado -mode batch -source fpga/scripts/build_sic12d.tcl

輸出在 `fpga/out/`。Release 的 bit：WNS +0.028 ns、WHS +0.001 ns；LUT 36.4 %、BRAM 61.9 %。2026-12-27 從乾淨下載的 repo 用上面這一行完整做出過 bit：約 2 小時，時序有過（WNS +0.066 ns、WHS +0.010 ns；LUT 36.0 %、BRAM 61.9 %）。它和 Release 的 bit 不是同一顆（Release 那顆參考了前一次的布局結果），而且**還沒有在板子上跑過**；要直接用請拿 Release 的。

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
| `data/` | 量測的原始紀錄與圖 |

## 已知限制

- 偶爾有單一 TB 的兩份副本都沒被偵測到（1 小時 0～5 個），原因還沒查出來。
- 只在 10～15 cm、板子靜止時測過長時間執行。
- PC 端 DisplayPort 每兩幀顯示一幀；板子無法即時解碼 4K，只顯示關鍵幀。

## 授權

GPLv3，見 [LICENSE](LICENSE)。AMD／Xilinx 的 IP 依其各自授權。
