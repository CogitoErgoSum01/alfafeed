local DATA_DIR_NAME = "alfafeed"
local READING_WPM = 200
local function runtime_require(name)
    local ok, module = pcall(require, name)
    if ok then
        return module
    end
    return nil
end


local WORD_COUNTS_FILE = "wordcounts.lua"
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local identity = dofile(plugin_dir .. "/identity.lua")

local function data_dir(self)
    local _ = self
    local DataStorage = runtime_require("datastorage")
    if not DataStorage then
        return nil
    end
    local dir = DataStorage:getDataDir() .. "/" .. DATA_DIR_NAME
    local lfs = runtime_require("libs/libkoreader-lfs")
    if lfs then
        lfs.mkdir(dir)
    end
    return dir
end


local function cache_file(self)
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/cache.lua"
end

local function rebuild_evicted_key_set(self)
    self.evicted_key_set = {}
    for _, keys in pairs(self.evicted_history or {}) do
        if type(keys) == "table" then
            for _, key in ipairs(keys) do
                self.evicted_key_set[key] = true
            end
        end
    end
end

local function save_cache(self)
    local path = self:cache_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return false
    end
    local settings = LuaSettings:open(path)
    settings:saveSetting("articles", self.cache)
    settings:saveSetting("evicted_history", self.evicted_history or {})
    settings:saveSetting("offline_queue", self.offline_queue)
    settings:saveSetting("read_marks_pending", self.read_marks_pending or {})
    settings:saveSetting("digest_count", self.digest_count)
    settings:flush()
    return true
end

local function load_cache(self)
    self._pending_evictions = {}
    local path = self:cache_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return
    end
    local settings = LuaSettings:open(path)
    local articles = settings:readSetting("articles")
    if type(articles) == "table" then
        self.cache = articles
        self.cache_keys = {}
        for _, article in ipairs(self.cache) do
            local key = self:articleKey(article)
            if key ~= nil then
                self.cache_keys[key] = true
            end
        end
    end
    self.evicted_history = {}
    self.evicted_key_set = {}
    local history = settings:readSetting("evicted_history")
    if type(history) == "table" then
        self.evicted_history = history
        rebuild_evicted_key_set(self)
    end
    local queue = settings:readSetting("offline_queue")
    if type(queue) == "table" then
        self.offline_queue = queue
    end
    local marks = settings:readSetting("read_marks_pending")
    if type(marks) == "table" then
        self.read_marks_pending = marks
    end
    local digest_count = settings:readSetting("digest_count")
    if type(digest_count) == "number" and digest_count > 0 then
        self.digest_count = math.floor(digest_count)
    end
end

local function source_config_file(self)
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/sources.lua"
end

local function save_source_overrides(self)
    local path = self:source_config_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return false
    end
    local settings = LuaSettings:open(path)
    settings:saveSetting("overrides", self.source_overrides)
    settings:flush()
    return true
end

local function load_source_overrides(self)
    local path = self:source_config_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return
    end
    local settings = LuaSettings:open(path)
    local overrides = settings:readSetting("overrides")
    if type(overrides) == "table" then
        self.source_overrides = overrides
    end
end

local function word_count_file(self)
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/" .. WORD_COUNTS_FILE
end

local function load_word_counts(self)
    if self._word_counts_loaded then
        return
    end
    self._word_counts_loaded = true
    self._word_counts = {}
    local path = self:word_count_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return
    end
    local settings = LuaSettings:open(path)
    local counts = settings:readSetting("counts")
    if type(counts) == "table" then
        self._word_counts = counts
    end
end

local function save_word_counts(self)
    self:load_word_counts()
    if not self._word_counts_dirty then
        return true
    end
    local path = self:word_count_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return false
    end
    local settings = LuaSettings:open(path)
    settings:saveSetting("counts", self._word_counts)
    settings:flush()
    self._word_counts_dirty = false
    return true
end

local function _count_words(self, html)
    local _ = self
    if type(html) ~= "string" or html == "" then
        return 0
    end
    local text = html:gsub("<!%[CDATA%[", ""):gsub("%]%]>", "")
    text = text:gsub("<script.-</script>", " ")
    text = text:gsub("<style.-</style>", " ")
    text = text:gsub("&nbsp;", " "):gsub("&[%a#0-9]+;", " "):gsub("<[^>]+>", " ")
    local count = 0
    for token in text:gmatch("%S+") do
        if token:find("%w") then
            count = count + 1
        end
    end
    return count
