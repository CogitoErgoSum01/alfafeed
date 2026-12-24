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


local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local parser = dofile(plugin_dir .. "/parser.lua")
local xml_unescape = parser.xml_unescape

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

local function source_defaults(self)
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


local function parse_opml(self, content)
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

local function load_opml_sources(self)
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
        source.fetch = function(for_sync)
            return self:_fetch_by_transport(source, for_sync)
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
            source.fetch = function(for_sync)
                return self:_fetch_by_transport(source, for_sync)
            end
            self:addSource(source)
            added = added + 1
        end
    end
    return #feeds + added
end

local function validate_source_edit(self, name, url)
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

local function save_source_edit(self, source_url, name, url, enabled, fetch_images, opts)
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

local function add_source(self, name, url, enabled, fetch_images, opts)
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
    source.fetch = function(for_sync)
        return self:_fetch_by_transport(source, for_sync)
    end
    self:addSource(source)
    self:save_source_overrides()
    self:_log("dbg", "AlfaFeed source saved:", valid_name)
    return true
end

local function import_feeds(self, entries)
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

return {
    sourceDefaults = sourceDefaults,
    applySourceOptions = applySourceOptions,
    source_defaults = source_defaults,
    parse_opml = parse_opml,
    load_opml_sources = load_opml_sources,
    validate_source_edit = validate_source_edit,
    save_source_edit = save_source_edit,
    add_source = add_source,
    import_feeds = import_feeds,
}
