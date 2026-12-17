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
    package.preload["luasettings"] = function()
        return {
            open = function(_, path)
                local data = {}
                local ok, loaded = pcall(dofile, path)
                if ok and type(loaded) == "table" then data = loaded end
                return {
                    readSetting = function(_, k) return data[k] end,
                    saveSetting = function(_, k, v) data[k] = v end,
                    flush = function() return true end,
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

    it("uses the alfafeed data dir", function()
        reset_root()
        local plugin = AlfaFeedSync:new({})
        assert.are.equal(spec_root .. "/alfafeed", plugin:data_dir())
        assert.are.equal(spec_root .. "/alfafeed/cache.lua", plugin:cache_file())
    end)

end)
