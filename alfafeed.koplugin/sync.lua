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

local DATA_DIR_NAME = "alfafeed"
local WORD_COUNTS_FILE = "wordcounts.lua"

local AlfaFeedSync = WidgetContainer:extend({
    name = "alfafeed",
})

local MAX_PER_FEED = 20
local READING_WPM = 200
local GREADER_PAGE_SIZE = 50
local GREADER_MAX_PAGES = 20

local SOURCE_DEFAULTS = {
    source_type = "url",
    transport = "direct",
    server_id = "",
    origin = "url",
    content_mode = "summary",
    date_preference = "published",
    fetch_timeout = 30,
    show_title = true,
    show_author = true,
    show_date = true,
    show_image = true,
    show_description = true,
    max_keep = 100,
    max_per_feed = MAX_PER_FEED,
    report_broken = true,
    icon = "",
}

local SOURCE_LIST_FIELDS = { "keywords_blacklist", "keywords_whitelist", "tags" }

local function sourceDefaults()
    local out = {}
    for k, v in pairs(SOURCE_DEFAULTS) do
        out[k] = v
    end
    for _, k in ipairs(SOURCE_LIST_FIELDS) do
        out[k] = {}
    end
    out.empty_streak = 0
    return out
end

local function applySourceOptions(target, opts)
    local defaults = sourceDefaults()
    for k, v in pairs(defaults) do
        if type(opts) == "table" and opts[k] ~= nil then
            target[k] = opts[k]
        elseif target[k] == nil then
            target[k] = v
        end
    end
    for _, k in ipairs(SOURCE_LIST_FIELDS) do
        if type(target[k]) ~= "table" then
            target[k] = {}
        end
    end
    if type(target.fetch_timeout) ~= "number" or target.fetch_timeout <= 0 then
        target.fetch_timeout = defaults.fetch_timeout
    end
    if type(target.max_keep) ~= "number" or target.max_keep <= 0 then
        target.max_keep = defaults.max_keep
    end
    if type(target.max_per_feed) ~= "number" or target.max_per_feed <= 0 then
        target.max_per_feed = defaults.max_per_feed
    end
    return target
end

function AlfaFeedSync:source_defaults()
    local _ = self
    return sourceDefaults()
end

local IMAGE_MAX_BYTES = 2 * 1024 * 1024
local IMAGE_BLOCK_TIMEOUT = 5
local IMAGE_TOTAL_TIMEOUT = 15
local SYNC_CANCELLED = "AlfaFeedSyncCancelled"
local IMAGE_TMP_DIR_NAME = ".alfafeed-images-tmp"
local IMAGE_MEDIA_TYPES = {
    jpg = "image/jpeg",
    png = "image/png",
    gif = "image/gif",
    webp = "image/webp",
}

local function runtime_require(name)
    local ok, module = pcall(require, name)
    if ok then
        return module
    end
    return nil
end

local function xml_unescape(text)
    if not text then
        return text
    end
    return (text:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
        :gsub("&apos;", "'"):gsub("&amp;", "&"):gsub("&#39;", "'"):gsub("&nbsp;", " "))
end

local function xml_escape(text)
    return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function escape_stray_markup(text)
    local out = {}
    local i = 1
    while i <= #text do
        local ch = text:sub(i, i)
        if ch == "&" then
            local rest = text:sub(i)
            local entity = rest:match("^&%a[%w]*;") or rest:match("^&#%d+;") or rest:match("^&#x%x+;")
            if entity then
                table.insert(out, entity)
                i = i + #entity
            else
                table.insert(out, "&amp;")
                i = i + 1
            end
        elseif ch == "<" then
            local next_ch = text:sub(i + 1, i + 1)
            if next_ch:match("[%a/!?]") then
                table.insert(out, "<")
            else
                table.insert(out, "&lt;")
            end
            i = i + 1
        else
            table.insert(out, ch)
            i = i + 1
        end
    end
    return table.concat(out)
end

local function xml_tag(block, tag)
    local value = block:match("<" .. tag .. "[^>]*>([%s%S]-)</" .. tag .. ">")
    if not value then
        return nil
    end
    value = value:match("^%s*(.-)%s*$")
    local cdata = value:match("^<!%[CDATA%[([%s%S]*)%]%]>$")
    return xml_unescape(cdata or value)
end

local function xml_tag_raw(block, tag)
    local value = block:match("<" .. tag .. "[^>]*>([%s%S]-)</" .. tag .. ">")
    if not value then
        return nil
    end
    value = value:match("^%s*(.-)%s*$")
    local cdata = value:match("^<!%[CDATA%[([%s%S]*)%]%]>$")
    if cdata then
        return cdata
    end
    return value:gsub("&lt;", "<"):gsub("&gt;", ">")
end

function AlfaFeedSync:init()
    self.digest_count = 3
    self.max_per_feed = MAX_PER_FEED
    self.sources = {}
    self.cache = {}
    self.cache_keys = {}
    self.offline_queue = {}
    self.read_marks_pending = {}
    self.source_overrides = {}
    self:load_cache()
    self:load_source_overrides()
    self:load_opml_sources()
end

function AlfaFeedSync:data_dir()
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


function AlfaFeedSync:cache_file()
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/cache.lua"
end

function AlfaFeedSync:save_cache()
    local path = self:cache_file()
    local LuaSettings = runtime_require("luasettings")
    if not path or not LuaSettings then
        return false
    end
    local settings = LuaSettings:open(path)
    settings:saveSetting("articles", self.cache)
    settings:saveSetting("offline_queue", self.offline_queue)
    settings:saveSetting("read_marks_pending", self.read_marks_pending or {})
    settings:saveSetting("digest_count", self.digest_count)
    settings:flush()
    return true
end

function AlfaFeedSync:load_cache()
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

function AlfaFeedSync:source_config_file()
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/sources.lua"
end

function AlfaFeedSync:save_source_overrides()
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

function AlfaFeedSync:load_source_overrides()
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

function AlfaFeedSync:word_count_file()
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/" .. WORD_COUNTS_FILE
end

function AlfaFeedSync:load_word_counts()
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

function AlfaFeedSync:save_word_counts()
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

function AlfaFeedSync:_count_words(html)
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

function AlfaFeedSync:_reading_minutes(words)
    local _ = self
    if type(words) ~= "number" or words <= 0 then
        return nil
    end
    return math.ceil(words / READING_WPM)
end

function AlfaFeedSync:remember_word_count(relpath, html)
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

function AlfaFeedSync:reading_time_label(relpath)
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

function AlfaFeedSync:_log(level, ...)
    local _ = self
    local logger = runtime_require("logger")
    local fn = logger and logger[level]
    if type(fn) ~= "function" then
        return
    end
    local parts = {}
    for i = 1, select("#", ...) do
        table.insert(parts, tostring(select(i, ...)))
    end
    fn(table.concat(parts, " "))
end

function AlfaFeedSync:backfill_word_counts()
    self:load_word_counts()
    for _, article in ipairs(self.cache or {}) do
        local relpath = self:epub_relpath(article)
        if not self._word_counts[relpath] then
            self:remember_word_count(relpath, article.content_html or article.summary)
        end
    end
    return self:save_word_counts()
end

