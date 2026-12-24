local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local DataStorage = require("datastorage")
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
local IconButton = require("ui/widget/iconbutton")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")

local Screen = Device.screen

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local covers = dofile(plugin_dir .. "/covers.lua")
local makeImage = covers.makeImage

local function fileIcon(icon_name, w, h, base_path)
    local plugin_fallbacks = {
        refresh = "cre.render.reload",
        funnel = "appbar.menu",
        storage = "info",
        ["clean-cache"] = "cre.render.reload",
    }
    if plugin_fallbacks[icon_name] then
        local path = base_path and (base_path .. "/icons/" .. icon_name .. ".svg")
        local widget = path and makeImage(path, w, h)
        if widget then
            return widget
        end
        return IconWidget:new{ icon = plugin_fallbacks[icon_name], width = w, height = h, alpha = true }
    end
    return IconWidget:new{ icon = icon_name, width = w, height = h, alpha = true }
end

local function iconBtn(icon, cb, parent)
    local btn_size = Size.item.height_default
    if icon == "refresh" or icon == "funnel" then
        local base_path = parent and (parent.path or (parent.show_parent and parent.show_parent.path))
        if not base_path then
            base_path = DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin"
        end
        local dimen = Geom:new{ w = btn_size, h = btn_size }
        local widget = InputContainer:new{
            dimen = dimen,
            ges_events = { Tap = { GestureRange:new{ ges = "tap", range = dimen } } },
            fileIcon(icon, btn_size, btn_size, base_path),
        }
        widget.onTap = function()
            if cb then
                cb()
            end
            return true
        end
        return widget
    end
    return IconButton:new{ icon = icon, width = btn_size, height = btn_size, callback = cb, show_parent = parent }
end

local function buildNavBar(opts)
    local sw = opts.width
    local pad = Size.padding.large
    local top_h = Size.item.height_large + Size.padding.small
    local gap_w = Screen:scaleBySize(16)
    local center_gap_w = Screen:scaleBySize(30)
    local edge_w = opts.edge_w or Screen:scaleBySize(20)
    local dot_widgets = {}
    local function wrapCallback(action)
        return function()
            if action.callback then action.callback() end
        end
    end
    local function renderAction(action)
        if action.logo then
            local fh = io.open(action.logo, "r")
            if fh then
                fh:close()
                local logo_image = makeImage(action.logo, Size.item.height_large, Size.item.height_large)
                if logo_image then
                    local logo_dimen = Geom:new{ w = Size.item.height_large, h = Size.item.height_large }
                    local cb = wrapCallback(action)
                    local widget = InputContainer:new{
                        dimen = logo_dimen,
                        ges_events = { Tap = { GestureRange:new{ ges = "tap", range = logo_dimen } } },
                        logo_image,
                    }
                    widget.onTap = function(_, _, ges)
                        if ges and ges.pos and logo_dimen:contains(ges.pos) then
                            cb()
                            return true
                        end
                    end
                    return widget
                end
            end
            return iconBtn(action.icon or "home", wrapCallback(action), opts.show_parent)
        end
        if action.text then
            return Button:new{
                text = action.text,
                callback = wrapCallback(action),
                bordersize = 0,
                show_parent = opts.show_parent,
            }
        end
        return iconBtn(action.icon, wrapCallback(action), opts.show_parent)
    end
    local close_widget
    local function renderSide(actions, left_edge, right_edge, dot_separators)
        local children = {}
        local rendered = {}
        if left_edge then table.insert(children, HorizontalSpan:new{ width = edge_w }) end
        for idx_, action in ipairs(actions or {}) do
            if idx_ > 1 then
                if dot_separators then
                    table.insert(children, HorizontalSpan:new{ width = center_gap_w })
                    local dot = TextWidget:new{
                        text = "·",
                        face = Font:getFace("smallinfofont"),
                    }
                    table.insert(children, dot)
                    table.insert(dot_widgets, dot)
                    table.insert(children, HorizontalSpan:new{ width = center_gap_w })
                else
                    table.insert(children, HorizontalSpan:new{ width = gap_w })
                end
            end
            local widget = renderAction(action)
            table.insert(children, widget)
            table.insert(rendered, widget)
            if action.id == "close" then close_widget = widget end
        end
        if right_edge then table.insert(children, HorizontalSpan:new{ width = edge_w }) end
        children.align = "center"
        return HorizontalGroup:new(children), rendered
    end
    local left_group, left_widgets = renderSide(opts.left, true, false, false)
    local right_group, right_widgets = renderSide(opts.right, false, true, false)
    local side_w = math.max(left_group:getSize().w, right_group:getSize().w)
    local title_w = sw - side_w*2 - pad*2
    local title_widget = TextWidget:new{
        text = opts.title or "",
        face = Font:getFace(opts.title_face or "smallinfofontbold", opts.title_size),
        max_width = title_w,
    }
    local center_widget, center_widgets = title_widget, {}
    if opts.center_actions and #opts.center_actions > 0 then
        center_widget, center_widgets = renderSide(opts.center_actions, false, false, true)
    end
    local top_bar = FrameContainer:new{
        padding = Size.padding.small,
        padding_left = pad,
        padding_right = pad,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        HorizontalGroup:new{
            align = "center",
            LeftContainer:new{ dimen = Geom:new{ w = side_w, h = top_h }, left_group },
            CenterContainer:new{ dimen = Geom:new{ w = title_w, h = top_h }, center_widget },
            RightContainer:new{ dimen = Geom:new{ w = side_w, h = top_h }, right_group },
        }
    }
    return top_bar, close_widget, {
        left = left_widgets, right = right_widgets,
        center = center_widgets, center_dots = dot_widgets, edge_w = edge_w,
    }
end

return {
    fileIcon = fileIcon,
    iconBtn = iconBtn,
    buildNavBar = buildNavBar,
}
