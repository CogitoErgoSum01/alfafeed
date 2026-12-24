local AlfaFeed = ...

local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local InfoMessage = require("ui/widget/infomessage")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local covers = dofile(plugin_dir .. "/../ui/covers.lua")
local makeImage = covers.makeImage
local modals = dofile(plugin_dir .. "/../screens/modals.lua")
local show_modal = modals.show_modal

function AlfaFeed:syncNow()
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenOnline(function()
        local plugin, load_err = self:loadSyncPlugin()
        if not plugin then
            UIManager:show(InfoMessage:new{
                text = T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)),
                timeout = 3,
            })
            return
        end
        self:_clearRandomOrder()
        local Trapper = require("ui/trapper")
        local time = require("ui/time")
        local function show_summary(lines)
            local face = Font:getFace("cfont", 20)
            local icon_size = math.floor(face.size * 1.3)
            local max_width = math.floor(Screen:getWidth() * 0.8) - icon_size - Size.padding.large
            local rows = {}
            for _, line in ipairs(lines) do
                local icon_widget
                if line.icon then
                    icon_widget = IconWidget:new{
                        icon = line.icon, width = icon_size, height = icon_size, alpha = true,
                    }
                else
                    icon_widget = HorizontalSpan:new{ width = icon_size }
                end
                table.insert(rows, HorizontalGroup:new{
                    align = "center",
                    icon_widget,
                    HorizontalSpan:new{ width = Size.padding.large },
                    TextWidget:new{ text = line.text, face = face, max_width = max_width },
                })
            end
            table.insert(rows, VerticalSpan:new{ width = math.floor(face.size * 1.3) })
            local dialog
            table.insert(rows, Button:new{
                text = _("Ok"),
                radius = Size.radius.button,
                padding_h = Size.padding.large,
                padding_v = Size.padding.large,
                callback = function() UIManager:close(dialog) end,
            })
            local frame = FrameContainer:new{
                padding = Size.padding.default,
                background = Blitbuffer.COLOR_WHITE,
                bordersize = Size.border.window,
                radius = Size.radius.window,
                VerticalGroup:new{ align = "center", unpack(rows) },
            }
            dialog = CenterContainer:new{
                dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() },
                frame,
            }
            show_modal(dialog)
        end
        Trapper:wrap(function()
            local co = coroutine.running()
            local cancel_requested = false
            local detail_face = Font:getFace("cfont", 20)
            local phase_face = Font:getFace("infofont")
            local box_width = math.floor(Screen:getWidth() * 0.8)
            local icon_size = math.floor(phase_face.size * 1.3)
            local text_width = box_width - icon_size - Size.padding.large
            local phase_box = TextWidget:new{
                text = _("Syncing…"),
                face = phase_face,
                bold = true,
                max_width = text_width,
            }
            local name_box = TextBoxWidget:new{
                text = "",
                face = detail_face,
                width = box_width,
                height = math.floor(detail_face.size * 1.3),
                alignment = "center",
            }
            local source_box = TextWidget:new{
                text = "",
                face = detail_face,
                bold = true,
                max_width = text_width,
            }
            local counts_box = TextWidget:new{
                text = "",
                face = detail_face,
                max_width = text_width,
            }
            local function modal_icon(name)
                return IconWidget:new{ icon = name, width = icon_size, height = icon_size, alpha = true }
            end
            local logo_path = (self.path and (self.path .. "/logo.svg"))
                or (DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin/logo.svg")
            local phase_icon = makeImage(logo_path, icon_size, icon_size) or modal_icon("book.opened")
            local phase_row = HorizontalGroup:new{
                align = "center",
                phase_icon,
                HorizontalSpan:new{ width = Size.padding.large },
                phase_box,
            }
            local bookmark_icon = modal_icon("bookmark")
            local source_blank = HorizontalSpan:new{ width = icon_size }
            local source_row = HorizontalGroup:new{
                align = "center",
                source_blank,
                HorizontalSpan:new{ width = Size.padding.large },
                source_box,
            }
            local assets_icon = modal_icon("wifi")
            local counts_blank = HorizontalSpan:new{ width = icon_size }
            local counts_row = HorizontalGroup:new{
                align = "center",
                counts_blank,
                HorizontalSpan:new{ width = Size.padding.large },
                counts_box,
            }
            local function set_row_icon(row, widget)
                if row[1] ~= widget then
                    row[1] = widget
                    row:resetLayout()
                end
            end
            local modal_group = VerticalGroup:new{
                align = "center",
                phase_row,
                VerticalSpan:new{ width = math.floor(detail_face.size * 1.3) },
                source_row,
                name_box,
                counts_row,
                VerticalSpan:new{ width = math.floor(detail_face.size * 1.3) },
                Button:new{
                    text = _("Cancel"),
                    radius = Size.radius.button,
                    padding_h = Size.padding.large,
                    padding_v = Size.padding.large,
                    callback = function() cancel_requested = true end,
                },
            }
            local dialog = FrameContainer:new{
                padding = Size.padding.default,
                background = Blitbuffer.COLOR_WHITE,
                bordersize = Size.border.window,
                radius = Size.radius.window,
                modal_group,
            }
            local centered = CenterContainer:new{
                dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() },
                dialog,
            }
            local last_check = time.now()
            local phase_labels = {
                Fetching = { _("Fetching XML"), 1 },
                Images = { _("Fetching images"), 2 },
                Building = { _("Building EPUBs"), 3 },
            }
            local function progress(phase, name, done, total, _fetched, _failed, source_name)
                if cancel_requested then return false end
                local phase_label = phase_labels[phase]
                if phase_label then
                    phase_box:setText(string.format("%s (%d/3)", phase_label[1], phase_label[2]))
                else
                    phase_box:setText(phase or "")
                end
                name_box:setText(name or "")
                local show_source = phase ~= "Fetching" and source_name ~= nil and source_name ~= ""
                source_box:setText(show_source and source_name or "")
                set_row_icon(source_row, show_source and bookmark_icon or source_blank)
                set_row_icon(counts_row, phase == "Images" and assets_icon or counts_blank)
                if phase == "Images" then
                    counts_box:setText(string.format(_("Downloading %d/%d assets"), done or 0, total or 0))
                else
                    counts_box:setText("")
                end
                for _, box in ipairs({ phase_box, name_box, source_box, counts_box }) do
                    if not box._bb and type(box.update) == "function" then box:update() end
                end
                phase_row:resetLayout()
                source_row:resetLayout()
                counts_row:resetLayout()
                modal_group:resetLayout()
                centered:paintTo(Screen.bb, 0, 0)
                if dialog.dimen then
                    Screen:refreshUI(dialog.dimen.x, dialog.dimen.y, dialog.dimen.w, dialog.dimen.h)
                end
                if time.to_ms(time.since(last_check)) > 1000 then
                    last_check = time.now()
                    local go_on_func = function() coroutine.resume(co, true) end
                    UIManager:scheduleIn(0.05, go_on_func)
                    coroutine.yield()
                    UIManager:unschedule(go_on_func)
                end
                return not cancel_requested
            end
            show_modal(centered)
            UIManager:forceRePaint()
            local ok, result = pcall(function()
                return plugin:sync(self.news_dir, progress)
            end)
            UIManager:close(centered)
            if ok then
                self:refresh()
                local sync_lines = {
                    { icon = "check", text = T(_("Fetched: %1, new: +%2, %3 total"),
                        result.fetched or 0, result.added, result.total) },
                    { icon = "book.opened", text = T(_("Exported: %1"), result.exported) },
                    { icon = "wifi", text = T(_("Images: %1 fetched, %2 failed, %3 skipped"),
                        result.images_fetched or 0, result.images_failed or 0, result.images_skipped or 0) },
                }
                if result.failed and result.failed > 0 then
                    table.insert(sync_lines, { icon = "notice-warning",
                        text = T(_("Errors: %1 sources failed"), result.failed) })
                    for failure_idx = 1, #(result.failures or {}) do
                        local failure = result.failures[failure_idx]
                        table.insert(sync_lines, { icon = "notice-warning",
                            text = T(_("%1: %2"), failure.name, tostring(failure.err):sub(1, 120)) })
                    end
                end
                show_summary(sync_lines)
                return
            end
            if not tostring(result):find("AlfaFeedSyncCancelled", 1, true) then
                logger.warn("AlfaFeed sync failed:", result)
                show_summary({ { icon = "notice-warning", text = _("AlfaFeed sync failed.") } })
                return
            end
            local partial = plugin._sync_partial
            local keep = Trapper:confirm(_("Sync cancelled. Keep the articles downloaded so far?"),
                _("Rollback"), _("Keep"))
            if keep and partial then
                plugin:fetch_kept_images(partial.added)
                plugin:export_articles(partial.added, self.news_dir)
                plugin:commit_evictions()
                plugin:save_cache()
            elseif partial then
                for _, path in ipairs(partial.built) do
                    os.remove(path)
                end
                plugin:load_cache()
            end
            plugin:_cleanup_pending_images()
            plugin._sync_partial = nil
            self:refresh()
            local cancel_text = keep and _("Sync cancelled. Downloaded articles kept.")
                or _("Sync cancelled. Rolled back.")
            if partial then
                show_summary({
                    { icon = "cancel", text = cancel_text },
                    { icon = keep and "check" or "cancel",
                        text = T(_("%1 articles fetched, %2 built"), #partial.added, #partial.built) },
                })
            else
                show_summary({ { icon = "cancel", text = cancel_text } })
            end
        end)
    end)
end
