local AlfaFeed = ...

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
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local modals = dofile(plugin_dir .. "/modals.lua")
local show_modal = modals.show_modal
local show_feedback_modal = modals.show_feedback_modal
local close_modal_backdrop = modals.close_modal_backdrop
local modal_row = modals.modal_row


function AlfaFeed:_pickServerFeed(sync_plugin, on_pick, on_fail, on_add)
    local ButtonDialog = require("ui/widget/buttondialog")
    local busy = InfoMessage:new{ text = _("Loading server feeds…") }
    UIManager:show(busy)
    UIManager:nextTick(function()
        local ok_fetch, subs, err = pcall(function()
            return sync_plugin:_greader_subscriptions()
        end)
        if not ok_fetch then
            subs, err = nil, tostring(subs)
        end
        UIManager:close(busy)
        if not subs then
            show_feedback_modal(_("Could not load server feeds"),
                T(_("Could not load server feeds: %1\n\nCheck the server account with Test connection."),
                    tostring(err)), on_fail)
            return
        end
    if #subs == 0 then
        show_feedback_modal(_("No feeds on the server"),
            _("No feeds on the server. Add feeds in your server account first."))
        return
    end
    local query = ""
    local selected = {}
    local page = 1
    local page_size = 5
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local dialog_w = math.floor(math.min(screen_w, screen_h) * 0.9)
    local frame_padding = Size.padding.large
    local frame_border = Size.border.window or 2
    local row_w = dialog_w - 2 * frame_padding - 2 * frame_border
    local row_h = Size.item.height_large
    local sep_h = Screen:scaleBySize(2)
    local picker
    local frame_content
    local rebuild_body

    local function filtered_subs()
        local out = {}
        local needle = query:lower()
        for _, sub in ipairs(subs) do
            if needle == "" or sub.title:lower():find(needle, 1, true) then
                table.insert(out, sub)
            end
        end
        return out
    end

    local function close_picker()
        if picker then
            local closing = picker
            UIManager:close(picker)
            picker = nil
            close_modal_backdrop(closing)
        end
    end

    local function open_search()
        local input_dialog
        input_dialog = InputDialog:new{
            title = _("Search feeds"),
            input = query,
            buttons = {
                {
                    {
                        text = _("Cancel"),
                        id = "close",
                        callback = function()
                            UIManager:close(input_dialog)
                            close_modal_backdrop(input_dialog)
                        end,
                    },
                    {
                        text = _("Search"),
                        is_enter_default = true,
                        callback = function()
                            query = input_dialog:getInputText() or ""
                            page = 1
                            UIManager:close(input_dialog)
                            close_modal_backdrop(input_dialog)
                            rebuild_body()
                        end,
                    },
                },
            },
        }
        show_modal(input_dialog)
        input_dialog:onShowKeyboard()
    end

    rebuild_body = function()
        local all = filtered_subs()
        local total_pages = math.max(1, math.ceil(#all / page_size))
        if page > total_pages then
            page = total_pages
        end
        local first = (page - 1) * page_size + 1
        local last = math.min(#all, page * page_size)
        local children = {}
        local search_label = query ~= "" and query or _("Search…")
        local search_dimen = Geom:new{ w = row_w, h = row_h }
        local search_row = InputContainer:new{
            dimen = search_dimen,
            ges_events = { Tap = { GestureRange:new{ ges = "tap", range = search_dimen } } },
            LeftContainer:new{
                dimen = Geom:new{ w = row_w, h = row_h },
                HorizontalGroup:new{
                    HorizontalSpan:new{ width = Size.padding.large },
                    IconWidget:new{
                        icon = "appbar.search",
                        width = Screen:scaleBySize(48),
                        height = Screen:scaleBySize(48),
                        alpha = true,
                    },
                    HorizontalSpan:new{ width = Size.padding.default },
                    TextWidget:new{
                        text = search_label,
                        face = Font:getFace("cfont", 20),
                        max_width = row_w - Screen:scaleBySize(120),
                    },
                },
            },
        }
        search_row.onTap = function()
            open_search()
            return true
        end
        table.insert(children, search_row)
        table.insert(children, LineWidget:new{
            dimen = Geom:new{ w = row_w, h = sep_h },
            background = Blitbuffer.COLOR_GRAY,
        })
        if #all == 0 then
            table.insert(children, modal_row("appbar.search", _("No results"), row_w, function() end))
        else
            for idx_ = first, last do
                local sub = all[idx_]
                table.insert(children, modal_row("book.opened", sub.title, row_w, function()
                    if on_add then
                        if selected[sub.id] then
                            selected[sub.id] = nil
                        else
                            selected[sub.id] = true
                        end
                        rebuild_body()
                    else
                        close_picker()
                        on_pick(sub)
                    end
                end, on_add ~= nil and selected[sub.id] or nil))
                if idx_ < last then
                    table.insert(children, LineWidget:new{
                        dimen = Geom:new{ w = row_w, h = sep_h },
                        background = Blitbuffer.COLOR_LIGHT_GRAY,
                    })
                end
            end
        end
        local slots_filled = #all == 0 and 1 or (last - first + 1)
        for _ = slots_filled + 1, page_size do
            table.insert(children, LineWidget:new{
                dimen = Geom:new{ w = row_w, h = sep_h },
                background = Blitbuffer.COLOR_LIGHT_GRAY,
            })
            table.insert(children, InputContainer:new{
                dimen = Geom:new{ w = row_w, h = row_h },
            })
        end
        table.insert(children, LineWidget:new{
            dimen = Geom:new{ w = row_w, h = sep_h },
            background = Blitbuffer.COLOR_GRAY,
        })
        if on_add then
            local sel_count = 0
            for _ in pairs(selected) do
                sel_count = sel_count + 1
            end
            local action_label = sel_count == 0 and _("Add all") or T(_("Add (%1) feeds"), sel_count)
            table.insert(children, modal_row("plus", action_label, row_w, function()
                local chosen = {}
                if sel_count == 0 then
                    chosen = filtered_subs()
                else
                    for _, sub in ipairs(subs) do
                        if selected[sub.id] then
                            table.insert(chosen, sub)
                        end
                    end
                end
                close_picker()
                on_add(chosen)
            end))
        end
        do
            table.insert(children, LineWidget:new{
                dimen = Geom:new{ w = row_w, h = sep_h },
                background = Blitbuffer.COLOR_GRAY,
            })
            local function footer_button(label, icon_name, enabled, on_tap)
                local btn_w = Screen:scaleBySize(120)
                local btn_dimen = Geom:new{ w = btn_w, h = row_h }
                local btn = InputContainer:new{
                    dimen = btn_dimen,
                    ges_events = {
                        Tap = {
                            GestureRange:new{ ges = "tap", range = btn_dimen },
                        },
                    },
                    CenterContainer:new{
                        dimen = Geom:new{ w = btn_w, h = row_h },
                        HorizontalGroup:new{
                            align = "center",
                            IconWidget:new{
                                icon = icon_name,
                                width = Screen:scaleBySize(40),
                                height = Screen:scaleBySize(40),
                                alpha = true,
                            },
                            HorizontalSpan:new{ width = Size.padding.small },
                            TextWidget:new{ text = label, face = Font:getFace("cfont", 20) },
                        },
                    },
                }
                btn.onTap = function()
                    if enabled then
                        on_tap()
                    end
                    return true
                end
                return btn
            end
            local side_w = Screen:scaleBySize(120)
            local indicator_w = math.max(row_w - 2 * side_w, Screen:scaleBySize(80))
            table.insert(children, HorizontalGroup:new{
                align = "center",
                LeftContainer:new{
                    dimen = Geom:new{ w = side_w, h = row_h },
                    footer_button(_("Prev"), "chevron.left", page > 1, function()
                        page = page - 1
                        rebuild_body()
                    end),
                },
                CenterContainer:new{
                    dimen = Geom:new{ w = indicator_w, h = row_h },
                    TextWidget:new{ text = page .. " / " .. total_pages, face = Font:getFace("cfont", 20) },
                },
                RightContainer:new{
                    dimen = Geom:new{ w = side_w, h = row_h },
                    footer_button(_("Next"), "chevron.right", page < total_pages, function()
                        page = page + 1
                        rebuild_body()
                    end),
                },
            })
        end
        frame_content[3] = VerticalGroup:new(children)
        if frame_content.resetLayout then
            frame_content:resetLayout()
        end
        UIManager:setDirty(picker, function() return "full", picker.dimen end)
    end

    local picker_back_w = Screen:scaleBySize(128)
    local picker_close_size = Screen:scaleBySize(96)
    local picker_back_dimen = Geom:new{ w = picker_back_w, h = row_h }
    local picker_back = InputContainer:new{
        dimen = picker_back_dimen,
        ges_events = {
            Tap = {
                GestureRange:new{ ges = "tap", range = picker_back_dimen },
            },
        },
        CenterContainer:new{
            dimen = Geom:new{ w = picker_back_w, h = row_h },
            HorizontalGroup:new{
                align = "center",
                IconWidget:new{
                    icon = "chevron.left",
                    width = Screen:scaleBySize(48),
                    height = Screen:scaleBySize(48),
                    alpha = true,
                },
                HorizontalSpan:new{ width = Size.padding.small },
                TextWidget:new{ text = _("Back"), face = Font:getFace("cfont", 20) },
            },
        },
    }
    picker_back.onTap = function()
        close_picker()
        return true
    end
    local picker_close_dimen = Geom:new{ w = picker_close_size, h = row_h }
    local picker_close = InputContainer:new{
        dimen = picker_close_dimen,
        ges_events = {
            Tap = {
                GestureRange:new{ ges = "tap", range = picker_close_dimen },
            },
        },
        CenterContainer:new{
            dimen = Geom:new{ w = picker_close_size, h = row_h },
            IconWidget:new{
                icon = "close",
                width = Screen:scaleBySize(48),
                height = Screen:scaleBySize(48),
                alpha = true,
            },
        },
    }
    picker_close.onTap = function()
        close_picker()
        return true
    end
    local picker_title_w = math.max(row_w - picker_back_w - picker_close_size, Screen:scaleBySize(48))
    local picker_header = HorizontalGroup:new{
        align = "center",
        picker_back,
        CenterContainer:new{
            dimen = Geom:new{ w = picker_title_w, h = row_h },
            TextWidget:new{
                text = _("Server feeds"),
                face = Font:getFace("infofont"),
                bold = true,
                max_width = picker_title_w,
            },
        },
        picker_close,
    }
    frame_content = VerticalGroup:new{
        picker_header,
        LineWidget:new{
            dimen = Geom:new{ w = row_w, h = sep_h },
            background = Blitbuffer.COLOR_GRAY,
        },
        VerticalGroup:new{},
    }
    local picker_frame = FrameContainer:new{
        padding = frame_padding,
        bordersize = frame_border,
        radius = Size.radius.window,
        background = Blitbuffer.COLOR_WHITE,
        frame_content,
    }
    picker = InputContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h },
        ges_events = {
            TapClose = {
                GestureRange:new{
                    ges = "tap",
                    range = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h },
                },
            },
        },
        CenterContainer:new{
            dimen = Geom:new{ w = screen_w, h = screen_h },
            picker_frame,
        },
    }
    picker._alfafeed_picker_dialog = true
    picker.onTapClose = function(_, _, ges)
        if ges and ges.pos and picker_frame.dimen and picker_frame.dimen:contains(ges.pos) then
            return true
        end
        close_picker()
        return true
    end
    show_modal(picker)
    rebuild_body()
    end)
end
