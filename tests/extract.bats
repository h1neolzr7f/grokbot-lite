#!/usr/bin/env bats
load helpers/common

setup() { setup_env; }
teardown() { teardown_env; }

# Build a synthetic valid Electron app.asar + app.asar.unpacked/dist/deps tree
make_fake_asar_tree() {
  local root=$1 ver=${2:-1.1.0}
  local res="$root/resources"
  mkdir -p "$res/app.asar.unpacked/dist/deps/demo-native"
  printf 'module.exports = { ok: true, tag: "demo-native-loaded" };\n' \
    >"$res/app.asar.unpacked/dist/deps/demo-native/index.js"
  printf '{"version":"%s"}\n' "$ver" \
    >"$res/app.asar.unpacked/dist/deps/runtime-deps-manifest.json"

  node - "$res/app.asar" "$ver" <<'NODE'
const fs = require('node:fs');
const [asarPath, ver] = process.argv.slice(2);
const pkgBuf = Buffer.from(JSON.stringify({ name: 'grok-bot', version: ver }) + '\n', 'utf8');
const mainBuf = Buffer.from(
  'const dep = require("demo-native"); console.log("DAEMON_OK:" + dep.tag);\n',
  'utf8'
);
const workerBuf = Buffer.from('module.exports = { worker: 1 };\n', 'utf8');

const header = {
  files: {
    'package.json': { size: pkgBuf.length, offset: '0' },
    dist: {
      files: {
        'local-exec-daemon': {
          files: {
            'main.cjs': { size: mainBuf.length, offset: String(pkgBuf.length) },
            'messages-worker.cjs': {
              size: workerBuf.length,
              offset: String(pkgBuf.length + mainBuf.length),
            },
          },
        },
      },
    },
  },
};
const jsonBuf = Buffer.from(JSON.stringify(header), 'utf8');
const pad = (4 - (jsonBuf.length % 4)) % 4;
const alignedLen = jsonBuf.length + pad;
const hdr = Buffer.alloc(16);
hdr.writeUInt32LE(4, 0);
hdr.writeUInt32LE(alignedLen + 8, 4);
hdr.writeUInt32LE(alignedLen + 4, 8);
hdr.writeUInt32LE(jsonBuf.length, 12);
fs.writeFileSync(asarPath, Buffer.concat([hdr, jsonBuf, Buffer.alloc(pad), pkgBuf, mainBuf, workerBuf]));
NODE
}

@test "extract: builds zero-Electron pure-Node runtime from app dir and resolves deps" {
  local src="$BATS_TEST_TMPDIR/fake-app"
  local dest="$BATS_TEST_TMPDIR/pure-runtime"
  make_fake_asar_tree "$src" "1.1.0"

  run "$GBL" extract --from "$src" --dest "$dest"
  [ "$status" -eq 0 ]
  [[ $output == *"extracted pure-Node runtime"* ]]
  [ -f "$dest/package.json" ]
  [ -f "$dest/daemon/main.cjs" ]
  [ -f "$dest/daemon/messages-worker.cjs" ]
  [ -x "$dest/grok-bot-wrapper" ]
  [ -L "$dest/node_modules/demo-native" ]
  [ ! -e "$dest/node_modules/runtime-deps-manifest.json" ]

  # Wrapper runs daemon script via Node and resolves symlinked deps
  run "$dest/grok-bot-wrapper" "$dest/daemon/main.cjs"
  [ "$status" -eq 0 ]
  [[ $output == *"DAEMON_OK:demo-native-loaded"* ]]

  # Wrapper rejects GUI invocation cleanly
  run "$dest/grok-bot-wrapper" --open-gui
  [ "$status" -ne 0 ]
  [[ $output == *"only supports local-exec daemon scripts"* ]]
}

@test "extract: accepts direct app.asar path and --dry-run writes nothing" {
  local src="$BATS_TEST_TMPDIR/fake-asar-only"
  local dest="$BATS_TEST_TMPDIR/dry-out"
  make_fake_asar_tree "$src" "0.71.2"

  run "$GBL" --dry-run extract --from "$src/resources/app.asar" --dest "$dest"
  [ "$status" -eq 0 ]
  [[ $output == *"[dry-run] extract grok-bot 0.71.2"* ]]
  [ ! -e "$dest" ]

  run "$GBL" extract --from "$src/resources/app.asar" --dest "$dest"
  [ "$status" -eq 0 ]
  grep -q '"0.71.2"' "$dest/package.json"
}

@test "extract --activate --restart wires environment and passes doctor in wrapper-node mode" {
  local src="$BATS_TEST_TMPDIR/fake-activate"
  make_fake_asar_tree "$src" "1.1.0"
  healthy_state
  export MOCK_PKG_VERSION=""

  run "$GBL" extract --from "$src" --activate --restart
  [ "$status" -eq 0 ]
  [[ $output == *"activated"* ]]
  [[ $output == *"check --local passed"* ]]
  grep -q "systemctl --user restart grok-bot-headless.service" "$MOCK_LOG"

  local envf="$HOME/.config/grok-bot-headless/environment"
  [ "$(stat -c '%a' "$envf")" = "600" ]
  grep -q '^GROK_BOT_BINARY="'"$HOME"'/.local/share/grokbot-lite/runtime/1.1.0/grok-bot-wrapper"$' "$envf"
  grep -q '^SAND_CLIENT_APP_VERSION="1.1.0"$' "$envf"

  # Unset GBL_BINARY so CLI picks GROK_BOT_BINARY from environment file
  unset GBL_BINARY
  run "$GBL" doctor
  [ "$status" -eq 0 ]
  [[ $output == *"[ OK ] version"*"1.1.0 (tested)"* ]]
  [[ $output == *"[ OK ] fuse"*"node-wrapper mode"* ]]

  # uninstall --purge cleans extracted runtime directory
  run "$GBL" --yes uninstall --purge
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.local/share/grokbot-lite/runtime" ]
}

@test "extract: fails cleanly on missing or invalid source" {
  run "$GBL" extract --from "$BATS_TEST_TMPDIR/nonexistent"
  [ "$status" -ne 0 ]
  [[ $output == *"source not found"* ]]

  mkdir -p "$BATS_TEST_TMPDIR/empty-dir"
  run "$GBL" extract --from "$BATS_TEST_TMPDIR/empty-dir"
  [ "$status" -ne 0 ]
  [[ $output == *"cannot locate resources/app.asar"* ]]
}