function AlfaFeedSync:parse_opml(content)
    local _ = self
    local feeds = {}
    if type(content) ~= "string" then
        return feeds
    end
    for tag in content:gmatch("<outline%s+([^>]*)/?>") do
        local name = tag:match('text%s*=%s*"([^"]*)"') or tag:match("text%s*=%s*'([^']*)'")
        local url = tag:match('xmlUrl%s*=%s*"([^"]*)"') or tag:match("xmlUrl%s*=%s*'([^']*)'")
        if url and url ~= "" then
            table.insert(feeds, { name = xml_unescape(name) or url, url = xml_unescape(url) })
        end
    end
    return feeds
end

function AlfaFeedSync:load_opml_sources()
    local dir = self:data_dir()
    if not dir then
        return 0
    end
    local path = dir .. "/feeds.opml"
    local feeds = {}
    local handle = io.open(path, "r")
    if handle then
        local content = handle:read("*a")
        handle:close()
        feeds = self:parse_opml(content)
    end
    local known_urls = {}
    for _, feed in ipairs(feeds) do
        known_urls[feed.url] = true
        local override = self.source_overrides[feed.url] or {}
        local source = {
            name = override.name or feed.name,
            url = override.url or feed.url,
            opml_url = feed.url,
            enabled = override.enabled ~= false,
            fetch_images = override.fetch_images ~= false,
            origin = "opml",
        }
        applySourceOptions(source, override)
        source.fetch = function()
            return self:_fetch_by_transport(source)
        end
        self:addSource(source)
    end
    local orphan_keys = {}
    for key in pairs(self.source_overrides) do
        if not known_urls[key] then
            table.insert(orphan_keys, key)
        end
    end
    table.sort(orphan_keys)
    local added = 0
    for _, key in ipairs(orphan_keys) do
        local override = self.source_overrides[key]
        if type(override) == "table" and type(override.url) == "string" and override.url ~= "" then
            local source = {
                name = override.name or override.url,
                url = override.url,
                opml_url = key,
                enabled = override.enabled ~= false,
                fetch_images = override.fetch_images ~= false,
            }
            applySourceOptions(source, override)
            source.fetch = function()
                return self:_fetch_by_transport(source)
            end
            self:addSource(source)
            added = added + 1
        end
    end
    return #feeds + added
end

function AlfaFeedSync:validate_source_edit(name, url)
    local _ = self
    if type(name) ~= "string" or type(url) ~= "string" then
        return nil, "invalid source"
    end
    local trimmed_name = name:match("^%s*(.-)%s*$")
    local trimmed_url = url:match("^%s*(.-)%s*$")
    if trimmed_name == "" then
        return nil, "name is empty"
    end
    if not trimmed_url:match("^https?://%S+$") and not trimmed_url:match("^account://%S+$") then
        return nil, "invalid URL"
    end
    return trimmed_name, trimmed_url
end

function AlfaFeedSync:save_source_edit(source_url, name, url, enabled, fetch_images, opts)
    local valid_name, valid_url = self:validate_source_edit(name, url)
    if not valid_name then
        return false, valid_url
    end
    local target
    for _, source in ipairs(self.sources) do
        if (source.opml_url or source.url) == source_url then
            target = source
            break
        end
    end
    if not target then
        return false, "unknown source"
    end
    local record = applySourceOptions({
        name = valid_name,
        url = valid_url,
        enabled = enabled ~= false,
        fetch_images = fetch_images ~= false,
    }, opts)
    self.source_overrides[source_url] = record
    for k, v in pairs(record) do
        target[k] = v
    end
    target.opml_url = target.opml_url or source_url
    self:save_source_overrides()
    self:_log("dbg", "AlfaFeed source saved:", valid_name)
    return true
end

function AlfaFeedSync:add_source(name, url, enabled, fetch_images, opts)
    local valid_name, valid_url = self:validate_source_edit(name, url)
    if not valid_name then
        return false, valid_url
    end
    for _, source in ipairs(self.sources) do
        if source.url == valid_url or source.opml_url == valid_url then
            return false, "source already exists"
        end
    end
    local record = applySourceOptions({
        name = valid_name,
        url = valid_url,
        enabled = enabled ~= false,
        fetch_images = fetch_images ~= false,
    }, opts)
    self.source_overrides[valid_url] = record
    local source = {
        name = valid_name,
        url = valid_url,
        opml_url = valid_url,
        enabled = record.enabled,
        fetch_images = record.fetch_images,
    }
    applySourceOptions(source, record)
    source.fetch = function()
        return self:_fetch_by_transport(source)
    end
    self:addSource(source)
    self:save_source_overrides()
    self:_log("dbg", "AlfaFeed source saved:", valid_name)
    return true
end

function AlfaFeedSync:import_feeds(entries)
    local added, skipped = 0, 0
    for _, entry in ipairs(entries or {}) do
        local ok = self:add_source(entry.name, entry.url, true, true, { origin = "opml" })
        if ok then
            added = added + 1
        else
            skipped = skipped + 1
        end
    end
    self:_log("info", "AlfaFeed OPML import", "added=" .. added, "skipped=" .. skipped)
    return added, skipped
end

local function image_ext_for(bytes)
    if bytes:sub(1, 2) == "\255\216" then return "jpg" end
    if bytes:sub(1, 8) == "\137PNG\13\10\26\10" then return "png" end
    local gif = bytes:sub(1, 6)
    if gif == "GIF87a" or gif == "GIF89a" then return "gif" end
    if bytes:sub(1, 4) == "RIFF" and bytes:sub(9, 4) == "WEBP" then return "webp" end
    return nil
end

function AlfaFeedSync:_image_urls(html)
    local _ = self
    local urls = {}
    local seen = {}
    for tag in (html or ""):gmatch("<[Ii][Mm][Gg][^>]*>") do
        local src = tag:match('src%s*=%s*"([^"]+)"') or tag:match("src%s*=%s*'([^']+)'")
        if src and not seen[src] then
            seen[src] = true
            table.insert(urls, src)
        end
    end
    return urls
end

function AlfaFeedSync:_localize_html(html, url_to_local)
    local _ = self
    return (html or ""):gsub("<[Ii][Mm][Gg][^>]*>", function(tag)
        local src = tag:match('src%s*=%s*"([^"]+)"') or tag:match("src%s*=%s*'([^']+)'")
        local localname = src and url_to_local and url_to_local[src]
        local alt = xml_unescape(tag:match('alt%s*=%s*"([^"]*)"') or tag:match("alt%s*=%s*'([^']*)'")) or ""
        if localname then
            local escaped = alt:gsub("&", "&amp;"):gsub('"', "&quot;"):gsub("<", "&lt;"):gsub(">", "&gt;")
            if escaped ~= "" then
                return '<img src="' .. localname .. '" alt="' .. escaped .. '" />'
            end
            return '<img src="' .. localname .. '" />'
        end
        if alt ~= "" then
            return xml_escape(alt)
        end
        return ""
    end)
end

function AlfaFeedSync:_fetch_image_binary(url)
    local _ = self
    local ltn12 = runtime_require("ltn12")
    local socketutil = runtime_require("socketutil")
    if not ltn12 then
        return nil, "no http client available"
    end
    local client
    if url:sub(1, 7) == "http://" then
        client = runtime_require("socket.http")
    else
        client = runtime_require("ssl.https") or runtime_require("socket.http")
    end
    if not client then
        return nil, "no http client available"
    end
    local sink = {}
    if socketutil then
        socketutil:set_timeout(IMAGE_BLOCK_TIMEOUT, IMAGE_TOTAL_TIMEOUT)
    end
    local ok, code, _, status = client.request({ url = url, sink = ltn12.sink.table(sink) })
    if socketutil then
        socketutil:reset_timeout()
    end
    if not ok or code ~= 200 then
        return nil, tostring(status or code or "request failed")
    end
    return table.concat(sink)
