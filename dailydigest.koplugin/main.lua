local has_runtime, RuntimeContainer = pcall(require, "ui/widget/container/widgetcontainer")

local WidgetContainer

if has_runtime then
    WidgetContainer = RuntimeContainer
else
    WidgetContainer = {}
    WidgetContainer.__index = WidgetContainer
    function WidgetContainer:extend(fields)
        local child = fields or {}
        setmetatable(child, self)
        self.__index = self
        return child
    end
    function WidgetContainer:new(fields)
        local instance = fields or {}
        setmetatable(instance, self)
        self.__index = self
        if instance.init then
            instance:init()
        end
        return instance
    end
end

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
