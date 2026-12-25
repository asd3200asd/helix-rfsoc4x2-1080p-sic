# 聽見被自己蓋住的訊號

真實的 RFSoC4x2 全雙工錄音。不需要板子，幾秒就能跑完：

    python3 sic_demo.py

需要 numpy；有 matplotlib 才會畫圖。

![消除前後](sic_demo.png)

自己發射的訊號太強，會蓋住對方。消掉自己之後，對方板子的同步碼就出現了。

| 檔案 | 內容 |
|---|---|
| `self_only.npz` | `tx`＝自己發射的訊號，`rx`＝天線收到的訊號。可以換上自己的演算法 |
| `two_way.npz` | FPGA 消除前（`before`）、後（`after`）的訊號，共 5 段，第 1、3 段有對方的訊號 |

- 格式：int16 I/Q，491.52 MS/s，每段 8192 點（約 17 µs）。OFDM，QPSK，佔用約 210 MHz。
- 來源：2026-11-20，PC 端板子，執行 RC1（`self_only`）和 RCE1（`two_way`），兩片板子同時收發。
- `two_way.npz` 沒有當時的發射參考訊號，所以只能看 FPGA 的結果，不能重新消一次。
- PC 端板子發 PSS0，Mac 端發 PSS1。兩個碼是同一串數字的循環平移，用別的方法比對時要一起看頻率位置。
