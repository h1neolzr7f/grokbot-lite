#!/usr/bin/env bats
load helpers/common

setup() { setup_env; }
teardown() { teardown_env; }

@test "proxy: configures URL, redacts credentials in stdout & status --json, and clears cleanly" {
  local secret_url="http://alice:supersecret99@127.0.0.1:7897"
  run "$GBL" proxy "$secret_url" --restart
  [ "$status" -eq 0 ]
  [[ $output == *"http://***@127.0.0.1:7897"* ]]
  [[ $output != *"supersecret99"* ]]
  [[ $output != *"alice"* ]]
  grep -q "systemctl --user restart grok-bot-headless.service" "$MOCK_LOG"

  local envf="$HOME/.config/grok-bot-headless/environment"
  [ "$(stat -c '%a' "$envf")" = "600" ]
  grep -q '^HTTPS_PROXY="http://alice:supersecret99@127.0.0.1:7897"$' "$envf"
  grep -q '^NO_PROXY="localhost,127.0.0.1,::1"$' "$envf"

  run "$GBL" proxy status
  [ "$status" -eq 0 ]
  [[ $output == *"http://***@127.0.0.1:7897"* ]]
  [[ $output != *"supersecret99"* ]]

  make_bin "$GBL_BINARY" 48 49 48
  healthy_state
  run "$GBL" status --json
  [ "$status" -eq 0 ]
  [[ $output != *"supersecret99"* ]]
  printf '%s' "$output" | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert d["proxy"]["configured"] is True
assert d["proxy"]["url"] == "http://***@127.0.0.1:7897", d["proxy"]
assert isinstance(d["supervisor"]["pssKiB"], int) and d["supervisor"]["pssKiB"] >= 0
assert isinstance(d["daemon"]["pssKiB"], int) and d["daemon"]["pssKiB"] >= 0
assert isinstance(d["tuning"]["totalPssKiB"], int)
'

  run "$GBL" proxy off --restart
  [ "$status" -eq 0 ]
  [[ $output == *"proxy cleared"* ]]
  run grep -q '^HTTPS_PROXY=' "$envf"
  [ "$status" -ne 0 ]
}

@test "proxy: rejects invalid schemes and --test probes via mocked curl" {
  run "$GBL" proxy "ftp://127.0.0.1:21"
  [ "$status" -ne 0 ]
  [[ $output == *"URL must start with"* ]]

  cat >"$MOCKBIN/curl" <<'M'
#!/usr/bin/env bash
echo "curl $*" >>"$MOCK_LOG"
printf '200 0.142'
M
  chmod +x "$MOCKBIN/curl"

  run "$GBL" proxy "socks5h://bob:pw@127.0.0.1:1080" --test
  [ "$status" -eq 0 ]
  [[ $output == *"probe ok"* ]]
  [[ $output == *"HTTP 200"* ]]
  [[ $output == *"socks5h://***@127.0.0.1:1080"* ]]
  [[ $output != *"bob:pw"* ]]
}

@test "logs: forwards flags to journalctl and validates --lines" {
  cat >"$MOCKBIN/journalctl" <<'M'
#!/usr/bin/env bash
echo "journalctl $*" >>"$MOCK_LOG"
echo "MOCK_LOG_LINE"
M
  chmod +x "$MOCKBIN/journalctl"

  run "$GBL" logs -n 15 --since "1 hour ago"
  [ "$status" -eq 0 ]
  [[ $output == *"MOCK_LOG_LINE"* ]]
  grep -q 'journalctl --user -u grok-bot-headless.service -n 15 --no-pager --since 1 hour ago' "$MOCK_LOG"

  run "$GBL" logs -n bogus
  [ "$status" -ne 0 ]
  [[ $output == *"must be a positive integer"* ]]
}

@test "doctor --auto-heal: restarts supervisor on stale heartbeat and stays quiet when healthy" {
  make_bin "$GBL_BINARY" 48 49 48
  "$GBL" --yes fix
  healthy_state

  # Healthy: --auto-heal must NOT restart
  : >"$MOCK_LOG"
  run "$GBL" doctor --auto-heal
  [ "$status" -eq 0 ]
  run grep -q "systemctl --user restart" "$MOCK_LOG"
  [ "$status" -ne 0 ]

  # Stale heartbeat (> 300s): --auto-heal MUST restart, log, and notify
  touch -d '10 minutes ago' "$HOME/.local/share/grok-bot-headless/local-exec-supervisor.json"
  local alert="$BATS_TEST_TMPDIR/heal.alert"
  export GBL_NOTIFY_CMD="cat > '$alert'"
  : >"$MOCK_LOG"

  run "$GBL" doctor --auto-heal
  [ "$status" -eq 1 ]
  grep -q "systemctl --user restart grok-bot-headless.service" "$MOCK_LOG"
  grep -q "auto_heal=stale supervisor heartbeat" "$HOME/.local/state/grokbot-lite/doctor.log"
  [ -s "$alert" ]
  grep -q "auto-healed" "$alert"
}

@test "install.sh: accepts --proxy flag in --dry-run mode" {
  local stub="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$stub"
  cat >"$stub/apt-get" <<'M'
#!/usr/bin/env bash
exit 0
M
  cat >"$stub/dpkg-query" <<'M'
#!/usr/bin/env bash
[[ $* == *Status* ]] && echo "install ok installed" || echo "0.71.2"
M
  cat >"$stub/id" <<'M'
#!/usr/bin/env bash
if [[ $1 == -u ]]; then echo 1001; elif [[ $1 == -nG ]]; then echo grokbot; else exit 0; fi
M
  cat >"$stub/getent" <<'M'
#!/usr/bin/env bash
echo "grokbot:x:1001:1001::/home/grokbot:/bin/bash"
M
  cat >"$stub/loginctl" <<'M'
#!/usr/bin/env bash
echo "yes"
M
  cat >"$stub/runuser" <<'M'
#!/usr/bin/env bash
echo "runuser $*" >>"$MOCK_LOG"
M
  chmod +x "$stub"/*

  run env PATH="$stub:$PATH" GBL_TEST_AS_ROOT=1 GBL_SYSTEMD_RUNDIR="$BATS_TEST_TMPDIR" \
    GBL_LOG="$BATS_TEST_TMPDIR/inst.log" GBL_MIN_DISK_MB=0 \
    bash "$REPO_ROOT/install.sh" --dry-run --yes --no-login --proxy "http://127.0.0.1:7897"
  [ "$status" -eq 0 ]
  [[ $output == *"已配置出口代理"* ]]
  grep -q "proxy http://127.0.0.1:7897" "$BATS_TEST_TMPDIR/inst.log"
}
