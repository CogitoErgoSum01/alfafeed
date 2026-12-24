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
local LineWidget = require("ui/widget/linewidget")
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
local paths = dofile(plugin_dir .. "/../util/paths.lua")
local basename = paths.basename


function AlfaFeed:_showAddFeedChooser(sync_plugin)
    local dialog_stack = UIManager._window_stack or {}
    for idx_ = #dialog_stack, 1, -1 do
        local widget = dialog_stack[idx_].widget or dialog_stack[idx_]
        if widget and widget._alfafeed_chooser_dialog then
            return
        end
    end
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local dialog_w = math.floor(math.min(screen_w, screen_h) * 0.9)
    local frame_padding = Size.padding.large
    local frame_border = Size.border.window or 2
    local row_w = dialog_w - 2 * frame_padding - 2 * frame_border
    local row_h = Size.item.height_large
    local sep_h = Screen:scaleBySize(2)
    local dialog
    local function close_chooser()
        if dialog then
            local closing = dialog
            UIManager:close(dialog)
            dialog = nil
            close_modal_backdrop(closing)
        end
    end
    local close_size = Screen:scaleBySize(96)
    local close_dimen = Geom:new{ w = close_size, h = row_h }
    local close_btn = InputContainer:new{
        dimen = close_dimen,
        ges_events = { Tap = { GestureRange:new{ ges = "tap", range = close_dimen } } },
        CenterContainer:new{
            dimen = Geom:new{ w = close_size, h = row_h },
            IconWidget:new{
                icon = "close",
                width = Screen:scaleBySize(48),
                height = Screen:scaleBySize(48),
                alpha = true,
            },
        },
    }
    close_btn.onTap = function()
        close_chooser()
        return true
    end
    local title_w = math.max(row_w - 2 * close_size, Screen:scaleBySize(48))
    local header = HorizontalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = close_size },
        CenterContainer:new{
            dimen = Geom:new{ w = title_w, h = row_h },
            TextWidget:new{
                text = _("Add feed"),
                face = Font:getFace("infofont"),
                bold = true,
                max_width = title_w,
            },
        },
        close_btn,
    }
    local function option_row(icon_name, label, on_tap)
        return modal_row(icon_name, label, row_w, function()
            close_chooser()
            on_tap()
        end)
    end
    local function sep(color)
        return LineWidget:new{
            dimen = Geom:new{ w = row_w, h = sep_h },
            background = color,
        }
    end
    local frame = FrameContainer:new{
        padding = frame_padding,
        bordersize = frame_border,
        radius = Size.radius.window,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            header,
            sep(Blitbuffer.COLOR_GRAY),
            option_row("appbar.navigation", _("Feed URL"), function() self:openSourceEditor(sync_plugin, nil) end),
            sep(Blitbuffer.COLOR_LIGHT_GRAY),
            option_row("appbar.filebrowser", _("OPML file"), function() self:_pickOpmlFile(sync_plugin) end),
            sep(Blitbuffer.COLOR_LIGHT_GRAY),
            option_row("wifi", _("Server account"), function() self:_pickServerFeedForAdd(sync_plugin) end),
            sep(Blitbuffer.COLOR_LIGHT_GRAY),
            option_row("close", _("Cancel"), function() end),
        },
    }
    dialog = InputContainer:new{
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
            frame,
        },
    }
    dialog._alfafeed_chooser_dialog = true
    dialog.onTapClose = function(_, _, ges)
        if ges and ges.pos and frame.dimen and frame.dimen:contains(ges.pos) then
            return true
        end
        close_chooser()
        return true
    end
    show_modal(dialog)
end

function AlfaFeed:_openServerPicker()
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        show_feedback_modal(_("AlfaFeed unavailable"),
            T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)))
        return
    end
    self:_pickServerFeed(sync_plugin, nil, function()
        self:showServerAccount()
    end, function(feeds)
        local added, skipped = 0, 0
        for _, feed in ipairs(feeds) do
            local url = (feed.html_url and feed.html_url ~= "") and feed.html_url
                or ("account://" .. feed.id)
            local ok = sync_plugin:add_source(feed.title, url, true, nil, {
                transport = "account",
                server_id = feed.id,
                origin = "account",
            })
            if ok then
                added = added + 1
            else
                skipped = skipped + 1
            end
        end
        local text = T(_("Added %1 feeds."), added)
        if skipped > 0 then
            text = text .. " " .. T(_("%1 already present."), skipped)
        end
        show_feedback_modal(_("Feeds added"), text, function()
            self:showFeedManager()
        end)
    end)
end

function AlfaFeed:_pickServerFeedForAdd(_)
    UIManager:nextTick(function() self:showServerAccount(true) end)
end

