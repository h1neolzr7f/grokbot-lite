#!/usr/bin/env bash
# Reproducible microbenchmark for grokbot-lite fuse read / atomic patch / restore
# on synthetic Electron-sized binaries (16 MiB and 64 MiB).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GBL="$ROOT/bin/grokbot-lite"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

now_ms() { python3 -c 'import time; print(int(time.perf_counter()*1000))'; }

bench_size() {
  local mb="$1"
  local bin="$TMP/grok-bot-${mb}m"
  local bdir="$TMP/backup-${mb}m"
  mkdir -p "$bdir"
  python3 - "$bin" "$mb" <<'PY'
import sys
path, mb = sys.argv[1], int(sys.argv[2])
half = (mb * 1024 * 1024) // 2
sentinel = b"dL7pKGdnNz796PbbjQWNKmHXBZaB9tsX"
wire = bytes([1, 9]) + b"010011011"
chunk = b"\x00" * (1024 * 1024)
with open(path, "wb") as f:
    for _ in range(mb // 2): f.write(chunk)
    f.write(sentinel + wire)
    for _ in range(mb // 2): f.write(chunk)
PY
  chmod 0755 "$bin"

  export GBL_BINARY="$bin"
  export GBL_BACKUP_DIR="$bdir"
  export GBL_NO_SUDO=1
  export GBL_VERSION_OVERRIDE="bench-${mb}m"

  local t0 t1 t2 t3
  t0=$(now_ms)
  "$GBL" read-fuse >/dev/null
  t1=$(now_ms)
  "$GBL" --yes fix >/dev/null
  t2=$(now_ms)
  "$GBL" --yes restore >/dev/null
  t3=$(now_ms)

  printf "| %3d MiB | %6d ms | %6d ms | %6d ms |\n" "$mb" "$((t1-t0))" "$((t2-t1))" "$((t3-t2))"
}

echo "| Binary Size | read-fuse | atomic fix (+backup & sha256) | verified restore |"
echo "| ---: | ---: | ---: | ---: |"
bench_size 16
bench_size 64
