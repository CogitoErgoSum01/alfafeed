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
    if [ "$scenario" = "form_keyboard" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "dialog_shown=true" "$home_dir/result.txt" || ! grep -qx "dialog_saved=true" "$home_dir/result.txt" || ! grep -qx "toggle_flipped=true" "$home_dir/result.txt" || ! grep -qx "toggle_in_place=true" "$home_dir/result.txt" || ! grep -qE "^kb_h=[1-9][0-9]*$" "$home_dir/result.txt"; then
            echo "FAIL [form_keyboard] result assertions"
            return 1
        fi
    elif [ "$scenario" = "pagination_footer" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "footer_at_bottom=true" "$home_dir/result.txt" || ! grep -qx "indicator_found=true" "$home_dir/result.txt"; then
            echo "FAIL [pagination_footer] result assertions"
            return 1
        fi
    elif [ "$scenario" = "summary_ok" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "summary_found=true" "$home_dir/result.txt" || ! grep -qx "ok_found=true" "$home_dir/result.txt" || ! grep -qx "summary_closed=true" "$home_dir/result.txt" || ! grep -qx "backdrops_left=0" "$home_dir/result.txt"; then
            echo "FAIL [summary_ok] result assertions"
            return 1
        fi
    elif [ "$scenario" = "filter_scroll" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "picker_found=true" "$home_dir/result.txt" || ! grep -qx "header_found=true" "$home_dir/result.txt" || ! grep -qx "search_found=true" "$home_dir/result.txt" || ! grep -qx "back_found=true" "$home_dir/result.txt" || ! grep -qx "page1_first=true" "$home_dir/result.txt" || ! grep -qx "page1_sixth_absent=true" "$home_dir/result.txt" || ! grep -qx "page2_sixth=true" "$home_dir/result.txt" || ! grep -qx "page1_back=true" "$home_dir/result.txt" || ! grep -qx "dialog_count=1" "$home_dir/result.txt"; then
            echo "FAIL [filter_scroll] result assertions"
            return 1
        fi
    else
        python3 "$ROOT/tests/e2e/assert_epub.py" "$mode_dir/news" "$scenario"
    fi
}

OVERALL=0
for scenario in ${ALFAFEED_E2E_SCENARIOS:-kept complete form_keyboard pagination_footer filter_scroll summary_ok}; do
    run_mode "$scenario" || OVERALL=1
done
exit $OVERALL
