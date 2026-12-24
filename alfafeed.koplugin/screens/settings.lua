local AlfaFeed = ...

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local modals = dofile(plugin_dir .. "/modals.lua")
local nav = dofile(plugin_dir .. "/../ui/nav.lua")
local settings_row_mod = dofile(plugin_dir .. "/../ui/settings_row.lua")
local covers = dofile(plugin_dir .. "/../ui/covers.lua")
local show_modal = modals.show_modal
local close_modal = modals.close_modal
local close_modal_backdrop = modals.close_modal_backdrop
local show_feedback_modal = modals.show_feedback_modal
local bold_modal_title = modals.bold_modal_title
local buildNavBar = nav.buildNavBar
local SettingsRow = settings_row_mod.SettingsRow
local makeImage = covers.makeImage

local function valid_server_url(url)
    if type(url) ~= "string" then
        return false
    end
    local rest = url:match("^https?://(%S+)$")
    if not rest then
        return false
    end
    local hostport = rest:match("^([^/]+)")
    local host = hostport:match("^(.+):%d+$") or hostport
    if host:match("^%b[]$") then
        return host:match("^%[[0-9a-fA-F:]+%]$") ~= nil
    end
    if not host:match("^[A-Za-z0-9.-]+$") then
        return false
    end
    if host:sub(1, 1) == "." or host:sub(1, 1) == "-" or host:sub(-1) == "." or host:sub(-1) == "-" then
        return false
    end
    if host:find("..", 1, true) then
        return false
    end
    return host == "localhost" or host:find(".", 1, true) ~= nil
end

local SettingsScreen = InputContainer:extend{
    items = nil,
    show_parent = nil,
    close_button = nil,
    covers_fullscreen = true,
    title = nil,
    on_close = nil,
    on_back = nil,
}

function SettingsScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:build()
end

function SettingsScreen:build()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local function settingsNavCallback(use_back)
        return function()
            if use_back and self.on_back then
                self.on_back()
            elseif self.on_close then
                self.on_close()
            else
                self.show_parent:closeSettings()
            end
        end
    end
    local top_bar, close_widget, nav_widgets = buildNavBar({
        width = sw,
        title = self.title or _("Settings"),
        title_face = "cfont",
        title_size = 22,
        show_parent = self,
        left = {
            { icon = "chevron.left", callback = settingsNavCallback(true) },
        },
        right = {
            { icon = "close", id = "close", callback = settingsNavCallback(false) },
        },
    })
    self.close_button = close_widget
    self.nav_widgets = nav_widgets

    local sep = LineWidget:new{
        dimen = Geom:new{ w = sw, h = Size.line.medium },
        background = Blitbuffer.COLOR_DARK_GRAY,
    }
    local row_h = math.floor(Size.item.height_large * 1.2)
    local rows = {}
    for _, entry in ipairs(self.items or {}) do
        table.insert(rows, SettingsRow:new{
            width = sw,
            height = row_h,
            icon = entry.icon,
            title = entry.title,
            on_tap = entry.callback,
            right_icon = entry.right_icon,
            show_parent = self.show_parent,
        })
    end
    self[1] = FrameContainer:new{
        padding = 0,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = sw,
        height = sh,
        VerticalGroup:new{
            top_bar,
            sep,
            VerticalGroup:new(rows),
        },
    }
end

