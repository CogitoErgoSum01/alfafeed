local function runtime_require(name)
    local ok, module = pcall(require, name)
    if ok then
        return module
    end
    return nil
end


local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local IMAGE_MAX_BYTES = 2 * 1024 * 1024
local IMAGE_BLOCK_TIMEOUT = 5
local IMAGE_TOTAL_TIMEOUT = 15
local IMAGE_TMP_DIR_NAME = ".alfafeed-images-tmp"
local parser = dofile(plugin_dir .. "/parser.lua")
local xml_unescape = parser.xml_unescape
local xml_escape = parser.xml_escape

local function image_ext_for(bytes)
    if bytes:sub(1, 2) == "\255\216" then return "jpg" end
    if bytes:sub(1, 8) == "\137PNG\13\10\26\10" then return "png" end
    local gif = bytes:sub(1, 6)
    if gif == "GIF87a" or gif == "GIF89a" then return "gif" end
    if bytes:sub(1, 4) == "RIFF" and bytes:sub(9, 4) == "WEBP" then return "webp" end
    return nil
end

local function _image_urls(self, html)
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

local function _localize_html(self, html, url_to_local)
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

local function _fetch_image_binary(self, url)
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

local function _image_tmp_dir(self)
    if not self._image_tmp_path then
        self._image_tmp_path = self:news_dir(self._export_dir) .. "/" .. IMAGE_TMP_DIR_NAME
        self:make_dir(self._image_tmp_path)
    end
    return self._image_tmp_path
end

local function _cleanup_pending_images(self)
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


local function fetch_source_images(self, source, articles, progress_cb)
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

local function fetch_kept_images(self, articles, progress_cb)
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


local function download_icon(self, icon_url, key)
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

local function icon_path(self, record)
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

return {
    image_ext_for = image_ext_for,
    _image_urls = _image_urls,
    _localize_html = _localize_html,
    _fetch_image_binary = _fetch_image_binary,
    _image_tmp_dir = _image_tmp_dir,
    _cleanup_pending_images = _cleanup_pending_images,
    fetch_source_images = fetch_source_images,
    fetch_kept_images = fetch_kept_images,
    download_icon = download_icon,
    icon_path = icon_path,
}
