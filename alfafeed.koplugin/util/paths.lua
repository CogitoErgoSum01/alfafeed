local has_lfs, lfs = pcall(require, "libs/libkoreader-lfs")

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
    if not has_lfs then return 0 end
    local attr = lfs.attributes(path, "modification")
    return tonumber(attr) or 0
end

return {
    normalizePath = normalizePath,
    basename = basename,
    dirname = dirname,
    lower = lower,
    stripExt = stripExt,
    isNewsFile = isNewsFile,
    fileMtime = fileMtime,
}
