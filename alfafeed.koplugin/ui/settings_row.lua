local Blitbuffer = require("ffi/blitbuffer")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local nav = dofile(plugin_dir .. "/nav.lua")
local fileIcon = nav.fileIcon

local SettingsRow = InputContainer:extend{
    width = nil,
    height = nil,
    icon = nil,
    title = "",
    on_tap = nil,
    right_icon = nil,
}

function SettingsRow:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
    }
    local icon_size = math.floor(self.height * 0.45)
    local text_w = self.width - icon_size * 2 - Size.padding.large * 4
    self[1] = FrameContainer:new{
        padding = Size.padding.small,
        padding_left = Size.padding.large,
        padding_right = Size.padding.large,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            HorizontalGroup:new{
                align = "center",
                (self.icon and fileIcon(self.icon, icon_size, icon_size, self.show_parent and self.show_parent.path))
                    or HorizontalSpan:new{ width = icon_size },
                HorizontalSpan:new{ width = Size.padding.large },
                LeftContainer:new{
                    dimen = Geom:new{ w = text_w, h = self.height },
                    TextWidget:new{
                        text = self.title,
                        face = Font:getFace("cfont", 20),
                        max_width = text_w,
                    },
                },
                HorizontalSpan:new{ width = Size.padding.large },
                (self.right_icon and IconWidget:new{
                    icon = self.right_icon, width = icon_size, height = icon_size, alpha = true,
                }) or (self.right_icon == false and HorizontalSpan:new{ width = icon_size })
                    or IconWidget:new{ icon = "chevron.right", width = icon_size, height = icon_size, alpha = true },
            },
            LineWidget:new{
                dimen = Geom:new{ w = self.width - 2 * Size.padding.large, h = Size.line.thin },
                background = Blitbuffer.COLOR_LIGHT_GRAY,
            },
        },
    }
end

function SettingsRow:onTap(_, ges)
    if ges and ges.pos and self.dimen and self.dimen:contains(ges.pos) then
        if self.on_tap then self.on_tap() end
        return true
    end
end

return {
    SettingsRow = SettingsRow,
}
