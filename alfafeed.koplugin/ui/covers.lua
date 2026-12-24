local DataStorage = require("datastorage")
local util = require("util")
local has_lfs, lfs = pcall(require, "libs/libkoreader-lfs")
if not has_lfs then
    lfs = { attributes = function() return nil end }
end
local ImageWidget = require("ui/widget/imagewidget")

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local paths = dofile(plugin_dir .. "/../util/paths.lua")
local basename = paths.basename
local dirname = paths.dirname
local lower = paths.lower
local fileMtime = paths.fileMtime

local COVERS_DIR_NAME = "alfafeed_covers"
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

return {
    epubCoverImage = epubCoverImage,
    findSidecarImage = findSidecarImage,
    ensureItemCover = ensureItemCover,
    makeImage = makeImage,
}
