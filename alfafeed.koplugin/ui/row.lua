local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local util = require("util")

local Screen = Device.screen

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local covers = dofile(plugin_dir .. "/covers.lua")
local makeImage = covers.makeImage

local Row = InputContainer:extend{
    width = nil,
    height = nil,
    item = nil,
    on_tap = nil,
    on_hold = nil,
    show_image = false,
    icons_dir = nil,
}

function Row:init()
    self.dimen = Geom:new{ w = self.width, h = self.height }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
    }
    local inner_w = self.width - 2*Size.padding.large
    local left_w = 0
    local left_widget
    if self.show_image then
        left_w = math.floor(self.height * 0.78)
        local img = self.item and self.item.image_path and makeImage(self.item.image_path, left_w, left_w) or nil
        if not img and self.icons_dir then
            img = makeImage(self.icons_dir .. "/dummy-cover.svg", left_w, left_w)
        end
        if img then
            left_widget = FrameContainer:new{
                padding = 0,
                bordersize = 1,
                color = Blitbuffer.COLOR_GRAY,
                background = Blitbuffer.COLOR_WHITE,
                CenterContainer:new{
                    dimen = Geom:new{ w = left_w, h = left_w },
                    img,
                }
            }
        else
            left_w = 0
        end
    end

    if not left_widget and self.item and self.item.badge_icon then
        local iw = math.floor(self.height * 0.45)
        left_w = iw
        left_widget = CenterContainer:new{
            dimen = Geom:new{ w = iw, h = self.height },
            IconWidget:new{ icon = self.item.badge_icon, width = iw, height = iw, alpha = true },
        }
    elseif not left_widget and self.item and self.item.icon_path then
        local iw = math.floor(self.height * 0.45)
        local img = makeImage(self.item.icon_path, iw, iw)
        if img then
            left_w = iw
            left_widget = CenterContainer:new{ dimen = Geom:new{ w = iw, h = self.height }, img }
        end
    end

    local badge_widget
    local badge_w = 0
    if self.item and self.item.kind == "article" then
        local opened = self.item.opened == true
        local badge_icon_size = math.floor(math.min(self.height * 0.42, Screen:scaleBySize(30)))
        badge_w = badge_icon_size + 2 * Size.padding.large
        local icon_file = self.icons_dir and (self.icons_dir .. "/" .. (opened and "mail-open.svg" or "mail-closed.svg"))
        local icon_widget = icon_file and makeImage(icon_file, badge_icon_size, badge_icon_size)
        if not icon_widget then
            icon_widget = IconWidget:new{
                icon = opened and "book.opened" or "bookmark",
                width = badge_icon_size,
                height = badge_icon_size,
                alpha = true,
            }
        end
        badge_widget = CenterContainer:new{
            dimen = Geom:new{ w = badge_w, h = self.height },
            FrameContainer:new{
                padding = Size.padding.small,
                bordersize = 1,
                color = Blitbuffer.COLOR_DARK_GRAY,
                background = opened and Blitbuffer.COLOR_LIGHT_GRAY or Blitbuffer.COLOR_WHITE,
                radius = math.max(1, math.floor(badge_icon_size / 2)),
                icon_widget,
            },
        }
    end

    local text_w = inner_w - (left_w > 0 and (left_w + Size.padding.large) or 0) - (badge_w > 0 and (badge_w + Size.padding.large) or 0)
    local title = (self.item and not self.item.hide_title and self.item.title) or ""
    local meta = (self.item and self.item.meta) or ""
    local snippet = (self.item and not self.item.hide_snippet and self.item.snippet) or ""

    local title_face = Font:getFace("smallinfofontbold", 18)
    local meta_face = Font:getFace("xx_smallinfofont", 14)
    local snip_face = Font:getFace("x_smallinfofont", 15)

    local title_h = math.floor(title_face.size * 2 * 1.3)
    local meta_h = math.floor(meta_face.size * 1.3)
    local text_group
    if self.show_image then
        local snip_max = self.height - title_h - meta_h - 2 * Size.span.vertical_large - 2 * Size.padding.small - Size.line.thin
        local snip_h = math.max(math.floor(snip_face.size * 1.3), math.min(snip_max, math.floor(snip_face.size * 1.3 * 3)))
        local children = {
            align = "left",
            TextBoxWidget:new{ text = title, face = title_face, width = text_w, height = title_h, line_height = 0.3 },
            VerticalSpan:new{ height = Size.span.vertical_large },
            TextWidget:new{ text = util.getSafeFilename(meta, meta), face = meta_face, max_width = text_w, truncate_left = false },
        }
        if snippet ~= "" then
            table.insert(children, VerticalSpan:new{ height = Size.span.vertical_large })
            table.insert(children, TextBoxWidget:new{ text = snippet, face = snip_face, width = text_w, height = snip_h, line_height = 0.25 })
        end
        text_group = VerticalGroup:new(children)
    else
        text_group = VerticalGroup:new{
            align = "left",
            TextWidget:new{ text = title, face = title_face, max_width = text_w },
            TextWidget:new{ text = meta, face = meta_face, max_width = text_w },
        }
    end

    local row_children = { align = "top" }
    if left_widget then
        table.insert(row_children, left_widget)
        table.insert(row_children, HorizontalSpan:new{ width = Size.padding.large })
    end
    table.insert(row_children, LeftContainer:new{ dimen = Geom:new{ w = text_w, h = self.height - 2*Size.padding.small }, text_group })
    if badge_widget then
        table.insert(row_children, HorizontalSpan:new{ width = Size.padding.large })
        table.insert(row_children, badge_widget)
    end
    local row = HorizontalGroup:new(row_children)

    self[1] = FrameContainer:new{
        padding = Size.padding.small,
        padding_left = Size.padding.large,
        padding_right = Size.padding.large,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            row,
            LineWidget:new{ dimen = Geom:new{ w = self.width - 2*Size.padding.large, h = Size.line.thin }, background = Blitbuffer.COLOR_LIGHT_GRAY },
        }
    }
end

function Row:onTap(_, ges)
    if ges and ges.pos and self.dimen and self.dimen:contains(ges.pos) then
        if self.on_tap then self.on_tap() end
        return true
    end
end

function Row:onHold(_, ges)
    if ges and ges.pos and self.dimen and self.dimen:contains(ges.pos) then
        if self.on_hold then self.on_hold() end
        return true
    end
end

return {
    Row = Row,
}
