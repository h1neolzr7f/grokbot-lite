# 内存基准 / Memory benchmark

![memory chart](memory.png)

## 实测（measured）

### A. 阿里云轻量应用服务器（2 GiB VPS）

| 项目 | 数值 |
| --- | --- |
| 配置 | 2 vCPU，2 GiB（系统可见 1613 MB）+ 2 GB swap，x86_64，Ubuntu 24.04.2 LTS |
| 安装方式 | 官方 apt 源，`apt-get install --no-install-recommends grok-bot` → 0.71.2，约 350 MB，无额外依赖 |
| 运行方式 | 专用非 root 用户 `grokbot`（无 sudo）+ linger；Node 22（`/opt/node22`）；grokbot-headless 0.2.2 |
| 后台 RSS | **~122 MB**（同日复测 125–130 MB） |
| 监督进程 RSS | **~70 MB**（复测 75 MB） |
| **合计** | **~190 MB** |
| 整机 `free -m` | 安装前已用 **480 MB**；登录运行后已用 **544 MB**，可用 **1068 MB** |

> 为什么整机“已用”只涨了约 64 MB，而两个进程 RSS 加起来约 190 MB？
> RSS 包含与系统共享的页（libc 等），而这台机器有 swap，一部分冷页被换出（复测时 swap 用了约 220 MB，
> 其中也包括其他服务）。“已用”不含缓存与已换出的页。两个数字都是真的，只是口径不同。

### B. 小主机

| 项目 | 数值 |
| --- | --- |
| 配置 | 松下 CF-SV7，8 核，7.6 GB，Ubuntu 24.04.5 LTS，`multi-user.target` |
| 后台 RSS | **~120 MB**（复测 131 MiB） |
| 监督进程 RSS | **~78 MB**（复测 84 MiB） |
| 合计 | **~200 MB** |
| 完整客户端无界面启动 | **~740 MB**（所有 Electron 进程合计，且为未登录状态） |

### C. 28 小时长跑峰值、`v0.3.0 / v0.4.0 tune` 内存与零 Electron `extract` 磁盘实测（2026-12-01）

在 `v0.2.0` 的基础上，我们在小主机（8 核 / 7.6 GiB，Ubuntu 24.04.5，Grok Bot **1.1.0**）上做了连续 **28 小时长跑** 与 **v0.4.0 深度优化** 实测，发现了单次冷启动抽样看不出的关键现象：

- **未加 V8 堆上限时**：Node.js 默认堆顶高达数 GB、GC 偏懒，连续运行 28 小时后 cgroup 常驻内存涨至 **`428.7 MiB`**，**峰值冲到 `1.4 GiB`**（在 1–2 GB VPS 上足以触发 OOM！），同时走代理时每小时约 5 次 `ECONNRESET`。
- **v0.3.0 `grokbot-lite tune --profile 2gb --restart`**（`--max-old-space-size=384 --dns-result-order=ipv4first` + `MemoryHigh=450M` / `MemoryMax=768M`）：
  - 稳态 cgroup 常驻降至 **`118.4 MiB`**（峰值 `118.9 MiB`），RSS `215 MiB` / 真实独占物理内存 PSS `158 MiB`。
- **v0.4.0 `grokbot-lite tune --profile 2gb --restart`（新增 `--max-semi-space-size=4` 收紧 V8 新生代）**：
  - 同机热重启复测：supervisor `RSS 77 MiB (PSS 49 MiB)` + daemon `RSS 117 MiB (PSS 90 MiB)`，合计 **`RSS 194 MiB` / 真实 `PSS 139 MiB` / cgroup `103.6 MiB`**（`108,675,072 B`）——比未调优 28h 长跑直降 **75.8%**，比 `1.4 GiB` 峰值降 **92.8%**；
  - 所有工具权限与功能 **100% 不阉割**，`grok-bot-headless` 1.29s 一次建连，心跳续期 `ECONNRESET` 归零。
- **v0.4.0 零 Electron 纯 Node 抽取器 `grokbot-lite extract`（实测磁盘瘦身 -98%+）**：
  - **Grok Bot `0.71.2`**：`/opt/Grok Bot`（`347 MB`）+ 原版备份（`200 MB`）= **`547 MB`** → 抽取后仅 **`6.1 MB`**（**-98.9%**）；
  - **Grok Bot `1.1.0`**：解包后 Electron 目录 **`379 MB`** → 抽取后仅 **`7.4 MB`**（**-98.0%**）；
  - 两个抽取产物均通过 `grok-bot-headless check --local`（`compatible: true, daemonEntryPoint: verified`），完全不含 Electron 二进制、无需翻转 `RunAsNode` fuse、不再被 `apt upgrade` 破坏。

