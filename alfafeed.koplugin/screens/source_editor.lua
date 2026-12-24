local AlfaFeed = ...

local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template

local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local modals = dofile(plugin_dir .. "/modals.lua")
local show_modal = modals.show_modal
local show_feedback_modal = modals.show_feedback_modal
local feed_form_mod = dofile(plugin_dir .. "/feed_form.lua")
local FeedFormScreen = feed_form_mod.FeedFormScreen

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
