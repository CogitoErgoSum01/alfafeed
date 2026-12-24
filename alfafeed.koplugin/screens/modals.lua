local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalSpan = require("ui/widget/verticalspan")
local _ = require("gettext")
local Screen = Device.screen

local show_modal
local close_modal_backdrop
local show_feedback_modal

local function bold_modal_title(text)
    return TextWidget:new{
        text = text,
        face = Font:getFace("smallinfofontbold", 20),
        alignment = "center",
        max_width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
    }
end

local function close_modal(modal_dialog)
    UIManager:close(modal_dialog)
    UIManager:nextTick(function()
        close_modal_backdrop(modal_dialog)
        UIManager:forceRePaint()
        UIManager:scheduleIn(0.2, function() UIManager:forceRePaint() end)
    end)
end

local function modal_row(icon_name, label, width, on_tap, selected)
    local row_h = Size.item.height_large
    local dimen = Geom:new{ w = width, h = row_h }
    local content = CenterContainer:new{
        dimen = Geom:new{ w = width, h = row_h },
        HorizontalGroup:new{
            align = "center",
            IconWidget:new{
                icon = icon_name,
                width = Screen:scaleBySize(48),
                height = Screen:scaleBySize(48),
                alpha = true,
            },
            HorizontalSpan:new{ width = Size.padding.default },
            TextWidget:new{
                text = label,
                face = Font:getFace("cfont", 20),
                max_width = width - Screen:scaleBySize(64),
            },
        },
    }
    if selected then
        content = FrameContainer:new{
            background = Blitbuffer.COLOR_LIGHT_GRAY,
            padding = 0,
            bordersize = 0,
            radius = 0,
            content,
        }
    end
    local row = InputContainer:new{
        dimen = dimen,
        ges_events = { Tap = { GestureRange:new{ ges = "tap", range = dimen } } },
        content,
    }
    row.onTap = function()
        if on_tap then
            on_tap()
        end
        return true
    end
    return row
end

close_modal_backdrop = function(modal_dialog)
    local modal_stack = UIManager._window_stack or {}
    for idx_ = #modal_stack, 1, -1 do
        local widget = modal_stack[idx_].widget or modal_stack[idx_]
        if widget and widget._modal_dialog == modal_dialog then
            UIManager:close(widget)
            return
        end
    end
end

show_feedback_modal = function(title, text, on_ok)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        _added_widgets = {
            bold_modal_title(title),
            VerticalSpan:new{ width = Size.padding.default },
            TextBoxWidget:new{
                text = text,
                width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
                face = Font:getFace("infofont"),
            },
        },
        buttons = {
            {
                { text = _("OK"), is_enter_default = true, callback = function()
                    UIManager:close(dialog)
                    UIManager:nextTick(function()
                        close_modal_backdrop(dialog)
                        UIManager:forceRePaint()
                        UIManager:scheduleIn(0.2, function() UIManager:forceRePaint() end)
                        if on_ok then
                            on_ok()
                        end
                    end)
                end },
            },
        },
    }
    UIManager:nextTick(function()
        show_modal(dialog)
        UIManager:forceRePaint()
    end)
end

show_modal = function(dialog)
    if Screen.getSize == nil then
        UIManager:show(dialog)
        return dialog
    end
    local backdrop = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() },
        covers_fullscreen = true,
    }
    backdrop._modal_dialog = dialog
    backdrop.ges_events = {
        Tap = {
            GestureRange:new{
                ges = "tap",
                range = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() },
            },
        },
    }
    backdrop.onTap = function()
        return true
    end
    backdrop.paintTo = function(self, bb, x, y)
        local stack = UIManager._window_stack or {}
        local present = false
        for i = #stack, 1, -1 do
            local widget = stack[i].widget or stack[i]
            if widget == self._modal_dialog then
                present = true
                break
            end
            if widget == self then
                break
            end
        end
        if not present then
            if not self._closing then
                self._closing = true
                UIManager:nextTick(function()
                    UIManager:close(self)
                end)
            end
            return
        end
        bb:fill(Blitbuffer.COLOR_WHITE)
        bb:hatchRect(0, 0, bb:getWidth(), bb:getHeight(), math.max(1, Screen:scaleBySize(2)), Blitbuffer.COLOR_BLACK, 0.4)
    end
    UIManager:show(backdrop)
    UIManager:show(dialog)
    UIManager:setDirty(backdrop, function()
        return "full"
    end)
    return dialog
end

return {
    show_modal = show_modal,
    close_modal = close_modal,
    close_modal_backdrop = close_modal_backdrop,
    show_feedback_modal = show_feedback_modal,
    bold_modal_title = bold_modal_title,
    modal_row = modal_row,
}
