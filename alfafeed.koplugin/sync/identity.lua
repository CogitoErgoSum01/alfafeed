local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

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



local function _find_existing_article(self, incoming)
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

local function _assign_server_ids(self, parsed_items)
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

return {
    normalize_url_key = normalize_url_key,
    _find_existing_article = _find_existing_article,
    _assign_server_ids = _assign_server_ids,
}
