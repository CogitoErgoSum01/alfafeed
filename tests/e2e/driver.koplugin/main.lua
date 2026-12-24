local has_runtime, RuntimeContainer = pcall(require, "ui/widget/container/widgetcontainer")

local WidgetContainer

if has_runtime then
    WidgetContainer = RuntimeContainer
else
    WidgetContainer = {}
    WidgetContainer.__index = WidgetContainer
    function WidgetContainer:extend(fields)
        local child = fields or {}
        setmetatable(child, self)
        self.__index = self
        return child
    end
    function WidgetContainer:new(fields)
        local instance = fields or {}
        setmetatable(instance, self)
        self.__index = self
        if instance.init then
            instance:init()
        end
        return instance
    end
end

local E2EDriver = WidgetContainer:extend({
    name = "e2e_driver",
})

function E2EDriver:init()
    local UIManager = require("ui/uimanager")
    UIManager:scheduleIn(1, function()
        self:runScenario()
    end)
end

function E2EDriver:writeResult(lines)
    local config = dofile(self.path .. "/e2e_config.lua")
    local fh = io.open(config.result_path, "w")
    if fh then
        fh:write(table.concat(lines, "\n") .. "\n")
        fh:close()
    end
end

function E2EDriver:runScenario()
    if E2EDriver._started then
        return
    end
    E2EDriver._started = true
    local lines = {}
    local async_pending = false
    local function finish(ok, err)
        table.insert(lines, "driver_ok=" .. tostring(ok))
        if err then
            table.insert(lines, "driver_error=" .. tostring(err))
        end
        self:writeResult(lines)
        os.exit(0)
    end
    local ok, err = pcall(function()
        local config = dofile(self.path .. "/e2e_config.lua")
        if config.scenario == "picker_add" or config.scenario == "chooser_server" or config.scenario == "form_keyboard" or config.scenario == "pagination_footer" or config.scenario == "filter_pagination" or config.scenario == "picker_wait" or config.scenario == "summary_ok" or config.scenario == "account_sync" or config.scenario == "opml_import" or config.scenario == "invalid_url" or config.scenario == "password_dialog" or config.scenario == "server_reach" or config.scenario == "test_conn" or config.scenario == "auth_fallback" or config.scenario == "picker_pages" or config.scenario == "picker_multi" or config.scenario == "sync_failures" or config.scenario == "home_relocate1" or config.scenario == "order_by" or config.scenario == "diag_back" then
            local okf, errf = pcall(function()
                if config.scenario == "picker_add" then
                    self:runPickerAddScenario(config, lines, finish)
                elseif config.scenario == "chooser_server" then
                    self:runChooserServerScenario(config, lines, finish)
                elseif config.scenario == "form_keyboard" then
                    self:runFormKeyboardScenario(config, lines, finish)
                elseif config.scenario == "pagination_footer" then
                    self:runPaginationFooterScenario(config, lines, finish)
                elseif config.scenario == "home_relocate1" then
                    self:runHomeRelocate1Scenario(config, lines, finish)
                elseif config.scenario == "order_by" then
                    self:runOrderByScenario(config, lines, finish)
                elseif config.scenario == "diag_back" then
                    self:runDiagBackScenario(config, lines, finish)
                elseif config.scenario == "picker_wait" then
                    self:runPickerWaitScenario(config, lines)
                elseif config.scenario == "summary_ok" then
                    self:runSummaryOkScenario(config, lines, finish)
                elseif config.scenario == "account_sync" then
                    self:runAccountSyncScenario(config, lines, finish)
                elseif config.scenario == "opml_import" then
                    self:runOpmlImportScenario(config, lines, finish)
                elseif config.scenario == "invalid_url" then
                    self:runInvalidUrlScenario(config, lines, finish)
                elseif config.scenario == "password_dialog" then
                    self:runPasswordDialogScenario(config, lines, finish)
                elseif config.scenario == "server_reach" then
                    self:runServerReachScenario(config, lines, finish)
                elseif config.scenario == "test_conn" or config.scenario == "auth_fallback" then
                    self:runTestConnScenario(config, lines, finish)
                elseif config.scenario == "picker_pages" then
                    self:runPickerPagesScenario(config, lines, finish)
                elseif config.scenario == "picker_multi" then
                    self:runPickerMultiScenario(config, lines, finish)
                elseif config.scenario == "sync_failures" then
                    self:runSyncFailuresScenario(config, lines, finish)
                else
                    self:runFilterPaginationScenario(config, lines, finish)
                end
            end)
            if not okf then
                finish(false, errf)
            end
            async_pending = true
            return
        end
        local chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/sync.lua"))
        local AlfaFeedSync = chunk()
        local sync_plugin = AlfaFeedSync:new({})
        local function make_fetch(url, name)
            return function()
                return sync_plugin:fetch_feed(url, name)
            end
        end
        sync_plugin:addSource({
            name = "E2EFeed",
            url = config.feed1_url,
            enabled = true,
            fetch_images = true,
            fetch = make_fetch(config.feed1_url, "E2EFeed"),
        })
        sync_plugin:addSource({
            name = "E2ELater",
            url = config.feed2_url,
            enabled = true,
            fetch_images = true,
            fetch = make_fetch(config.feed2_url, "E2ELater"),
        })
        local complete = config.scenario == "complete"
        table.insert(lines, "scenario=" .. (complete and "complete" or "kept"))
        if complete then
            local sync_ok, sync_result = pcall(function()
                return sync_plugin:sync(config.news_dir)
            end)
            table.insert(lines, "sync_ok=" .. tostring(sync_ok))
            if not sync_ok then
                error(sync_result)
            end
            table.insert(lines, "cancelled=false")
            table.insert(lines, "exported=" .. tostring(sync_result.exported))
        else
            local sync_ok, sync_result = pcall(function()
                return sync_plugin:sync(config.news_dir, function(phase)
                    return phase ~= "Images"
                end)
            end)
            local cancelled = not sync_ok
                and tostring(sync_result):find("AlfaFeedSyncCancelled", 1, true) ~= nil
            table.insert(lines, "cancelled=" .. tostring(cancelled))
            local partial = sync_plugin._sync_partial
            local kept = partial and partial.added or {}
            table.insert(lines, "added=" .. tostring(#kept))
            local helper = sync_plugin.fetch_kept_images ~= nil
            table.insert(lines, "kept_helper=" .. tostring(helper))
            if helper then
                sync_plugin:fetch_kept_images(kept)
            end
            local exported = sync_plugin:export_articles(kept, config.news_dir)
            table.insert(lines, "exported=" .. tostring(exported))
            sync_plugin:save_cache()
        end
    end)
    if not async_pending then
        finish(ok, err)
    end
end

function E2EDriver:runFormKeyboardScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local sync_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/sync.lua"))
    local AlfaFeedSync = sync_chunk()
    local sync_plugin = AlfaFeedSync:new({})
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst:openSourceEditor(sync_plugin, nil)
    local form = inst.screen_widget
    table.insert(lines, "form_shown=" .. tostring(form ~= nil and form.title == "Add feed"))
    local reader_settings = rawget(_G, "G_reader_settings")
    if reader_settings then
        reader_settings:saveSetting("virtual_keyboard_enabled", true)
    end
    local function subtree_has(node, target, seen)
        if type(node) ~= "table" or seen[node] then
            return false
        end
        seen[node] = true
        if node == target then
            return true
        end
        for _, child in pairs(node) do
            if type(child) == "table" and subtree_has(child, target, seen) then
                return true
            end
        end
        return false
    end
    local function subtree_has_text(node, text, seen)
        if type(node) ~= "table" or seen[node] then
            return false
        end
        seen[node] = true
        if node.text == text then
            return true
        end
        for _, child in pairs(node) do
            if type(child) == "table" and subtree_has_text(child, text, seen) then
                return true
            end
        end
        return false
    end
    local function find_button_with_text(node, text, seen)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if type(node.callback) == "function" and node.dimen ~= nil and subtree_has_text(node, text, {}) then
            return node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                local found = find_button_with_text(child, text, seen)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    local function find_button_def(node, text, seen)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if node.text == text and type(node.callback) == "function" and node.dimen == nil then
            return node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                local found = find_button_def(child, text, seen)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    local function find_enabled_row(node, seen)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if type(node.onTap) == "function" and subtree_has(node, form.enabled_label, {}) then
            return node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                local found = find_enabled_row(child, seen)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    local function tap_at(widget)
        local ges = { ges = "tap", pos = Geom:new{ x = widget.dimen.x + widget.dimen.w / 2, y = widget.dimen.y + widget.dimen.h / 2 } }
        UIManager:sendEvent(Event:new("Gesture", ges))
    end
    UIManager:scheduleIn(1, function()
        local ok1, err1 = pcall(function()
            local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
            if screenshot_path then
                require("device").screen:shot(screenshot_path)
            end
            local url_row = form.url_row
            table.insert(lines, "url_row_found=" .. tostring(url_row ~= nil))
            local function find_dialog()
                if UIManager._window_stack then
                    for i = #UIManager._window_stack, 1, -1 do
                        local widget = UIManager._window_stack[i].widget
                        if widget and widget.title == "Feed URL" then
                            return widget
                        end
                    end
                end
                return nil
            end
            local dialog_path = "none"
            if url_row and url_row.dimen then
                tap_at(url_row)
                if find_dialog() then
                    dialog_path = "send"
                elseif url_row.onGesture then
                    url_row:onGesture({ ges = "tap", pos = Geom:new{ x = url_row.dimen.x + url_row.dimen.w / 2, y = url_row.dimen.y + url_row.dimen.h / 2 } })
                    if find_dialog() then
                        dialog_path = "row_onGesture"
                    else
                        url_row.onTap(url_row, nil, { ges = "tap", pos = Geom:new{ x = 1, y = 1 } })
                        if find_dialog() then
                            dialog_path = "direct_onTap"
                        end
                    end
                end
            end
            table.insert(lines, "dialog_path=" .. dialog_path)
            local dialog = find_dialog()
            local dialog_shown = dialog ~= nil
            table.insert(lines, "dialog_shown=" .. tostring(dialog_shown))
            if not dialog_shown then
                error("url dialog did not open")
            end
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local dialog_shot = os.getenv("ALFAFEED_SCREENSHOT")
                    if dialog_shot then
                        require("device").screen:shot(dialog_shot)
                    end
                    local kd = dialog._input_widget and dialog._input_widget:getKeyboardDimen()
                    table.insert(lines, "kb_h=" .. tostring(kd and kd.h or 0))
                    dialog:setInputText("https://example.com/feed")
                    UIManager:scheduleIn(1, function()
                        local ok3, err3 = pcall(function()
                            local save_button = find_button_with_text(dialog, "Save", {})
                            table.insert(lines, "save_button_found=" .. tostring(save_button ~= nil))
                            if save_button and save_button.dimen then
                                table.insert(lines, "save_button_text=" .. tostring(save_button.text))
                                table.insert(lines, "save_button_y=" .. tostring(save_button.dimen.y))
                            end
                            table.insert(lines, "dialog_text_before=" .. tostring(dialog:getInputText()))
                            local saved = false
                            local save_path = "none"
                            if save_button and save_button.dimen then
                                local kd_now = dialog._input_widget and dialog._input_widget:getKeyboardDimen()
                                local kb_top = form.dimen.h - (kd_now and kd_now.h or 0)
                                local center_y = save_button.dimen.y + save_button.dimen.h / 2
                                table.insert(lines, "save_center_y=" .. tostring(center_y))
                                table.insert(lines, "kb_top=" .. tostring(kb_top))
                                if center_y < kb_top then
                                    tap_at(save_button)
                                    saved = form.url_text == "https://example.com/feed"
                                    if saved then
                                        save_path = "send"
                                    end
                                else
                                    table.insert(lines, "save_tap_skipped=under_keyboard")
                                end
                            end
                            if not saved then
                                local save_def = find_button_def(dialog, "Save", {})
                                table.insert(lines, "save_def_found=" .. tostring(save_def ~= nil))
                                if save_def then
                                    save_def.callback()
                                    saved = form.url_text == "https://example.com/feed"
                                    save_path = saved and "direct_def_callback" or save_path
                                end
                            end
                            table.insert(lines, "save_path=" .. save_path)
                            table.insert(lines, "dialog_saved=" .. tostring(saved))
                            table.insert(lines, "url_after=" .. tostring(form.url_text))
                            local switch_before = form.enabled_switch
                            local row_before = form.url_row
                            local initial_checked = switch_before.checked
                            local toggle_path = "none"
                            if switch_before and switch_before.dimen then
                                tap_at(switch_before)
                                if form.enabled_switch.checked ~= initial_checked then
                                    toggle_path = "send"
                                else
                                    switch_before:onGesture({ ges = "tap", pos = Geom:new{ x = switch_before.dimen.x + switch_before.dimen.w / 2, y = switch_before.dimen.y + switch_before.dimen.h / 2 } })
                                    if form.enabled_switch.checked ~= initial_checked then
                                        toggle_path = "row_onGesture"
                                    end
                                end
                            end
                            table.insert(lines, "toggle_path=" .. toggle_path)
                            table.insert(lines, "toggle_flipped=" .. tostring(form.enabled_switch.checked ~= initial_checked))
                            table.insert(lines, "toggle_in_place=" .. tostring(form.enabled_switch == switch_before and form.url_row == row_before))
                        end)
                        finish(ok3, err3)
                    end)
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runPaginationFooterScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Screen = require("device").screen
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    local items = {
        { kind = "article", title = "One", meta = "m", callback = function() end },
        { kind = "article", title = "Two", meta = "m", callback = function() end },
    }
    inst:makeScreen("Test", items)
    local screen = inst.screen_widget
    table.insert(lines, "screen_shown=" .. tostring(screen ~= nil))
    UIManager:scheduleIn(1, function()
        local ok, err = pcall(function()
            local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
            if screenshot_path then
                require("device").screen:shot(screenshot_path)
            end
            local screen_h = Screen:getHeight()
            table.insert(lines, "screen_h=" .. tostring(screen_h))
            local chevron_bottom = -1
            local indicator_found = false
            local seen = {}
            local function walk(node)
                if type(node) ~= "table" or seen[node] then
                    return
                end
                seen[node] = true
                if type(node.text) == "string" and node.text:match("^%d+ / %d+$") then
                    indicator_found = true
                end
                if node.icon == "chevron.left" and node.dimen then
                    chevron_bottom = math.max(chevron_bottom, node.dimen.y + node.dimen.h)
                end
                for _, child in pairs(node) do
                    if type(child) == "table" then
                        walk(child)
                    end
                end
            end
            walk(screen)
            table.insert(lines, "indicator_found=" .. tostring(indicator_found))
            table.insert(lines, "chevron_bottom=" .. tostring(chevron_bottom))
            table.insert(lines, "footer_at_bottom=" .. tostring(chevron_bottom > 0 and chevron_bottom >= screen_h - Screen:scaleBySize(90)))
        end)
        finish(ok, err)
    end)
end

function E2EDriver:runHomeRelocate1Scenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Screen = require("device").screen
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "blog"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    for _, fname in ipairs({ "one.epub", "two.epub" }) do
        os.execute("mkdir -p " .. config.news_dir .. "/FeedA")
        local fh = io.open(config.news_dir .. "/FeedA/" .. fname, "w")
        fh:write("x")
        fh:close()
    end
    inst:showAllArticles()
    local screen = inst.screen_widget
    table.insert(lines, "screen_shown=" .. tostring(screen ~= nil))
    UIManager:scheduleIn(1, function()
        local ok, err
        ok, err = pcall(function()
            local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
            if screenshot_path then
                require("device").screen:shot(screenshot_path)
            end
            local screen_h = Screen:getHeight()
            local bottom_y = screen_h - Screen:scaleBySize(90)
            local top_y = Screen:scaleBySize(90)
            local title_absent = true
            local count_bottom = false
            local sync_top, search_top, settings_top = false, false, false
            local old_menu_seen = false
            local seen = {}
            local function walk(node)
                if type(node) ~= "table" or seen[node] then
                    return
                end
                seen[node] = true
                if type(node.text) == "string" then
                    if node.text == "All articles" or node.text:match("^All articles ·") then
                        title_absent = false
                    end
                    if node.text == "0" and node.dimen and node.dimen.y >= bottom_y then
                        count_bottom = true
                    end
                end
                if node.dimen and node.dimen.y < top_y and type(node.callback) == "function" then
                    if node.icon == "appbar.search" then
                        search_top = true
                    end
                    if node.icon == "appbar.settings" then
                        settings_top = true
                    end
                end
                if node.icon == "appbar.menu" then
                    old_menu_seen = true
                end
                if type(node.file) == "string" and node.file:match("icons/refresh%.svg$")
                    and node.dimen and node.dimen.y < top_y then
                    sync_top = true
                end
                for key, child in pairs(node) do
                    if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                        walk(child)
                    end
                end
            end
            walk(screen)
            local fw = screen.footer_widgets or {}
            local count_text = fw.count and fw.count.text or "missing"
            local left_y = screen._footer_left and screen._footer_left.dimen and screen._footer_left.dimen.y or -1
            local filter_widget = fw.filter
            local funnel_file = filter_widget and filter_widget[1] and filter_widget[1].file or ""
            local filter_y = filter_widget and filter_widget.dimen and filter_widget.dimen.y or -1
            local right_y = screen._footer_right and screen._footer_right.dimen and screen._footer_right.dimen.y or -1
            table.insert(lines, "footer_count_text=" .. tostring(count_text))
            table.insert(lines, "footer_label_found=" .. tostring(count_text:match("^%d+ articles?$") ~= nil))
            table.insert(lines, "footer_left_y=" .. tostring(left_y))
            table.insert(lines, "filter_onTap_type=" .. type(filter_widget and filter_widget.onTap))
            if left_y >= bottom_y then
                count_bottom = true
            end
            local funnel_bottom = filter_y >= bottom_y or right_y >= bottom_y
            local ndots = screen.nav_widgets and screen.nav_widgets.center_dots
                and #screen.nav_widgets.center_dots or 0
            table.insert(lines, "center_dots_found=" .. tostring(ndots == 2))
            local dummy_found = false
            local function walk_dummy(node, seen2)
                if type(node) ~= "table" or seen2[node] then
                    return
                end
                seen2[node] = true
                if type(node.file) == "string" and node.file:match("dummy%-cover%.svg$") then
                    dummy_found = true
                end
                for key, child in pairs(node) do
                    if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                        walk_dummy(child, seen2)
                    end
                end
            end
            walk_dummy(screen, {})
            table.insert(lines, "dummy_cover_found=" .. tostring(dummy_found))
            table.insert(lines, "home_edge_reduced=" .. tostring(
                screen.nav_widgets ~= nil and screen.nav_widgets.edge_w == Screen:scaleBySize(6)))
            table.insert(lines, "home_title_absent=" .. tostring(title_absent))
            table.insert(lines, "center_sync_top=" .. tostring(sync_top))
            table.insert(lines, "center_search_top=" .. tostring(search_top))
            table.insert(lines, "center_settings_top=" .. tostring(settings_top))
            table.insert(lines, "old_menu_gone=" .. tostring(not old_menu_seen))
            table.insert(lines, "footer_count_bottom=" .. tostring(count_bottom))
            table.insert(lines, "footer_filter_found=" .. tostring(funnel_bottom and funnel_file:match("icons/funnel%.svg$") ~= nil))
            if not filter_widget then
                error("footer filter button not found")
            end
            if type(filter_widget.onTap) == "function" then
                filter_widget.onTap()
            elseif type(filter_widget.callback) == "function" then
                filter_widget.callback()
            end
            table.insert(lines, "dialog_after_callback=" .. tostring(inst._filter_dialog ~= nil))
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local dialog_opened = inst._filter_dialog ~= nil
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                        if w and w._alfafeed_filter_dialog then
                            dialog_opened = true
                            break
                        end
                    end
                    table.insert(lines, "filter_dialog_opened=" .. tostring(dialog_opened))
                end)
                finish(ok and ok2, err or err2)
            end)
        end)
        if not ok then
            finish(false, err)
        end
    end)
end

function E2EDriver:runOrderByScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Screen = require("device").screen
    local Blitbuffer = require("ffi/blitbuffer")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.settings = {
        data = {},
        readSetting = function(self, key) return self.data[key] end,
        saveSetting = function(self, key, value) self.data[key] = value end,
        flush = function() end,
    }
    local fixture = {
        { dir = "FeedB", name = "banana.epub", mtime = 5000 },
        { dir = "FeedB", name = "apple.epub", mtime = 3000 },
        { dir = "FeedA", name = "cherry.epub", mtime = 4000 },
    }
    for _, f in ipairs(fixture) do
        os.execute("mkdir -p " .. config.news_dir .. "/" .. f.dir)
        local p = config.news_dir .. "/" .. f.dir .. "/" .. f.name
        local fh = io.open(p, "w")
        fh:write("x")
        fh:close()
        os.execute("touch -d @" .. f.mtime .. " " .. p)
    end
    inst:showAllArticles()
    local function find_row(root, label)
        local seen = {}
        local function subtree_has_text(node, seen2)
            if type(node) ~= "table" or seen2[node] then
                return false
            end
            seen2[node] = true
            if node.text == label then
                return true
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" and subtree_has_text(child, seen2) then
                    return true
                end
            end
            return false
        end
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if type(node.onTap) == "function" and subtree_has_text(node, {}) then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local function find_icon_button(root, icon_name)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if node.icon == icon_name and type(node.callback) == "function"
                and node.dimen and node.dimen.y < Screen:scaleBySize(200) then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local steps = {}
    local function run_next()
        local fn = table.remove(steps, 1)
        if not fn then
            finish(true)
            return
        end
        UIManager:scheduleIn(1, function()
            local ok, err = pcall(fn)
            if not ok then
                finish(false, err)
                return
            end
            run_next()
        end)
    end
    inst:openViewFilterDialog()
    table.insert(steps, function()
        local dialog = inst._filter_dialog
        local bg = dialog and dialog[1]
        table.insert(lines, "order_section_found=" .. tostring(
            dialog ~= nil and find_row(dialog, "Order by") ~= nil))
        table.insert(lines, "view_section_found=" .. tostring(
            dialog ~= nil and find_row(dialog, "View") ~= nil))
        table.insert(lines, "filters_bg_full=" .. tostring(
            bg ~= nil and bg.height == Screen:getHeight() and bg.background == Blitbuffer.COLOR_WHITE))
        local entry = dialog and find_row(dialog, "Order by")
        if not entry or type(entry.on_tap) ~= "function" then
            error("order by entry not found")
        end
        entry.on_tap()
    end)
    table.insert(steps, function()
        local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
        if screenshot_path then
            require("device").screen:shot(screenshot_path)
        end
        local option_screen = inst._option_screen
        local random_row = option_screen and find_row(option_screen, "Random")
        table.insert(lines, "random_default_selected=" .. tostring(
            random_row ~= nil and random_row.right_icon == "check"))
        local name_row = option_screen and find_row(option_screen, "Name")
        if not name_row or type(name_row.on_tap) ~= "function" then
            error("name order row not found")
        end
        name_row.on_tap()
    end)
    table.insert(steps, function()
        table.insert(lines, "stays_on_option_screen=" .. tostring(inst._option_screen ~= nil))
        table.insert(lines, "name_applied=" .. tostring(inst.order_by == "name"))
        table.insert(lines, "order_persisted=" .. tostring(inst.settings.data.order_by == "name"))
        local back_btn = find_icon_button(inst._option_screen, "chevron.left")
        if not back_btn then
            error("option back button not found")
        end
        back_btn.callback()
    end)
    table.insert(steps, function()
        table.insert(lines, "back_at_main_after_back=" .. tostring(
            inst._option_screen == nil and inst.filters_widget ~= nil))
        local close_btn = find_icon_button(inst.filters_widget, "close")
        if not close_btn then
            error("filters close button not found")
        end
        close_btn.callback()
    end)
    table.insert(steps, function()
        local titles = {}
        for _, item in ipairs(inst.screen_widget.items or {}) do
            table.insert(titles, item.title)
        end
        table.insert(lines, "list_sorted_name=" .. tostring(table.concat(titles, ",") == "apple,banana,cherry"))
        inst:openViewFilterDialog()
    end)
    table.insert(steps, function()
        local entry = inst._filter_dialog and find_row(inst._filter_dialog, "Order by")
        if entry and type(entry.on_tap) == "function" then
            entry.on_tap()
        end
    end)
    table.insert(steps, function()
        local row = inst._option_screen and find_row(inst._option_screen, "Name")
        table.insert(lines, "name_selected_after_reopen=" .. tostring(
            row ~= nil and row.right_icon == "check"))
    end)
    table.insert(steps, function()
        local close_btn = find_icon_button(inst._option_screen, "close")
        if not close_btn then
            error("option close button not found")
        end
        close_btn.callback()
    end)
    table.insert(steps, function()
        table.insert(lines, "close_home_from_option=" .. tostring(
            inst._option_screen == nil and inst.filters_widget == nil and inst.screen_widget ~= nil))
    end)
    run_next()
end

function E2EDriver:runDiagBackScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.settings = {
        data = {},
        readSetting = function(self, key) return self.data[key] end,
        saveSetting = function(self, key, value) self.data[key] = value end,
        flush = function() end,
    }
    inst.listSources = function()
        local out = {}
        for i = 1, 6 do
            table.insert(out, { name = "src" .. i })
        end
        return out
    end
    local function stack_flags()
        local flags = ""
        for _, entry in ipairs(UIManager._window_stack or {}) do
            local w = entry.widget or entry
            if w == inst._option_screen then
                flags = flags .. "O"
            elseif w == inst.filters_widget then
                flags = flags .. "F"
            elseif w == inst.screen_widget then
                flags = flags .. "L"
            else
                flags = flags .. "."
            end
        end
        return flags
    end
    local function find_node(root, pred)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if pred(node) then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local function tap_node(node)
        local cx = node.dimen.x + math.floor(node.dimen.w / 2)
        local cy = node.dimen.y + math.floor(node.dimen.h / 2)
        UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = cx, y = cy } }))
    end
    inst:showAllArticles()
    inst:openViewFilterDialog()
    local steps = {}
    local function run_next()
        local fn = table.remove(steps, 1)
        if not fn then
            finish(true)
            return
        end
        UIManager:scheduleIn(1, function()
            local ok, err = pcall(fn)
            if not ok then
                finish(false, err)
                return
            end
            run_next()
        end)
    end
    table.insert(steps, function()
        table.insert(lines, "stack_main=" .. stack_flags())
        local entry = find_node(inst.filters_widget, function(node)
            return node.title == "Feed filtering" and type(node.onTap) == "function"
        end)
        if not entry then
            error("feed entry not found")
        end
        entry.on_tap()
    end)
    table.insert(steps, function()
        table.insert(lines, "stack_after_entry=" .. stack_flags())
        local row = find_node(inst._option_screen, function(node)
            return node.title == "src3" and type(node.onTap) == "function"
        end)
        table.insert(lines, "feed_row_found=" .. tostring(row ~= nil))
        if not row then
            error("src3 row not found")
        end
        table.insert(lines, "feed_row_dimen=" .. tostring(row.dimen.x) .. "," .. tostring(row.dimen.y))
        tap_node(row)
    end)
    table.insert(steps, function()
        table.insert(lines, "after_feed_tap_active=" .. tostring(inst.active_filter and inst.active_filter.value))
        table.insert(lines, "stack_after_feed_tap=" .. stack_flags())
        local chevron = find_node(inst._option_screen, function(node)
            return node.icon == "chevron.left" and node.dimen ~= nil
        end)
        table.insert(lines, "chevron_found=" .. tostring(chevron ~= nil))
        if not chevron then
            error("back chevron not found")
        end
        tap_node(chevron)
    end)
    table.insert(steps, function()
        table.insert(lines, "stack_after_back1=" .. stack_flags())
        table.insert(lines, "option_after_back1=" .. tostring(inst._option_screen ~= nil))
        local chevron = inst._option_screen and find_node(inst._option_screen, function(node)
            return node.icon == "chevron.left" and node.dimen ~= nil
        end)
        if chevron then
            tap_node(chevron)
        end
    end)
    table.insert(steps, function()
        table.insert(lines, "stack_after_back2=" .. stack_flags())
        table.insert(lines, "option_after_back2=" .. tostring(inst._option_screen ~= nil))
        table.insert(lines, "filters_after_back2=" .. tostring(inst.filters_widget ~= nil))
    end)
    run_next()
