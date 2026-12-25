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
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local row_mod = dofile(plugin_dir .. "/../ui/row.lua")
local nav = dofile(plugin_dir .. "/../ui/nav.lua")
local covers = dofile(plugin_dir .. "/../ui/covers.lua")
local snippets = dofile(plugin_dir .. "/../util/snippets.lua")
local paging = dofile(plugin_dir .. "/../util/paging.lua")
local Row = row_mod.Row
local buildNavBar = nav.buildNavBar
local iconBtn = nav.iconBtn
local ensureItemCover = covers.ensureItemCover
local ensureItemSnippet = snippets.ensureItemSnippet
local wrap_page = paging.wrap_page

local NewsScreen = InputContainer:extend{
    title = "",
    items = nil,
    view_mode = "blog",
    on_home = nil,
    on_settings = nil,
    on_close = nil,
    on_search = nil,
    on_toggle_view = nil,
    on_filter = nil,
    on_sync = nil,
    navbar_left = nil,
    navbar_right = nil,
    footer_count = nil,
    footer_filter = nil,
    footer_text = nil,
    show_parent = nil,
}

function NewsScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self.ges_events = {
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self:build()
end

function NewsScreen:build()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local pad = Size.padding.large
    local btn_size = Size.item.height_default
    local TopContainer = require("ui/widget/container/topcontainer")

    local sync_action = { icon = "refresh", callback = function() if self.on_sync then self.on_sync() end end }
    local search_action = {
        icon = "appbar.search",
        callback = function() if self.on_search then self.on_search() end end,
    }
    local settings_action = {
        icon = "appbar.settings",
        callback = function() if self.on_settings then self.on_settings() end end,
    }
    local close_action = {
        icon = "close", id = "close",
        callback = function() if self.on_close then self.on_close() end end,
    }
    local default_right, center_actions
    if self.footer_filter then
        center_actions = { sync_action, search_action, settings_action }
        default_right = { close_action }
    else
        default_right = {
            sync_action,
            search_action,
            {
                icon = "funnel",
                callback = function() if self.on_filter then self.on_filter() end end,
            },
            settings_action,
            close_action,
        }
    end

    local nav_bar, nav_close, nav_widgets = buildNavBar({
        width = sw,
        title = self.title or "",
        show_parent = self,
        edge_w = self.footer_filter and Screen:scaleBySize(6) or nil,
        center_actions = center_actions,
        left = self.navbar_left or {
            { logo = self.logo_path, icon = "home", callback = function() if self.on_home then self.on_home() end end },
        },
        right = self.navbar_right or default_right,
    })
    self.nav_widgets = nav_widgets
    self.close_button = nav_close
    local top_bar = nav_bar


    local sep = LineWidget:new{ dimen = Geom:new{ w = sw, h = Size.line.medium }, background = Blitbuffer.COLOR_DARK_GRAY }

    local row_h = (self.view_mode == "blog") and math.floor(sh * 0.21) or Screen:scaleBySize(48)
    if self.compact_rows then
        row_h = math.min(row_h, Screen:scaleBySize(80))
    end
    local pager_probe = TextWidget:new{ text = "1 / 1", face = Font:getFace("smallinfofont") }
    local footer_h = math.max(btn_size, pager_probe:getSize().h) + Size.padding.small * 2
    local list_h = sh - top_bar:getSize().h - sep:getSize().h - footer_h
    local all_items = self.items or {}
    local page_size = math.max(1, math.floor(list_h / row_h))
    local pages = math.max(1, math.ceil(#all_items / page_size))
    self.pages = pages
    self.page = math.min(math.max(1, self.page or 1), pages)
    local first = (self.page - 1) * page_size + 1
    local last = math.min(#all_items, self.page * page_size)
    local rows = {}
    for idx_ = first, last do
        local item = all_items[idx_]
        if item.kind == "article" and item.path then
            ensureItemSnippet(item)
            if self.view_mode == "blog" and not item.hide_image then ensureItemCover(item) end
        end
        table.insert(rows, Row:new{
            width = sw,
            height = row_h,
            icons_dir = self.logo_path and (self.logo_path:match("^(.*)/[^/]+$") .. "/icons") or nil,
            item = item,
            show_image = (self.view_mode == "blog" and item.kind == "article"),
            on_tap = item.callback,
            on_hold = item.hold_callback,
        })
    end
    if #rows == 0 then
        rows[1] = CenterContainer:new{
            dimen = Geom:new{ w = sw, h = list_h },
            TextWidget:new{ text = _("No items"), face = Font:getFace("cfont", 20) },
        }
    end

    local pager_group = HorizontalGroup:new{
        align = "center",
        iconBtn("chevron.left", function() self:gotoPage(self.page - 1) end, self),
        HorizontalSpan:new{ width = pad },
        TextWidget:new{ text = self.page .. " / " .. pages, face = Font:getFace("smallinfofont") },
        HorizontalSpan:new{ width = pad },
        iconBtn("chevron.right", function() self:gotoPage(self.page + 1) end, self),
    }
    local count_widget, filter_widget
    local footer_inner = pager_group
    if self.footer_filter or self.footer_text then
        local footer_total = self.footer_count or #all_items
        count_widget = TextWidget:new{
            text = self.footer_text
                or (footer_total == 1 and _("1 article") or T(_("%1 articles"), footer_total)),
            face = Font:getFace("smallinfofont"),
        }
        filter_widget = self.footer_filter
            and iconBtn("funnel", function() if self.on_filter then self.on_filter() end end, self)
            or HorizontalSpan:new{ width = btn_size }
        local side_w = math.max(count_widget:getSize().w, btn_size)
        local inner_w = sw - pad * 2
        local left_section = LeftContainer:new{ dimen = Geom:new{ w = side_w, h = footer_h }, count_widget }
        local center_section = CenterContainer:new{
            dimen = Geom:new{ w = inner_w - side_w * 2, h = footer_h },
            pager_group,
        }
        local right_section = RightContainer:new{ dimen = Geom:new{ w = side_w, h = footer_h }, filter_widget }
        footer_inner = HorizontalGroup:new{ left_section, center_section, right_section }
        self._footer_left = left_section
        self._footer_center = center_section
        self._footer_right = right_section
    end
    self.footer_widgets = { count = count_widget, filter = filter_widget, pager = pager_group }

    local footer = FrameContainer:new{
        padding = Size.padding.small,
        padding_left = pad,
        padding_right = pad,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        footer_inner,
    }

    self[1] = FrameContainer:new{
        padding = 0,
        bordersize = 0,
        width = sw,
        height = sh,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            top_bar,
            sep,
            TopContainer:new{
                dimen = Geom:new{ w = sw, h = list_h },
                VerticalGroup:new(rows),
            },
            footer,
        }
    }
end

function NewsScreen:gotoPage(p)
    local pages = self.pages or 1
    if pages <= 1 then return end
    p = wrap_page(p, pages)
    if p == self.page then return end
    self.page = p
    self:build()
    UIManager:setDirty(self, function() return "full", self.dimen end)
end

function NewsScreen:onSwipe(_, ges)
    if ges.direction == "west" or ges.direction == "southwest" then
        self:gotoPage((self.page or 1) + 1)
        return true
    end
    if ges.direction == "east" or ges.direction == "northeast" then
        self:gotoPage((self.page or 1) - 1)
        return true
    end
end

function NewsScreen:onShowingReader()
    if self.on_close then self.on_close() end
    return true
end

function NewsScreen:onCloseWidget()
    UIManager:setDirty(nil, "full")
end

function NewsScreen:onShow()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

function NewsScreen:paintTo(bb, x, y)
    self.dimen.x = x
    self.dimen.y = y
    InputContainer.paintTo(self, bb, x, y)
end

return {
    NewsScreen = NewsScreen,
}
