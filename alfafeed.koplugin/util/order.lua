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

return {
    normalize_order_by = normalize_order_by,
    random_seed_value = random_seed_value,
    arrange_random_no_adjacent = arrange_random_no_adjacent,
}
