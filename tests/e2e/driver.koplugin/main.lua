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
        if config.scenario == "form_keyboard" then
            local okf, errf = pcall(function()
                self:runFormKeyboardScenario(config, lines, finish)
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

return E2EDriver