function AlfaFeed:_pickOpmlFile(sync_plugin)
    local FileChooser = require("ui/widget/filechooser")
    local filemanagerutil = require("apps/filemanager/filemanagerutil")
    local TitleBar = require("ui/widget/titlebar")
    local chooser
    local title_bar = TitleBar:new{
        show_parent = self,
        fullscreen = "true",
        align = "center",
        title = _("Choose OPML file"),
        subtitle = "",
        subtitle_truncate_left = true,
        subtitle_fullwidth = true,
        left_icon = "chevron.left",
        left_icon_tap_callback = function()
            if chooser then
                UIManager:close(chooser)
            end
        end,
        right_icon = "close",
        right_icon_tap_callback = function()
            if chooser then
                UIManager:close(chooser)
            end
        end,
    }
    chooser = FileChooser:new{
        name = "alfafeed-filechooser",
        path = filemanagerutil.getHomeFolder(),
        custom_title_bar = title_bar,
        file_filter = function(filename)
            return filename:lower():match("%.opml$") ~= nil
        end,
        close_callback = function()
            if chooser then
                UIManager:close(chooser)
            end
            return true
        end,
    }
    function chooser:onFileSelect(item)
        local path = item.path
        UIManager:close(chooser)
        self:_confirmImportOpml(sync_plugin, path)
        return true
    end
    UIManager:show(chooser)
end

function AlfaFeed:_confirmImportOpml(sync_plugin, path)
    local handle = io.open(path, "r")
    if not handle then
        UIManager:show(InfoMessage:new{
            text = T(_("Could not open %1"), basename(path)),
            timeout = 5,
        })
        return
    end
    local content = handle:read("*a")
    handle:close()
    local entries = sync_plugin:parse_opml(content or "")
    local valid = {}
    for _, entry in ipairs(entries) do
        if entry.url and entry.url:match("^https?://%S+$") then
            table.insert(valid, entry)
        end
    end
    if #valid == 0 then
        UIManager:show(InfoMessage:new{
            text = _("No feeds found in this OPML file."),
            timeout = 5,
        })
        return
    end
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local dialog_w = math.floor(math.min(screen_w, screen_h) * 0.9)
    local frame_padding = Size.padding.large
    local frame_border = Size.border.window or 2
    local row_w = dialog_w - 2 * frame_padding - 2 * frame_border
    local row_h = Size.item.height_large
    local sep_h = Screen:scaleBySize(2)
    local dialog
    local function close_dialog()
        if dialog then
            local closing = dialog
            UIManager:close(dialog)
            dialog = nil
            close_modal_backdrop(closing)
        end
    end
    local close_size = Screen:scaleBySize(96)
    local close_dimen = Geom:new{ w = close_size, h = row_h }
    local close_btn = InputContainer:new{
        dimen = close_dimen,
        ges_events = { Tap = { GestureRange:new{ ges = "tap", range = close_dimen } } },
        CenterContainer:new{
            dimen = Geom:new{ w = close_size, h = row_h },
            IconWidget:new{
                icon = "close",
                width = Screen:scaleBySize(48),
                height = Screen:scaleBySize(48),
                alpha = true,
            },
        },
    }
    close_btn.onTap = function()
        close_dialog()
        return true
    end
    local title_text = T(_("Import %1 feeds from %2?"), #valid, basename(path))
    local title_w = math.max(row_w - 2 * close_size, Screen:scaleBySize(48))
    local header = HorizontalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = close_size },
        CenterContainer:new{
            dimen = Geom:new{ w = title_w, h = row_h },
            TextWidget:new{
                text = title_text,
                face = Font:getFace("infofont"),
                bold = true,
                max_width = title_w,
            },
        },
        close_btn,
    }
    local frame = FrameContainer:new{
        padding = frame_padding,
        bordersize = frame_border,
        radius = Size.radius.window,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            header,
            LineWidget:new{
                dimen = Geom:new{ w = row_w, h = sep_h },
                background = Blitbuffer.COLOR_GRAY,
            },
            modal_row("appbar.filebrowser", _("Import"), row_w, function()
                close_dialog()
                local added, skipped = sync_plugin:import_feeds(valid)
                UIManager:show(InfoMessage:new{
                    text = T(_("Imported %1 feeds, skipped %2."), added, skipped),
                    timeout = 5,
                })
                self:showFeedManager()
            end),
            LineWidget:new{
                dimen = Geom:new{ w = row_w, h = sep_h },
                background = Blitbuffer.COLOR_LIGHT_GRAY,
            },
            modal_row("close", _("Cancel"), row_w, function()
                close_dialog()
            end),
        },
    }
    dialog = InputContainer:new{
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
            frame,
        },
    }
    dialog.onTapClose = function(_, _, ges)
        if ges and ges.pos and frame.dimen and frame.dimen:contains(ges.pos) then
            return true
        end
        close_dialog()
        return true
    end
    show_modal(dialog)
end
