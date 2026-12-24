local has_gettext, gettext = pcall(require, "gettext")
local _ = has_gettext and gettext or function(s) return s end
local has_ffi_util, ffi_util = pcall(require, "ffi/util")
local T = (has_ffi_util and ffi_util.template) or function(fmt) return fmt end

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local paths = dofile(plugin_dir .. "/paths.lua")
local lower = paths.lower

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

local function ensureItemSnippet(item)
    if item.snippet == nil then item.snippet = readSnippetFromFile(item.path, 220) end
    return item.snippet
end

return {
    ageText = ageText,
    contains = contains,
    cleanSnippet = cleanSnippet,
    epubSnippet = epubSnippet,
    readSnippetFromFile = readSnippetFromFile,
    ensureItemSnippet = ensureItemSnippet,
}
