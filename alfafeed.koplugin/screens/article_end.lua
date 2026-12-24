local AlfaFeed = ...

local BD = require("ui/bidi")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local modals = dofile(plugin_dir .. "/modals.lua")
local show_modal = modals.show_modal
local close_modal_backdrop = modals.close_modal_backdrop
local paths = dofile(plugin_dir .. "/../util/paths.lua")
local normalizePath = paths.normalizePath
local basename = paths.basename
local dirname = paths.dirname
local lower = paths.lower
local stripExt = paths.stripExt
local isNewsFile = paths.isNewsFile
local fileMtime = paths.fileMtime

function AlfaFeed:isNewsEpub(path)
    if not path then return false end
    if not lower(path):match("%.epub$") then return false end
    local dir = normalizePath(self.news_dir)
    if not dir then return false end
    return path:sub(1, #dir) == dir
end

function AlfaFeed:neighborArticlePaths(current)
    local dir = dirname(current) .. "/"
    local source = basename(dir:gsub("/+$", ""))
    if lfs.attributes(dir, "mode") ~= "directory" then return nil, nil end
    local entries = {}
    for entry in lfs.dir(dir) do
        if entry ~= "." and entry ~= ".." and isNewsFile(entry) then
            local full = dir .. entry
            if lfs.attributes(full, "mode") == "file" and self:itemMatchesFilter(source) then
                table.insert(entries, { path = full, title = stripExt(entry), mtime = fileMtime(full) })
            end
        end
    end
    table.sort(entries, function(a, b)
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    for idx_, it in ipairs(entries) do
        if it.path == current then
            local nxt = entries[idx_ + 1] or entries[1]
            local prv = entries[idx_ - 1] or entries[#entries]
            if nxt and nxt.path == current then nxt = nil end
            if prv and prv.path == current then prv = nil end
            return prv and prv.path or nil, nxt and nxt.path or nil
        end
    end
    return nil, nil
end

function AlfaFeed:nextArticlePath(current)
    local _, nxt = self:neighborArticlePaths(current)
    return nxt
end

function AlfaFeed:prevArticlePath(current)
    local prv = self:neighborArticlePaths(current)
    return prv
end

function AlfaFeed:backToNewsList()
    self:closeEndDocumentWidgets()
    self:open()
    local ReaderUI = require("apps/reader/readerui")
    local reader = ReaderUI.instance
    if reader then UIManager:close(reader) end
end

function AlfaFeed:closeEndDocumentWidgets()
    local stack = UIManager._window_stack
    if type(stack) == "table" then
        for idx_ = #stack, 1, -1 do
            local entry = stack[idx_]
            local widget = entry and (entry.widget or entry)
            local is_finish = widget and (widget.name == "end_document" or widget.name == "zen_end_book")
            if is_finish and widget ~= self.eoa_dialog then UIManager:close(widget) end
        end
        return
    end
    for _ = 1, 5 do
        local top = UIManager:getTopmostVisibleWidget()
        local is_finish = top and (top.name == "end_document" or top.name == "zen_end_book")
        if not is_finish or top == self.eoa_dialog then break end
        UIManager:close(top)
    end
end

function AlfaFeed:showEndOfArticleDialog(current, prev_path, next_path)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function closeDialog()
        if dialog then UIManager:close(dialog) end
    end
    dialog = ButtonDialog:new{
        name = "zen_end_book",
        title = T(_("End of article\n%1"), BD.filename(basename(current))),
        title_align = "center",
        buttons = {
            {
                {
                    text = _("Previous article"),
                    enabled = prev_path ~= nil,
                    callback = function()
                        closeDialog()
                        self:closeEndDocumentWidgets()
                        self:closeScreen()
                        self:openArticle(prev_path)
                    end,
                },
                {
                    text = _("Next article"),
                    enabled = next_path ~= nil,
                    callback = function()
                        closeDialog()
                        self:closeEndDocumentWidgets()
                        self:closeScreen()
                        self:openArticle(next_path)
                    end,
                },
            },
            { { text = _("Back to AlfaFeed"), callback = function() closeDialog(); self:backToNewsList() end } },
            { { text = _("Close"), callback = function() closeDialog(); self:backToNewsList() end } },
        },
    }
    self.eoa_dialog = dialog
    show_modal(dialog)
    return dialog
end

function AlfaFeed:onEndOfBook()
    local document = self.ui and self.ui.document
    if not document or not self:isNewsEpub(document.file) then return end
    local current = document.file
    local prev_path, next_path = self:neighborArticlePaths(current)
    self:closeEndDocumentWidgets()
    self:showEndOfArticleDialog(current, prev_path, next_path)
    UIManager:nextTick(function()
        self:closeEndDocumentWidgets()
    end)
    return true
end

function AlfaFeed:openArticle(path)
    if not path then return end
    logger.dbg("AlfaFeed open article:", path)
    self:_markArticleOpened(path)
    local sync_plugin = self:loadSyncPlugin()
    if sync_plugin then
        sync_plugin:queue_read_mark_for_path(path, self.news_dir)
        UIManager:nextTick(function()
            local flusher = self:loadSyncPlugin()
            if flusher then
                flusher:_flush_read_marks()
            end
        end)
    end
    self:closeScreen()
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(path)
end

function AlfaFeed:openFolderInFM(path)
    if not path then return end
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then
        FileManager.instance:reinit(path)
    else
        FileManager:showFiles(path)
    end
end

function AlfaFeed:showArticleActions(path, title)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        title = title or basename(path),
        title_align = "center",
        buttons = {
            {
                { text = _("Open"), icon = "book.opened", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:openArticle(path)
                end },
                { text = _("Delete"), icon = "cancel", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:confirmDelete(path)
                end },
            },
            {
                { text = _("Show in file manager"), icon = "appbar.filebrowser", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:openFolderInFM(dirname(path) .. "/")
                end },
            },
            { { text = _("Cancel"), icon = "close", callback = function()
                UIManager:close(dialog)
                close_modal_backdrop(dialog)
            end } },
        },
    }
    show_modal(dialog)
    return true
end

function AlfaFeed:confirmDelete(path)
    local ConfirmBox = require("ui/widget/confirmbox")
    show_modal(ConfirmBox:new{
        text = T(_("Delete this article?\n\n%1"), BD.filename(basename(path))),
        ok_text = _("Delete"),
        ok_callback = function()
            local ok, err = os.remove(path)
            if ok then
                UIManager:show(InfoMessage:new{ text = _("Deleted."), timeout = 2 })
                self:refresh()
            else
                UIManager:show(InfoMessage:new{ text = T(_("Delete failed: %1"), tostring(err)) })
            end
        end,
    })
end

return AlfaFeed