function AlfaFeed:showSettings()
    local entries = {
        { name = _("Article expiration"), icon = "info", issue = 27 },
        { name = _("Feeds"), icon = "appbar.menu", issue = 29 },
        { name = _("Servers"), icon = "wifi", issue = 118 },
        { name = _("Fetch-time tag/category filtering"), icon = "appbar.search", issue = 26 },
        { name = _("Storage"), icon = "storage", issue = 24 },
        { name = _("Credits & sponsorship"), icon = "star.full", issue = 28 },
    }
    local items = {}
    for idx_, entry in ipairs(entries) do
        local callback
        if entry.issue == 29 then
            callback = function() self:showFeedManager() end
        elseif entry.issue == 118 then
            callback = function() self:showServersList() end
        elseif entry.issue == 24 then
            callback = function() self:showStorage() end
        else
            callback = function()
                UIManager:show(InfoMessage:new{
                    text = T(_("%1: coming soon (issue #%2)"), entry.name, entry.issue),
                    timeout = 3,
                })
            end
        end
        table.insert(items, {
            icon = entry.icon,
            title = entry.name,
            callback = callback,
        })
    end
    if self.screen_widget then
        UIManager:close(self.screen_widget)
        self.screen_widget = nil
    end
    self.settings_widget = SettingsScreen:new{ items = items, show_parent = self }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:showServersList()
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    local account = self:_refreshServerAccount()
    local items = {}
    if account.url ~= "" then
        table.insert(items, {
            icon = "wifi",
            title = account.url,
            callback = function() self:showServerAccount() end,
        })
    else
        table.insert(items, {
            icon = "wifi",
            title = _("No servers configured"),
            callback = function() end,
        })
    end
    table.insert(items, {
        icon = "plus",
        title = _("Add server"),
        callback = function() self:showServerAccount(true) end,
    })
    self.settings_widget = SettingsScreen:new{
        items = items,
        show_parent = self,
        title = _("Servers"),
        on_close = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:showSettings()
        end,
    }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:showServerAccount(fresh)
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    if fresh then
        self.server_account = { url = "", username = "", password = "" }
    else
        self:_refreshServerAccount()
    end
    local account = self.server_account
    local function masked(value)
        return value ~= "" and "••••••" or _("Not set")
    end
    local function editAccountField(field, title, hint, input_type)
        local dialog
        local buttons = {
            {
                text = _("Cancel"),
                id = "close",
                callback = function()
                    UIManager:close(dialog)
                end,
            },
        }
        table.insert(buttons, {
            text = _("Save"),
            is_enter_default = true,
            callback = function()
                local value = dialog:getInputText() or ""
                local function finish_save()
                    account[field] = value
                    self.settings:saveSetting("server_url", self.server_account.url or "")
                    self.settings:saveSetting("server_username", self.server_account.username or "")
                    self.settings:saveSetting("server_password", self.server_account.password or "")
                    self.settings:flush()
                    UIManager:close(dialog)
                    UIManager:nextTick(function() self:showServerAccount() end)
                end
                if field == "url" then
                    value = value:match("^%s*(.-)%s*$") or ""
                    value = value:gsub("/+$", "")
                    if value ~= "" and not value:match("^https?://") then
                        value = "http://" .. value
                    end
                    if value ~= "" and not valid_server_url(value) then
                        show_feedback_modal(_("Invalid server URL"),
                            _("Enter a valid server URL, for example http://192.168.1.94:8023"))
                        return
                    end
                    if value ~= "" then
                        local busy = InfoMessage:new{ text = _("Checking host…") }
                        UIManager:show(busy)
                        UIManager:nextTick(function()
                            local call_ok, reachable, reach_err = pcall(function()
                                return self:_hostReachable(value)
                            end)
                            UIManager:close(busy)
                            if call_ok and reachable then
                                finish_save()
                                return
                            end
                            show_feedback_modal(_("Server unreachable"),
                                T(_("Could not reach %1: %2\n\nCheck the server address and that the server is running."),
                                    value, tostring(reach_err or reachable or "connection failed")))
                        end)
                        return
                    end
                end
                finish_save()
            end,
        })
        dialog = InputDialog:new{
            title = title,
            input = account[field] or "",
            hint = hint,
            input_type = input_type == "password" and nil or input_type,
            text_type = input_type == "password" and "password" or nil,
            buttons = { buttons },
        }
        show_modal(dialog)
        dialog:onShowKeyboard()
    end
    local items = {
        {
            icon = "wifi",
            title = T(_("Server: %1"), account.url ~= "" and account.url or _("Not set")),
            callback = function() editAccountField("url", _("Server URL"), "https://fresh.example.com") end,
        },
        {
            icon = "info",
            title = T(_("Username: %1"), account.username ~= "" and account.username or _("Not set")),
            callback = function() editAccountField("username", _("Username")) end,
        },
        {
            icon = "info",
            title = T(_("Password: %1"), masked(account.password)),
            callback = function() editAccountField("password", _("Password"), nil, "password") end,
        },
        {
            icon = "wifi",
            title = _("Test connection"),
            callback = function()
                self:_testServerConnection(function() self:_openServerPicker() end)
            end,
        },
    }
    self.settings_widget = SettingsScreen:new{
        items = items,
        show_parent = self,
        title = _("Server account"),
        on_close = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:showSettings()
        end,
    }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:_testServerConnection(on_success)
    local raw_account = self:_refreshServerAccount()
    local missing = {}
    if tostring(raw_account.url or ""):match("^%s*$") then
        table.insert(missing, _("Server URL"))
    end
    if tostring(raw_account.username or ""):match("^%s*$") then
        table.insert(missing, _("Username"))
    end
    if tostring(raw_account.password or "") == "" then
        table.insert(missing, _("Password"))
    end
    if #missing > 0 then
        show_feedback_modal(_("Server account incomplete"),
            T(_("Missing: %1. Fill every field, then test again."), table.concat(missing, ", ")))
        return
    end
    local account = self:_serverAccount()
    if not account or not valid_server_url(account.url) then
        show_feedback_modal(_("Invalid server URL"),
            _("Enter a valid server URL, for example http://192.168.1.94:8023"))
        return
    end
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        show_feedback_modal(_("AlfaFeed unavailable"),
            T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)))
        return
    end
    local busy = InfoMessage:new{ text = _("Connecting…") }
    UIManager:show(busy)
    UIManager:nextTick(function()
        local ok_fetch, subs, err = pcall(function()
            return sync_plugin:_greader_subscriptions()
        end)
        UIManager:close(busy)
        if not ok_fetch then
            subs, err = nil, tostring(subs)
        end
        if not subs then
            local hint = ""
            local url = tostring(account.url or "")
            if not tostring(err):match("^HTTP/")
                and (url:match("^https://192%.168%.") or url:match("^https://10%.")
                or url:match("^https://172%.1[6-9]%.") or url:match("^https://172%.2[0-9]%.")
                or url:match("^https://172%.3[01]%."))
                then
                hint = " " .. _("Hint: local servers usually use http://, not https://.")
            end
            logger.warn("AlfaFeed server connection failed:", tostring(err))
            show_feedback_modal(_("Connection failed"),
                T(_("Connection failed: %1"), tostring(err)) .. hint)
            return
        end
        logger.info("AlfaFeed server connection ok")
        show_feedback_modal(_("Connected"),
            _("Server is alive ✅"), on_success)
    end)
