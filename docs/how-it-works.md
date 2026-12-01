# 原理 / How it works

## 问题

官方 Grok Bot Linux 客户端是 Electron 应用。远程执行命令靠包里自带的 `local-exec-daemon/main.cjs`。
[andreanjos/grokbot-headless](https://github.com/andreanjos/grokbot-headless) 用
`ELECTRON_RUN_AS_NODE=1 grok-bot main.cjs` 只启动这个后台，不开窗口、不需要显示服务器。

从 **0.71.2** 起，官方二进制关闭了 Electron 的 `RunAsNode` fuse：`ELECTRON_RUN_AS_NODE` 被忽略，
二进制按 GUI 应用启动，没有显示服务器就崩溃（上游 `check --local` 报缺显示服务器 + 段错误）。
退路要么是 Xvfb，要么是完整客户端（~740 MB）。

## Electron fuse 是什么

Electron 在二进制里留了一段“保险丝”区域（fuse wire），构建时决定某些能力开关：

```text
... "dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX" | 0x01 (wire 版本) | 0x09 (fuse 数量) | '0' '1' '0' '0' '1' '1' '0' '1' '1'
                32 字节 sentinel                                              ^ 第 0 位 = RunAsNode
```

每个 fuse 一个字节：`'0'`=关，`'1'`=开，`'r'`=已移除，`0x90`=继承默认值。
（定义见 `@electron/fuses` 源码 `constants.js` / `config.js`。）

## grokbot-lite 做了什么

```mermaid
flowchart LR
    A["grok-bot 二进制"] --> B["grep -obaF 查找唯一 sentinel"]
    B -->|0 个或多个| X["拒绝修改并退出"]
    B -->|唯一命中| C["解析 Wire v1 + RunAsNode 状态"]
    C -->|REMOVED / 版本不符| X
    C -->|DISABLED / INHERIT| D["备份原文件 + SHA-256 落盘"]
    D --> E["用户态副本单字节翻转为 '1' + 校验其余 fuse 不变"]
    E --> F["install 同目录临时文件 + mv 原子替换"]
    F --> G["ELECTRON_RUN_AS_NODE=1 无头守护运行 (~190MB)"]
```

1. 用 `grep -obaF` 找到**唯一**的 sentinel（找不到或多于一个都拒绝）。
2. 读出 wire，确认版本为 1、RunAsNode 是 `'0'`（或继承）而不是 `'r'`。
3. 备份原版并校验 sha256。
4. 在用户目录里的副本上把那**一个字节**改成 `'1'`，重新读取并确认其它 fuse 全部不变。
5. `sudo install` 到同目录临时文件 → `sudo mv` 原子替换。
6. 监督进程照旧用 `ELECTRON_RUN_AS_NODE=1` 拉起后台，现在它会以纯 Node 模式运行。

之后：
- `grokbot-lite-doctor.timer` 每 15 分钟以普通用户身份检查一次，fuse 被 `apt upgrade` 重置时记日志并通知；加 `--auto-heal` 还可在守护进程死掉或心跳超时（默认 `> 300s`）时自动重启自愈。
- 可选 apt 钩子在每次 dpkg 运行后打印提醒。
- `grokbot-lite fix --restart` 一条命令恢复（会先为新版本做新备份）。

## 进阶架构：零 Electron 纯 Node 运行时（`v0.4.0 extract`）

在实测剖析官方 `app.asar` 后发现，远程执行守护进程 `dist/local-exec-daemon/main.cjs` 并不依赖 Electron 的 Chromium 渲染进程或 GUI API，它真正需要的只是：
1. `app.asar` 内的 `package.json` 与 `dist/local-exec-daemon/*`（约 `3.6 MB`）；
2. `app.asar.unpacked/dist/deps/*` 下的运行时原生依赖（约 `2.7–4.1 MB`）；
3. 系统已有的 `Node.js >= 20`。

`grokbot-lite extract` 内置了一个**零外部依赖的 Node ASAR 二进制解析器**，可以直接从已安装目录、`app.asar`、`.deb` 或 `.AppImage` 中抽出上述文件（合计仅 **6.1–7.4 MB**），把 `deps/*` 软链到 `node_modules/`，再生成一个几十字节的 `grok-bot-wrapper`：

```text
[官方安装目录 / .deb / .AppImage (~350–550 MB)]
          │  grokbot-lite extract --activate --restart
          ▼
~/.local/share/grokbot-lite/runtime/<ver>/  (仅 6.1–7.4 MB)
 ├── daemon/main.cjs (+ worker)
 ├── deps/ + node_modules/ -> ../deps/*
 ├── package.json
 └── grok-bot-wrapper  ──► 直接 exec node "$@"（仅放行 .cjs/.js/.mjs/-e）
```

与 1 字节 fuse 补丁路线相比，**零 Electron `extract` 模式**：
- **彻底告别 Electron 二进制**（磁盘占用减少 **98%+**，不再需要 200 MB 原版备份）；
- **零二进制补丁、零 root / sudo、免疫 `apt upgrade` 重置 fuse**；
- `grokbot-lite doctor` 与 `grok-bot-headless check --local` 均原生支持。

## 文件位置

| 路径 | 作用 |
| --- | --- |
| `~/.local/bin/grokbot-lite` | CLI（单文件 bash） |
| `~/.local/share/grokbot-lite/runtime/<版本>/` | `extract` 生成的零 Electron 纯 Node 运行时（6–8 MB） |
| `~/.local/share/grok-bot-backup/grok-bot.<版本>` (+`.sha256`) | 原版备份（fuse 模式） |
| `~/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf` | `tune` 生成的 systemd 内存/OOM/日志护栏 |
| `~/.config/systemd/user/grokbot-lite-doctor.{service,timer}` | 定时体检 |
| `~/.config/grokbot-lite/config` | 可选，例如 `GBL_NOTIFY_CMD=...` |
| `~/.local/state/grokbot-lite/` | `doctor --notify` 的日志与上次状态 |
| `/etc/apt/apt.conf.d/99grokbot-lite` + `/usr/local/lib/grokbot-lite/` | 可选 apt 钩子（root 拥有） |

**一键安装（服务器模式）额外使用：**

| 路径 | 作用 |
| --- | --- |
| `/usr/local/bin/grokbot-lite` | CLI（root 与服务用户共用） |
| `/etc/grokbot-lite.conf` | `GBL_SERVICE_USER`、`GBL_BACKUP_DIR`（CLI 只解析不执行） |
| `/var/lib/grokbot-lite/backup/` | 原版备份（服务用户可读，便于 doctor 校验） |
| `/home/grokbot/` | 服务用户：监督进程、凭据（0600）、systemd 用户单元 |
| `/opt/node22/` | 仅当系统 Node < 20 时安装（带 `.installed-by-grokbot-lite` 标记） |
| `/usr/share/keyrings/grok-bot.gpg`、`/etc/apt/sources.list.d/grok-bot.sources` | 官方 apt 源（包安装后会自行维护 sources 文件） |
| `/var/log/grokbot-lite-install.log` | 安装日志（0600） |