end

local function _reading_minutes(self, words)
    local _ = self
    if type(words) ~= "number" or words <= 0 then
        return nil
    end
    return math.ceil(words / READING_WPM)
end

local function remember_word_count(self, relpath, html)
    if type(relpath) ~= "string" or relpath == "" then
        return 0
    end
    self:load_word_counts()
    local count = self:_count_words(html)
    if count > 0 then
        self._word_counts[relpath] = count
        self._word_counts_dirty = true
    end
    return count
end

local function reading_time_label(self, relpath)
    self:load_word_counts()
    local words = self._word_counts[relpath]
    if words == nil then
        self._word_counts_loaded = false
        self:load_word_counts()
        words = self._word_counts[relpath]
    end
    local minutes = self:_reading_minutes(words)
    if not minutes then
        return nil
    end
    return minutes .. " min read"
end


local function backfill_word_counts(self)
    self:load_word_counts()
    for _, article in ipairs(self.cache or {}) do
        local relpath = self:epub_relpath(article)
        if not self._word_counts[relpath] then
            self:remember_word_count(relpath, article.content_html or article.summary)
        end
    end
    return self:save_word_counts()
end


local function articleKey(self, article)
    local _ = self
    if type(article) ~= "table" then
        return nil
    end
    return article.url or article.link or article.id or article.title
end

local function storeArticle(self, article)
    self:normalize_article(article)
    local key = self:articleKey(article)
    if key == nil then
        return false
    end
    if self.cache_keys[key] then
        local existing = self:_find_existing_article(article)
        if existing and not existing.server_id and article.server_id then
            existing.server_id = article.server_id
        end
        return false
    end
    local existing = self:_find_existing_article(article)
    if existing then
        if not existing.server_id and article.server_id then
            existing.server_id = article.server_id
        end
        return false
    end
    if self.evicted_key_set and self.evicted_key_set[key] then
        return false
    end
    self.cache_keys[key] = true
    table.insert(self.cache, article)
    return true
end

local function queueOffline(self, article)
    if type(article) == "table" then
        self:normalize_article(article)
        table.insert(self.offline_queue, article)
        self:save_cache()
    end
end

local function getCachedArticles(self)
    local out = {}
    for i, article in ipairs(self.cache) do
        out[i] = article
    end
    return out
end

local function _note_fetch_outcome(self, source, count)
    local key = source.opml_url or source.url
    local record = key and self.source_overrides[key]
    if count > 0 then
        if (source.empty_streak or 0) ~= 0 then
            source.empty_streak = 0
            if record then
                record.empty_streak = 0
                self:save_source_overrides()
            end
        end
    else
        source.empty_streak = (source.empty_streak or 0) + 1
        if record then
            record.empty_streak = source.empty_streak
            self:save_source_overrides()
        end
    end
end

local function source_is_broken(self, source)
    local _ = self
    return source.report_broken ~= false and (source.empty_streak or 0) >= 3
end

local function trim_cache(self)
    local caps = {}
    for _, source in ipairs(self.sources) do
        if source.name and type(source.max_keep) == "number" and source.max_keep > 0 then
            caps[source.name] = source.max_keep
        end
    end
    if not next(caps) then
        return 0
    end
    self._pending_evictions = self._pending_evictions or {}
    local kept = {}
    local from_end = {}
    local removed = 0
    for i = #self.cache, 1, -1 do
        local article = self.cache[i]
        local cap = caps[article.source]
        from_end[article.source] = (from_end[article.source] or 0) + 1
        if not cap or from_end[article.source] <= cap then
            table.insert(kept, article)
        else
            removed = removed + 1
            local key = self:articleKey(article)
            if key then
                self.cache_keys[key] = nil
            end
            local path = self:epub_path(article, self._export_dir)
            table.insert(self._pending_evictions, {
                key = key, source = article.source, path = path, cap = cap,
            })
        end
    end
    local restored = {}
    for i = #kept, 1, -1 do
        table.insert(restored, kept[i])
    end
    self.cache = restored
    return removed
end

