#!/usr/bin/env python3
"""Draw figures/*.png from the CSV files in this folder.  python3 plot_results.py  (needs matplotlib)"""
import csv, os
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
H = os.path.dirname(os.path.abspath(__file__))
BLUE, ORANGE, INK, GRAY = '#2a78d6', '#eb6834', '#1a1a1a', '#5f5f5f'
plt.rcParams.update({'font.family': ['Arial', 'DejaVu Sans'], 'font.size': 15, 'axes.labelsize': 17, 'axes.titlesize': 17, 'xtick.labelsize': 15, 'ytick.labelsize': 15,
                     'text.color': INK, 'axes.labelcolor': INK, 'axes.spines.top': False, 'axes.spines.right': False, 'axes.linewidth': 1.1, 'axes.grid': True,
                     'grid.color': '#e3e3e3', 'grid.linewidth': .8, 'axes.axisbelow': True, 'legend.frameon': False, 'legend.fontsize': 15})
def rows(n): return list(csv.DictReader(open(os.path.join(H, n), encoding='utf-8')))
def new(h=5.4): return plt.subplots(figsize=(10, h), layout='constrained')
def save(fig, name, note):
    fig.supxlabel(note, fontsize=12.5, color=GRAY); fig.savefig(os.path.join(H, 'figures', name), dpi=240); plt.close(fig)

