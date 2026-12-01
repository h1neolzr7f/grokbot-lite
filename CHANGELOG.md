# Changelog

格式参考 [Keep a Changelog](https://keepachangelog.com/)，版本号遵循 [SemVer](https://semver.org/)。

## [0.4.0] - 2026-12-01

### Added
- **零 Electron 纯 Node 运行时抽取器 `grokbot-lite extract`（磁盘直降 98%+）**：
  - 内置零外部依赖的 Node ASAR 二进制解析器，支持从官方安装目录、`app.asar`、`.deb` 或 `.AppImage` 中提取 `package.json`、`dist/local-exec-daemon/*` 与 `app.asar.unpacked/dist/deps/*`；
  - 自动生成 `node_modules/` 软链与仅放行 daemon 脚本的 `grok-bot-wrapper`；支持 `--activate --restart` 一键写入 `0600` `environment` 并触发 `check --local` 自检；
  - 彻底摆脱 Electron 二进制、无需修改 `RunAsNode` fuse、无需 root/sudo、免疫 `apt upgrade` 重置；`uninstall --purge` 会一并清理。
- **一键出口代理管理 `grokbot-lite proxy <URL|off|status> [--test] [--restart]`**：
  - 面向受限网络/国内 VPS 场景，原子写入/清空 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` / `NO_PROXY`；
  - 输出与 `status --json` 自动对 `user:pass@` 脱敏为 `***@`；`--test` 支持 `curl` 实测后端连通性与延迟；`install.sh` 同步新增 `--proxy URL`。
- **一键日志查看 `grokbot-lite logs [-n N] [-f] [--since SPEC]`**：
  - 封装 `journalctl --user -u grok-bot-headless.service`，root 下自动切服务用户执行。
- **自愈体检 `grokbot-lite doctor --auto-heal`**：
  - 当 systemd 服务处于 `active` 但守护进程已死或心跳超时（默认 `> 300s`，可由 `GBL_STALE_HEARTBEAT_SEC` 调整）时自动重启服务，记录 `doctor.log` 并触发 `logger` / `GBL_NOTIFY_CMD`。
- **真实物理内存 PSS 遥测**：
  - 从 `/proc/<pid>/smaps_rollup` 读取去重后的 `Pss:`，`status` 与 `status --json` 同时展示 `rssKiB` / `pssKiB` / `tuning.totalPssKiB`。
- **`grokbot-lite tune` 升级 `--semi-space-mb N`**：
  - `1gb` / `2gb` 档位默认追加 `--max-semi-space-size=4` 收紧 V8 新生代内存（`4gb` 档位默认关闭，支持 `--semi-space-mb 0` 手动关闭）。
- 新增 `tests/extract.bats` 与 `tests/ops.bats`（合并 16 MiB 二进制完整性压测后，自动化测试总数扩至 **78 个 BATS 测试**，且 `make lint` 覆盖所有 `tests/*.bats`）。

### Verified
- Ubuntu 24.04.5 amd64 实测 `grokbot-lite extract`：
  - Grok Bot `0.71.2`：`347 MB` 应用（含备份 `547 MB`）→ **`6.1 MB`**（**-98.9%**），`grok-bot-headless check --local` 通过；
  - Grok Bot `1.1.0`：`379 MB` 解包目录 → **`7.4 MB`**（**-98.0%**），`grok-bot-headless check --local` 通过。
- Ubuntu 24.04.5 amd64 实测 `v0.4.0 tune --profile 2gb --restart`（新增 `--max-semi-space-size=4`）：
  - 合计内存由 `v0.3.0` 的 `RSS 215 MiB / PSS 158 MiB / cgroup 126.1 MiB` 进一步降至 **`RSS 194 MiB / PSS 139 MiB / cgroup 103.6 MiB`**（对比未调优 28h 长跑 `428.7 MiB` 直降 **75.8%**，对比 `1.4 GiB` 峰值降 **92.8%**）。
- 全量验证 `make lint test`（78/78 BATS + `shellcheck` 0 警告）与 `make crosscheck`（12/12 与官方 `@electron/fuses@2` 完全一致）。

## [0.3.0] - 2026-12-01

### Added
- **新命令 `grokbot-lite tune`（低内存与抗长跑稳定性护栏）**：
  - 自动按整机内存分档（`--profile auto|1gb|2gb|4gb`，支持 `--heap-mb` / `--mem-high` / `--mem-max` / `--no-ipv4` / `--reset` / `--restart`）；
  - 原子写入 `NODE_OPTIONS="--max-old-space-size=<N> --dns-result-order=ipv4first"` 至 `$GBL_SUPERVISOR_CONFIG/environment`（保留其余配置、`0600` 权限、首次自动留 `.pre-grokbot-lite` 备份）；
  - 写入 systemd 用户级 drop-in `99-grokbot-lite-tune.conf`（`MemoryHigh` / `MemoryMax` / `OOMScoreAdjust=200` / `Nice=5` / `StartLimitIntervalSec=0` / `Restart=always` / 日志速率限制）；
  - 已无缝集成进 `install.sh`（支持 `--tune-profile` / `--no-tune`）、`grokbot-lite install` 与 `grokbot-lite uninstall`（卸载自动清理）。
- **Grok Bot `1.1.0`（Electron 43.8.9）官方兼容**：
  - `TESTED_VERSIONS` 与 `compat/versions.yaml` 纳入 `1.1.0`；
  - 支持读取 `SAND_CLIENT_APP_VERSION` 作为版本号回退（兼容 AppImage / 解包版）；
  - 识别无 root Node wrapper 启动模式（`wrapper-node`）与 `grok-bot-app/<ver>/daemon/main.cjs` 进程路径，不再在 `doctor` 误报缺失 fuse 哨兵。
- **状态与体检增强**：`status --json` 新增 `tuning` 与 `totalRssKiB` 字段；`doctor` 展示护栏状态并在合计 RSS 偏高（默认 `≥ 380 MiB`）时提示 `grokbot-lite tune --restart`。
- 新增 `tests/tune.bats` 自动化测试套件。

### Verified
- Ubuntu 24.04.5 amd64（松下 CF-SV7 小主机）实测 Grok Bot `1.1.0`：`grokbot-lite tune --profile 2gb --restart` 将 28 小时未调优长跑内存从 **`428.7 MiB`（峰值 `1.4 GiB`）** 压降至 **`118.4 MiB`（峰值 `118.9 MiB`）**，16+ 分钟心跳零 `ECONNRESET`，全功能无损。

## [0.2.0] - 2026-10-18

### Added
- **一键安装器 `install.sh`**（`curl … | sudo bash`）：面向 1–2 GB 无桌面云服务器。环境检测（系统/架构/内存/磁盘/systemd/root）、
  可选 swap、官方 apt 源 + `--no-install-recommends`、Node 22 到 `/opt/node22`（sha256 校验、镜像回退）、专用非 root 用户 + linger、
  备份 + 只翻转 RunAsNode、固定版本的 grokbot-headless、醒目登录框 + 终端二维码 + 倒计时、`policy ask`、体检与成功总结。
  支持 `--yes`、`--switch-account`、`--uninstall`、`--no-login`、`--dry-run`、`--log`；可重复运行；中文错误提示附修复方法。
- CLI：`switch-account`；root 下 `doctor`/`status`/`switch-account` 自动以服务用户执行；`/etc/grokbot-lite.conf`；
  `fix`/`restore` 可在 root 下运行；备份与线上二进制的“只差 RunAsNode 一个字节”校验；非 sudo 组用户跳过 sudo 探测。
- 文档：新手教程（从买服务器到连上）、新手 FAQ、VPS 实测基准与新图表、VPS 安全设计、VPS 场景。
- 16 个安装器 bats 测试。

### Docs
- 定位改为首要叙事：**让 Grok Bot 在无图形界面 Linux 服务器上可运行**，轻量化（~190 MB）为第二点；中英文 README 标题与“为什么需要它”已对齐。
- README 顶部加入 CI/许可证/平台徽章、非官方与“风险自负”声明，以及“已实测 / 尚未测试”表格和兼容性反馈入口。
- 安装命令中的仓库占位符替换为 `h1neolzr7f/grokbot-lite`。

### Verified
- 阿里云轻量 2 GiB（Ubuntu 24.04.2）与小主机（Ubuntu 24.04.5）上只读运行 `doctor`、`status --json`、`read-fuse`、`detect.sh`。
  注意：`install.sh` 本身尚未在全新机器上端到端运行过（VPS 是按同样流程手工搭建的）。

## [0.1.0] - 2026-10-18

### Added
- `grokbot-lite` 单文件 CLI：`install`、`doctor`、`status --json`、`fix`、`restore`、`uninstall`、
  `read-fuse`、`install-timer`、`install-apt-hook`、`apt-check`。
- 原生 fuse wire 读写（纯 bash），只修改 RunAsNode 一个字节；备份 + sha256 校验；原子替换。
- systemd 用户定时器 `grokbot-lite-doctor.timer`（状态变化时通过 journal / `logger` / `notify-send` /
  `GBL_NOTIFY_CMD` 通知）。
- 只提醒的 apt `DPkg::Post-Invoke` 钩子。
- `compat/versions.yaml` + `compat/detect.sh`；0.30.0（上游）与 0.71.2（本项目实测）。
- 内存基准文档与图表、安全设计、适用场景文档。
- bats 测试（全部使用 mock，不需要真实二进制）与 GitHub Actions CI（shellcheck + bats + @electron/fuses 交叉验证）。

### Verified
- Ubuntu 24.04.5 amd64、grok-bot 0.71.2（Electron 42.1.0）：只读运行 `doctor` / `status --json` /
  `read-fuse` / `detect.sh`，确认线上二进制与备份仅差 RunAsNode 一个字节。