local function commit_evictions(self)
    local pending = self._pending_evictions or {}
    self._pending_evictions = {}
    if #pending == 0 then
        return 0
    end
    self.evicted_history = self.evicted_history or {}
    self.evicted_key_set = self.evicted_key_set or {}
    local touched = {}
    local committed = 0
    for _, eviction in ipairs(pending) do
        if eviction.path then
            os.remove(eviction.path)
        end
        if eviction.key and eviction.source then
            local list = self.evicted_history[eviction.source]
            if not list then
                list = {}
                self.evicted_history[eviction.source] = list
            end
            if not self.evicted_key_set[eviction.key] then
                table.insert(list, eviction.key)
                self.evicted_key_set[eviction.key] = true
            end
            touched[eviction.source] = eviction.cap
        end
        committed = committed + 1
    end
    for source_name, cap in pairs(touched) do
        local list = self.evicted_history[source_name]
        if list and type(cap) == "number" then
            while #list > cap do
                table.remove(list, 1)
            end
        end
    end
    rebuild_evicted_key_set(self)
    return committed
end


local function make_dir(self, dir)
    local _ = self
    local util = runtime_require("util")
    if util and util.makePath then
        util.makePath(dir)
    else
        os.execute("mkdir -p " .. dir)
    end
end


local function getPickerItems(self)
    local articles = self.cache
    if #articles == 0 then
        articles = self:fetchArticles()
    end
    local items = {}
    for i, article in ipairs(articles) do
        local text = article.title or ("Article " .. i)
        if article.source then
            text = text .. " — " .. article.source
        end
        table.insert(items, {
            text = text,
            article = article,
        })
    end
    return items
end

local function news_dir(self, export_dir)
    if export_dir then
        return (export_dir:gsub("/+$", ""))
    end
    if self.export_dir then
        return (self.export_dir:gsub("/+$", ""))
    end
    local DataStorage = runtime_require("datastorage")
    if not DataStorage then
        return nil
    end
    return DataStorage:getDataDir() .. "/news"
end

local function epub_relpath(self, article)
    local _ = self
    local source = tostring(article.source or "AlfaFeed"):gsub("[/\\]", "-"):match("^%s*(.-)%s*$") or "AlfaFeed"
    if source == "" then
        source = "AlfaFeed"
    end
    local title = tostring(article.title or "Untitled"):gsub("[/\\]", "-"):match("^%s*(.-)%s*$") or "Untitled"
    if title == "" then
        title = "Untitled"
    end
    return source .. "/" .. title .. ".epub", source
end

local function epub_path(self, article, export_dir)
    local base = self:news_dir(export_dir)
    if not base then
        return nil
    end
    local rel, source = self:epub_relpath(article)
    self:make_dir(base .. "/" .. source)
    return base .. "/" .. rel
end

local function _format_bytes(self, bytes)
    local _ = self
    local value = tonumber(bytes) or 0
    local unit = "B"
    for _, next_unit in ipairs({ "KB", "MB", "GB", "TB" }) do
        if value < 1024 then
            break
        end
        value = value / 1024
        unit = next_unit
    end
    if unit == "B" then
        return string.format("%d B", math.floor(value))
    end
    return string.format("%.1f %s", value, unit)
end

local function storage_usage(self, export_dir)
    local usage = { total = 0, count = 0, sources = {} }
    local lfs = runtime_require("libs/libkoreader-lfs")
    if not (lfs and lfs.dir and lfs.attributes) then
        return usage
    end
    local function is_dir(path)
        return lfs.attributes(path, "mode") == "directory"
    end
    local function file_size(path)
        return tonumber(lfs.attributes(path, "size")) or 0
    end
    local function walk(dir, acc)
        for entry in lfs.dir(dir) do
            if entry ~= "." and entry ~= ".." then
                local path = dir .. "/" .. entry
                if is_dir(path) then
                    walk(path, acc)
                else
                    acc.bytes = acc.bytes + file_size(path)
                    if entry:sub(-5) == ".epub" then
                        acc.count = acc.count + 1
                    end
                end
            end
        end
    end
    local base = self:news_dir(export_dir)
    local root = { count = 0, bytes = 0 }
    if base and is_dir(base) then
        pcall(function()
            for entry in lfs.dir(base) do
                if entry ~= "." and entry ~= ".." then
                    local path = base .. "/" .. entry
                    if is_dir(path) then
                        local acc = { count = 0, bytes = 0 }
                        walk(path, acc)
                        if acc.bytes > 0 or acc.count > 0 then
                            table.insert(usage.sources, { name = entry, count = acc.count, bytes = acc.bytes })
                        end
                    else
                        root.bytes = root.bytes + file_size(path)
                        if entry:sub(-5) == ".epub" then
                            root.count = root.count + 1
                        end
                    end
                end
            end
        end)
    end
    if root.bytes > 0 or root.count > 0 then
        table.insert(usage.sources, { name = ".", count = root.count, bytes = root.bytes, root = true })
    end
    local seen = {}
    for _, row in ipairs(usage.sources) do
        seen[row.name] = true
    end
    for _, source in ipairs(self.sources or {}) do
        if source.name then
            local folder = tostring(source.name):gsub("[/\\]", "-"):match("^%s*(.-)%s*$") or ""
            if folder == "" then
                folder = "AlfaFeed"
            end
            if not seen[folder] and not seen[source.name] then
                table.insert(usage.sources, { name = source.name, count = 0, bytes = 0 })
                seen[source.name] = true
            end
        end
    end
    table.sort(usage.sources, function(a, b)
        if a.bytes ~= b.bytes then
            return a.bytes > b.bytes
        end
        return a.name < b.name
    end)
    for _, row in ipairs(usage.sources) do
        usage.total = usage.total + row.bytes
        usage.count = usage.count + row.count
    end
    return usage