end

function AlfaFeedSync:_image_tmp_dir()
    if not self._image_tmp_path then
        self._image_tmp_path = self:news_dir(self._export_dir) .. "/" .. IMAGE_TMP_DIR_NAME
        self:make_dir(self._image_tmp_path)
    end
    return self._image_tmp_path
end

function AlfaFeedSync:_cleanup_pending_images()
    if self._image_tmp_path then
        local lfs = runtime_require("libs/libkoreader-lfs")
        if lfs and lfs.dir then
            for name in lfs.dir(self._image_tmp_path) do
                if name ~= "." and name ~= ".." then
                    os.remove(self._image_tmp_path .. "/" .. name)
                end
            end
        end
        os.remove(self._image_tmp_path)
        self._image_tmp_path = nil
    end
    self._pending_images = nil
    self._image_url_files = nil
    self._image_seq = nil
end

function AlfaFeedSync:_report(progress_cb, phase, name, done, total, fetched, failed, source_name)
    local _ = self
    if progress_cb and progress_cb(phase, name, done, total, fetched, failed, source_name) == false then
        error(SYNC_CANCELLED)
    end
end

function AlfaFeedSync:fetch_source_images(source, articles, progress_cb)
    local counts = { fetched = 0, failed = 0, skipped = 0 }
    if not source or not articles then
        return counts
    end
    self._pending_images = self._pending_images or {}
    self._image_url_files = self._image_url_files or {}
    local logger = runtime_require("logger")
    for _, article in ipairs(articles) do
        local pending = {}
        local by_url = {}
        local fetched_here = 0
        local failed_here = 0
        local urls = self:_image_urls(article.content_html or "")
        for url_i, raw_url in ipairs(urls) do
            local download_url = xml_unescape(raw_url) or raw_url
            if download_url:sub(1, 2) == "//" then
                download_url = "https:" .. download_url
            end
            if download_url:sub(1, 7) ~= "http://" and download_url:sub(1, 8) ~= "https://" then
                counts.skipped = counts.skipped + 1
            else
                local tmp_path = self._image_url_files[download_url]
                if tmp_path == nil then
                    local bytes, err = self:_fetch_image_binary(download_url)
                    local ext = bytes and image_ext_for(bytes)
                    if not bytes or not ext then
                        counts.failed = counts.failed + 1
                        failed_here = failed_here + 1
                        tmp_path = false
                        if logger and logger.warn then
                            logger.warn("AlfaFeed image fetch failed:", download_url, err or "unsupported image data")
                        end
                    elseif #bytes > IMAGE_MAX_BYTES then
                        counts.failed = counts.failed + 1
                        failed_here = failed_here + 1
                        tmp_path = false
                        if logger and logger.warn then
                            logger.warn("AlfaFeed image fetch failed:", download_url, "over size cap")
                        end
                    else
                        local seq = (self._image_seq or 0) + 1
                        self._image_seq = seq
                        tmp_path = self:_image_tmp_dir() .. "/img-" .. seq .. "." .. ext
                        local fh = io.open(tmp_path, "wb")
                        if fh then
                            fh:write(bytes)
                            fh:close()
                        else
                            tmp_path = false
                        end
                        if tmp_path then
                            counts.fetched = counts.fetched + 1
                        else
                            counts.failed = counts.failed + 1
                            failed_here = failed_here + 1
                            if logger and logger.warn then
                                logger.warn("AlfaFeed image fetch failed:", download_url, "cannot write temp file")
                            end
                        end
                    end
                    self._image_url_files[download_url] = tmp_path
                end
                if tmp_path and not by_url[raw_url] then
                    local name = fetched_here .. "." .. tmp_path:match("%.([^.]+)$")
                    by_url[raw_url] = name
                    table.insert(pending, { url = raw_url, name = name, path = tmp_path })
                    fetched_here = fetched_here + 1
                end
            end
            self:_report(progress_cb, "Images", article.title or "", url_i, #urls, fetched_here, failed_here,
                source and source.name or "")
        end
        if #pending > 0 then
            local key = self:articleKey(article)
            if key then
                self._pending_images[key] = pending
            end
        end
    end
    return counts
end

function AlfaFeedSync:fetch_kept_images(articles, progress_cb)
    local fallback_source = { name = "", fetch_images = true }
    local grouped = {}
    for _, article in ipairs(articles or {}) do
        local key = self:articleKey(article)
        if key and not (self._pending_images and self._pending_images[key]) then
            local source
            for _, candidate in ipairs(self.sources) do
                if candidate.name == article.source then
                    source = candidate
                    break
                end
            end
            if not source or source.fetch_images ~= false then
                local bucket = source or fallback_source
                grouped[bucket] = grouped[bucket] or {}
                table.insert(grouped[bucket], article)
            end
        end
    end
    local totals = { fetched = 0, failed = 0, skipped = 0 }
    for source, list in pairs(grouped) do
        local counts = self:fetch_source_images(source, list, progress_cb)
        totals.fetched = totals.fetched + counts.fetched
        totals.failed = totals.failed + counts.failed
        totals.skipped = totals.skipped + counts.skipped
    end
    return totals
end