| 状态（同机实测 · Grok Bot 1.1.0） | cgroup 常驻 | RSS / 真实 PSS | 实测峰值 / 备注 |
| --- | --- | --- | --- |
| 未调优连续运行 28h | **428.7 MiB** | — | 峰值 **1.4 GiB**（1–2 GB VPS 易 OOM） |
| `v0.3.0 tune --profile 2gb` | **118.4 MiB** | 215 MiB / 158 MiB | 峰值 `118.9 MiB`，V8 384M 堆顶 + IPv4 优先 |
| **`v0.4.0 tune --profile 2gb`（含 `--max-semi-space-size=4`）** | **103.6 MiB** | **194 MiB / 139 MiB** | **直省 325 MiB**，1.29s 建连，全功能无损 |

| 磁盘占用对比（同机 `du -sh` 实测） | 原版（含 Electron） | `grokbot-lite extract` 纯 Node | 降幅 |
| --- | --- | --- | --- |
| Grok Bot `0.71.2`（含 200 MB 原版备份） | **547 MB**（应用 347 MB） | **6.1 MB** | **-98.9%**（相对应用 -98.2%） |
| Grok Bot `1.1.0`（解包 AppImage） | **379 MB** | **7.4 MB** | **-98.0%** |

### 方法

- RSS 来自 `/proc/<pid>/status` 的 `VmRSS`；**PSS 来自 `/proc/<pid>/smaps_rollup` 的 `Pss:`**（`grokbot-lite status --json` 中的 `pssKiB` / `totalPssKiB`，自动扣除共享页重复计数）；cgroup 内存来自 `systemctl --user show grok-bot-headless.service -p MemoryCurrent`。
- 整机数据来自 `free -m` 的 `used` 与 `available`；磁盘占用来自 `du -sh`。
- VPS 数据为 2026-10-18 实测；28h 长跑、v0.3.0/v0.4.0 `tune` 与 `extract` 磁盘数据均为 2026-12-01 同机实测。

### 局限

- 早期 `v0.2.0` VPS 基准只采了 RSS（含共享页）；`v0.4.0` 起 `status` 与 `status --json` 已原生同时报告 RSS 与去重后的 PSS。
- 后台执行命令时会派生 shell/子进程，那部分内存取决于你让它做什么，不在上表内。
- 完整客户端（740 MB）只在小主机上测过。

## 不同内存的机器怎么配（**估算 / estimates**，未实测）

| 机器内存 | 系统空闲（服务器版） | grokbot-lite | 留给你的工作负载 | 建议 |
| --- | --- | --- | --- | --- |
| **1 GB** | 150–250 MB | ~200 MB | ~500 MB | 能跑。**必须开 swap**（一键脚本会建议 2 GB）。适合 adb、脚本、轻量服务；不要再跑数据库。完整客户端基本跑不动。 |
| **2 GB**（已实测） | ~480 MB（云厂商镜像常带监控代理等） | ~190 MB | ~1 GB | 舒适。一个小型游戏服务端或 Web 服务 + SQLite 没问题；MongoDB/MySQL 建议限内存。 |
| **4 GB+** | 300–500 MB | ~200 MB | 3 GB+ | 随意：私服 + 数据库 + Docker。 |

经验法则：给 grokbot-lite 预留 **250 MB**（含波动），剩下的才是你的预算。

## 复现

```bash
grokbot-lite status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["daemon"]["rssKiB"], d["supervisor"]["rssKiB"])'
free -m
python3 scripts/gen-chart.py     # 修改脚本顶部的数字后重新生成 docs/memory.png
```

## Fuse 补丁与原子替换微基准（`make bench` / `scripts/bench-fuse.sh`）

在无 root 沙箱内构造合成 Electron 尺寸二进制，实测 `read-fuse` → `fix`（含原版备份 + SHA-256 校验 + 单字节翻转 + 原子 rename）→ `restore`（校验原哈希还原）耗时（Ubuntu 24.04 x86_64）：

| 合成二进制尺寸 | `read-fuse` | `fix`（备份 + SHA-256 + 原子替换） | `restore`（校验还原） |
| ---: | ---: | ---: | ---: |
| 16 MiB | 109 ms | 633 ms | 260 ms |
| 64 MiB | 289 ms | 1,840 ms | 859 ms |

> `tests/integrity_stress.bats` 同时用 `cmp -l` 验证 16 MiB 完整二进制在 `fix` 后严格仅翻转 `RunAsNode` 1 个字节，`restore` 后 SHA-256 与原始二进制完全一致。
