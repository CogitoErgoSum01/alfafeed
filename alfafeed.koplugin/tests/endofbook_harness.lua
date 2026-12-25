local script = arg[0] or ""
local script_dir = script:match("^(.*)/[^/]+$") or "."
local plugin_path = script_dir .. "/../main.lua"

local tmpbase = "/tmp/alfafeed-eoa-test"
os.execute("rm -rf " .. tmpbase)
os.execute("mkdir -p " .. tmpbase .. "/src")
os.execute("mkdir -p " .. tmpbase .. "/solo")
local srcfiles = {
    { name = "a.epub", mtime = 3000 },
    { name = "b.epub", mtime = 2000 },
    { name = "c.epub", mtime = 1000 },
}
local file_mtime = {}
local dir_children = {
    [tmpbase] = { "src", "solo" },
    [tmpbase .. "/src"] = { "a.epub", "b.epub", "c.epub" },
    [tmpbase .. "/solo"] = { "only.epub" },
}
local dirset = { [tmpbase] = true, [tmpbase .. "/src"] = true, [tmpbase .. "/solo"] = true }
for _, f in ipairs(srcfiles) do
    local p = tmpbase .. "/src/" .. f.name
    local fh = io.open(p, "w")
    fh:write("x")
    fh:close()
    file_mtime[p] = f.mtime
end
local solofile = tmpbase .. "/solo/only.epub"
local solofh = io.open(solofile, "w")
solofh:write("x")
solofh:close()
file_mtime[solofile] = 500

os.execute("mkdir -p " .. tmpbase .. "/lazyroot/srclazy")
local lazyfile = tmpbase .. "/lazyroot/srclazy/note.html"
local lazyfh = io.open(lazyfile, "w")
lazyfh:write("<html><body>para secretword here</body></html>")
lazyfh:close()
file_mtime[lazyfile] = 7000
dir_children[tmpbase .. "/lazyroot"] = { "srclazy" }
dir_children[tmpbase .. "/lazyroot/srclazy"] = { "note.html" }
dirset[tmpbase .. "/lazyroot"] = true
dirset[tmpbase .. "/lazyroot/srclazy"] = true

local function strip_slash(p)
    return (tostring(p):gsub("/+$", ""))
end

local lfs_stub = {}
function lfs_stub.mkdir(path) os.execute("mkdir -p " .. path) end
function lfs_stub.attributes(path, attr)
    local p = strip_slash(path)
    local mode = nil
    if file_mtime[p] then
        mode = "file"
    elseif dirset[p] then
        mode = "directory"
    end
    if attr == "mode" then
        return mode
    end
    if attr == "modification" then
        return file_mtime[p]
    end
    if attr == "size" then
        local fh = io.open(p, "rb")
        if fh then
            local size = fh:seek("end")
            fh:close()
            return size
        end
        return nil
    end
    if mode == nil then
        return nil
    end
    return { mode = mode, modification = file_mtime[p] or 0 }
end
function lfs_stub.dir(path)
    local registered = dir_children[strip_slash(path)] or {}
    local names = {}
    for _, name in ipairs(registered) do
        if os.execute("test -e '" .. strip_slash(path) .. "/" .. name .. "'") == 0 then
            table.insert(names, name)
        end
    end
    local i = 0
    return function()
        i = i + 1
        return names[i]
    end
end

local function widget_module()
    local M = {}
    function M:new(t)
        local o = setmetatable(t or {}, { __index = self })
        if o.init then o:init() end
        return o
    end
    function M:extend(t)
        return setmetatable(t or {}, { __index = self })
    end
    function M:getSize()
        return { w = 10, h = 10 }
    end
    function M:paintTo() end
    function M:handleEvent() end
    function M:onShowKeyboard() end
    function M:getInputText() return self.input or "" end
    function M:unfocus() end
    function M:onCloseKeyboard() end
    function M:getText() return self.text or self.input or "" end
    function M:resetLayout() end
    function M:setText(t) self.text = t end
    function M:addWidget(widget)
        if not self._added_widgets then
            self._added_widgets = {}
        end
        table.insert(self._added_widgets, widget)
    end
    function M:warn() end
    function M:err() end
    function M:info() end
    function M:dbg() end
    return M
end

local ScreenStub = { _w = 600, _h = 800 }
function ScreenStub:getWidth() return self._w end
function ScreenStub:getHeight() return self._h end
function ScreenStub:scaleBySize(n) return n end

local dispatch_event

local UIManager = { _window_stack = {}, _queue = {}, exited = false }
function UIManager:show(w)
    table.insert(self._window_stack, { widget = w })
    dispatch_event(w, "Show")
end
function UIManager:close(w)
    if w then
        dispatch_event(w, "FlushSettings")
        dispatch_event(w, "CloseWidget")
    end
    for i = #self._window_stack, 1, -1 do
        if self._window_stack[i].widget == w then
            table.remove(self._window_stack, i)
            break
        end
    end
    if #self._window_stack == 0 then
        self.exited = true
    end