end

function E2EDriver:runFilterPaginationScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Screen = require("device").screen
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.settings = {
        data = {},
        readSetting = function(self, key) return self.data[key] end,
        saveSetting = function(self, key, value) self.data[key] = value end,
        flush = function() end,
    }
    inst.listSources = function()
        local out = {}
        for i = 1, 60 do
            table.insert(out, { name = "src" .. i })
        end
        return out
    end
    inst:showAllArticles()
    inst:openViewFilterDialog()
    local function find_row(root, label)
        local seen = {}
        local function subtree_has_text(node, seen2)
            if type(node) ~= "table" or seen2[node] then
                return false
            end
            seen2[node] = true
            if node.text == label then
                return true
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" and subtree_has_text(child, seen2) then
                    return true
                end
            end
            return false
        end
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if type(node.onTap) == "function" and subtree_has_text(node, {}) then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local function find_icon_button(root, icon_name)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if node.icon == icon_name and type(node.callback) == "function"
                and node.dimen and node.dimen.y < Screen:scaleBySize(200) then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local steps = {}
    local function run_next()
        local fn = table.remove(steps, 1)
        if not fn then
            finish(true)
            return
        end
        UIManager:scheduleIn(1, function()
            local ok, err = pcall(fn)
            if not ok then
                finish(false, err)
                return
            end
            run_next()
        end)
    end
    table.insert(steps, function()
        local dialog = inst._filter_dialog
        table.insert(lines, "header_found=" .. tostring(dialog ~= nil and find_row(dialog, "Feed filtering") ~= nil))
        local entry = dialog and find_row(dialog, "Feed filtering")
        if not entry or type(entry.on_tap) ~= "function" then
            error("feed filtering entry not found")
        end
        entry.on_tap()
    end)
    table.insert(steps, function()
        local option_screen = inst._option_screen
        local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
        if screenshot_path then
            require("device").screen:shot(screenshot_path)
        end
        table.insert(lines, "feed_first_row=" .. tostring(option_screen ~= nil and find_row(option_screen, "src1") ~= nil))
        table.insert(lines, "pager_shown=" .. tostring(option_screen ~= nil and option_screen._pages ~= nil and option_screen._pages > 1))
        table.insert(lines, "feed_last_row_first_page=" .. tostring(option_screen ~= nil and find_row(option_screen, "src20") ~= nil))
        local all_row = option_screen and find_row(option_screen, "All feeds")
        table.insert(lines, "all_feeds_found=" .. tostring(all_row ~= nil and all_row.right_icon == "check"))
        local row6 = option_screen and find_row(option_screen, "src6")
        if not row6 or type(row6.on_tap) ~= "function" then
            error("src6 inline row not found")
        end
        row6.on_tap()
    end)
    table.insert(steps, function()
        table.insert(lines, "stays_on_feed_screen=" .. tostring(inst._option_screen ~= nil))
        table.insert(lines, "filter_applied=" .. tostring(
            inst.active_filter ~= nil and inst.active_filter.kind == "source" and inst.active_filter.value == "src6"))
    end)
    table.insert(steps, function()
        local option_screen = inst._option_screen
        local Event = require("ui/event")
        local before = option_screen and option_screen._page or 0
        option_screen:handleEvent(Event:new("Swipe", nil, { direction = "west" }))
        table.insert(lines, "swipe_west_turned=" .. tostring(option_screen ~= nil and option_screen._page == before + 1))
        option_screen:handleEvent(Event:new("Swipe", nil, { direction = "east" }))
        table.insert(lines, "swipe_east_back=" .. tostring(option_screen ~= nil and option_screen._page == before))
    end)
    table.insert(steps, function()
        local option_screen = inst._option_screen
        local function find_pager_next(root)
            local seen = {}
            local function walk(node)
                if type(node) ~= "table" or seen[node] then
                    return nil
                end
                seen[node] = true
                if node.icon == "chevron.right" and type(node.callback) == "function" then
                    return node
                end
                for key, child in pairs(node) do
                    if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                        local found = walk(child)
                        if found then
                            return found
                        end
                    end
                end
                return nil
            end
            return walk(root)
        end
        local turns = 0
        while option_screen and find_row(option_screen, "src20") == nil and turns < 10 do
            local next_btn = find_pager_next(option_screen)
            if not next_btn then
                break
            end
            next_btn.callback()
            turns = turns + 1
        end
        table.insert(lines, "pager_turns=" .. turns)
        table.insert(lines, "feed_last_row_after_turn=" .. tostring(
            option_screen ~= nil and find_row(option_screen, "src20") ~= nil))
    end)
    table.insert(steps, function()
        local back_btn = find_icon_button(inst._option_screen, "chevron.left")
        if not back_btn then
            error("feed back button not found")
        end
        back_btn.callback()
    end)
    table.insert(steps, function()
        table.insert(lines, "back_at_main_after_tap=" .. tostring(
            inst._option_screen == nil and inst.filters_widget ~= nil))
        local entry = inst.filters_widget and find_row(inst.filters_widget, "Feed filtering")
        if entry and type(entry.on_tap) == "function" then
            entry.on_tap()
        end
    end)
    table.insert(steps, function()
        local row = inst._option_screen and find_row(inst._option_screen, "src6")
        table.insert(lines, "selected_inline_after_reopen=" .. tostring(
            row ~= nil and row.right_icon == "check"))
    end)
    run_next()
