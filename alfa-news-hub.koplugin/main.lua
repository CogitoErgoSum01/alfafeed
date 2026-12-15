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

local AlfaNewsHub = WidgetContainer:extend({
    name = "alfa-news-hub",
})

function AlfaNewsHub:init()
    self.digest_count = 3
    self.sources = {}
end

function AlfaNewsHub:addSource(source)
    table.insert(self.sources, source)
end

function AlfaNewsHub:getDigestCount()
    return self.digest_count
end

function AlfaNewsHub:setDigestCount(n)
    if type(n) == "number" and n > 0 then
        self.digest_count = math.floor(n)
    end
end

function AlfaNewsHub:fetchArticles()
    local articles = {}
    for _, source in ipairs(self.sources) do
        if source.fetch then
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

function AlfaNewsHub:buildEPUB(articles, output_path)
    local _ = self
    local has_archiver, Archiver = pcall(require, "ffi/archiver")
    if has_archiver and Archiver.Writer then
        local writer = Archiver.Writer:new()
        if writer:open(output_path, "zip") then
            writer:addFileFromMemory("mimetype", "application/epub+zip")
            writer:setZipCompression("deflate")
            local container = '<?xml version="1.0"?>'
                .. '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
                .. '<rootfiles><rootfile full-path="OEBPS/content.opf"'
                .. ' media-type="application/oebps-package+xml"/></rootfiles></container>'
            writer:addFileFromMemory("META-INF/container.xml", container)
            local opf = '<?xml version="1.0"?><package version="3.0"'
                .. ' xmlns="http://www.idpf.org/2007/opf"><metadata>'
                .. '<dc:title xmlns:dc="http://purl.org/dc/elements/1.1/">Digest</dc:title>'
                .. '</metadata><manifest>'
            for i = 1, #articles do
                opf = opf .. '<item id="c' .. i .. '" href="c' .. i .. '.xhtml" media-type="application/xhtml+xml"/>'
            end
            opf = opf .. '</manifest><spine>'
            for i = 1, #articles do
                opf = opf .. '<itemref idref="c' .. i .. '"/>'
            end
            opf = opf .. '</spine></package>'
            writer:addFileFromMemory("OEBPS/content.opf", opf)
            local ncx = '<?xml version="1.0"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">'
                .. '<head><meta name="dtb:uid" content="digest"/></head>'
                .. '<docTitle><text>Digest</text></docTitle><navMap>'
            for i, article in ipairs(articles) do
                ncx = ncx .. '<navPoint id="p' .. i .. '"><navLabel><text>'
                    .. (article.title or "") .. '</text></navLabel>'
                    .. '<content src="c' .. i .. '.xhtml"/></navPoint>'
            end
            ncx = ncx .. '</navMap></ncx>'
            writer:addFileFromMemory("OEBPS/toc.ncx", ncx)
            for i, article in ipairs(articles) do
                local html = '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>'
                    .. (article.title or "") .. '</title></head><body><h1>'
                    .. (article.title or "") .. '</h1>' .. (article.content_html or "")
                    .. '</body></html>'
                writer:addFileFromMemory("OEBPS/c" .. i .. ".xhtml", html)
            end
            writer:close()
            return true
        end
    end
    return false
end

function AlfaNewsHub:getPickerItems()
    local articles = self:fetchArticles()
    local items = {}
    for i, article in ipairs(articles) do
        table.insert(items, {
            text = article.title or ("Article " .. i),
            article = article,
        })
    end
    return items
end

return AlfaNewsHub
