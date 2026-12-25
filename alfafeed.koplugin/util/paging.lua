local function wrap_page(p, pages)
    pages = math.floor(tonumber(pages) or 1)
    if pages < 1 then
        pages = 1
    end
    p = math.floor(tonumber(p) or 1)
    return ((p - 1) % pages) + 1
end

return {
    wrap_page = wrap_page,
}
