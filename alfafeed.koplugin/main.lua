local BD = require("ui/bidi")
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local DataStorage = require("datastorage")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconButton = require("ui/widget/iconbutton")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local FocusManager = require("ui/widget/focusmanager")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local LuaSettings = require("luasettings")
local RightContainer = require("ui/widget/container/rightcontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local _ = require("gettext")
local Screen = Device.screen
local T = require("ffi/util").template
local show_modal
local close_modal_backdrop
local show_feedback_modal

local SETTINGS_FILE_NAME = "alfafeed.lua"
local CATEGORIES_FILE_NAME = "alfafeed_categories.lua"
local COVERS_DIR_NAME = "alfafeed_covers"
local DOWNLOADS_DIR_NAME = "alfafeed_downloads"
local SERVER_REACH_TIMEOUT = 5

local AlfaFeed = WidgetContainer:extend{
    name = "alfafeed",
    settings = nil,
    settings_file = DataStorage:getSettingsDir() .. "/" .. SETTINGS_FILE_NAME,
    news_dir = nil,
    view_mode = "blog", -- list | blog
    order_by = "random",
    active_filter = nil,
    category_map = nil,
    nav_stack = nil,
    screen_widget = nil,
    filters_widget = nil,
}

local function normalizePath(path)
    if not path or path == "" then return nil end
    path = tostring(path):gsub("/+$", "")
    if path == "" then return nil end
    return path .. "/"
end

local function basename(path) return tostring(path):match("([^/]+)$") or tostring(path) end
local function dirname(path) return tostring(path):match("^(.*)/[^/]+$") or tostring(path) end
local function lower(s) return tostring(s or ""):lower() end
local function stripExt(name) return (tostring(name):gsub("%.[^%.]+$", "")) end

local function isNewsFile(name)
    local n = lower(name)
    return n:match("%.epub$") or n:match("%.html?$") or n:match("%.cbz$") or n:match("%.pdf$") or n:match("%.md$")
end

local function fileMtime(path)
    local attr = lfs.attributes(path, "modification")
    return tonumber(attr) or 0
end

local function ageText(mtime)
    if not mtime or mtime <= 0 then return "" end
    local delta = os.time() - mtime
    if delta < 0 then delta = 0 end
    if delta < 60 then return _("just now") end
    if delta < 3600 then return T(_("%1 min ago"), math.floor(delta / 60)) end
    if delta < 86400 then return T(_("%1 h ago"), math.floor(delta / 3600)) end
    if delta < 7 * 86400 then return T(_("%1 d ago"), math.floor(delta / 86400)) end
    return os.date("%Y-%m-%d", mtime)
end

local ORDER_BY_VALUES = {
    date_added = true, date_published = true, feed = true, name = true,
    random = true, read = true, unread = true,
}

local function normalize_order_by(value)
    if value and ORDER_BY_VALUES[value] then
        return value
    end
    return "random"
end

AlfaFeed._normalize_order_by = normalize_order_by

local ORDER_MONTHS = {
    jan = 1, feb = 2, mar = 3, apr = 4, may = 5, jun = 6,
    jul = 7, aug = 8, sep = 9, oct = 10, nov = 11, dec = 12,
}

local ORDER_TZ_OFFSETS = {
    gmt = 0, utc = 0, ut = 0, z = 0,
    est = -5 * 3600, edt = -4 * 3600, cst = -6 * 3600, cdt = -5 * 3600,
    mst = -7 * 3600, mdt = -6 * 3600, pst = -8 * 3600, pdt = -7 * 3600,
}

local function order_tz_offset(token)
    if token == nil or token == "" then
        return 0
    end
    local offset = ORDER_TZ_OFFSETS[token:lower()]
    if offset ~= nil then
        return offset
    end
    local sign = token:sub(1, 1)
    if sign == "+" or sign == "-" then
        local digits = token:sub(2):gsub(":", "")
        local hh = tonumber(digits:sub(1, 2))
        local mm = tonumber(digits:sub(3, 4)) or 0
        if hh then
            local value = hh * 3600 + mm * 60
            if sign == "-" then
                value = -value
            end
            return value
        end
    end
    return 0
end

local function order_days_from_civil(year, month, day)
    local y = year
    if month <= 2 then
        y = y - 1
    end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (month + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + day - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

local function order_epoch_from_parts(year, month, day, hour, minute, second, tz_token)
    if not (year and month and day) then
        return nil
    end
    return order_days_from_civil(year, month, day) * 86400
        + (hour or 0) * 3600 + (minute or 0) * 60 + (second or 0)
        - order_tz_offset(tz_token)
end

local function parse_published_epoch(value)
    if type(value) == "number" then
        return math.floor(value)
    end
    if type(value) ~= "string" then
        return nil
    end
    local s = value:gsub("^%s+", ""):gsub("%s+$", "")
    if s:match("^%d+$") then
        return tonumber(s)
    end
    local day, mon, year, hh, mm, ss, tz =
        s:match("^%a+,?%s+(%d+)%s+(%a+)%s+(%d+)%s+(%d+):(%d+):(%d+)%s+(%S+)")
    if not day then
        day, mon, year, hh, mm, ss, tz =
            s:match("^%s*(%d+)%s+(%a+)%s+(%d+)%s+(%d+):(%d+):(%d+)%s+(%S+)")
    end
    if day then
        return order_epoch_from_parts(tonumber(year), ORDER_MONTHS[(mon or ""):lower():sub(1, 3)],
            tonumber(day), tonumber(hh), tonumber(mm), tonumber(ss), tz)
    end
    local y, mo, d, h2, m2, s2, tz2 =
        s:match("^%s*(%d+)-(%d+)-(%d+)[Tt ](%d+):(%d+):(%d+)%s*([^%s]*)%s*$")
    if y then
        return order_epoch_from_parts(tonumber(y), tonumber(mo), tonumber(d),
            tonumber(h2), tonumber(m2), tonumber(s2), tz2)
    end
    local y3, mo3, d3, h3, m3, tz3 =
        s:match("^%s*(%d+)-(%d+)-(%d+)[Tt ](%d+):(%d+)%s*([^%s]*)%s*$")
    if y3 then
        return order_epoch_from_parts(tonumber(y3), tonumber(mo3), tonumber(d3), tonumber(h3), tonumber(m3), 0, tz3)
    end
    return nil
end

AlfaFeed._parse_published_epoch = parse_published_epoch

local function random_seed_value()
    local fh = io.open("/dev/urandom", "rb")
    if fh then
        local bytes = fh:read(4)
        fh:close()
        if bytes and #bytes == 4 then
            return bytes:byte(1) * 16777216 + bytes:byte(2) * 65536
                + bytes:byte(3) * 256 + bytes:byte(4)
        end
    end
    return math.floor(os.time()) * 1000 + math.floor(os.clock() * 1000) % 1000
end

AlfaFeed._random_seed_value = random_seed_value

local function contains(haystack, needle)
    if not needle or needle == "" then return true end
    return lower(haystack):find(lower(needle), 1, true) ~= nil
end

local function cleanSnippet(text, n)
    if not text or text == "" then return "" end
    text = text:gsub("<!%[CDATA%[", ""):gsub("%]%]>", "")
    text = text:gsub("<script.-</script>", " ")
    text = text:gsub("<style.-</style>", " ")
    text = text:gsub("<[^>]+>", " ")
    text = text:gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&quot;", '"')
    text = text:gsub("&#39;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">")
    text = text:gsub("[%z\1-\31\127]", " ")
    text = text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    n = n or 160
    if #text > n then text = text:sub(1, n):gsub("%s+%S*$", "") .. "…" end
    return text
end

local function epubSnippet(path, n)
    local snippet = ""
    local ok = pcall(function()
        local Reader = require("ffi/archiver").Reader
        local reader = Reader:new()
        if not reader:open(path) then return end
        local first
        for entry in reader:iterate() do
            if entry.mode == "file" then
                local lp = lower(entry.path)
                if (lp:match("%.xhtml$") or lp:match("%.html?$")) and not lp:match("toc") and not lp:match("nav") then
                    first = entry.path
                    break
                end
            end
        end
        if first then
            local content = reader:extractToMemory(first)
            if content then snippet = cleanSnippet(content, n) end
        end
        reader:close()
    end)
    if not ok then return "" end
    return snippet
end

local COVER_MAX_DIM = 1024

local function epubCoverImage(path)
    local cached
    local ok = pcall(function()
        local Reader = require("ffi/archiver").Reader
        local reader = Reader:new()
        if not reader:open(path) then return end
        local first
        for entry in reader:iterate() do
            if entry.mode == "file" then
                local lp = lower(entry.path)
                local ext = lp:match("%.png$") or lp:match("%.jpe?g$") or lp:match("%.webp$") or lp:match("%.gif$")
                if ext and not first then first = entry.path end
            end
        end
        if not first then reader:close() return end
        local base = basename(path):gsub("%.[^%.]+$", ""):gsub("[^%w%-]", "_")
        local dir = DataStorage:getDataDir() .. "/cache/" .. COVERS_DIR_NAME .. "/"
        util.makePath(dir)
        local dest = dir .. base .. "_" .. tostring(fileMtime(path)) .. ".png"
        if lfs.attributes(dest, "mode") == "file" then cached = dest reader:close() return end
        local content = reader:extractToMemory(first)
        reader:close()
        if not content then return end
        local RenderImage = require("ui/renderimage")
        local bb = RenderImage:renderImageData(content, #content, false)
        if not bb then return end
        local w, h = bb:getWidth(), bb:getHeight()
        if w > COVER_MAX_DIM or h > COVER_MAX_DIM then
            local scale = COVER_MAX_DIM / math.max(w, h)
            bb = RenderImage:scaleBlitBuffer(bb, math.floor(w * scale), math.floor(h * scale))
        end
        bb:writePNG(dest)
        bb:free()
        if lfs.attributes(dest, "mode") == "file" then cached = dest end
    end)
    if not ok then return nil end
    return cached
end

local function readSnippetFromFile(path, n)
    local f = io.open(path, "r")
    if not f then return "" end
    local chunk = f:read(12000) or ""
    f:close()
    local lp = lower(path)
    if lp:match("%.html?$") then
        local body = chunk:match("<body[^>]*>(.*)") or chunk
        return cleanSnippet(body, n)
    end
    if lp:match("%.epub$") then
        return epubSnippet(path, n)
    end
    if lp:match("%.cbz$") or lp:match("%.pdf$") then
        return ""
    end
    return cleanSnippet(chunk, n)
end

local function findSidecarImage(path)
    local base = path:gsub("%.[^%.]+$", "")
    for idx_, ext in ipairs({".jpg", ".jpeg", ".png", ".webp"}) do
        local p = base .. ext
        if lfs.attributes(p, "mode") == "file" then return p end
    end
    local dir = dirname(path)
    for idx_, name in ipairs({"cover.jpg","cover.jpeg","cover.png","thumbnail.jpg","thumbnail.png"}) do
        local p = dir .. "/" .. name
        if lfs.attributes(p, "mode") == "file" then return p end
    end
    return nil
end

local function ensureItemSnippet(item)
    if item.snippet == nil then item.snippet = readSnippetFromFile(item.path, 220) end
    return item.snippet
end

local function ensureItemCover(item)
    if item.image_path == nil then
        item.image_path = findSidecarImage(item.path) or epubCoverImage(item.path) or false
    end
    return item.image_path
end

local function makeImage(path, w, h)
    if not path then return nil end
    local ok, widget = pcall(function()
        return ImageWidget:new{
            file = path,
            width = w,
            height = h,
            scale_factor = 0,
            alpha = true,
        }
    end)
    if ok and widget then return widget end
    return nil
end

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
    p = math.min(math.max(1, p), pages)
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

function AlfaFeed:init()
    self.settings = LuaSettings:open(self.settings_file)
    self.news_dir = normalizePath(self.settings:readSetting("news_dir")) or self:detectDefaultDir()
    self.view_mode = self.settings:readSetting("view_mode") or "blog"
    if self.view_mode ~= "list" and self.view_mode ~= "blog" then
        self.view_mode = "list"
    end
    self.order_by = normalize_order_by(self.settings:readSetting("order_by"))
    self.server_account = {
        url = self.settings:readSetting("server_url") or "",
        username = self.settings:readSetting("server_username") or "",
        password = self.settings:readSetting("server_password") or "",
    }
    self.active_filter = self.settings:readSetting("active_filter")
    self.nav_stack = {}
    self:loadCategoryMap()
    self.ui.menu:registerToMainMenu(self)
end

function AlfaFeed:detectDefaultDir()
    return DataStorage:getFullDataDir() .. "/" .. DOWNLOADS_DIR_NAME .. "/"
end

function AlfaFeed:_diskServerTrio()
    local handle = io.open(self.settings_file, "r")
    if not handle then
        return nil
    end
    handle:close()
    local ok, fresh = pcall(function() return LuaSettings:open(self.settings_file) end)
    if not ok or not fresh then
        return nil
    end
    return {
        url = fresh:readSetting("server_url") or "",
        username = fresh:readSetting("server_username") or "",
        password = fresh:readSetting("server_password") or "",
    }
end

function AlfaFeed:_refreshServerAccount()
    local disk = self:_diskServerTrio()
    if disk then
        self.server_account = disk
    end
    if not self.server_account then
        self.server_account = { url = "", username = "", password = "" }
    end
    return self.server_account
end

function AlfaFeed:saveSettings()
    local disk = self:_diskServerTrio()
    if disk and self.settings and type(self.settings.data) == "table" then
        local keys = { url = "server_url", username = "server_username", password = "server_password" }
        for field, key in pairs(keys) do
            if disk[field] == "" then
                self.settings.data[key] = nil
            else
                self.settings.data[key] = disk[field]
            end
        end
    end
    self.settings:saveSetting("news_dir", self.news_dir)
    self.settings:saveSetting("view_mode", self.view_mode)
    self.settings:saveSetting("order_by", normalize_order_by(self.order_by))
    self.settings:saveSetting("active_filter", self.active_filter)
    self.settings:saveSetting("opened_articles", self:_openedArticlePaths())
    self.settings:flush()
end

function AlfaFeed:loadCategoryMap()
    self.category_map = { by_source = {}, categories = {} }
    local candidates = {
        DataStorage:getSettingsDir() .. "/" .. CATEGORIES_FILE_NAME,
    }
    for idx_, p in ipairs(candidates) do
        local ok, t = pcall(dofile, p)
        if ok and type(t) == "table" then
            if type(t.by_source) == "table" then self.category_map.by_source = t.by_source end
            if type(t.categories) == "table" then self.category_map.categories = t.categories end
            return
        end
    end
end

function AlfaFeed:saveCategoryMap()
    if not self.category_map then
        return
    end
    local path = DataStorage:getSettingsDir() .. "/" .. CATEGORIES_FILE_NAME
    local settings = LuaSettings:open(path)
    settings:saveSetting("by_source", self.category_map.by_source or {})
    settings:saveSetting("categories", self.category_map.categories or {})
    settings:flush()
end

function AlfaFeed:saveCategoryForSource(old_name, new_name, category)
    if not self.category_map then
        self:loadCategoryMap()
    end
    local m = self.category_map.by_source
    local function clear(name)
        if not name then
            return
        end
        m[name] = nil
        m[lower(name)] = nil
        m[stripExt(name)] = nil
    end
    if old_name and old_name ~= new_name then
        clear(old_name)
    end
    clear(new_name)
    if category and category ~= "" then
        m[new_name] = category
    end
    self:saveCategoryMap()
end

function AlfaFeed:_openedArticlePaths()
    if type(self._opened_article_paths) == "table" then
        return self._opened_article_paths
    end
    local paths = {}
    if self.settings and self.settings.readSetting then
        local saved = self.settings:readSetting("opened_articles")
        if type(saved) == "table" then
            paths = saved
        end
    end
    self._opened_article_paths = paths
    return paths
end

function AlfaFeed:_markArticleOpened(path)
    if not path then return end
    local paths = self:_openedArticlePaths()
    paths[path] = true
    self._opened_article_paths = paths
    if self.settings then
        self.settings:saveSetting("opened_articles", paths)
        if self.settings.flush then self.settings:flush() end
    end
end

function AlfaFeed:_applyReadPaths(paths)
    for _, path in ipairs(paths or {}) do
        self:_markArticleOpened(path)
    end
end

function AlfaFeed:categoryForSource(source_name)
    local m = self.category_map and self.category_map.by_source or {}
    local n = tostring(source_name or "")
    return m[n] or m[lower(n)] or m[stripExt(n)]
end

function AlfaFeed:sourceDisplayFlags(source_name)
    if not self._display_sync_plugin then
        local plugin = self:loadSyncPlugin()
        if not plugin then
            return {}
        end
        self._display_sync_plugin = plugin
    end
    for _, s in ipairs(self._display_sync_plugin.sources) do
        if s.name == source_name then
            return s
        end
    end
    return {}
end

function AlfaFeed:availableCategories()
    local seen, out = {}, {}
    for idx_, cat in pairs(self.category_map and self.category_map.by_source or {}) do
        local c = tostring(cat)
        if c ~= "" and not seen[c] then seen[c] = true table.insert(out, c) end
    end
    table.sort(out, function(a,b) return lower(a) < lower(b) end)
    return out
end

function AlfaFeed:itemMatchesFilter(source_name)
    local f = self.active_filter
    if not f or not f.value or f.value == "" then return true end
    if f.kind == "source" then return lower(source_name) == lower(f.value) end
    if f.kind == "category" then
        local cat = self:categoryForSource(source_name)
        return cat and lower(cat) == lower(f.value)
    end
    return true
end

function AlfaFeed:filterLabel()
    local f = self.active_filter
    if not f or not f.value or f.value == "" then return _("all") end
    return (f.kind or "filter") .. ":" .. f.value
end

function AlfaFeed:addToMainMenu(menu_items)
    menu_items.alfafeed = {
        text = _("AlfaFeed"),
        sorting_hint = "tools",
        callback = function() self:open() end,
    }
end

function AlfaFeed:open()
    self.nav_stack = {}
    self:showSources()
    self:_scheduleReadStateSync()
end

function AlfaFeed:closeScreen()
    if self.screen_widget or self.settings_widget then
        local has_other = false
        for _, e in ipairs(UIManager._window_stack) do
            local w = e.widget
            if w ~= self.screen_widget and w ~= self.settings_widget then
                has_other = true
                break
            end
        end
        if not has_other then
            local FileManager = require("apps/filemanager/filemanager")
            FileManager:showFiles()
        end
    end
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    if self.screen_widget then
        UIManager:close(self.screen_widget)
        self.screen_widget = nil
    end
end

function AlfaFeed:closeSettings()
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    self:showSources()
end

function AlfaFeed:refresh()
    local cur = self.nav_stack[#self.nav_stack]
    if not cur then self:showSources() return end
    if cur.kind == "search" then self:showSearchResults(cur.query, true) return end
    if self.view_mode == "list" then
        self:showAllArticles(true)
        return
    end
    if cur.kind == "sources" then self:showSources(true) return end
    if cur.kind == "all" then self:showAllArticles(true) return end
    self:showSources()
end

function AlfaFeed:push(state, render_now)
    table.insert(self.nav_stack, state)
    if render_now ~= false then self:refresh() end
end

function AlfaFeed:goHome()
    self.nav_stack = {}
    self:showSources()
end

function AlfaFeed:listSources()
    local out = {}
    local dir = normalizePath(self.news_dir)
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then return out end
    for entry in lfs.dir(dir) do
        if entry ~= "." and entry ~= ".." then
            local full = dir .. entry
            if lfs.attributes(full, "mode") == "directory" then
                local count, latest = 0, 0
                for f in lfs.dir(full) do
                    if f ~= "." and f ~= ".." and isNewsFile(f) then
                        local p = full .. "/" .. f
                        if lfs.attributes(p, "mode") == "file" then
                            count = count + 1
                            local mt = fileMtime(p)
                            if mt > latest then latest = mt end
                        end
                    end
                end
                table.insert(out, { name = entry, path = full .. "/", count = count, latest = latest })
            end
        end
    end
    table.sort(out, function(a,b)
        if (a.latest or 0) ~= (b.latest or 0) then return (a.latest or 0) > (b.latest or 0) end
        return lower(a.name) < lower(b.name)
    end)
    return out
end

function AlfaFeed:_readingTimeLabel(relpath)
    if not self._word_sync then
        local sync_plugin = self:loadSyncPlugin()
        if not sync_plugin or type(sync_plugin.reading_time_label) ~= "function" then
            return nil
        end
        self._word_sync = sync_plugin
    end
    if type(self._word_sync.reading_time_label) ~= "function" then
        return nil
    end
    return self._word_sync:reading_time_label(relpath)
end

function AlfaFeed:collectArticles(source_path, source_name)
    local items = {}
    local opened_paths = self:_openedArticlePaths()
    if not source_path or lfs.attributes(source_path, "mode") ~= "directory" then return items end
    for entry in lfs.dir(source_path) do
        if entry ~= "." and entry ~= ".." and isNewsFile(entry) then
            local full = source_path .. entry
            if lfs.attributes(full, "mode") == "file" then
                local source = source_name or basename(source_path:gsub("/+$", ""))
                if self:itemMatchesFilter(source) then
                    local mtime = fileMtime(full)
                    local title = stripExt(entry)
                    local cat = self:categoryForSource(source)
                    local flags = self:sourceDisplayFlags(source)
                    local meta = source
                    local reading = self:_readingTimeLabel(source .. "/" .. entry)
                    if reading then meta = meta .. " · " .. reading end
                    meta = meta .. " · " .. ageText(mtime)
                    if cat and cat ~= "" then meta = meta .. " · " .. cat end
                    table.insert(items, {
                        kind = "article",
                        title = title,
                        meta = meta,
                        path = full,
                        source = source,
                        mtime = mtime,
                        opened = opened_paths[full] == true,
                        hide_title = flags.show_title == false,
                        hide_snippet = flags.show_description == false,
                        hide_image = flags.show_image == false,
                        callback = function() self:openArticle(full) end,
                        hold_callback = function() self:showArticleActions(full, title) return true end,
                    })
                end
            end
        end
    end
    table.sort(items, function(a,b)
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    return items
end

local function arrange_random_no_adjacent(list, prev_source)
    local groups, order = {}, {}
    for _, item in ipairs(list or {}) do
        local name = item.source or ""
        if not groups[name] then
            groups[name] = { items = {}, idx = 1 }
            table.insert(order, name)
        end
        table.insert(groups[name].items, item)
    end
    for _, name in ipairs(order) do
        local group = groups[name]
        for i = #group.items, 2, -1 do
            local j = math.random(i)
            group.items[i], group.items[j] = group.items[j], group.items[i]
        end
    end
    local result, prev = {}, prev_source
    while #result < #(list or {}) do
        local best_count, tied = -1, {}
        for _, name in ipairs(order) do
            local remaining = #groups[name].items - groups[name].idx + 1
            if remaining > 0 and name ~= prev then
                if remaining > best_count then
                    best_count = remaining
                    tied = { name }
                elseif remaining == best_count then
                    table.insert(tied, name)
                end
            end
        end
        if #tied == 0 then
            tied = { prev }
        end
        local pick = tied[math.random(#tied)]
        local group = groups[pick]
        table.insert(result, group.items[group.idx])
        group.idx = group.idx + 1
        prev = pick
    end
    return result
end

function AlfaFeed:_clearRandomOrder()
    if self.settings then
        self.settings:saveSetting("random_order", nil)
        self.settings:flush()
    end
end

function AlfaFeed:collectAllArticles(apply_order)
    local all = {}
    local opened_paths = self:_openedArticlePaths()
    local dir = normalizePath(self.news_dir)
    if not dir or lfs.attributes(dir, "mode") ~= "directory" then return all end
    local function walk(path, source_name)
        for entry in lfs.dir(path) do
            if entry ~= "." and entry ~= ".." then
                local full = path .. entry
                local mode = lfs.attributes(full, "mode")
                if mode == "directory" then
                    walk(full .. "/", entry)
                elseif mode == "file" and isNewsFile(entry) then
                    local source = source_name or _("Unsorted")
                    if self:itemMatchesFilter(source) then
                        local mtime = fileMtime(full)
                        local title = stripExt(entry)
                        local cat = self:categoryForSource(source)
                        local flags = self:sourceDisplayFlags(source)
                        local meta = source
                        local reading = self:_readingTimeLabel(source .. "/" .. entry)
                        if reading then meta = meta .. " · " .. reading end
                        meta = meta .. " · " .. ageText(mtime)
                        if cat and cat ~= "" then meta = meta .. " · " .. cat end
                        table.insert(all, {
                            kind = "article",
                            title = title,
                            meta = meta,
                            path = full,
                            source = source,
                            mtime = mtime,
                            opened = opened_paths[full] == true,
                            hide_title = flags.show_title == false,
                            hide_snippet = flags.show_description == false,
                            hide_image = flags.show_image == false,
                            callback = function() self:openArticle(full) end,
                            hold_callback = function() self:showArticleActions(full, title) return true end,
                        })
                    end
                end
            end
        end
    end
    walk(dir, nil)
    local order = "date_added"
    if apply_order ~= false then
        order = normalize_order_by(self.order_by)
    end
    if order == "random" and apply_order ~= false then
        local stored = self.settings and self.settings.readSetting
            and self.settings:readSetting("random_order") or nil
        local index = {}
        if type(stored) == "table" then
            for idx_, path in ipairs(stored) do
                index[path] = idx_
            end
        end
        local known, unknown = {}, {}
        for _, item in ipairs(all) do
            if index[item.path] then
                table.insert(known, item)
            else
                table.insert(unknown, item)
            end
        end
        math.randomseed(random_seed_value())
        if #known > 0 then
            table.sort(known, function(a, b) return index[a.path] < index[b.path] end)
            local last_source = known[#known] and known[#known].source or nil
            unknown = arrange_random_no_adjacent(unknown, last_source)
            for _, item in ipairs(unknown) do
                table.insert(known, item)
            end
            all = known
        else
            all = arrange_random_no_adjacent(all, nil)
        end
        if self.settings then
            local paths = {}
            for _, item in ipairs(all) do
                table.insert(paths, item.path)
            end
            self.settings:saveSetting("random_order", paths)
            self.settings:flush()
        end
        return all
    end
    local published = {}
    if order == "date_published" and apply_order ~= false then
        local plugin = self:loadSyncPlugin()
        if plugin then
            for _, cached in ipairs(plugin.cache or {}) do
                local path = cached.path
                if not path and plugin.epub_path then
                    path = plugin:epub_path(cached, self.news_dir)
                end
                if path then
                    published[path] = parse_published_epoch(cached.published_at)
                end
            end
        end
    end
    table.sort(all, function(a, b)
        local cmp = 0
        if order == "date_published" then
            local ea, eb = published[a.path], published[b.path]
            if ea and eb then
                if ea ~= eb then cmp = ea > eb and -1 or 1 end
            elseif ea then
                cmp = -1
            elseif eb then
                cmp = 1
            end
        elseif order == "feed" then
            local sa, sb = lower(a.source), lower(b.source)
            if sa ~= sb then cmp = sa < sb and -1 or 1 end
        elseif order == "name" then
            local ta, tb = lower(a.title), lower(b.title)
            if ta ~= tb then cmp = ta < tb and -1 or 1 end
        elseif order == "read" then
            if (a.opened or false) ~= (b.opened or false) then
                cmp = a.opened and -1 or 1
            end
        elseif order == "unread" then
            if (a.opened or false) ~= (b.opened or false) then
                cmp = a.opened and 1 or -1
            end
        end
        if cmp ~= 0 then return cmp < 0 end
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    return all
end

local function valid_server_url(url)
    if type(url) ~= "string" then
        return false
    end
    local rest = url:match("^https?://(%S+)$")
    if not rest then
        return false
    end
    local hostport = rest:match("^([^/]+)")
    local host = hostport:match("^(.+):%d+$") or hostport
    if host:match("^%b[]$") then
        return host:match("^%[[0-9a-fA-F:]+%]$") ~= nil
    end
    if not host:match("^[A-Za-z0-9.-]+$") then
        return false
    end
    if host:sub(1, 1) == "." or host:sub(1, 1) == "-" or host:sub(-1) == "." or host:sub(-1) == "-" then
        return false
    end
    if host:find("..", 1, true) then
        return false
    end
    return host == "localhost" or host:find(".", 1, true) ~= nil
end

function AlfaFeed:_tcp_connect(host, port, timeout)
    local socket = require("socket")
    local conn = socket.tcp()
    conn:settimeout(timeout)
    local ok, err = conn:connect(host, port)
    conn:close()
    return ok ~= nil, err
end

function AlfaFeed:_hostReachable(url)
    local scheme = url:match("^(https?)://")
    local rest = url:match("^https?://(%S+)$")
    if not scheme or not rest then
        return false, "invalid URL"
    end
    local hostport = rest:match("^([^/]+)")
    local host, port = hostport:match("^(.+):(%d+)$")
    if not host then
        host = hostport
        port = scheme == "https" and "443" or "80"
    end
    if host:match("^%b[]$") then
        host = host:sub(2, -2)
    end
    return self:_tcp_connect(host, tonumber(port), SERVER_REACH_TIMEOUT)
end

function AlfaFeed:_serverAccount()
    local account = self.server_account
    if type(account) ~= "table" then
        return nil
    end
    local url = tostring(account.url or ""):gsub("/+$", "")
    local username = tostring(account.username or "")
    local password = tostring(account.password or "")
    if url == "" or username == "" or password == "" then
        return nil
    end
    return { url = url, username = username, password = password }
end

function AlfaFeed:loadSyncPlugin()
    local path = (self.path and (self.path .. "/sync.lua")) or (DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin/sync.lua")
    local ok, AlfaFeedSync = pcall(dofile, path)
    if not ok or type(AlfaFeedSync) ~= "table" then
        return nil, AlfaFeedSync
    end
    local plugin = AlfaFeedSync:new({})
    plugin.server_account = self:_serverAccount()
    return plugin
end

function AlfaFeed:_networkOnline()
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.isOnline then
        return NetworkMgr:isOnline()
    end
    return false
end

function AlfaFeed:_runReadStateSync()
    local plugin = self:loadSyncPlugin()
    if not plugin then return end
    local result = plugin:sync_read_state(self.news_dir)
    self:_applyReadPaths(result and result.read_paths)
    local opened = self.settings and self.settings:readSetting("opened_articles") or {}
    local queued = false
    for _, article in ipairs(plugin.cache or {}) do
        if article.server_id and not article.is_read then
            local path = plugin:epub_path(article, self.news_dir)
            if path and opened[path] then
                if plugin:queue_read_mark(article.server_id) then
                    queued = true
                end
            end
        end
    end
    if queued then
        plugin:_flush_read_marks()
    end
    if self.screen_widget and result and result.read_marked and result.read_marked > 0 then
        self:refresh()
    end
end

function AlfaFeed:_flushPendingReadMarks()
    local plugin = self:loadSyncPlugin()
    if not plugin then return end
    plugin:_flush_read_marks()
end

function AlfaFeed:_scheduleReadStateSync()
    if self._read_state_sync_scheduled then return end
    self._read_state_sync_scheduled = true
    UIManager:scheduleIn(0.5, function()
        self._read_state_sync_scheduled = false
        if self:_networkOnline() then
            if self.screen_widget then
                self:_runReadStateSync()
            else
                self:_flushPendingReadMarks()
            end
        end
    end)
end

function AlfaFeed:onNetworkConnected()
    self:_scheduleReadStateSync()
end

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

function AlfaFeed:makeScreen(title, items, opts)
    opts = opts or {}
    self:closeScreen()
    local screen
    screen = NewsScreen:new{
        title = title,
        items = items,
        view_mode = self.view_mode,
        logo_path = (self.path and (self.path .. "/logo.svg"))
            or (DataStorage:getDataDir() .. "/plugins/alfafeed.koplugin/logo.svg"),
        on_home = function() self:goHome() end,
        on_settings = function() self:showSettings() end,
        on_close = function() self:closeScreen() end,
        on_search = function() self:openSearch() end,
        on_filter = function() self:openViewFilterDialog() end,
        on_sync = function() self:syncNow() end,
        navbar_left = opts.navbar_left,
        navbar_right = opts.navbar_right,
        footer_count = opts.footer_count,
        footer_filter = opts.footer_filter,
        footer_text = opts.footer_text,
        compact_rows = opts.compact_rows,
        show_parent = self,
    }
    self.screen_widget = screen
    UIManager:show(screen)
end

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

local SettingsScreen = InputContainer:extend{
    items = nil,
    show_parent = nil,
    close_button = nil,
    covers_fullscreen = true,
    title = nil,
    on_close = nil,
    on_back = nil,
}

function SettingsScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self:build()
end

function SettingsScreen:build()
    local sw, sh = Screen:getWidth(), Screen:getHeight()
    local function settingsNavCallback(use_back)
        return function()
            if use_back and self.on_back then
                self.on_back()
            elseif self.on_close then
                self.on_close()
            else
                self.show_parent:closeSettings()
            end
        end
    end
    local top_bar, close_widget, nav_widgets = buildNavBar({
        width = sw,
        title = self.title or _("Settings"),
        title_face = "cfont",
        title_size = 22,
        show_parent = self,
        left = {
            { icon = "chevron.left", callback = settingsNavCallback(true) },
        },
        right = {
            { icon = "close", id = "close", callback = settingsNavCallback(false) },
        },
    })
    self.close_button = close_widget
    self.nav_widgets = nav_widgets

    local sep = LineWidget:new{
        dimen = Geom:new{ w = sw, h = Size.line.medium },
        background = Blitbuffer.COLOR_DARK_GRAY,
    }
    local row_h = math.floor(Size.item.height_large * 1.2)
    local rows = {}
    for _, entry in ipairs(self.items or {}) do
        table.insert(rows, SettingsRow:new{
            width = sw,
            height = row_h,
            icon = entry.icon,
            title = entry.title,
            on_tap = entry.callback,
            right_icon = entry.right_icon,
            show_parent = self.show_parent,
        })
    end
    self[1] = FrameContainer:new{
        padding = 0,
        bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        width = sw,
        height = sh,
        VerticalGroup:new{
            top_bar,
            sep,
            VerticalGroup:new(rows),
        },
    }
end

function AlfaFeed:showSettings()
    local entries = {
        { name = _("Article expiration"), icon = "info", issue = 27 },
        { name = _("Feeds"), icon = "appbar.menu", issue = 29 },
        { name = _("Servers"), icon = "wifi", issue = 118 },
        { name = _("Fetch-time tag/category filtering"), icon = "appbar.search", issue = 26 },
        { name = _("Storage"), icon = "storage", issue = 24 },
        { name = _("Credits & sponsorship"), icon = "star.full", issue = 28 },
    }
    local items = {}
    for idx_, entry in ipairs(entries) do
        local callback
        if entry.issue == 29 then
            callback = function() self:showFeedManager() end
        elseif entry.issue == 118 then
            callback = function() self:showServersList() end
        elseif entry.issue == 24 then
            callback = function() self:showStorage() end
        else
            callback = function()
                UIManager:show(InfoMessage:new{
                    text = T(_("%1: coming soon (issue #%2)"), entry.name, entry.issue),
                    timeout = 3,
                })
            end
        end
        table.insert(items, {
            icon = entry.icon,
            title = entry.name,
            callback = callback,
        })
    end
    if self.screen_widget then
        UIManager:close(self.screen_widget)
        self.screen_widget = nil
    end
    self.settings_widget = SettingsScreen:new{ items = items, show_parent = self }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:showServersList()
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    local account = self:_refreshServerAccount()
    local items = {}
    if account.url ~= "" then
        table.insert(items, {
            icon = "wifi",
            title = account.url,
            callback = function() self:showServerAccount() end,
        })
    else
        table.insert(items, {
            icon = "wifi",
            title = _("No servers configured"),
            callback = function() end,
        })
    end
    table.insert(items, {
        icon = "plus",
        title = _("Add server"),
        callback = function() self:showServerAccount(true) end,
    })
    self.settings_widget = SettingsScreen:new{
        items = items,
        show_parent = self,
        title = _("Servers"),
        on_close = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:showSettings()
        end,
    }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:showServerAccount(fresh)
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    if fresh then
        self.server_account = { url = "", username = "", password = "" }
    else
        self:_refreshServerAccount()
    end
    local account = self.server_account
    local function masked(value)
        return value ~= "" and "••••••" or _("Not set")
    end
    local function editAccountField(field, title, hint, input_type)
        local dialog
        local buttons = {
            {
                text = _("Cancel"),
                id = "close",
                callback = function()
                    UIManager:close(dialog)
                end,
            },
        }
        table.insert(buttons, {
            text = _("Save"),
            is_enter_default = true,
            callback = function()
                local value = dialog:getInputText() or ""
                local function finish_save()
                    account[field] = value
                    self.settings:saveSetting("server_url", self.server_account.url or "")
                    self.settings:saveSetting("server_username", self.server_account.username or "")
                    self.settings:saveSetting("server_password", self.server_account.password or "")
                    self.settings:flush()
                    UIManager:close(dialog)
                    UIManager:nextTick(function() self:showServerAccount() end)
                end
                if field == "url" then
                    value = value:match("^%s*(.-)%s*$") or ""
                    value = value:gsub("/+$", "")
                    if value ~= "" and not value:match("^https?://") then
                        value = "http://" .. value
                    end
                    if value ~= "" and not valid_server_url(value) then
                        show_feedback_modal(_("Invalid server URL"),
                            _("Enter a valid server URL, for example http://192.168.1.94:8023"))
                        return
                    end
                    if value ~= "" then
                        local busy = InfoMessage:new{ text = _("Checking host…") }
                        UIManager:show(busy)
                        UIManager:nextTick(function()
                            local call_ok, reachable, reach_err = pcall(function()
                                return self:_hostReachable(value)
                            end)
                            UIManager:close(busy)
                            if call_ok and reachable then
                                finish_save()
                                return
                            end
                            show_feedback_modal(_("Server unreachable"),
                                T(_("Could not reach %1: %2\n\nCheck the server address and that the server is running."),
                                    value, tostring(reach_err or reachable or "connection failed")))
                        end)
                        return
                    end
                end
                finish_save()
            end,
        })
        dialog = InputDialog:new{
            title = title,
            input = account[field] or "",
            hint = hint,
            input_type = input_type == "password" and nil or input_type,
            text_type = input_type == "password" and "password" or nil,
            buttons = { buttons },
        }
        show_modal(dialog)
        dialog:onShowKeyboard()
    end
    local items = {
        {
            icon = "wifi",
            title = T(_("Server: %1"), account.url ~= "" and account.url or _("Not set")),
            callback = function() editAccountField("url", _("Server URL"), "https://fresh.example.com") end,
        },
        {
            icon = "info",
            title = T(_("Username: %1"), account.username ~= "" and account.username or _("Not set")),
            callback = function() editAccountField("username", _("Username")) end,
        },
        {
            icon = "info",
            title = T(_("Password: %1"), masked(account.password)),
            callback = function() editAccountField("password", _("Password"), nil, "password") end,
        },
        {
            icon = "wifi",
            title = _("Test connection"),
            callback = function()
                self:_testServerConnection(function() self:_openServerPicker() end)
            end,
        },
    }
    self.settings_widget = SettingsScreen:new{
        items = items,
        show_parent = self,
        title = _("Server account"),
        on_close = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:showSettings()
        end,
    }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:_testServerConnection(on_success)
    local raw_account = self:_refreshServerAccount()
    local missing = {}
    if tostring(raw_account.url or ""):match("^%s*$") then
        table.insert(missing, _("Server URL"))
    end
    if tostring(raw_account.username or ""):match("^%s*$") then
        table.insert(missing, _("Username"))
    end
    if tostring(raw_account.password or "") == "" then
        table.insert(missing, _("Password"))
    end
    if #missing > 0 then
        show_feedback_modal(_("Server account incomplete"),
            T(_("Missing: %1. Fill every field, then test again."), table.concat(missing, ", ")))
        return
    end
    local account = self:_serverAccount()
    if not account or not valid_server_url(account.url) then
        show_feedback_modal(_("Invalid server URL"),
            _("Enter a valid server URL, for example http://192.168.1.94:8023"))
        return
    end
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        show_feedback_modal(_("AlfaFeed unavailable"),
            T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)))
        return
    end
    local busy = InfoMessage:new{ text = _("Connecting…") }
    UIManager:show(busy)
    UIManager:nextTick(function()
        local ok_fetch, subs, err = pcall(function()
            return sync_plugin:_greader_subscriptions()
        end)
        UIManager:close(busy)
        if not ok_fetch then
            subs, err = nil, tostring(subs)
        end
        if not subs then
            local hint = ""
            local url = tostring(account.url or "")
            if not tostring(err):match("^HTTP/")
                and (url:match("^https://192%.168%.") or url:match("^https://10%.")
                or url:match("^https://172%.1[6-9]%.") or url:match("^https://172%.2[0-9]%.")
                or url:match("^https://172%.3[01]%."))
                then
                hint = " " .. _("Hint: local servers usually use http://, not https://.")
            end
            logger.warn("AlfaFeed server connection failed:", tostring(err))
            show_feedback_modal(_("Connection failed"),
                T(_("Connection failed: %1"), tostring(err)) .. hint)
            return
        end
        logger.info("AlfaFeed server connection ok")
        show_feedback_modal(_("Connected"),
            _("Server is alive ✅"), on_success)
    end)
end

function AlfaFeed:showStorage()
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        UIManager:show(InfoMessage:new{
            text = T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)),
            timeout = 3,
        })
        return
    end
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    local items = {
        {
            icon = "storage",
            title = _("Feeds usage"),
            callback = function() self:showStorageUsage(sync_plugin) end,
        },
        {
            icon = "clean-cache",
            title = _("Clean cache"),
            callback = function() self:confirmCleanCache(sync_plugin) end,
        },
    }
    self.settings_widget = SettingsScreen:new{
        items = items,
        show_parent = self,
        title = _("Storage"),
        on_back = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:showSettings()
        end,
        on_close = function()
            if self.settings_widget then
                UIManager:close(self.settings_widget)
                self.settings_widget = nil
            end
            self:goHome()
        end,
    }
    UIManager:show(self.settings_widget)
end

function AlfaFeed:showStorageUsage(sync_plugin)
    sync_plugin = sync_plugin or self:loadSyncPlugin()
    if not sync_plugin then
        UIManager:show(InfoMessage:new{
            text = _("AlfaFeed sync unavailable"),
            timeout = 3,
        })
        return
    end
    local usage = sync_plugin:storage_usage(self.news_dir)
    logger.info("AlfaFeed feeds usage", "total=" .. usage.total,
        "sources=" .. #usage.sources, "articles=" .. usage.count)
    local function count_label(count, bytes)
        local size = sync_plugin:_format_bytes(bytes)
        if count == 1 then
            return T(_("%1 article · %2"), count, size)
        end
        return T(_("%1 articles · %2"), count, size)
    end
    local items = {}
    if #usage.sources == 0 then
        table.insert(items, { title = _("No articles downloaded") })
    else
        for _, row in ipairs(usage.sources) do
            local meta = count_label(row.count, row.bytes)
            local item = {
                title = row.root and _("News folder") or row.name,
                meta = meta,
            }
            if not row.root then
                local source_name = row.name
                item.callback = function() self:confirmCleanSource(sync_plugin, source_name) end
            end
            table.insert(items, item)
        end
    end
    self:makeScreen(_("Feeds usage"), items, {
        footer_text = count_label(usage.count, usage.total),
        navbar_left = { { icon = "chevron.left", callback = function() self:_storageUsageBack() end } },
        navbar_right = { { icon = "close", callback = function() self:goHome() end } },
    })
end

function AlfaFeed:_storageUsageBack()
    self:closeScreen()
    self:showStorage()
end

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

function AlfaFeed:confirmCleanSource(sync_plugin, source_name)
    local manifest = sync_plugin:source_deletion_manifest(source_name, self.news_dir)
    local lines = {
        T(_("%1 EPUB files (%2, embedded images included) will be deleted."),
            manifest.epubs, sync_plugin:_format_bytes(manifest.epub_bytes)),
    }
    if manifest.sidecars > 0 then
        table.insert(lines, T(_("%1 sidecar folders (%2) will be deleted."),
            manifest.sidecars, sync_plugin:_format_bytes(manifest.sidecar_bytes)))
    end
    if manifest.other_files > 0 then
        table.insert(lines, T(_("%1 other files (%2) will be deleted."),
            manifest.other_files, sync_plugin:_format_bytes(manifest.other_bytes)))
    end
    if manifest.cache_entries > 0 then
        table.insert(lines, T(_("%1 cached articles for this source will be removed."),
            manifest.cache_entries))
    end
    if manifest.queued > 0 then
        table.insert(lines, T(_("%1 queued articles will be removed."), manifest.queued))
    end
    local icon_size = math.floor(Size.item.height_large * 0.55)
    local modal_rows = {}
    for _, line in ipairs(lines) do
        local row_children = {}
        local icon_widget = self.path and makeImage(self.path .. "/icons/play.svg", icon_size, icon_size)
        if icon_widget then
            table.insert(row_children, icon_widget)
            table.insert(row_children, HorizontalSpan:new{ width = Size.padding.small })
        end
        table.insert(row_children, TextBoxWidget:new{
            text = line,
            width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
            face = Font:getFace("smallinfofont"),
        })
        table.insert(modal_rows, HorizontalGroup:new{
            align = "top",
            unpack(row_children),
        })
    end
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        _added_widgets = {
            bold_modal_title(T(_("Clean data from %1?"), source_name)),
            VerticalSpan:new{ width = Size.padding.default },
            VerticalGroup:new(modal_rows),
        },
        buttons = {
            {
                { text = _("Cancel"), icon = "close", callback = function()
                    close_modal(dialog)
                end },
                { text = _("Delete"), icon = "trash", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    local deleted = sync_plugin:clean_source(source_name, self.news_dir)
                    UIManager:show(InfoMessage:new{
                        text = T(_("%1 EPUB files deleted (%2)."),
                            deleted.epubs, sync_plugin:_format_bytes(deleted.total_bytes)),
                        timeout = 3,
                    })
                    self:showStorageUsage(sync_plugin)
                end },
            },
        },
    }
    show_modal(dialog)
end

function AlfaFeed:confirmCleanCache(sync_plugin)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        _added_widgets = {
            bold_modal_title(_("Clean cache?")),
            VerticalSpan:new{ width = Size.padding.default },
            TextBoxWidget:new{
                text = _("All cached articles and exported EPUB files will be deleted. "
                    .. "Your feeds stay configured, and the next sync fetches everything fresh."),
                width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 2 / 3),
                face = Font:getFace("infofont"),
            },
        },
        buttons = {
            {
                { text = _("Cancel"), icon = "close", callback = function()
                    close_modal(dialog)
                end },
                { text = _("Clean cache"), icon = "refresh", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    local counts = sync_plugin:clean_cache(self.news_dir)
                    UIManager:show(InfoMessage:new{
                        text = T(_("%1 cached articles, %2 queued and %3 files deleted."),
                            counts.articles, counts.queued, counts.files),
                        timeout = 3,
                    })
                end },
            },
        },
    }
    show_modal(dialog)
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

function AlfaFeed:showFeedManager()
    local sync_plugin, load_err = self:loadSyncPlugin()
    if not sync_plugin then
        UIManager:show(InfoMessage:new{
            text = T(_("AlfaFeed sync unavailable: %1"), tostring(load_err)),
            timeout = 3,
        })
        return
    end
    if self.settings_widget then
        UIManager:close(self.settings_widget)
        self.settings_widget = nil
    end
    self._display_sync_plugin = nil
    local items = {}
    for i = 1, #sync_plugin.sources do
        local source = sync_plugin.sources[i]
        local state = (source.enabled ~= false and _("enabled") or _("disabled"))
            .. " · " .. (source.fetch_images ~= false and _("images on") or _("images off"))
        if sync_plugin:source_is_broken(source) then
            state = state .. " · " .. _("broken")
        end
        table.insert(items, {
            kind = "folder",
            title = source.name,
            meta = (source.transport == "account" and _("Server account") or source.url) .. " · " .. state,
            snippet = _("Tap to edit this source."),
            icon_path = sync_plugin:icon_path(source),
            badge_icon = source.transport == "account" and "wifi"
                or (source.origin == "opml" and "appbar.filebrowser" or "appbar.navigation"),
            callback = function() self:openSourceEditor(sync_plugin, source) end,
        })
    end
    if #items == 0 then
        table.insert(items, {
            kind = "folder",
            title = _("No sources"),
            meta = _("No feeds configured."),
            snippet = _("Add feeds to feeds.opml in the AlfaFeed data folder."),
            callback = function() end,
        })
    end
    self:makeScreen(T(_("Feeds · %1"), #sync_plugin.sources), items, {
        compact_rows = true,
        navbar_left = {
            { icon = "chevron.left", callback = function() self:showSettings() end },
        },
        navbar_right = {
            { icon = "plus", callback = function() self:_showAddFeedChooser(sync_plugin) end },
            { icon = "close", id = "close", callback = function() self:showAllArticles() end },
        },
    })
end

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

function AlfaFeed:openSourceEditor(sync_plugin, source, preset)
    local ButtonDialog = require("ui/widget/buttondialog")
    local is_new = source == nil
    local source_url = source and (source.opml_url or source.url) or nil
    local enabled = not source or source.enabled ~= false
    local fetch_images = not source or source.fetch_images ~= false
    local edited_name = source and source.name or ""
    local edited_url = source and source.url or ""
    local name_baseline = edited_name
    local adv = sync_plugin:source_defaults()
    if source then
        for k in pairs(adv) do
            if source[k] ~= nil then
                adv[k] = source[k]
            end
        end
    end
    if not self.category_map then
        self:loadCategoryMap()
    end
    local category = self:categoryForSource(edited_name) or ""
    local transport = adv.transport or "direct"
    local server_id = adv.server_id or ""
    local origin = adv.origin or "url"
    if type(preset) == "table" then
        transport = preset.transport or transport
        server_id = preset.server_id or server_id
        if transport == "account" then
            origin = "account"
        end
        if preset.url and preset.url ~= "" then
            edited_url = preset.url
        end
        if preset.name and preset.name ~= "" then
            edited_name = preset.name
            name_baseline = preset.name
        end
    end
    local icon_filename = source and source.icon or ""
    local dialog
    local form
    local showAdvanced, showAdvancedMore
    local persist
    local function closeDialog()
        if dialog then
            UIManager:close(dialog)
        end
    end
    local function reopen(fn)
        closeDialog()
        UIManager:nextTick(fn)
    end
    local function harvest()
        category = category:match("^%s*(.-)%s*$") or ""
    end
    local function refreshForm()
        harvest()
        form.url_text = edited_url
        form.name_text = edited_name
        form.category_text = category
        form.icon_text = icon_filename ~= "" and icon_filename or nil
        form.transport_text = transport == "account" and _("Server account") or _("Direct")
        form.enabled = enabled
        form.fetch_images = fetch_images
        form:build()
        UIManager:setDirty(form, function() return "full", form.dimen end)
    end
    local function toggleRow(label, value, set_value, reopen_fn)
        return { text = (value and "✓ " or "") .. label, callback = function()
            set_value(not value)
            persist()
            reopen(reopen_fn)
        end }
    end
    local function askList(field, title, reopen_fn)
        local list_dialog
        list_dialog = InputDialog:new{
            title = title,
            input = table.concat(adv[field] or {}, ", "),
            buttons = {
                {
                    { text = _("Cancel"), id = "close", callback = function() UIManager:close(list_dialog) end },
                    { text = _("Set"), is_enter_default = true, callback = function()
                        local raw = list_dialog:getInputText() or ""
                        local out = {}
                        for part in (raw .. ","):gmatch("(.-),") do
                            local trimmed = part:match("^%s*(.-)%s*$")
                            if trimmed and trimmed ~= "" then
                                table.insert(out, trimmed)
                            end
                        end
                        adv[field] = out
                        UIManager:close(list_dialog)
                        persist()
                        UIManager:nextTick(reopen_fn)
                    end },
                },
            },
        }
        show_modal(list_dialog)
        list_dialog:onShowKeyboard()
    end
    local function cycleValue(current, values)
        for idx_, v in ipairs(values) do
            if v == current then
                return values[idx_ % #values + 1]
            end
        end
        return values[1]
    end
    showAdvanced = function()
        dialog = ButtonDialog:new{
            title = _("Advanced"),
            title_align = "center",
            buttons = {
                { toggleRow(_("Show title"), adv.show_title, function(v) adv.show_title = v end, showAdvanced) },
                { toggleRow(_("Show author"), adv.show_author, function(v) adv.show_author = v end, showAdvanced) },
                { toggleRow(_("Show date"), adv.show_date, function(v) adv.show_date = v end, showAdvanced) },
                { toggleRow(_("Show image"), adv.show_image, function(v) adv.show_image = v end, showAdvanced) },
                {
                    toggleRow(_("Show description"), adv.show_description, function(v)
                        adv.show_description = v
                    end, showAdvanced)
                },
                {
                    toggleRow(_("Report if broken"), adv.report_broken, function(v)
                        adv.report_broken = v
                    end, showAdvanced)
                },
                {
                    { text = T(_("Content mode: %1"),
                        adv.content_mode == "plain" and _("Plain text") or _("Summary")), callback = function()
                        adv.content_mode = adv.content_mode == "plain" and "summary" or "plain"
                        persist()
                        reopen(showAdvanced)
                    end },
                },
                {
                    { text = T(_("Date preference: %1"),
                        adv.date_preference == "updated" and _("Updated first")
                            or _("Published first")), callback = function()
                        adv.date_preference = adv.date_preference == "updated" and "published" or "updated"
                        persist()
                        reopen(showAdvanced)
                    end },
                },
                {
                    { text = _("More…"), callback = function() reopen(showAdvancedMore) end },
                    { text = _("Back"), callback = function() closeDialog() end },
                },
            },
        }
        show_modal(dialog)
    end
    showAdvancedMore = function()
        dialog = ButtonDialog:new{
            title = _("Advanced"),
            title_align = "center",
            buttons = {
                {
                    { text = T(_("Timeout: %1 s"), adv.fetch_timeout), callback = function()
                        adv.fetch_timeout = cycleValue(adv.fetch_timeout, { 10, 30, 60, 120 })
                        persist()
                        reopen(showAdvancedMore)
                    end },
                },
                {
                    { text = T(_("Max items: %1"), adv.max_keep), callback = function()
                        adv.max_keep = cycleValue(adv.max_keep, { 50, 100, 200, 500 })
                        persist()
                        reopen(showAdvancedMore)
                    end },
                },
                {
                    { text = T(_("Articles per sync: %1"), adv.max_per_feed), callback = function()
                        adv.max_per_feed = cycleValue(adv.max_per_feed, { 5, 10, 20, 50, 100, 200 })
                        persist()
                        reopen(showAdvancedMore)
                    end },
                },
                {
                    { text = T(_("Keyword blacklist: %1"), #adv.keywords_blacklist > 0
                        and table.concat(adv.keywords_blacklist, ", ") or _("None")), callback = function()
                        askList("keywords_blacklist", _("Keyword blacklist"), showAdvancedMore)
                    end },
                },
                {
                    { text = T(_("Keyword whitelist: %1"), #adv.keywords_whitelist > 0
                        and table.concat(adv.keywords_whitelist, ", ") or _("None")), callback = function()
                        askList("keywords_whitelist", _("Keyword whitelist"), showAdvancedMore)
                    end },
                },
                {
                    { text = T(_("Tags: %1"), #adv.tags > 0
                        and table.concat(adv.tags, ", ") or _("None")), callback = function()
                        askList("tags", _("Tags"), showAdvancedMore)
                    end },
                },
                {
                    { text = _("Back"), callback = function() reopen(showAdvanced) end },
                },
            },
        }
        show_modal(dialog)
    end
    local persisted_url = source_url
    persist = function()
        harvest()
        local name_touched = edited_name ~= name_baseline
        local function fail(text)
            show_feedback_modal(_("Could not save source"), text)
        end
        if edited_url == "" then
            fail(_("Feed URL is required."))
            return false
        end
        local placeholder_name = edited_name ~= "" and edited_name or "x"
        local valid_name, valid_url = sync_plugin:validate_source_edit(placeholder_name, edited_url)
        if not valid_name then
            fail(T(_("Could not save source: %1"), tostring(valid_url)))
            return false
        end
        if edited_name ~= "" then
            edited_name = valid_name
        end
        local creating = persisted_url == nil
        local url_changed = not creating and valid_url ~= persisted_url
        edited_url = valid_url
        local probed_icon_url = nil
        if (creating or url_changed) and transport ~= "account" then
            local probe_ok, probe = pcall(function()
                return sync_plugin:probe_feed(valid_url)
            end)
            if probe_ok and type(probe) == "table" then
                probed_icon_url = probe.icon_url
                if not name_touched then
                    if probe.title and probe.title ~= "" then
                        edited_name = probe.title
                    else
                        local derived = valid_url:match("^https?://([^/%s]+)")
                        if derived then
                            edited_name = derived:gsub("^www%.", "")
                        end
                    end
                end
            elseif not name_touched and edited_name == "" then
                local derived = valid_url:match("^https?://([^/%s]+)")
                if derived then
                    edited_name = derived:gsub("^www%.", "")
                end
            end
            if url_changed then
                icon_filename = ""
            end
        end
        local final_name, final_url = sync_plugin:validate_source_edit(edited_name, edited_url)
        if not final_name then
            fail(T(_("Could not save source: %1"), tostring(final_url)))
            return false
        end
        edited_name, edited_url = final_name, final_url
        if probed_icon_url then
            local downloaded = sync_plugin:download_icon(probed_icon_url, edited_url)
            if downloaded then
                icon_filename = downloaded
            end
        end
        local opts = {
            content_mode = adv.content_mode,
            date_preference = adv.date_preference,
            fetch_timeout = adv.fetch_timeout,
            show_title = adv.show_title,
            show_author = adv.show_author,
            show_date = adv.show_date,
            show_image = adv.show_image,
            show_description = adv.show_description,
            max_keep = adv.max_keep,
            max_per_feed = adv.max_per_feed,
            report_broken = adv.report_broken,
            keywords_blacklist = adv.keywords_blacklist,
            keywords_whitelist = adv.keywords_whitelist,
            tags = adv.tags,
            icon = icon_filename or "",
            transport = transport,
            server_id = server_id,
            origin = origin,
        }
        local ok, err
        if persisted_url then
            ok, err = sync_plugin:save_source_edit(
                persisted_url, final_name, final_url, enabled, fetch_images, opts)
        else
            ok, err = sync_plugin:add_source(final_name, final_url, enabled, fetch_images, opts)
        end
        if not ok then
            fail(T(_("Could not save source: %1"), tostring(err)))
            return false
        end
        persisted_url = final_url
        self:saveCategoryForSource(source and source.name, edited_name, category)
        self._display_sync_plugin = nil
        return true
    end
    local function editField(kind)
        local InputDialog = require("ui/widget/inputdialog")
        local value, title, hint
        if kind == "url" then
            value, title, hint = edited_url, _("Feed URL"), "https://"
        elseif kind == "name" then
            value, title, hint = edited_name, _("Name"), _("Auto from feed title")
        else
            value, title, hint = category, _("Category"), _("Uncategorized")
        end
        local dialog
        dialog = InputDialog:new{
            title = title,
            input = value,
            hint = hint,
            buttons = {
                {
                    {
                        text = _("Cancel"),
                        id = "close",
                        callback = function()
                            UIManager:close(dialog)
                        end,
                    },
                    {
                        text = _("Save"),
                        is_enter_default = true,
                        callback = function()
                            local new_value = dialog:getInputText() or ""
                            if kind == "url" then
                                edited_url = new_value
                            elseif kind == "name" then
                                edited_name = new_value
                            else
                                category = new_value
                            end
                            UIManager:close(dialog)
                            persist()
                            refreshForm()
                        end,
                    },
                },
            },
        }
        show_modal(dialog)
        dialog:onShowKeyboard()
    end
    local function onTransport()
        if transport == "account" then
            transport = "direct"
            server_id = ""
            origin = "url"
            persist()
            refreshForm()
            return
        end
        if not self:_serverAccount() then
            UIManager:show(InfoMessage:new{
                text = _("Configure a server account first: Feeds (+), Server account."),
                timeout = 5,
            })
            return
        end
        self:_pickServerFeed(sync_plugin, function(feed)
            transport = "account"
            server_id = feed.id
            origin = "account"
            if feed.html_url and feed.html_url ~= "" then
                edited_url = feed.html_url
            elseif edited_url == "" then
                edited_url = "account://" .. feed.id
            end
            edited_name = feed.title
            name_baseline = feed.title
            persist()
            refreshForm()
        end)
    end
    form = FeedFormScreen:new{
        title = is_new and _("Add feed") or _("Edit feed"),
        url_text = edited_url,
        name_text = edited_name,
        category_text = category,
        icon_text = icon_filename ~= "" and icon_filename or nil,
        transport_text = transport == "account" and _("Server account") or _("Direct"),
        enabled = enabled,
        fetch_images = fetch_images,
        show_parent = self,
        on_back = function() self:showFeedManager() end,
        on_close = function() self:showFeedManager() end,
        on_edit_url = function() editField("url") end,
        on_edit_name = function() editField("name") end,
        on_edit_category = function() editField("category") end,
        on_toggle_enabled = function()
            enabled = not enabled
            if form.enabled_switch then
                form.enabled_switch.checked = enabled
                UIManager:setDirty(form, function() return "ui", form.enabled_switch.dimen end)
            end
            persist()
        end,
        on_transport = function() onTransport() end,
        on_toggle_fetch_images = function()
            fetch_images = not fetch_images
            if form.fetch_switch then
                form.fetch_switch.checked = fetch_images
                UIManager:setDirty(form, function() return "ui", form.fetch_switch.dimen end)
            end
            persist()
        end,
        on_advanced = function() showAdvanced() end,
    }
    if preset and is_new then
        persist()
    end
    self:closeScreen()
    self.screen_widget = form
    UIManager:show(form)
end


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
    self:makeScreen(T(_("Search: %1 (%2)"), query, #items), items)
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

function AlfaFeed:isNewsEpub(path)
    if not path then return false end
    if not lower(path):match("%.epub$") then return false end
    local dir = normalizePath(self.news_dir)
    if not dir then return false end
    return path:sub(1, #dir) == dir
end

function AlfaFeed:neighborArticlePaths(current)
    local dir = dirname(current) .. "/"
    local source = basename(dir:gsub("/+$", ""))
    if lfs.attributes(dir, "mode") ~= "directory" then return nil, nil end
    local entries = {}
    for entry in lfs.dir(dir) do
        if entry ~= "." and entry ~= ".." and isNewsFile(entry) then
            local full = dir .. entry
            if lfs.attributes(full, "mode") == "file" and self:itemMatchesFilter(source) then
                table.insert(entries, { path = full, title = stripExt(entry), mtime = fileMtime(full) })
            end
        end
    end
    table.sort(entries, function(a, b)
        if (a.mtime or 0) ~= (b.mtime or 0) then return (a.mtime or 0) > (b.mtime or 0) end
        return lower(a.title) < lower(b.title)
    end)
    for idx_, it in ipairs(entries) do
        if it.path == current then
            local nxt = entries[idx_ + 1] or entries[1]
            local prv = entries[idx_ - 1] or entries[#entries]
            if nxt and nxt.path == current then nxt = nil end
            if prv and prv.path == current then prv = nil end
            return prv and prv.path or nil, nxt and nxt.path or nil
        end
    end
    return nil, nil
end

function AlfaFeed:nextArticlePath(current)
    local _, nxt = self:neighborArticlePaths(current)
    return nxt
end

function AlfaFeed:prevArticlePath(current)
    local prv = self:neighborArticlePaths(current)
    return prv
end

function AlfaFeed:backToNewsList()
    self:closeEndDocumentWidgets()
    self:open()
    local ReaderUI = require("apps/reader/readerui")
    local reader = ReaderUI.instance
    if reader then UIManager:close(reader) end
end

function AlfaFeed:closeEndDocumentWidgets()
    local stack = UIManager._window_stack
    if type(stack) == "table" then
        for idx_ = #stack, 1, -1 do
            local entry = stack[idx_]
            local widget = entry and (entry.widget or entry)
            local is_finish = widget and (widget.name == "end_document" or widget.name == "zen_end_book")
            if is_finish and widget ~= self.eoa_dialog then UIManager:close(widget) end
        end
        return
    end
    for _ = 1, 5 do
        local top = UIManager:getTopmostVisibleWidget()
        local is_finish = top and (top.name == "end_document" or top.name == "zen_end_book")
        if not is_finish or top == self.eoa_dialog then break end
        UIManager:close(top)
    end
end

function AlfaFeed:showEndOfArticleDialog(current, prev_path, next_path)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local function closeDialog()
        if dialog then UIManager:close(dialog) end
    end
    dialog = ButtonDialog:new{
        name = "zen_end_book",
        title = T(_("End of article\n%1"), BD.filename(basename(current))),
        title_align = "center",
        buttons = {
            {
                {
                    text = _("Previous article"),
                    enabled = prev_path ~= nil,
                    callback = function()
                        closeDialog()
                        self:closeEndDocumentWidgets()
                        self:closeScreen()
                        self:openArticle(prev_path)
                    end,
                },
                {
                    text = _("Next article"),
                    enabled = next_path ~= nil,
                    callback = function()
                        closeDialog()
                        self:closeEndDocumentWidgets()
                        self:closeScreen()
                        self:openArticle(next_path)
                    end,
                },
            },
            { { text = _("Back to AlfaFeed"), callback = function() closeDialog(); self:backToNewsList() end } },
            { { text = _("Close"), callback = function() closeDialog(); self:backToNewsList() end } },
        },
    }
    self.eoa_dialog = dialog
    show_modal(dialog)
    return dialog
end

function AlfaFeed:onEndOfBook()
    local document = self.ui and self.ui.document
    if not document or not self:isNewsEpub(document.file) then return end
    local current = document.file
    local prev_path, next_path = self:neighborArticlePaths(current)
    self:closeEndDocumentWidgets()
    self:showEndOfArticleDialog(current, prev_path, next_path)
    UIManager:nextTick(function()
        self:closeEndDocumentWidgets()
    end)
    return true
end

function AlfaFeed:openArticle(path)
    if not path then return end
    logger.dbg("AlfaFeed open article:", path)
    self:_markArticleOpened(path)
    local sync_plugin = self:loadSyncPlugin()
    if sync_plugin then
        sync_plugin:queue_read_mark_for_path(path, self.news_dir)
        UIManager:nextTick(function()
            local flusher = self:loadSyncPlugin()
            if flusher then
                flusher:_flush_read_marks()
            end
        end)
    end
    self:closeScreen()
    local ReaderUI = require("apps/reader/readerui")
    ReaderUI:showReader(path)
end

function AlfaFeed:openFolderInFM(path)
    if not path then return end
    local FileManager = require("apps/filemanager/filemanager")
    if FileManager.instance then
        FileManager.instance:reinit(path)
    else
        FileManager:showFiles(path)
    end
end

function AlfaFeed:showArticleActions(path, title)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        title = title or basename(path),
        title_align = "center",
        buttons = {
            {
                { text = _("Open"), icon = "book.opened", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:openArticle(path)
                end },
                { text = _("Delete"), icon = "cancel", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:confirmDelete(path)
                end },
            },
            {
                { text = _("Show in file manager"), icon = "appbar.filebrowser", callback = function()
                    UIManager:close(dialog)
                    close_modal_backdrop(dialog)
                    self:openFolderInFM(dirname(path) .. "/")
                end },
            },
            { { text = _("Cancel"), icon = "close", callback = function()
                UIManager:close(dialog)
                close_modal_backdrop(dialog)
            end } },
        },
    }
    show_modal(dialog)
    return true
end

function AlfaFeed:confirmDelete(path)
    local ConfirmBox = require("ui/widget/confirmbox")
    show_modal(ConfirmBox:new{
        text = T(_("Delete this article?\n\n%1"), BD.filename(basename(path))),
        ok_text = _("Delete"),
        ok_callback = function()
            local ok, err = os.remove(path)
            if ok then
                UIManager:show(InfoMessage:new{ text = _("Deleted."), timeout = 2 })
                self:refresh()
            else
                UIManager:show(InfoMessage:new{ text = T(_("Delete failed: %1"), tostring(err)) })
            end
        end,
    })
end

return AlfaFeed
