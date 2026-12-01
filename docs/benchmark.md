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

### C. 28 小时长跑峰值与 `v0.3.0 tune` 低内存护栏实测（2026-12-01）

在 `v0.2.0` 的基础上，我们在小主机（8 核 / 7.6 GiB，Ubuntu 24.04.5，Grok Bot **1.1.0**）上做了连续 **28 小时长跑** 追踪，发现了一个单次冷启动抽样看不出的关键现象：

- **未加 V8 堆上限时**：Node.js 默认堆顶高达数 GB、GC 偏懒，连续运行 28 小时后 cgroup 常驻内存涨至 **`428.7 MiB`**，**峰值冲到 `1.4 GiB`**（在 1–2 GB VPS 上足以触发 OOM！），同时走代理时每小时约 5 次 `ECONNRESET`。
- **开启 `grokbot-lite tune --profile 2gb --restart` 后**（`NODE_OPTIONS="--max-old-space-size=384 --dns-result-order=ipv4first"` + `MemoryHigh=450M` / `MemoryMax=768M` / `OOMScoreAdjust=200` / `Nice=5` / 日志限流）：
  - 启动落回 **`101.7 MiB`**，稳定运行 16+ 分钟后常驻仅 **`118.4 MiB`（峰值 `118.9 MiB`）**——比未调优长跑直降 **72%**，比 `v0.2.0` 初始 ~200 MB 再压低约 **40%**；
  - 所有工具权限与功能 **100% 不阉割**，叠加 `--dns-result-order=ipv4first` 后 16+ 分钟心跳续期 `ECONNRESET` 归零（~1.0s 一次连上）。

| 状态（同机实测 · Grok Bot 1.1.0） | 常驻内存（cgroup） | 实测峰值 | 备注 |
| --- | --- | --- | --- |
| 未调优连续运行 28h | **428.7 MiB** | **1.4 GiB** | Node 默认懒 GC，1–2 GB VPS 存在 OOM 风险 |
| **`grokbot-lite tune --profile 2gb`** | **118.4 MiB** | **118.9 MiB** | V8 384M 堆顶 + IPv4 优先 + systemd 护栏，**直省 310 MiB** |

### 方法

- RSS 来自 `ps -o rss` / `/proc/<pid>/status` 的 `VmRSS`；`grokbot-lite status --json` 中的 `daemon.rssKiB`、`supervisor.rssKiB`。
- 整机数据来自 `free -m` 的 `used` 与 `available`。
- 全部是 **2026-10-18 的单次抽样**，不是长期统计；没有测峰值。

### 局限

- RSS 会重复计算共享页；更精确可以用 `smem -k` 看 PSS。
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
