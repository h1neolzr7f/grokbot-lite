#!/usr/bin/env bats
load helpers/common

setup() { setup_env; }
teardown() { teardown_env; }

@test "tune: auto profile selects 1gb / 2gb / 4gb based on host RAM" {
  export GBL_MEM_TOTAL_MB=1024
  run "$GBL" tune
  [ "$status" -eq 0 ]
  [[ $output == *"tuned (1gb)"* ]]
  grep -q 'NODE_OPTIONS="--max-old-space-size=256 --max-semi-space-size=4 --dns-result-order=ipv4first"' "$HOME/.config/grok-bot-headless/environment"
  grep -q '^MemoryHigh=320M$' "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf"
  grep -q '^MemoryMax=512M$' "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf"

  export GBL_MEM_TOTAL_MB=2048
  run "$GBL" tune
  [ "$status" -eq 0 ]
  [[ $output == *"tuned (2gb)"* ]]
  grep -q 'NODE_OPTIONS="--max-old-space-size=384 --max-semi-space-size=4 --dns-result-order=ipv4first"' "$HOME/.config/grok-bot-headless/environment"
  grep -q '^MemoryMax=768M$' "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf"

  export GBL_MEM_TOTAL_MB=8192
  run "$GBL" tune
  [ "$status" -eq 0 ]
  [[ $output == *"tuned (4gb)"* ]]
  grep -q 'NODE_OPTIONS="--max-old-space-size=768 --dns-result-order=ipv4first"' "$HOME/.config/grok-bot-headless/environment"
  grep -q '^MemoryMax=1536M$' "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf"
}

@test "tune: preserves existing environment keys, sets 0600, and backs up original once" {
  printf 'GROK_BOT_BINARY="/opt/Grok Bot/grok-bot"\nSAND_CLIENT_APP_VERSION="1.1.0"\n' >"$HOME/.config/grok-bot-headless/environment"
  run "$GBL" tune --profile 2gb --restart
  [ "$status" -eq 0 ]
  grep -q '^GROK_BOT_BINARY="/opt/Grok Bot/grok-bot"$' "$HOME/.config/grok-bot-headless/environment"
  grep -q '^SAND_CLIENT_APP_VERSION="1.1.0"$' "$HOME/.config/grok-bot-headless/environment"
  grep -q '^NODE_OPTIONS="--max-old-space-size=384 --max-semi-space-size=4 --dns-result-order=ipv4first"$' "$HOME/.config/grok-bot-headless/environment"
  [ "$(stat -c '%a' "$HOME/.config/grok-bot-headless/environment")" = "600" ]
  [ -f "$HOME/.config/grok-bot-headless/environment.pre-grokbot-lite" ]
  grep -q "systemctl --user daemon-reload" "$MOCK_LOG"
  grep -q "systemctl --user restart grok-bot-headless.service" "$MOCK_LOG"
}

@test "tune: custom limits, --semi-space-mb, --no-ipv4, and validation errors" {
  run "$GBL" tune --profile 2gb --heap-mb 300 --semi-space-mb 0 --mem-high 400 --mem-max 600 --no-ipv4
  [ "$status" -eq 0 ]
  grep -q '^NODE_OPTIONS="--max-old-space-size=300"$' "$HOME/.config/grok-bot-headless/environment"
  grep -q '^MemoryHigh=400M$' "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf"
  grep -q '^MemoryMax=600M$' "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf"

  run "$GBL" tune --profile 4gb --semi-space-mb 8
  [ "$status" -eq 0 ]
  grep -q '^NODE_OPTIONS="--max-old-space-size=768 --max-semi-space-size=8 --dns-result-order=ipv4first"$' "$HOME/.config/grok-bot-headless/environment"

  run "$GBL" tune --mem-high 800 --mem-max 500
  [ "$status" -ne 0 ]
  [[ $output == *"--mem-max must be >= --mem-high"* ]]

  run "$GBL" tune --profile bogus
  [ "$status" -ne 0 ]
}

@test "tune --dry-run touches nothing and --reset removes tuning cleanly" {
  run "$GBL" --dry-run tune --profile 2gb
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf" ]
  [ ! -e "$HOME/.config/grok-bot-headless/environment" ]

  "$GBL" tune --profile 2gb
  [ -f "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf" ]
  run "$GBL" tune --reset
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf" ]
  run grep -q '^NODE_OPTIONS=' "$HOME/.config/grok-bot-headless/environment"
  [ "$status" -ne 0 ]
}

@test "doctor & status --json reflect active tuning and warn on high combined RSS" {
  make_bin "$GBL_BINARY" 48 49 48
  "$GBL" --yes fix
  healthy_state
  "$GBL" tune --profile 2gb
  run "$GBL" doctor
  [ "$status" -eq 0 ]
  [[ $output == *"[ OK ] tuning"* ]]

  run "$GBL" status --json
  [ "$status" -eq 0 ]
  printf '%s' "$output" | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert d["tuning"]["applied"] is True, d["tuning"]
assert d["tuning"]["memoryHigh"] == "450M"
assert d["tuning"]["memoryMax"] == "768M"
assert "--max-old-space-size=384" in d["tuning"]["nodeOptions"]
assert d["tuning"]["totalRssKiB"] > 0
'

  export GBL_WARN_RSS_KIB=1
  run "$GBL" doctor
  [ "$status" -eq 1 ]
  [[ $output == *"[WARN] memory"* ]]
}

@test "1.1.0 node-wrapper mode & SAND_CLIENT_APP_VERSION are detected cleanly by doctor" {
  cat >"$GBL_BINARY" <<'W'
#!/bin/sh
exec node "$@"
W
  chmod +x "$GBL_BINARY"
  cat >"$HOME/.config/grok-bot-headless/environment" <<'E'
GROK_BOT_DAEMON_SCRIPT="/tmp/grok-bot-app/1.1.0/daemon/main.cjs"
SAND_CLIENT_APP_VERSION="1.1.0"
E
  export MOCK_PKG_VERSION=""
  healthy_state
  run "$GBL" doctor
  [ "$status" -eq 0 ]
  [[ $output == *"[ OK ] version"*"1.1.0 (tested)"* ]]
  [[ $output == *"[ OK ] fuse"*"node-wrapper mode"* ]]
  [[ $output == *"[ OK ] backup"*"node-wrapper mode"* ]]
}

@test "install applies tuning drop-in and uninstall cleans it up" {
  make_bin "$GBL_BINARY" 48 49 48
  : >"$HOME/.config/grok-bot-headless/credentials.json"
  export GBL_MEM_TOTAL_MB=2048
  run "$GBL" --yes install
  [ "$status" -eq 0 ]
  [ -f "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf" ]
  grep -q '^NODE_OPTIONS="--max-old-space-size=384 --max-semi-space-size=4 --dns-result-order=ipv4first"$' "$HOME/.config/grok-bot-headless/environment"

  run "$GBL" --yes uninstall --purge
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.config/systemd/user/grok-bot-headless.service.d/99-grokbot-lite-tune.conf" ]
}