end

function AlfaFeed:showStorage()
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        UIManager:show(InfoMessage:new{
            text = T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)),
            timeout = 3,
        })
        return
    end
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    local items = {
        {
            icon = "storage",
            title = _("Feeds usage"),
            callback = function() self:showStorageUsage(sync_plugin) end,
        },
        {
            icon = "clean-cache",
            title = _("Clean cache"),
            callback = function() self:confirmCleanCache(sync_plugin) end,
        },
    }
    self.settings_widget = SettingsScreen:new{
        items = items,
        show_parent = self,
        title = _("Storage"),
        on_back = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:showSettings()
        end,
        on_close = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:goHome()
        end,
    }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:showStorageUsage(sync_plugin)
    sync_plugin = sync_plugin or self:loadSyncPlugin()
    if not sync_plugin then
        UIManager:show(InfoMessage:new{
            text = _("AlfaFeed sync unavailable"),
            timeout = 3,
        })
        return
    end
    local usage = sync_plugin:storage_usage(self.news_dir)
    logger.info("AlfaFeed feeds usage", "total=" .. usage.total,
        "sources=" .. #usage.sources, "articles=" .. usage.count)
    local function count_label(count, bytes)
        local size = sync_plugin:_format_bytes(bytes)
        if count == 1 then
            return T(_("%1 article · %2"), count, size)
        end
        return T(_("%1 articles · %2"), count, size)
    end
    local items = {}
    if #usage.sources == 0 then
        table.insert(items, { title = _("No articles downloaded") })
    else
        for _, row in ipairs(usage.sources) do
            local meta = count_label(row.count, row.bytes)
            local item = {
                title = row.root and _("News folder") or row.name,
                meta = meta,
            }
            if not row.root then
                local source_name = row.name
                item.callback = function() self:confirmCleanSource(sync_plugin, source_name) end
            end
            table.insert(items, item)
        end
    end
    self:makeScreen(_("Feeds usage"), items, {
        footer_text = count_label(usage.count, usage.total),
        navbar_left = { { icon = "chevron.left", callback = function() self:_storageUsageBack() end } },
        navbar_right = { { icon = "close", callback = function() self:goHome() end } },
    })
end

function AlfaFeed:_storageUsageBack()
    self:closeScreen()
    self:showStorage()
end

function AlfaFeed:confirmCleanSource(sync_plugin, source_name)
    local manifest = sync_plugin:source_deletion_manifest(source_name, self.news_dir)
    local lines = {
        T(_("%1 EPUB files (%2, embedded images included) will be deleted."),
            manifest.epubs, sync_plugin:_format_bytes(manifest.epub_bytes)),
    }
    if manifest.sidecars > 0 then
        table.insert(lines, T(_("%1 sidecar folders (%2) will be deleted."),
            manifest.sidecars, sync_plugin:_format_bytes(manifest.sidecar_bytes)))
    end
    if manifest.other_files > 0 then
        table.insert(lines, T(_("%1 other files (%2) will be deleted."),
            manifest.other_files, sync_plugin:_format_bytes(manifest.other_bytes)))
    end
    if manifest.cache_entries > 0 then
        table.insert(lines, T(_("%1 cached articles for this source will be removed."),
            manifest.cache_entries))
    end
    if manifest.queued > 0 then
        table.insert(lines, T(_("%1 queued articles will be removed."), manifest.queued))
    end
    local icon_size = math.floor(Size.item.height_large * 0.55)
    local modal_rows = {}
    for _, line in ipairs(lines) do
        local row_children = {}
        local icon_widget = self.path and makeImage(self.path .. "/icons/play.svg", icon_size, icon_size)
        if icon_widget then
            table.insert(row_children, icon_widget)
            table.insert(row_children, HorizontalSpan:new{ width = Size.padding.small })
        end
        table.insert(row_children, TextBoxWidget:new{
            text = line,
            width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
            face = Font:getFace("smallinfofont"),
        })
        table.insert(modal_rows, HorizontalGroup:new{
            align = "top",
            unpack(row_children),
        })
    end
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        _added_widgets = {
            bold_modal_title(T(_("Clean data from %1?"), source_name)),
            VerticalSpan:new{ width = Size.padding.default },
            VerticalGroup:new(modal_rows),
        },
        buttons = {
            {
                { text = _("Cancel"), icon = "close", callback = function()
                    close_modal(dialog)
                end },
                { text = _("Delete"), icon = "trash", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    local deleted = sync_plugin:clean_source(source_name, self.news_dir)
                    UIManager:show(InfoMessage:new{
                        text = T(_("%1 EPUB files deleted (%2)."),
                            deleted.epubs, sync_plugin:_format_bytes(deleted.total_bytes)),
                        timeout = 3,
                    })
                    self:showStorageUsage(sync_plugin)
                end },
            },
        },
    }
    show_modal(dialog)
end

function AlfaFeed:confirmCleanCache(sync_plugin)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        _added_widgets = {
            bold_modal_title(_("Clean cache?")),
            VerticalSpan:new{ width = Size.padding.default },
            TextBoxWidget:new{
                text = _("All cached articles and exported EPUB files will be deleted. "
                    .. "Your feeds stay configured, and the next sync fetches everything fresh."),
                width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
                face = Font:getFace("infofont"),
            },
        },
        buttons = {
            {
                { text = _("Cancel"), icon = "close", callback = function()
                    close_modal(dialog)
                end },
                { text = _("Clean cache"), icon = "refresh", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    local counts = sync_plugin:clean_cache(self.news_dir)
                    UIManager:show(InfoMessage:new{
                        text = T(_("%1 cached articles, %2 queued and %3 files deleted."),
                            counts.articles, counts.queued, counts.files),
                        timeout = 3,
                    })
                end },
            },
        },
    }
    show_modal(dialog)
end

return {
    SettingsScreen = SettingsScreen,
}
