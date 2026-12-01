#!/usr/bin/env python3
"""Generate docs/memory.png from the MEASURED numbers in docs/benchmark.md.

Left:  Memory footprint comparison:
       - v0.3.0 tuned (`grokbot-lite tune --profile 2gb`, 1.1.0, steady-state)
       - v0.2.0 fresh startup on 2 GiB Aliyun VPS (0.71.2)
       - Untuned 28h long-run bloat without V8 heap cap (429 MB steady, 1.4 GB peak)
       - Full Electron client started headless (~740 MB)
Right: Whole-machine "used" memory on a 2 GiB Aliyun lightweight VPS before and
       after installing (free -m).
Re-run after updating the numbers:  python3 scripts/gen-chart.py
"""
import pathlib

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

# --- measured (see docs/benchmark.md) -----------------------------------------
TUNED_V03 = 118                                # mini PC, 1.1.0, v0.3.0 `tune --profile 2gb` (peak 119 MB)
VPS = {"daemon": 122, "supervisor": 70}        # Aliyun lightweight, 2 vCPU / 2 GiB, 0.71.2 fresh
UNTUNED_28H = 429                              # mini PC, 1.1.0, 28h continuous run without `tune` (peak 1.4 GB)
FULL_CLIENT = 740                              # full client started headless (mini PC), not logged in
VPS_TOTAL, VPS_USED_BEFORE, VPS_USED_AFTER = 1613, 480, 544

out = pathlib.Path(__file__).resolve().parent.parent / "docs" / "memory.png"
fig, (ax, ax2) = plt.subplots(1, 2, figsize=(12.4, 4.9), dpi=150, gridspec_kw={"width_ratios": [2.3, 1]})

ax.barh(0, TUNED_V03, color="#16a34a", label="v0.3.0 tuned (cgroup)")
ax.text(TUNED_V03 + 10, 0, f"~{TUNED_V03} MB (peak 119 MB)", va="center", fontsize=10.5, fontweight="bold", color="#15803d")

ax.barh(1, VPS["daemon"], color="#2f7ed8", label="local-exec daemon (fresh)")
ax.barh(1, VPS["supervisor"], left=VPS["daemon"], color="#8bbc21", label="supervisor (fresh)")
tot_vps = VPS["daemon"] + VPS["supervisor"]
ax.text(VPS["daemon"] / 2, 1, str(VPS["daemon"]), va="center", ha="center", color="white", fontsize=9)
ax.text(VPS["daemon"] + VPS["supervisor"] / 2, 1, str(VPS["supervisor"]), va="center", ha="center", color="white", fontsize=9)
ax.text(tot_vps + 10, 1, f"~{tot_vps} MB", va="center", fontsize=10.5, fontweight="bold")

ax.barh(2, UNTUNED_28H, color="#d97706", label="untuned 28h long-run")
ax.text(UNTUNED_28H + 10, 2, f"~{UNTUNED_28H} MB (peak 1.4 GB)", va="center", fontsize=10.5, fontweight="bold", color="#b45309")

ax.barh(3, FULL_CLIENT, color="#c42525", label="full Electron client")
ax.text(FULL_CLIENT + 10, 3, f"~{FULL_CLIENT} MB", va="center", fontsize=10.5, fontweight="bold")

ax.set_yticks(
    [0, 1, 2, 3],
    [
        "grokbot-lite v0.3.0\n(with `tune`, steady)",
        "2 GiB cloud VPS\n(v0.2.0 fresh)",
        "untuned 28h run\n(no V8 heap cap)",
        "full client\n(started headless)",
    ],
)
ax.set_xlim(0, FULL_CLIENT * 1.32)
ax.invert_yaxis()
ax.set_xlabel("Resident memory (MB) - lower is better")
ax.set_title("Grok Bot remote-exec footprint (measured)", fontsize=12)
ax.grid(axis="x", alpha=0.3)
ax.legend(loc="upper right", fontsize=8.5, frameon=True, framealpha=0.92)

ax2.bar(["before", "after"], [VPS_USED_BEFORE, VPS_USED_AFTER], color=["#999999", "#2f7ed8"])
ax2.axhline(VPS_TOTAL, color="#c42525", linestyle="--", linewidth=1)
ax2.text(-0.4, VPS_TOTAL - 90, f"total {VPS_TOTAL} MB", color="#c42525", fontsize=9)
for x, v in enumerate([VPS_USED_BEFORE, VPS_USED_AFTER]):
    ax2.text(x, v + 25, f"{v} MB", ha="center", fontsize=10, fontweight="bold")
ax2.set_ylim(0, VPS_TOTAL * 1.08)
ax2.set_ylabel("machine memory used (free -m)")
ax2.set_title("2 GiB VPS: whole machine", fontsize=12)
ax2.grid(axis="y", alpha=0.3)

fig.text(
    0.01,
    0.01,
    "Measured on Ubuntu 24.04 amd64: 0.71.2 (2026-10-18) & 1.1.0 (2026-12-01, before/after `grokbot-lite tune --profile 2gb`). "
    "VPS has 2 GB swap; 'used' excludes cache and swapped pages.",
    fontsize=7,
    color="#555555",
)
fig.tight_layout(rect=(0, 0.04, 1, 1))
fig.savefig(out)
print(out)
