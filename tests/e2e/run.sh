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

python3 "$ROOT/tests/e2e/server.py" "$PORT" "$SB/greader_state.json" >"$SB/server.log" 2>&1 &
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
    greader_server_url = "http://127.0.0.1:$PORT",
    greader_username = "fixture@example.com",
    greader_password = "fixture-pass",
    greader_state_path = "$SB/greader_state.json",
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
    elif [ "$scenario" = "home_relocate1" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "home_title_absent=true" "$home_dir/result.txt" || ! grep -qx "center_dots_found=true" "$home_dir/result.txt" || ! grep -qx "home_edge_reduced=true" "$home_dir/result.txt" || ! grep -qx "dummy_cover_found=true" "$home_dir/result.txt" || ! grep -qx "center_sync_top=true" "$home_dir/result.txt" || ! grep -qx "center_search_top=true" "$home_dir/result.txt" || ! grep -qx "center_settings_top=true" "$home_dir/result.txt" || ! grep -qx "old_menu_gone=true" "$home_dir/result.txt" || ! grep -qx "footer_label_found=true" "$home_dir/result.txt" || ! grep -qx "footer_count_bottom=true" "$home_dir/result.txt" || ! grep -qx "footer_filter_found=true" "$home_dir/result.txt" || ! grep -qx "filter_dialog_opened=true" "$home_dir/result.txt"; then
            echo "FAIL [home_relocate1] result assertions"
            return 1
        fi
    elif [ "$scenario" = "order_by" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "order_section_found=true" "$home_dir/result.txt" || ! grep -qx "view_section_found=true" "$home_dir/result.txt" || ! grep -qx "filters_bg_full=true" "$home_dir/result.txt" || ! grep -qx "random_default_selected=true" "$home_dir/result.txt" || ! grep -qx "stays_on_option_screen=true" "$home_dir/result.txt" || ! grep -qx "back_at_main_after_back=true" "$home_dir/result.txt" || ! grep -qx "name_applied=true" "$home_dir/result.txt" || ! grep -qx "order_persisted=true" "$home_dir/result.txt" || ! grep -qx "list_sorted_name=true" "$home_dir/result.txt" || ! grep -qx "name_selected_after_reopen=true" "$home_dir/result.txt" || ! grep -qx "close_home_from_option=true" "$home_dir/result.txt"; then
            echo "FAIL [order_by] result assertions"
            return 1
        fi
    elif [ "$scenario" = "sync_failures" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "failure_line_found=true" "$home_dir/result.txt"; then
            echo "FAIL [sync_failures] result assertions"
            return 1
        fi
    elif [ "$scenario" = "picker_multi" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "add_all_label=true" "$home_dir/result.txt" || ! grep -qx "action_label_found=true" "$home_dir/result.txt" || ! grep -qx "added_modal=true" "$home_dir/result.txt" || ! grep -qx "account_sources=1" "$home_dir/result.txt"; then
            echo "FAIL [picker_multi] result assertions"
            return 1
        fi
    elif [ "$scenario" = "picker_pages" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "has_feed11=true" "$home_dir/result.txt" || ! grep -qx "has_page33=true" "$home_dir/result.txt"; then
            echo "FAIL [picker_pages] result assertions"
            return 1
        fi
    elif [ "$scenario" = "auth_fallback" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "modal_title=Connected" "$home_dir/result.txt" || ! grep -qx "modal_gone_after_ok=true" "$home_dir/result.txt"; then
            echo "FAIL [auth_fallback] result assertions"
            return 1
        fi
    elif [ "$scenario" = "test_conn" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qE "modal_title=(Connected|Connection failed)" "$home_dir/result.txt" || ! grep -qx "modal_gone_after_ok=true" "$home_dir/result.txt" || ! grep -qx "top_title_after_ok=Server account" "$home_dir/result.txt"; then
            echo "FAIL [test_conn] result assertions"
            return 1
        fi
    elif [ "$scenario" = "server_reach" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "unreachable_modal=true" "$home_dir/result.txt" || ! grep -qx "unreachable_not_stored=true" "$home_dir/result.txt" || ! grep -qx "reachable_stored=true" "$home_dir/result.txt"; then
            echo "FAIL [server_reach] result assertions"
            return 1
        fi
    elif [ "$scenario" = "password_dialog" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "dialog_found=true" "$home_dir/result.txt" || ! grep -qx "text_type=password" "$home_dir/result.txt" || ! grep -qx "toggle_found=true" "$home_dir/result.txt"; then
            echo "FAIL [password_dialog] result assertions"
            return 1
        fi
    elif [ "$scenario" = "invalid_url" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "modal_shown=true" "$home_dir/result.txt" || ! grep -qx "modal_on_top=true" "$home_dir/result.txt"; then
            echo "FAIL [invalid_url] result assertions"
            return 1
        fi
    elif [ "$scenario" = "picker_add" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "picker_found=true" "$home_dir/result.txt" || ! grep -qx "feed_found=true" "$home_dir/result.txt" || ! grep -qx "editor_opened=true" "$home_dir/result.txt" || ! grep -qx "source_persisted=true" "$home_dir/result.txt"; then
            echo "FAIL [picker_add] result assertions"
            return 1
        fi
    elif [ "$scenario" = "chooser_server" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "chooser_found=true" "$home_dir/result.txt" || ! grep -qx "server_btn_found=true" "$home_dir/result.txt" || ! grep -qx "settings_shown=true" "$home_dir/result.txt"; then
            echo "FAIL [chooser_server] result assertions"
            return 1
        fi
    elif [ "$scenario" = "opml_import" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "opml_parsed=3" "$home_dir/result.txt" || ! grep -qx "import_added=2" "$home_dir/result.txt" || ! grep -qx "import_skipped=1" "$home_dir/result.txt" || ! grep -qx "reimport_added=0" "$home_dir/result.txt" || ! grep -qx "import_origin=true" "$home_dir/result.txt"; then
            echo "FAIL [opml_import] result assertions"
            return 1
        fi
    elif [ "$scenario" = "account_sync" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "account_stored=true" "$home_dir/result.txt" || ! grep -qx "unread_only=true" "$home_dir/result.txt" || ! grep -qx "immediate_flush=true" "$home_dir/result.txt" || ! grep -qx "marks_flushed=true" "$home_dir/result.txt"; then
            echo "FAIL [account_sync] result assertions"
            return 1
        fi
    elif [ "$scenario" = "summary_ok" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "summary_found=true" "$home_dir/result.txt" || ! grep -qx "ok_found=true" "$home_dir/result.txt" || ! grep -qx "summary_closed=true" "$home_dir/result.txt" || ! grep -qx "backdrops_left=0" "$home_dir/result.txt"; then
            echo "FAIL [summary_ok] result assertions"
            return 1
        fi
    elif [ "$scenario" = "filter_pagination" ]; then
        if ! grep -qx "driver_ok=true" "$home_dir/result.txt" || ! grep -qx "header_found=true" "$home_dir/result.txt" || ! grep -qx "feed_first_row=true" "$home_dir/result.txt" || ! grep -qx "pager_shown=true" "$home_dir/result.txt" || ! grep -qx "feed_last_row_first_page=false" "$home_dir/result.txt" || ! grep -qx "feed_last_row_after_turn=true" "$home_dir/result.txt" || ! grep -qx "all_feeds_found=true" "$home_dir/result.txt" || ! grep -qx "filter_applied=true" "$home_dir/result.txt" || ! grep -qx "stays_on_feed_screen=true" "$home_dir/result.txt" || ! grep -qx "swipe_west_turned=true" "$home_dir/result.txt" || ! grep -qx "swipe_east_back=true" "$home_dir/result.txt" || ! grep -qx "back_at_main_after_tap=true" "$home_dir/result.txt" || ! grep -qx "selected_inline_after_reopen=true" "$home_dir/result.txt"; then
            echo "FAIL [filter_pagination] result assertions"
            return 1
        fi
    else
        python3 "$ROOT/tests/e2e/assert_epub.py" "$mode_dir/news" "$scenario"
    fi
}

OVERALL=0
for scenario in ${ALFAFEED_E2E_SCENARIOS:-kept complete form_keyboard pagination_footer filter_pagination summary_ok account_sync opml_import chooser_server picker_add invalid_url picker_pages home_relocate1 order_by}; do
    run_mode "$scenario" || OVERALL=1
done
exit $OVERALL