end
function UIManager:getTopmostVisibleWidget()
    local e = self._window_stack[#self._window_stack]
    if e then return e.widget end
    return nil
end
function UIManager:nextTick(fn)
    table.insert(self._queue, fn)
end
UIManager.scheduleIn = function(a, b, c)
    local fn = c or b
    table.insert(UIManager._queue, fn)
end
function UIManager:setDirty(widget) self._dirty_widget = widget end
function UIManager:forceRePaint() end
function UIManager:step()
    local fn = table.remove(self._queue, 1)
    if fn then fn() end
    return fn ~= nil
end
function UIManager:flush()
    local guard = 0
    while #self._queue > 0 and guard < 100 do
        guard = guard + 1
        self:step()
    end
end
function UIManager:reset()
    self._window_stack = {}
    self._queue = {}
    self.exited = false
end

dispatch_event = function(widget, name, ...)
    local handler = widget["on" .. name]
    if type(handler) == "function" then
        return handler(widget, ...)
    end
end

local function press_close_key()
    local top = UIManager:getTopmostVisibleWidget()
    if not top or not top.key_events then
        return nil
    end
    local seq = top.key_events.Close
    if not seq then
        return nil
    end
    return dispatch_event(top, seq.event or "Close")
end

local ReaderUIStub = { instance = nil, opened = nil }
function ReaderUIStub:showReader(path)
    self.opened = path
end

local generic_names = {
    "ui/widget/button",
    "ui/widget/container/centercontainer",
    "ui/widget/container/framecontainer",
    "ui/widget/container/inputcontainer",
    "ui/widget/inputdialog",
    "ui/widget/inputtext",
    "ui/widget/focusmanager",
    "ui/widget/container/leftcontainer",
    "ui/widget/linewidget",
    "luasettings",
    "ui/widget/container/rightcontainer",
    "ui/widget/container/bottomcontainer",
    "ui/widget/container/topcontainer",
    "ui/widget/container/scrollablecontainer",
    "ui/widget/textboxwidget",
    "ui/widget/textwidget",
    "ui/widget/verticalgroup",
    "ui/widget/verticalspan",
    "ui/widget/container/widgetcontainer",
    "ui/widget/horizontalgroup",
    "ui/widget/horizontalspan",
    "ui/widget/iconbutton",
    "ui/widget/iconwidget",
    "ui/widget/imagewidget",
    "ui/widget/infomessage",
    "ui/widget/buttondialog",
    "ui/widget/confirmbox",
    "ui/gesturerange",
    "logger",
    "util",
}
for _, name in ipairs(generic_names) do
    package.preload[name] = function() return widget_module() end
end
package.preload["util"] = function()
    local m = widget_module()
    m.getSafeFilename = function(s) return s end
    return m
end
package.preload["ui/uimanager"] = function() return UIManager end
package.preload["luasettings"] = function()
    local store = {}
    return {
        _store = store,
        open = function(_, path)
            store[path] = store[path] or {}
            local data = store[path]
            return {
                readSetting = function(_, k) return data[k] end,
                saveSetting = function(_, k, v) data[k] = v end,
                flush = function() return true end,
            }
        end,
    }
end
package.preload["libs/libkoreader-lfs"] = function() return lfs_stub end
package.preload["apps/reader/readerui"] = function() return ReaderUIStub end
package.preload["apps/filemanager/filemanager"] = function()
    return {
        instance = nil,
        shown_count = 0,
        showFiles = function(self)
            self.shown_count = self.shown_count + 1
            UIManager:show({ name = "FileManager" })
        end,
    }
end
package.preload["gettext"] = function() return function(s) return s end end
package.preload["ffi/util"] = function()
    local function tpl(fmt, ...)
        local s = tostring(fmt):gsub("%%%%", "\1")
        s = s:gsub("%%%d+", "%%s")
        s = s:gsub("\1", "%%%%")
        return string.format(s, ...)
    end
    return { template = tpl }
end
package.preload["ui/bidi"] = function()
    return { filename = function(s) return tostring(s) end }
end
package.preload["ffi/blitbuffer"] = function()
    return { COLOR_WHITE = 0, COLOR_DARK_GRAY = 1 }
end
package.preload["ui/font"] = function()
    return { getFace = function(_, _, size) return { size = size or 12 } end }
end
package.preload["ui/geometry"] = function()
    return { new = function(_, t) return t end }
end
package.preload["ui/size"] = function()
    return {
        padding = { large = 12, small = 6, default = 8 },
        margin = { default = 5 },
        border = { inputtext = 1 },
        radius = { button = 7, window = 7, default = 2 },
        item = { height_large = 44, height_default = 30 },
        line = { medium = 2, thin = 1 },
        span = { vertical_large = 10 },
    }
end
package.preload["datastorage"] = function()
    return {
        getSettingsDir = function() return tmpbase .. "/settings" end,
        getFullDataDir = function() return tmpbase end,
        getDataDir = function() return tmpbase end,
    }
end
package.preload["device"] = function()
    return {
        screen = ScreenStub,
        hasKeys = function() return false end,
        input = { group = { Back = {} } },
        isEmulator = function() return true end,
    }
end

local AlfaFeed = dofile(plugin_path)

local function new_instance(file)
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.news_dir = tmpbase .. "/"
    inst.view_mode = "list"
    inst.order_by = "date_added"
    inst.active_filter = nil
    inst.category_map = { by_source = {}, categories = {} }
    inst.nav_stack = {}
    inst.screen_widget = nil
    inst.eoa_dialog = nil
    inst.ui = { document = { file = file } }
    return inst
end

local afile = tmpbase .. "/src/a.epub"
local bfile = tmpbase .. "/src/b.epub"
local cfile = tmpbase .. "/src/c.epub"

local function contains_widget(w)
    for _, e in ipairs(UIManager._window_stack) do
        if e.widget == w then return true end
    end
    return false
end

local function write_test_opml()
    os.execute("mkdir -p " .. tmpbase .. "/alfafeed")
    local fh = io.open(tmpbase .. "/alfafeed/feeds.opml", "w")
    fh:write('<opml><body><outline text="HN" xmlUrl="https://x/feed"/></body></opml>')
    fh:close()
end

local function find_button(dialog, text)
    for _, group in ipairs((dialog and dialog.buttons) or {}) do
        for _, b in ipairs(group) do
            if b.text == text then return b end
        end
    end
    return nil
end

local function find_row(root, label)
    local seen = {}
    local function subtree_has_text(node, seen2)
        if type(node) ~= "table" or seen2[node] then
            return false
        end
        seen2[node] = true
        if node.text == label then
            return true
        end
        for _, child in pairs(node) do
            if type(child) == "table" and subtree_has_text(child, seen2) then
                return true
            end
        end
        return false
    end
    local function walk(node)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if type(node.onTap) == "function" and subtree_has_text(node, {}) then
            return node
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                local found = walk(child)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    return walk(root)
end

local function setup_dialog(file)
    UIManager:reset()
    ReaderUIStub.opened = nil
    local inst = new_instance(file)
    local reader = { name = "readerui" }
    local enddoc = { name = "end_document" }
    ReaderUIStub.instance = reader
    UIManager:show(reader)
    UIManager:show(enddoc)
    inst:onEndOfBook()
    UIManager:flush()
    return inst, reader, enddoc
end

local passes = 0
local failures = 0
local function check(name, fn)
    local ok, err = pcall(fn)
    if ok and err == true then
        passes = passes + 1
        print("PASS " .. name)
    else
        failures = failures + 1
        print("FAIL " .. name .. " :: " .. tostring(err))
    end
end

local function expect(cond, msg)
    if not cond then error(msg, 2) end
    return true
end

check("AC1 finish screens swept, pane shown synchronously as zen_end_book", function()
    UIManager:reset()
    ReaderUIStub.opened = nil
    local inst = new_instance(bfile)
    local reader = { name = "readerui" }
    local enddoc = { name = "end_document" }
    local zen = { name = "zen_end_book" }
    ReaderUIStub.instance = reader
    UIManager:show(reader)
    UIManager:show(enddoc)
    UIManager:show(zen)
    inst:onEndOfBook()
    local dialog = inst.eoa_dialog
    expect(dialog ~= nil, "no eoa_dialog (synchronous show)")
    expect(UIManager:getTopmostVisibleWidget() == dialog, "dialog not topmost synchronously")
    expect(dialog.name == "zen_end_book", "dialog name is " .. tostring(dialog.name))
    UIManager:flush()
    expect(not contains_widget(enddoc), "end_document still on stack")
    expect(not contains_widget(zen), "zen_end_book still on stack")
    expect(contains_widget(dialog), "own dialog swept by second sweep")
    expect(inst.eoa_dialog.title ~= nil and inst.eoa_dialog.title:match("End of article") ~= nil, "dialog title mismatch")
    expect(find_button(inst.eoa_dialog, "Back to AlfaFeed") ~= nil, "missing Back to AlfaFeed button")
    expect(find_button(inst.eoa_dialog, "News list") == nil, "stale News list button present")
    expect(find_button(inst.eoa_dialog, "Previous article") ~= nil, "missing Previous article button")
    expect(find_button(inst.eoa_dialog, "Next article") ~= nil, "missing Next article button")
    expect(find_button(inst.eoa_dialog, "Close") ~= nil, "missing Close button")
    return true
end)

check("AC1b late-arriving finish screens swept, own dialog survives", function()
    UIManager:reset()
    ReaderUIStub.opened = nil
    local inst = new_instance(bfile)
    local reader = { name = "readerui" }
    ReaderUIStub.instance = reader
    UIManager:show(reader)
    inst:onEndOfBook()
    local late_zen = { name = "zen_end_book" }
    local late_doc = { name = "end_document" }
    UIManager:show(late_zen)
    UIManager:show(late_doc)
    UIManager:flush()
    expect(not contains_widget(late_zen), "late zen_end_book still on stack")
    expect(not contains_widget(late_doc), "late end_document still on stack")
    expect(inst.eoa_dialog ~= nil and contains_widget(inst.eoa_dialog), "own dialog gone")
    return true
end)

check("AC1c single article disables Previous and Next", function()
    local inst = setup_dialog(solofile)
    local prevb = find_button(inst.eoa_dialog, "Previous article")
    local nextb = find_button(inst.eoa_dialog, "Next article")
    expect(prevb ~= nil, "missing Previous article button")
    expect(nextb ~= nil, "missing Next article button")
    expect(prevb.enabled == false, "Previous not disabled for single article")
    expect(nextb.enabled == false, "Next not disabled for single article")
    return true
end)

check("AC2 Next article opens next", function()
    local inst, reader, enddoc = setup_dialog(bfile)
    local btn = find_button(inst.eoa_dialog, "Next article")
    expect(btn ~= nil, "missing Next article button")
    btn.callback()
    UIManager:flush()
    expect(ReaderUIStub.opened == cfile, "showReader opened " .. tostring(ReaderUIStub.opened))
    expect(not contains_widget(enddoc), "end_document still on stack")
    expect(not UIManager.exited, "app exited")
    return true
end)

check("AC2b Previous article opens previous and wraps", function()
    local inst, reader, enddoc = setup_dialog(bfile)
    local btn = find_button(inst.eoa_dialog, "Previous article")
    expect(btn ~= nil, "missing Previous article button")
    btn.callback()
    UIManager:flush()
    expect(ReaderUIStub.opened == afile, "showReader opened " .. tostring(ReaderUIStub.opened))
    local wrapped = inst:prevArticlePath(afile)
    expect(wrapped == cfile, "prev wrap gave " .. tostring(wrapped))
    return true
end)

check("perf43 lazy collect: no snippet or cover extraction at scan time", function()
    local inst = new_instance(bfile)
    local items = inst:collectArticles(tmpbase .. "/src/", "src")
    expect(#items == 3, "collect count " .. #items)
    for _, it in ipairs(items) do
        expect(it.snippet == nil, "snippet extracted at scan for " .. tostring(it.path))
        expect(it.image_path == nil, "cover extracted at scan for " .. tostring(it.path))
    end
    return true
end)

check("perf43 neighbors single call: both directions, wrap, solo", function()
    local inst = new_instance(bfile)
    local prv, nxt = inst:neighborArticlePaths(bfile)
    expect(prv == afile, "prev of b " .. tostring(prv))
    expect(nxt == cfile, "next of b " .. tostring(nxt))
    local prv_w, nxt_w = inst:neighborArticlePaths(afile)
    expect(prv_w == cfile, "prev wrap from a " .. tostring(prv_w))
    expect(nxt_w == bfile, "next of a " .. tostring(nxt_w))
    local prv_s, nxt_s = inst:neighborArticlePaths(solofile)
    expect(prv_s == nil and nxt_s == nil, "solo neighbors must be nil")
    return true
end)

check("perf43 search extracts snippet on demand only", function()
    local inst = new_instance(bfile)
    inst.news_dir = tmpbase .. "/lazyroot/"
    local captured = nil
    inst.makeScreen = function(_, _, items) captured = items end
    inst:showSearchResults("secretword", true)
    expect(captured ~= nil and #captured == 1, "search found " .. tostring(captured and #captured))
    expect(type(captured[1].snippet) == "string", "snippet not filled on demand")
    expect(captured[1].snippet:find("secretword", 1, true) ~= nil, "snippet missing matched text: " .. tostring(captured[1].snippet))
    return true
end)

check("AC2 Back to AlfaFeed lands on list, no exit", function()
    local inst, reader, enddoc = setup_dialog(bfile)
    local dialog = inst.eoa_dialog
    local btn = find_button(dialog, "Back to AlfaFeed")
    expect(btn ~= nil, "missing Back to AlfaFeed button")
    btn.callback()
    UIManager:flush()
    expect(not UIManager.exited, "app exited (empty stack)")
    expect(not contains_widget(dialog), "dialog still on stack")
    expect(inst.screen_widget ~= nil and contains_widget(inst.screen_widget), "list screen not on stack")
    expect(not contains_widget(reader), "reader still on stack")
    expect(not contains_widget(enddoc), "end_document still on stack")
    return true
end)

check("AC3 Close button lands on list, no exit", function()
    local inst, reader, enddoc = setup_dialog(bfile)
    local dialog = inst.eoa_dialog
    local btn = find_button(dialog, "Close")
    expect(btn ~= nil, "missing Close button")
    btn.callback()
    UIManager:flush()
    expect(not UIManager.exited, "app exited (empty stack)")
    expect(not contains_widget(dialog), "dialog still on stack")
    expect(inst.screen_widget ~= nil and contains_widget(inst.screen_widget), "list screen not on stack")
    expect(not contains_widget(reader), "reader still on stack")
    return true
end)

check("exit101 closeScreen with only AlfaFeed on stack shows FileManager, no exit", function()
    UIManager:reset()
    local FM = require("apps/filemanager/filemanager")
    local before = FM.shown_count or 0
    local inst = new_instance(bfile)
    local screen = { name = "AlfaFeedScreen" }
    inst.screen_widget = screen
    UIManager:show(screen)
    inst:closeScreen()
    expect(not UIManager.exited, "app exited (empty stack)")
    expect((FM.shown_count or 0) == before + 1, "FileManager not shown")
    expect(not contains_widget(screen), "screen still on stack")
    expect(inst.screen_widget == nil, "screen_widget not cleared")
    return true
end)

check("exit101 closeScreen with FileManager beneath does not force a new one", function()
    UIManager:reset()
    local FM = require("apps/filemanager/filemanager")
    local before = FM.shown_count or 0
    local inst = new_instance(bfile)
    local fm = { name = "FileManager" }
    local screen = { name = "AlfaFeedScreen" }
    inst.screen_widget = screen
    UIManager:show(fm)
    UIManager:show(screen)
    inst:closeScreen()
    expect(not UIManager.exited, "app exited")
    expect((FM.shown_count or 0) == before, "FileManager forced despite underlying window")
    expect(contains_widget(fm), "underlying FileManager gone")
    expect(not contains_widget(screen), "screen still on stack")
    return true
end)

check("nav73 home navbar declares home set with logo left and sync/search/settings/close right", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSources()
    local scr = inst.screen_widget
    expect(scr.nav_widgets ~= nil, "home navbar widgets not recorded")
    expect(scr.nav_widgets.left[1] ~= nil and scr.nav_widgets.left[1].onTap ~= nil, "home left is not the logo tap widget")
    expect(scr.nav_widgets.center ~= nil and #scr.nav_widgets.center == 3, "home center actions missing")
    expect(scr.nav_widgets.center_dots ~= nil and #scr.nav_widgets.center_dots == 2
        and scr.nav_widgets.center_dots[1].text == "·" and scr.nav_widgets.center_dots[2].text == "·",
        "home center dot separators missing")
    expect(scr.nav_widgets.center[1][1] ~= nil and scr.nav_widgets.center[1][1].file ~= nil and scr.nav_widgets.center[1][1].file:match("icons/refresh%.svg$"), "home center[1] not sync icon")
    expect(scr.nav_widgets.center[2].icon == "appbar.search", "home center[2] not search")
    expect(scr.nav_widgets.center[3].icon == "appbar.settings", "home center[3] not settings")
    expect(scr.nav_widgets.right[1].icon == "close", "home right[1] not close")
    expect(scr.nav_widgets.edge_w == 6, "home edge margin not reduced: " .. tostring(scr.nav_widgets.edge_w))
    expect(scr.close_button == scr.nav_widgets.right[1], "home close widget not captured")
    expect(scr.title == "", "home title label still present: " .. tostring(scr.title))
    local center_fired = {}
    scr.on_sync = function() center_fired.sync = true end
    scr.on_search = function() center_fired.search = true end
    scr.on_settings = function() center_fired.settings = true end
    scr.nav_widgets.center[1].onTap()
    scr.nav_widgets.center[2].callback()
    scr.nav_widgets.center[3].callback()
    expect(center_fired.sync and center_fired.search and center_fired.settings,
        "home center callbacks did not all fire")
    expect(scr.footer_widgets ~= nil and scr.footer_widgets.count ~= nil, "home footer count widget missing")
    expect(scr.footer_widgets.count.text == (#scr.items == 1 and "1 article" or (#scr.items .. " articles")),
        "home footer count mismatch: " .. tostring(scr.footer_widgets.count.text))
    expect(scr.footer_widgets.filter ~= nil and scr.footer_widgets.filter[1] ~= nil
        and scr.footer_widgets.filter[1].file ~= nil and scr.footer_widgets.filter[1].file:match("icons/funnel%.svg$"),
        "home footer funnel button missing")
    local filter_fired = false
    scr.on_filter = function() filter_fired = true end
    scr.footer_widgets.filter.onTap()
    expect(filter_fired, "home footer funnel did not fire on_filter")
    scr.nav_widgets.right[1].callback()
    UIManager:flush()
    expect(not UIManager.exited, "app exited on home close")
    expect(not contains_widget(scr), "home screen still on stack after close")
    return true
end)

check("relocated home footer controls identical in list view", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.view_mode = "list"
    inst:showSources()
    local scr = inst.screen_widget
    expect(scr.title == "", "list view home title label still present: " .. tostring(scr.title))
    expect(scr.footer_widgets ~= nil and scr.footer_widgets.count ~= nil
        and scr.footer_widgets.count.text == (#scr.items == 1 and "1 article" or (#scr.items .. " articles")), "list view footer count missing/mismatch")
    expect(scr.footer_widgets.filter ~= nil and scr.footer_widgets.filter[1] ~= nil
        and scr.footer_widgets.filter[1].file ~= nil and scr.footer_widgets.filter[1].file:match("icons/funnel%.svg$"),
        "list view footer funnel button missing")
    expect(scr.nav_widgets.center[2].icon == "appbar.search", "list view center[2] not search")
    expect(scr.nav_widgets.center_dots ~= nil and #scr.nav_widgets.center_dots == 2
        and scr.nav_widgets.center_dots[1].text == "·", "list view center dot separators missing")
    expect(scr.nav_widgets.edge_w == 6, "list view edge margin not reduced: " .. tostring(scr.nav_widgets.edge_w))
    expect(scr.nav_widgets.right[1].icon == "close", "list view navbar right[1] not close")
    return true
end)

check("footer count labelled articles singular and fallback", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:makeScreen("", { { title = "Only" } }, { footer_count = 1, footer_filter = true })
    expect(inst.screen_widget.footer_widgets.count.text == "1 article",
        "singular footer label mismatch: " .. tostring(inst.screen_widget.footer_widgets.count.text))
    inst:makeScreen("", { { title = "A" }, { title = "B" } }, { footer_filter = true })
    expect(inst.screen_widget.footer_widgets.count.text == "2 articles",
        "fallback footer label mismatch: " .. tostring(inst.screen_widget.footer_widgets.count.text))
    return true
end)

check("nav73 settings navbar is back/title/close and back recreates home list", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    inst.screen_widget.on_settings()
    local sw = inst.settings_widget
    expect(sw.nav_widgets ~= nil, "settings navbar widgets not recorded")
    expect(sw.nav_widgets.left[1].icon == "chevron.left", "settings left[1] not back chevron")
    expect(sw.nav_widgets.right[1].icon == "close", "settings right[1] not close")
    expect(sw.close_button == sw.nav_widgets.right[1], "settings close_button not the navbar close widget")
    expect(sw.nav_widgets.edge_w == 20, "settings edge margin changed: " .. tostring(sw.nav_widgets.edge_w))
    sw.nav_widgets.left[1].callback()
    UIManager:flush()
    expect(not contains_widget(sw), "settings still on stack after back")
    expect(inst.screen_widget ~= nil and contains_widget(inst.screen_widget), "home list not recreated after settings back")
    expect(#inst.nav_stack == 1, "nav depth changed after settings back, depth=" .. #inst.nav_stack)
    return true
end)

check("nav73 feeds navbar is back/title/Add/close and Add opens the chooser", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSources()
    inst.screen_widget.on_settings()
    local entry
    for _, item in ipairs(inst.settings_widget.items) do
        if item.title == "Feeds" then entry = item end
    end
    expect(entry ~= nil, "manage feeds settings entry missing")
    entry.callback()
    local scr = inst.screen_widget
    expect(scr.nav_widgets ~= nil, "feeds navbar widgets not recorded")
    expect(scr.nav_widgets.left[1].icon == "chevron.left", "feeds left[1] not back chevron")
    expect(scr.nav_widgets.right[1].icon == "plus", "feeds right[1] not plus add button")
    expect(scr.nav_widgets.right[2].icon == "close", "feeds right[2] not close")
    scr.nav_widgets.right[1].callback()
    UIManager:flush()
    local chooser = UIManager:getTopmostVisibleWidget()
    expect(chooser ~= nil and chooser._alfafeed_chooser_dialog == true, "add chooser not on top after Add tap")
    local url_row = chooser and find_row(chooser, "Feed URL")
    expect(url_row ~= nil, "chooser Feed URL option missing")
    url_row.onTap()
    UIManager:flush()
    local top = UIManager:getTopmostVisibleWidget()
    expect(top ~= nil and top.title == "Add feed", "add source form not on top after Feed URL tap")
    return true
end)

check("nav73 feeds back returns to settings screen", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSources()
    inst.screen_widget.on_settings()
    local entry
    for _, item in ipairs(inst.settings_widget.items) do
        if item.title == "Feeds" then entry = item end
    end
    expect(entry ~= nil, "manage feeds settings entry missing")
    entry.callback()
    local scr = inst.screen_widget
    expect(scr.nav_widgets ~= nil, "feeds navbar widgets not recorded")
    scr.nav_widgets.left[1].callback()
    UIManager:flush()
    expect(not contains_widget(scr), "feeds list still on stack after back")
    expect(inst.settings_widget ~= nil and contains_widget(inst.settings_widget), "settings not shown after feeds back")
    return true
end)

check("feed5 new source probes title into name and advanced toggles persist on save", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    sync.probe_feed = function() return { title = "Probed Feed", icon_url = "https://x/logo.png" } end
    sync.download_icon = function() return "iconfile.png" end
    inst:openSourceEditor(sync, nil)
    local form = inst.screen_widget
    expect(form ~= nil and form.title == "Add feed", "add form not shown")
    form.on_edit_url()
    UIManager:flush()
    local url_dialog = UIManager:getTopmostVisibleWidget()
    expect(url_dialog ~= nil and url_dialog.title == "Feed URL", "url edit dialog not shown")
    url_dialog.input = "https://x/probed"
    find_button(url_dialog, "Save").callback()
    UIManager:flush()
    expect(form.url_text == "https://x/probed", "url value not updated from dialog")
    form.on_advanced()
    UIManager:flush()
    local top = UIManager:getTopmostVisibleWidget()
    local show_author = find_button(top, "✓ Show author")
    expect(show_author ~= nil, "show author toggle missing or not on")
    show_author.callback()
    UIManager:flush()
    top = UIManager:getTopmostVisibleWidget()
    expect(find_button(top, "Show author") ~= nil, "show author toggle not off after tap")
    find_button(top, "Back").callback()
    UIManager:flush()
    expect(UIManager:getTopmostVisibleWidget() == form, "form not back on top after advanced")
    UIManager:flush()
    local stored = sync.source_overrides["https://x/probed"]
    expect(stored ~= nil, "probed source not stored")
    expect(stored.name == "Probed Feed", "stored name not probed title")
    expect(stored.show_author == false, "advanced toggle not persisted")
    expect(stored.icon == "iconfile.png", "downloaded icon not recorded")
    return true
end)

check("feed5 edit flow saves category into the category map", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    local source = sync.sources[1]
    expect(source ~= nil and source.name == "HN", "HN source missing")
    inst:openSourceEditor(sync, source)
    local top = UIManager:getTopmostVisibleWidget()
    expect(top ~= nil and top.title == "Edit feed", "edit form not on top")
    local form = inst.screen_widget
    form.on_edit_category()
    UIManager:flush()
    local category_dialog = UIManager:getTopmostVisibleWidget()
    expect(category_dialog ~= nil and category_dialog.title == "Category", "category edit dialog not shown")
    category_dialog.input = "Tech"
    find_button(category_dialog, "Save").callback()
    UIManager:flush()
    expect(form.category_text == "Tech", "category value not updated from dialog")
    UIManager:flush()
    expect(inst.category_map.by_source["HN"] == "Tech", "category not saved into map, got " .. tostring(inst.category_map.by_source["HN"]))
    local LuaSettings = require("luasettings")
    local stored = LuaSettings._store[tmpbase .. "/settings/alfafeed_categories.lua"]
    expect(stored ~= nil and stored.by_source ~= nil and stored.by_source["HN"] == "Tech", "category not persisted via LuaSettings")
    return true
end)

check("feed5 feeds list meta marks broken sources", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    local url = sync.sources[1].opml_url or sync.sources[1].url
    local rec = sync.source_overrides[url] or {}
    rec.empty_streak = 3
    rec.report_broken = true
    sync.source_overrides[url] = rec
    sync:save_source_overrides()
    inst:showFeedManager()
    local hn_meta = nil
    for _, item in ipairs(inst.screen_widget.items or {}) do
        if item.title == "HN" then hn_meta = item.meta end
    end
    expect(hn_meta ~= nil and hn_meta:find("broken", 1, true) ~= nil, "HN meta missing broken flag: " .. tostring(hn_meta))
    return true
end)

check("feeds close button returns home instead of closing plugin", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local home_called, closed = false, false
    inst.showAllArticles = function() home_called = true end
    inst.closeScreen = function() closed = true end
    inst:showFeedManager()
    local scr = inst.screen_widget
    expect(scr.close_button ~= nil, "feeds screen close button missing")
    home_called, closed = false, false
    scr.close_button.callback()
    expect(home_called, "feeds close did not return home")
    expect(not closed, "feeds close closed the plugin")
    return true
end)

check("editor X button returns home while back returns to feeds list", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    local home_called, manager_called = false, false
    inst.showAllArticles = function() home_called = true end
    inst.showFeedManager = function() manager_called = true end
    inst:openSourceEditor(sync_plugin, sync_plugin.sources[1])
    local form = inst.screen_widget
    expect(form ~= nil and form.title == "Edit feed", "edit form not shown")
    form.on_close()
    expect(home_called, "editor X did not return home")
    expect(not manager_called, "editor X returned to feeds list")
    home_called, manager_called = false, false
    form.on_back()
    expect(manager_called, "editor back did not return to feeds list")
    expect(not home_called, "editor back returned home")
    return true
end)

check("advanced articles per sync persists per source and leaves opml untouched", function()
    UIManager:reset()
    write_test_opml()
    local opml_path = tmpbase .. "/alfafeed/feeds.opml"
    local fh = io.open(opml_path, "r")
    local opml_before = fh:read("*a")
    fh:close()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    local source = sync.sources[1]
    expect(source ~= nil and source.name == "HN", "HN source missing")
    inst:openSourceEditor(sync, source)
    local form = inst.screen_widget
    form.on_advanced()
    UIManager:flush()
    local top = UIManager:getTopmostVisibleWidget()
    find_button(top, "More…").callback()
    UIManager:flush()
    top = UIManager:getTopmostVisibleWidget()
    local cap_button = find_button(top, "Articles per sync: 20")
    expect(cap_button ~= nil, "articles per sync row missing in advanced")
    cap_button.callback()
    UIManager:flush()
    local stored = sync.source_overrides["https://x/feed"]
    expect(stored ~= nil and stored.max_per_feed == 50, "articles per sync not persisted: " .. tostring(stored and stored.max_per_feed))
    fh = io.open(opml_path, "r")
    local opml_after = fh:read("*a")
    fh:close()
    expect(opml_after == opml_before, "feeds.opml changed by editor save")
    return true
end)

check("feed5 display flags hide title in rows", function()
    UIManager:reset()
    os.execute("mkdir -p " .. tmpbase .. "/alfafeed")
    local fh = io.open(tmpbase .. "/alfafeed/feeds.opml", "w")
    fh:write('<opml><body><outline text="src" xmlUrl="https://x/feed"/></body></opml>')
    fh:close()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    local url = sync.sources[1].opml_url or sync.sources[1].url
    local rec = sync.source_overrides[url] or {}
    rec.name = "src"
    rec.show_title = false
    rec.show_description = false
    rec.show_image = false
    sync.source_overrides[url] = rec
    sync:save_source_overrides()
    inst._display_sync_plugin = nil
    local fl = inst:sourceDisplayFlags("src")
    expect(fl.show_title == false, "helper flags show_title=" .. tostring(fl.show_title) .. " name=" .. tostring(fl.name))
    local items = inst:collectArticles(tmpbase .. "/src/", "src")
    expect(#items == 3, "collect count " .. #items)
    for _, it in ipairs(items) do
        expect(it.hide_title == true, "hide_title flag missing for " .. tostring(it.path))
        expect(it.hide_snippet == true, "hide_snippet flag missing for " .. tostring(it.path))
        expect(it.hide_image == true, "hide_image flag missing for " .. tostring(it.path))
    end
    inst:makeScreen("T", items)
    local texts = {}
    local seen = {}
    local function walk(w)
        if type(w) ~= "table" or seen[w] then return end
        seen[w] = true
        if type(w.text) == "string" then table.insert(texts, w.text) end
        for _, child in pairs(w) do
            if type(child) == "table" then walk(child) end
        end
    end
    walk(inst.screen_widget)
    for _, t in ipairs(texts) do
        expect(t ~= "a" and t ~= "b" and t ~= "c", "hidden title still rendered: " .. t)
    end
    sync.source_overrides[url] = nil
    sync:save_source_overrides()
    write_test_opml()
    return true
end)

check("form field row opens InputDialog and save updates value", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    sync.probe_feed = function() return { title = "Probed Feed", icon_url = "https://x/logo.png" } end
    sync.download_icon = function() return "iconfile.png" end
    inst:openSourceEditor(sync, nil)
    local form = inst.screen_widget
    expect(form ~= nil and form.title == "Add feed", "add form not shown")
    expect(form.url_row ~= nil and form._scroll_container == nil, "field rows or scroll container state wrong")
    form.on_edit_url()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil and dialog.title == "Feed URL", "url dialog not on top")
    expect(dialog.input == "", "url dialog initial input not empty")
    dialog.input = "https://x/typed"
    find_button(dialog, "Save").callback()
    UIManager:flush()
    expect(form.url_text == "https://x/typed", "url value not updated after dialog save")
    expect(UIManager:getTopmostVisibleWidget() == form, "form not back on top after dialog save")
    return true
end)

check("form toggle flips in place without rebuild and persists", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    sync.probe_feed = function() return { title = "Probed Feed", icon_url = "https://x/logo.png" } end
    sync.download_icon = function() return "iconfile.png" end
    inst:openSourceEditor(sync, nil)
    local form = inst.screen_widget
    expect(form ~= nil and form.title == "Add feed", "add form not shown")
    form.on_edit_url()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    dialog.input = "https://x/typed-toggle"
    find_button(dialog, "Save").callback()
    UIManager:flush()
    local switch_before = form.enabled_switch
    local row_before = form.url_row
    local initial_enabled = switch_before.checked
    form.on_toggle_enabled()
    UIManager:flush()
    expect(form.enabled_switch == switch_before, "enabled switch rebuilt on toggle")
    expect(form.url_row == row_before, "form rebuilt on toggle")
    expect(form.enabled_switch.checked ~= initial_enabled, "enabled switch did not flip in place")
    local stored = sync.source_overrides["https://x/typed-toggle"]
    expect(stored ~= nil, "source not stored after save")
    expect(stored.enabled == (not initial_enabled), "toggled enabled state not persisted")
    UIManager._dirty_widget = nil
    form.on_toggle_fetch_images()
    expect(UIManager._dirty_widget == form, "fetch toggle does not dirty top-level form")
    UIManager._dirty_widget = nil
    form.on_toggle_enabled()
    expect(UIManager._dirty_widget == form, "enabled toggle does not dirty top-level form")
    return true
end)

check("filters screen entries open sub-screens, feed selection applies", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    inst._display_sync_plugin = sync
    inst.saveSettings = function() end
    inst.refresh = function() end
    inst.listSources = function()
        local sources = {}
        for i = 1, 12 do
            table.insert(sources, { name = "src" .. i })
        end
        return sources
    end
    local function find_titled(root, label)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if node.title == label and type(node.onTap) == "function" then
                return node
            end
            for _, child in pairs(node) do
                if type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local function tap_back_chevron(screen)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if node.icon == "chevron.left" and type(node.callback) == "function" then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        local chevron = walk(screen)
        expect(chevron ~= nil, "back chevron not found")
        chevron.callback()
    end
    local function tap_row(row)
        local ok, err = pcall(function()
            if row.on_tap then
                row.on_tap()
            else
                row.onTap(row, nil, { pos = row.dimen })
            end
        end)
        if not ok then
            error("tap failed title=" .. tostring(row.title) .. " dimen=" .. tostring(row.dimen ~= nil)
                .. " err=" .. tostring(err))
        end
    end
    inst:showAllArticles()
    inst:openViewFilterDialog()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil, "filters screen not shown")
    expect(inst.screen_widget == nil, "list screen still open under filters screen")
    expect(inst.filters_widget == dialog, "filters screen widget not recorded")
    expect(find_titled(dialog, "View") ~= nil, "view entry missing")
    expect(find_titled(dialog, "Order by") ~= nil, "order by entry missing")
    expect(find_titled(dialog, "Feed filtering") ~= nil, "feed filtering entry missing")
    expect(find_titled(dialog, "src1") == nil, "feed rows visible on main filters screen")
    tap_row(find_titled(dialog, "View"))
    UIManager:flush()
    local view_screen = inst._option_screen
    expect(view_screen ~= nil and UIManager:getTopmostVisibleWidget() == view_screen, "view sub-screen not shown")
    expect(inst.filters_widget == dialog, "main filters lost under view sub-screen")
    local list_row = find_titled(view_screen, "List")
    local blog_row = find_titled(view_screen, "Blog cards")
    expect(list_row ~= nil and blog_row ~= nil, "view options missing in sub-screen")
    expect(list_row.right_icon == "check", "list not checked in view sub-screen")
    expect(blog_row.right_icon == false, "blog cards wrongly checked in view sub-screen")
    tap_row(blog_row)
    UIManager:flush()
    expect(inst.view_mode == "blog", "view mode not changed by blog tap")
    expect(inst._option_screen ~= nil, "view sub-screen closed on option tap")
    expect(find_titled(inst._option_screen, "Blog cards").right_icon == "check",
        "blog cards not checked after tap")
    tap_back_chevron(inst._option_screen)
    UIManager:flush()
    expect(inst._option_screen == nil and inst.filters_widget == dialog, "not back at filters main after view back")
    local dialog_count = 0
    local function stack_has_text(node, seen2)
        if type(node) ~= "table" or seen2[node] then
            return false
        end
        seen2[node] = true
        if node.text == "View & filters" then
            return true
        end
        for _, child in pairs(node) do
            if type(child) == "table" and stack_has_text(child, seen2) then
                return true
            end
        end
        return false
    end
    for _, entry in ipairs(UIManager._window_stack) do
        local widget = entry.widget or entry
        if stack_has_text(widget, {}) then
            dialog_count = dialog_count + 1
        end
    end
    expect(dialog_count == 1, "filters screen duplicated on stack")
    inst:openViewFilterDialog()
    UIManager:flush()
    expect(UIManager:getTopmostVisibleWidget() == inst.filters_widget, "filters screen duplicated on re-entry")
    local inst2 = new_instance(bfile)
    inst2.listSources = inst.listSources
    inst2:openViewFilterDialog()
    UIManager:flush()
    expect(UIManager:getTopmostVisibleWidget() == inst.filters_widget,
        "filters screen duplicated from second instance")
    tap_row(find_titled(inst.filters_widget, "Feed filtering"))
    UIManager:flush()
    local feed_screen = inst._option_screen
    expect(feed_screen ~= nil and UIManager:getTopmostVisibleWidget() == feed_screen, "feed sub-screen not shown")
    expect(find_titled(feed_screen, "src1") ~= nil, "first feed row missing in sub-screen")
    expect(find_titled(feed_screen, "src12") ~= nil, "last feed row missing in sub-screen")
    local all_row = find_titled(feed_screen, "All feeds")
    expect(all_row ~= nil and all_row.right_icon == "check", "all feeds not checked by default")
    tap_row(find_titled(feed_screen, "src1"))
    UIManager:flush()
    expect(inst.active_filter ~= nil and inst.active_filter.kind == "source" and inst.active_filter.value == "src1", "source filter not applied")
    expect(inst._option_screen ~= nil, "feed sub-screen closed on option tap")
    tap_back_chevron(inst._option_screen)
    UIManager:flush()
    expect(inst._option_screen == nil and inst.filters_widget == dialog, "not back at filters main after feed back")
    tap_row(find_titled(inst.filters_widget, "Feed filtering"))
    UIManager:flush()
    local feed_screen2 = inst._option_screen
    expect(find_titled(feed_screen2, "src1").right_icon == "check", "active feed not checked on reopen")
    tap_row(find_titled(feed_screen2, "All feeds"))
    UIManager:flush()
    expect(inst.active_filter == nil, "all feeds did not clear filter")
    expect(inst._option_screen ~= nil, "feed sub-screen closed on all feeds tap")
    tap_back_chevron(inst._option_screen)
    UIManager:flush()
    expect(inst._option_screen == nil and inst.filters_widget == dialog, "not back at filters main after all feeds back")
    return true
end)

check("rename menu entry and fullname are AlfaFeed, entry opens list", function()
    UIManager:reset()
    ReaderUIStub.opened = nil
    local inst = new_instance(bfile)
    local reader = { name = "readerui" }
    ReaderUIStub.instance = reader
    UIManager:show(reader)
    local items = {}
    inst:addToMainMenu(items)
    expect(items.alfafeed ~= nil, "no alfafeed menu entry")
    expect(items.alfafeed.text == "AlfaFeed", "menu text is " .. tostring(items.alfafeed.text))
    local meta = dofile(script_dir .. "/../_meta.lua")
    expect(meta.fullname == "AlfaFeed", "fullname is " .. tostring(meta.fullname))
    items.alfafeed.callback()
    UIManager:flush()
    expect(inst.screen_widget ~= nil and contains_widget(inst.screen_widget), "entry did not open list")
    return true
end)

check("regression non-news epub untouched", function()
    UIManager:reset()
    local inst = new_instance("/tmp/other/book.epub")
    local reader = { name = "readerui" }
    ReaderUIStub.instance = reader
    UIManager:show(reader)
    local ret = inst:onEndOfBook()
    UIManager:flush()
    expect(ret == nil, "expected nil return, got " .. tostring(ret))
    expect(inst.eoa_dialog == nil, "dialog shown for non-news file")
    expect(contains_widget(reader), "stack changed")
    return true
end)

check("settings file defaults to alfafeed.lua and fresh init uses defaults", function()
    expect(AlfaFeed.settings_file:sub(-("/alfafeed.lua"):len()) == "/alfafeed.lua", "settings_file is " .. tostring(AlfaFeed.settings_file))
    local LS = require("luasettings")
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.ui = { menu = { registerToMainMenu = function() end } }
    inst:init()
    expect(inst.view_mode == "blog", "view_mode is " .. tostring(inst.view_mode))
    expect(inst.news_dir == tmpbase .. "/alfafeed_downloads/", "news_dir is " .. tostring(inst.news_dir))
    expect(LS._store[tmpbase .. "/settings/alfafeed.lua"] ~= nil, "alfafeed settings store missing")
    return true
end)

check("alfafeed categories file is read", function()
    os.execute("mkdir -p " .. tmpbase .. "/settings")
    local fh = assert(io.open(tmpbase .. "/settings/alfafeed_categories.lua", "w"))
    fh:write('return { by_source = { SrcA = "Tech" }, categories = { "Tech" } }')
    fh:close()
    local inst = new_instance(bfile)
    inst:loadCategoryMap()
    expect(inst:categoryForSource("SrcA") == "Tech", "category is " .. tostring(inst:categoryForSource("SrcA")))
    return true
end)

check("back chevron wiring removed", function()
    expect(AlfaFeed.goBack == nil, "goBack still exists")
    return true
end)

check("gear opens dedicated settings widget listing six entries", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    expect(inst.screen_widget ~= nil and inst.screen_widget.on_settings ~= nil, "settings wiring missing")
    inst.screen_widget.on_settings()
    expect(inst.settings_widget ~= nil, "settings widget missing")
    expect(inst.settings_widget.covers_fullscreen == true, "settings widget must declare covers_fullscreen")
    expect(contains_widget(inst.settings_widget), "settings widget not on stack")
    expect(inst.screen_widget == nil, "list screen still open beneath settings")
    expect(#inst.nav_stack == 1, "nav depth changed, depth=" .. #inst.nav_stack)
    local items = inst.settings_widget.items
    expect(items ~= nil and #items == 6, "entries=" .. tostring(items and #items))
    expect(items[1].title == "Article expiration", "first entry " .. tostring(items[1].title))
    expect(items[2].title == "Feeds", "feeds entry " .. tostring(items[2].title))
    expect(items[3].title == "Servers", "servers entry " .. tostring(items[3].title))
    expect(items[4].title == "Fetch-time tag/category filtering", "fetch-time entry " .. tostring(items[4].title))
    expect(items[5].title == "Storage", "storage entry " .. tostring(items[5].title))
    expect(items[6].title == "Credits & sponsorship", "last entry " .. tostring(items[6].title))
    return true
end)

check("settings entry tap shows placeholder message", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSettings()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local found = false
    for _, e in ipairs(UIManager._window_stack) do
        if e.widget.text and e.widget.text:find("coming soon", 1, true) then found = true end
    end
    expect(found, "placeholder message not shown")
    return true
end)

check("storage row opens storage screen with usage and clean cache options", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSettings()
    inst.settings_widget.items[5].callback()
    UIManager:flush()
    expect(inst.settings_widget.items ~= nil and #inst.settings_widget.items == 2, "storage items=" .. tostring(inst.settings_widget.items and #inst.settings_widget.items))
    expect(inst.settings_widget.items[1].title == "Feeds usage", "usage row " .. tostring(inst.settings_widget.items[1].title))
    expect(inst.settings_widget.items[1].icon == "storage", "usage row icon " .. tostring(inst.settings_widget.items[1].icon))
    expect(inst.settings_widget.items[2].icon == "clean-cache", "clean row icon " .. tostring(inst.settings_widget.items[2].icon))
    expect(inst.settings_widget.items[2].title == "Clean cache", "clean row " .. tostring(inst.settings_widget.items[2].title))
    return true
end)

check("clean cache confirm wipes files and cache, nothing removed before confirm", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.news_dir = tmpbase .. "/alfafeed_downloads/"
    local seed = inst:loadSyncPlugin()
    expect(seed ~= nil, "sync plugin unavailable")
    os.execute("mkdir -p " .. tmpbase .. "/alfafeed_downloads/FeedA")
    local fh = assert(io.open(tmpbase .. "/alfafeed_downloads/FeedA/One.epub", "w"))
    fh:write("epub")
    fh:close()
    seed.cache = { { title = "One", url = "https://x/1", source = "FeedA" } }
    seed.cache_keys = { ["https://x/1"] = true }
    seed.offline_queue = { { title = "Queued" } }
    seed:save_cache()
    local function file_gone(path)
        local h = io.open(path, "r")
        if h then h:close() return false end
        return true
    end
    local function find_dialog()
        local found_dialog = nil
        for _, e in ipairs(UIManager._window_stack) do
            if e.widget.buttons then
                local seen = {}
                local function walk(node)
                    if type(node) ~= "table" or seen[node] then return end
                    seen[node] = true
                    if node.text == "Clean cache?" then found_dialog = e.widget end
                    for _, child in pairs(node) do
                        if type(child) == "table" then walk(child) end
                    end
                end
                walk(e.widget)
            end
        end
        return found_dialog
    end
    inst:showSettings()
    inst.settings_widget.items[5].callback()
    UIManager:flush()
    inst.settings_widget.items[2].callback()
    UIManager:flush()
    expect(not file_gone(tmpbase .. "/alfafeed_downloads/FeedA/One.epub"), "file removed before confirm")
    local dialog = find_dialog()
    expect(dialog ~= nil, "confirm dialog not shown")
    expect(dialog.title == nil, "clean cache title should be a custom bold widget, not ButtonDialog title")
    expect(dialog.icon == nil, "dialog carries an icon")
    dialog.buttons[1][1].callback()
    UIManager:flush()
    expect(not file_gone(tmpbase .. "/alfafeed_downloads/FeedA/One.epub"), "file removed by cancel")
    inst.settings_widget.items[2].callback()
    UIManager:flush()
    dialog = find_dialog()
    expect(dialog ~= nil, "confirm dialog not reshown")
    dialog.buttons[1][2].callback()
    UIManager:flush()
    expect(file_gone(tmpbase .. "/alfafeed_downloads/FeedA/One.epub"), "epub still on disk after clean")
    local found = false
    for _, e in ipairs(UIManager._window_stack) do
        if e.widget.text and e.widget.text:find("1 cached articles, 1 queued and 1 files deleted", 1, true) then found = true end
    end
    expect(found, "result message with counts not shown")
    local reloaded = inst:loadSyncPlugin()
    expect(#reloaded.cache == 0 and #reloaded.offline_queue == 0, "persisted cache not empty after clean")
    return true
end)

check("closing settings leaves previous screen and nav stack intact", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    inst.screen_widget.on_settings()
    inst.settings_widget.close_button.callback()
    UIManager:flush()
    expect(not contains_widget(inst.settings_widget), "settings still on stack after close tap")
    expect(contains_widget(inst.screen_widget), "previous screen gone after settings close")
    expect(#inst.nav_stack == 1, "nav depth changed on close, depth=" .. #inst.nav_stack)
    UIManager:close(inst.screen_widget)
    expect(#inst.nav_stack == 1, "programmatic close hook popped nav stack")
    return true
end)

check("Show dispatched after widget inserted on stack", function()
    UIManager:reset()
    local seen_on_stack = false
    local decoy = { onShow = function(self) seen_on_stack = contains_widget(self) end }
    UIManager:show(decoy)
    expect(seen_on_stack, "onShow ran before insertion or not at all")
    return true
end)

check("close dispatches FlushSettings then CloseWidget before removal", function()
    UIManager:reset()
    local order = {}
    local seen_on_stack = false
    local decoy = {
        onFlushSettings = function() table.insert(order, "flush") end,
        onCloseWidget = function(self)
            table.insert(order, "closewidget")
            seen_on_stack = contains_widget(self)
        end,
    }
    UIManager:show(decoy)
    UIManager:close(decoy)
    expect(order[1] == "flush" and order[2] == "closewidget", "dispatch order wrong: " .. table.concat(order, ","))
    expect(seen_on_stack, "CloseWidget ran after stack removal")
    expect(not contains_widget(decoy), "widget still on stack after close")
    return true
end)

check("#66 shape detection: nav side effect in onCloseWidget corrupts landing", function()
    UIManager:reset()
    local parent = {}
    local shaped = { onCloseWidget = function() UIManager:close(parent) end }
    UIManager:show(parent)
    UIManager:show(shaped)
    UIManager:close(shaped)
    local landed_ok = contains_widget(parent) and not contains_widget(shaped)
    expect(not landed_ok, "#66 regression shape passed the landing assertion undetected")
    return true
end)

check("device Back Close key reaches onClose handler of widget with binding", function()
    UIManager:reset()
    local decoy = { key_events = { Close = { { "Back" } } } }
    local handled = false
    decoy.onClose = function(self)
        handled = true
        UIManager:close(self)
    end
    UIManager:show(decoy)
    press_close_key()
    expect(handled, "onClose handler not reached via Close key")
    expect(not contains_widget(decoy), "widget still on stack after Back close")
    return true
end)

check("device Back on settings screen is unhandled (no onClose handler defined)", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    inst.screen_widget.on_settings()
    local result = press_close_key()
    expect(result == nil, "unexpected Back handling appeared on settings screen")
    return true
end)

check("opening settings closes the list screen beneath it", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    local list_widget = inst.screen_widget
    inst.screen_widget.on_settings()
    expect(contains_widget(inst.settings_widget), "settings widget not on stack")
    expect(not contains_widget(list_widget), "list screen still on stack beneath settings")
    return true
end)

check("no periodic repaint scheduled after opening settings", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    inst.screen_widget.on_settings()
    local steps = 0
    while #UIManager._queue > 0 and steps < 20 do
        UIManager:step()
        steps = steps + 1
    end
    expect(#UIManager._queue == 0, "scheduled tasks never drain after opening settings (periodic repaint loop)")
    return true
end)

check("closing settings reopens a fresh list screen", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst:showSources()
    local list_widget = inst.screen_widget
    inst.screen_widget.on_settings()
    inst.settings_widget.close_button.callback()
    UIManager:flush()
    expect(not contains_widget(inst.settings_widget), "settings still on stack after close tap")
    expect(inst.screen_widget ~= nil and inst.screen_widget ~= list_widget, "list screen not recreated after settings close")
    expect(contains_widget(inst.screen_widget), "recreated list screen not on stack")
    expect(#inst.nav_stack == 1, "nav depth changed on close, depth=" .. #inst.nav_stack)
    return true
end)

check("manage feeds entry opens feeds list with settings closed", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSources()
    inst.screen_widget.on_settings()
    local entry
    for _, item in ipairs(inst.settings_widget.items) do
        if item.title == "Feeds" then entry = item end
    end
    expect(entry ~= nil, "manage feeds settings entry missing")
    entry.callback()
    expect(inst.settings_widget == nil, "settings widget still open beneath feeds list")
    expect(inst.screen_widget ~= nil and contains_widget(inst.screen_widget), "feeds list not on stack")
    local hn_item
    for _, item in ipairs(inst.screen_widget.items or {}) do
        if item.title == "HN" then hn_item = item end
    end
    expect(hn_item ~= nil, "feeds list does not show HN source")
    expect(hn_item.badge_icon == "appbar.filebrowser", "opml badge missing on HN source")
    return true
end)

check("feed editor flow persists Fetch Images off", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSources()
    inst.screen_widget.on_settings()
    local entry
    for _, item in ipairs(inst.settings_widget.items) do
        if item.title == "Feeds" then entry = item end
    end
    expect(entry ~= nil, "manage feeds settings entry missing")
    entry.callback()
    local hn_item
    for _, item in ipairs(inst.screen_widget.items) do
        if item.title == "HN" then hn_item = item end
    end
    expect(hn_item ~= nil, "HN item missing in feeds list")
    hn_item.callback()
    local top = UIManager:getTopmostVisibleWidget()
    expect(top ~= nil and top.title == "Edit feed", "edit form not on top after tap")
    local form = inst.screen_widget
    expect(form.fetch_images == true, "fetch images initially on")
    form.on_toggle_fetch_images()
    UIManager:flush()
    expect(form.fetch_switch.checked == false, "fetch images toggle did not turn off")
    form.on_back()
    UIManager:flush()
    local refreshed_hn
    for _, item in ipairs(inst.screen_widget.items or {}) do
        if item.title == "HN" then refreshed_hn = item end
    end
    expect(refreshed_hn ~= nil and refreshed_hn.meta:find("images off", 1, true) ~= nil, "refreshed feeds list does not show images off")
    local fresh = inst:loadSyncPlugin()
    expect(fresh ~= nil and fresh.sources[1].fetch_images == false, "fetch_images off not persisted for fresh sync instance")
    expect(fresh.sources[1].enabled == true, "enabled state changed unexpectedly")
    return true
end)

check("add source action in feeds list creates a persisted source", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSources()
    inst.screen_widget.on_settings()
    for _, item in ipairs(inst.settings_widget.items) do
        expect(item.title ~= "Add source", "standalone Add source entry still in settings")
    end
    local entry
    for _, item in ipairs(inst.settings_widget.items) do
        if item.title == "Feeds" then entry = item end
    end
    expect(entry ~= nil, "manage feeds settings entry missing")
    entry.callback()
    expect(inst.screen_widget.items[1].title == "HN", "first feeds list item is not the first source")
    inst.screen_widget.nav_widgets.right[1].callback()
    UIManager:flush()
    local chooser = UIManager:getTopmostVisibleWidget()
    local url_row = chooser and find_row(chooser, "Feed URL")
    expect(url_row ~= nil, "chooser Feed URL option missing")
    url_row.onTap()
    UIManager:flush()
    local form = inst.screen_widget
    expect(form ~= nil and form.title == "Add feed", "add form not on top after Add source tap")
    form.on_edit_url()
    UIManager:flush()
    local baeldung_dialog = UIManager:getTopmostVisibleWidget()
    expect(baeldung_dialog ~= nil and baeldung_dialog.title == "Feed URL", "url edit dialog not shown")
    baeldung_dialog.input = "https://www.baeldung.com/feed"
    find_button(baeldung_dialog, "Save").callback()
    UIManager:flush()
    expect(form.url_text == "https://www.baeldung.com/feed", "url value not updated from dialog")
    form.on_back()
    UIManager:flush()
    local host_item
    for _, item in ipairs(inst.screen_widget.items or {}) do
        if item.title == "baeldung.com" then host_item = item end
    end
    expect(host_item ~= nil and host_item.meta:find("images on", 1, true) ~= nil, "added source not in refreshed feeds list with images on")
    local fresh = inst:loadSyncPlugin()
    expect(fresh ~= nil, "fresh sync instance unavailable")
    local added
    for _, source in ipairs(fresh.sources) do
        if source.name == "baeldung.com" then added = source end
    end
    expect(added ~= nil and added.url == "https://www.baeldung.com/feed" and added.fetch_images == true and added.enabled == true, "added source not persisted for fresh sync instance")
    return true
end)

check("added source loads without feeds.opml present", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    os.remove(tmpbase .. "/alfafeed/feeds.opml")
    local fresh = inst:loadSyncPlugin()
    expect(fresh ~= nil, "fresh sync instance unavailable")
    local added
    for _, source in ipairs(fresh.sources) do
        if source.name == "baeldung.com" then added = source end
    end
    expect(added ~= nil and added.url == "https://www.baeldung.com/feed", "added source missing when feeds.opml absent")
    return true
end)

check("zen plugin tab contract: launch method and menu entry qualify", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local zen_launch_methods = { "onShow", "show", "open", "launch", "onOpen" }
    local launch_method
    for _, method in ipairs(zen_launch_methods) do
        if type(inst[method]) == "function" and not launch_method then
            launch_method = method
        end
    end
    expect(launch_method == "open", "no Zen launch method on AlfaFeed instance, got " .. tostring(launch_method))
    local probe = {}
    inst:addToMainMenu(probe)
    local entry = probe.alfafeed
    expect(entry ~= nil, "main menu probe has no alfafeed entry")
    expect(entry.text == "AlfaFeed", "menu entry text is not AlfaFeed")
    expect(type(entry.callback) == "function", "menu entry callback missing")
    local meta = dofile(script_dir .. "/../_meta.lua")
    expect(meta.name == "alfafeed", "_meta name is not alfafeed")
    return true
end)

check("zen plugin tab launch opens list and leave returns without exit", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local filemanager_stub = { title = "FileManager" }
    UIManager:show(filemanager_stub)
    local launch_ok = pcall(function() inst:open() end)
    expect(launch_ok, "simulated Zen launch threw")
    local top = UIManager:getTopmostVisibleWidget()
    expect(top == inst.screen_widget, "AlfaFeed list screen not on top after launch")
    expect(inst.screen_widget ~= nil and inst.screen_widget.items ~= nil, "list screen has no items")
    inst.screen_widget.on_close()
    UIManager:flush()
    expect(UIManager:getTopmostVisibleWidget() == filemanager_stub, "leave did not return to previous screen")
    expect(UIManager.exited == false, "KOReader exited on leave")
    return true
end)

check("empty list view builds footer and No items state", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.view_mode = "list"
    inst:makeScreen("Empty", {})
    local screen = inst.screen_widget
    expect(screen ~= nil, "screen missing for empty list view")
    local rows_group = screen[1][1][3]
    expect(rows_group[1][1][1].text == "No items", "empty list view has no No items text")
    local footer_group = screen[1][1][4][1]
    expect(footer_group[1].icon == "chevron.left", "empty list view footer left chevron missing")
    expect(footer_group[5].icon == "chevron.right", "empty list view footer right chevron missing")
    return true
end)

check("empty blog view builds footer and No items state", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.view_mode = "blog"
    inst:makeScreen("Empty", {})
    local screen = inst.screen_widget
    expect(screen ~= nil, "screen missing for empty blog view")
    local rows_group = screen[1][1][3]
    expect(rows_group[1][1][1].text == "No items", "empty blog view has no No items text")
    local footer_group = screen[1][1][4][1]
    expect(footer_group[1].icon == "chevron.left", "empty blog view footer left chevron missing")
    expect(footer_group[5].icon == "chevron.right", "empty blog view footer right chevron missing")
    return true
end)

check("article pager wraps at both ends via chevrons and swipes", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local items = {}
    for i = 1, 200 do items[i] = { title = "Item " .. i } end
    inst:makeScreen("Pager", items)
    local scr = inst.screen_widget
    expect(scr.pages > 1, "pager fixture must span pages, pages=" .. tostring(scr.pages))
    expect(scr.page == 1, "pager fixture must start on page 1, page=" .. tostring(scr.page))
    local pager = scr.footer_widgets.pager
    expect(pager[1].icon == "chevron.left" and pager[5].icon == "chevron.right", "pager chevrons missing")
    pager[1].callback()
    expect(scr.page == scr.pages, "prev chevron on page 1 did not wrap to last, page=" .. tostring(scr.page))
    expect(scr.footer_widgets.pager[3].text == scr.pages .. " / " .. scr.pages,
        "indicator after wrap-to-last mismatch: " .. tostring(scr.footer_widgets.pager[3].text))
    scr.footer_widgets.pager[5].callback()
    expect(scr.page == 1, "next chevron on last page did not wrap to first, page=" .. tostring(scr.page))
    expect(scr.footer_widgets.pager[3].text == "1 / " .. scr.pages,
        "indicator after wrap-to-first mismatch: " .. tostring(scr.footer_widgets.pager[3].text))
    scr:onSwipe(nil, { direction = "east" })
    expect(scr.page == scr.pages, "east swipe on page 1 did not wrap to last, page=" .. tostring(scr.page))
    scr:onSwipe(nil, { direction = "west" })
    expect(scr.page == 1, "west swipe on last page did not wrap to first, page=" .. tostring(scr.page))
    scr:onSwipe(nil, { direction = "west" })
    expect(scr.page == 2, "west swipe from middle did not advance by one, page=" .. tostring(scr.page))
    scr:onSwipe(nil, { direction = "east" })
    expect(scr.page == 1, "east swipe from middle did not retreat by one, page=" .. tostring(scr.page))
    inst.view_mode = "blog"
    inst:makeScreen("Pager", items)
    scr = inst.screen_widget
    scr.footer_widgets.pager[1].callback()
    expect(scr.page == scr.pages, "blog prev chevron on page 1 did not wrap to last, page=" .. tostring(scr.page))
    inst:makeScreen("Pager", { { title = "Only" } })
    scr = inst.screen_widget
    local built = scr[1]
    scr.footer_widgets.pager[1].callback()
    scr.footer_widgets.pager[5].callback()
    scr:onSwipe(nil, { direction = "west" })
    expect(scr.page == 1 and scr.pages == 1, "single page changed page")
    expect(scr[1] == built, "single page pager rebuilt the screen")
    return true
end)

check("screen header carries the plugin logo image widget", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.view_mode = "list"
    inst:makeScreen("Empty", {})
    local function contains_logo(node, seen)
        if type(node) ~= "table" or seen[node] then return false end
        seen[node] = true
        if type(node.file) == "string" and node.file:match("logo%.svg$") then return true end
        for _, child in pairs(node) do
            if contains_logo(child, seen) then return true end
        end
        return false
    end
    expect(contains_logo(inst.screen_widget, {}), "no logo image widget in screen tree")
    local function contains_home(node, seen)
        if type(node) ~= "table" or seen[node] then return false end
        seen[node] = true
        if node.icon == "home" then return true end
        for _, child in pairs(node) do
            if contains_home(child, seen) then return true end
        end
        return false
    end
    expect(not contains_home(inst.screen_widget, {}), "home glyph still present next to logo")
    local function find_logo_tap(node, seen)
        if type(node) ~= "table" or seen[node] then return nil end
        seen[node] = true
        if type(node.onTap) == "function" and type(node[1]) == "table" and type(node[1].file) == "string" and node[1].file:match("logo%.svg$") then
            return node
        end
        for _, child in pairs(node) do
            local found = find_logo_tap(child, seen)
            if found then return found end
        end
        return nil
    end
    local logo_tap = find_logo_tap(inst.screen_widget, {})
    expect(logo_tap ~= nil, "logo tap container missing from screen tree")
    logo_tap.dimen.contains = function() return true end
    local home_taps = 0
    inst.screen_widget.on_home = function() home_taps = home_taps + 1 end
    local consumed = logo_tap.onTap(logo_tap, nil, { ges = "tap", pos = { x = 1, y = 1 } })
    expect(consumed == true and home_taps == 1, "logo tap with dispatch args did not fire on_home")
    return true
end)

check("fetch_source_images downloads embeds pending and counts outcomes", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    inst._fetch_image_binary = function(_s, url)
        if url:find("good", 1, true) then return "\255\216\255\224" .. string.rep("\0", 16) end
        return nil, "boom"
    end
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.export_dir = tmpbase .. "/src"
    sync_plugin._fetch_image_binary = inst._fetch_image_binary
    local article = {
        title = "T",
        link = "https://good.example/t",
        content_html = '<img src="https://good.example/a.jpg" alt="A"><img src="https://bad.example/b.jpg" alt="Bee"><img src="/rel/c.jpg">',
    }
    local counts = sync_plugin:fetch_source_images({ name = "s", url = "https://good.example/feed" }, { article })
    expect(counts.fetched == 1 and counts.failed == 1 and counts.skipped == 1, "seam counts wrong: fetched=" .. tostring(counts.fetched) .. " failed=" .. tostring(counts.failed) .. " skipped=" .. tostring(counts.skipped))
    local pending = sync_plugin._pending_images["https://good.example/t"]
    expect(pending ~= nil and #pending == 1 and pending[1].name == "0.jpg", "pending image entry wrong")
    local localized = sync_plugin:_localize_html(article.content_html, { ["https://good.example/a.jpg"] = "images/0.jpg" })
    expect(localized:find('src="images/0.jpg"', 1, true) ~= nil, "localized html missing local src")
    expect(localized:find("Bee", 1, true) ~= nil and localized:find("bad.example", 1, true) == nil, "failed image not stripped with alt kept")
    return true
end)

check("sync cancel during images leaves disk cache unchanged and records partial", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.export_dir = tmpbase .. "/src"
    sync_plugin._fetch_image_binary = function() return "\255\216\255\224" .. string.rep("\0", 16) end
    sync_plugin:addSource({
        name = "cancelme", url = "https://cancel.example/feed", enabled = true, fetch_images = true,
        fetch = function()
            return {{ title = "CT", url = "https://cancel.example/1", content_html = '<img src="https://cancel.example/a.jpg">' }}
        end,
    })
    local cache_path = sync_plugin:cache_file()
    local function read_all(path)
        local fh = io.open(path, "r")
        if not fh then return nil end
        local data = fh:read("*a")
        fh:close()
        return data
    end
    local cache_before = read_all(cache_path)
    local ok, err = pcall(function()
        return sync_plugin:sync(tmpbase .. "/src", function(phase)
            return phase ~= "Images"
        end)
    end)
    expect(not ok, "sync did not abort on cancel")
    expect(tostring(err):find("AlfaFeedSyncCancelled", 1, true) ~= nil, "abort error is not the cancel sentinel: " .. tostring(err))
    expect(sync_plugin._sync_partial ~= nil and #sync_plugin._sync_partial.added == 1, "partial added articles not recorded")
    expect(read_all(cache_path) == cache_before, "disk cache changed after cancel")
    sync_plugin:fetch_kept_images(sync_plugin._sync_partial.added)
    expect(sync_plugin._pending_images["https://cancel.example/1"] ~= nil, "kept images not fetched for partial articles")
    sync_plugin:_cleanup_pending_images()
    return true
end)

check("validate_source_edit accepts account urls and rejects malformed ones", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    local name, url = sync_plugin:validate_source_edit("Acct", "account://feed/123")
    expect(name == "Acct" and url == "account://feed/123", "account url rejected: " .. tostring(name) .. "/" .. tostring(url))
    local bad_name = sync_plugin:validate_source_edit("X", "example.com/feed")
    expect(bad_name == nil, "schemeless url accepted")
    local empty_host = sync_plugin:validate_source_edit("X", "http://")
    expect(empty_host == nil, "empty host url accepted")
    local ftp_url = sync_plugin:validate_source_edit("X", "ftp://x/feed")
    expect(ftp_url == nil, "ftp url accepted")
    return true
end)

check("sync collects per-source failure names and errors", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    sync_plugin:addSource({
        name = "authfeed", url = "account://feed/9", enabled = true, fetch_images = false,
        transport = "account", server_id = "feed/9",
        fetch = function() return nil, "authentication failed" end,
    })
    sync_plugin:addSource({
        name = "okfeed", url = "https://fetched.example/feed", enabled = true, fetch_images = false,
        fetch = function()
            return {{ title = "Fetched One", url = "https://fetched.example/unique-1", content_html = "<p>x</p>" }}
        end,
    })
    local result = sync_plugin:sync(tmpbase .. "/src", function() return true end)
    expect(result.fetched == 1, "fetched count=" .. tostring(result.fetched))
    expect(result.failed == 1, "failed count=" .. tostring(result.failed))
    expect(result.failures ~= nil and #result.failures == 1, "failures list missing")
    expect(result.failures[1].name == "authfeed", "failure name=" .. tostring(result.failures[1].name))
    expect(tostring(result.failures[1].err):find("authentication failed", 1, true) ~= nil,
        "failure err=" .. tostring(result.failures[1].err))
    return true
end)

check("editor persist with empty url shows feedback modal instead of silent return", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    inst:openSourceEditor(sync_plugin, nil)
    local form = inst.screen_widget
    expect(form ~= nil, "add form missing")
    local stored_before = 0
    for _ in pairs(sync_plugin.source_overrides) do stored_before = stored_before + 1 end
    form.on_toggle_enabled()
    UIManager:flush()
    local found = false
    for _, e in ipairs(UIManager._window_stack) do
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then return end
            seen[node] = true
            if type(node.text) == "string" and node.text:find("Feed URL is required", 1, true) then
                found = true
            end
            for _, child in pairs(node) do
                if type(child) == "table" then walk(child) end
            end
        end
        walk(e.widget)
    end
    expect(found, "empty-url feedback modal not shown")
    local stored_after = 0
    for _ in pairs(sync_plugin.source_overrides) do stored_after = stored_after + 1 end
    expect(stored_after == stored_before, "empty source was stored: " .. stored_before .. "->" .. stored_after)
    return true
end)

check("password field dialog censors input via text_type password", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showServerAccount()
    expect(inst.settings_widget ~= nil and inst.settings_widget.items ~= nil, "server account screen missing")
    expect(inst.settings_widget.items[4].title == "Test connection",
        "test connection row missing at [4]: " .. tostring(inst.settings_widget.items[4].title))
    inst.settings_widget.items[3].callback()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil and dialog.title == "Password", "password dialog not shown: " .. tostring(dialog and dialog.title))
    expect(dialog.text_type == "password", "password dialog text_type=" .. tostring(dialog.text_type))
    return true
end)

check("editor invalid url save leaves feedback modal on top", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    inst:openSourceEditor(sync_plugin, nil)
    local form = inst.screen_widget
    expect(form ~= nil, "add form missing")
    form.on_edit_url()
    UIManager:flush()
    local url_dialog = UIManager:getTopmostVisibleWidget()
    expect(url_dialog ~= nil and url_dialog.title == "Feed URL", "url edit dialog not shown")
    url_dialog.input = "notaurl"
    find_button(url_dialog, "Save").callback()
    UIManager:flush()
    local top = UIManager:getTopmostVisibleWidget()
    local top_has_title = false
    if top then
        local seen = {}
        local function walk_top(node)
            if type(node) ~= "table" or seen[node] then return end
            seen[node] = true
            if node.text == "Could not save source" then top_has_title = true end
            for _, child in pairs(node) do
                if type(child) == "table" then walk_top(child) end
            end
        end
        walk_top(top)
    end
    expect(top ~= nil and top_has_title,
        "feedback modal not on top after invalid save, top=" .. tostring(top and top.title))
    return true
end)

check("server url save rejects bare garbage host and accepts lan ip", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = { url = "", username = "", password = "" }
    inst:showServerAccount()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil and dialog.title == "Server URL", "server url dialog not shown: " .. tostring(dialog and dialog.title))
    dialog.input = "fdfdf"
    find_button(dialog, "Save").callback()
    UIManager:flush()
    local top = UIManager:getTopmostVisibleWidget()
    local top_has_title = false
    if top then
        local seen = {}
        local function walk_top2(node)
            if type(node) ~= "table" or seen[node] then return end
            seen[node] = true
            if node.text == "Invalid server URL" then top_has_title = true end
            for _, child in pairs(node) do
                if type(child) == "table" then walk_top2(child) end
            end
        end
        walk_top2(top)
    end
    expect(top ~= nil and top_has_title,
        "garbage host accepted without modal, top=" .. tostring(top and top.title)
        .. " url=" .. tostring(inst.server_account.url))
    expect(inst.server_account.url == "", "garbage host stored: " .. tostring(inst.server_account.url))
    inst._tcp_connect = function() return false, "connection refused" end
    dialog.input = "192.168.1.94:8023"
    find_button(dialog, "Save").callback()
    UIManager:flush()
    local unreachable_top = UIManager:getTopmostVisibleWidget()
    local unreachable_has_title = false
    if unreachable_top then
        local seen3 = {}
        local function walk_top3(node)
            if type(node) ~= "table" or seen3[node] then return end
            seen3[node] = true
            if node.text == "Server unreachable" then unreachable_has_title = true end
            for _, child in pairs(node) do
                if type(child) == "table" then walk_top3(child) end
            end
        end
        walk_top3(unreachable_top)
    end
    expect(unreachable_top ~= nil and unreachable_has_title,
        "unreachable host saved without modal, top=" .. tostring(unreachable_top and unreachable_top.title)
        .. " url=" .. tostring(inst.server_account.url))
    expect(inst.server_account.url == "", "unreachable host stored: " .. tostring(inst.server_account.url))
    inst._tcp_connect = function() return true end
    dialog.input = "192.168.1.94:8023"
    find_button(dialog, "Save").callback()
    UIManager:flush()
    expect(inst.server_account.url == "http://192.168.1.94:8023",
        "lan ip url not stored normalized: " .. tostring(inst.server_account.url))
    expect(inst.settings._data.server_url == "http://192.168.1.94:8023",
        "valid save did not persist server_url: " .. tostring(inst.settings._data.server_url))
    expect(inst.settings_widget ~= nil and inst.settings_widget.items ~= nil
        and inst.settings_widget.items[1].title == "Server: http://192.168.1.94:8023",
        "account screen not refreshed after valid save")
    return true
end)

check("add server tap opens blank account form without warning modal", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = { url = "http://old.example:8023", username = "joe", password = "oldpass" }
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    inst:_pickServerFeedForAdd(sync_plugin)
    UIManager:flush()
    expect(inst.settings_widget ~= nil and UIManager:getTopmostVisibleWidget() == inst.settings_widget,
        "account form not on top after add server tap, top="
        .. tostring(UIManager:getTopmostVisibleWidget() and UIManager:getTopmostVisibleWidget().title))
    local items = inst.settings_widget.items
    expect(items[1].title == "Server: Not set", "server prefilled: " .. tostring(items[1].title))
    expect(items[2].title == "Username: Not set", "username prefilled: " .. tostring(items[2].title))
    expect(items[3].title == "Password: Not set", "password prefilled: " .. tostring(items[3].title))
    return true
end)

check("saveSettings does not resurrect deleted server credentials", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst.server_account = { url = "http://stale.example:8023", username = "joe", password = "stale" }
    inst:saveSettings()
    expect(inst.settings._data.server_url == nil, "server_url resurrected: " .. tostring(inst.settings._data.server_url))
    expect(inst.settings._data.server_username == nil, "server_username resurrected")
    expect(inst.settings._data.server_password == nil, "server_password resurrected")
    return true
end)

check("servers list shows configured server plus add server action", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.server_account = { url = "http://192.168.1.94:8023", username = "joe", password = "secret" }
    inst:showServersList()
    UIManager:flush()
    expect(inst.settings_widget ~= nil and inst.settings_widget.items ~= nil, "servers list screen missing")
    expect(inst.settings_widget.items[1].title == "http://192.168.1.94:8023",
        "configured server row=" .. tostring(inst.settings_widget.items[1].title))
    expect(inst.settings_widget.items[2].title == "Add server",
        "add server row=" .. tostring(inst.settings_widget.items[2].title))
    inst.settings_widget.items[2].callback()
    UIManager:flush()
    expect(inst.settings_widget.items[1].title == "Server: Not set",
        "add server did not open blank form: " .. tostring(inst.settings_widget.items[1].title))
    return true
end)

check("servers list empty state offers add server", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.server_account = { url = "", username = "", password = "" }
    inst:showServersList()
    UIManager:flush()
    expect(inst.settings_widget ~= nil and inst.settings_widget.items ~= nil, "servers list screen missing")
    expect(inst.settings_widget.items[1].title == "No servers configured",
        "empty state row=" .. tostring(inst.settings_widget.items[1].title))
    expect(inst.settings_widget.items[2].title == "Add server",
        "add server row=" .. tostring(inst.settings_widget.items[2].title))
    return true
end)

check("article rows badge OPEN after open and UNOPENED otherwise in every view mode", function()
    UIManager:reset()
    ReaderUIStub.opened = nil
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    local function badge_counts(mode)
        inst.view_mode = mode
        local items = inst:collectArticles(tmpbase .. "/src/", "src")
        inst:makeScreen("T", items)
        local counts = { OPEN = 0, UNOPENED = 0 }
        local seen = {}
        local function walk(w)
            if type(w) ~= "table" or seen[w] then return end
            seen[w] = true
            if type(w.file) == "string" and w.file:match("mail%-open%.svg$") then counts.OPEN = counts.OPEN + 1 end
            if type(w.file) == "string" and w.file:match("mail%-closed%.svg$") then counts.UNOPENED = counts.UNOPENED + 1 end
            for _, child in pairs(w) do
                if type(child) == "table" then walk(child) end
            end
        end
        walk(inst.screen_widget)
        return items, counts
    end
    local items, counts = badge_counts("list")
    expect(counts.OPEN == 0 and counts.UNOPENED == 3,
        "initial badges wrong open=" .. counts.OPEN .. " unopened=" .. counts.UNOPENED)
    for _, it in ipairs(items) do
        expect(it.opened == false, "article initially marked opened: " .. tostring(it.path))
    end
    inst:openArticle(afile)
    UIManager:flush()
    expect(ReaderUIStub.opened == afile, "openArticle did not open a.epub")
    expect(inst.settings._data.opened_articles ~= nil and inst.settings._data.opened_articles[afile] == true,
        "opened path not persisted")
    for _, mode in ipairs({ "list", "blog" }) do
        local mode_items, mode_counts = badge_counts(mode)
        expect(mode_counts.OPEN == 1 and mode_counts.UNOPENED == 2,
            mode .. " badges wrong open=" .. mode_counts.OPEN .. " unopened=" .. mode_counts.UNOPENED)
        local opened_seen = 0
        for _, it in ipairs(mode_items) do
            if it.opened then
                opened_seen = opened_seen + 1
                expect(it.path == afile, mode .. " wrong article marked opened: " .. tostring(it.path))
            end
        end
        expect(opened_seen == 1, mode .. " opened item count=" .. opened_seen)
    end
    inst:closeScreen()
    return true
end)

check("saved folders view mode migrates to list on init and shows articles", function()
    UIManager:reset()
    local settings_path = tmpbase .. "/settings-migrate.lua"
    local first = setmetatable({}, { __index = AlfaFeed })
    first.settings_file = settings_path
    first.ui = { menu = { registerToMainMenu = function() end } }
    first:init()
    first.settings:saveSetting("view_mode", "folders")
    first.settings:flush()
    local inst = setmetatable({}, { __index = AlfaFeed })
    inst.settings_file = settings_path
    inst.ui = { menu = { registerToMainMenu = function() end } }
    inst:init()
    expect(inst.view_mode == "list", "folders view mode not migrated, got " .. tostring(inst.view_mode))
    inst.news_dir = tmpbase .. "/"
    inst:showSources()
    expect(inst.screen_widget ~= nil and inst.screen_widget.items ~= nil, "migrated screen missing")
    for _, it in ipairs(inst.screen_widget.items) do
        expect(it.kind == "article", "migrated screen item kind=" .. tostring(it.kind))
    end
    return true
end)

check("read state sync imports server read ids without fetching articles", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    local read_id = "tag:google.com,2005:reader/item/000662b270512e39"
    local unread_id = "tag:google.com,2005:reader/item/000662b27051314f"
    sync_plugin.cache = {
        { title = "Read One", url = "https://readstatus.example/1", source = "readfeed",
          published_at = "Mon, 01 Jan 2024 00:00:00 GMT", server_id = read_id },
        { title = "Unread One", url = "https://readstatus.example/2", source = "readfeed",
          published_at = "Mon, 01 Jan 2024 00:00:00 GMT", server_id = unread_id },
    }
    local fetch_calls = 0
    sync_plugin:addSource({
        name = "readfeed", url = "account://feed/97", enabled = true, fetch_images = false,
        transport = "account", server_id = "feed/97",
        fetch = function()
            fetch_calls = fetch_calls + 1
            return {}
        end,
    })
    sync_plugin._greader_read_ids = function() return { [read_id] = true } end
    local result = sync_plugin:sync_read_state(tmpbase .. "/src")
    expect(fetch_calls == 0, "read state sync fetched articles: " .. fetch_calls)
    expect(result.read_marked == 1, "read_marked=" .. tostring(result.read_marked))
    expect(result.read_paths ~= nil and #result.read_paths == 1,
        "read_paths count=" .. tostring(result.read_paths and #result.read_paths))
    local by_id = {}
    for _, a in ipairs(sync_plugin.cache) do if a.server_id then by_id[a.server_id] = a end end
    expect(by_id[read_id] ~= nil and by_id[read_id].is_read == true, "read article is_read not set in cache")
    expect(by_id[unread_id] ~= nil and by_id[unread_id].is_read ~= true, "unread article wrongly marked read")
    expect(result.read_paths[1] == sync_plugin:epub_path(by_id[read_id], tmpbase .. "/src"),
        "read path mismatch: " .. tostring(result.read_paths[1]))
    local id_calls = 0
    sync_plugin._greader_read_ids = function() id_calls = id_calls + 1 return {} end
    local sync_result = sync_plugin:sync(tmpbase .. "/src", function() return true end)
    expect(id_calls == 0, "article sync imported read ids: " .. id_calls)
    expect(sync_result.read_paths == nil, "article sync returned read_paths")
    return true
end)

check("read state sync surfaces flush error and pending count", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    sync_plugin.read_marks_pending = { ["tag:pending"] = true }
    sync_plugin._flush_read_marks = function() return nil, "token request failed" end
    local result = sync_plugin:sync_read_state(tmpbase .. "/src")
    expect(result.read_marks_sent == 0, "read_marks_sent=" .. tostring(result.read_marks_sent))
    expect(result.read_marks_error == "token request failed",
        "read_marks_error=" .. tostring(result.read_marks_error))
    expect(result.read_marks_pending == 1, "read_marks_pending=" .. tostring(result.read_marks_pending))
    return true
end)

check("applying read paths marks articles opened", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst:_applyReadPaths({ afile })
    expect(inst.settings._data.opened_articles ~= nil and inst.settings._data.opened_articles[afile] == true,
        "read path not recorded as opened")
    return true
end)

check("network connected and open schedule read state sync once, offline skips", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.screen_widget = { title = "list" }
    local scheduled = {}
    UIManager.scheduleIn = function(_, _, fn) table.insert(scheduled, fn) end
    local runs = 0
    inst._runReadStateSync = function() runs = runs + 1 end
    inst._networkOnline = function() return true end
    inst:onNetworkConnected()
    inst:onNetworkConnected()
    expect(#scheduled == 1, "duplicate read state sync scheduled: " .. #scheduled)
    scheduled[1]()
    expect(runs == 1, "read state sync did not run, count=" .. runs)
    inst._networkOnline = function() return false end
    inst:onNetworkConnected()
    expect(#scheduled == 2, "offline reconnect not scheduled for check")
    scheduled[2]()
    expect(runs == 1, "offline read state sync ran, count=" .. runs)
    local opens = 0
    inst._scheduleReadStateSync = function() opens = opens + 1 end
    inst.screen_widget = nil
    inst:open()
    expect(opens == 1, "open did not schedule read state sync")
    return true
end)

check("read state sync heals server ids by canonical url", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    local server_id = "tag:google.com,2005:reader/item/000662b2705136ce"
    local url = "https://fs.blog/knowledge-project-podcast/geoffrey-cain/"
    sync_plugin.cache = {
        { title = "Steve Jobs in Exile", url = url, source = "Learning",
          published_at = "Thu, 27 Aug 2026 03:50:00 -0600" },
    }
    sync_plugin._greader_read_ids = function() return { [server_id] = true } end
    sync_plugin._greader_stream_contents = function()
        return {
            { id = server_id, title = "Steve Jobs in Exile",
              canonical = { { href = url } }, published = 1788000000 },
        }
    end
    local result = sync_plugin:sync_read_state(tmpbase .. "/src")
    local healed = sync_plugin.cache[1]
    expect(healed.server_id == server_id, "server_id not healed: " .. tostring(healed.server_id))
    expect(healed.is_read == true, "healed article not marked read")
    expect(result.read_paths ~= nil and #result.read_paths == 1,
        "read_paths count=" .. tostring(result.read_paths and #result.read_paths))
    local path = sync_plugin:epub_path(healed, tmpbase .. "/src")
    expect(sync_plugin:queue_read_mark_for_path(path, tmpbase .. "/src") == true,
        "healed article does not queue read marks")
    return true
end)

check("storeArticle upgrades server_id on duplicate exact url", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    sync_plugin.cache = {}
    sync_plugin.cache_keys = {}
    local sid = "tag:google.com,2005:reader/item/000662b2705136ce"
    expect(sync_plugin:storeArticle({ title = "Story One", url = "https://example.com/story-one",
        source = "directfeed", published_at = "Thu, 27 Aug 2026 03:50:00 -0600" }) == true,
        "direct article not stored")
    expect(sync_plugin:storeArticle({ title = "Story One", url = "https://example.com/story-one",
        source = "accountfeed", published_at = "Thu, 27 Aug 2026 09:50:00 GMT", server_id = sid }) == false,
        "duplicate account article stored as new")
    expect(#sync_plugin.cache == 1, "duplicate created second cache entry: " .. #sync_plugin.cache)
    expect(sync_plugin.cache[1].server_id == sid,
        "existing entry not upgraded: " .. tostring(sync_plugin.cache[1].server_id))
    return true
end)

check("storeArticle upgrades server_id on normalized url variant", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    sync_plugin.cache = {}
    sync_plugin.cache_keys = {}
    local sid = "tag:google.com,2005:reader/item/000662b2705136ce"
    expect(sync_plugin:storeArticle({ title = "Story One",
        url = "http://www.example.com/story-one/?utm_source=newsletter#top",
        source = "directfeed", published_at = "Thu, 27 Aug 2026 03:50:00 -0600" }) == true,
        "direct variant article not stored")
    expect(sync_plugin:storeArticle({ title = "Story One", url = "https://example.com/story-one",
        source = "accountfeed", published_at = "Thu, 27 Aug 2026 09:50:00 GMT", server_id = sid }) == false,
        "normalized duplicate stored as new")
    expect(#sync_plugin.cache == 1, "normalized duplicate created second entry: " .. #sync_plugin.cache)
    expect(sync_plugin.cache[1].server_id == sid,
        "normalized existing entry not upgraded: " .. tostring(sync_plugin.cache[1].server_id))
    return true
end)

check("targeted heal assigns server_id via subscription feed stream", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    local sid = "tag:google.com,2005:reader/item/000662b2705136ce"
    sync_plugin.cache = {
        { title = "Steve Jobs in Exile", url = "https://www.fs.blog/knowledge-project-podcast/geoffrey-cain/",
          source = "Learning", published_at = "Thu, 27 Aug 2026 03:50:00 -0600" },
    }
    sync_plugin.cache_keys = { ["https://www.fs.blog/knowledge-project-podcast/geoffrey-cain/"] = true }
    sync_plugin.server_account = { url = "https://192.168.1.94:8023", username = "joe", password = "testpass" }
    sync_plugin._greader_read_ids = function() return { [sid] = true } end
    sync_plugin._greader_subscriptions = function()
        return {
            { id = "feed/21", title = "Farnam Street", html_url = "https://fs.blog/feed/" },
        }
    end
    sync_plugin._greader_stream_contents = function(_, stream_id)
        if stream_id == "user/-/state/com.google/reading-list" then
            return {}
        end
        expect(stream_id == "feed/21", "targeted stream not feed/21: " .. tostring(stream_id))
        return {
            { id = sid, title = "Steve Jobs in Exile",
              canonical = { { href = "https://fs.blog/knowledge-project-podcast/geoffrey-cain" } },
              published = 1788000000 },
        }
    end
    local result = sync_plugin:sync_read_state(tmpbase .. "/src")
    local healed = sync_plugin.cache[1]
    expect(healed.server_id == sid, "targeted heal did not assign: " .. tostring(healed.server_id))
    expect(healed.is_read == true, "targeted healed article not marked read")
    expect(result.read_paths ~= nil and #result.read_paths == 1,
        "targeted read_paths count=" .. tostring(result.read_paths and #result.read_paths))
    return true
end)

check("targeted heal does not assign on host mismatch url", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.export_dir = tmpbase .. "/src"
    local sync_plugin = inst:loadSyncPlugin()
    expect(sync_plugin ~= nil, "sync plugin unavailable")
    sync_plugin.sources = {}
    sync_plugin.cache = {
        { title = "Steve Jobs in Exile", url = "https://feeds.example.com/~r/hostmix/~4/xyz",
          source = "Farnam Street", published_at = "Thu, 27 Aug 2026 03:50:00 -0600" },
    }
    sync_plugin.server_account = { url = "https://192.168.1.94:8023", username = "joe", password = "testpass" }
    sync_plugin._greader_read_ids = function() return {} end
    sync_plugin._greader_subscriptions = function()
        return {
            { id = "feed/21", title = "Farnam Street", html_url = "https://fs.blog/feed/" },
        }
    end
    sync_plugin._greader_stream_contents = function(_, stream_id)
        if stream_id == "user/-/state/com.google/reading-list" then
            return {}
        end
        return {
            { id = "tag:google.com,2005:reader/item/000662b2705136ce", title = "Steve Jobs in Exile",
              canonical = { { href = "https://fs.blog/knowledge-project-podcast/geoffrey-cain" } },
              published = 1787824200 },
        }
    end
    sync_plugin:sync_read_state(tmpbase .. "/src")
    expect(sync_plugin.cache[1].server_id == nil,
        "host mismatch url wrongly assigned: " .. tostring(sync_plugin.cache[1].server_id))
    return true
end)

check("wifi toggle flushes pending marks without list screen", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.screen_widget = nil
    local scheduled = {}
    UIManager.scheduleIn = function(_, _, fn) table.insert(scheduled, fn) end
    local flushes, runs = 0, 0
    inst._flushPendingReadMarks = function() flushes = flushes + 1 end
    inst._runReadStateSync = function() runs = runs + 1 end
    inst._networkOnline = function() return true end
    inst:onNetworkConnected()
    expect(#scheduled == 1, "wifi toggle did not schedule: " .. #scheduled)
    scheduled[1]()
    expect(flushes == 1, "wifi toggle without list did not flush: " .. flushes)
    expect(runs == 0, "wifi toggle without list ran full sync: " .. runs)
    return true
end)

check("read state sync queues locally opened healed articles", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.news_dir = tmpbase .. "/src"
    local queued, flushed = {}, 0
    local fake = {
        cache = {
            { title = "Opened Orphan", server_id = "tag:opened", _path = "/src/opened.epub" },
            { title = "Server Read", server_id = "tag:read", is_read = true, _path = "/src/read.epub" },
            { title = "Unopened", server_id = "tag:unopened", _path = "/src/unopened.epub" },
        },
        sync_read_state = function() return { read_paths = {} } end,
        epub_path = function(_, article) return article._path end,
        queue_read_mark = function(_, sid) table.insert(queued, sid) return true end,
        _flush_read_marks = function() flushed = flushed + 1 return 1 end,
    }
    inst.loadSyncPlugin = function() return fake end
    inst.settings = {
        _data = { opened_articles = { ["/src/opened.epub"] = true, ["/src/read.epub"] = true } },
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    inst:_runReadStateSync()
    expect(#queued == 1 and queued[1] == "tag:opened",
        "sweep queued=" .. table.concat(queued, ","))
    expect(flushed == 1, "sweep did not flush: " .. flushed)
    return true
end)

check("order by options sort fixture list", function()
    local root = tmpbase .. "/orderroot"
    os.execute("mkdir -p " .. root .. "/BetaFeed " .. root .. "/AlphaFeed")
    local fixture = {
        { feed = "BetaFeed", name = "banana.epub", mtime = 5000 },
        { feed = "BetaFeed", name = "apple.epub", mtime = 3000 },
        { feed = "AlphaFeed", name = "cherry.epub", mtime = 4000 },
        { feed = "AlphaFeed", name = "date.epub", mtime = 1000 },
    }
    dir_children[root] = { "BetaFeed", "AlphaFeed" }
    dirset[root] = true
    dir_children[root .. "/BetaFeed"] = { "banana.epub", "apple.epub" }
    dir_children[root .. "/AlphaFeed"] = { "cherry.epub", "date.epub" }
    dirset[root .. "/BetaFeed"] = true
    dirset[root .. "/AlphaFeed"] = true
    for _, f in ipairs(fixture) do
        local p = root .. "/" .. f.feed .. "/" .. f.name
        local fh = io.open(p, "w")
        fh:write("x")
        fh:close()
        file_mtime[p] = f.mtime
    end
    local function collect_titles(order_value, with_published)
        local inst = new_instance(bfile)
        inst.path = script_dir .. "/.."
        inst.news_dir = root .. "/"
        inst.order_by = order_value
        inst.settings = {
            data = { opened_articles = { [root .. "/AlphaFeed/cherry.epub"] = true } },
            readSetting = function(self, key) return self.data[key] end,
            saveSetting = function(self, key, value) self.data[key] = value end,
            flush = function() end,
        }
        if with_published then
            inst.loadSyncPlugin = function()
                return {
                    sources = {},
                    cache = {
                        { published_at = "Thu, 27 Aug 2026 03:50:00 -0600", _path = root .. "/BetaFeed/banana.epub" },
                        { published_at = "Fri, 28 Aug 2026 09:50:00 GMT", _path = root .. "/BetaFeed/apple.epub" },
                        { published_at = "2026-08-27T09:50:00Z", _path = root .. "/AlphaFeed/cherry.epub" },
                    },
                    epub_path = function(_, article) return article._path end,
                }
            end
        end
        local items = inst:collectAllArticles()
        local titles = {}
        for _, item in ipairs(items) do
            table.insert(titles, item.title)
        end
        return table.concat(titles, ",")
    end
    expect(collect_titles("date_added") == "banana,cherry,apple,date",
        "date_added order: " .. collect_titles("date_added"))
    expect(collect_titles("date_published", true) == "apple,banana,cherry,date",
        "date_published order: " .. collect_titles("date_published", true))
    expect(collect_titles("feed") == "cherry,date,banana,apple",
        "feed order: " .. collect_titles("feed"))
    expect(collect_titles("name") == "apple,banana,cherry,date",
        "name order: " .. collect_titles("name"))
    expect(collect_titles("read") == "cherry,banana,apple,date",
        "read order: " .. collect_titles("read"))
    expect(collect_titles("unread") == "banana,apple,date,cherry",
        "unread order: " .. collect_titles("unread"))
    expect(AlfaFeed._parse_published_epoch("Thu, 27 Aug 2026 03:50:00 -0600") == 1787824200,
        "rfc822 epoch mismatch: " .. tostring(AlfaFeed._parse_published_epoch("Thu, 27 Aug 2026 03:50:00 -0600")))
    expect(AlfaFeed._parse_published_epoch("2026-08-27T09:50:00Z") == 1787824200,
        "iso epoch mismatch: " .. tostring(AlfaFeed._parse_published_epoch("2026-08-27T09:50:00Z")))
    expect(AlfaFeed._normalize_order_by("bogus") == "random", "bogus order not normalized to random")
    expect(AlfaFeed._normalize_order_by(nil) == "random", "nil order not normalized to random")
    local randomized = collect_titles("random")
    local sorted = {}
    for title in randomized:gmatch("[^,]+") do
        table.insert(sorted, title)
    end
    table.sort(sorted)
    expect(table.concat(sorted, ",") == "apple,banana,cherry,date",
        "random order not a permutation: " .. randomized)
    return true
end)

check("order by dialog default random, tap applies and persists, defaults resets", function()
    UIManager:reset()
    write_test_opml()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.order_by = nil
    inst.settings = {
        data = {},
        readSetting = function(self, key) return self.data[key] end,
        saveSetting = function(self, key, value) self.data[key] = value end,
        flush = function() end,
    }
    inst.refresh = function() end
    inst.listSources = function() return {} end
    inst:showAllArticles()
    expect(inst.screen_widget ~= nil, "list screen not shown before filters")
    local function find_titled(root, label)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if node.title == label and type(node.onTap) == "function" then
                return node
            end
            for _, child in pairs(node) do
                if type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local function tap_back_chevron(screen)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if node.icon == "chevron.left" and type(node.callback) == "function" then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        local chevron = walk(screen)
        expect(chevron ~= nil, "back chevron not found")
        chevron.callback()
    end
    local function tap_row(row)
        local ok, err = pcall(function()
            if row.on_tap then
                row.on_tap()
            else
                row.onTap(row, nil, { pos = row.dimen })
            end
        end)
        if not ok then
            error("tap failed title=" .. tostring(row.title) .. " dimen=" .. tostring(row.dimen ~= nil)
                .. " err=" .. tostring(err))
        end
    end
    inst:openViewFilterDialog()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil, "filter dialog not shown for order by")
    expect(inst.screen_widget == nil, "list screen still open under filters screen")
    expect(inst.filters_widget == dialog, "filters screen widget not recorded")
    expect(inst.filters_widget[1] ~= nil and inst.filters_widget[1].height == ScreenStub:getHeight()
        and inst.filters_widget[1].background ~= nil,
        "filters screen backdrop not opaque full-height")
    expect(find_titled(dialog, "View") ~= nil, "view entry missing")
    expect(find_titled(dialog, "Order by") ~= nil, "order by entry missing")
    expect(find_titled(dialog, "Feed filtering") ~= nil, "feed filtering entry missing")
    tap_row(find_titled(dialog, "Order by"))
    UIManager:flush()
    local order_screen = inst._option_screen
    expect(order_screen ~= nil and UIManager:getTopmostVisibleWidget() == order_screen, "order sub-screen not shown")
    expect(find_titled(order_screen, "Date added") ~= nil, "date added option missing")
    expect(find_titled(order_screen, "Date published") ~= nil, "date published option missing")
    expect(find_titled(order_screen, "Feed") ~= nil, "feed option missing")
    expect(find_titled(order_screen, "Name") ~= nil, "name option missing")
    expect(find_titled(order_screen, "Read") ~= nil, "read option missing")
    expect(find_titled(order_screen, "Unread") ~= nil, "unread option missing")
    local random_row = find_titled(order_screen, "Random")
    expect(random_row ~= nil and random_row.right_icon == "check", "random not selected by default")
    tap_row(find_titled(order_screen, "Name"))
    UIManager:flush()
    expect(inst._option_screen ~= nil, "order sub-screen closed on option tap")
    expect(find_titled(inst._option_screen, "Name").right_icon == "check", "name not checked after tap")
    expect(inst.order_by == "name", "order not applied on tap: " .. tostring(inst.order_by))
    expect(inst.settings.data.order_by == "name",
        "order not persisted: " .. tostring(inst.settings.data.order_by))
    tap_back_chevron(inst._option_screen)
    UIManager:flush()
    expect(inst._option_screen == nil and inst.filters_widget == dialog, "not back at filters main after order back")
    local nav = inst._filters_nav_widgets
    expect(nav ~= nil and nav.left[2] ~= nil and nav.left[2][1] ~= nil
        and nav.left[2][1].file ~= nil and nav.left[2][1].file:match("icons/refresh%.svg$"),
        "defaults navbar icon missing")
    nav.left[2].onTap()
    UIManager:flush()
    local confirm = UIManager:getTopmostVisibleWidget()
    expect(confirm ~= nil and confirm ~= inst.filters_widget and confirm.ok_text == "Reset"
        and type(confirm.ok_callback) == "function",
        "defaults confirmation modal missing")
    UIManager:close(confirm)
    UIManager:flush()
    expect(inst.order_by == "name", "cancelled defaults reset changed order: " .. tostring(inst.order_by))
    expect(inst.filters_widget ~= nil, "filters screen closed on cancelled defaults")
    nav.left[2].onTap()
    UIManager:flush()
    local confirm2 = UIManager:getTopmostVisibleWidget()
    expect(confirm2 ~= nil and confirm2.ok_text == "Reset" and type(confirm2.ok_callback) == "function",
        "defaults reset confirmation missing on second tap")
    confirm2.ok_callback()
    UIManager:flush()
    expect(inst.order_by == "random", "defaults did not reset order: " .. tostring(inst.order_by))
    expect(inst.settings.data.order_by == "random",
        "defaults order not persisted: " .. tostring(inst.settings.data.order_by))
    inst:openViewFilterDialog()
    UIManager:flush()
    tap_row(find_titled(inst.filters_widget, "Order by"))
    UIManager:flush()
    local close_btn = nil
    local function find_close(node, seen)
        if type(node) ~= "table" or seen[node] then
            return nil
        end
        seen[node] = true
        if node.icon == "close" and type(node.callback) == "function" then
            return node
        end
        for key, child in pairs(node) do
            if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                local found = find_close(child, seen)
                if found then
                    return found
                end
            end
        end
        return nil
    end
    close_btn = find_close(inst._option_screen, {})
    expect(close_btn ~= nil, "option close button not found")
    close_btn.callback()
    UIManager:flush()
    expect(inst._option_screen == nil and inst.filters_widget == nil, "option close did not go straight home")
    return true
end)

check("random order stable across collects until cleared, seeds differ", function()
    local root = tmpbase .. "/orderroot"
    local function titles_of(inst)
        local titles = {}
        for _, item in ipairs(inst:collectAllArticles()) do
            table.insert(titles, item.title)
        end
        return table.concat(titles, ",")
    end
    local stub_settings = {
        data = {},
        readSetting = function(self, key) return self.data[key] end,
        saveSetting = function(self, key, value) self.data[key] = value end,
        flush = function() end,
    }
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.news_dir = root .. "/"
    inst.order_by = "random"
    inst.settings = stub_settings
    local function assert_no_adjacent(items, label)
        for i = 2, #items do
            expect(items[i].source ~= items[i - 1].source,
                label .. " repeats feed at " .. i .. ": " .. tostring(items[i].source))
        end
    end
    local first = titles_of(inst)
    expect(stub_settings.data.random_order ~= nil and #stub_settings.data.random_order == 4,
        "random order not persisted: " .. tostring(stub_settings.data.random_order and #stub_settings.data.random_order))
    local inst2 = new_instance(bfile)
    inst2.path = script_dir .. "/.."
    inst2.news_dir = root .. "/"
    inst2.order_by = "random"
    inst2.settings = stub_settings
    expect(titles_of(inst2) == first, "random order changed across instances: " .. titles_of(inst2) .. " vs " .. first)
    assert_no_adjacent(inst:collectAllArticles(), "stable random")
    expect(AlfaFeed._random_seed_value() ~= AlfaFeed._random_seed_value(), "random seeds identical")
    inst:_clearRandomOrder()
    expect(stub_settings.data.random_order == nil, "random order not cleared")
    local reshuffled = titles_of(inst)
    local sorted = {}
    for title in reshuffled:gmatch("[^,]+") do
        table.insert(sorted, title)
    end
    table.sort(sorted)
    expect(table.concat(sorted, ",") == "apple,banana,cherry,date",
        "reshuffled order not a permutation: " .. reshuffled)
    expect(stub_settings.data.random_order ~= nil and #stub_settings.data.random_order == 4,
        "random order not re-persisted after clear")
    assert_no_adjacent(inst:collectAllArticles(), "reshuffled random")
    return true
end)

check("blog imageless articles show dummy cover, list view does not", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.view_mode = "blog"
    local function find_file(root, suffix)
        local seen = {}
        local function walk(node)
            if type(node) ~= "table" or seen[node] then
                return nil
            end
            seen[node] = true
            if type(node.file) == "string" and node.file:match(suffix .. "$") then
                return node
            end
            for key, child in pairs(node) do
                if key ~= "show_parent" and key ~= "ui" and type(child) == "table" then
                    local found = walk(child)
                    if found then
                        return found
                    end
                end
            end
            return nil
        end
        return walk(root)
    end
    local items = {
        { kind = "article", title = "With Cover", path = "/tmp/with.epub", image_path = "/tmp/real-cover.png",
          source = "FeedA", mtime = 2000, opened = false, meta = "FeedA" },
        { kind = "article", title = "No Cover", path = "/tmp/none.epub", image_path = false,
          source = "FeedA", mtime = 1000, opened = false, meta = "FeedA" },
    }
    inst:makeScreen("T", items)
    local scr = inst.screen_widget
    expect(scr ~= nil, "blog screen not shown")
    expect(find_file(scr, "real%-cover%.png") ~= nil, "real cover missing in blog view")
    expect(find_file(scr, "dummy%-cover%.svg") ~= nil, "dummy cover missing for imageless blog article")
    inst.view_mode = "list"
    inst:showAllArticles(true)
    local list_scr = inst.screen_widget
    expect(find_file(list_scr, "dummy%-cover%.svg") == nil, "dummy cover shown in list view")
    return true
end)

check("reading time label shows in list and blog meta when count stored", function()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    expect(sync ~= nil, "sync plugin failed to load for word counts")
    sync:remember_word_count("src/a.epub", "<p>" .. string.rep("word ", 450) .. "</p>")
    expect(sync:save_word_counts(), "word counts did not persist")
    local fresh = new_instance(bfile)
    fresh.path = script_dir .. "/.."
    local items = fresh:collectArticles(tmpbase .. "/src/", "src")
    local meta_a, meta_b
    for _, it in ipairs(items) do
        if it.title == "a" then meta_a = it.meta end
        if it.title == "b" then meta_b = it.meta end
    end
    expect(meta_a ~= nil and meta_a:find("3 min read", 1, true) ~= nil,
        "list meta missing reading time: " .. tostring(meta_a))
    expect(meta_b ~= nil and meta_b:find("min read", 1, true) == nil,
        "list meta shows reading time without stored count: " .. tostring(meta_b))
    local all = fresh:collectAllArticles()
    local meta_blog
    for _, it in ipairs(all) do
        if it.path == afile then meta_blog = it.meta end
    end
    expect(meta_blog ~= nil and meta_blog:find("3 min read", 1, true) ~= nil,
        "blog meta missing reading time: " .. tostring(meta_blog))
    return true
end)

local function patch_logger()
    local L = require("logger")
    local lines = {}
    local saved = {}
    for _, level in ipairs({ "dbg", "info", "warn", "err" }) do
        saved[level] = L[level]
        L[level] = function(...)
            local parts = {}
            for i = 1, select("#", ...) do
                table.insert(parts, tostring(select(i, ...)))
            end
            table.insert(lines, { level = level, text = table.concat(parts, " ") })
        end
    end
    local function restore()
        for level, fn in pairs(saved) do
            L[level] = fn
        end
    end
    return lines, restore
end

local function patched_text(lines, level)
    local out = {}
    for _, line in ipairs(lines) do
        if line.level == level then
            table.insert(out, line.text)
        end
    end
    return table.concat(out, "\n")
end

check("open article logs dbg path", function()
    UIManager:reset()
    ReaderUIStub.opened = nil
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        _data = {},
        readSetting = function(self, key) return self._data[key] end,
        saveSetting = function(self, key, value) self._data[key] = value end,
        flush = function() end,
    }
    local lines, restore = patch_logger()
    inst:openArticle(afile)
    UIManager:flush()
    restore()
    expect(ReaderUIStub.opened == afile, "openArticle did not open a.epub")
    expect(patched_text(lines, "dbg"):find("a.epub", 1, true) ~= nil,
        "open article dbg missing: " .. patched_text(lines, "dbg"))
    return true
end)

check("opml import logs info counts", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    local lines, restore = patch_logger()
    local added, skipped = sync:import_feeds({ { name = "LogFeed", url = "https://x/logfeed" } })
    restore()
    expect(added == 1 and skipped == 0, "import counts " .. tostring(added) .. "/" .. tostring(skipped))
    expect(patched_text(lines, "info"):find("OPML import", 1, true) ~= nil,
        "import info missing: " .. patched_text(lines, "info"))
    return true
end)

check("harness sync logs warn on feed failure and info totals", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync = inst:loadSyncPlugin()
    sync.sources = {}
    sync.buildEPUB = function() return true end
    sync:addSource({ name = "LogBroken", fetch = function() return nil, "HTTP 500" end })
    sync:addSource({ name = "LogGood", fetch_images = false, fetch = function()
        return { { title = "T", url = "https://x/t", source = "LogGood", content_html = "<p>b</p>" } }
    end })
    local lines, restore = patch_logger()
    local result = sync:sync(tmpbase .. "/lognews/")
    restore()
    expect(result.failed == 1, "expected one failed feed, got " .. tostring(result.failed))
    expect(patched_text(lines, "warn"):find("LogBroken", 1, true) ~= nil,
        "sync warn missing: " .. patched_text(lines, "warn"))
    expect(patched_text(lines, "warn"):find("500", 1, true) ~= nil,
        "sync warn code missing: " .. patched_text(lines, "warn"))
    expect(patched_text(lines, "info"):find("sync done", 1, true) ~= nil,
        "sync info missing: " .. patched_text(lines, "info"))
    return true
end)

local function register_sized_file(path, bytes)
    local dir = path:match("^(.*)/[^/]+$")
    os.execute("mkdir -p '" .. dir .. "'")
    local fh = assert(io.open(path, "w"))
    fh:write(string.rep("x", bytes))
    fh:close()
    file_mtime[path] = 4242
    local parent = path:match("^(.*)/[^/]+$")
    local name = path:match("[^/]+$")
    dir_children[parent] = dir_children[parent] or {}
    table.insert(dir_children[parent], name)
end

check("storage usage screen lists sources by size with total in footer", function()
    UIManager:reset()
    register_sized_file(tmpbase .. "/src/big.epub", 300)
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showStorage()
    local scr = inst.settings_widget
    expect(scr ~= nil and scr.items[1].title == "Feeds usage", "usage row missing")
    scr.items[1].callback()
    UIManager:flush()
    local top = inst.screen_widget
    expect(top ~= nil and top.items ~= nil, "usage screen not shown")
    expect(top.items[1].title ~= "Total", "total row should not be listed: " .. tostring(top.items[1].title))
    expect(top.footer_widgets ~= nil and top.footer_widgets.count ~= nil
        and top.footer_widgets.count.text ~= nil
        and top.footer_widgets.count.text:find("articles", 1, true) ~= nil,
        "footer total text missing: " .. tostring(top.footer_widgets and top.footer_widgets.count and top.footer_widgets.count.text))
    local src_idx, solo_idx
    for i, item in ipairs(top.items) do
        if item.title == "src" then src_idx = i end
        if item.title == "solo" then solo_idx = i end
    end
    expect(src_idx ~= nil, "src usage row missing")
    expect(solo_idx == nil or src_idx < solo_idx, "usage rows not sorted by size desc")
    expect(top.items[src_idx].meta ~= nil and top.items[src_idx].meta:find("articles", 1, true) ~= nil,
        "src usage meta missing: " .. tostring(top.items[src_idx].meta))
    return true
end)

check("storage usage lists configured feeds at zero when library empty", function()
    UIManager:reset()
    os.execute("mkdir -p '" .. tmpbase .. "/emptydir'")
    dirset[tmpbase .. "/emptydir"] = true
    dir_children[tmpbase .. "/emptydir"] = {}
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.news_dir = tmpbase .. "/emptydir/"
    inst:showStorage()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local top = inst.screen_widget
    expect(top ~= nil and top.items ~= nil and top.items[1].title ~= "Total",
        "zero-library should have no total row: " .. tostring(top and top.items and top.items[1] and top.items[1].title))
    expect(top.footer_widgets ~= nil and top.footer_widgets.count ~= nil
        and top.footer_widgets.count.text ~= nil
        and top.footer_widgets.count.text:find("0 articles", 1, true) ~= nil,
        "zero-library footer total missing: " .. tostring(top.footer_widgets and top.footer_widgets.count and top.footer_widgets.count.text))
    local hn_meta
    for _, item in ipairs(top.items) do
        if item.title == "HN" then
            hn_meta = item.meta
        end
    end
    expect(hn_meta ~= nil and hn_meta:find("0 articles", 1, true) ~= nil,
        "configured feed missing at zero: " .. tostring(hn_meta))
    return true
end)

check("storage usage shows empty state when no feeds configured", function()
    UIManager:reset()
    os.execute("mkdir -p '" .. tmpbase .. "/emptydir'")
    dirset[tmpbase .. "/emptydir"] = true
    dir_children[tmpbase .. "/emptydir"] = {}
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.news_dir = tmpbase .. "/emptydir/"
    local sync = inst:loadSyncPlugin()
    sync.sources = {}
    inst.loadSyncPlugin = function() return sync end
    inst:showStorage()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local top = inst.screen_widget
    expect(top ~= nil and top.items ~= nil and top.items[1].title == "No articles downloaded",
        "empty usage state missing: " .. tostring(top and top.items and top.items[1] and top.items[1].title))
    return true
end)

local function collect_icons(root)
    local icons = {}
    local seen = {}
    local function walk(node)
        if type(node) ~= "table" or seen[node] then
            return
        end
        seen[node] = true
        if type(node.icon) == "string" then
            icons[node.icon] = true
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                walk(child)
            end
        end
    end
    walk(root)
    return icons
end

check("storage usage screen has back and close, no center or funnel buttons, footer total only", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showStorage()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local top = inst.screen_widget
    expect(top ~= nil and top.items ~= nil, "usage screen not shown")
    local icons = collect_icons(top)
    expect(icons["chevron.left"] == true, "back chevron missing from usage navbar")
    expect(icons["close"] == true, "close button missing from usage navbar")
    expect(not icons["refresh"] and not icons["appbar.search"] and not icons["appbar.settings"]
        and not icons["funnel"], "center or funnel buttons still present on usage screen")
    expect(top.footer_widgets ~= nil and top.footer_widgets.count ~= nil
        and top.footer_widgets.count.text ~= nil
        and top.footer_widgets.count.text:find("articles", 1, true) ~= nil,
        "footer should carry total text only")
    expect(top.navbar_left ~= nil and top.navbar_left[1] ~= nil and top.navbar_left[1].icon == "chevron.left",
        "navbar left is not the back chevron")
    expect(top.navbar_right ~= nil and top.navbar_right[1] ~= nil and top.navbar_right[1].icon == "close",
        "navbar right is not the close button")
    top.navbar_right[1].callback()
    UIManager:flush()
    expect(inst.screen_widget ~= nil and inst.screen_widget ~= top and inst.settings_widget == nil,
        "close button did not land on AlfaFeed home in one tap")
    inst:showStorage()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    top = inst.screen_widget
    expect(top ~= nil and top.items ~= nil, "usage screen not reshown for back test")
    top.navbar_left[1].callback()
    UIManager:flush()
    expect(inst.screen_widget == nil, "usage screen still open after one back tap")
    expect(inst.settings_widget ~= nil and inst.settings_widget.items ~= nil
        and inst.settings_widget.items[1].title == "Feeds usage",
        "back tap did not land on the storage screen in one tap")
    return true
end)

check("clean data modal cancel repaints the underlying screen", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showStorage()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local top = inst.screen_widget
    local src_item
    for _, item in ipairs(top.items) do
        if item.title == "src" then
            src_item = item
        end
    end
    expect(src_item ~= nil and src_item.callback ~= nil, "src row has no tap callback")
    src_item.callback()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil, "clean modal not shown")
    local repaints = 0
    local original_repaint = UIManager.forceRePaint
    UIManager.forceRePaint = function() repaints = repaints + 1 end
    find_button(dialog, "Cancel").callback()
    UIManager:flush()
    UIManager.forceRePaint = original_repaint
    expect(repaints >= 1, "cancel did not repaint after close")
    expect(inst.screen_widget == top, "usage screen changed after cancel")
    return true
end)

check("tap source opens delete confirm modal with manifest and confirm cleans it", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local sync0 = inst:loadSyncPlugin()
    sync0:addSource({ name = "src", fetch = function() return {} end })
    inst.loadSyncPlugin = function() return sync0 end
    inst:showStorage()
    inst.settings_widget.items[1].callback()
    UIManager:flush()
    local top = inst.screen_widget
    local src_item
    for _, item in ipairs(top.items) do
        if item.title == "src" then
            src_item = item
        end
    end
    expect(src_item ~= nil and src_item.callback ~= nil, "src row has no tap callback")
    src_item.callback()
    UIManager:flush()
    local dialog = UIManager:getTopmostVisibleWidget()
    expect(dialog ~= nil and dialog.title == nil,
        "clean confirm should use a custom bold title widget, not ButtonDialog title")
    local texts = {}
    local play_icons = 0
    local seen = {}
    local function walk_body(node)
        if type(node) ~= "table" or seen[node] then
            return
        end
        seen[node] = true
        if type(node.text) == "string" then
            table.insert(texts, node.text)
        end
        if type(node.file) == "string" and node.file:match("icons/play%.svg$") then
            play_icons = play_icons + 1
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                walk_body(child)
            end
        end
    end
    walk_body(dialog)
    local body = table.concat(texts, "\n")
    expect(body:find("Clean data from src?", 1, true) ~= nil, "modal title text missing: " .. body)
    expect(body:find("EPUB", 1, true) ~= nil, "modal does not name EPUB files: " .. body)
    expect(play_icons >= 1, "modal lines missing play icon prefix")
    find_button(dialog, "Delete").callback()
    UIManager:flush()
    local fh = io.open(tmpbase .. "/src/big.epub", "r")
    expect(fh == nil, "src epub still present after confirm")
    if fh then fh:close() end
    local refreshed = inst.screen_widget
    expect(refreshed ~= nil and refreshed.items ~= nil, "usage screen not refreshed after delete")
    local src_after
    for _, item in ipairs(refreshed.items) do
        if item.title == "src" then
            src_after = item
        end
    end
    expect(src_after ~= nil and src_after.meta ~= nil and src_after.meta:find("0 articles", 1, true) ~= nil,
        "cleaned src row should remain at zero, got: " .. tostring(src_after and src_after.meta))
    return true
end)

check("storage screen close goes home in one tap, chevron back goes to settings", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:showSettings()
    inst.settings_widget.items[5].callback()
    UIManager:flush()
    local storage_screen = inst.settings_widget
    expect(storage_screen ~= nil and storage_screen.items ~= nil
        and storage_screen.items[1].title == "Feeds usage", "storage screen missing")
    storage_screen.on_close()
    UIManager:flush()
    expect(inst.settings_widget == nil, "storage close did not dismiss the storage screen")
    expect(inst.screen_widget ~= nil, "storage close did not land on AlfaFeed home")
    inst:showSettings()
    inst.settings_widget.items[5].callback()
    UIManager:flush()
    local again = inst.settings_widget
    expect(again ~= nil and again.on_back ~= nil, "storage chevron back handler missing")
    again.on_back()
    UIManager:flush()
    expect(inst.settings_widget ~= nil and inst.settings_widget.items ~= nil
        and inst.settings_widget.items[1].title == "Article expiration",
        "chevron back did not land on the main settings list")
    return true
end)

check("news screen onShow requests ui refresh not full", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:makeScreen("t", {})
    local top = inst.screen_widget
    expect(top ~= nil, "screen missing")
    local mode = nil
    local orig_set_dirty = UIManager.setDirty
    UIManager.setDirty = function(_, _, fn)
        if fn then
            mode = fn()
        end
    end
    top:onShow()
    UIManager.setDirty = orig_set_dirty
    expect(mode == "ui", "onShow dirty mode=" .. tostring(mode))
    return true
end)

check("read-state sync rebuilds screen only when articles were marked", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.settings = {
        readSetting = function() return {} end,
        saveSetting = function() end,
        flush = function() end,
    }
    inst:makeScreen("t", {})
    local before = inst.screen_widget
    expect(before ~= nil, "screen missing")
    inst.loadSyncPlugin = function()
        return {
            sync_read_state = function() return { read_paths = {}, read_marked = 0 } end,
            cache = {},
            sources = {},
        }
    end
    inst:_runReadStateSync()
    UIManager:flush()
    expect(inst.screen_widget == before, "screen rebuilt with read_marked=0")
    inst.loadSyncPlugin = function()
        return {
            sync_read_state = function() return { read_paths = {}, read_marked = 2 } end,
            cache = {},
            sources = {},
        }
    end
    inst:_runReadStateSync()
    UIManager:flush()
    expect(inst.screen_widget ~= before, "screen not rebuilt with read_marked=2")
    return true
end)

local function visible_row_titles(root)
    local titles = {}
    local seen = {}
    local function walk(node)
        if type(node) ~= "table" or seen[node] then
            return
        end
        seen[node] = true
        if type(node.title) == "string" and type(node.onTap) == "function" then
            table.insert(titles, node.title)
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                walk(child)
            end
        end
    end
    walk(root)
    return titles
end

local function tree_texts(root)
    local out = {}
    local seen = {}
    local function walk(node)
        if type(node) ~= "table" or seen[node] then
            return
        end
        seen[node] = true
        if type(node.text) == "string" then
            table.insert(out, node.text)
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                walk(child)
            end
        end
    end
    walk(root)
    return out
end

check("option screen paginates long lists with pager and swipe", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local items = {}
    for i = 1, 60 do
        items[i] = { name = "Feed" .. i }
    end
    inst:_showOptionScreen("Feed filtering", items)
    local scr = inst._option_screen
    expect(scr ~= nil, "option screen missing")
    expect(scr._pages ~= nil and scr._pages > 1, "pages=" .. tostring(scr._pages))
    local titles = visible_row_titles(scr)
    expect(#titles == scr._page_size,
        "first page rows=" .. #titles .. " page_size=" .. tostring(scr._page_size))
    expect(titles[1] == "Feed1", "first row=" .. tostring(titles[1]))
    local texts = tree_texts(scr)
    local pager_found = false
    for _, t in ipairs(texts) do
        if t == "1 / " .. scr._pages then
            pager_found = true
        end
    end
    expect(pager_found, "pager indicator missing")
    scr:_goto_page(2)
    UIManager:flush()
    titles = visible_row_titles(scr)
    expect(titles[1] == "Feed" .. (scr._page_size + 1),
        "page2 first row=" .. tostring(titles[1]))
    scr:onSwipe(nil, { direction = "west" })
    UIManager:flush()
    titles = visible_row_titles(scr)
    expect(titles[1] == "Feed" .. (scr._page_size * 2 + 1) or scr._page == scr._pages,
        "swipe west did not advance: first=" .. tostring(titles[1]) .. " page=" .. tostring(scr._page))
    scr:onSwipe(nil, { direction = "east" })
    UIManager:flush()
    titles = visible_row_titles(scr)
    expect(titles[1] == "Feed" .. (scr._page_size + 1),
        "swipe east did not go back: first=" .. tostring(titles[1]))
    return true
end)

check("option screen tap on later page moves check and stays", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    local items = {}
    for i = 1, 30 do
        items[i] = { name = "Feed" .. i }
    end
    inst:_showOptionScreen("Feed filtering", items)
    local scr = inst._option_screen
    scr:_goto_page(2)
    UIManager:flush()
    local target_title = "Feed" .. (scr._page_size + 1)
    local target
    local seen = {}
    local function walk(node)
        if type(node) ~= "table" or seen[node] or target then
            return
        end
        seen[node] = true
        if node.title == target_title and type(node.on_tap) == "function" then
            target = node
            return
        end
        for _, child in pairs(node) do
            if type(child) == "table" then
                walk(child)
            end
        end
    end
    walk(scr)
    expect(target ~= nil, "page2 row missing: " .. target_title)
    target.on_tap()
    UIManager:flush()
    expect(target.right_icon == "check", "tapped row not checked: " .. tostring(target.right_icon))
    expect(inst._option_screen == scr, "option screen closed after tap")
    return true
end)

check("option screen single page renders all rows without pager", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst:_showOptionScreen("View", { { name = "List" }, { name = "Blog cards" } })
    local scr = inst._option_screen
    expect(scr ~= nil and scr._pages == 1, "single page expected, pages=" .. tostring(scr and scr._pages))
    local titles = visible_row_titles(scr)
    expect(#titles == 2 and titles[1] == "List" and titles[2] == "Blog cards",
        "single page rows=" .. table.concat(titles, ","))
    return true
end)

check("search results preserve home navbar and footer layering", function()
    UIManager:reset()
    local inst = new_instance(bfile)
    inst.path = script_dir .. "/.."
    inst.collectAllArticles = function()
        return {
            { kind = "article", title = "Google AI Blog post one", source = "Google AI Blog", path = bfile, meta = "Google AI Blog", snippet = "" },
            { kind = "article", title = "Google AI Blog post two", source = "Google AI Blog", path = bfile, meta = "Google AI Blog", snippet = "" },
            { kind = "article", title = "Unrelated post", source = "Other Blog", path = bfile, meta = "Other Blog", snippet = "" },
        }
    end
    inst:showSearchResults("google")
    local scr = inst.screen_widget
    expect(scr ~= nil, "search screen missing")
    expect(scr.footer_filter == true, "search screen footer_filter=" .. tostring(scr.footer_filter))
    expect(scr.footer_widgets ~= nil and scr.footer_widgets.filter ~= nil, "search footer filter widget missing")
    local texts = tree_texts(scr)
    local label_found = false
    for _, t in ipairs(texts) do
        if t == "Search: google (2)" then
            label_found = true
        end
    end
    expect(label_found, "search footer label missing")
    local titles_found = {}
    for _, t in ipairs(texts) do
        titles_found[t] = true
    end
    expect(titles_found["Google AI Blog post one"] and titles_found["Google AI Blog post two"],
        "search result titles missing")
    expect(not titles_found["Unrelated post"], "unfiltered article leaked into search results")
    return true
end)

check("ui modules load standalone and expose widgets", function()
    local covers = dofile(script_dir .. "/../ui/covers.lua")
    expect(type(covers.makeImage) == "function", "covers.makeImage missing")
    expect(type(covers.epubCoverImage) == "function", "covers.epubCoverImage missing")
    expect(type(covers.findSidecarImage) == "function", "covers.findSidecarImage missing")
    expect(type(covers.ensureItemCover) == "function", "covers.ensureItemCover missing")
    local row_mod = dofile(script_dir .. "/../ui/row.lua")
    expect(type(row_mod.Row) == "table" and type(row_mod.Row.init) == "function", "row.Row missing")
    local nav = dofile(script_dir .. "/../ui/nav.lua")
    expect(type(nav.fileIcon) == "function" and type(nav.iconBtn) == "function"
        and type(nav.buildNavBar) == "function", "nav exports missing")
    local srow = dofile(script_dir .. "/../ui/settings_row.lua")
    expect(type(srow.SettingsRow) == "table" and type(srow.SettingsRow.init) == "function", "settings_row missing")
    return true
end)

check("screens modules load standalone and attach", function()
    local modals = dofile(script_dir .. "/../screens/modals.lua")
    expect(type(modals.show_modal) == "function", "modals.show_modal missing")
    expect(type(modals.close_modal) == "function", "modals.close_modal missing")
    expect(type(modals.modal_row) == "function", "modals.modal_row missing")
    local news = dofile(script_dir .. "/../screens/news.lua")
    expect(type(news.NewsScreen) == "table" and type(news.NewsScreen.build) == "function", "news.NewsScreen missing")
    local fake = {}
    assert(loadfile(script_dir .. "/../screens/filters.lua"))(fake)
    for _, name in ipairs({ "showSources", "showAllArticles", "showSearchResults", "openSearch", "_showOptionScreen", "openViewFilterDialog" }) do
        expect(type(fake[name]) == "function", "filters." .. name .. " missing")
    end
    return true
end)

check("settings module loads standalone and attaches", function()
    local fake = {}
    local ret = assert(loadfile(script_dir .. "/../screens/settings.lua"))(fake)
    expect(type(ret) == "table" and type(ret.SettingsScreen) == "table", "settings.SettingsScreen missing")
    for _, name in ipairs({ "showSettings", "showServersList", "showServerAccount", "_testServerConnection",
        "showStorage", "showStorageUsage", "_storageUsageBack", "confirmCleanSource", "confirmCleanCache" }) do
        expect(type(fake[name]) == "function", "settings." .. name .. " missing")
    end
    return true
end)

check("feed screen modules load standalone and attach", function()
    local feed_form = dofile(script_dir .. "/../screens/feed_form.lua")
    expect(type(feed_form.FeedFormScreen) == "table" and type(feed_form.FeedFormScreen.build) == "function",
        "feed_form.FeedFormScreen missing")
    local fake = {}
    assert(loadfile(script_dir .. "/../screens/source_editor.lua"))(fake)
    expect(type(fake.openSourceEditor) == "function", "source_editor.openSourceEditor missing")
    local fake2 = {}
    assert(loadfile(script_dir .. "/../screens/server_picker.lua"))(fake2)
    expect(type(fake2._pickServerFeed) == "function", "server_picker._pickServerFeed missing")
    local fake3 = {}
    assert(loadfile(script_dir .. "/../screens/feed_manager.lua"))(fake3)
    expect(type(fake3.showFeedManager) == "function", "feed_manager.showFeedManager missing")
    local fake4 = {}
    assert(loadfile(script_dir .. "/../screens/add_feed.lua"))(fake4)
    for _, name in ipairs({ "_showAddFeedChooser", "_openServerPicker", "_pickServerFeedForAdd", "_pickOpmlFile", "_confirmImportOpml" }) do
        expect(type(fake4[name]) == "function", "add_feed." .. name .. " missing")
    end
    return true
end)

check("core modules load standalone and attach", function()
    local fake = {}
    assert(loadfile(script_dir .. "/../core/articles.lua"))(fake)
    for _, name in ipairs({ "loadCategoryMap", "saveCategoryMap", "saveCategoryForSource", "_openedArticlePaths",
        "_markArticleOpened", "_applyReadPaths", "categoryForSource", "sourceDisplayFlags", "availableCategories",
        "itemMatchesFilter", "filterLabel", "listSources", "_readingTimeLabel", "collectArticles",
        "_clearRandomOrder", "collectAllArticles" }) do
        expect(type(fake[name]) == "function", "articles." .. name .. " missing")
    end
    local fake2 = {}
    assert(loadfile(script_dir .. "/../core/server_account.lua"))(fake2)
    for _, name in ipairs({ "_diskServerTrio", "_refreshServerAccount", "_tcp_connect", "_hostReachable", "_serverAccount" }) do
        expect(type(fake2[name]) == "function", "server_account." .. name .. " missing")
    end
    local fake3 = {}
    assert(loadfile(script_dir .. "/../core/readstate.lua"))(fake3)
    for _, name in ipairs({ "_networkOnline", "_runReadStateSync", "_flushPendingReadMarks", "_scheduleReadStateSync", "onNetworkConnected" }) do
        expect(type(fake3[name]) == "function", "readstate." .. name .. " missing")
    end
    local fake4 = {}
    assert(loadfile(script_dir .. "/../core/sync_ui.lua"))(fake4)
    expect(type(fake4.syncNow) == "function", "sync_ui.syncNow missing")
    local fake5 = {}
    assert(loadfile(script_dir .. "/../screens/article_end.lua"))(fake5)
    for _, name in ipairs({ "isNewsEpub", "neighborArticlePaths", "nextArticlePath", "prevArticlePath",
        "backToNewsList", "closeEndDocumentWidgets", "showEndOfArticleDialog", "onEndOfBook", "openArticle",
        "openFolderInFM", "showArticleActions", "confirmDelete" }) do
        expect(type(fake5[name]) == "function", "article_end." .. name .. " missing")
    end
    return true
end)

print(string.format("passes=%d failures=%d", passes, failures))
os.execute("rm -rf " .. tmpbase)
if failures > 0 then os.exit(1) end
