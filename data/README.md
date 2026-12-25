# sic12d 量測資料

`docs/results.md` 裡成績的原始紀錄整理。全部是兩片 RFSoC4x2 的實測值，沒有模擬。重畫圖：`python3 plot_results.py`（需要 matplotlib）。

PC＝節點 0（1649.985 MHz），Mac＝節點 1（1650 MHz）。TB＝1337 位元組的視訊區塊。

| 檔案 | 內容 |
|---|---|
| `runs.csv` | 每次執行：日期、長度、距離、送出／收到／漏收的 TB 數、串流是否逐位元組一致 |
| `longrun_1080p_5s.csv` | LH1、LV21、LV31、LW1、LM1 每 5 秒的累計計數 |
| `lost_tb.csv` | LV21、LV31 漏收的 6 個 TB：序號與時間 |
| `latency_percentiles.csv` | 攝影機寫出 → 發射的延遲分布（LQ1 180 秒、LV21 1 小時，不含開頭 10 秒） |
| `latency_per_minute.csv` | 同上，每分鐘的中位數與 p99 |
| `latency_air_to_host_sum.csv` | 發射 → 接收主機，兩個方向相加，每 10 秒一點（LV1 10 分鐘、LV21 1 小時） |
| `guard_events.csv` | 每次設定改變前（−8～−1 秒）、後（+1～+18 秒）的消除量中位數，以及 guard 寫入修正的時間 |
| `guard_timeline_GA.csv` | GA1A（guard 開）、GA2B（guard 關）每 0.5 秒的消除量中位數 |
| `guard_summary.csv` | 六輪 guard 測試的總表；GA 是第一次，GB 是後來的交錯重測 |
| `sic_cancellation_EV1.csv` | 30 分鐘的 SIC 消除量，每 10 秒一點，兩片板子 |
| `margin_MJ1.csv` | 降低發射端 DAC 電流時的壞封包與漏收 |

## 圖

| 圖 | 內容 |
|---|---|
| `figures/fig1_one_hour_runs.png` | 三次 1 小時執行，漏收的位置 |
| `figures/fig2_sender_delay.png` | 攝影機寫出 → 發射的延遲分布 |
| `figures/fig3_delay_one_hour.png` | 延遲在 1 小時內的變化 |
| `figures/fig4_guard_on_off.png` | guard 開與關的消除量 |
| `figures/fig5_cancellation_30min.png` | 30 分鐘的 SIC 消除量 |
| `figures/fig6_link_margin.png` | 訊號變弱時的壞封包比例 |

## 看資料時要注意

- guard 修正時間：`docs/results.md` 寫 0.02～0.4 秒；這裡三輪 guard 開的 48 次事件是 0.11～0.45 秒（從設定改變到寫入修正）。
- PC → Mac 的餘裕：`docs/results.md` 寫 15 dB 開始出錯；0 dB 和 10.5 dB 也各有 5 個和 2 個壞封包，沒有漏收。
- SIC 消除量：README 只列 PC 端。Mac 端中位數是 32.9 dB，約第 28 分鐘有一次降到約 24 dB、約 40 秒後恢復，期間沒有漏收，原因還沒查出來。
- LV21 約第 31 分鐘，兩個方向的 p99 延遲同時改變（PC 約 20 → 25 ms，Mac 約 25 → 17 ms），中位數不變，原因還沒查出來。
- 每次執行開頭的填充 burst 會算成壞封包；`guard_summary.csv` 同時列出扣掉填充後的比例。
- 4K 只留下結束時的總計，沒有逐秒紀錄。
