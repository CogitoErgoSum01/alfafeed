local AlfaFeed = ...

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local RightContainer = require("ui/widget/container/rightcontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LineWidget = require("ui/widget/linewidget")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local modals = dofile(plugin_dir .. "/modals.lua")
local nav = dofile(plugin_dir .. "/../ui/nav.lua")
local settings_row_mod = dofile(plugin_dir .. "/../ui/settings_row.lua")
local snippets = dofile(plugin_dir .. "/../util/snippets.lua")
local order = dofile(plugin_dir .. "/../util/order.lua")
local show_modal = modals.show_modal
local buildNavBar = nav.buildNavBar
local iconBtn = nav.iconBtn
local SettingsRow = settings_row_mod.SettingsRow
local contains = snippets.contains
local ensureItemSnippet = snippets.ensureItemSnippet
local normalize_order_by = order.normalize_order_by

function AlfaFeed:showSources(keep_stack)
    if not keep_stack then self.nav_stack = {{kind="sources"}} end
    return self:showAllArticles()
end

function AlfaFeed:showAllArticles(keep_stack)
    if not keep_stack then self.nav_stack = {{kind="all"}} end
    local items = self:collectAllArticles()
    self:makeScreen("", items, { footer_count = #items, footer_filter = true })
end

function AlfaFeed:showSearchResults(query, keep_stack)
    if not keep_stack then self.nav_stack = {{kind="search", query=query}} end
    local all = self:collectAllArticles(false)
    local items = {}
    for idx_, it in ipairs(all) do
        if contains(it.title, query) or contains(it.source, query) or contains(ensureItemSnippet(it), query) then
            table.insert(items, it)
        end
    end
    local q = query
    if #q > 20 then q = q:sub(1, 20) .. "…" end
    self:makeScreen("", items, { footer_filter = true, footer_text = T(_("Search: %1 (%2)"), q, #items) })
end

function AlfaFeed:openSearch()
    local dialog
    dialog = InputDialog:new{
        title = _("Search news"),
        input = self.search_query or "",
        buttons = {
            {
                { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
                { text = _("Search"), is_enter_default = true, callback = function()
                    local q = dialog:getInputText() or ""
                    UIManager:close(dialog)
                    self.search_query = q
                    self:push({kind="search", query=q})
                end },
            },
        },
    }
    show_modal(dialog)
    dialog:onShowKeyboard()
end

function AlfaFeed:_showOptionScreen(title, items_or_builder)
    if self._option_screen then
        return self._option_screen
    end
    local items = type(items_or_builder) == "function" and items_or_builder() or items_or_builder
    local screen
    local function pop_to_filters()
        if screen then
            UIManager:close(screen)
        end
        if self._option_screen == screen then
            self._option_screen = nil
        end
        if self.filters_widget then
            UIManager:setDirty(self.filters_widget, "full")
        end
        return true
    end
    local function pop_to_home()
        if screen then
            UIManager:close(screen)
        end
        if self._option_screen == screen then
            self._option_screen = nil
        end
        if self.filters_widget then
            UIManager:close(self.filters_widget)
            self.filters_widget = nil
            self._filter_dialog = nil
        end
        self:refresh()
        return true
    end
    local row_h = Size.item.height_large
    local icon_size = math.floor(row_h * 0.45)
    local rows = {}
    for idx_, item in ipairs(items or {}) do
        local row_item = item
        local tapped_idx = idx_
        table.insert(rows, SettingsRow:new{
            width = Screen:getWidth(),
            height = row_h,
            icon = row_item.icon,
            title = row_item.name,
            right_icon = row_item.right_icon,
            show_parent = self,
            on_tap = function()
                if row_item.callback then
                    row_item.callback()
                end
                for i, row in ipairs(rows) do
                    row.right_icon = i == tapped_idx and "check" or false
                    local group = row[1] and row[1][1] and row[1][1][1]
                    if group then
                        group[5] = i == tapped_idx
                            and IconWidget:new{ icon = "check", width = icon_size, height = icon_size, alpha = true }
                            or HorizontalSpan:new{ width = icon_size }
                        if group.resetLayout then
                            group:resetLayout()
                        end
                    end
                end
                if screen then
                    UIManager:setDirty(screen, "full")
                end
                return true
            end,
        })
    end
    local top_bar = buildNavBar({
        width = Screen:getWidth(),
        title = title,
        title_face = "cfont",
        title_size = 22,
        show_parent = self,
        left = {
            { icon = "chevron.left", callback = pop_to_filters },
        },
        right = {
            { icon = "close", id = "close", callback = pop_to_home },
        },
    })
    local sep = LineWidget:new{
        dimen = Geom:new{ w = Screen:getWidth(), h = Size.line.medium },
        background = Blitbuffer.COLOR_DARK_GRAY,
    }
    local btn_size = Size.item.height_default
    local pager_probe = TextWidget:new{ text = "1 / 1", face = Font:getFace("smallinfofont") }
    local footer_h = math.max(btn_size, pager_probe:getSize().h) + Size.padding.small * 2
    local avail_h = Screen:getHeight() - top_bar:getSize().h - sep:getSize().h
    local page_size = math.max(1, math.floor(avail_h / row_h))
    local pages = math.max(1, math.ceil(#rows / page_size))
    if pages > 1 then
        page_size = math.max(1, math.floor((avail_h - footer_h) / row_h))
        pages = math.max(1, math.ceil(#rows / page_size))
    end
    local body_h = avail_h - (pages > 1 and footer_h or 0)
    local TopContainer = require("ui/widget/container/topcontainer")
    local body = TopContainer:new{
        dimen = Geom:new{ w = Screen:getWidth(), h = body_h },
        WidgetContainer:new{ VerticalGroup:new{} },
    }
    local pager_text
    local content_children = { top_bar, sep, body }
    local content_group
    local function show_page(p)
        local current = (screen and screen._page) or 1
        p = math.min(math.max(1, p or current), pages)
        if screen then
            screen._page = p
        end
        local first = (p - 1) * page_size + 1
        local last = math.min(#rows, p * page_size)
        local slice = {}
        for i = first, last do
            table.insert(slice, rows[i])
        end
        body[1][1] = VerticalGroup:new(slice)
        if body[1].resetLayout then
            body[1]:resetLayout()
        end
        if content_group and content_group.resetLayout then
            content_group:resetLayout()
        end
        if pager_text then
            pager_text.text = p .. " / " .. pages
        end
        if screen then
            UIManager:setDirty(screen, "full")
        end
    end
    if pages > 1 then
        local pad = Size.padding.large
        pager_text = TextWidget:new{ text = "1 / " .. pages, face = Font:getFace("smallinfofont") }
        local pager_group = HorizontalGroup:new{
            align = "center",
            iconBtn("chevron.left", function() show_page((screen and screen._page or 1) - 1) end, self),
            HorizontalSpan:new{ width = pad },
            pager_text,
            HorizontalSpan:new{ width = pad },
            iconBtn("chevron.right", function() show_page((screen and screen._page or 1) + 1) end, self),
        }
        local side_w = math.max(btn_size, pager_group:getSize().w)
        local inner_w = Screen:getWidth() - pad * 2
        local footer_inner = HorizontalGroup:new{
            LeftContainer:new{
                dimen = Geom:new{ w = side_w, h = footer_h },
                HorizontalSpan:new{ width = btn_size },
            },
            CenterContainer:new{
                dimen = Geom:new{ w = inner_w - side_w * 2, h = footer_h },
                pager_group,
            },
            RightContainer:new{
                dimen = Geom:new{ w = side_w, h = footer_h },
                HorizontalSpan:new{ width = btn_size },
            },
        }
        table.insert(content_children, FrameContainer:new{
            padding = Size.padding.small,
            padding_left = pad,
            padding_right = pad,
            bordersize = 0,
            background = Blitbuffer.COLOR_WHITE,
            footer_inner,
        })
    end
    content_group = VerticalGroup:new(content_children)
    screen = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() },
        covers_fullscreen = true,
        ges_events = {
            Swipe = { GestureRange:new{
                ges = "swipe",
                range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() },
            } },
        },
        FrameContainer:new{
            padding = 0,
            bordersize = 0,
            background = Blitbuffer.COLOR_WHITE,
            width = Screen:getWidth(),
            height = Screen:getHeight(),
            content_group,
        },
    }
    screen._page = 1
    screen._pages = pages
    screen._page_size = page_size
    screen._goto_page = function(_, p) show_page(p) end
    screen.onSwipe = function(_, _, ges)
        local direction = ges and ges.direction
        if direction == "west" or direction == "southwest" then
            show_page(screen._page + 1)
            return true
        end
        if direction == "east" or direction == "northeast" then
            show_page(screen._page - 1)
            return true
        end
    end
    show_page(1)
    screen._alfafeed_option_screen = true
    self._option_screen = screen
    UIManager:show(screen)
    return screen
end

function AlfaFeed:openViewFilterDialog()
    local stack = UIManager._window_stack or {}
    for idx_ = #stack, 1, -1 do
        local widget = stack[idx_].widget or stack[idx_]
        if widget and widget._alfafeed_filter_dialog then
            self._filter_dialog = widget
            self.filters_widget = widget
            return
        end
    end
    if self._filter_dialog then
        return
    end
    local dialog
    local frame_content
    local scroll_container
    local function close_filter_dialog()
        if dialog then
            UIManager:close(dialog)
        end
        if self._filter_dialog == dialog then
            self._filter_dialog = nil
        end
        if self.filters_widget == dialog then
            self.filters_widget = nil
        end
    end
    local function apply()
        close_filter_dialog()
        self:saveSettings()
        self:refresh()
    end
    local icon_size = Screen:scaleBySize(44)
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local dialog_w = screen_w
    local frame_padding = Size.padding.large
    local frame_border = Size.border.window or 2 or 2
    local row_w = dialog_w
    local row_h = Size.item.height_large
    local content_w = row_w - (ScrollableContainer.getScrollbarWidth and ScrollableContainer:getScrollbarWidth() or 0)
    local sep_h = Screen:scaleBySize(2)
    local buttontable_pad = Size.padding.buttontable or Size.padding.default
    local overhead_h = sep_h + 2 * frame_padding + 2 * frame_border + 2 * (Size.padding.default + Size.margin.default) + Screen:scaleBySize(2) + 2 * buttontable_pad + Screen:scaleBySize(24)
    local max_scroll_h = math.max(row_h * 2, screen_h - row_h - overhead_h)
        local top_bar, nav_close_widget, filters_nav_widgets = buildNavBar({
            width = screen_w,
            title = _("View & filters"),
            title_face = "cfont",
            title_size = 22,
            show_parent = self,
            left = {
                { icon = "chevron.left", callback = function()
                    close_filter_dialog()
                    self:refresh()
                end },
                { icon = "refresh", callback = function()
                    local ConfirmBox = require("ui/widget/confirmbox")
                    local confirm = ConfirmBox:new{
                        text = _("Reset view, filters and order to defaults?"),
                        ok_text = _("Reset"),
                        ok_callback = function()
                            self.active_filter = nil
                            self.order_by = "random"
                            self:_clearRandomOrder()
                            apply()
                        end,
                    }
                    show_modal(confirm)
                end },
            },
            right = {
                { icon = "close", id = "close", callback = function()
                    close_filter_dialog()
                    self:refresh()
                end },
            },
        })
        self._filters_nav_widgets = filters_nav_widgets
        self._filters_close_button = nav_close_widget
        local view_top_gap = VerticalSpan:new{ width = math.floor(row_h * 0.4) }
        view_top_gap._section_line = true
        local view_gap = VerticalSpan:new{ width = math.floor(row_h * 0.8) }
        view_gap._section_line = true
        local function enable_scroll(container)
            local range = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
            container.ges_events = {
                ScrollableTouch = { GestureRange:new{ ges = "touch", range = range } },
                ScrollableSwipe = { GestureRange:new{ ges = "swipe", range = range } },
                ScrollableHold = { GestureRange:new{ ges = "hold", range = range } },
                ScrollableHoldPan = { GestureRange:new{ ges = "hold_pan", range = range } },
                ScrollableHoldRelease = { GestureRange:new{ ges = "hold_release", range = range } },
                ScrollablePan = { GestureRange:new{ ges = "pan", range = range } },
                ScrollablePanRelease = { GestureRange:new{ ges = "pan_release", range = range } },
            }
        end
        local function build_scroll_children()
            local entries = {
                SettingsRow:new{
                    width = row_w, height = row_h, icon = "align.justify", title = _("View"), show_parent = self,
                    on_tap = function()
                        self:_showOptionScreen(_("View"), function()
                            return {
                            { name = _("List"), icon = "align.justify",
                              right_icon = self.view_mode == "list" and "check" or false,
                              callback = function()
                                  self.view_mode = "list"
                                  self:saveSettings()
                              end },
                            { name = _("Blog cards"), icon = "book.opened",
                              right_icon = self.view_mode == "blog" and "check" or false,
                              callback = function()
                                  self.view_mode = "blog"
                                  self:saveSettings()
                              end },
                            }
                        end)
                    end,
                },
                SettingsRow:new{
                    width = row_w, height = row_h, icon = "move.up", title = _("Order by"), show_parent = self,
                    on_tap = function()
                        local options = {
                            { "date_added", _("Date added") },
                            { "date_published", _("Date published") },
                            { "feed", _("Feed") },
                            { "name", _("Name") },
                            { "random", _("Random") },
                            { "read", _("Read") },
                            { "unread", _("Unread") },
                        }
                        local build_items = function()
                            local items = {}
                        for _, opt in ipairs(options) do
                            local row_value, row_label = opt[1], opt[2]
                            table.insert(items, {
                                name = row_label,
                                right_icon = normalize_order_by(self.order_by) == row_value and "check" or false,
                                callback = function()
                                    if row_value == "random" then
                                        self:_clearRandomOrder()
                                    end
                                    self.order_by = row_value
                                    self:saveSettings()
                                end,
                            })
                        end
                            return items
                        end
                        self:_showOptionScreen(_("Order by"), build_items)
                    end,
                },
                SettingsRow:new{
                    width = row_w, height = row_h, icon = "funnel", title = _("Feed filtering"), show_parent = self,
                    on_tap = function()
                        local active_src = nil
                        if self.active_filter and self.active_filter.kind == "source" then
                            active_src = self.active_filter.value
                        end
                        local build_items = function()
                            local items = {
                            { name = _("All feeds"),
                              right_icon = active_src == nil and "check" or false,
                              callback = function()
                                  self.active_filter = nil
                                  self:saveSettings()
                              end },
                        }
                        for _, src in ipairs(self:listSources()) do
                            local row_value = src.name
                            table.insert(items, {
                                name = row_value, icon = "book.opened",
                                right_icon = active_src == row_value and "check" or false,
                                callback = function()
                                    self.active_filter = { kind = "source", value = row_value }
                                    self:saveSettings()
                                end,
                            })
                        end
                            return items
                        end
                        self:_showOptionScreen(_("Feed filtering"), build_items)
                    end,
                },
            }
            return entries, row_h * #entries
        end
        local initial_children, initial_content_h = build_scroll_children()
        scroll_container = ScrollableContainer:new{
            dimen = Geom:new{ w = row_w, h = math.min(initial_content_h, max_scroll_h) },
            VerticalGroup:new(initial_children),
        }
        enable_scroll(scroll_container)
        frame_content = VerticalGroup:new{
            top_bar,
            LineWidget:new{
                dimen = Geom:new{ w = row_w, h = sep_h },
                background = Blitbuffer.COLOR_GRAY,
            },
            scroll_container,
        }
        dialog = InputContainer:new{
            dimen = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h },
            covers_fullscreen = true,
            FrameContainer:new{
                padding = 0,
                bordersize = 0,
                background = Blitbuffer.COLOR_WHITE,
                width = screen_w,
                height = screen_h,
                frame_content,
            },
        }
        self._filter_dialog = dialog
        dialog._alfafeed_filter_dialog = true
        if self.screen_widget then
            UIManager:close(self.screen_widget)
            self.screen_widget = nil
        end
        self.filters_widget = dialog
        UIManager:show(dialog)
    end
