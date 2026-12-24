local AlfaFeed = ...

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local lfs = require("libs/libkoreader-lfs")
local _ = require("gettext")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local paths = dofile(plugin_dir .. "/../util/paths.lua")
local normalizePath = paths.normalizePath
local basename = paths.basename
local lower = paths.lower
local stripExt = paths.stripExt
local isNewsFile = paths.isNewsFile
local fileMtime = paths.fileMtime
local snippets = dofile(plugin_dir .. "/../util/snippets.lua")
local ageText = snippets.ageText
local order = dofile(plugin_dir .. "/../util/order.lua")
local arrange_random_no_adjacent = order.arrange_random_no_adjacent
local random_seed_value = order.random_seed_value
local normalize_order_by = order.normalize_order_by
local dates = dofile(plugin_dir .. "/../util/dates.lua")
local parse_published_epoch = dates.parse_published_epoch
local CATEGORIES_FILE_NAME = "alfafeed_categories.lua"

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
