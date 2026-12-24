local AlfaFeed = ...

local LuaSettings = require("luasettings")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local SERVER_REACH_TIMEOUT = 5

function AlfaFeed:_diskServerTrio()
    local handle = io.open(self.settings_file, "r")
    if not handle then
        return nil
    end
    handle:close()
    local ok, fresh = pcall(function() return LuaSettings:open(self.settings_file) end)
    if not ok or not fresh then
        return nil
    end
    return {
        url = fresh:readSetting("server_url") or "",
        username = fresh:readSetting("server_username") or "",
        password = fresh:readSetting("server_password") or "",
    }
end

function AlfaFeed:_refreshServerAccount()
    local disk = self:_diskServerTrio()
    if disk then
        self.server_account = disk
    end
    if not self.server_account then
        self.server_account = { url = "", username = "", password = "" }
    end
    return self.server_account
end


function AlfaFeed:_tcp_connect(host, port, timeout)
    local socket = require("socket")
    local conn = socket.tcp()
    conn:settimeout(timeout)
    local ok, err = conn:connect(host, port)
    conn:close()
    return ok ~= nil, err
end

function AlfaFeed:_hostReachable(url)
    local scheme = url:match("^(https?)://")
    local rest = url:match("^https?://(%S+)$")
    if not scheme or not rest then
        return false, "invalid URL"
    end
    local hostport = rest:match("^([^/]+)")
    local host, port = hostport:match("^(.+):(%d+)$")
    if not host then
        host = hostport
        port = scheme == "https" and "443" or "80"
    end
    if host:match("^%b[]$") then
        host = host:sub(2, -2)
    end
    return self:_tcp_connect(host, tonumber(port), SERVER_REACH_TIMEOUT)
end

function AlfaFeed:_serverAccount()
    local account = self.server_account
    if type(account) ~= "table" then
        return nil
    end
    local url = tostring(account.url or ""):gsub("/+$", "")
    local username = tostring(account.username or "")
    local password = tostring(account.password or "")
    if url == "" or username == "" or password == "" then
        return nil
    end
    return { url = url, username = username, password = password }
end
