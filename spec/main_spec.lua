describe("alfafeed", function()
    local AlfaFeedSync = dofile("alfafeed.koplugin/sync.lua")

    local http_calls = {}
    local https_calls = {}
    local fake_fail = false
    local fake_body = '<rss><channel><item><title>Fake One</title><link>https://x/fake</link><description>Body</description></item></channel></rss>'
    local function fake_request(calls)
        return function(req)
            table.insert(calls, req.url)
            if fake_fail then
                return nil, "connection refused"
            end
            req.sink(fake_body)
            return 1, 200, {}, "HTTP/1.1 200 OK"
        end
    end
    package.preload["socket.http"] = function()
        return { request = fake_request(http_calls) }
    end
    package.preload["ssl.https"] = function()
        return { request = fake_request(https_calls) }
    end
    package.preload["ltn12"] = function()
        return {
            sink = {
                table = function(t)
                    return function(chunk)
                        if chunk then
                            table.insert(t, chunk)
                        end
                    end
                end,
            },
        }
    end
    package.loaded["socket.http"] = nil
    package.loaded["ssl.https"] = nil
    package.loaded["ltn12"] = nil
    local spec_root = "/tmp/alfafeed-spec-root"
    local function reset_root()
        os.execute("rm -rf " .. spec_root)
        os.execute("mkdir -p " .. spec_root)
    end
    package.preload["datastorage"] = function()
        return {
            getDataDir = function() return spec_root end,
            getSettingsDir = function() return spec_root .. "/settings" end,
            getFullDataDir = function() return spec_root end,
        }
    end
    package.preload["libs/libkoreader-lfs"] = function()
        return {
            mkdir = function(p) os.execute("mkdir -p " .. p) end,
            attributes = function(p, attr)
                local fh = io.open(p, "r")
                if fh then
                    fh:close()
                    if attr == "mode" then return "file" end
                end
                return nil
            end,
        }
    end
    local function serialize_value(v)
        if type(v) == "table" then
            local parts = {}
            for k, val in pairs(v) do
                table.insert(parts, "[" .. serialize_value(k) .. "]=" .. serialize_value(val))
            end
            return "{" .. table.concat(parts, ",") .. "}"
        elseif type(v) == "string" then
            return string.format("%q", v)
        else
            return tostring(v)
        end
    end
    package.preload["luasettings"] = function()
        return {
            open = function(_, path)
                local data = {}
                local ok, loaded = pcall(dofile, path)
                if ok and type(loaded) == "table" then data = loaded end
                return {
                    readSetting = function(_, k) return data[k] end,
                    saveSetting = function(_, k, v) data[k] = v end,
                    flush = function()
                        if path:find("sources%.lua$") then
                            local fh = io.open(path, "w")
                            if fh then
                                fh:write("return " .. serialize_value(data) .. "\n")
                                fh:close()
                            end
                        end
                        return true
                    end,
                }
            end,
        }
    end
    package.loaded["datastorage"] = nil
    package.loaded["luasettings"] = nil
    package.loaded["libs/libkoreader-lfs"] = nil
    reset_root()
    local function reset_calls()
        while #http_calls > 0 do
            table.remove(http_calls)
        end
        while #https_calls > 0 do
            table.remove(https_calls)
        end
        fake_fail = false
    end

    it("defaults to 3 articles", function()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(3, plugin:getDigestCount())
    end)

    it("rejects non-positive counts", function()
        local plugin = AlfaFeedSync:new({})
        plugin:setDigestCount(0)
        assert.are.equal(3, plugin:getDigestCount())
        plugin:setDigestCount(5)
        assert.are.equal(5, plugin:getDigestCount())
    end)

    it("fetches up to digest_count articles", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() return {{title="A"}, {title="B"}, {title="C"}, {title="D"}} end })
        local articles = plugin:fetchArticles()
        assert.are.equal(3, #articles)
        assert.are.equal("A", articles[1].title)
    end)

    it("skips dead sources", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() error("dead") end })
        plugin:addSource({ fetch = function() return {{title="OK"}} end })
        local articles = plugin:fetchArticles()
        assert.are.equal(1, #articles)
        assert.are.equal("OK", articles[1].title)
    end)

    it("builds picker items", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() return {{title="First"}, {title="Second"}} end })
        plugin:setDigestCount(2)
        local items = plugin:getPickerItems()
        assert.are.equal(2, #items)
        assert.are.equal("First", items[1].text)
    end)

    it("sync merges fresh articles into cache", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() return {{title="A", url="https://x/a"}, {title="B", url="https://x/b"}} end })
        local result = plugin:sync()
        assert.are.equal(2, result.added)
        assert.are.equal(2, result.total)
        assert.are.equal(2, #plugin:getCachedArticles())
    end)

    it("sync deduplicates on re-sync", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() return {{title="A", url="https://x/a"}} end })
        plugin:sync()
        local result = plugin:sync()
        assert.are.equal(0, result.added)
        assert.are.equal(1, result.total)
    end)

    it("sync flushes offline queue without loss", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() return {} end })
        plugin:queueOffline({title="Q", url="https://x/q"})
        local result = plugin:sync()
        assert.are.equal(1, result.added)
        assert.are.equal(1, result.total)
        assert.are.equal(0, #plugin.offline_queue)
    end)

    it("parses RSS items", function()
        local plugin = AlfaFeedSync:new({})
        local xml = '<rss><channel><item><title>One &amp; Two</title><link>https://x/1</link><pubDate>Mon, 01 Jan 2024 00:00:00 GMT</pubDate><description>Summary</description></item></channel></rss>'
        local articles = plugin:parse_feed(xml, "FeedName")
        assert.are.equal(1, #articles)
        assert.are.equal("One & Two", articles[1].title)
        assert.are.equal("https://x/1", articles[1].url)
        assert.are.equal("FeedName", articles[1].source)
    end)

    it("parses Atom entries", function()
        local plugin = AlfaFeedSync:new({})
        local xml = '<feed><entry><title>Atom One</title><link href="https://x/a1"/><published>2024-01-01T00:00:00Z</published><summary>Sum</summary></entry></feed>'
        local articles = plugin:parse_feed(xml, "AtomFeed")
        assert.are.equal(1, #articles)
        assert.are.equal("https://x/a1", articles[1].url)
    end)

    it("parses OPML feeds", function()
        local plugin = AlfaFeedSync:new({})
        local feeds = plugin:parse_opml('<opml><body><outline text="HN" xmlUrl="https://x/feed"/></body></opml>')
        assert.are.equal(1, #feeds)
        assert.are.equal("HN", feeds[1].name)
        assert.are.equal("https://x/feed", feeds[1].url)
    end)

    it("picker items come from synced cache", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() return {{title="Cached", url="https://x/c"}} end })
        plugin:sync()
        plugin:addSource({ fetch = function() return {{title="Live", url="https://x/live"}} end })
        local items = plugin:getPickerItems()
        assert.are.equal(1, #items)
        assert.are.equal("Cached", items[1].article.title)
    end)

    it("epub path uses news source folder", function()
        local plugin = AlfaFeedSync:new({})
        local path = plugin:epub_path({title="A/B Test", source="Hacker Noon"}, "/tmp/news-test")
        assert.are.equal("/tmp/news-test/Hacker Noon/A-B Test.epub", path)
    end)

    it("sync exports new articles as EPUBs and not on re-sync", function()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = "/tmp/news-test"
        local written = {}
        plugin.buildEPUB = function(_, articles, path)
            table.insert(written, path)
            return true
        end
        plugin:addSource({ fetch = function() return {{title="One", url="https://x/1", source="FeedA"}} end })
        local result = plugin:sync()
        assert.are.equal(1, result.added)
        assert.are.equal(1, result.exported)
        assert.are.equal("/tmp/news-test/FeedA/One.epub", written[1])
        local again = plugin:sync()
        assert.are.equal(0, again.added)
        assert.are.equal(0, again.exported)
        assert.are.equal(1, #written)
    end)

    local function build_epub_entries(articles)
        local entries = {}
        local old_archiver = package.loaded["ffi/archiver"]
        package.loaded["ffi/archiver"] = {
            Writer = {
                new = function()
                    return {
                        open = function() return true end,
                        addFileFromMemory = function(_, name, content) entries[name] = content end,
                        setZipCompression = function() end,
                        close = function() end,
                    }
                end,
            },
        }
        local plugin = AlfaFeedSync:new({})
        local ok, result = pcall(plugin.buildEPUB, plugin, articles, "article.epub")
        package.loaded["ffi/archiver"] = old_archiver
        assert.is_true(ok)
        assert.is_true(result)
        return entries
    end

    it("uses the headline as the title of a single-article EPUB", function()
        local entries = build_epub_entries({ { title = "Fish & Chips" } })
        assert.is_truthy(entries["OEBPS/content.opf"]:find(">Fish &amp; Chips</dc:title>", 1, true))
        assert.is_truthy(entries["OEBPS/toc.ncx"]:find("<docTitle><text>Fish &amp; Chips</text>", 1, true))
        assert.is_truthy(entries["OEBPS/c1.xhtml"]:find("<title>Fish &amp; Chips</title>", 1, true))
    end)

    it("keeps the Digest title for a multi-article EPUB", function()
        local entries = build_epub_entries({ { title = "First" }, { title = "Second" } })
        assert.is_truthy(entries["OEBPS/content.opf"]:find(">Digest</dc:title>", 1, true))
        assert.is_truthy(entries["OEBPS/toc.ncx"]:find("<docTitle><text>Digest</text>", 1, true))
    end)

    it("sync skips dead sources", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ fetch = function() error("dead") end })
        plugin:addSource({ fetch = function() return {{title="OK", url="https://x/ok"}} end })
        local result = plugin:sync()
        assert.are.equal(1, result.added)
        assert.are.equal("OK", plugin:getCachedArticles()[1].title)
    end)

    it("uses socket.http for http URLs", function()
        reset_calls()
        local plugin = AlfaFeedSync:new({})
        local articles = plugin:fetch_feed("http://example.com/feed.xml", "T")
        assert.are.equal(1, #http_calls)
        assert.are.equal(0, #https_calls)
        assert.are.equal(1, #articles)
        assert.are.equal("Fake One", articles[1].title)
    end)

    it("uses ssl.https for https URLs", function()
        reset_calls()
        local plugin = AlfaFeedSync:new({})
        local articles = plugin:fetch_feed("https://example.com/feed.xml", "T")
        assert.are.equal(1, #https_calls)
        assert.are.equal(0, #http_calls)
        assert.are.equal(1, #articles)
    end)

    it("sync counts failed sources", function()
        reset_calls()
        fake_fail = true
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({
            name = "Dead",
            url = "http://example.com/dead.xml",
            fetch = function()
                return plugin:fetch_feed("http://example.com/dead.xml", "Dead")
            end,
        })
        local result = plugin:sync()
        fake_fail = false
        assert.are.equal(0, result.added)
        assert.are.equal(1, result.failed)
    end)

    it("validates source edits", function()
        local plugin = AlfaFeedSync:new({})
        local name, url = plugin:validate_source_edit("  HN  ", "  https://x/feed  ")
        assert.are.equal("HN", name)
        assert.are.equal("https://x/feed", url)
        assert.is_nil((plugin:validate_source_edit("HN", "not a url")))
        assert.is_nil((plugin:validate_source_edit("HN", "ftp://x/feed")))
        assert.is_nil((plugin:validate_source_edit("  ", "https://x/feed")))
        assert.is_nil((plugin:validate_source_edit("HN", "")))
    end)

    it("saving an invalid URL leaves the stored source unchanged", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "HN", url = "https://x/feed", fetch = function() return {} end })
        local ok = plugin:save_source_edit("https://x/feed", "Renamed", "https://y/feed", false, false)
        assert.is_true(ok)
        local stored = plugin.source_overrides["https://x/feed"]
        assert.are.equal("Renamed", stored.name)
        assert.are.equal("https://y/feed", stored.url)
        assert.is_false(stored.enabled)
        assert.is_false(stored.fetch_images)
        local ok2, err = plugin:save_source_edit("https://x/feed", "Renamed", "bogus", true, true)
        assert.is_false(ok2)
        assert.is_truthy(err)
        assert.are.same(stored, plugin.source_overrides["https://x/feed"])
        assert.are.equal("Renamed", plugin.sources[1].name)
        assert.are.equal("https://y/feed", plugin.sources[1].url)
        assert.is_false(plugin.sources[1].enabled)
        assert.is_false(plugin.sources[1].fetch_images)
        reset_root()
    end)

    it("persisted source edits survive a restart", function()
        reset_root()
        os.execute("mkdir -p " .. spec_root .. "/alfafeed")
        local fh = io.open(spec_root .. "/alfafeed/feeds.opml", "w")
        fh:write('<opml><body><outline text="HN" xmlUrl="https://x/feed"/><outline text="Blog" xmlUrl="https://x/blog"/></body></opml>')
        fh:close()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(2, #plugin.sources)
        assert.is_true(plugin.sources[1].enabled)
        assert.is_true(plugin.sources[1].fetch_images)
        local ok = plugin:save_source_edit("https://x/feed", "Renamed", "https://y/feed", false, false)
        assert.is_true(ok)
        local restarted = AlfaFeedSync:new({})
        assert.are.equal(2, #restarted.sources)
        assert.are.equal("Renamed", restarted.sources[1].name)
        assert.are.equal("https://y/feed", restarted.sources[1].url)
        assert.is_false(restarted.sources[1].enabled)
        assert.is_false(restarted.sources[1].fetch_images)
        assert.are.equal("Blog", restarted.sources[2].name)
        assert.is_true(restarted.sources[2].enabled)
        assert.is_true(restarted.sources[2].fetch_images)
        reset_root()
    end)

    it("sync skips disabled sources and gates image fetching per source", function()
        local plugin = AlfaFeedSync:new({})
        local fetch_counts = { disabled = 0, images_off = 0, images_on = 0 }
        local image_calls = {}
        plugin.fetch_source_images = function(_, source)
            table.insert(image_calls, source.name)
            return 1
        end
        local function counting_source(name, url, enabled, fetch_images)
            return {
                name = name,
                url = url,
                enabled = enabled,
                fetch_images = fetch_images,
                fetch = function()
                    fetch_counts[name] = fetch_counts[name] + 1
                    return {{ title = name, url = url .. "/1" }}
                end,
            }
        end
        plugin:addSource(counting_source("disabled", "https://x/d", false, true))
        plugin:addSource(counting_source("images_off", "https://x/off", true, false))
        plugin:addSource(counting_source("images_on", "https://x/on", true, true))
        local result = plugin:sync()
        assert.are.equal(0, fetch_counts.disabled)
        assert.are.equal(1, fetch_counts.images_off)
        assert.are.equal(1, fetch_counts.images_on)
        assert.are.same({ "images_on" }, image_calls)
        assert.are.equal(2, result.added)
    end)

    it("adds a source that persists without an OPML entry", function()
        reset_root()
        os.execute("mkdir -p " .. spec_root .. "/alfafeed")
        local fh = io.open(spec_root .. "/alfafeed/feeds.opml", "w")
        fh:write('<opml><body><outline text="HN" xmlUrl="https://x/feed"/></body></opml>')
        fh:close()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(1, #plugin.sources)
        assert.is_true((plugin:add_source("Blog", "https://x/blog", true, false)))
        assert.are.equal(2, #plugin.sources)
        assert.are.equal("Blog", plugin.sources[2].name)
        assert.is_false(plugin.sources[2].fetch_images)
        local restarted = AlfaFeedSync:new({})
        assert.are.equal(2, #restarted.sources)
        assert.are.equal("HN", restarted.sources[1].name)
        assert.are.equal("Blog", restarted.sources[2].name)
        assert.are.equal("https://x/blog", restarted.sources[2].url)
        assert.is_true(restarted.sources[2].enabled)
        assert.is_false(restarted.sources[2].fetch_images)
        reset_root()
    end)

    it("added sources load on restart even without feeds.opml", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(0, #plugin.sources)
        assert.is_true((plugin:add_source("Blog", "https://x/blog", true, true)))
        local restarted = AlfaFeedSync:new({})
        assert.are.equal(1, #restarted.sources)
        assert.are.equal("Blog", restarted.sources[1].name)
        assert.are.equal("https://x/blog", restarted.sources[1].url)
        reset_root()
    end)

    it("rejects invalid and duplicate added sources", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "HN", url = "https://x/feed", fetch = function() return {} end })
        local ok, err = plugin:add_source("Bad", "bogus", true, true)
        assert.is_false(ok)
        assert.is_truthy(err)
        local ok2, err2 = plugin:add_source("Dup", "https://x/feed", true, true)
        assert.is_false(ok2)
        assert.is_truthy(err2)
        assert.are.equal(1, #plugin.sources)
        assert.is_nil(next(plugin.source_overrides))
    end)

    it("fetchArticles skips disabled sources", function()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "off", enabled = false, fetch = function() return {{title="No"}} end })
        plugin:addSource({ name = "on", enabled = true, fetch = function() return {{title="Yes"}} end })
        local articles = plugin:fetchArticles()
        assert.are.equal(1, #articles)
        assert.are.equal("Yes", articles[1].title)
    end)

    it("uses the alfafeed data dir", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(spec_root .. "/alfafeed", plugin:data_dir())
        assert.are.equal(spec_root .. "/alfafeed/cache.lua", plugin:cache_file())
    end)

    it("ships the logo prototype asset with borderless badge and catchlight eyes", function()
        local f = assert(io.open("docs/assets/logo-prototype.svg", "r"))
        local svg = f:read("*a")
        f:close()
        assert.is_true(svg:find('viewBox="0 0 256 256"', 1, true) ~= nil)
        assert.is_true(svg:find('width="256" height="256" rx="48" ry="48" fill="#1F1F1F"', 1, true) ~= nil)
        local badge = svg:match("translate%(178, 178%)(.*)")
        assert.is_true(badge ~= nil)
        assert.is_true(badge:find("stroke=", 1, true) == nil)
        local catchlights = 0
        for _ in svg:gmatch('fill="#FFFFFF"') do
            catchlights = catchlights + 1
        end
        assert.are.equal(4, catchlights)
    end)

    it("ships the plugin logo identical to the canonical prototype", function()
        local function read(path)
            local f = assert(io.open(path, "r"))
            local content = f:read("*a")
            f:close()
            return content
        end
        assert.are.equal(read("docs/assets/logo-prototype.svg"), read("alfafeed.koplugin/logo.svg"))
    end)

    it("embeds the logo prototype in the README header", function()
        local f = assert(io.open("README.md", "r"))
        local readme = f:read("*a")
        f:close()
        assert.is_true(readme:find('src="docs/assets/logo-prototype.svg"', 1, true) ~= nil)
    end)

end)
