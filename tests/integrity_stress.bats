#!/usr/bin/env bats
load helpers/common

setup() { setup_env; }
teardown() { teardown_env; }

@test "integrity: 16 MiB synthetic binary fix flips strictly 1 byte and restore returns identical sha256" {
  # Build a 16 MiB synthetic Electron-sized binary with the sentinel buried at 8 MiB
  python3 - "$GBL_BINARY" <<'PY'
import sys
sentinel = b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX"
wire = bytes([1, 9]) + b"010011011"
pad = b"\x00" * (8 * 1024 * 1024)
with open(sys.argv[1], "wb") as f:
    f.write(pad + sentinel + wire + pad)
PY
  chmod 0755 "$GBL_BINARY"
  local orig_sha
  orig_sha=$(sha256sum "$GBL_BINARY" | awk '{print $1}')

  run "$GBL" --yes fix
  [ "$status" -eq 0 ]

  local backup_dir="${GBL_BACKUP_DIR:-$HOME/.local/share/grok-bot-backup}"
  local backup
  backup=$(find "$backup_dir" -maxdepth 1 -type f ! -name '*.sha256' | head -n 1)
  [ -n "$backup" ]
  # Prove strictly 1 byte differs across the entire 16 MiB binary
  local diff_count
  diff_count=$(cmp -l "$backup" "$GBL_BINARY" | wc -l)
  [ "$diff_count" -eq 1 ]

  # Verify restore recovers exact original SHA-256
  run "$GBL" --yes restore
  [ "$status" -eq 0 ]
  local restored_sha
  restored_sha=$(sha256sum "$GBL_BINARY" | awk '{print $1}')
  [ "$restored_sha" = "$orig_sha" ]
}

@test "integrity: truncated wire header right after sentinel is rejected safely" {
  python3 - "$GBL_BINARY" <<'PY'
import sys
with open(sys.argv[1], "wb") as f:
    f.write(b"ELF" + b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX" + b"\x01")
PY
  chmod 0755 "$GBL_BINARY"
  local orig_sha
  orig_sha=$(sha256sum "$GBL_BINARY" | awk '{print $1}')

  run "$GBL" --yes fix
  [ "$status" -ne 0 ]
  [ "$(sha256sum "$GBL_BINARY" | awk '{print $1}')" = "$orig_sha" ]
}

@test "integrity: unsupported fuse wire version is refused without touching binary" {
  python3 - "$GBL_BINARY" <<'PY'
import sys
with open(sys.argv[1], "wb") as f:
    f.write(b"ELF" + b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX" + bytes([2, 9]) + b"010011011")
PY
  chmod 0755 "$GBL_BINARY"
  local orig_sha
  orig_sha=$(sha256sum "$GBL_BINARY" | awk '{print $1}')

  run "$GBL" --yes fix
  [ "$status" -ne 0 ]
  [ "$(sha256sum "$GBL_BINARY" | awk '{print $1}')" = "$orig_sha" ]
}

@test "integrity: missing binary path fails cleanly on read-fuse and fix" {
  rm -f "$GBL_BINARY"
  run "$GBL" read-fuse
  [ "$status" -ne 0 ]
  run "$GBL" --yes fix
  [ "$status" -ne 0 ]
}
