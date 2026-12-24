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

function AlfaFeed:_diskServerTrio()
    local handle = io.open(self.settings_file, "r")
    if not handle then
        return nil
    end
    handle:close()
    local ok, fresh = pcall(function() return LuaSettings:open(self.settings_file) end)
    if not ok or not fresh then
        return nil
    end
    return {
        url = fresh:readSetting("server_url") or "",
        username = fresh:readSetting("server_username") or "",
        password = fresh:readSetting("server_password") or "",
    }
end

function AlfaFeed:_refreshServerAccount()
    local disk = self:_diskServerTrio()
    if disk then
        self.server_account = disk
    end
    if not self.server_account then
        self.server_account = { url = "", username = "", password = "" }
    end
    return self.server_account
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

function AlfaFeed:loadCategoryMap()
    self.category_map = { by_source = {}, categories = {} }
    local candidates = {
        DataStorage:getSettingsDir() .. "/" .. CATEGORIES_FILE_NAME,
    }
    for idx_, p in ipairs(candidates) do
        local ok, t = pcall(dofile, p)
        if ok and type(t) == "table" then
            if type(t.by_source) == "table" then self.category_map.by_source = t.by_source end
            if type(t.categories) == "table" then self.category_map.categories = t.categories end
            return
        end
    end
end

function AlfaFeed:saveCategoryMap()
    if not self.category_map then
        return
    end
    local path = DataStorage:getSettingsDir() .. "/" .. CATEGORIES_FILE_NAME
    local settings = LuaSettings:open(path)
    settings:saveSetting("by_source", self.category_map.by_source or {})
    settings:saveSetting("categories", self.category_map.categories or {})
    settings:flush()
end

function AlfaFeed:saveCategoryForSource(old_name, new_name, category)
    if not self.category_map then
        self:loadCategoryMap()
    end
    local m = self.category_map.by_source
    local function clear(name)
        if not name then
            return
        end
        m[name] = nil
        m[lower(name)] = nil
        m[stripExt(name)] = nil
    end
    if old_name and old_name ~= new_name then
        clear(old_name)
    end
    clear(new_name)
    if category and category ~= "" then
        m[new_name] = category
    end
    self:saveCategoryMap()
end

function AlfaFeed:_openedArticlePaths()
    if type(self._opened_article_paths) == "table" then
        return self._opened_article_paths
    end
    local paths = {}
    if self.settings and self.settings.readSetting then
        local saved = self.settings:readSetting("opened_articles")
        if type(saved) == "table" then
            paths = saved
        end
    end
    self._opened_article_paths = paths
    return paths
end

function AlfaFeed:_markArticleOpened(path)
    if not path then return end
    local paths = self:_openedArticlePaths()
    paths[path] = true
    self._opened_article_paths = paths
    if self.settings then
        self.settings:saveSetting("opened_articles", paths)
        if self.settings.flush then self.settings:flush() end
    end
end

function AlfaFeed:_applyReadPaths(paths)
    for _, path in ipairs(paths or {}) do
        self:_markArticleOpened(path)
    end
end

function AlfaFeed:categoryForSource(source_name)
    local m = self.category_map and self.category_map.by_source or {}
    local n = tostring(source_name or "")
    return m[n] or m[lower(n)] or m[stripExt(n)]
end

function AlfaFeed:sourceDisplayFlags(source_name)
    if not self._display_sync_plugin then
        local plugin = self:loadSyncPlugin()
        if not plugin then
            return {}
        end
        self._display_sync_plugin = plugin
    end
    for _, s in ipairs(self._display_sync_plugin.sources) do
        if s.name == source_name then
            return s
        end
    end
    return {}
end

function AlfaFeed:availableCategories()
    local seen, out = {}, {}
    for idx_, cat in pairs(self.category_map and self.category_map.by_source or {}) do
        local c = tostring(cat)
        if c ~= "" and not seen[c] then seen[c] = true table.insert(out, c) end
    end
    table.sort(out, function(a,b) return lower(a) < lower(b) end)
    return out
end

function AlfaFeed:itemMatchesFilter(source_name)
    local f = self.active_filter
    if not f or not f.value or f.value == "" then return true end
    if f.kind == "source" then return lower(source_name) == lower(f.value) end
    if f.kind == "category" then
        local cat = self:categoryForSource(source_name)
        return cat and lower(cat) == lower(f.value)
    end
    return true