# 1. where TBs were lost in the three 1-hour runs
fig, ax = new(5.6); R = [r for r in rows('runs.csv') if r['run'] in ('LH1', 'LV21', 'LV31')]; lost = rows('lost_tb.csv'); y = []
for i, r in enumerate(R):
    p = len(R) - 1 - i - .35 * (i // 2); y.append(p); c = BLUE if r['direction'] == 'PC->Mac' else ORANGE
    ax.plot([0, 60], [p, p], color=c, lw=9, solid_capstyle='butt', alpha=.45)
    t = [float(q['t_s_after_first_packet']) / 60 for q in lost if q['run'] == r['run'] and q['direction'] == r['direction']]
    ax.plot(t, [p] * len(t), 'x', color=INK, ms=11, mew=2.4, label='One lost TB' if t and not ax.get_legend_handles_labels()[0] else None)
    ax.text(61.2, p, f"{r['tb_lost']} lost of {int(r['tb_sent']):,}", va='center')
ax.set_yticks(y, [f"{r['run']}  {r['direction'].replace('->', ' → ')}" for r in R]); ax.set_xlim(0, 60); ax.set_ylim(min(y) - .6, max(y) + .6); ax.grid(axis='y', visible=False); ax.spines['left'].set_visible(False); ax.tick_params(axis='y', length=0)
ax.set_xlabel('Time (min)'); ax.legend(loc='lower left', bbox_to_anchor=(0, 1), handletextpad=.3)
save(fig, 'fig1_one_hour_runs.png', 'Three 1-hour two-way 1080p runs, 2026-11-20 and 11-22, antennas 10 cm apart, each TB sent twice.\nTwo losses in LV21 are 0.4 s apart and overlap.')

# 2. sender delay CDF
fig, ax = new(); Q = rows('latency_percentiles.csv')
for b, c, ls in (('pc', BLUE, '-'), ('mac', ORANGE, '--')):
    q = [r for r in Q if r['run'] == 'LQ1' and r['sender'] == b]; ax.plot([float(r['camera_write_to_air_ms']) for r in q], [float(r['percentile']) for r in q], ls, color=c, lw=2.6, label={'pc': 'PC board sends', 'mac': 'Mac board sends'}[b])
for b, c in (('pc', BLUE), ('mac', ORANGE)):
    v = {r['percentile']: float(r['camera_write_to_air_ms']) for r in Q if r['run'] == 'LQ1' and r['sender'] == b}; ax.plot([v['50'], v['99']], [50, 99], 'o', color=c, ms=9, mec='white', mew=1.2)
ax.text(8, 48, 'Median\nPC 6.11 ms, Mac 6.18 ms', va='center'); ax.text(22.3, 91, '99th percentile\nPC 20.6 ms, Mac 23.9 ms', ha='center', va='top')
ax.set_xlim(0, 40); ax.set_ylim(0, 102); ax.set_xlabel('Delay from camera write to transmission (ms)'); ax.set_ylabel('TBs within this delay (%)'); ax.legend(loc='lower right')
save(fig, 'fig2_sender_delay.png', 'Run LQ1, 2026-11-22, 180 s, two-way 1080p, 10 cm. First 10 s left out (start-up burst, up to 284 ms).\nCamera encoding and display are not included.')

# 3. delay over one hour
fig, ax = new(); Q = [r for r in rows('latency_per_minute.csv') if r['run'] == 'LV21']
for b, c, ls in (('pc', BLUE, '-'), ('mac', ORANGE, '--')):
    q = [r for r in Q if r['sender'] == b]; x = [int(r['minute']) + .5 for r in q]
    for k in ('p50_ms', 'p99_ms'): ax.plot(x, [float(r[k]) for r in q], ls, color=c, lw=2.2, label={'pc': 'PC board sends', 'mac': 'Mac board sends'}[b] if k == 'p50_ms' else None)
ax.text(30, 8.6, 'Median', ha='center'); ax.text(30, 30.5, '99th percentile', ha='center')
ax.set_xlim(0, 61); ax.set_ylim(0, 40); ax.set_xlabel('Time (min)'); ax.set_ylabel('Camera write to transmission (ms)'); ax.legend(loc='lower left', bbox_to_anchor=(0, 1), ncols=2)
save(fig, 'fig3_delay_one_hour.png', 'Run LV21, 2026-11-22, 1 hour, two-way 1080p, 10 cm. One value per minute; first 10 s left out.')

# 4. guard on / off
fig, ax = new(); Q = rows('guard_timeline_GA.csv'); E = [float(r['t_s']) for r in rows('guard_events.csv') if r['run'] == 'GA1A']
for g, c in (('on', BLUE), ('off', ORANGE)):
    q = [r for r in Q if r['guard'] == g]; ax.plot([float(r['t_s']) for r in q], [float(r['cancellation_db']) for r in q], color=c, lw=1.8, label=f'Guard {g}')
ax.plot(E, [43] * len(E), 'v', color=INK, ms=8, label='ADC or DAC setting changed (16 times)')
ax.set_xlim(-20, 325); ax.set_ylim(0, 45); ax.set_xlabel('Time from first change (s)'); ax.set_ylabel('Self-interference cancellation (dB)'); ax.legend(loc='lower left', bbox_to_anchor=(-.02, 1), ncols=3, columnspacing=1.3, handlelength=1.5)
save(fig, 'fig4_guard_on_off.png', 'PC board, runs GA1A (on) and GA2B (off), 2026-11-20, 400 s each, two-way 1080p, 10 cm. Median of each 0.5 s.\nMedian 1–18 s after a change: 30.9 dB on, 8.4 dB off. Lost TBs at the PC board: 0 on, 1,535 off.')

# 5. cancellation over 30 min
fig, ax = new(); Q = rows('sic_cancellation_EV1.csv')
for b, c, ls in (('pc', BLUE, '-'), ('mac', ORANGE, '--')):
    q = [r for r in Q if r['board'] == b]; ax.plot([float(r['t_s']) / 60 for r in q], [float(r['cancellation_db']) for r in q], ls, color=c, lw=2.2, label={'pc': 'PC board (median 37.1 dB)', 'mac': 'Mac board (median 32.9 dB)'}[b])
ax.set_xlim(0, 30); ax.set_ylim(0, 45); ax.set_xlabel('Time (min)'); ax.set_ylabel('Self-interference cancellation (dB)'); ax.legend(loc='lower left')
save(fig, 'fig5_cancellation_30min.png', 'Run EV1, 2026-11-20, 30 min, two-way 1080p, 10 cm. Median of each 10 s. No TB was lost in either direction.')

# 6. margin
fig, ax = new(5.8); Q = rows('margin_MJ1.csv'); Z = .012
for d, c, mk, ls in (('Mac->PC', ORANGE, 's', '--'), ('PC->Mac', BLUE, 'o', '-')):
    q = [r for r in Q if r['direction'] == d]; x = [float(r['attenuation_db']) for r in q]; v = [float(r['bad_percent']) for r in q]
    ax.plot(x, [a or Z for a in v], ls, color=c, lw=2.2, marker=mk, ms=9, label=d.replace('->', ' → '))
    i = next(i for i, r in enumerate(q) if int(r['lost_tb'])); ax.annotate('first lost TBs', (x[i], v[i]), (x[i] - 3.4, v[i] * 3.6) if d == 'Mac->PC' else (x[i] + .1, v[i] / 9), ha='center', va='center', arrowprops=dict(arrowstyle='-', color=GRAY, shrinkB=6))
ax.set_yscale('log'); ax.set_ylim(.009, 100); ax.set_yticks([Z, .1, 1, 10, 100], ['0', '0.1', '1', '10', '100']); ax.minorticks_off(); ax.set_xlim(-.4, 20.4); ax.set_xticks(range(0, 21, 3))
ax.set_xlabel('Transmit power reduction (dB)'); ax.set_ylabel('Bad packets (%)'); ax.legend(loc='upper left')
save(fig, 'fig6_link_margin.png', 'Run MJ1, 2026-11-20, two-way, 10 cm, about 25 s per point (5,000–16,000 packets).\nLog scale; “0” means no bad packet at that point. The DAC current is lowered; the boards do not move.')
