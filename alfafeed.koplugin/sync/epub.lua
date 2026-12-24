local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local IMAGE_MEDIA_TYPES = {
    jpg = "image/jpeg",
    png = "image/png",
    gif = "image/gif",
    webp = "image/webp",
}
local parser = dofile(plugin_dir .. "/parser.lua")
local xml_escape = parser.xml_escape
local escape_stray_markup = parser.escape_stray_markup

local function export_articles(self, articles, export_dir, progress_cb)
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


local function buildEPUB(self, articles, output_path)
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

return {
    export_articles = export_articles,
    buildEPUB = buildEPUB,
}