end

function AlfaFeed:filterLabel()
    local f = self.active_filter
    if not f or not f.value or f.value == "" then return _("all") end
    return (f.kind or "filter") .. ":" .. f.value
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

function AlfaFeed:listSources()
    local out = {}
    local dir = normalizePath(self.news_dir)
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then return out end
    for entry in lfs.dir(dir) do
        if entry ~= "." and entry ~= ".." then
            local full = dir .. entry
            if lfs.attributes(full, "mode") == "directory" then
                local count, latest = 0, 0
                for f in lfs.dir(full) do
                    if f ~= "." and f ~= ".." and isNewsFile(f) then
                        local p = full .. "/" .. f
                        if lfs.attributes(p, "mode") == "file" then
                            count = count + 1
                            local mt = fileMtime(p)
                            if mt > latest then latest = mt end
                        end
                    end
                end
                table.insert(out, { name = entry, path = full .. "/", count = count, latest = latest })
            end
        end
    end
    table.sort(out, function(a,b)
        if (a.latest or 0) ~= (b.latest or 0) then return (a.latest or 0) > (b.latest or 0) end
        return lower(a.name) < lower(b.name)
    end)
    return out
end

function AlfaFeed:_readingTimeLabel(relpath)
    if not self._word_sync then
        local sync_plugin = self:loadSyncPlugin()
        if not sync_plugin or type(sync_plugin.reading_time_label) ~= "function" then
            return nil
        end
        self._word_sync = sync_plugin
    end
    if type(self._word_sync.reading_time_label) ~= "function" then
        return nil
    end
    return self._word_sync:reading_time_label(relpath)
end