function AlfaFeedSync:fetch_raw(url, timeout_s, opts)
    local _ = self
    local ltn12 = runtime_require("ltn12")
    local socketutil = runtime_require("socketutil")
    if not ltn12 then
        return nil, "no http client available"
    end
    if url:sub(1, 7) ~= "http://" and url:sub(1, 8) ~= "https://" then
        url = "https://" .. url
    end
    local client
    if url:sub(1, 7) == "http://" then
        client = runtime_require("socket.http")
    else
        client = runtime_require("ssl.https") or runtime_require("socket.http")
    end
    if not client then
        return nil, "no http client available"
    end
    local sink = {}
    if socketutil then
        if timeout_s then
            local t = math.floor(tonumber(timeout_s) or 30)
            if t < 1 then
                t = 1
            end
            socketutil:set_timeout(t, t)
        else
            socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
        end
    end
    local request = { url = url, sink = ltn12.sink.table(sink) }
    if type(opts) == "table" then
        if opts.method then
            request.method = opts.method
        end
        if opts.headers then
            request.headers = opts.headers
        end
        if opts.body then
            request.source = ltn12.source.string(opts.body)
        end
    end
    local ok, code, _, status = client.request(request)
    if socketutil then
        socketutil:reset_timeout()
    end
    if not ok or code ~= 200 then
        return nil, tostring(status or code or "request failed")
    end
    local payload = table.concat(sink)
    self:_log("dbg", "AlfaFeed fetch ok:", url, "bytes=" .. #payload)
    return payload
end

local function greader_url_encode(value)
    return (tostring(value):gsub(".", function(char)
        if char:match("[%w_%.%-%~]") then
            return char
        end
        return string.format("%%%02X", char:byte())
    end))
end

local function normalize_url_key(url)
    if type(url) ~= "string" then
        return ""
    end
    local u = url:gsub("^%s+", ""):gsub("%s+$", "")
    u = u:gsub("#.*$", "")
    local scheme, rest = u:match("^([%a][%w%+%-%.]*)://(.+)$")
    if not scheme then
        return u:lower()
    end
    scheme = scheme:lower()
    local raw_host = rest:match("^([^/]+)") or ""
    local tail = rest:sub(#raw_host + 1)
    local host_only, port = raw_host:lower():match("^([^:]+):(%d+)$")
    if not host_only then
        host_only = raw_host:lower()
        port = nil
    end
    if host_only:sub(1, 4) == "www." then
        host_only = host_only:sub(5)
    end
    local port_suffix = ""
    if port and not ((scheme == "http" and port == "80") or (scheme == "https" and port == "443")) then
        port_suffix = ":" .. port
    end
    local path = tail:match("^[^?]*") or ""
    local query = tail:match("%?(.*)$")
    path = path:gsub("/+$", "")
    local query_key = ""
    if query and query ~= "" then
        local kept = {}
        for pair in query:gmatch("[^&]+") do
            local qkey = (pair:match("^([^=]*)") or ""):lower()
            if qkey:sub(1, 4) ~= "utm_" and qkey ~= "fbclid" and qkey ~= "gclid" then
                table.insert(kept, pair)
            end
        end
        table.sort(kept)
        if #kept > 0 then
            query_key = "?" .. table.concat(kept, "&")
        end
    end
    return host_only .. port_suffix .. path .. query_key
end

AlfaFeedSync._normalize_url_key = normalize_url_key

local function greader_alternate_base(base)
    if base:sub(1, 8) == "https://" then
        return "http://" .. base:sub(9)
    end
    if base:sub(1, 7) == "http://" then
        return "https://" .. base:sub(8)
    end
    return nil
end

local function greader_transport_err(err)
    return type(err) == "string" and err:sub(1, 5) ~= "HTTP/"
end

function AlfaFeedSync:_greader_account()
    local account = self.server_account
    if type(account) ~= "table" then
        return nil
    end
    local base = self._greader_working_base or tostring(account.url or ""):gsub("/+$", "")
    if base ~= "" and not base:match("^https?://") then
        base = "http://" .. base
    end
    local username = tostring(account.username or "")
    local password = tostring(account.password or "")
    if base == "" or username == "" or password == "" then
        return nil
    end
    return { base = base, username = username, password = password }
end

function AlfaFeedSync:_greader_decode(body)
    local _ = self
    local json = runtime_require("json")
    if not json or not json.decode then
        return nil
    end
    local ok, decoded = pcall(json.decode, body)
    if not ok or type(decoded) ~= "table" then
        return nil
    end
    return decoded
end

function AlfaFeedSync:_greader_auth()
    if self._greader_auth_token then
        return self._greader_auth_token
    end
    local account = self:_greader_account()
    if not account then
        return nil, "server account not configured"
    end
    local body = "Email=" .. greader_url_encode(account.username)
        .. "&Passwd=" .. greader_url_encode(account.password)
    local candidates = { account.base }
    local alternate = greader_alternate_base(account.base)
    if alternate and alternate ~= account.base then
        table.insert(candidates, alternate)
    end
    local last_err = nil
    for _, candidate in ipairs(candidates) do
        local url = candidate .. "/api/greader.php/accounts/ClientLogin?output=json"
        local resp, err = self:fetch_raw(url, 30, {
            method = "POST",
            headers = {
                ["Content-Type"] = "application/x-www-form-urlencoded",
                ["Content-Length"] = tostring(#body),
            },
            body = body,
        })
        if not resp then
            if not greader_transport_err(err) then
                return nil, err
            end
            last_err = err
        else
            local decoded = self:_greader_decode(resp)
            local token = decoded and decoded.Auth
            if not token or token == "" then
                token = resp:match("Auth=([^%s]+)") or resp:match('"Auth"%s*:%s*"([^"]+)"')
            end
            if not token or token == "" then
                return nil, "authentication failed"
            end
            self._greader_working_base = candidate
            self._greader_auth_token = token
            return token
        end
    end
    return nil, last_err
end

function AlfaFeedSync:_greader_request_raw(method, path, params, body)
    self:_log("dbg", "AlfaFeed server request:", method, path)
    local account = self:_greader_account()
    if not account then
        return nil, "server account not configured"
    end
    local token, err = self:_greader_auth()
    if not token then
        self:_log("warn", "AlfaFeed server request failed:", path, tostring(err))
        return nil, err
    end
    account = self:_greader_account() or account
    local function attempt(auth_token)
        local headers = { Authorization = "GoogleLogin auth=" .. auth_token }
        if body then
            headers["Content-Type"] = "application/x-www-form-urlencoded"
            headers["Content-Length"] = tostring(#body)
        end
        local query = ""
        if type(params) == "table" then
            local parts = {}
            for key, value in pairs(params) do
                table.insert(parts, greader_url_encode(key) .. "=" .. greader_url_encode(value))
            end
            if #parts > 0 then
                table.sort(parts)
                query = "?" .. table.concat(parts, "&")
            end
        end
        local url = account.base .. "/api/greader.php/" .. path .. query
        return self:fetch_raw(url, 30, { method = method, headers = headers, body = body })
    end
    local resp, req_err = attempt(token)
    if not resp and self._greader_auth_token then
        self._greader_auth_token = nil
        if greader_transport_err(req_err) then
            self._greader_working_base = nil
            account = self:_greader_account() or account
        end
        local fresh = self:_greader_auth()
        if fresh then
            account = self:_greader_account() or account
            resp, req_err = attempt(fresh)
        end
    end
    if not resp then
        self:_log("warn", "AlfaFeed server request failed:", path, tostring(req_err))
    end
    return resp, req_err
end

function AlfaFeedSync:_greader_request(path, params)
    local body, err = self:_greader_request_raw("GET", path, params, nil)
    if not body then
        return nil, err
    end
    local decoded = self:_greader_decode(body)
    if not decoded then
        return nil, "invalid server response"
    end
    return decoded
end

function AlfaFeedSync:_greader_post(path, body)
    return self:_greader_request_raw("POST", path, nil, body)
end

function AlfaFeedSync:_greader_token()
    local body, err = self:_greader_request_raw("GET", "reader/api/0/token", nil, nil)
    if not body then
        return nil, err
    end
    local token = body:match("^%s*(.-)%s*$")
    if not token or token == "" then
        return nil, "token request failed"
    end
    return token
end

function AlfaFeedSync:_greader_parse_subscriptions(decoded)
    local _ = self
    local out = {}
    if type(decoded) ~= "table" or type(decoded.subscriptions) ~= "table" then
        return out
    end
    for _, sub in ipairs(decoded.subscriptions) do
        if type(sub) == "table" and type(sub.id) == "string" and sub.id ~= "" then
            local categories = {}
            if type(sub.categories) == "table" then
                for _, cat in ipairs(sub.categories) do
                    if type(cat) == "table" and cat.label then
                        table.insert(categories, cat.label)
                    end
                end
            end
            table.insert(out, {
                id = sub.id,
                title = sub.title or sub.id,
                html_url = sub.htmlUrl or "",
                categories = categories,
            })
        end
    end
    return out
end

function AlfaFeedSync:_greader_subscriptions()
    local decoded, err = self:_greader_request("reader/api/0/subscription/list", { output = "json" })
    if not decoded then
        return nil, err
    end
    return self:_greader_parse_subscriptions(decoded)
end

function AlfaFeedSync:_greader_parse_stream_items(decoded, source_name)
    local _ = self
    local out = {}
    if type(decoded) ~= "table" or type(decoded.items) ~= "table" then
        return out
    end
    for _, item in ipairs(decoded.items) do
        if type(item) == "table" and item.id then
            local url = nil
            for _, field in ipairs({ "canonical", "alternate" }) do
                local links = item[field]
                if type(links) == "table" and type(links[1]) == "table" and links[1].href then
                    url = links[1].href
                    break
                end
            end
            if url and url ~= "" then
                local published = tonumber(item.published) or tonumber(item.updated)
                local summary = type(item.summary) == "table" and item.summary.content or nil
                local content = type(item.content) == "table" and item.content.content or summary
                table.insert(out, {
                    title = item.title or "Untitled",
                    url = url,
                    author = item.author,
                    published_at = published and published > 0
                        and os.date("!%a, %d %b %Y %H:%M:%S GMT", published) or nil,
                    summary = summary,
                    content_html = content,
                    source = source_name,
                    server_id = item.id,
                })
            end
        end
    end
    return out
end

function AlfaFeedSync:_fetch_account_source(source)
    if not self:_greader_account() then
        return {}, "server account not configured"
    end
    local stream_id = source.server_id or ""
    if stream_id == "" then
        stream_id = "feed/" .. (source.url or "")
    end
    local articles = {}
    local continuation = nil
    for _ = 1, GREADER_MAX_PAGES do
        local params = {
            n = tostring(GREADER_PAGE_SIZE),
            r = "d",
            xt = "user/-/state/com.google/read",
            output = "json",
        }
        if continuation then
            params.c = continuation
        end
        local decoded, err = self:_greader_request(
            "reader/api/0/stream/contents/" .. greader_url_encode(stream_id), params)
        if not decoded then
            return {}, err or "stream request failed"
        end
        for _, article in ipairs(self:_greader_parse_stream_items(decoded, source.name)) do
            table.insert(articles, article)
        end
        continuation = decoded.continuation
        if not continuation or continuation == "" then
            break
        end
    end
    self:_log("dbg", "AlfaFeed account fetch:", source.name or "?", "items=" .. #articles)
    return self:_cap_fetched(articles, source.max_per_feed)
end

function AlfaFeedSync:_greader_read_ids(stream_id)
    local ids = {}
    local continuation = nil
    for _ = 1, GREADER_MAX_PAGES do
        local params = {
            n = tostring(GREADER_PAGE_SIZE),
            s = stream_id,
            it = "user/-/state/com.google/read",
            output = "json",
        }
        if continuation then
            params.c = continuation
        end
        local decoded, err = self:_greader_request("reader/api/0/stream/items/ids", params)
        if not decoded then
            return nil, err or "read ids request failed"
        end
        for _, ref in ipairs(decoded.itemRefs or {}) do
            local num = tonumber(ref.id)
            if num then
                ids["tag:google.com,2005:reader/item/" .. string.format("%016x", math.floor(num))] = true
            end
        end
        continuation = decoded.continuation
        if not continuation or continuation == "" then
            break
        end
    end
    return ids
end

function AlfaFeedSync:_greader_stream_contents(stream_id, max_pages)
    local items = {}
    local continuation = nil
    for _ = 1, max_pages or GREADER_MAX_PAGES do
        local params = {
            n = tostring(GREADER_PAGE_SIZE),
            r = "d",
            output = "json",
        }
        if continuation then
            params.c = continuation
        end
        local decoded, err = self:_greader_request(
            "reader/api/0/stream/contents/" .. greader_url_encode(stream_id), params)
        if not decoded then
            return nil, err or "stream request failed"
        end
        for _, it in ipairs(decoded.items or {}) do
            table.insert(items, it)
        end
        continuation = decoded.continuation
        if not continuation or continuation == "" then
            break
        end
    end
    return items
end

function AlfaFeedSync:_fetch_by_transport(source)
    if source.transport == "account" then
        return self:_fetch_account_source(source)
    end
    return self:fetch_feed(source.url, source.name, {
        date_preference = source.date_preference,
        fetch_timeout = source.fetch_timeout,
        max_per_feed = source.max_per_feed,
    })
end

function AlfaFeedSync:queue_read_mark(server_id)
    if type(server_id) ~= "string" or server_id == "" then
        return false
    end
    if not self.read_marks_pending then
        self.read_marks_pending = {}
    end
    if self.read_marks_pending[server_id] then
        return false
    end
    self.read_marks_pending[server_id] = true
    self:save_cache()
    return true
end

function AlfaFeedSync:queue_read_mark_for_path(path, export_dir)
    if not path then
        return false
    end
    for _, article in ipairs(self.cache or {}) do
        if article.server_id and self:epub_path(article, export_dir) == path then
            return self:queue_read_mark(article.server_id)
        end
    end
    return false
end

function AlfaFeedSync:_flush_read_marks()
    local pending = self.read_marks_pending or {}
    local ids = {}
    for server_id in pairs(pending) do
        table.insert(ids, server_id)
    end
    if #ids == 0 then
        return 0
    end
    table.sort(ids)
    local token, err = self:_greader_token()
    if not token then
        return nil, err or "token request failed"
    end
    local parts = {}
    for _, server_id in ipairs(ids) do
        table.insert(parts, "i=" .. greader_url_encode(server_id))
    end
    table.insert(parts, "a=" .. greader_url_encode("user/-/state/com.google/read"))
    table.insert(parts, "T=" .. greader_url_encode(token))
    local resp, post_err = self:_greader_post("reader/api/0/edit-tag", table.concat(parts, "&"))
    if not resp then
        return nil, post_err
    end
    self.read_marks_pending = {}
    self:save_cache()
    return #ids
end

function AlfaFeedSync:_find_existing_article(incoming)
    local cache = self.cache or {}
    local key = self:articleKey(incoming)
    if key ~= nil then
        for _, existing in ipairs(cache) do
            if self:articleKey(existing) == key then
                return existing
            end
        end
    end
    local nkey = normalize_url_key(incoming.url)
    if nkey ~= "" then
        local found, count = nil, 0
        for _, existing in ipairs(cache) do
            if normalize_url_key(existing.url) == nkey then
                found = existing
                count = count + 1
            end
        end
        if count == 1 then
            return found
        end
    end
    return nil
end

function AlfaFeedSync:_assign_server_ids(parsed_items)
    local by_exact, exact_counts = {}, {}
    local by_norm, norm_counts = {}, {}
    for _, parsed in ipairs(parsed_items or {}) do
        if parsed.url and parsed.server_id then
            by_exact[parsed.url] = parsed.server_id
            exact_counts[parsed.url] = (exact_counts[parsed.url] or 0) + 1
            local nkey = normalize_url_key(parsed.url)
            by_norm[nkey] = parsed.server_id
            norm_counts[nkey] = (norm_counts[nkey] or 0) + 1
        end
    end
    local assigned = 0
    for _, article in ipairs(self.cache or {}) do
        if not article.server_id and article.url then
            local sid = nil
            if exact_counts[article.url] == 1 then
                sid = by_exact[article.url]
            else
                local nkey = normalize_url_key(article.url)
                if norm_counts[nkey] == 1 then
                    sid = by_norm[nkey]
                end
            end
            if sid then
                article.server_id = sid
                assigned = assigned + 1
            end
        end
    end
    return assigned
end

function AlfaFeedSync:_targeted_heal_streams(remaining)
    local streams, seen = {}, {}
    local function add_stream(sid)
        if sid and sid ~= "" and not seen[sid] then
            seen[sid] = true
            table.insert(streams, sid)
        end
    end
    local function normalized_host(url)
        return (normalize_url_key(url):match("^([^/]*)") or "")
    end
    local function matches(article, name, stream_url)
        if name and name ~= "" and article.source and name == article.source then
            return true
        end
        local shost = normalized_host(stream_url)
        if shost ~= "" and shost == normalized_host(article.url) then
            return true
        end
        return false
    end
    for _, source in ipairs(self.sources or {}) do
        if source.transport == "account" and source.server_id and source.server_id ~= "" then
            for _, article in ipairs(remaining) do
                if matches(article, source.name, source.url) then
                    add_stream(source.server_id)
                    break
                end
            end
        end
    end
    local subs, subs_err = self:_greader_subscriptions()
    if subs then
        for _, sub in ipairs(subs) do
            if sub.id then
                for _, article in ipairs(remaining) do
                    if matches(article, sub.title, sub.html_url) then
                        add_stream(sub.id)
                        break
                    end
                end
            end
        end
    end
    return streams, subs_err
end

function AlfaFeedSync:sync_read_state(export_dir)
    local marks_sent, marks_err = self:_flush_read_marks()
    if not marks_sent then marks_sent = 0 end
    local marks_pending = 0
    for _ in pairs(self.read_marks_pending or {}) do
        marks_pending = marks_pending + 1
    end
    local read_server_ids = {}
    local read_ids_error = nil
    local ids, ids_err = self:_greader_read_ids("user/-/state/com.google/reading-list")
    if ids then
        for server_id in pairs(ids) do
            read_server_ids[server_id] = true
        end
    else
        read_ids_error = ids_err
    end
    local needs_heal = false
    for _, article in ipairs(self.cache or {}) do
        if not article.server_id and article.url then
            needs_heal = true
            break
        end
    end
    if needs_heal then
        local raw, raw_err = self:_greader_stream_contents("user/-/state/com.google/reading-list")
        if raw then
            self:_assign_server_ids(self:_greader_parse_stream_items({ items = raw }, "heal"))
        elseif not read_ids_error then
            read_ids_error = raw_err
        end
        local remaining = {}
        for _, article in ipairs(self.cache or {}) do
            if not article.server_id and article.url then
                table.insert(remaining, article)
            end
        end
        if #remaining > 0 and self:_greader_account() then
            local streams, subs_err = self:_targeted_heal_streams(remaining)
            if subs_err and not read_ids_error then
                read_ids_error = subs_err
            end
            for _, stream_id in ipairs(streams) do
                local still_remaining = false
                for _, article in ipairs(self.cache or {}) do
                    if not article.server_id and article.url then
                        still_remaining = true
                        break
                    end
                end
                if not still_remaining then
                    break
                end
                local traw, traw_err = self:_greader_stream_contents(stream_id, math.huge)
                if traw then
                    self:_assign_server_ids(
                        self:_greader_parse_stream_items({ items = traw }, "heal-targeted"))
                elseif not read_ids_error then
                    read_ids_error = traw_err
                end
            end
        end
    end
    local read_paths = {}
    local read_marked = 0
    for _, article in ipairs(self.cache or {}) do
        if article.server_id and read_server_ids[article.server_id] then
            if not article.is_read then
                article.is_read = true
                read_marked = read_marked + 1
            end
            local path = self:epub_path(article, export_dir)
            if path then
                table.insert(read_paths, path)
            end
        end
    end
    self:save_cache()
    if marks_err then
        self:_log("warn", "AlfaFeed read-state sync send failed:", tostring(marks_err))
    end
    if read_ids_error then
        self:_log("warn", "AlfaFeed read-state sync ids failed:", tostring(read_ids_error))
    end
    self:_log("info", "AlfaFeed read-state sync",
        "sent=" .. tostring(marks_sent), "pending=" .. marks_pending,
        "marked=" .. read_marked)
    return {
        read_marks_sent = marks_sent,
        read_marks_error = marks_err,
        read_marks_pending = marks_pending,
        read_ids_error = read_ids_error,
        read_paths = read_paths,
        read_marked = read_marked,
    }
end

function AlfaFeedSync:parse_probe(xml, url)
    local _ = self
    local probe = {}
    if type(xml) ~= "string" then
        return probe
    end
    probe.title = xml_tag(xml, "title")
    local image = xml_tag_raw(xml, "image")
    if image then
        probe.icon_url = xml_tag(image, "url")
    end
    if not probe.icon_url and type(url) == "string" then
        local origin = url:match("^(https?://[^/]+)")
        if origin then
            probe.icon_url = origin .. "/favicon.ico"
        end
    end
    return probe
end

function AlfaFeedSync:probe_feed(url)
    local xml = self:fetch_raw(url, 10)
    if not xml then
        return nil
    end
    return self:parse_probe(xml, url)
end

function AlfaFeedSync:download_icon(icon_url, key)
    if not icon_url or icon_url == "" then
        return nil
    end
    local bytes = self:fetch_raw(icon_url)
    if not bytes or bytes == "" or #bytes > IMAGE_MAX_BYTES then
        return nil
    end
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    local icons_dir = dir .. "/icons"
    self:make_dir(icons_dir)
    local clean_url = icon_url:gsub("%?.*$", "")
    local ext = clean_url:match("%.(%w+)$") or "png"
    ext = ext:lower()
    if ext ~= "png" and ext ~= "jpg" and ext ~= "jpeg" and ext ~= "gif" and ext ~= "webp" and ext ~= "ico" then
        ext = "png"
    end
    local safe = tostring(key or icon_url):gsub("[^%w%-]", "_"):sub(1, 60)
    local filename = safe .. "." .. ext
    local fh = io.open(icons_dir .. "/" .. filename, "wb")
    if not fh then
        return nil
    end
    fh:write(bytes)
    fh:close()
    return filename
end

function AlfaFeedSync:icon_path(record)
    local icon = record and record.icon
    if not icon or icon == "" then
        return nil
    end
    local dir = self:data_dir()
    if not dir then
        return nil
    end
    return dir .. "/icons/" .. icon
end

function AlfaFeedSync:parse_feed(xml, source_name, date_preference)
    local _ = self
    local articles = {}
    if type(xml) ~= "string" then
        return articles
    end
    for block in xml:gmatch("<item[^>]*>([%s%S]-)</item>") do
        local link = xml_tag(block, "link")
        local content = xml_tag_raw(block, "content:encoded") or xml_tag_raw(block, "description")
        table.insert(articles, {
            title = xml_tag(block, "title") or "Untitled",
            url = link,
            author = xml_tag(block, "dc:creator") or xml_tag(block, "author"),
            published_at = date_preference == "updated"
                and (xml_tag(block, "updated") or xml_tag(block, "pubDate") or xml_tag(block, "published"))
                or (xml_tag(block, "pubDate") or xml_tag(block, "published")),
            summary = xml_tag(block, "description"),
            content_html = content,
            source = source_name,
        })
    end
    if #articles == 0 then
        for block in xml:gmatch("<entry[^>]*>([%s%S]-)</entry>") do
            local link = block:match('<link[^>]*href%s*=%s*"([^"]*)"')
                or block:match("<link[^>]*href%s*=%s*'([^']*)'") or xml_tag(block, "link")
            local content = xml_tag_raw(block, "content") or xml_tag_raw(block, "summary")
            table.insert(articles, {
                title = xml_tag(block, "title") or "Untitled",
                url = link,
                author = xml_tag(block, "author"),
                published_at = date_preference == "updated"
                    and (xml_tag(block, "updated") or xml_tag(block, "published"))
                    or (xml_tag(block, "published") or xml_tag(block, "updated")),
                summary = xml_tag(block, "summary"),
                content_html = content,
                source = source_name,
            })
        end
    end
    return articles
end

function AlfaFeedSync:_cap_fetched(articles, cap)
    if type(cap) ~= "number" or cap <= 0 then
        cap = self.max_per_feed
    end
    while #articles > cap do
        table.remove(articles)
    end
    return articles
end

function AlfaFeedSync:fetch_feed(url, source_name, opts)
    opts = opts or {}
    local xml, err = self:fetch_raw(url, opts.fetch_timeout)
    if not xml then
        return {}, err
    end
    local articles = self:parse_feed(xml, source_name, opts.date_preference)
    self:_log("dbg", "AlfaFeed parse:", source_name, "items=" .. #articles)
    return self:_cap_fetched(articles, opts.max_per_feed)
end

function AlfaFeedSync:article_matches_keywords(article, source)
    local _ = self
    local blacklist = (source and source.keywords_blacklist) or {}
    local whitelist = (source and source.keywords_whitelist) or {}
    if #blacklist == 0 and #whitelist == 0 then
        return true
    end
    local haystack = ((article.title or "") .. " " .. (article.summary or "")
        .. " " .. (article.content_html or "")):lower()
    for _, kw in ipairs(blacklist) do
        if kw ~= "" and haystack:find(tostring(kw):lower(), 1, true) then
            return false
        end
    end
    if #whitelist > 0 then
        for _, kw in ipairs(whitelist) do
            if kw ~= "" and haystack:find(tostring(kw):lower(), 1, true) then
                return true
            end
        end
        return false
    end
    return true
end

function AlfaFeedSync:normalize_article(article)
    local _ = self
    if type(article) ~= "table" then
        return article
    end
    article.url = article.url or article.link
    article.content_html = article.content_html or article.content or article.summary
    return article
end

function AlfaFeedSync:addSource(source)
    table.insert(self.sources, source)
end

function AlfaFeedSync:getDigestCount()
    return self.digest_count
end

function AlfaFeedSync:setDigestCount(n)
    if type(n) == "number" and n > 0 then
        self.digest_count = math.floor(n)
    end
end

function AlfaFeedSync:fetchArticles()
    local articles = {}
    for _, source in ipairs(self.sources) do
        if source.enabled ~= false and source.fetch then
            local ok, result = pcall(source.fetch)
            if ok and type(result) == "table" then
                for _, article in ipairs(result) do
                    table.insert(articles, article)
                    if #articles >= self.digest_count then
                        break
                    end
                end
            end
        end
        if #articles >= self.digest_count then
            break
        end
    end
    return articles
end

function AlfaFeedSync:articleKey(article)
    local _ = self
    if type(article) ~= "table" then
        return nil
    end
    return article.url or article.link or article.id or article.title
end

function AlfaFeedSync:storeArticle(article)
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
    self.cache_keys[key] = true
    table.insert(self.cache, article)
    return true
end

function AlfaFeedSync:queueOffline(article)
    if type(article) == "table" then
        self:normalize_article(article)
        table.insert(self.offline_queue, article)
        self:save_cache()
    end
end

function AlfaFeedSync:getCachedArticles()
    local out = {}
    for i, article in ipairs(self.cache) do
        out[i] = article
    end
    return out
end

function AlfaFeedSync:_note_fetch_outcome(source, count)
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

function AlfaFeedSync:source_is_broken(source)
    local _ = self
    return source.report_broken ~= false and (source.empty_streak or 0) >= 3
end

function AlfaFeedSync:trim_cache()
    local caps = {}
    for _, source in ipairs(self.sources) do
        if source.name and type(source.max_keep) == "number" and source.max_keep > 0 then
            caps[source.name] = source.max_keep
        end
    end
    if not next(caps) then
        return 0
    end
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
            if path then
                os.remove(path)
            end
        end
    end
    local restored = {}
    for i = #kept, 1, -1 do
        table.insert(restored, kept[i])
    end
    self.cache = restored
    return removed
end

function AlfaFeedSync:sync(export_dir, progress_cb)
    self._export_dir = export_dir
    local added_articles = {}
    self._sync_partial = { added = added_articles, built = {} }
    local failed = 0
    local failures = {}
    local fetched_total = 0
    local images_fetched, images_failed, images_skipped = 0, 0, 0
    local queued = self.offline_queue
    self.offline_queue = {}
    for _, article in ipairs(queued) do
        if self:storeArticle(article) then
            table.insert(added_articles, article)
        end
    end
    for source_i, source in ipairs(self.sources) do
        if source.enabled ~= false and source.fetch then
            self:_report(progress_cb, "Fetching", source.name or source.url or "?",
                source_i, #self.sources, images_fetched, images_failed, source.name or "")
            self:_log("dbg", "AlfaFeed sync feed start:", source.name or source.url or "?")
            local ok, result, err = pcall(source.fetch)
            if ok and type(result) == "table" and err == nil then
                fetched_total = fetched_total + #result
                local new_articles = {}
                for _, article in ipairs(result) do
                    if self:article_matches_keywords(article, source) and self:storeArticle(article) then
                        table.insert(added_articles, article)
                        table.insert(new_articles, article)
                    end
                end
                self:_log("dbg", "AlfaFeed sync feed done:", source.name or "?",
                    "fetched=" .. #result, "stored=" .. #new_articles,
                    "dropped=" .. (#result - #new_articles))
                self:_note_fetch_outcome(source, #result)
                if source.fetch_images ~= false then
                    local counts = self:fetch_source_images(source, new_articles, progress_cb)
                    images_fetched = images_fetched + counts.fetched
                    images_failed = images_failed + counts.failed
                    images_skipped = images_skipped + counts.skipped
                    self._image_totals = { fetched = images_fetched, failed = images_failed }
                    self:_log("dbg", "AlfaFeed images:", source.name or "?",
                        "fetched=" .. counts.fetched, "failed=" .. counts.failed,
                        "skipped=" .. counts.skipped)
                end
            else
                failed = failed + 1
                self:_log("warn", "AlfaFeed sync feed failed:", source.name or source.url or "?",
                    tostring(err or result or "fetch failed"))
                table.insert(failures, {
                    name = source.name or source.url or "?",
                    err = tostring(err or result or "fetch failed"),
                })
                self:_note_fetch_outcome(source, 0)
            end
        end
    end
    self:trim_cache()
    local exported = self:export_articles(
        self:_missing_epub_articles(added_articles, export_dir), export_dir, progress_cb)
    self:save_cache()
    self:backfill_word_counts()
    self:_cleanup_pending_images()
    self._sync_partial = nil
    self:_log("info", "AlfaFeed sync done",
        "fetched=" .. fetched_total, "added=" .. #added_articles,
        "exported=" .. exported, "total=" .. #self.cache, "failed=" .. failed,
        "images_fetched=" .. images_fetched, "images_failed=" .. images_failed,
        "images_skipped=" .. images_skipped)
    return {
        added = #added_articles,
        fetched = fetched_total,
        total = #self.cache,
        exported = exported,
        failed = failed,
        failures = failures,
        images_fetched = images_fetched,
        images_failed = images_failed,
        images_skipped = images_skipped,
    }
end

function AlfaFeedSync:_missing_epub_articles(added_articles, export_dir)
    local out = {}
    local seen = {}
    for _, article in ipairs(added_articles) do
        seen[article] = true
        table.insert(out, article)
    end
    for _, article in ipairs(self.cache) do
        if not seen[article] then
            local path = self:epub_path(article, export_dir)
            local fh = path and io.open(path, "rb")
            if fh then
                fh:close()
            else
                table.insert(out, article)
            end
        end
    end
    return out
end

function AlfaFeedSync:export_articles(articles, export_dir, progress_cb)
    local exported = 0
    for i, article in ipairs(articles) do
        local totals = self._image_totals or {}
        self:_report(progress_cb, "Building", article.title or "", i, #articles,
            totals.fetched or 0, totals.failed or 0, article.source or "")
        local path = self:epub_path(article, export_dir)
        local built = path and self:buildEPUB({ article }, path)
        if built then
            exported = exported + 1
            local relpath = self:epub_relpath(article)
            self:remember_word_count(relpath, article.content_html or article.summary)
            if self._sync_partial then
                table.insert(self._sync_partial.built, path)
            end
        else
            self:_log("err", "AlfaFeed export failed:", tostring(path or article.title or "?"))
        end
    end
    self:save_word_counts()
    return exported
end

function AlfaFeedSync:make_dir(dir)
    local _ = self
    local util = runtime_require("util")
    if util and util.makePath then
        util.makePath(dir)
    else
        os.execute("mkdir -p " .. dir)
    end
end

function AlfaFeedSync:buildEPUB(articles, output_path)
    local _ = self
    local function flags_for(article)
        for _, s in ipairs(self.sources) do
            if s.name == article.source then
                return s
            end
        end
        return {}
    end
    local has_archiver, Archiver = pcall(require, "ffi/archiver")
    if has_archiver and Archiver.Writer then
        local writer = Archiver.Writer:new()
        if writer:open(output_path, "zip") then
            local headline = #articles == 1 and articles[1].title
            local title = type(headline) == "string" and headline:match("%S") and xml_escape(headline) or "Digest"
            writer:addFileFromMemory("mimetype", "application/epub+zip")
            writer:setZipCompression("deflate")
            local container = '<?xml version="1.0"?>'
                .. '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
                .. '<rootfiles><rootfile full-path="OEBPS/content.opf"'
                .. ' media-type="application/oebps-package+xml"/></rootfiles></container>'
            writer:addFileFromMemory("META-INF/container.xml", container)
            local opf = '<?xml version="1.0"?><package version="3.0"'
                .. ' xmlns="http://www.idpf.org/2007/opf"><metadata>'
                .. '<dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">' .. title .. '</dc:title>'
                .. '</metadata><manifest>'
            for i = 1, #articles do
                opf = opf .. '<item id="c' .. i .. '" href="c' .. i .. '.xhtml" media-type="application/xhtml+xml"/>'
                local article_key = self:articleKey(articles[i])
                local pending = flags_for(articles[i]).show_image ~= false
                    and article_key and self._pending_images and self._pending_images[article_key]
                if pending then
                    for j, img in ipairs(pending) do
                        local ext = img.name:match("%.([^.]+)$")
                        opf = opf .. '<item id="img' .. i .. "_" .. j .. '" href="images/' .. img.name
                            .. '" media-type="' .. (IMAGE_MEDIA_TYPES[ext] or "application/octet-stream") .. '"/>'
                    end
                end
            end
            opf = opf .. '</manifest><spine>'
            for i = 1, #articles do
                opf = opf .. '<itemref idref="c' .. i .. '"/>'
            end
            opf = opf .. '</spine></package>'
            writer:addFileFromMemory("OEBPS/content.opf", opf)
            local ncx = '<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">'
                .. '<head><meta name="dtb:uid" content="digest"/></head>'
                .. '<docTitle><text>' .. title .. '</text></docTitle><navMap>'
            for i, article in ipairs(articles) do
                ncx = ncx .. '<navPoint id="p' .. i .. '"><navLabel><text>'
                    .. xml_escape(article.title or "") .. '</text></navLabel>'
                    .. '<content src="c' .. i .. '.xhtml"/></navPoint>'
            end
            ncx = ncx .. '</navMap></ncx>'
            writer:addFileFromMemory("OEBPS/toc.ncx", ncx)
            for i, article in ipairs(articles) do
                local chapter_key = self:articleKey(article)
                local flags = flags_for(article)
                local pending = flags.show_image ~= false
                    and chapter_key and self._pending_images and self._pending_images[chapter_key]
                local by_url = {}
                if pending then
                    for _, img in ipairs(pending) do
                        by_url[img.url] = "images/" .. img.name
                    end
                end
                local html = '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>'
                    .. xml_escape(article.title or "") .. '</title></head><body>'
                if flags.show_title ~= false then
                    html = html .. '<h1>' .. xml_escape(article.title or "") .. '</h1>'
                end
                if flags.show_author ~= false and article.author and article.author ~= "" then
                    html = html .. '<p class="author">' .. xml_escape(article.author) .. '</p>'
                end
                if flags.show_date ~= false and article.published_at and article.published_at ~= "" then
                    html = html .. '<p class="date">' .. xml_escape(article.published_at) .. '</p>'
                end
                if flags.show_description ~= false and article.summary and article.summary ~= ""
                    and article.summary ~= article.content_html
                    and not article.summary:find("<[%a/!?]") then
                    html = html .. '<p>' .. xml_escape(article.summary) .. '</p>'
                end
                local body_html = article.content_html or ""
                if flags.content_mode == "plain" then
                    body_html = "<p>" .. xml_escape(body_html:gsub("<[^>]*>", " "):gsub("%s+", " ")) .. "</p>"
                else
                    body_html = escape_stray_markup(body_html)
                end
                html = html .. self:_localize_html(body_html, by_url) .. '</body></html>'
                writer:addFileFromMemory("OEBPS/c" .. i .. ".xhtml", html)
                if pending then
                    for _, img in ipairs(pending) do
                        local fh = io.open(img.path, "rb")
                        if fh then
                            local bytes = fh:read("*a")
                            fh:close()
                            if bytes then
                                writer:addFileFromMemory("OEBPS/images/" .. img.name, bytes)
                            end
                        end
                    end
                end
            end
            writer:close()
            return true
        end
    end
    return false
end

function AlfaFeedSync:getPickerItems()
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

function AlfaFeedSync:news_dir(export_dir)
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

function AlfaFeedSync:epub_relpath(article)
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

function AlfaFeedSync:epub_path(article, export_dir)
    local base = self:news_dir(export_dir)
    if not base then
        return nil
    end
    local rel, source = self:epub_relpath(article)
    self:make_dir(base .. "/" .. source)
    return base .. "/" .. rel
end

function AlfaFeedSync:_format_bytes(bytes)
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

function AlfaFeedSync:storage_usage(export_dir)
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

function AlfaFeedSync:_scan_source_dir(dir, manifest)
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

function AlfaFeedSync:source_deletion_manifest(source_name, export_dir)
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

function AlfaFeedSync:clean_source(source_name, export_dir)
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

function AlfaFeedSync:clean_cache(export_dir)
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
    self.offline_queue = {}
    self.digest_count = 3
    self:save_cache()
    self:_log("info", "AlfaFeed clean cache",
        "articles=" .. counts.articles, "queued=" .. counts.queued,
        "files=" .. counts.files, "dirs=" .. counts.dirs)
    return counts
end

return AlfaFeedSync
