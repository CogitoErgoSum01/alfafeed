local AlfaFeed = ...

local UIManager = require("ui/uimanager")
local _ = require("gettext")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

function AlfaFeed:_networkOnline()
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.isOnline then
        return NetworkMgr:isOnline()
    end
    return false
end

function AlfaFeed:_runReadStateSync()
    local plugin = self:loadSyncPlugin()
    if not plugin then return end
    local result = plugin:sync_read_state(self.news_dir)
    self:_applyReadPaths(result and result.read_paths)
    local opened = self.settings and self.settings:readSetting("opened_articles") or {}
    local queued = false
    for _, article in ipairs(plugin.cache or {}) do
        if article.server_id and not article.is_read then
            local path = plugin:epub_path(article, self.news_dir)
            if path and opened[path] then
                if plugin:queue_read_mark(article.server_id) then
                    queued = true
                end
            end
        end
    end
    if queued then
        plugin:_flush_read_marks()
    end
    if self.screen_widget and result and result.read_marked and result.read_marked > 0 then
        self:refresh()
    end
end

function AlfaFeed:_flushPendingReadMarks()
    local plugin = self:loadSyncPlugin()
    if not plugin then return end
    plugin:_flush_read_marks()
end

function AlfaFeed:_scheduleReadStateSync()
    if self._read_state_sync_scheduled then return end
    self._read_state_sync_scheduled = true
    UIManager:scheduleIn(0.5, function()
        self._read_state_sync_scheduled = false
        if self:_networkOnline() then
            if self.screen_widget then
                self:_runReadStateSync()
            else
                self:_flushPendingReadMarks()
            end
        end
    end)
end

function AlfaFeed:onNetworkConnected()
    self:_scheduleReadStateSync()
end
