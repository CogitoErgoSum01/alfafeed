local AlfaFeed = ...

local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template


function AlfaFeed:showFeedManager()
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        UIManager:show(InfoMessage:new{
            text = T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)),
            timeout = 3,
        })
        return
    end
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    self._display_sync_plugin = nil
    local items = {}
    for i = 1, #sync_plugin.sources do
        local source = sync_plugin.sources[i]
        local state = (source.enabled ~= false and _("enabled") or _("disabled"))
            .. " · " .. (source.fetch_images ~= false and _("images on") or _("images off"))
        if sync_plugin:source_is_broken(source) then
            state = state .. " · " .. _("broken")
        end
        table.insert(items, {
            kind = "folder",
            title = source.name,
            meta = (source.transport == "account" and _("Server account") or source.url) .. " · " .. state,
            snippet = _("Tap to edit this source."),
            icon_path = sync_plugin:icon_path(source),
            badge_icon = source.transport == "account" and "wifi"
                or (source.origin == "opml" and "appbar.filebrowser" or "appbar.navigation"),
            callback = function() self:openSourceEditor(sync_plugin, source) end,
        })
    end
    if #items == 0 then
        table.insert(items, {
            kind = "folder",
            title = _("No sources"),
            meta = _("No feeds configured."),
            snippet = _("Add feeds to feeds.opml in the AlfaFeed data folder."),
            callback = function() end,
        })
    end
    self:makeScreen(T(_("Feeds · %1"), #sync_plugin.sources), items, {
        compact_rows = true,
        navbar_left = {
            { icon = "chevron.left", callback = function() self:showSettings() end },
        },
        navbar_right = {
            { icon = "plus", callback = function() self:_showAddFeedChooser(sync_plugin) end },
            { icon = "close", id = "close", callback = function() self:showAllArticles() end },
        },
    })
end
