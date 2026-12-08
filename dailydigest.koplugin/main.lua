local WidgetContainer = require("ui/widget/container/widgetcontainer")

local DailyDigest = WidgetContainer:extend({
    name = "dailydigest",
})

function DailyDigest:init()
    self.digest_count = 3
    self.sources = {}
end

function DailyDigest:addSource(source)
    table.insert(self.sources, source)
end

function DailyDigest:getDigestCount()
    return self.digest_count
end

function DailyDigest:setDigestCount(n)
    if type(n) == "number" and n > 0 then
        self.digest_count = math.floor(n)
    end
end

return DailyDigest
