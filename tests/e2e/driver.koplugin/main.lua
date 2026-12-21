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

local E2EDriver = WidgetContainer:extend({
    name = "e2e_driver",
})

function E2EDriver:init()
    local UIManager = require("ui/uimanager")
    UIManager:scheduleIn(1, function()
        self:runScenario()
    end)
end

function E2EDriver:writeResult(lines)
    local config = dofile(self.path .. "/e2e_config.lua")
    local fh = io.open(config.result_path, "w")
    if fh then
        fh:write(table.concat(lines, "\n") .. "\n")
        fh:close()
    end
end

function E2EDriver:runScenario()
    local lines = {}
    local function finish(ok, err)
        table.insert(lines, "driver_ok=" .. tostring(ok))
        if err then
            table.insert(lines, "driver_error=" .. tostring(err))
        end
        self:writeResult(lines)
        os.exit(0)
    end
    local ok, err = pcall(function()
        local config = dofile(self.path .. "/e2e_config.lua")
        local chunk = assert(loadfile(self.path .. "/../alfafeed.koplugin/sync.lua"))
        local AlfaFeedSync = chunk()
        local sync_plugin = AlfaFeedSync:new({})
        local function make_fetch(url, name)
            return function()
                return sync_plugin:fetch_feed(url, name)
            end
        end
        sync_plugin:addSource({
            name = "E2EFeed",
            url = config.feed1_url,
            enabled = true,
            fetch_images = true,
            fetch = make_fetch(config.feed1_url, "E2EFeed"),
        })
        sync_plugin:addSource({
            name = "E2ELater",
            url = config.feed2_url,
            enabled = true,
            fetch_images = true,
            fetch = make_fetch(config.feed2_url, "E2ELater"),
        })
        local complete = config.scenario == "complete"
        table.insert(lines, "scenario=" .. (complete and "complete" or "kept"))
        if complete then
            local sync_ok, sync_result = pcall(function()
                return sync_plugin:sync(config.news_dir)
            end)
            table.insert(lines, "sync_ok=" .. tostring(sync_ok))
            if not sync_ok then
                error(sync_result)
            end
            table.insert(lines, "cancelled=false")
            table.insert(lines, "exported=" .. tostring(sync_result.exported))
        else
            local sync_ok, sync_result = pcall(function()
                return sync_plugin:sync(config.news_dir, function(phase)
                    return phase ~= "Images"
                end)
            end)
            local cancelled = not sync_ok
                and tostring(sync_result):find("AlfaFeedSyncCancelled", 1, true) ~= nil
            table.insert(lines, "cancelled=" .. tostring(cancelled))
            local partial = sync_plugin._sync_partial
            local kept = partial and partial.added or {}
            table.insert(lines, "added=" .. tostring(#kept))
            local helper = sync_plugin.fetch_kept_images ~= nil
            table.insert(lines, "kept_helper=" .. tostring(helper))
            if helper then
                sync_plugin:fetch_kept_images(kept)
            end
            local exported = sync_plugin:export_articles(kept, config.news_dir)
            table.insert(lines, "exported=" .. tostring(exported))
            sync_plugin:save_cache()
        end
    end)
    finish(ok, err)
end

return E2EDriver
