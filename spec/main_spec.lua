describe("alfafeed", function()
    local AlfaFeedSync = dofile("alfafeed.koplugin/sync.lua")

    local http_calls = {}
    local https_calls = {}
    local fake_fail = false
    local fake_body = '<rss><channel><item><title>Fake One</title><link>https://x/fake</link><description>Body</description></item></channel></rss>'
    local fake_jpeg = "\255\216\255\224" .. string.rep("\0", 32)
    local function fake_request(calls)
        return function(req)
            table.insert(calls, req.url)
            if fake_fail then
                return nil, "connection refused"
            end
            req.sink(req.url:find("%.jpg") and fake_jpeg or fake_body)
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
                if attr == "mode" then
                    if os.execute("test -d '" .. p .. "'") == 0 then
                        return "directory"
                    end
                    local fh = io.open(p, "r")
                    if fh then
                        fh:close()
                        return "file"
                    end
                elseif attr == "size" then
                    local fh = io.open(p, "rb")
                    if fh then
                        local size = fh:seek("end")
                        fh:close()
                        return size
                    end
                end
                return nil
            end,
            dir = function(p)
                local list = {}
                local fh = io.popen("ls -1A '" .. p .. "' 2>/dev/null")
                if fh then
                    for line in fh:lines() do
                        table.insert(list, line)
                    end
                    fh:close()
                end
                local i = 0
                return function()
                    i = i + 1
                    return list[i]
                end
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
                        if path:find("sources%.lua$") or path:find("wordcounts%.lua$") then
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

    it("sync exports new articles as EPUBs and re-exports missing files on re-sync", function()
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
        assert.are.equal(1, again.exported)
        assert.are.equal(2, #written)
    end)

    it("clean cache wipes cache queue and exported EPUBs and persists empty", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        local export_dir = spec_root .. "/exports"
        plugin.export_dir = export_dir
        plugin.buildEPUB = function(_, articles, path)
            local fh = assert(io.open(path, "w"))
            fh:write("epub")
            fh:close()
            return true
        end
        plugin:addSource({ fetch = function()
            return {
                { title = "One", url = "https://x/1", source = "FeedA" },
                { title = "Two", url = "https://x/2", source = "FeedB" },
            }
        end })
        local result = plugin:sync()
        assert.are.equal(2, result.added)
        plugin.offline_queue = { { title = "Queued", url = "https://x/q" } }
        plugin:save_cache()
        local counts = plugin:clean_cache()
        assert.are.equal(2, counts.articles)
        assert.are.equal(1, counts.queued)
        assert.are.equal(2, counts.files)
        assert.are.equal(2, counts.dirs)
        assert.are.equal(0, #plugin.cache)
        assert.are.equal(0, #plugin.offline_queue)
        assert.is_nil(next(plugin.cache_keys))
        assert.is_nil(io.open(export_dir .. "/FeedA/One.epub", "r"))
        assert.is_nil(io.open(export_dir .. "/FeedB/Two.epub", "r"))
        local reloaded = AlfaFeedSync:new({})
        assert.are.equal(0, #reloaded.cache)
        assert.are.equal(0, #reloaded.offline_queue)
    end)

    it("clean cache on empty cache reports zero counts without error", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = spec_root .. "/exports"
        os.execute("mkdir -p " .. spec_root .. "/exports")
        local counts = plugin:clean_cache()
        assert.are.equal(0, counts.articles)
        assert.are.equal(0, counts.queued)
        assert.are.equal(0, counts.files)
        assert.are.equal(0, counts.dirs)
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
        assert.is_truthy(entries["OEBPS/c1.xhtml"]:find("<title>First</title>", 1, true))
    end)

    it("escapes stray ampersand and less-than in epub body html", function()
        local entries = build_epub_entries({ { title = "T", content_html = "Fish & chips <3" } })
        local chapter = entries["OEBPS/c1.xhtml"]
        assert.is_truthy(chapter:find("Fish &amp; chips &lt;3", 1, true))
        assert.is_falsy(chapter:find("& chips", 1, true))
        assert.is_falsy(chapter:find("<3", 1, true))
    end)

    it("preserves valid entities and tags in epub body html", function()
        local entries = build_epub_entries({ { title = "T", content_html = "<p>Tom &amp; Jerry &lt;3 &#39;ok&#39;</p>" } })
        local chapter = entries["OEBPS/c1.xhtml"]
        assert.is_truthy(chapter:find("<p>Tom &amp; Jerry &lt;3 &#39;ok&#39;</p>", 1, true))
        assert.is_falsy(chapter:find("&amp;amp;", 1, true))
    end)

    it("escapes bare ampersand inside tag attributes", function()
        local entries = build_epub_entries({ { title = "T", content_html = '<p><a href="https://x/?a=1&b=2">L</a></p>' } })
        assert.is_truthy(entries["OEBPS/c1.xhtml"]:find('href="https://x/?a=1&amp;b=2"', 1, true))
    end)

    it("does not render html summary as escaped markup", function()
        local entries = build_epub_entries({ { title = "T", summary = "<p>Teaser &amp; more</p>", content_html = "<p>Full body</p>" } })
        local chapter = entries["OEBPS/c1.xhtml"]
        assert.is_falsy(chapter:find("&lt;p&gt;", 1, true))
        assert.is_falsy(chapter:find("Teaser", 1, true))
        assert.is_truthy(chapter:find("<p>Full body</p>", 1, true))
    end)

    it("still shows plain summary as escaped text", function()
        local entries = build_epub_entries({ { title = "T", summary = "Fish & chips <3", content_html = "<p>Full body</p>" } })
        local chapter = entries["OEBPS/c1.xhtml"]
        assert.is_truthy(chapter:find("<p>Fish &amp; chips &lt;3</p>", 1, true))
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

    it("new source options default to the field contract and survive restart", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        assert.is_true(plugin:add_source("Blog", "https://x/blog", true, true))
        local stored = plugin.source_overrides["https://x/blog"]
        assert.are.equal("url", stored.source_type)
        assert.are.equal("summary", stored.content_mode)
        assert.are.equal("published", stored.date_preference)
        assert.are.equal(30, stored.fetch_timeout)
        assert.is_true(stored.show_title)
        assert.is_true(stored.show_author)
        assert.is_true(stored.show_date)
        assert.is_true(stored.show_image)
        assert.is_true(stored.show_description)
        assert.are.equal(100, stored.max_keep)
        assert.is_true(stored.report_broken)
        assert.are.equal(0, stored.empty_streak)
        assert.are.same({}, stored.keywords_blacklist)
        assert.are.same({}, stored.keywords_whitelist)
        assert.are.same({}, stored.tags)
        local restarted = AlfaFeedSync:new({})
        assert.are.equal(1, #restarted.sources)
        assert.are.equal("summary", restarted.sources[1].content_mode)
        assert.are.equal(30, restarted.sources[1].fetch_timeout)
        assert.are.equal(100, restarted.sources[1].max_keep)
        reset_root()
    end)

    it("legacy overrides without new fields load with defaults", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.source_overrides["https://x/old"] = { name = "Old", url = "https://x/old", enabled = true, fetch_images = true }
        plugin:save_source_overrides()
        local restarted = AlfaFeedSync:new({})
        assert.are.equal(1, #restarted.sources)
        assert.are.equal("Old", restarted.sources[1].name)
        assert.are.equal("summary", restarted.sources[1].content_mode)
        assert.are.equal(100, restarted.sources[1].max_keep)
        reset_root()
    end)

    it("save_source_edit persists advanced options", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "HN", url = "https://x/feed", fetch = function() return {} end })
        local ok = plugin:save_source_edit("https://x/feed", "HN", "https://x/feed", true, true, {
            content_mode = "plain",
            date_preference = "updated",
            fetch_timeout = 60,
            show_author = false,
            max_keep = 50,
            keywords_blacklist = { "spam" },
            tags = { "tech" },
        })
        assert.is_true(ok)
        local stored = plugin.source_overrides["https://x/feed"]
        assert.are.equal("plain", stored.content_mode)
        assert.are.equal("updated", stored.date_preference)
        assert.are.equal(60, stored.fetch_timeout)
        assert.is_false(stored.show_author)
        assert.is_true(stored.show_title)
        assert.are.equal(50, stored.max_keep)
        assert.are.same({ "spam" }, stored.keywords_blacklist)
        assert.are.same({ "tech" }, stored.tags)
        local restarted = AlfaFeedSync:new({})
        assert.are.equal("plain", restarted.sources[1].content_mode)
        assert.are.equal(50, restarted.sources[1].max_keep)
        reset_root()
    end)

    it("keyword lists filter articles and date preference picks the first date", function()
        local plugin = AlfaFeedSync:new({})
        local article = { title = "Hello Spam World", summary = "body", content_html = "<p>body</p>" }
        assert.is_false(plugin:article_matches_keywords(article, { keywords_blacklist = { "spam" } }))
        assert.is_true(plugin:article_matches_keywords(article, { keywords_blacklist = { "other" } }))
        assert.is_false(plugin:article_matches_keywords(article, { keywords_whitelist = { "absent" } }))
        assert.is_true(plugin:article_matches_keywords(article, { keywords_whitelist = { "hello" } }))
        assert.is_true(plugin:article_matches_keywords(article, {}))
        local xml = "<rss><channel><item><title>T</title><pubDate>Mon, 01 Jan 2024 00:00:00 GMT</pubDate><updated>2025-02-02T00:00:00Z</updated></item></channel></rss>"
        assert.are.equal("Mon, 01 Jan 2024 00:00:00 GMT", plugin:parse_feed(xml, "S")[1].published_at)
        assert.are.equal("2025-02-02T00:00:00Z", plugin:parse_feed(xml, "S", "updated")[1].published_at)
    end)

    it("probe_feed parses channel title and image icon with favicon fallback", function()
        local plugin = AlfaFeedSync:new({})
        local saved = fake_body
        fake_body = "<rss><channel><title>Probed Feed</title><image><url>https://x/logo.png</url></image><item><title>A</title></item></channel></rss>"
        local probe = plugin:probe_feed("https://x/blog")
        assert.are.equal("Probed Feed", probe.title)
        assert.are.equal("https://x/logo.png", probe.icon_url)
        fake_body = "<rss><channel><title>No Icon</title><item><title>A</title></item></channel></rss>"
        local probe2 = plugin:parse_probe(fake_body, "https://x/blog")
        assert.are.equal("No Icon", probe2.title)
        assert.are.equal("https://x/favicon.ico", probe2.icon_url)
        fake_body = saved
    end)

    it("three consecutive empty fetches mark a source broken until a fetch returns articles", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.fetch_source_images = function()
            return { fetched = 0, failed = 0, skipped = 0 }
        end
        local queue = { {}, {}, {} }
        plugin:addSource({
            name = "Flaky",
            url = "https://x/flaky",
            enabled = true,
            report_broken = true,
            empty_streak = 0,
            fetch = function()
                return table.remove(queue, 1) or {}
            end,
        })
        plugin:sync()
        plugin:sync()
        assert.is_false(plugin:source_is_broken(plugin.sources[1]))
        plugin:sync()
        assert.are.equal(3, plugin.sources[1].empty_streak)
        assert.is_true(plugin:source_is_broken(plugin.sources[1]))
        queue = { { { title = "Back", url = "https://x/flaky/1" } } }
        plugin:sync()
        assert.are.equal(0, plugin.sources[1].empty_streak)
        assert.is_false(plugin:source_is_broken(plugin.sources[1]))
        reset_root()
    end)

    it("report_broken off never marks a source broken", function()
        local plugin = AlfaFeedSync:new({})
        assert.is_false(plugin:source_is_broken({ report_broken = false, empty_streak = 9 }))
        assert.is_false(plugin:source_is_broken({ report_broken = true, empty_streak = 2 }))
        assert.is_true(plugin:source_is_broken({ report_broken = true, empty_streak = 3 }))
    end)

    it("trim_cache keeps only the newest max_keep articles per source", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "HN", url = "https://x/feed", max_keep = 2, fetch = function() return {} end })
        plugin:addSource({ name = "Other", url = "https://x/other", fetch = function() return {} end })
        for i = 1, 5 do
            local article = { title = "HN " .. i, url = "https://x/feed/" .. i, source = "HN" }
            plugin.cache_keys[plugin:articleKey(article)] = true
            table.insert(plugin.cache, article)
        end
        local other = { title = "Other 1", url = "https://x/other/1", source = "Other" }
        plugin.cache_keys[plugin:articleKey(other)] = true
        table.insert(plugin.cache, other)
        local removed = plugin:trim_cache()
        assert.are.equal(3, removed)
        assert.are.equal(3, #plugin.cache)
        assert.are.equal("HN 4", plugin.cache[1].title)
        assert.are.equal("HN 5", plugin.cache[2].title)
        assert.are.equal("Other 1", plugin.cache[3].title)
        assert.is_nil(plugin.cache_keys["https://x/feed/1"])
        reset_root()
    end)

    it("sync skips disabled sources and gates image fetching per source", function()
        local plugin = AlfaFeedSync:new({})
        local fetch_counts = { disabled = 0, images_off = 0, images_on = 0 }
        local image_calls = {}
        plugin.fetch_source_images = function(_, source)
            table.insert(image_calls, source.name)
            return { fetched = 1, failed = 0, skipped = 0 }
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
        assert.are.equal(1, result.images_fetched)
    end)

    it("sync fetches images only for newly added articles", function()
        local plugin = AlfaFeedSync:new({})
        local seen = {}
        plugin.fetch_source_images = function(_, _source, articles)
            table.insert(seen, #articles)
            return { fetched = 0, failed = 0, skipped = 0 }
        end
        plugin:addSource({
            name = "S",
            url = "https://x/feed",
            fetch = function()
                return {{ title = "A", url = "https://x/1" }}
            end,
        })
        plugin:sync()
        plugin:sync()
        assert.are.same({ 1, 0 }, seen)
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

    it("extracts ordered unique image urls", function()
        local plugin = AlfaFeedSync:new({})
        local html = '<p>x</p><img src="https://a.example/1.jpg"><img alt="B" src="https://b.example/2.png"><img src="https://a.example/1.jpg"><img src="/rel/3.jpg">'
        assert.are.same({ "https://a.example/1.jpg", "https://b.example/2.png", "/rel/3.jpg" }, plugin:_image_urls(html))
    end)

    it("localize rewrites fetched and strips the rest keeping alt text", function()
        local plugin = AlfaFeedSync:new({})
        local html = '<p>x</p><img src="https://a.example/1.jpg" alt="A"><img src="https://bad.example/2.jpg" alt="Bee"><img src="/rel/3.jpg">'
        local out = plugin:_localize_html(html, { ["https://a.example/1.jpg"] = "images/0.jpg" })
        assert.is_true(out:find('src="images/0.jpg"', 1, true) ~= nil)
        assert.is_true(out:find("bad.example", 1, true) == nil)
        assert.is_true(out:find("Bee", 1, true) ~= nil)
        assert.is_true(out:find("/rel/3.jpg", 1, true) == nil)
        local stripped = plugin:_localize_html(html, nil)
        assert.is_true(stripped:find("<img", 1, true) == nil)
        assert.is_true(stripped:find("Bee", 1, true) ~= nil)
    end)

    it("parse_feed keeps entities in content html", function()
        local plugin = AlfaFeedSync:new({})
        local xml = '<rss><channel><item><title>T</title><link>https://a.example/1</link>'
            .. '<content:encoded>&lt;p&gt;&lt;img src="https://a.example/1.jpg" alt="a &quot;b&quot; c"&gt;&lt;/p&gt;</content:encoded></item></channel></rss>'
        local articles = plugin:parse_feed(xml, "s")
        assert.are.equal(1, #articles)
        assert.is_true(articles[1].content_html:find("<p>", 1, true) ~= nil)
        assert.is_true(articles[1].content_html:find('alt="a &quot;b&quot; c"', 1, true) ~= nil)
    end)

    it("localize escapes quotes in alt so following markup survives", function()
        local plugin = AlfaFeedSync:new({})
        local html = '<p>before</p><img src="https://a.example/1.jpg" alt=\'A "quoted" title\'><p>After</p>'
        local out = plugin:_localize_html(html, { ["https://a.example/1.jpg"] = "images/0.jpg" })
        assert.is_true(out:find('alt="A &quot;quoted&quot; title"', 1, true) ~= nil)
        assert.is_true(out:find("<p>After</p>", 1, true) ~= nil)
        local malformed = '<img src="https://a.example/1.jpg" alt="Title: "quoted" tail"><p>After</p>'
        local out2 = plugin:_localize_html(malformed, { ["https://a.example/1.jpg"] = "images/0.jpg" })
        assert.is_true(out2:find("<p>After</p>", 1, true) ~= nil)
        assert.is_true(out2:find('src="images/0.jpg"', 1, true) ~= nil)
    end)

    it("fetch_source_images counts fetched failed skipped and records pending", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = spec_root .. "/exports"
        os.execute("mkdir -p " .. spec_root .. "/exports")
        local article = {
            title = "T",
            link = "https://a.example/t",
            content_html = '<img src="https://a.example/good.jpg"><img src="https://a.example/bad.png"><img src="/rel/c.jpg">',
        }
        local records = {}
        local counts = plugin:fetch_source_images({ name = "s", url = "https://a.example/feed" }, { article }, function(phase, name, done, total)
            table.insert(records, { phase = phase, name = name, done = done, total = total })
            return true
        end)
        assert.are.equal(3, #records)
        assert.are.equal("Images", records[3].phase)
        assert.are.equal(3, records[3].done)
        assert.are.equal(3, records[3].total)
        assert.are.equal(1, counts.fetched)
        assert.are.equal(1, counts.failed)
        assert.are.equal(1, counts.skipped)
        local pending = plugin._pending_images["https://a.example/t"]
        assert.are.equal(1, #pending)
        assert.are.equal("0.jpg", pending[1].name)
        assert.are.equal("https://a.example/good.jpg", pending[1].url)
    end)

    it("fetch_kept_images fetches only flag-on sources missing pending", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = spec_root .. "/exports"
        os.execute("mkdir -p " .. spec_root .. "/exports")
        local fetched = {}
        plugin._fetch_image_binary = function(_, url)
            table.insert(fetched, url)
            return fake_jpeg
        end
        local on_article = {
            title = "On",
            link = "https://a.example/on",
            source = "onfeed",
            content_html = '<img src="https://a.example/on.jpg">',
        }
        local off_article = {
            title = "Off",
            link = "https://a.example/off",
            source = "offfeed",
            content_html = '<img src="https://a.example/off.jpg">',
        }
        plugin:addSource({ name = "onfeed", url = "https://a.example/onfeed", fetch_images = true })
        plugin:addSource({ name = "offfeed", url = "https://a.example/offfeed", fetch_images = false })
        plugin:fetch_kept_images({ on_article, off_article })
        assert.are.equal(1, #fetched)
        assert.are.equal("https://a.example/on.jpg", fetched[1])
        assert.is_not_nil(plugin._pending_images["https://a.example/on"])
        assert.is_nil(plugin._pending_images["https://a.example/off"])
    end)

    it("fetch_kept_images does not refetch articles with pending images", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = spec_root .. "/exports"
        os.execute("mkdir -p " .. spec_root .. "/exports")
        local calls = 0
        plugin._fetch_image_binary = function()
            calls = calls + 1
            return fake_jpeg
        end
        local article = {
            title = "A",
            link = "https://a.example/a",
            source = "feed",
            content_html = '<img src="https://a.example/a.jpg">',
        }
        local source = { name = "feed", url = "https://a.example/feed", fetch_images = true }
        plugin:addSource(source)
        plugin:fetch_source_images(source, { article })
        assert.are.equal(1, calls)
        plugin:fetch_kept_images({ article })
        assert.are.equal(1, calls)
    end)

    it("sync abort via progress callback leaves cache unsaved and records partial", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({
            name = "s", url = "https://x/feed", enabled = true, fetch_images = false,
            fetch = function()
                return {{ title = "T", url = "https://x/1", content_html = "" }}
            end,
        })
        local ok, err = pcall(function()
            return plugin:sync(nil, function() return false end)
        end)
        assert.is_false(ok)
        assert.is_true(tostring(err):find("AlfaFeedSyncCancelled", 1, true) ~= nil)
        local fh = io.open(plugin:cache_file(), "r")
        assert.is_nil(fh)
        if fh then fh:close() end
    end)

    it("missing epub articles helper returns cached articles without files", function()
        reset_root()
        os.execute("mkdir -p " .. spec_root .. "/exports/news")
        local plugin = AlfaFeedSync:new({})
        local present = { title = "Present", url = "https://a.example/present", source = "news" }
        local missing = { title = "Missing", url = "https://a.example/missing", source = "news" }
        plugin.cache = { present, missing }
        local fh = assert(io.open(plugin:epub_path(present, spec_root .. "/exports"), "w"))
        fh:write("x")
        fh:close()
        local added = { { title = "New", url = "https://a.example/new", source = "news" } }
        local out = plugin:_missing_epub_articles(added, spec_root .. "/exports")
        assert.are.equal(2, #out)
        assert.are.equal("New", out[1].title)
        assert.are.equal("Missing", out[2].title)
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

    it("caps fetched articles by explicit max_per_feed in fetch_feed", function()
        local saved = fake_body
        fake_body = "<rss><channel>"
            .. "<item><title>A</title><link>https://x/a</link></item>"
            .. "<item><title>B</title><link>https://x/b</link></item>"
            .. "<item><title>C</title><link>https://x/c</link></item>"
            .. "</channel></rss>"
        local plugin = AlfaFeedSync:new({})
        local articles = plugin:fetch_feed("https://x/feed", "HN", { max_per_feed = 2 })
        fake_body = saved
        assert.are.equal(2, #articles)
        assert.are.equal("A", articles[1].title)
    end)

    it("sync stores successive batches of new articles from the same feed", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        local saved = fake_body
        fake_body = "<rss><channel>"
            .. "<item><title>A</title><link>https://x/a</link></item>"
            .. "<item><title>B</title><link>https://x/b</link></item>"
            .. "<item><title>C</title><link>https://x/c</link></item>"
            .. "<item><title>D</title><link>https://x/d</link></item>"
            .. "<item><title>E</title><link>https://x/e</link></item>"
            .. "</channel></rss>"
        assert.is_true(plugin:add_source("Feed", "https://x/feed", true, false, { max_per_feed = 2 }))
        local first = plugin:sync()
        local second = plugin:sync()
        local third = plugin:sync()
        local fourth = plugin:sync()
        fake_body = saved
        assert.are.equal(2, first.added)
        assert.are.equal(2, second.added)
        assert.are.equal(1, third.added)
        assert.are.equal(0, fourth.added)
        assert.are.equal(5, fourth.total)
        reset_root()
    end)

    it("repeated syncs settle after retention evictions (#190)", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        local export_dir = spec_root .. "/exports"
        plugin.buildEPUB = function(_, _, path)
            local fh = assert(io.open(path, "w"))
            fh:write("epub")
            fh:close()
            return true
        end
        local function twelve()
            local items = {}
            for i = 1, 12 do
                table.insert(items, { title = "T" .. i, url = "https://x/" .. i, source = "Big" })
            end
            return items
        end
        plugin:addSource({
            name = "Big", fetch_images = false, max_per_feed = 5, max_keep = 8, fetch = twelve,
        })
        local first = plugin:sync(export_dir)
        assert.are.equal(5, first.added)
        assert.are.equal(5, first.total)
        local second = plugin:sync(export_dir)
        assert.are.equal(5, second.added)
        assert.are.equal(8, second.total)
        local third = plugin:sync(export_dir)
        assert.are.equal(2, third.added)
        assert.are.equal(8, third.total)
        local fourth = plugin:sync(export_dir)
        assert.are.equal(0, fourth.added)
        assert.are.equal(0, fourth.exported)
        assert.are.equal(8, fourth.total)
        reset_root()
    end)

    it("evicted history persists across reload and stays bounded by max_keep (#190)", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({
            name = "S", fetch_images = false, max_keep = 2, fetch = function() return {} end,
        })
        plugin.cache = {}
        plugin.cache_keys = {}
        for i = 1, 5 do
            local article = { title = "U" .. i, url = "https://u/" .. i, source = "S" }
            table.insert(plugin.cache, article)
            plugin.cache_keys[plugin:articleKey(article)] = true
        end
        plugin:trim_cache()
        plugin:commit_evictions()
        local fh = assert(io.open(plugin:cache_file(), "w"))
        fh:write("return " .. serialize_value({
            articles = plugin.cache, evicted_history = plugin.evicted_history,
        }) .. "\n")
        fh:close()
        local reloaded = AlfaFeedSync:new({})
        assert.are.equal(2, #reloaded:getCachedArticles())
        assert.are.equal(2, #reloaded.evicted_history["S"])
        assert.is_false(reloaded:storeArticle({ title = "U1", url = "https://u/1", source = "S" }))
        assert.is_false(reloaded:storeArticle({ title = "U2", url = "https://u/2", source = "S" }))
        reset_root()
    end)

    it("cancelled sync defers retention deletions so rollback keeps books (#190)", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        local export_dir = spec_root .. "/exports"
        plugin.buildEPUB = function(_, _, path)
            local fh = assert(io.open(path, "w"))
            fh:write("epub")
            fh:close()
            return true
        end
        local function items(from, to)
            local out = {}
            for i = from, to do
                table.insert(out, { title = "R" .. i, url = "https://r/" .. i, source = "feed" })
            end
            return out
        end
        local source = {
            name = "feed", fetch_images = false, max_keep = 100, max_per_feed = 20,
            fetch = function() return items(1, 3) end,
        }
        plugin:addSource(source)
        local first = plugin:sync(export_dir)
        assert.are.equal(3, first.added)
        local fh = assert(io.open(plugin:cache_file(), "w"))
        fh:write("return " .. serialize_value({
            articles = plugin.cache, evicted_history = plugin.evicted_history,
        }) .. "\n")
        fh:close()
        local function exists(i)
            local handle = io.open(
                plugin:epub_path({ title = "R" .. i, url = "https://r/" .. i, source = "feed" }, export_dir), "r")
            if handle then
                handle:close()
                return true
            end
            return false
        end
        assert.is_true(exists(1))
        source.max_keep = 2
        source.fetch = function() return items(4, 6) end
        local ok = pcall(function()
            return plugin:sync(export_dir, function(phase)
                if phase == "Building" then
                    return false
                end
            end)
        end)
        assert.is_false(ok)
        assert.is_true(exists(1))
        plugin:load_cache()
        assert.are.equal(3, #plugin:getCachedArticles())
        assert.is_true(exists(1))
        assert.is_true(exists(2))
        reset_root()
    end)

    it("clean cache and clean source purge evicted history (#190)", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({
            name = "S", fetch_images = false, max_keep = 2, fetch = function() return {} end,
        })
        plugin:addSource({
            name = "T", fetch_images = false, max_keep = 1, fetch = function() return {} end,
        })
        plugin.cache = {}
        plugin.cache_keys = {}
        local seeds = {
            { title = "U1", url = "https://u/1", source = "S" },
            { title = "U2", url = "https://u/2", source = "S" },
            { title = "U3", url = "https://u/3", source = "S" },
            { title = "V1", url = "https://v/1", source = "T" },
            { title = "V2", url = "https://v/2", source = "T" },
        }
        for _, article in ipairs(seeds) do
            table.insert(plugin.cache, article)
            plugin.cache_keys[plugin:articleKey(article)] = true
        end
        plugin:trim_cache()
        plugin:commit_evictions()
        assert.is_false(plugin:storeArticle({ title = "U1", url = "https://u/1", source = "S" }))
        plugin:clean_source("S", spec_root .. "/exports")
        assert.is_true(plugin:storeArticle({ title = "U1", url = "https://u/1", source = "S" }))
        assert.is_false(plugin:storeArticle({ title = "V1", url = "https://v/1", source = "T" }))
        plugin:clean_cache(spec_root .. "/exports")
        assert.is_true(plugin:storeArticle({ title = "V1", url = "https://v/1", source = "T" }))
        reset_root()
    end)

    it("fetch cap helper falls back to global default", function()
        local plugin = AlfaFeedSync:new({})
        local many = {}
        for i = 1, 25 do
            table.insert(many, { title = "T" .. i })
        end
        assert.are.equal(20, #(plugin:_cap_fetched(many, nil)))
        many = {}
        for i = 1, 25 do
            table.insert(many, { title = "T" .. i })
        end
        assert.are.equal(2, #(plugin:_cap_fetched(many, 2)))
    end)

    it("counts words ignoring markup script and style", function()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(4, plugin:_count_words("<p>Hello <b>brave</b> new world</p>"))
        assert.are.equal(2, plugin:_count_words(
            "<script>var hidden = 'a b c'</script><style>.x { color: red; }</style>one&nbsp;two"))
        assert.are.equal(0, plugin:_count_words(""))
        assert.are.equal(0, plugin:_count_words(nil))
    end)

    it("reading minutes ceiling at 200 wpm with nil for no words", function()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(2, plugin:_reading_minutes(400))
        assert.are.equal(3, plugin:_reading_minutes(401))
        assert.are.equal(1, plugin:_reading_minutes(1))
        assert.is_nil(plugin:_reading_minutes(0))
        assert.is_nil(plugin:_reading_minutes(nil))
    end)

    it("reading time label from remembered count and nil when absent", function()
        local plugin = AlfaFeedSync:new({})
        plugin:remember_word_count("HN/Post.epub", "<p>" .. string.rep("word ", 450) .. "</p>")
        assert.are.equal("3 min read", plugin:reading_time_label("HN/Post.epub"))
        assert.is_nil(plugin:reading_time_label("HN/Missing.epub"))
    end)

    it("backfill counts words for cached articles without stored counts", function()
        local plugin = AlfaFeedSync:new({})
        plugin.cache = {
            { title = "Old Post", url = "https://x/old", source = "FeedA",
              content_html = "<p>" .. string.rep("word ", 450) .. "</p>" },
        }
        plugin:backfill_word_counts()
        assert.are.equal("3 min read", plugin:reading_time_label("FeedA/Old Post.epub"))
    end)

    it("sync backfills counts for pre-existing cached articles", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = "/tmp/news-test"
        plugin.buildEPUB = function(_, _, path)
            local fh = assert(io.open(path, "w"))
            fh:write("epub")
            fh:close()
            return true
        end
        plugin:addSource({ fetch = function()
            return { { title = "Old Post", url = "https://x/old", source = "FeedA",
                       content_html = "<p>" .. string.rep("word ", 450) .. "</p>" } }
        end })
        plugin:sync()
        reset_root()
        plugin._word_counts = {}
        plugin._word_counts_loaded = false
        plugin:sync()
        assert.are.equal("3 min read", plugin:reading_time_label("FeedA/Old Post.epub"))
    end)

    it("reading time label reloads counts written after first lookup", function()
        reset_root()
        local reader = AlfaFeedSync:new({})
        assert.is_nil(reader:reading_time_label("HN/Post.epub"))
        local writer = AlfaFeedSync:new({})
        writer:remember_word_count("HN/Post.epub", "<p>" .. string.rep("word ", 450) .. "</p>")
        assert.is_true(writer:save_word_counts())
        assert.are.equal("3 min read", reader:reading_time_label("HN/Post.epub"))
    end)

    local function install_capture_logger()
        local lines = {}
        local capture = {}
        for _, level in ipairs({ "dbg", "info", "warn", "err" }) do
            capture[level] = function(...)
                local parts = {}
                for i = 1, select("#", ...) do
                    table.insert(parts, tostring(select(i, ...)))
                end
                table.insert(lines, { level = level, text = table.concat(parts, " ") })
            end
        end
        package.loaded["logger"] = capture
        package.preload["logger"] = function() return capture end
        return lines, capture
    end

    local function restore_logger()
        package.loaded["logger"] = nil
        package.preload["logger"] = nil
    end

    local function log_text(lines, level)
        local out = {}
        for _, line in ipairs(lines) do
            if line.level == level then
                table.insert(out, line.text)
            end
        end
        return table.concat(out, "\n")
    end

    it("sync warns with feed name and code when a feed fails", function()
        local lines = install_capture_logger()
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "BrokenFeed", fetch = function() return nil, "HTTP 404" end })
        plugin:sync()
        restore_logger()
        assert.is_true(log_text(lines, "warn"):find("BrokenFeed", 1, true) ~= nil)
        assert.is_true(log_text(lines, "warn"):find("404", 1, true) ~= nil)
    end)

    it("sync logs info totals on a clean sync", function()
        local lines = install_capture_logger()
        local plugin = AlfaFeedSync:new({})
        plugin.export_dir = "/tmp/news-test-log"
        plugin.buildEPUB = function(_, _, path)
            local fh = assert(io.open(path, "w"))
            fh:write("epub")
            fh:close()
            return true
        end
        plugin:addSource({ fetch = function()
            return { { title = "One", url = "https://x/1", source = "FeedA",
                       content_html = "<p>body text here</p>" } }
        end })
        plugin:sync()
        restore_logger()
        local info = log_text(lines, "info")
        assert.is_true(info:find("added=1", 1, true) ~= nil, info)
        assert.is_true(info:find("exported=1", 1, true) ~= nil, info)
        assert.is_true(info:find("failed=0", 1, true) ~= nil, info)
    end)

    it("export writer failure logs err with article path", function()
        local lines = install_capture_logger()
        local plugin = AlfaFeedSync:new({})
        plugin.buildEPUB = function() return false end
        plugin:export_articles(
            { { title = "X", url = "https://x/1", source = "FeedA" } }, "/tmp/news-test-log")
        restore_logger()
        assert.is_true(log_text(lines, "err"):find("/tmp/news-test-log/FeedA/X.epub", 1, true) ~= nil)
    end)

    it("fetch_feed logs parse count at dbg", function()
        local lines = install_capture_logger()
        local plugin = AlfaFeedSync:new({})
        plugin:fetch_feed("https://x/feed", "HN")
        restore_logger()
        assert.is_true(log_text(lines, "dbg"):find("items=1", 1, true) ~= nil)
    end)

    it("sync works when the logger module errors on load", function()
        package.loaded["logger"] = nil
        package.preload["logger"] = function() error("logger unavailable") end
        local plugin = AlfaFeedSync:new({})
        local articles = plugin:fetch_feed("https://x/feed", "HN")
        restore_logger()
        assert.are.equal(1, #articles)
    end)

    it("clean_cache logs info counts", function()
        local lines = install_capture_logger()
        local plugin = AlfaFeedSync:new({})
        plugin.cache = { { title = "A", url = "https://x/a", source = "FeedA" } }
        plugin:clean_cache(spec_root .. "/exports")
        restore_logger()
        assert.is_true(log_text(lines, "info"):find("articles=1", 1, true) ~= nil)
    end)

    it("read-state sync warns and infos without a server account", function()
        local lines = install_capture_logger()
        local plugin = AlfaFeedSync:new({})
        plugin:sync_read_state("/tmp/news-test")
        restore_logger()
        assert.is_true(log_text(lines, "warn"):find("read-state", 1, true) ~= nil)
        assert.is_true(log_text(lines, "info"):find("read-state", 1, true) ~= nil)
    end)

    local function write_sized(path, bytes)
        local dir = path:match("^(.*)/[^/]+$")
        if dir then
            os.execute("mkdir -p '" .. dir .. "'")
        end
        local fh = assert(io.open(path, "w"))
        fh:write(string.rep("x", bytes))
        fh:close()
    end

    it("storage usage aggregates per-source sizes sorted desc with cache and root rows", function()
        reset_root()
        local base = spec_root .. "/news"
        write_sized(base .. "/FeedA/a1.epub", 100)
        write_sized(base .. "/FeedA/a2.epub", 50)
        write_sized(base .. "/FeedA/sub/a3.epub", 70)
        write_sized(base .. "/FeedB/b1.epub", 300)
        write_sized(base .. "/stray.txt", 20)
        local plugin = AlfaFeedSync:new({})
        write_sized(plugin:data_dir() .. "/cache.lua", 40)
        plugin:addSource({ name = "FeedC", fetch = function() return {} end })
        local usage = plugin:storage_usage(base)
        assert.are.equal(540, usage.total)
        assert.are.equal(4, usage.count)
        local sum = 0
        for _, row in ipairs(usage.sources) do
            sum = sum + row.bytes
            assert.is_true(row.name ~= "cache.lua")
        end
        assert.are.equal(usage.total, sum)
        assert.are.equal("FeedB", usage.sources[1].name)
        assert.are.equal(300, usage.sources[1].bytes)
        assert.are.equal(1, usage.sources[1].count)
        assert.are.equal("FeedA", usage.sources[2].name)
        assert.are.equal(220, usage.sources[2].bytes)
        assert.are.equal(3, usage.sources[2].count)
        assert.are.equal(20, usage.sources[3].bytes)
        assert.are.equal("FeedC", usage.sources[4].name)
        assert.are.equal(0, usage.sources[4].bytes)
        assert.are.equal(0, usage.sources[4].count)
    end)

    it("bundled custom icons exist in the plugin icons folder", function()
        local expected = {
            ["play.svg"] = "235.52",
            ["storage.svg"] = "713.92",
            ["clean-cache.svg"] = "58.5833",
        }
        for file, fragment in pairs(expected) do
            local fh = assert(io.open("alfafeed.koplugin/icons/" .. file, "r"))
            local content = fh:read("*a")
            fh:close()
            assert.is_true(content:find("viewBox", 1, true) ~= nil, file)
            assert.is_true(content:find(fragment, 1, true) ~= nil, file)
        end
    end)

    it("deletion manifest counts epubs sidecars other files and cache entries", function()
        reset_root()
        local base = spec_root .. "/news"
        write_sized(base .. "/FeedA/a1.epub", 100)
        write_sized(base .. "/FeedA/a2.epub", 50)
        write_sized(base .. "/FeedA/sub/a3.epub", 70)
        write_sized(base .. "/FeedA/Title One.sdr/meta.txt", 30)
        write_sized(base .. "/FeedA/loose.png", 10)
        write_sized(base .. "/FeedB/b1.epub", 300)
        local plugin = AlfaFeedSync:new({})
        plugin.cache = {
            { title = "A1", url = "https://x/a1", source = "FeedA" },
            { title = "A2", url = "https://x/a2", source = "FeedA" },
            { title = "B1", url = "https://x/b1", source = "FeedB" },
        }
        plugin.offline_queue = { { title = "Q1", url = "https://x/q1", source = "FeedA" } }
        plugin:remember_word_count("FeedA/a1.epub", "<p>one two three</p>")
        local manifest = plugin:source_deletion_manifest("FeedA", base)
        assert.are.equal(3, manifest.epubs)
        assert.are.equal(220, manifest.epub_bytes)
        assert.are.equal(1, manifest.sidecars)
        assert.are.equal(30, manifest.sidecar_bytes)
        assert.are.equal(1, manifest.other_files)
        assert.are.equal(10, manifest.other_bytes)
        assert.are.equal(2, manifest.cache_entries)
        assert.are.equal(1, manifest.queued)
        assert.are.equal(1, manifest.wordcount_rows)
        assert.are.equal(260, manifest.total_bytes)
    end)

    it("clean_source deletes folder sidecars and cache entries for one source only", function()
        reset_root()
        local base = spec_root .. "/news"
        write_sized(base .. "/FeedA/a1.epub", 100)
        write_sized(base .. "/FeedA/Title One.sdr/meta.txt", 30)
        write_sized(base .. "/FeedB/b1.epub", 300)
        local plugin = AlfaFeedSync:new({})
        plugin:addSource({ name = "FeedA", fetch = function() return {} end })
        plugin:addSource({ name = "FeedB", fetch = function() return {} end })
        plugin.cache = {
            { title = "A1", url = "https://x/a1", source = "FeedA" },
            { title = "B1", url = "https://x/b1", source = "FeedB" },
        }
        plugin:remember_word_count("FeedA/a1.epub", "<p>one two three</p>")
        local manifest = plugin:clean_source("FeedA", base)
        assert.are.equal(1, manifest.epubs)
        assert.are.equal(1, manifest.sidecars)
        assert.are.equal(1, manifest.cache_entries)
        assert.is_true(io.open(base .. "/FeedA/a1.epub", "r") == nil)
        assert.is_true(io.open(base .. "/FeedB/b1.epub", "r") ~= nil)
        assert.are.equal(1, #plugin.cache)
        assert.are.equal("FeedB", plugin.cache[1].source)
        assert.is_nil(plugin:reading_time_label("FeedA/a1.epub"))
        local usage = plugin:storage_usage(base)
        local feed_a
        for _, row in ipairs(usage.sources) do
            if row.name == "FeedA" then
                feed_a = row
            end
        end
        assert.is_true(feed_a ~= nil, "cleaned feed row disappeared from usage")
        assert.are.equal(0, feed_a.bytes)
        assert.are.equal(0, feed_a.count)
    end)

    it("storage usage of an empty library is zero", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        os.execute("mkdir -p '" .. spec_root .. "/news'")
        local usage = plugin:storage_usage(spec_root .. "/news")
        assert.are.equal(0, usage.total)
        assert.are.equal(0, usage.count)
        assert.are.equal(0, #usage.sources)
    end)

    it("formats byte sizes", function()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal("0 B", plugin:_format_bytes(0))
        assert.are.equal("512 B", plugin:_format_bytes(512))
        assert.are.equal("1.0 KB", plugin:_format_bytes(1024))
        assert.are.equal("1.5 KB", plugin:_format_bytes(1536))
        assert.are.equal("1.0 MB", plugin:_format_bytes(1048576))
        assert.are.equal("2.5 GB", plugin:_format_bytes(2684354560))
    end)

    it("word counts persist across instances", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        plugin:remember_word_count("HN/Post.epub", "<p>" .. string.rep("word ", 450) .. "</p>")
        assert.is_true(plugin:save_word_counts())
        local reloaded = AlfaFeedSync:new({})
        assert.are.equal("3 min read", reloaded:reading_time_label("HN/Post.epub"))
        assert.is_true(io.open(spec_root .. "/alfafeed/wordcounts.lua", "r") ~= nil)
    end)

end)