end

function E2EDriver:runSummaryOkScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.saveSettings = function() end
    inst.loadSyncPlugin = function()
        return {
            sync = function(_, _, progress)
                progress("Fetching", "feed", 0, 0, 0, 0, "")
                return {
                    added = 3, total = 10, exported = 3,
                    images_fetched = 0, images_failed = 0, images_skipped = 0, failed = 0,
                }
            end,
        }
    end
    inst:syncNow()
    UIManager:scheduleIn(2, function()
        local ok, err = pcall(function()
            local function find_ok_button(root)
                local found = nil
                local seen = {}
                local function walk(node)
                    if type(node) ~= "table" or seen[node] or found then
                        return
                    end
                    seen[node] = true
                    if node.text == "Ok" and node.dimen and node.dimen.w and node.dimen.w > 0 then
                        found = node
                        return
                    end
                    for _, child in pairs(node) do
                        if type(child) == "table" then
                            walk(child)
                        end
                    end
                end
                walk(root)
                return found
            end
            local function find_summary()
                for idx_ = #UIManager._window_stack, 1, -1 do
                    local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                    local btn = w and find_ok_button(w)
                    if btn then
                        return w, btn
                    end
                end
                return nil, nil
            end
            local function count_backdrops()
                local n = 0
                for idx_ = 1, #UIManager._window_stack do
                    local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                    if w and w._modal_dialog then
                        n = n + 1
                    end
                end
                return n
            end
            local dialog, button = find_summary()
            table.insert(lines, "summary_found=" .. tostring(dialog ~= nil))
            table.insert(lines, "ok_found=" .. tostring(button ~= nil))
            if not button then
                error("summary Ok button not found")
            end
            for idx_ = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                if w == dialog then
                    break
                end
                if w then
                    UIManager:close(w)
                end
            end
            local bx = button.dimen.x + button.dimen.w / 2
            local by = button.dimen.y + button.dimen.h / 2
            table.insert(lines, "ok_pos=" .. tostring(bx) .. "," .. tostring(by))
            local Event = require("ui/event")
            local ok_tap, err_tap = xpcall(function()
                UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = bx, y = by } }))
            end, debug.traceback)
            table.insert(lines, "ok_tap_err=" .. tostring(ok_tap and "nil" or err_tap))
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local closed_dialog = find_summary()
                    table.insert(lines, "summary_closed=" .. tostring(closed_dialog == nil))
                    table.insert(lines, "backdrops_left=" .. tostring(count_backdrops()))
                    local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                    if screenshot_path then
                        require("device").screen:shot(screenshot_path)
                    end
                end)
                finish(ok2, err2)
            end)
        end)
        if not ok then
            finish(ok, err)
        end
    end)
