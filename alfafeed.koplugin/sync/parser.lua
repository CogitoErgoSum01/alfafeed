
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

local function parse_probe(self, xml, url)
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

local function parse_feed(self, xml, source_name, date_preference)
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

local function article_matches_keywords(self, article, source)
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

local function normalize_article(self, article)
    local _ = self
    if type(article) ~= "table" then
        return article
    end
    article.url = article.url or article.link
    article.content_html = article.content_html or article.content or article.summary
    return article
end

return {
    xml_unescape = xml_unescape,
    xml_escape = xml_escape,
    escape_stray_markup = escape_stray_markup,
    xml_tag = xml_tag,
    xml_tag_raw = xml_tag_raw,
    parse_feed = parse_feed,
    parse_probe = parse_probe,
    normalize_article = normalize_article,
    article_matches_keywords = article_matches_keywords,
}
