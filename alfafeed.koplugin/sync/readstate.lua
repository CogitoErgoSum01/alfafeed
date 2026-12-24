local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local greader = dofile(plugin_dir .. "/greader.lua")
local greader_url_encode = greader.greader_url_encode
local identity = dofile(plugin_dir .. "/identity.lua")
local normalize_url_key = identity.normalize_url_key

local function queue_read_mark(self, server_id)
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

local function queue_read_mark_for_path(self, path, export_dir)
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

local function _flush_read_marks(self)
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


local function _targeted_heal_streams(self, remaining)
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

local function sync_read_state(self, export_dir)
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

return {
    queue_read_mark = queue_read_mark,
    queue_read_mark_for_path = queue_read_mark_for_path,
    _flush_read_marks = _flush_read_marks,
    _targeted_heal_streams = _targeted_heal_streams,
    sync_read_state = sync_read_state,
}
