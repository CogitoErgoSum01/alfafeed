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

return {
    parse_published_epoch = parse_published_epoch,
}