end

local function _scan_source_dir(self, dir, manifest)
    local lfs = runtime_require("libs/libkoreader-lfs")
    if not (lfs and lfs.dir and lfs.attributes) then
        return
    end
    local function is_dir(path)
        return lfs.attributes(path, "mode") == "directory"
    end
    local function dir_bytes(path)
        local total = 0
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then
                local child = path .. "/" .. entry
                if is_dir(child) then
                    total = total + dir_bytes(child)
                else
                    total = total + (tonumber(lfs.attributes(child, "size")) or 0)
                end
            end
        end
        return total
    end
    for entry in lfs.dir(dir) do
        if entry ~= "." and entry ~= ".." then
            local path = dir .. "/" .. entry
            if is_dir(path) and entry:sub(-4) == ".sdr" then
                manifest.sidecars = manifest.sidecars + 1
                manifest.sidecar_bytes = manifest.sidecar_bytes + dir_bytes(path)
            elseif is_dir(path) then
                self:_scan_source_dir(path, manifest)
            else
                local bytes = tonumber(lfs.attributes(path, "size")) or 0
                if entry:sub(-5) == ".epub" then
                    manifest.epubs = manifest.epubs + 1
                    manifest.epub_bytes = manifest.epub_bytes + bytes
                else
                    manifest.other_files = manifest.other_files + 1
                    manifest.other_bytes = manifest.other_bytes + bytes
                end
            end
        end
    end
end

