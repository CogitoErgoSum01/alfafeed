local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local FocusManager = require("ui/widget/focusmanager")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local _ = require("gettext")
local Screen = Device.screen

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local nav = dofile(plugin_dir .. "/../ui/nav.lua")
local buildNavBar = nav.buildNavBar

local FeedFormScreen = FocusManager:extend{
    title = "",
    url_text = "",
    name_text = "",
    category_text = "",
    icon_text = nil,
    transport_text = "",
    enabled = true,
    fetch_images = true,
    on_back = nil,
    on_close = nil,
    on_toggle_enabled = nil,
    on_toggle_fetch_images = nil,
    on_advanced = nil,
    on_edit_url = nil,
    on_edit_name = nil,
    on_edit_category = nil,
    on_transport = nil,
    covers_fullscreen = true,
    show_parent = nil,
    selected = { x = 1, y = 1 },
}

function FeedFormScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:build()
end

function FeedFormScreen:build()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local pad = Size.padding.large
    local top_bar, close_widget, nav_widgets = buildNavBar({
        width = sw,
        title = self.title,
        show_parent = self,
        left = { { icon = "chevron.left", callback = function() if self.on_back then self.on_back() end end } },
        right = {
            { icon = "close", id = "close", callback = function()
                if self.on_close then
                    self.on_close()
                end
            end },
        },
    })
    self.nav_widgets = nav_widgets
    self.close_button = close_widget
    local row_h = Size.item.height_large
    local inner_w = sw - 2 * pad
    local label_w = math.floor(inner_w * 0.42)
    local label_face = Font:getFace("cfont", 22)
    local value_face = Font:getFace("cfont", 20)
    local function tapRow(label_widget, on_tap)
        local row_dimen = Geom:new{ w = inner_w, h = row_h }
        local row = InputContainer:new{
            dimen = row_dimen,
            ges_events = { Tap = { GestureRange:new{ ges = "tap", range = row_dimen } } },
            CenterContainer:new{ dimen = Geom:new{ w = inner_w, h = row_h }, label_widget },
        }
        row.onTap = function()
            if on_tap then
                on_tap()
            end
        end
        return row
    end
    local function pillSwitch(checked, on_tap)
        local pill_h = math.max(Screen:scaleBySize(36), math.floor(row_h * 0.44))
        local dimen = Geom:new{ w = math.floor(pill_h * 1.9), h = pill_h }
        local switch = InputContainer:new{
            dimen = dimen,
            HorizontalSpan:new{ width = 1 },
            ges_events = { Tap = { GestureRange:new{ ges = "tap", range = dimen } } },
        }
        switch.checked = checked
        switch.onTap = function()
            if on_tap then
                on_tap()
            end
            return true
        end
        switch.paintTo = function(self, bb, x, y)
            InputContainer.paintTo(self, bb, x, y)
            local d = self.dimen
            local track = self.checked and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_LIGHT_GRAY
            bb:paintRoundedRect(d.x, d.y, d.w, d.h, track, math.floor(d.h / 2) - 1)
            local pad2 = math.max(2, math.floor(d.h * 0.12))
            local knob = d.h - 2 * pad2
            local kx = d.x + pad2
            if self.checked then
                kx = d.x + d.w - pad2 - knob
            end
            local knob_color = self.checked and Blitbuffer.COLOR_WHITE or Blitbuffer.COLOR_BLACK
            bb:paintRoundedRect(kx, d.y + pad2, knob, knob, knob_color, math.floor(knob / 2) - 1)
        end
        return switch
    end
    local function rowContent(label, right_widget)
        return HorizontalGroup:new{
            align = "center",
            LeftContainer:new{
                dimen = Geom:new{ w = label_w, h = row_h },
                TextWidget:new{ text = label, face = label_face },
            },
            RightContainer:new{
                dimen = Geom:new{ w = inner_w - label_w, h = row_h },
                right_widget,
            },
        }
    end
    local function chevronRight(value)
        local children = {}
        if value ~= nil and value ~= "" then
            table.insert(children, TextWidget:new{
                text = value,
                face = value_face,
                fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                max_width = inner_w - label_w - Screen:scaleBySize(64),
            })
            table.insert(children, HorizontalSpan:new{ width = Size.padding.default })
        end
        table.insert(children, IconWidget:new{ icon = "chevron.right", width = Screen:scaleBySize(48), height = Screen:scaleBySize(48), alpha = true })
        return HorizontalGroup:new{ align = "center", unpack(children) }
    end
    self.url_row = tapRow(rowContent(_("Feed URL"), chevronRight(self.url_text)), function()
        if self.on_edit_url then
            self.on_edit_url()
        end
    end)
    self.name_row = tapRow(rowContent(_("Name"), chevronRight(self.name_text)), function()
        if self.on_edit_name then
            self.on_edit_name()
        end
    end)
    self.category_row = tapRow(rowContent(_("Category"), chevronRight(self.category_text)), function()
        if self.on_edit_category then
            self.on_edit_category()
        end
    end)
    self.transport_row = tapRow(rowContent(_("Fetch via"), chevronRight(self.transport_text)), function()
        if self.on_transport then
            self.on_transport()
        end
    end)
    local icon_row = CenterContainer:new{
        dimen = Geom:new{ w = inner_w, h = row_h },
        rowContent(_("Icon"), TextWidget:new{
            text = self.icon_text or _("auto"),
            face = value_face,
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
            max_width = inner_w - label_w - Size.padding.large,
        }),
    }
    self.enabled_switch = pillSwitch(self.enabled, function()
        if self.on_toggle_enabled then
            self.on_toggle_enabled()
        end
    end)
    self.enabled_row = tapRow(rowContent(_("Enabled"), self.enabled_switch), function()
        if self.on_toggle_enabled then
            self.on_toggle_enabled()
        end
    end)
    self.fetch_switch = pillSwitch(self.fetch_images, function()
        if self.on_toggle_fetch_images then
            self.on_toggle_fetch_images()
        end
    end)
    self.fetch_row = tapRow(rowContent(_("Fetch images"), self.fetch_switch), function()
        if self.on_toggle_fetch_images then
            self.on_toggle_fetch_images()
        end
    end)
    self.advanced_row = tapRow(rowContent(_("Advanced…"), chevronRight(nil)), function()
        if self.on_advanced then
            self.on_advanced()
        end
    end)
    self.layout = { { self.url_row }, { self.name_row }, { self.category_row }, { self.transport_row }, { self.enabled_row }, { self.fetch_row }, { self.advanced_row } }
    local rows = { self.url_row, self.name_row, self.category_row, self.transport_row, icon_row, self.enabled_row, self.fetch_row, self.advanced_row }
    local rows_with_sep = {}
    for i, row in ipairs(rows) do
        if i > 1 then
            table.insert(rows_with_sep, LineWidget:new{
                dimen = Geom:new{ w = inner_w, h = Screen:scaleBySize(2) },
                background = Blitbuffer.COLOR_LIGHT_GRAY,
            })
        end
        table.insert(rows_with_sep, row)
    end
    local sep = LineWidget:new{
        dimen = Geom:new{ w = sw, h = Size.line.medium },
        background = Blitbuffer.COLOR_DARK_GRAY,
    }
    local body = FrameContainer:new{
        padding = 0,
        padding_left = pad,
        padding_right = pad,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new(rows_with_sep),
    }
    self[1] = FrameContainer:new{
        padding = 0,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = sw,
        height = sh,
        align = "top",
        VerticalGroup:new{
            top_bar,
            sep,
            body,
        },
    }
end

return {
    FeedFormScreen = FeedFormScreen,
}
