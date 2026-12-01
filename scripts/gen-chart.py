#!/usr/bin/env python3
"""Generate docs/memory.png from the MEASURED numbers in docs/benchmark.md.

Left:  Memory footprint comparison (MB, lower is better):
       - v0.4.0 tuned (`grokbot-lite tune --profile 2gb`, semi-space=4, 1.1.0)
       - v0.2.0 fresh startup on 2 GiB Aliyun VPS (0.71.2)
       - Untuned 28h long-run bloat without V8 heap cap (429 MB steady, 1.4 GB peak)
       - Full Electron client started headless (~740 MB)
Right: Disk footprint comparison (MB, lower is better) — Zero-Electron `extract`:
       - Official installed + backup (0.71.2: 347 MB app + 200 MB backup = 547 MB)
       - Official AppImage unpacked (1.1.0: 379 MB)
       - grokbot-lite extract pure-Node runtime (1.1.0: 7.4 MB; 0.71.2: 6.1 MB)
Re-run after updating the numbers:  python3 scripts/gen-chart.py
"""
import pathlib

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

# --- measured (see docs/benchmark.md) -----------------------------------------
TUNED_V04_CGROUP = 104                         # mini PC, 1.1.0, v0.4.0 tune (PSS 139 MB, RSS 194 MB)
VPS = {"daemon": 122, "supervisor": 70}        # Aliyun lightweight, 2 vCPU / 2 GiB, 0.71.2 fresh
UNTUNED_28H = 429                              # mini PC, 1.1.0, 28h continuous run without `tune` (peak 1.4 GB)
FULL_CLIENT = 740                              # full client started headless (mini PC), not logged in

DISK_0712_FULL = 547                           # 347 MB /opt/Grok Bot + 200 MB pristine backup
DISK_110_FULL = 379                            # 379 MB extracted 1.1.0 Electron AppImage
DISK_110_EXTRACT = 7.4                         # 7.4 MB `grokbot-lite extract` pure-Node runtime (1.1.0)
DISK_0712_EXTRACT = 6.1                        # 6.1 MB `grokbot-lite extract` pure-Node runtime (0.71.2)

out = pathlib.Path(__file__).resolve().parent.parent / "docs" / "memory.png"
fig, (ax, ax2) = plt.subplots(1, 2, figsize=(13.2, 5.1), dpi=150, gridspec_kw={"width_ratios": [1.55, 1.05]})

# Left panel: Memory footprint
ax.barh(0, TUNED_V04_CGROUP, color="#16a34a", label="v0.4.0 tuned (cgroup)")
ax.text(
    TUNED_V04_CGROUP + 12,
    0,
    f"~{TUNED_V04_CGROUP} MB cgroup (PSS 139 MB)",
    va="center",
    fontsize=9.8,
    fontweight="bold",
    color="#15803d",
)

ax.barh(1, VPS["daemon"], color="#2f7ed8", label="daemon RSS (VPS fresh)")
ax.barh(1, VPS["supervisor"], left=VPS["daemon"], color="#8bbc21", label="supervisor RSS (VPS fresh)")
tot_vps = VPS["daemon"] + VPS["supervisor"]
ax.text(VPS["daemon"] / 2, 1, str(VPS["daemon"]), va="center", ha="center", color="white", fontsize=8.8)
ax.text(VPS["daemon"] + VPS["supervisor"] / 2, 1, str(VPS["supervisor"]), va="center", ha="center", color="white", fontsize=8.8)
ax.text(tot_vps + 12, 1, f"~{tot_vps} MB RSS", va="center", fontsize=9.8, fontweight="bold")

ax.barh(2, UNTUNED_28H, color="#d97706", label="untuned 28h run")
ax.text(UNTUNED_28H + 12, 2, f"~{UNTUNED_28H} MB (peak 1.4 GB)", va="center", fontsize=9.8, fontweight="bold", color="#b45309")

ax.barh(3, FULL_CLIENT, color="#c42525", label="full Electron client")
ax.text(FULL_CLIENT + 12, 3, f"~{FULL_CLIENT} MB", va="center", fontsize=9.8, fontweight="bold")

ax.set_yticks(
    [0, 1, 2, 3],
    [
        "grokbot-lite v0.4.0\n(tune + semi-space=4)",
        "2 GiB cloud VPS\n(v0.2.0 fresh)",
        "untuned 28h run\n(no V8 heap cap)",
        "full client\n(started headless)",
    ],
)
ax.set_xlim(0, FULL_CLIENT * 1.38)
ax.invert_yaxis()
ax.set_xlabel("Resident memory (MB) - lower is better")
ax.set_title("RAM Footprint (measured)", fontsize=12, fontweight="bold")
ax.grid(axis="x", alpha=0.3)
ax.legend(loc="upper right", fontsize=8.2, frameon=True, framealpha=0.93)

# Right panel: Disk footprint (Zero-Electron extract)
disk_vals = [DISK_0712_EXTRACT, DISK_110_EXTRACT, DISK_110_FULL, DISK_0712_FULL]
disk_colors = ["#16a34a", "#22c55e", "#64748b", "#94a3b8"]
disk_labels = [
    "extract 0.71.2\n(pure Node)",
    "extract 1.1.0\n(pure Node)",
    "1.1.0 AppImage\n(with Electron)",
    "0.71.2 + backup\n(with Electron)",
]
disk_notes = [
    "6.1 MB (-98.9%)",
    "7.4 MB (-98.0%)",
    "379 MB",
    "547 MB",
]
ax2.barh(range(4), disk_vals, color=disk_colors)
for i, (v, note) in enumerate(zip(disk_vals, disk_notes)):
    color = "#15803d" if i < 2 else "#334155"
    ax2.text(v + 12, i, note, va="center", fontsize=9.8, fontweight="bold", color=color)

ax2.set_yticks(range(4), disk_labels)
ax2.set_xlim(0, DISK_0712_FULL * 1.35)
ax2.invert_yaxis()
ax2.set_xlabel("Disk usage (MB) - lower is better")
ax2.set_title("Disk Footprint: Zero-Electron `extract`", fontsize=12, fontweight="bold")
ax2.grid(axis="x", alpha=0.3)

fig.text(
    0.01,
    0.01,
    "Measured on Ubuntu 24.04 amd64: 0.71.2 (2026-10-18 & 2026-12-01) & 1.1.0 (2026-12-01). "
    "v0.4.0 cgroup=103.6 MiB, PSS=139 MiB, RSS=194 MiB; pure-Node extract verified via `grok-bot-headless check --local`.",
    fontsize=7.3,
    color="#555555",
)
fig.tight_layout(rect=(0, 0.04, 1, 1))
fig.savefig(out)
print(out)