local function source_deletion_manifest(self, source_name, export_dir)
    local manifest = {
        epubs = 0, epub_bytes = 0, sidecars = 0, sidecar_bytes = 0,
        other_files = 0, other_bytes = 0, cache_entries = 0, queued = 0,
        wordcount_rows = 0, total_bytes = 0,
    }
    local lfs = runtime_require("libs/libkoreader-lfs")
    local base = self:news_dir(export_dir)
    local dir = base and (base .. "/" .. source_name)
    if dir and lfs and lfs.dir and lfs.attributes
        and lfs.attributes(dir, "mode") == "directory" then
        pcall(function()
            self:_scan_source_dir(dir, manifest)
        end)
    end
    for _, article in ipairs(self.cache or {}) do
        if article.source == source_name then
            manifest.cache_entries = manifest.cache_entries + 1
        end
    end
    for _, article in ipairs(self.offline_queue or {}) do
        if article.source == source_name then
            manifest.queued = manifest.queued + 1
        end
    end
    self:load_word_counts()
    local prefix = source_name .. "/"
    for relpath in pairs(self._word_counts) do
        if relpath:sub(1, #prefix) == prefix then
            manifest.wordcount_rows = manifest.wordcount_rows + 1
        end
    end
    manifest.total_bytes = manifest.epub_bytes + manifest.sidecar_bytes + manifest.other_bytes
    return manifest
end

local function clean_source(self, source_name, export_dir)
    local manifest = self:source_deletion_manifest(source_name, export_dir)
    local lfs = runtime_require("libs/libkoreader-lfs")
    local base = self:news_dir(export_dir)
    local function remove_tree(path)
        if lfs.attributes(path, "mode") == "directory" then
            for entry in lfs.dir(path) do
                if entry ~= "." and entry ~= ".." then
                    remove_tree(path .. "/" .. entry)
                end
            end
        end
        os.remove(path)
    end
    if base and lfs and lfs.dir and lfs.attributes then
        pcall(function()
            remove_tree(base .. "/" .. source_name)
        end)
    end
    local kept = {}
    for _, article in ipairs(self.cache or {}) do
        if article.source ~= source_name then
            table.insert(kept, article)
        end
    end
    self.cache = kept
    self.cache_keys = {}
    for _, article in ipairs(self.cache) do
        local key = self:articleKey(article)
        if key ~= nil then
            self.cache_keys[key] = true
        end
    end
    local kept_queue = {}
    for _, article in ipairs(self.offline_queue or {}) do
        if article.source ~= source_name then
            table.insert(kept_queue, article)
        end
    end
    self.offline_queue = kept_queue
    if self.evicted_history then
        self.evicted_history[source_name] = nil
    end
    rebuild_evicted_key_set(self)
    self:load_word_counts()
    local prefix = source_name .. "/"
    local removed_rows = 0
    for relpath in pairs(self._word_counts) do
        if relpath:sub(1, #prefix) == prefix then
            self._word_counts[relpath] = nil
            removed_rows = removed_rows + 1
        end
    end
    if removed_rows > 0 then
        self._word_counts_dirty = true
        self:save_word_counts()
    end
    self:save_cache()
    self:_log("info", "AlfaFeed clean source:", source_name,
        "epubs=" .. manifest.epubs, "sidecars=" .. manifest.sidecars,
        "cache=" .. manifest.cache_entries)
    return manifest
end

local function clean_cache(self, export_dir)
    local counts = { articles = #self.cache, queued = #self.offline_queue, files = 0, dirs = 0 }
    local base = self:news_dir(export_dir)
    if base then
        local removed = {}
        local found_dirs = {}
        local function remove_file(path)
            if removed[path] then
                return
            end
            removed[path] = true
            if os.remove(path) then
                counts.files = counts.files + 1
            end
        end
        local lfs = runtime_require("libs/libkoreader-lfs")
        if lfs and lfs.dir then
            pcall(function()
                for entry in lfs.dir(base) do
                    if entry ~= "." and entry ~= ".." then
                        found_dirs[base .. "/" .. entry] = true
                        local subdir = base .. "/" .. entry
                        if lfs.attributes and lfs.attributes(subdir, "mode") == "directory" then
                            for name in lfs.dir(subdir) do
                                if name:sub(-5) == ".epub" then
                                    remove_file(subdir .. "/" .. name)
                                end
                            end
                        end
                    end
                end
            end)
        end
        for _, article in ipairs(self.cache) do
            local rel, source = self:epub_relpath(article)
            remove_file(base .. "/" .. rel)
            found_dirs[base .. "/" .. source] = true
        end
        for dir in pairs(found_dirs) do
            if os.remove(dir) then
                counts.dirs = counts.dirs + 1
            end
        end
    end
    self.cache = {}
    self.cache_keys = {}
    self.evicted_history = {}
    self.evicted_key_set = {}
    self._pending_evictions = {}
    self.offline_queue = {}
    self.digest_count = 3
    self:save_cache()
    self:_log("info", "AlfaFeed clean cache",
        "articles=" .. counts.articles, "queued=" .. counts.queued,
        "files=" .. counts.files, "dirs=" .. counts.dirs)
    return counts
end

return {
    data_dir = data_dir,
    cache_file = cache_file,
    save_cache = save_cache,
    load_cache = load_cache,
    source_config_file = source_config_file,
    save_source_overrides = save_source_overrides,
    load_source_overrides = load_source_overrides,
    word_count_file = word_count_file,
    load_word_counts = load_word_counts,
    save_word_counts = save_word_counts,
    _count_words = _count_words,
    _reading_minutes = _reading_minutes,
    remember_word_count = remember_word_count,
    reading_time_label = reading_time_label,
    backfill_word_counts = backfill_word_counts,
    articleKey = articleKey,
    storeArticle = storeArticle,
    queueOffline = queueOffline,
    getCachedArticles = getCachedArticles,
    _note_fetch_outcome = _note_fetch_outcome,
    source_is_broken = source_is_broken,
    trim_cache = trim_cache,
    commit_evictions = commit_evictions,
    make_dir = make_dir,
    getPickerItems = getPickerItems,
    news_dir = news_dir,
    epub_relpath = epub_relpath,
    epub_path = epub_path,
    _format_bytes = _format_bytes,
    storage_usage = storage_usage,
    _scan_source_dir = _scan_source_dir,
    source_deletion_manifest = source_deletion_manifest,
    clean_source = clean_source,
    clean_cache = clean_cache,
}
