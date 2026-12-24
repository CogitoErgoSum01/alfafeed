local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconButton = require("ui/widget/iconbutton")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local FocusManager = require("ui/widget/focusmanager")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local LuaSettings = require("luasettings")
local RightContainer = require("ui/widget/container/rightcontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template
local plugin_dir = assert(debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$"), "alfafeed: cannot resolve plugin directory")
local paths = dofile(plugin_dir .. "/util/paths.lua")
local dates = dofile(plugin_dir .. "/util/dates.lua")
local order = dofile(plugin_dir .. "/util/order.lua")
local snippets = dofile(plugin_dir .. "/util/snippets.lua")
local normalizePath = paths.normalizePath
local basename = paths.basename
local dirname = paths.dirname
local lower = paths.lower
local stripExt = paths.stripExt
local isNewsFile = paths.isNewsFile
local fileMtime = paths.fileMtime
local normalize_order_by = order.normalize_order_by
local parse_published_epoch = dates.parse_published_epoch
local random_seed_value = order.random_seed_value
local arrange_random_no_adjacent = order.arrange_random_no_adjacent
local ageText = snippets.ageText
local contains = snippets.contains
local cleanSnippet = snippets.cleanSnippet
local epubSnippet = snippets.epubSnippet
local readSnippetFromFile = snippets.readSnippetFromFile
local ensureItemSnippet = snippets.ensureItemSnippet
local covers = dofile(plugin_dir .. "/ui/covers.lua")
local row_mod = dofile(plugin_dir .. "/ui/row.lua")
local nav = dofile(plugin_dir .. "/ui/nav.lua")
local settings_row_mod = dofile(plugin_dir .. "/ui/settings_row.lua")
local epubCoverImage = covers.epubCoverImage
local findSidecarImage = covers.findSidecarImage
local ensureItemCover = covers.ensureItemCover
local makeImage = covers.makeImage
local Row = row_mod.Row
local fileIcon = nav.fileIcon
local iconBtn = nav.iconBtn
local buildNavBar = nav.buildNavBar
local SettingsRow = settings_row_mod.SettingsRow
local news_mod = dofile(plugin_dir .. "/screens/news.lua")
local NewsScreen = news_mod.NewsScreen
local modals = dofile(plugin_dir .. "/screens/modals.lua")
local show_modal = modals.show_modal
local close_modal_backdrop = modals.close_modal_backdrop
local show_feedback_modal = modals.show_feedback_modal
local bold_modal_title = modals.bold_modal_title
local close_modal = modals.close_modal
local modal_row = modals.modal_row

local SETTINGS_FILE_NAME = "alfafeed.lua"
local CATEGORIES_FILE_NAME = "alfafeed_categories.lua"
local DOWNLOADS_DIR_NAME = "alfafeed_downloads"
local SERVER_REACH_TIMEOUT = 5

local AlfaFeed = WidgetContainer:extend{
    name = "alfafeed",
    settings = nil,
    settings_file = DataStorage:getSettingsDir() .. "/" .. SETTINGS_FILE_NAME,
    news_dir = nil,
    view_mode = "blog", -- list | blog
    order_by = "random",
    active_filter = nil,
    category_map = nil,
    nav_stack = nil,
    screen_widget = nil,
    filters_widget = nil,
}

AlfaFeed._normalize_order_by = normalize_order_by

AlfaFeed._parse_published_epoch = parse_published_epoch

AlfaFeed._random_seed_value = random_seed_value

assert(loadfile(plugin_dir .. "/screens/filters.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/screens/settings.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/screens/add_feed.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/screens/feed_manager.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/screens/server_picker.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/screens/source_editor.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/core/articles.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/core/server_account.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/core/readstate.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/core/sync_ui.lua"))(AlfaFeed)
assert(loadfile(plugin_dir .. "/screens/article_end.lua"))(AlfaFeed)

function AlfaFeed:init()
    self.settings = LuaSettings:open(self.settings_file)
    self.news_dir = normalizePath(self.settings:readSetting("news_dir")) or self:detectDefaultDir()
    self.view_mode = self.settings:readSetting("view_mode") or "blog"
    if self.view_mode ~= "list" and self.view_mode ~= "blog" then
        self.view_mode = "list"
    end
    self.order_by = normalize_order_by(self.settings:readSetting("order_by"))
    self.server_account = {
        url = self.settings:readSetting("server_url") or "",
        username = self.settings:readSetting("server_username") or "",
        password = self.settings:readSetting("server_password") or "",
    }
    self.active_filter = self.settings:readSetting("active_filter")
    self.nav_stack = {}
    self:loadCategoryMap()
    self.ui.menu:registerToMainMenu(self)
end

function AlfaFeed:detectDefaultDir()
    return DataStorage:getFullDataDir() .. "/" .. DOWNLOADS_DIR_NAME .. "/"
end

function AlfaFeed:saveSettings()
    local disk = self:_diskServerTrio()
    if disk and self.settings and type(self.settings.data) == "table" then
        local keys = { url = "server_url", username = "server_username", password = "server_password" }
        for field, key in pairs(keys) do
            if disk[field] == "" then
                self.settings.data[key] = nil
            else
                self.settings.data[key] = disk[field]
            end
        end
    end
    self.settings:saveSetting("news_dir", self.news_dir)
    self.settings:saveSetting("view_mode", self.view_mode)
    self.settings:saveSetting("order_by", normalize_order_by(self.order_by))
    self.settings:saveSetting("active_filter", self.active_filter)
    self.settings:saveSetting("opened_articles", self:_openedArticlePaths())
    self.settings:flush()
end

function AlfaFeed:addToMainMenu(menu_items)
    menu_items.alfafeed = {
        text = _("AlfaFeed"),
        sorting_hint = "tools",
        callback = function() self:open() end,
    }
end

function AlfaFeed:open()
    self.nav_stack = {}
    self:showSources()
    self:_scheduleReadStateSync()
end

function AlfaFeed:closeScreen()
    if self.screen_widget or self.settings_widget then
        local has_other = false
        for _, e in ipairs(UIManager._window_stack) do
            local w = e.widget
            if w ~= self.screen_widget and w ~= self.settings_widget then
                has_other = true
                break
            end
        end
        if not has_other then
            local FileManager = require("apps/filemanager/filemanager")
            FileManager:showFiles()
        end
    end
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    if self.screen_widget then
        UIManager:close(self.screen_widget)
        self.screen_widget = nil
    end
end

function AlfaFeed:closeSettings()
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    self:showSources()
end

function AlfaFeed:refresh()
    local cur = self.nav_stack[#self.nav_stack]
    if not cur then self:showSources() return end
    if cur.kind == "search" then self:showSearchResults(cur.query, true) return end
    if self.view_mode == "list" then
        self:showAllArticles(true)
        return
    end
    if cur.kind == "sources" then self:showSources(true) return end
    if cur.kind == "all" then self:showAllArticles(true) return end
    self:showSources()
end

function AlfaFeed:push(state, render_now)
    table.insert(self.nav_stack, state)
    if render_now ~= false then self:refresh() end
end

function AlfaFeed:goHome()
    self.nav_stack = {}
    self:showSources()
end

function AlfaFeed:loadSyncPlugin()
    local path = (self.path and (self.path .. "/sync.lua")) or (DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin/sync.lua")
    local ok, AlfaFeedSync = pcall(dofile, path)
    if not ok or type(AlfaFeedSync) ~= "table" then
        return nil, AlfaFeedSync
    end
    local plugin = AlfaFeedSync:new({})
    plugin.server_account = self:_serverAccount()
    return plugin
end

function AlfaFeed:makeScreen(title, items, opts)
    opts = opts or {}
    self:closeScreen()
    local screen
    screen = NewsScreen:new{
        title = title,
        items = items,
        view_mode = self.view_mode,
        logo_path = (self.path and (self.path .. "/logo.svg"))
            or (DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin/logo.svg"),
        on_home = function() self:goHome() end,
        on_settings = function() self:showSettings() end,
        on_close = function() self:closeScreen() end,
        on_search = function() self:openSearch() end,
        on_filter = function() self:openViewFilterDialog() end,
        on_sync = function() self:syncNow() end,
        navbar_left = opts.navbar_left,
        navbar_right = opts.navbar_right,
        footer_count = opts.footer_count,
        footer_filter = opts.footer_filter,
        footer_text = opts.footer_text,
        compact_rows = opts.compact_rows,
        show_parent = self,
    }
    self.screen_widget = screen
    UIManager:show(screen)
end

return AlfaFeed

