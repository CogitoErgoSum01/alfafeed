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

local sync_source = debug.getinfo(1, "S").source
local sync_dir = assert(sync_source:match("^@(.*)/[^/]*$"), "alfafeed sync: cannot resolve plugin directory")
local parser = dofile(sync_dir .. "/sync/parser.lua")
AlfaFeedSync.parse_feed = parser.parse_feed
AlfaFeedSync.parse_probe = parser.parse_probe
AlfaFeedSync.normalize_article = parser.normalize_article
AlfaFeedSync.article_matches_keywords = parser.article_matches_keywords
local xml_unescape = parser.xml_unescape
local xml_escape = parser.xml_escape
local escape_stray_markup = parser.escape_stray_markup
local identity = dofile(sync_dir .. "/sync/identity.lua")
local images = dofile(sync_dir .. "/sync/images.lua")
local greader = dofile(sync_dir .. "/sync/greader.lua")
local readstate = dofile(sync_dir .. "/sync/readstate.lua")
local epub = dofile(sync_dir .. "/sync/epub.lua")
local store = dofile(sync_dir .. "/sync/store.lua")
local sources_mod = dofile(sync_dir .. "/sync/sources.lua")
local normalize_url_key = identity.normalize_url_key
AlfaFeedSync._normalize_url_key = identity.normalize_url_key
AlfaFeedSync.normalize_url_key = identity.normalize_url_key
AlfaFeedSync._find_existing_article = identity._find_existing_article
AlfaFeedSync._assign_server_ids = identity._assign_server_ids
AlfaFeedSync.image_ext_for = images.image_ext_for
AlfaFeedSync._image_urls = images._image_urls
AlfaFeedSync._localize_html = images._localize_html
AlfaFeedSync._fetch_image_binary = images._fetch_image_binary
AlfaFeedSync._image_tmp_dir = images._image_tmp_dir
AlfaFeedSync._cleanup_pending_images = images._cleanup_pending_images
AlfaFeedSync.fetch_source_images = images.fetch_source_images
AlfaFeedSync.fetch_kept_images = images.fetch_kept_images
AlfaFeedSync.download_icon = images.download_icon
AlfaFeedSync.icon_path = images.icon_path
AlfaFeedSync.base = greader.base
AlfaFeedSync.username = greader.username
AlfaFeedSync.body = greader.body
AlfaFeedSync.method = greader.method
AlfaFeedSync.headers = greader.headers
AlfaFeedSync.categories = greader.categories
AlfaFeedSync.url = greader.url
AlfaFeedSync.summary = greader.summary
AlfaFeedSync.greader_url_encode = greader.greader_url_encode
AlfaFeedSync.greader_alternate_base = greader.greader_alternate_base
AlfaFeedSync.greader_transport_err = greader.greader_transport_err
AlfaFeedSync._greader_account = greader._greader_account
AlfaFeedSync._greader_decode = greader._greader_decode
AlfaFeedSync._greader_auth = greader._greader_auth
AlfaFeedSync._greader_request_raw = greader._greader_request_raw
AlfaFeedSync._greader_request = greader._greader_request
AlfaFeedSync._greader_post = greader._greader_post
AlfaFeedSync._greader_token = greader._greader_token
AlfaFeedSync._greader_parse_subscriptions = greader._greader_parse_subscriptions
AlfaFeedSync._greader_subscriptions = greader._greader_subscriptions
AlfaFeedSync._greader_parse_stream_items = greader._greader_parse_stream_items
AlfaFeedSync._fetch_account_source = greader._fetch_account_source
AlfaFeedSync._greader_read_ids = greader._greader_read_ids
AlfaFeedSync._greader_stream_contents = greader._greader_stream_contents
AlfaFeedSync.marks_sent = readstate.marks_sent
AlfaFeedSync.marks_pending = readstate.marks_pending
AlfaFeedSync.read_ids_error = readstate.read_ids_error
AlfaFeedSync.read_paths = readstate.read_paths
AlfaFeedSync.read_marked = readstate.read_marked
AlfaFeedSync.queue_read_mark = readstate.queue_read_mark
AlfaFeedSync.queue_read_mark_for_path = readstate.queue_read_mark_for_path
AlfaFeedSync._flush_read_marks = readstate._flush_read_marks
AlfaFeedSync._targeted_heal_streams = readstate._targeted_heal_streams
AlfaFeedSync.sync_read_state = readstate.sync_read_state
AlfaFeedSync.export_articles = epub.export_articles
AlfaFeedSync.buildEPUB = epub.buildEPUB
AlfaFeedSync.data_dir = store.data_dir
AlfaFeedSync.cache_file = store.cache_file
AlfaFeedSync.save_cache = store.save_cache
AlfaFeedSync.load_cache = store.load_cache
AlfaFeedSync.source_config_file = store.source_config_file
AlfaFeedSync.save_source_overrides = store.save_source_overrides
AlfaFeedSync.load_source_overrides = store.load_source_overrides
AlfaFeedSync.word_count_file = store.word_count_file
AlfaFeedSync.load_word_counts = store.load_word_counts
AlfaFeedSync.save_word_counts = store.save_word_counts
AlfaFeedSync._count_words = store._count_words
AlfaFeedSync._reading_minutes = store._reading_minutes
AlfaFeedSync.remember_word_count = store.remember_word_count
AlfaFeedSync.reading_time_label = store.reading_time_label
AlfaFeedSync.backfill_word_counts = store.backfill_word_counts
AlfaFeedSync.articleKey = store.articleKey
AlfaFeedSync.storeArticle = store.storeArticle
AlfaFeedSync.queueOffline = store.queueOffline
AlfaFeedSync.getCachedArticles = store.getCachedArticles
AlfaFeedSync._note_fetch_outcome = store._note_fetch_outcome
AlfaFeedSync.source_is_broken = store.source_is_broken
AlfaFeedSync.trim_cache = store.trim_cache
AlfaFeedSync.make_dir = store.make_dir
AlfaFeedSync.getPickerItems = store.getPickerItems
AlfaFeedSync.news_dir = store.news_dir
AlfaFeedSync.epub_relpath = store.epub_relpath
AlfaFeedSync.epub_path = store.epub_path
AlfaFeedSync._format_bytes = store._format_bytes
AlfaFeedSync.storage_usage = store.storage_usage
AlfaFeedSync._scan_source_dir = store._scan_source_dir
AlfaFeedSync.source_deletion_manifest = store.source_deletion_manifest
AlfaFeedSync.clean_source = store.clean_source
AlfaFeedSync.clean_cache = store.clean_cache
AlfaFeedSync.sourceDefaults = sources_mod.sourceDefaults
AlfaFeedSync.applySourceOptions = sources_mod.applySourceOptions
AlfaFeedSync.source_defaults = sources_mod.source_defaults
AlfaFeedSync.parse_opml = sources_mod.parse_opml
AlfaFeedSync.load_opml_sources = sources_mod.load_opml_sources
AlfaFeedSync.validate_source_edit = sources_mod.validate_source_edit
AlfaFeedSync.save_source_edit = sources_mod.save_source_edit
AlfaFeedSync.add_source = sources_mod.add_source
AlfaFeedSync.import_feeds = sources_mod.import_feeds

local MAX_PER_FEED = 20
local READING_WPM = 200
local GREADER_PAGE_SIZE = 50
local GREADER_MAX_PAGES = 20
local SYNC_CANCELLED = "AlfaFeedSyncCancelled"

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

local function runtime_require(name)
    local ok, module = pcall(require, name)
    if ok then
        return module
    end
    return nil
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

function AlfaFeedSync:_report(progress_cb, phase, name, done, total, fetched, failed, source_name)
    local _ = self
    if progress_cb and progress_cb(phase, name, done, total, fetched, failed, source_name) == false then
        error(SYNC_CANCELLED)
    end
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

function AlfaFeedSync:probe_feed(url)
    local xml = self:fetch_raw(url, 10)
    if not xml then
        return nil
    end
    return self:parse_probe(xml, url)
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

return AlfaFeedSync
