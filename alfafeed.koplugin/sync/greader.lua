local GREADER_PAGE_SIZE = 50
local GREADER_MAX_PAGES = 20
local function runtime_require(name)
    local ok, module = pcall(require, name)
    if ok then
        return module
    end
    return nil
end


local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local identity = dofile(plugin_dir .. "/identity.lua")

local function greader_url_encode(value)
    return (tostring(value):gsub(".", function(char)
        if char:match("[%w_%.%-%~]") then
            return char
        end
        return string.format("%%%02X", char:byte())
    end))
end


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

local function _greader_account(self)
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

local function _greader_decode(self, body)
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

local function _greader_auth(self)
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

local function _greader_request_raw(self, method, path, params, body)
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

local function _greader_request(self, path, params)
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

local function _greader_post(self, path, body)
    return self:_greader_request_raw("POST", path, nil, body)
end

local function _greader_token(self)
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

local function _greader_parse_subscriptions(self, decoded)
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

local function _greader_subscriptions(self)
    local decoded, err = self:_greader_request("reader/api/0/subscription/list", { output = "json" })
    if not decoded then
        return nil, err
    end
    return self:_greader_parse_subscriptions(decoded)
end

local function _greader_parse_stream_items(self, decoded, source_name)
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

local function _fetch_account_source(self, source, for_sync)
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
    if for_sync then
        return articles
    end
    return self:_cap_fetched(articles, source.max_per_feed)
end

local function _greader_read_ids(self, stream_id)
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

local function _greader_stream_contents(self, stream_id, max_pages)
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

return {
    greader_url_encode = greader_url_encode,
    greader_alternate_base = greader_alternate_base,
    greader_transport_err = greader_transport_err,
    _greader_account = _greader_account,
    _greader_decode = _greader_decode,
    _greader_auth = _greader_auth,
    _greader_request_raw = _greader_request_raw,
    _greader_request = _greader_request,
    _greader_post = _greader_post,
    _greader_token = _greader_token,
    _greader_parse_subscriptions = _greader_parse_subscriptions,
    _greader_subscriptions = _greader_subscriptions,
    _greader_parse_stream_items = _greader_parse_stream_items,
    _fetch_account_source = _fetch_account_source,
    _greader_read_ids = _greader_read_ids,
    _greader_stream_contents = _greader_stream_contents,
}
