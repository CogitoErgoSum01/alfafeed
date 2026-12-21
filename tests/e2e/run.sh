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

run_mode() {
    local scenario="$1"
    local mode_dir="$SB/$scenario"
    local home_dir="$mode_dir/home"
    mkdir -p "$home_dir/plugins" "$home_dir/.config"
    ln -s "$home_dir" "$home_dir/.config/koreader"
    cp -r "$ROOT/alfafeed.koplugin" "$home_dir/plugins/alfafeed.koplugin"
    cp -r "$ROOT/tests/e2e/driver.koplugin" "$home_dir/plugins/e2e_driver.koplugin"

    cat > "$home_dir/plugins/e2e_driver.koplugin/e2e_config.lua" <<EOF
return {
    scenario = "$scenario",
    news_dir = "$mode_dir/news",
    feed1_url = "http://127.0.0.1:$PORT/feed1.xml",
    feed2_url = "http://127.0.0.1:$PORT/feed2.xml",
    result_path = "$home_dir/result.txt",
}
EOF

    (cd "$mode_dir" && HOME="$home_dir" KO_HOME="$home_dir" XDG_CONFIG_HOME="$home_dir/.config" timeout "${ALFAFEED_E2E_TIMEOUT:-240}" "$EMU" >"$mode_dir/emu.log" 2>&1)
    local emu_rc=$?

    if [ ! -f "$home_dir/result.txt" ]; then
        echo "FAIL [$scenario] driver produced no result (emulator rc=$emu_rc)"
        tail -n 30 "$mode_dir/emu.log"
        return 1
    fi

    echo "== scenario: $scenario =="
    cat "$home_dir/result.txt"
    python3 "$ROOT/tests/e2e/assert_epub.py" "$mode_dir/news" "$scenario"
}

OVERALL=0
run_mode kept || OVERALL=1
run_mode complete || OVERALL=1
exit $OVERALL