end

function E2EDriver:runAccountSyncScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = {
        url = config.greader_server_url,
        username = config.greader_username,
        password = config.greader_password,
    }
    local sync_plugin, load_err = inst:loadSyncPlugin()
    if not sync_plugin then
        finish(false, "sync plugin unavailable: " .. tostring(load_err))
        return
    end
    local feed_id = "feed/" .. config.greader_server_url .. "/feed1.xml"
    local added, add_err = sync_plugin:add_source(
        "Fixture One", config.greader_server_url .. "/feed1.xml", true, false,
        { transport = "account", server_id = feed_id })
    if not added then
        finish(false, "add_source failed: " .. tostring(add_err))
        return
    end
    inst:syncNow()
    UIManager:scheduleIn(3, function()
        local ok, err = pcall(function()
            local plugin2 = inst:loadSyncPlugin()
            local found_unread = false
            local found_read = false
            for _, article in ipairs(plugin2.cache) do
                if article.server_id == "tag:google.com,2005:reader/item/fixture1" then
                    found_unread = true
                end
                if article.title == "Read Fixture Article" then
                    found_read = true
                end
            end
            table.insert(lines, "account_stored=" .. tostring(found_unread))
            table.insert(lines, "unread_only=" .. tostring(not found_read))
            table.insert(lines, "stored_count=" .. tostring(#plugin2.cache))
            local first = nil
            for _, article in ipairs(plugin2.cache) do
                if article.server_id then
                    first = article
                    break
                end
            end
            if not first then
                error("no account article stored")
            end
            local epub = plugin2:epub_path(first, config.news_dir)
            inst:openArticle(epub)
            local pluginq = inst:loadSyncPlugin()
            table.insert(lines, "queue_via_path=" .. tostring(
                pluginq.read_marks_pending ~= nil and next(pluginq.read_marks_pending) ~= nil))
            UIManager:scheduleIn(2, function()
                local okq, errq = pcall(function()
                    local pluginq2 = inst:loadSyncPlugin()
                    local pending_count = 0
                    for _ in pairs(pluginq2.read_marks_pending or {}) do
                        pending_count = pending_count + 1
                    end
                    table.insert(lines, "immediate_flush=" .. tostring(pending_count == 0))
                end)
                if not okq then
                    finish(okq, errq)
                    return
                end
                inst:syncNow()
                UIManager:scheduleIn(3, function()
                    local ok2, err2 = pcall(function()
                        local found_mark = false
                        local fh = io.open(config.greader_state_path, "r")
                        if fh then
                            local data = fh:read("*a")
                            fh:close()
                            found_mark = data and data:find("fixture1", 1, true) ~= nil
                        end
                        table.insert(lines, "marks_flushed=" .. tostring(found_mark))
                        local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                        if screenshot_path then
                            require("device").screen:shot(screenshot_path)
                        end
                    end)
                    finish(ok2, err2)
                end)
            end)
        end)
        if not ok then
            finish(ok, err)
        end
    end)
end

function E2EDriver:runOpmlImportScenario(config, lines, finish)
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    local sync_plugin, load_err = inst:loadSyncPlugin()
    if not sync_plugin then
        finish(false, "sync plugin unavailable: " .. tostring(load_err))
        return
    end
    local opml = table.concat({
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<opml version="2.0"><body>',
        '<outline text="Opml One" xmlUrl="' .. config.feed1_url .. '"/>',
        '<outline text="Opml Two" xmlUrl="' .. config.feed2_url .. '"/>',
        '<outline text="Bad" xmlUrl="notaurl"/>',
        "</body></opml>",
    }, "\n")
    local entries = sync_plugin:parse_opml(opml)
    table.insert(lines, "opml_parsed=" .. tostring(#entries))
    local added, skipped = sync_plugin:import_feeds(entries)
    table.insert(lines, "import_added=" .. tostring(added))
    table.insert(lines, "import_skipped=" .. tostring(skipped))
    local added2, skipped2 = sync_plugin:import_feeds(entries)
    table.insert(lines, "reimport_added=" .. tostring(added2))
    table.insert(lines, "reimport_skipped=" .. tostring(skipped2))
    local plugin2 = inst:loadSyncPlugin()
    local found_origin = false
    for _, source in ipairs(plugin2.sources) do
        if source.origin == "opml" then
            found_origin = true
        end
    end
    table.insert(lines, "import_origin=" .. tostring(found_origin))
    finish(true)
end

function E2EDriver:runChooserServerScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = { url = "", username = "", password = "" }
    local sync_plugin, load_err = inst:loadSyncPlugin()
    if not sync_plugin then
        finish(false, "sync plugin unavailable: " .. tostring(load_err))
        return
    end
    inst:_showAddFeedChooser(sync_plugin)
    UIManager:scheduleIn(1, function()
        local ok, err = pcall(function()
            local function find_button(root, label)
                local seen = {}
                local function has_text(node, seen2)
                    if type(node) ~= "table" or seen2[node] then
                        return false
                    end
                    seen2[node] = true
                    if node.text == label then
                        return true
                    end
                    for _, child in pairs(node) do
                        if type(child) == "table" and has_text(child, seen2) then
                            return true
                        end
                    end
                    return false
                end
                local function walk(node)
                    if type(node) ~= "table" or seen[node] then
                        return nil
                    end
                    seen[node] = true
                    if type(node.onTap) == "function" and has_text(node, {}) then
                        return node
                    end
                    for _, child in pairs(node) do
                        if type(child) == "table" then
                            local found = walk(child)
                            if found then
                                return found
                            end
                        end
                    end
                    return nil
                end
                return walk(root)
            end
            local chooser = nil
            for idx_ = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                if w and w._alfafeed_chooser_dialog then
                    chooser = w
                    break
                end
            end
            table.insert(lines, "chooser_found=" .. tostring(chooser ~= nil))
            if not chooser then
                error("chooser not found")
            end
            local btn = find_button(chooser, "Server account")
            table.insert(lines, "server_btn_found=" .. tostring(btn ~= nil))
            if not btn then
                error("server account button not found")
            end
            for idx_ = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                if w == chooser then
                    break
                end
                if w then
                    UIManager:close(w)
                end
            end
            local Event = require("ui/event")
            local bx = btn.dimen.x + btn.dimen.w / 2
            local by = btn.dimen.y + btn.dimen.h / 2
            table.insert(lines, "btn_dimen=" .. tostring(btn.dimen.x) .. "," .. tostring(btn.dimen.y) .. "," .. tostring(btn.dimen.w) .. "," .. tostring(btn.dimen.h))
            table.insert(lines, "server_btn_pos=" .. tostring(bx) .. "," .. tostring(by))
            UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = bx, y = by } }))
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local modal_ok_tapped = false
                    local function find_ok_def(node, seen)
                        if type(node) ~= "table" or seen[node] then
                            return nil
                        end
                        seen[node] = true
                        if node.text == "OK" and type(node.callback) == "function" then
                            return node
                        end
                        for _, child in pairs(node) do
                            if type(child) == "table" then
                                local found = find_ok_def(child, seen)
                                if found then
                                    return found
                                end
                            end
                        end
                        return nil
                    end
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                        if w and w.buttons then
                            local ok_button = find_ok_def(w, {})
                            if ok_button then
                                ok_button.callback()
                                modal_ok_tapped = true
                                break
                            end
                        end
                    end
                    table.insert(lines, "modal_ok_tapped=" .. tostring(modal_ok_tapped))
                    UIManager:scheduleIn(1, function()
                        local ok3, err3 = pcall(function()
                            for idx_ = #UIManager._window_stack, 1, -1 do
                                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                                if w == inst.settings_widget then
                                    break
                                end
                                if w then
                                    UIManager:close(w)
                                end
                            end
                            table.insert(lines, "settings_shown=" .. tostring(
                                inst.settings_widget ~= nil
                                and UIManager:getTopmostVisibleWidget() == inst.settings_widget))
                            local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                            if screenshot_path then
                                require("device").screen:shot(screenshot_path)
                            end
                        end)
                        finish(ok3, err3)
                    end)
                    return
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok then
            finish(ok, err)
        end
    end)
end

function E2EDriver:runPickerAddScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.settings = {
        _data = {
            server_url = config.greader_server_url,
            server_username = config.greader_username,
            server_password = config.greader_password,
        },
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = {
        url = config.greader_server_url,
        username = config.greader_username,
        password = config.greader_password,
    }
    local sync_plugin, load_err = inst:loadSyncPlugin()
    if not sync_plugin then
        finish(false, "sync plugin unavailable: " .. tostring(load_err))
        return
    end
    sync_plugin._greader_subscriptions = function()
        return {
            {
                id = "feed/" .. config.greader_server_url .. "/feed1.xml",
                title = "Fixture One",
                html_url = config.greader_server_url .. "/feed1.xml",
                categories = {},
            },
        }
    end
    inst:_pickServerFeed(sync_plugin, function(feed)
        inst:openSourceEditor(sync_plugin, nil, {
            transport = "account",
            server_id = feed.id,
            url = feed.html_url,
            name = feed.title,
        })
    end)
    UIManager:scheduleIn(2, function()
        local ok, err = pcall(function()
            local picker = nil
            for idx_ = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                if w and w._alfafeed_picker_dialog then
                    picker = w
                    break
                end
            end
            table.insert(lines, "picker_found=" .. tostring(picker ~= nil))
            if not picker then
                error("picker not found")
            end
            local label_node = nil
            local seen = {}
            local function subtree_has_text(node, seen2, target)
                if type(node) ~= "table" or seen2[node] then
                    return false
                end
                seen2[node] = true
                if node.text == (target or "Fixture One") then
                    return true
                end
                for _, child in pairs(node) do
                    if type(child) == "table" and subtree_has_text(child, seen2, target) then
                        return true
                    end
                end
                return false
            end
            table.insert(lines, "test_row_found=" .. tostring(subtree_has_text(picker, {}, "Test connection")))
            local function walk(node)
                if type(node) ~= "table" or seen[node] or label_node then
                    return
                end
                seen[node] = true
                if type(node.onTap) == "function" and subtree_has_text(node, {}) then
                    label_node = node
                    return
                end
                for _, child in pairs(node) do
                    if type(child) == "table" then
                        walk(child)
                    end
                end
            end
            walk(picker)
            table.insert(lines, "feed_found=" .. tostring(label_node ~= nil))
            if not label_node then
                local texts = {}
                local seen_dbg = {}
                local function walk_dbg(node)
                    if type(node) ~= "table" or seen_dbg[node] or #texts >= 5 then
                        return
                    end
                    seen_dbg[node] = true
                    if node.text then
                        table.insert(texts, tostring(node.text))
                    end
                    for _, child in pairs(node) do
                        if type(child) == "table" then
                            walk_dbg(child)
                        end
                    end
                end
                walk_dbg(picker)
                table.insert(lines, "debug_texts=" .. table.concat(texts, "|"))
                error("feed row not found")
            end
            for idx_ = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                if w == picker then
                    break
                end
                if w then
                    UIManager:close(w)
                end
            end
            local Event = require("ui/event")
            local bx = label_node.dimen.x + label_node.dimen.w / 2
            local by = label_node.dimen.y + label_node.dimen.h / 2
            UIManager:sendEvent(Event:new("Gesture", { ges = "tap", pos = Geom:new{ x = bx, y = by } }))
            UIManager:scheduleIn(2, function()
                local ok2, err2 = pcall(function()
                    table.insert(lines, "editor_opened=" .. tostring(
                        inst.screen_widget ~= nil and inst.screen_widget.title == "Add feed"))
                    local plugin2 = inst:loadSyncPlugin()
                    local persisted = false
                    for _, source in ipairs(plugin2.sources) do
                        if source.transport == "account" and source.server_id then
                            persisted = true
                        end
                    end
                    table.insert(lines, "source_persisted=" .. tostring(persisted))
                    local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                    if screenshot_path then
                        require("device").screen:shot(screenshot_path)
                    end
                end)
                finish(ok2, err2)
            end)
        end)
        if not ok then
            finish(ok, err)
        end
    end)
end

function E2EDriver:runInvalidUrlScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local sync_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/sync.lua"))
    local AlfaFeedSync = sync_chunk()
    local sync_plugin = AlfaFeedSync:new({})
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst:openSourceEditor(sync_plugin, nil)
    local form = inst.screen_widget
    local function find_button_def(node, text, seen)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if node.text == text and type(node.callback) == "function" and node.dimen == nil then
            return node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                local found = find_button_def(child, text, seen)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    local function find_dialog()
        if UIManager._window_stack then
            for idx_ = #UIManager._window_stack, 1, -1 do
                local widget = UIManager._window_stack[idx_].widget
                if widget and widget.title == "Feed URL" then
                    return widget
                end
            end
        end
        return nil
    end
    UIManager:scheduleIn(1, function()
        local ok1, err1 = pcall(function()
            local url_row = form.url_row
            if url_row and url_row.dimen then
                local ges = { ges = "tap", pos = Geom:new{ x = url_row.dimen.x + url_row.dimen.w / 2, y = url_row.dimen.y + url_row.dimen.h / 2 } }
                UIManager:sendEvent(Event:new("Gesture", ges))
            end
            if not find_dialog() and url_row and url_row.onGesture then
                url_row:onGesture({ ges = "tap", pos = Geom:new{ x = url_row.dimen.x + url_row.dimen.w / 2, y = url_row.dimen.y + url_row.dimen.h / 2 } })
            end
            if not find_dialog() and url_row and url_row.onTap then
                url_row.onTap(url_row, nil, { ges = "tap", pos = Geom:new{ x = 1, y = 1 } })
            end
            local dialog = find_dialog()
            table.insert(lines, "dialog_shown=" .. tostring(dialog ~= nil))
            if not dialog then
                error("url dialog did not open")
            end
            dialog:setInputText("notaurl")
            local save_def = find_button_def(dialog, "Save", {})
            table.insert(lines, "save_def_found=" .. tostring(save_def ~= nil))
            save_def.callback()
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local modal_idx, form_idx = nil, nil
                    for idx_ = 1, #UIManager._window_stack do
                        local widget = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                        if widget then
                            local found_title = widget.title == "Could not save source"
                            if not found_title then
                                local seen_widgets = {}
                                local function walk_widgets(node)
                                    if type(node) ~= "table" or seen_widgets[node] or found_title then
                                        return
                                    end
                                    seen_widgets[node] = true
                                    if node.text == "Could not save source" then
                                        found_title = true
                                        return
                                    end
                                    for _, child in pairs(node) do
                                        if type(child) == "table" then
                                            walk_widgets(child)
                                        end
                                    end
                                end
                                walk_widgets(widget)
                            end
                            if found_title then
                                modal_idx = idx_
                            end
                        end
                        if widget == form or widget == inst.screen_widget then
                            form_idx = idx_
                        end
                    end
                    table.insert(lines, "modal_shown=" .. tostring(modal_idx ~= nil))
                    table.insert(lines, "modal_index=" .. tostring(modal_idx))
                    table.insert(lines, "form_index=" .. tostring(form_idx))
                    table.insert(lines, "modal_on_top=" .. tostring(modal_idx ~= nil and form_idx ~= nil and modal_idx > form_idx))
                    local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                    if screenshot_path then
                        require("device").screen:shot(screenshot_path)
                    end
                end)
                finish(ok2, err2)
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runPasswordDialogScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.server_account = {
        url = "http://192.168.1.94:8023",
        username = "joe",
        password = "secret123",
    }
    inst:showServerAccount()
    UIManager:scheduleIn(1, function()
        local ok1, err1 = pcall(function()
            local items = inst.settings_widget and inst.settings_widget.items or {}
            table.insert(lines, "password_row_found=" .. tostring(items[3] ~= nil))
            items[3].callback()
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local dialog = nil
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local widget = UIManager._window_stack[idx_].widget
                        if widget and widget.title == "Password" then
                            dialog = widget
                            break
                        end
                    end
                    table.insert(lines, "dialog_found=" .. tostring(dialog ~= nil))
                    local input_widget = dialog and dialog._input_widget or nil
                    table.insert(lines, "text_type=" .. tostring(input_widget and input_widget.text_type))
                    table.insert(lines, "is_password_type=" .. tostring(input_widget and input_widget.is_password_type))
                    table.insert(lines, "toggle_found=" .. tostring(dialog ~= nil and dialog._password_toggle_widget ~= nil))
                    UIManager:scheduleIn(3, function()
                        for idx_ = #UIManager._window_stack, 1, -1 do
                            local widget = UIManager._window_stack[idx_].widget
                            if widget and widget.text and tostring(widget.text):find("rendered in color", 1, true) then
                                UIManager:close(widget)
                            end
                        end
                        UIManager:forceRePaint()
                        local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                        if screenshot_path then
                            require("device").screen:shot(screenshot_path)
                        end
                        finish(true)
                    end)
                    return
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runServerReachScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = { url = "", username = "", password = "" }
    inst:showServerAccount()
    local function find_button_def(node, text, seen)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if node.text == text and type(node.callback) == "function" and node.dimen == nil then
            return node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                local found = find_button_def(child, text, seen)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    local function topmost_title()
        for idx_ = #UIManager._window_stack, 1, -1 do
            local widget = UIManager._window_stack[idx_].widget
            if widget and widget.title then
                return widget.title, widget
            end
        end
        return nil, nil
    end
    UIManager:scheduleIn(1, function()
        local ok1, err1 = pcall(function()
            inst.settings_widget.items[1].callback()
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local dialog = nil
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local widget = UIManager._window_stack[idx_].widget
                        if widget and widget.title == "Server URL" then
                            dialog = widget
                            break
                        end
                    end
                    table.insert(lines, "dialog_found=" .. tostring(dialog ~= nil))
                    dialog:setInputText("http://127.0.0.1:9")
                    find_button_def(dialog, "Save", {}).callback()
                    UIManager:scheduleIn(2, function()
                        local ok3, err3 = pcall(function()
                            local title = topmost_title()
                            table.insert(lines, "unreachable_modal=" .. tostring(title == "Server unreachable"))
                            table.insert(lines, "unreachable_not_stored=" .. tostring(inst.server_account.url == ""))
                            local modal = select(2, topmost_title())
                            if modal then
                                UIManager:close(modal)
                            end
                            dialog:setInputText(config.greader_server_url)
                            find_button_def(dialog, "Save", {}).callback()
                            UIManager:scheduleIn(2, function()
                                local ok4, err4 = pcall(function()
                                    table.insert(lines, "reachable_stored="
                                        .. tostring(inst.server_account.url == config.greader_server_url))
                                    local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                                    if screenshot_path then
                                        require("device").screen:shot(screenshot_path)
                                    end
                                end)
                                finish(ok4, err4)
                            end)
                        end)
                        if not ok3 then
                            finish(ok3, err3)
                        end
                    end)
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runTestConnScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    local configured_url = config.greader_server_url
    if config.scenario == "auth_fallback" then
        configured_url = configured_url:gsub("^http://", "https://")
    end
    inst.settings = {
        _data = {
            server_url = configured_url,
            server_username = config.greader_username,
            server_password = config.greader_password,
        },
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = {
        url = configured_url,
        username = config.greader_username,
        password = config.greader_password,
    }
    inst:showServerAccount()
    UIManager:scheduleIn(1, function()
        local ok1, err1 = pcall(function()
            inst:_testServerConnection()
            UIManager:scheduleIn(4, function()
                local ok2, err2 = pcall(function()
                    local seen = 0
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local widget = UIManager._window_stack[idx_].widget
                        if widget then
                            seen = seen + 1
                            if seen <= 4 then
                                local body = widget._added_widgets and widget._added_widgets[1] and widget._added_widgets[1].text or ""
                                table.insert(lines, "stack" .. seen .. "_title=" .. tostring(widget.title))
                                table.insert(lines, "stack" .. seen .. "_body=" .. tostring(body):sub(1, 60))
                                table.insert(lines, "stack" .. seen .. "_w=" .. tostring(widget.dimen and widget.dimen.w))
                                table.insert(lines, "stack" .. seen .. "_h=" .. tostring(widget.dimen and widget.dimen.h))
                            end
                        end
                    end
                    table.insert(lines, "stack_depth=" .. tostring(#UIManager._window_stack))
                    local modal_title = nil
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local widget = UIManager._window_stack[idx_].widget
                        if widget and (widget.title == "Connected" or widget.title == "Connection failed") then
                            modal_title = widget.title
                            break
                        end
                        if widget and widget.text and tostring(widget.text):find("rendered in color", 1, true) then
                            UIManager:close(widget)
                        end
                    end
                    table.insert(lines, "modal_title=" .. tostring(modal_title))
                    UIManager:forceRePaint()
                    local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                    if screenshot_path then
                        require("device").screen:shot(screenshot_path)
                    end
                    local Event = require("ui/event")
                    local Geom = require("ui/geometry")
                    local function find_ok(node, seen)
                        if type(node) ~= "table" or seen[node] then
                            return nil
                        end
                        seen[node] = true
                        if node.text == "OK" and type(node.callback) == "function" and node.dimen then
                            return node
                        end
                        for _, child in pairs(node) do
                            if type(child) == "table" then
                                local found = find_ok(child, seen)
                                if found then
                                    return found
                                end
                            end
                        end
                        return nil
                    end
                    local modal_widget = nil
                    for idx_ = #UIManager._window_stack, 1, -1 do
                        local widget = UIManager._window_stack[idx_].widget
                        if widget and widget.title == modal_title then
                            modal_widget = widget
                            break
                        end
                    end
                    local ok_button = modal_widget and find_ok(modal_widget, {}) or nil
                    table.insert(lines, "ok_button_found=" .. tostring(ok_button ~= nil))
                    if ok_button then
                        local ges = { ges = "tap", pos = Geom:new{
                            x = ok_button.dimen.x + ok_button.dimen.w / 2,
                            y = ok_button.dimen.y + ok_button.dimen.h / 2,
                        } }
                        UIManager:sendEvent(Event:new("Gesture", ges))
                    end
                    UIManager:scheduleIn(2, function()
                        local ok3, err3 = pcall(function()
                            local gone = true
                            local top_title = nil
                            for idx_ = #UIManager._window_stack, 1, -1 do
                                local widget = UIManager._window_stack[idx_].widget
                                if widget and widget.title == modal_title then
                                    gone = false
                                end
                                if not top_title and widget and widget.title then
                                    top_title = widget.title
                                end
                            end
                            table.insert(lines, "modal_gone_after_ok=" .. tostring(gone))
                            table.insert(lines, "top_title_after_ok=" .. tostring(top_title))
                            if screenshot_path then
                                require("device").screen:shot(screenshot_path .. ".after-ok.png")
                            end
                        end)
                        finish(ok3, err3)
                    end)
                    return
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runPickerPagesScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.settings = {
        _data = {
            server_url = config.greader_server_url,
            server_username = config.greader_username,
            server_password = config.greader_password,
        },
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = {
        url = config.greader_server_url,
        username = config.greader_username,
        password = config.greader_password,
    }
    local sync_plugin, load_err = inst:loadSyncPlugin()
    if not sync_plugin then
        finish(false, "sync plugin unavailable: " .. tostring(load_err))
        return
    end
    sync_plugin._greader_subscriptions = function()
        local subs = {}
        for n = 1, 11 do
            table.insert(subs, {
                id = "feed/http://x/" .. n,
                title = "Feed" .. n,
                html_url = "http://x/" .. n .. ".xml",
                categories = {},
            })
        end
        return subs
    end
    inst:_pickServerFeed(sync_plugin, function() end)
    local function find_picker()
        for idx_ = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
            if w and w._alfafeed_picker_dialog then
                return w
            end
        end
        return nil
    end
    local function subtree_has_text(node, target, seen)
        if type(node) ~= "table" or seen[node] then
            return false
        end
        seen[node] = true
        if node.text == target then
            return true
        end
        for _, child in pairs(node) do
            if type(child) == "table" and subtree_has_text(child, target, seen) then
                return true
            end
        end
        return false
    end
    local function find_tap_node(root, target)
        local found = nil
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] or found then
                return
            end
            seen[node] = true
            if type(node.onTap) == "function" and subtree_has_text(node, target, {}) then
                found = node
                return
            end
            for _, child in pairs(node) do
                if type(child) == "table" then
                    walk(child)
                end
            end
        end
        walk(root)
        return found
    end
    local function tap_node(node)
        node.onTap()
    end
    UIManager:scheduleIn(2, function()
        local ok1, err1 = pcall(function()
            local picker = find_picker()
            table.insert(lines, "picker_found=" .. tostring(picker ~= nil))
            local next1 = picker and find_tap_node(picker, "Next") or nil
            table.insert(lines, "next1_found=" .. tostring(next1 ~= nil))
            tap_node(next1)
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local picker2 = find_picker()
                    local next2 = picker2 and find_tap_node(picker2, "Next") or nil
                    table.insert(lines, "next2_found=" .. tostring(next2 ~= nil))
                    tap_node(next2)
                    UIManager:scheduleIn(1, function()
                        local ok3, err3 = pcall(function()
                            local picker3 = find_picker()
                            table.insert(lines, "has_feed11=" .. tostring(picker3 ~= nil and subtree_has_text(picker3, "Feed11", {})))
                            table.insert(lines, "has_page33=" .. tostring(picker3 ~= nil and subtree_has_text(picker3, "3 / 3", {})))
                            local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
                            if screenshot_path then
                                require("device").screen:shot(screenshot_path)
                            end
                        end)
                        finish(ok3, err3)
                    end)
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runPickerMultiScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local Geom = require("ui/geometry")
    local Event = require("ui/event")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.settings = {
        _data = {
            server_url = config.greader_server_url,
            server_username = config.greader_username,
            server_password = config.greader_password,
        },
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = {
        url = config.greader_server_url,
        username = config.greader_username,
        password = config.greader_password,
    }
    inst:_openServerPicker()
    local function find_picker()
        for idx_ = #UIManager._window_stack, 1, -1 do
            local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
            if w and w._alfafeed_picker_dialog then
                return w
            end
        end
        return nil
    end
    local function subtree_has_text(node, target, seen)
        if type(node) ~= "table" or seen[node] then
            return false
        end
        seen[node] = true
        if node.text == target then
            return true
        end
        for _, child in pairs(node) do
            if type(child) == "table" and subtree_has_text(child, target, seen) then
                return true
            end
        end
        return false
    end
    local function find_tap_node(root, target)
        local found = nil
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] or found then
                return
            end
            seen[node] = true
            if type(node.onTap) == "function" and subtree_has_text(node, target, {}) then
                found = node
                return
            end
            for _, child in pairs(node) do
                if type(child) == "table" then
                    walk(child)
                end
            end
        end
        walk(root)
        return found
    end
    local function tap_node(node)
        node.onTap()
    end
    UIManager:scheduleIn(2, function()
        local ok1, err1 = pcall(function()
            local picker = find_picker()
            table.insert(lines, "picker_found=" .. tostring(picker ~= nil))
            table.insert(lines, "add_all_label=" .. tostring(picker ~= nil and subtree_has_text(picker, "Add all", {})))
            local row = picker and find_tap_node(picker, "Fixture One") or nil
            table.insert(lines, "row_found=" .. tostring(row ~= nil))
            for idx_ = #UIManager._window_stack, 1, -1 do
                local w = UIManager._window_stack[idx_].widget
                if w and w.text and tostring(w.text):find("rendered in color", 1, true) then
                    UIManager:close(w)
                end
            end
            tap_node(row)
            UIManager:scheduleIn(1, function()
                local ok2, err2 = pcall(function()
                    local picker2 = find_picker()
                    table.insert(lines, "action_label_found="
                        .. tostring(picker2 ~= nil and subtree_has_text(picker2, "Add (1) feeds", {})))
                    local shot = os.getenv("ALFAFEED_SCREENSHOT")
                    if shot then
                        require("device").screen:shot(shot .. ".selected.png")
                    end
                    local action = picker2 and find_tap_node(picker2, "Add (1) feeds") or nil
                    tap_node(action)
                    UIManager:scheduleIn(2, function()
                        local ok3, err3 = pcall(function()
                            local added_modal = false
                            local ok_def = nil
                            local function find_ok_def(node, seen)
                                if type(node) ~= "table" or seen[node] then
                                    return nil
                                end
                                seen[node] = true
                                if node.text == "OK" and type(node.callback) == "function" then
                                    return node
                                end
                                for _, child in pairs(node) do
                                    if type(child) == "table" then
                                        local found = find_ok_def(child, seen)
                                        if found then
                                            return found
                                        end
                                    end
                                end
                                return nil
                            end
                            for idx_ = #UIManager._window_stack, 1, -1 do
                                local w = UIManager._window_stack[idx_].widget
                                if w and w.title == "Feeds added" then
                                    added_modal = true
                                    ok_def = find_ok_def(w, {})
                                    break
                                end
                            end
                            table.insert(lines, "added_modal=" .. tostring(added_modal))
                            if ok_def then
                                ok_def.callback()
                            end
                            UIManager:scheduleIn(1, function()
                                local ok4, err4 = pcall(function()
                                    local plugin2 = inst:loadSyncPlugin()
                                    local account_count = 0
                                    for _, source in ipairs(plugin2.sources) do
                                        if source.transport == "account" then
                                            account_count = account_count + 1
                                        end
                                    end
                                    table.insert(lines, "account_sources=" .. tostring(account_count))
                                    table.insert(lines, "feeds_title=" .. tostring(inst.screen_widget and inst.screen_widget.title))
                                end)
                                finish(ok4, err4)
                            end)
                        end)
                        if not ok3 then
                            finish(ok3, err3)
                        end
                    end)
                end)
                if not ok2 then
                    finish(ok2, err2)
                end
            end)
        end)
        if not ok1 then
            finish(ok1, err1)
        end
    end)
end

function E2EDriver:runSyncFailuresScenario(config, lines, finish)
    local UIManager = require("ui/uimanager")
    local main_chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/main.lua"))
    local AlfaFeed = main_chunk()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.path = self.path .. "/../alfafeed.koplugin"
    inst.ui = self.ui
    inst.news_dir = config.news_dir
    inst.view_mode = "list"
    inst.active_filter = nil
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.refresh = function() end
    inst.saveSettings = function() end
    inst.loadSyncPlugin = function()
        return {
            sync = function(_, _, progress)
                progress("Fetching", "feed", 0, 0, 0, 0, "")
                return {
                    added = 0, fetched = 1, total = 3, exported = 0,
                    images_fetched = 0, images_failed = 0, images_skipped = 0,
                    failed = 1,
                    failures = { { name = "BadFeed", err = "HTTP/1.1 401 Unauthorized" } },
                }
            end,
        }
    end
    inst:syncNow()
    UIManager:scheduleIn(2, function()
        local ok, err = pcall(function()
            local function subtree_has_text(node, target, seen)
                if type(node) ~= "table" or seen[node] then
                    return false
                end
                seen[node] = true
                if node.text == target then
                    return true
                end
                for _, child in pairs(node) do
                    if type(child) == "table" and subtree_has_text(child, target, seen) then
                        return true
                    end
                end
                return false
            end
            local found = false
            for idx_ = 1, #UIManager._window_stack do
                local w = UIManager._window_stack[idx_].widget or UIManager._window_stack[idx_]
                if w and subtree_has_text(w, "BadFeed: HTTP/1.1 401 Unauthorized", {}) then
                    found = true
                    break
                end
            end
            table.insert(lines, "failure_line_found=" .. tostring(found))
            local screenshot_path = os.getenv("ALFAFEED_SCREENSHOT")
            if screenshot_path then
                require("device").screen:shot(screenshot_path)
            end
        end)
        finish(ok, err)
    end)
end

return E2EDriver