function AlfaFeed:collectArticles(source_path, source_name)
    local items = {}
    local opened_paths = self:_openedArticlePaths()
    if not source_path or lfs.attributes(source_path, "mode") ~= "directory" then return items end
    for entry in lfs.dir(source_path) do
        if entry ~= "." and entry ~= ".." and isNewsFile(entry) then
            local full = source_path .. entry
            if lfs.attributes(full, "mode") == "file" then
                local source = source_name or basename(source_path:gsub("/+$", ""))
                if self:itemMatchesFilter(source) then
                    local mtime = fileMtime(full)
                    local title = stripExt(entry)
                    local cat = self:categoryForSource(source)
                    local flags = self:sourceDisplayFlags(source)
                    local meta = source
                    local reading = self:_readingTimeLabel(source .. "/" .. entry)
                    if reading then meta = meta .. " · " .. reading end
                    meta = meta .. " · " .. ageText(mtime)
                    if cat and cat ~= "" then meta = meta .. " · " .. cat end
                    table.insert(items, {
                        kind = "article",
                        title = title,
                        meta = meta,
                        path = full,
                        source = source,
                        mtime = mtime,
                        opened = opened_paths[full] == true,
                        hide_title = flags.show_title == false,
                        hide_snippet = flags.show_description == false,
                        hide_image = flags.show_image == false,
                        callback = function() self:openArticle(full) end,
                        hold_callback = function() self:showArticleActions(full, title) return true end,
                    })
                end
            end
        end
    end
    table.sort(items, function(a,b)
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    return items
end

function AlfaFeed:_clearRandomOrder()
    if self.settings then
        self.settings:saveSetting("random_order", nil)
        self.settings:flush()
    end
end

function AlfaFeed:collectAllArticles(apply_order)
    local all = {}
    local opened_paths = self:_openedArticlePaths()
    local dir = normalizePath(self.news_dir)
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then return all end
    local function walk(path, source_name)
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then
                local full = path .. entry
                local mode = lfs.attributes(full, "mode")
                if mode == "directory" then
                    walk(full .. "/", entry)
                elseif mode == "file" and isNewsFile(entry) then
                    local source = source_name or _("Unsorted")
                    if self:itemMatchesFilter(source) then
                        local mtime = fileMtime(full)
                        local title = stripExt(entry)
                        local cat = self:categoryForSource(source)
                        local flags = self:sourceDisplayFlags(source)
                        local meta = source
                        local reading = self:_readingTimeLabel(source .. "/" .. entry)
                        if reading then meta = meta .. " · " .. reading end
                        meta = meta .. " · " .. ageText(mtime)
                        if cat and cat ~= "" then meta = meta .. " · " .. cat end
                        table.insert(all, {
                            kind = "article",
                            title = title,
                            meta = meta,
                            path = full,
                            source = source,
                            mtime = mtime,
                            opened = opened_paths[full] == true,
                            hide_title = flags.show_title == false,
                            hide_snippet = flags.show_description == false,
                            hide_image = flags.show_image == false,
                            callback = function() self:openArticle(full) end,
                            hold_callback = function() self:showArticleActions(full, title) return true end,
                        })
                    end
                end
            end
        end
    end
    walk(dir, nil)
    local order = "date_added"
    if apply_order ~= false then
        order = normalize_order_by(self.order_by)
    end
    if order == "random" and apply_order ~= false then
        local stored = self.settings and self.settings.readSetting
            and self.settings:readSetting("random_order") or nil
        local index = {}
        if type(stored) == "table" then
            for idx_, path in ipairs(stored) do
                index[path] = idx_
            end
        end
        local known, unknown = {}, {}
        for _, item in ipairs(all) do
            if index[item.path] then
                table.insert(known, item)
            else
                table.insert(unknown, item)
            end
        end
        math.randomseed(random_seed_value())
        if #known > 0 then
            table.sort(known, function(a, b) return index[a.path] < index[b.path] end)
            local last_source = known[#known] and known[#known].source or nil
            unknown = arrange_random_no_adjacent(unknown, last_source)
            for _, item in ipairs(unknown) do
                table.insert(known, item)
            end
            all = known
        else
            all = arrange_random_no_adjacent(all, nil)
        end
        if self.settings then
            local paths = {}
            for _, item in ipairs(all) do
                table.insert(paths, item.path)
            end
            self.settings:saveSetting("random_order", paths)
            self.settings:flush()
        end
        return all
    end
    local published = {}
    if order == "date_published" and apply_order ~= false then
        local plugin = self:loadSyncPlugin()
        if plugin then
            for _, cached in ipairs(plugin.cache or {}) do
                local path = cached.path
                if not path and plugin.epub_path then
                    path = plugin:epub_path(cached, self.news_dir)
                end
                if path then
                    published[path] = parse_published_epoch(cached.published_at)
                end
            end
        end
    end
    table.sort(all, function(a, b)
        local cmp = 0
        if order == "date_published" then
            local ea, eb = published[a.path], published[b.path]
            if ea and eb then
                if ea ~= eb then cmp = ea > eb and -1 or 1 end
            elseif ea then
                cmp = -1
            elseif eb then
                cmp = 1
            end
        elseif order == "feed" then
            local sa, sb = lower(a.source), lower(b.source)
            if sa ~= sb then cmp = sa < sb and -1 or 1 end
        elseif order == "name" then
            local ta, tb = lower(a.title), lower(b.title)
            if ta ~= tb then cmp = ta < tb and -1 or 1 end
        elseif order == "read" then
            if (a.opened or false) ~= (b.opened or false) then
                cmp = a.opened and -1 or 1
            end
        elseif order == "unread" then
            if (a.opened or false) ~= (b.opened or false) then
                cmp = a.opened and 1 or -1
            end
        end
        if cmp ~= 0 then return cmp < 0 end
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    return all
end

function AlfaFeed:_tcp_connect(host, port, timeout)
    local socket = require("socket")
    local conn = socket.tcp()
    conn:settimeout(timeout)
    local ok, err = conn:connect(host, port)
    conn:close()
    return ok ~= nil, err
end

function AlfaFeed:_hostReachable(url)
    local scheme = url:match("^(https?)://")
    local rest = url:match("^https?://(%S+)$")
    if not scheme or not rest then
        return false, "invalid URL"
    end
    local hostport = rest:match("^([^/]+)")
    local host, port = hostport:match("^(.+):(%d+)$")
    if not host then
        host = hostport
        port = scheme == "https" and "443" or "80"
    end
    if host:match("^%b[]$") then
        host = host:sub(2, -2)
    end
    return self:_tcp_connect(host, tonumber(port), SERVER_REACH_TIMEOUT)
end

function AlfaFeed:_serverAccount()
    local account = self.server_account
    if type(account) ~= "table" then
        return nil
    end
    local url = tostring(account.url or ""):gsub("/+$", "")
    local username = tostring(account.username or "")
    local password = tostring(account.password or "")
    if url == "" or username == "" or password == "" then
        return nil
    end
    return { url = url, username = username, password = password }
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

function AlfaFeed:_networkOnline()
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.isOnline then
        return NetworkMgr:isOnline()
    end
    return false
end

function AlfaFeed:_runReadStateSync()
    local plugin = self:loadSyncPlugin()
    if not plugin then return end
    local result = plugin:sync_read_state(self.news_dir)
    self:_applyReadPaths(result and result.read_paths)
    local opened = self.settings and self.settings:readSetting("opened_articles") or {}
    local queued = false
    for _, article in ipairs(plugin.cache or {}) do
        if article.server_id and not article.is_read then
            local path = plugin:epub_path(article, self.news_dir)
            if path and opened[path] then
                if plugin:queue_read_mark(article.server_id) then
                    queued = true
                end
            end
        end
    end
    if queued then
        plugin:_flush_read_marks()
    end
    if self.screen_widget and result and result.read_marked and result.read_marked > 0 then
        self:refresh()
    end
end

function AlfaFeed:_flushPendingReadMarks()
    local plugin = self:loadSyncPlugin()
    if not plugin then return end
    plugin:_flush_read_marks()
end

function AlfaFeed:_scheduleReadStateSync()
    if self._read_state_sync_scheduled then return end
    self._read_state_sync_scheduled = true
    UIManager:scheduleIn(0.5, function()
        self._read_state_sync_scheduled = false
        if self:_networkOnline() then
            if self.screen_widget then
                self:_runReadStateSync()
            else
                self:_flushPendingReadMarks()
            end
        end
    end)
end

function AlfaFeed:onNetworkConnected()
    self:_scheduleReadStateSync()
end

function AlfaFeed:syncNow()
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenOnline(function()
        local plugin, load_err = self:loadSyncPlugin()
        if not plugin then
            UIManager:show(InfoMessage:new{
                text = T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)),
                timeout = 3,
            })
            return
        end
        self:_clearRandomOrder()
        local Trapper = require("ui/trapper")
        local time = require("ui/time")
        local function show_summary(lines)
            local face = Font:getFace("cfont", 20)
            local icon_size = math.floor(face.size * 1.3)
            local max_width = math.floor(Screen:getWidth() * 0.8) - icon_size - Size.padding.large
            local rows = {}
            for _, line in ipairs(lines) do
                local icon_widget
                if line.icon then
                    icon_widget = IconWidget:new{
                        icon = line.icon, width = icon_size, height = icon_size, alpha = true,
                    }
                else
                    icon_widget = HorizontalSpan:new{ width = icon_size }
                end
                table.insert(rows, HorizontalGroup:new{
                    align = "center",
                    icon_widget,
                    HorizontalSpan:new{ width = Size.padding.large },
                    TextWidget:new{ text = line.text, face = face, max_width = max_width },
                })
            end
            table.insert(rows, VerticalSpan:new{ width = math.floor(face.size * 1.3) })
            local dialog
            table.insert(rows, Button:new{
                text = _("Ok"),
                radius = Size.radius.button,
                padding_h = Size.padding.large,
                padding_v = Size.padding.large,
                callback = function() UIManager:close(dialog) end,
            })
            local frame = FrameContainer:new{
                padding = Size.padding.default,
                background = Blitbuffer.COLOR_WHITE,
                bordersize = Size.border.window,
                radius = Size.radius.window,
                VerticalGroup:new{ align = "center", unpack(rows) },
            }
            dialog = CenterContainer:new{
                dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() },
                frame,
            }
            show_modal(dialog)
        end
        Trapper:wrap(function()
            local co = coroutine.running()
            local cancel_requested = false
            local detail_face = Font:getFace("cfont", 20)
            local phase_face = Font:getFace("infofont")
            local box_width = math.floor(Screen:getWidth() * 0.8)
            local icon_size = math.floor(phase_face.size * 1.3)
            local text_width = box_width - icon_size - Size.padding.large
            local phase_box = TextWidget:new{
                text = _("Syncing…"),
                face = phase_face,
                bold = true,
                max_width = text_width,
            }
            local name_box = TextBoxWidget:new{
                text = "",
                face = detail_face,
                width = box_width,
                height = math.floor(detail_face.size * 1.3),
                alignment = "center",
            }
            local source_box = TextWidget:new{
                text = "",
                face = detail_face,
                bold = true,
                max_width = text_width,
            }
            local counts_box = TextWidget:new{
                text = "",
                face = detail_face,
                max_width = text_width,
            }
            local function modal_icon(name)
                return IconWidget:new{ icon = name, width = icon_size, height = icon_size, alpha = true }
            end
            local logo_path = (self.path and (self.path .. "/logo.svg"))
                or (DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin/logo.svg")
            local phase_icon = makeImage(logo_path, icon_size, icon_size) or modal_icon("book.opened")
            local phase_row = HorizontalGroup:new{
                align = "center",
                phase_icon,
                HorizontalSpan:new{ width = Size.padding.large },
                phase_box,
            }
            local bookmark_icon = modal_icon("bookmark")
            local source_blank = HorizontalSpan:new{ width = icon_size }
            local source_row = HorizontalGroup:new{
                align = "center",
                source_blank,
                HorizontalSpan:new{ width = Size.padding.large },
                source_box,
            }
            local assets_icon = modal_icon("wifi")
            local counts_blank = HorizontalSpan:new{ width = icon_size }
            local counts_row = HorizontalGroup:new{
                align = "center",
                counts_blank,
                HorizontalSpan:new{ width = Size.padding.large },
                counts_box,
            }
            local function set_row_icon(row, widget)
                if row[1] ~= widget then
                    row[1] = widget
                    row:resetLayout()
                end
            end
            local modal_group = VerticalGroup:new{
                align = "center",
                phase_row,
                VerticalSpan:new{ width = math.floor(detail_face.size * 1.3) },
                source_row,
                name_box,
                counts_row,
                VerticalSpan:new{ width = math.floor(detail_face.size * 1.3) },
                Button:new{
                    text = _("Cancel"),
                    radius = Size.radius.button,
                    padding_h = Size.padding.large,
                    padding_v = Size.padding.large,
                    callback = function() cancel_requested = true end,
                },
            }
            local dialog = FrameContainer:new{
                padding = Size.padding.default,
                background = Blitbuffer.COLOR_WHITE,
                bordersize = Size.border.window,
                radius = Size.radius.window,
                modal_group,
            }
            local centered = CenterContainer:new{
                dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() },
                dialog,
            }
            local last_check = time.now()
            local phase_labels = {
                Fetching = { _("Fetching XML"), 1 },
                Images = { _("Fetching images"), 2 },
                Building = { _("Building EPUBs"), 3 },
            }
            local function progress(phase, name, done, total, _fetched, _failed, source_name)
                if cancel_requested then return false end
                local phase_label = phase_labels[phase]
                if phase_label then
                    phase_box:setText(string.format("%s (%d/3)", phase_label[1], phase_label[2]))
                else
                    phase_box:setText(phase or "")
                end
                name_box:setText(name or "")
                local show_source = phase ~= "Fetching" and source_name ~= nil and source_name ~= ""
                source_box:setText(show_source and source_name or "")
                set_row_icon(source_row, show_source and bookmark_icon or source_blank)
                set_row_icon(counts_row, phase == "Images" and assets_icon or counts_blank)
                if phase == "Images" then
                    counts_box:setText(string.format(_("Downloading %d/%d assets"), done or 0, total or 0))
                else
                    counts_box:setText("")
                end
                for _, box in ipairs({ phase_box, name_box, source_box, counts_box }) do
                    if not box._bb and type(box.update) == "function" then box:update() end
                end
                phase_row:resetLayout()
                source_row:resetLayout()
                counts_row:resetLayout()
                modal_group:resetLayout()
                centered:paintTo(Screen.bb, 0, 0)
                if dialog.dimen then
                    Screen:refreshUI(dialog.dimen.x, dialog.dimen.y, dialog.dimen.w, dialog.dimen.h)
                end
                if time.to_ms(time.since(last_check)) > 1000 then
                    last_check = time.now()
                    local go_on_func = function() coroutine.resume(co, true) end
                    UIManager:scheduleIn(0.05, go_on_func)
                    coroutine.yield()
                    UIManager:unschedule(go_on_func)
                end
                return not cancel_requested
            end
            show_modal(centered)
            UIManager:forceRePaint()
            local ok, result = pcall(function()
                return plugin:sync(self.news_dir, progress)
            end)
            UIManager:close(centered)
            if ok then
                self:refresh()
                local sync_lines = {
                    { icon = "check", text = T(_("Fetched: %1, new: +%2, %3 total"),
                        result.fetched or 0, result.added, result.total) },
                    { icon = "book.opened", text = T(_("Exported: %1"), result.exported) },
                    { icon = "wifi", text = T(_("Images: %1 fetched, %2 failed, %3 skipped"),
                        result.images_fetched or 0, result.images_failed or 0, result.images_skipped or 0) },
                }
                if result.failed and result.failed > 0 then
                    table.insert(sync_lines, { icon = "notice-warning",
                        text = T(_("Errors: %1 sources failed"), result.failed) })
                    for failure_idx = 1, #(result.failures or {}) do
                        local failure = result.failures[failure_idx]
                        table.insert(sync_lines, { icon = "notice-warning",
                            text = T(_("%1: %2"), failure.name, tostring(failure.err):sub(1, 120)) })
                    end
                end
                show_summary(sync_lines)
                return
            end
            if not tostring(result):find("AlfaFeedSyncCancelled", 1, true) then
                logger.warn("AlfaFeed sync failed:", result)
                show_summary({ { icon = "notice-warning", text = _("AlfaFeed sync failed.") } })
                return
            end
            local partial = plugin._sync_partial
            local keep = Trapper:confirm(_("Sync cancelled. Keep the articles downloaded so far?"),
                _("Rollback"), _("Keep"))
            if keep and partial then
                plugin:fetch_kept_images(partial.added)
                plugin:export_articles(partial.added, self.news_dir)
                plugin:save_cache()
            elseif partial then
                for _, path in ipairs(partial.built) do
                    os.remove(path)
                end
                plugin:load_cache()
            end
            plugin:_cleanup_pending_images()
            plugin._sync_partial = nil
            self:refresh()
            local cancel_text = keep and _("Sync cancelled. Downloaded articles kept.")
                or _("Sync cancelled. Rolled back.")
            if partial then
                show_summary({
                    { icon = "cancel", text = cancel_text },
                    { icon = keep and "check" or "cancel",
                        text = T(_("%1 articles fetched, %2 built"), #partial.added, #partial.built) },
                })
            else
                show_summary({ { icon = "cancel", text = cancel_text } })
            end
        end)
    end)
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

function AlfaFeed:isNewsEpub(path)
    if not path then return false end
    if not lower(path):match("%.epub$") then return false end
    local dir = normalizePath(self.news_dir)
    if not dir then return false end
    return path:sub(1, #dir) == dir
end

function AlfaFeed:neighborArticlePaths(current)
    local dir = dirname(current) .. "/"
    local source = basename(dir:gsub("/+$", ""))
    if lfs.attributes(dir, "mode") ~= "directory" then return nil, nil end
    local entries = {}
    for entry in lfs.dir(dir) do
        if entry ~= "." and entry ~= ".." and isNewsFile(entry) then
            local full = dir .. entry
            if lfs.attributes(full, "mode") == "file" and self:itemMatchesFilter(source) then
                table.insert(entries, { path = full, title = stripExt(entry), mtime = fileMtime(full) })
            end
        end
    end
    table.sort(entries, function(a, b)
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    for idx_, it in ipairs(entries) do
        if it.path == current then
            local nxt = entries[idx_ + 1] or entries[1]
            local prv = entries[idx_ - 1] or entries[#entries]
            if nxt and nxt.path == current then nxt = nil end
            if prv and prv.path == current then prv = nil end
            return prv and prv.path or nil, nxt and nxt.path or nil
        end
    end
    return nil, nil
end

function AlfaFeed:nextArticlePath(current)
    local _, nxt = self:neighborArticlePaths(current)
    return nxt
end

function AlfaFeed:prevArticlePath(current)
    local prv = self:neighborArticlePaths(current)
    return prv
end

function AlfaFeed:backToNewsList()
    self:closeEndDocumentWidgets()
    self:open()
    local ReaderUI = require("apps/reader/readerui")
    local reader = ReaderUI.instance
    if reader then UIManager:close(reader) end
end

function AlfaFeed:closeEndDocumentWidgets()
    local stack = UIManager._window_stack
    if type(stack) == "table" then
        for idx_ = #stack, 1, -1 do
            local entry = stack[idx_]
            local widget = entry and (entry.widget or entry)
            local is_finish = widget and (widget.name == "end_document" or widget.name == "zen_end_book")
            if is_finish and widget ~= self.eoa_dialog then UIManager:close(widget) end
        end
        return
    end
    for _ = 1, 5 do
        local top = UIManager:getTopmostVisibleWidget()
        local is_finish = top and (top.name == "end_document" or top.name == "zen_end_book")
        if not is_finish or top == self.eoa_dialog then break end
        UIManager:close(top)
    end
end

function AlfaFeed:showEndOfArticleDialog(current, prev_path, next_path)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function closeDialog()
        if dialog then UIManager:close(dialog) end
    end
    dialog = ButtonDialog:new{
        name = "zen_end_book",
        title = T(_("End of article\n%1"), BD.filename(basename(current))),
        title_align = "center",
        buttons = {
            {
                {
                    text = _("Previous article"),
                    enabled = prev_path ~= nil,
                    callback = function()
                        closeDialog()
                        self:closeEndDocumentWidgets()
                        self:closeScreen()
                        self:openArticle(prev_path)
                    end,
                },
                {
                    text = _("Next article"),
                    enabled = next_path ~= nil,
                    callback = function()
                        closeDialog()
                        self:closeEndDocumentWidgets()
                        self:closeScreen()
                        self:openArticle(next_path)
                    end,
                },
            },
            { { text = _("Back to AlfaFeed"), callback = function() closeDialog(); self:backToNewsList() end } },
            { { text = _("Close"), callback = function() closeDialog(); self:backToNewsList() end } },
        },
    }
    self.eoa_dialog = dialog
    show_modal(dialog)
    return dialog
end

function AlfaFeed:onEndOfBook()
    local document = self.ui and self.ui.document
    if not document or not self:isNewsEpub(document.file) then return end
    local current = document.file
    local prev_path, next_path = self:neighborArticlePaths(current)
    self:closeEndDocumentWidgets()
    self:showEndOfArticleDialog(current, prev_path, next_path)
    UIManager:nextTick(function()
        self:closeEndDocumentWidgets()
    end)
    return true
end

function AlfaFeed:openArticle(path)
    if not path then return end
    logger.dbg("AlfaFeed open article:", path)
    self:_markArticleOpened(path)
    local sync_plugin = self:loadSyncPlugin()
    if sync_plugin then
        sync_plugin:queue_read_mark_for_path(path, self.news_dir)
        UIManager:nextTick(function()
            local flusher = self:loadSyncPlugin()
            if flusher then
                flusher:_flush_read_marks()
            end
        end)
    end
    self:closeScreen()
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(path)
end

function AlfaFeed:openFolderInFM(path)
    if not path then return end
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then
        FileManager.instance:reinit(path)
    else
        FileManager:showFiles(path)
    end
end

function AlfaFeed:showArticleActions(path, title)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        title = title or basename(path),
        title_align = "center",
        buttons = {
            {
                { text = _("Open"), icon = "book.opened", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:openArticle(path)
                end },
                { text = _("Delete"), icon = "cancel", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:confirmDelete(path)
                end },
            },
            {
                { text = _("Show in file manager"), icon = "appbar.filebrowser", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:openFolderInFM(dirname(path) .. "/")
                end },
            },
            { { text = _("Cancel"), icon = "close", callback = function()
                UIManager:close(dialog)
                close_modal_backdrop(dialog)
            end } },
        },
    }
    show_modal(dialog)
    return true
end

function AlfaFeed:confirmDelete(path)
    local ConfirmBox = require("ui/widget/confirmbox")
    show_modal(ConfirmBox:new{
        text = T(_("Delete this article?\n\n%1"), BD.filename(basename(path))),
        ok_text = _("Delete"),
        ok_callback = function()
            local ok, err = os.remove(path)
            if ok then
                UIManager:show(InfoMessage:new{ text = _("Deleted."), timeout = 2 })
                self:refresh()
            else
                UIManager:show(InfoMessage:new{ text = T(_("Delete failed: %1"), tostring(err)) })
            end
        end,
    })
end

return AlfaFeed
