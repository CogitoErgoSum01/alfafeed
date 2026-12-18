#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
EMU="${ALFAFEED_KO_EMULATOR:-}"
if [ -z "$EMU" ] || [ ! -x "$EMU" ]; then
    echo "ALFAFEED_KO_EMULATOR must point at the KOReader emulator AppImage" >&2
    exit 2
fi

PORT="${ALFAFEED_E2E_PORT:-18765}"
SB="$(mktemp -d "${TMPDIR:-/tmp}/alfafeed-e2e.XXXXXX")"
HOME_DIR="$SB/home"
mkdir -p "$HOME_DIR/plugins" "$HOME_DIR/.config"
ln -s "$HOME_DIR" "$HOME_DIR/.config/koreader"
cp -r "$ROOT/alfafeed.koplugin" "$HOME_DIR/plugins/alfafeed.koplugin"
cp -r "$ROOT/tests/e2e/driver.koplugin" "$HOME_DIR/plugins/e2e_driver.koplugin"

cat > "$HOME_DIR/plugins/e2e_driver.koplugin/e2e_config.lua" <<EOF
return {
    news_dir = "$SB/news",
    feed1_url = "http://127.0.0.1:$PORT/feed1.xml",
    feed2_url = "http://127.0.0.1:$PORT/feed2.xml",
    result_path = "$HOME_DIR/result.txt",
}
EOF

python3 "$ROOT/tests/e2e/server.py" "$PORT" >"$SB/server.log" 2>&1 &
SRV=$!
cleanup() {
    kill "$SRV" 2>/dev/null
    if [ "${ALFAFEED_E2E_KEEP:-}" != "1" ]; then
        rm -rf "$SB"
    else
        echo "sandbox kept: $SB"
    fi
}
trap cleanup EXIT

for _ in $(seq 1 50); do
    if python3 -c "import urllib.request,sys; urllib.request.urlopen(sys.argv[1], timeout=2)" "http://127.0.0.1:$PORT/feed1.xml" 2>/dev/null; then
        break
    fi
    sleep 0.2
done

(cd "$SB" && HOME="$HOME_DIR" KO_HOME="$HOME_DIR" XDG_CONFIG_HOME="$HOME_DIR/.config" timeout "${ALFAFEED_E2E_TIMEOUT:-240}" "$EMU" >"$SB/emu.log" 2>&1)
EMU_RC=$?

if [ ! -f "$HOME_DIR/result.txt" ]; then
    echo "FAIL driver produced no result (emulator rc=$EMU_RC)"
    tail -n 30 "$SB/emu.log"
    exit 1
fi

cat "$HOME_DIR/result.txt"
python3 "$ROOT/tests/e2e/assert_epub.py" "$SB/news"
exit $?
