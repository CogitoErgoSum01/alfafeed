describe("greader account transport", function()
    local http_calls = {}
    local route_body = ""
    local route_code = 200
    local route_fail_when = nil
    package.preload["socket.http"] = function()
        return {
            request = function(req)
                local body = ""
                if req.source then
                    while true do
                        local chunk = req.source()
                        if not chunk then
                            break
                        end
                        body = body .. chunk
                    end
                end
                table.insert(http_calls, { url = req.url, method = req.method, headers = req.headers, body = body })
                if route_fail_when and req.url:find(route_fail_when, 1, true) then
                    return nil, "tlsv1 alert protocol version"
                end
                req.sink(route_body)
                return 1, route_code, {}, "HTTP/1.1 " .. route_code
            end,
        }
    end
    package.preload["ssl.https"] = package.preload["socket.http"]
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
            source = {
                string = function(s)
                    local sent = false
                    return function()
                        if sent then
                            return nil
                        end
                        sent = true
                        return s
                    end
                end,
            },
        }
    end
    package.loaded["socket.http"] = nil
    package.loaded["ssl.https"] = nil
    package.loaded["ltn12"] = nil
    local spec_root = "/tmp/alfafeed-greader-spec-root"
    os.execute("rm -rf " .. spec_root)
    os.execute("mkdir -p " .. spec_root)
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
            dir = function() return function() return nil end end,
        }
    end

    local AlfaFeedSync = dofile("alfafeed.koplugin/sync.lua")

    local function new_sync()
        http_calls = {}
        route_body = ""
        route_code = 200
        route_fail_when = nil
        return AlfaFeedSync:new({})
    end

    local function account_sync()
        local inst = new_sync()
        inst.server_account = { url = "http://127.0.0.1:9999", username = "joe", password = "secret" }
        return inst
    end

    describe("subscriptions parsing", function()
        it("extracts id, title, html url and category labels", function()
            local inst = new_sync()
            local decoded = {
                subscriptions = {
                    {
                        id = "feed/http://example.com/a.xml",
                        title = "Feed A",
                        htmlUrl = "http://example.com/a.xml",
                        categories = { { id = "user/-/label/Tech", label = "Tech" } },
                    },
                    { title = "Missing id" },
                    {
                        id = "feed/http://example.com/b.xml",
                        title = "Feed B",
                        htmlUrl = "http://example.com/b.xml",
                        categories = {},
                    },
                },
            }
            local subs = inst:_greader_parse_subscriptions(decoded)
            assert.are.equal(2, #subs)
            assert.are.equal("feed/http://example.com/a.xml", subs[1].id)
            assert.are.equal("Feed A", subs[1].title)
            assert.are.equal("http://example.com/a.xml", subs[1].html_url)
            assert.are.equal("Tech", subs[1].categories[1])
        end)
    end)

    describe("stream items parsing", function()
        it("maps items to article shape with server id and RFC822 date", function()
            local inst = new_sync()
            local decoded = {
                items = {
                    {
                        id = "tag:google.com,2005:reader/item/0001",
                        title = "First",
                        canonical = { { href = "https://example.com/1" } },
                        summary = { content = "Summary one" },
                        content = { content = "<p>Body one</p>" },
                        author = "Ann",
                        published = 1704067200,
                    },
                    {
                        id = "tag:google.com,2005:reader/item/0002",
                        title = "Second",
                        alternate = { { href = "https://example.com/2" } },
                        summary = { content = "Summary two" },
                        published = 1704153600,
                    },
                    { id = "tag:google.com,2005:reader/item/0003", title = "No link" },
                },
            }
            local articles = inst:_greader_parse_stream_items(decoded, "SrcName")
            assert.are.equal(2, #articles)
            assert.are.equal("First", articles[1].title)
            assert.are.equal("https://example.com/1", articles[1].url)
            assert.are.equal("Summary one", articles[1].summary)
            assert.are.equal("<p>Body one</p>", articles[1].content_html)
            assert.are.equal("Ann", articles[1].author)
            assert.are.equal("SrcName", articles[1].source)
            assert.are.equal("tag:google.com,2005:reader/item/0001", articles[1].server_id)
            assert.are.equal("Mon, 01 Jan 2024 00:00:00 GMT", articles[1].published_at)
            assert.are.equal("https://example.com/2", articles[2].url)
            assert.are.equal(articles[2].summary, articles[2].content_html)
        end)
    end)

    describe("account fetch paging", function()
        it("follows continuation, sends unread-only filter, trims to max_per_feed", function()
            local inst = account_sync()
            inst.max_per_feed = 3
            local seen_params = {}
            local seen_paths = {}
            inst._greader_request = function(_, path, params)
                table.insert(seen_paths, path)
                table.insert(seen_params, params)
                if not params.c then
                    return {
                        items = {
                            { id = "i1", title = "One", canonical = { { href = "https://x/1" } } },
                            { id = "i2", title = "Two", canonical = { { href = "https://x/2" } } },
                        },
                        continuation = "tok2",
                    }
                end
                assert.are.equal("tok2", params.c)
                return {
                    items = {
                        { id = "i3", title = "Three", canonical = { { href = "https://x/3" } } },
                        { id = "i4", title = "Four", canonical = { { href = "https://x/4" } } },
                    },
                }
            end
            local articles, err = inst:_fetch_account_source({ name = "Src", server_id = "feed/http://x/feed" })
            assert.is_nil(err)
            assert.are.equal(3, #articles)
            assert.are.equal("i1", articles[1].server_id)
            assert.are.equal(2, #seen_params)
            assert.are.equal("reader/api/0/stream/contents/feed%2Fhttp%3A%2F%2Fx%2Ffeed", seen_paths[1])
            assert.is_nil(seen_params[1].s)
            assert.are.equal("user/-/state/com.google/read", seen_params[1].xt)
        end)

        it("per-source max_per_feed caps account fetch below global", function()
            local inst = account_sync()
            inst._greader_request = function(_, path, params)
                if not params.c then
                    return {
                        items = {
                            { id = "i1", title = "One", canonical = { { href = "https://x/1" } } },
                            { id = "i2", title = "Two", canonical = { { href = "https://x/2" } } },
                        },
                        continuation = "tok2",
                    }
                end
                return {
                    items = {
                        { id = "i3", title = "Three", canonical = { { href = "https://x/3" } } },
                        { id = "i4", title = "Four", canonical = { { href = "https://x/4" } } },
                    },
                }
            end
            local articles, err = inst:_fetch_account_source({ name = "Src", server_id = "feed/http://x/feed", max_per_feed = 1 })
            assert.is_nil(err)
            assert.are.equal(1, #articles)
            assert.are.equal("i1", articles[1].server_id)
            local for_sync, sync_err = inst:_fetch_account_source(
                { name = "Src", server_id = "feed/http://x/feed", max_per_feed = 1 }, true)
            assert.is_nil(sync_err)
            assert.are.equal(4, #for_sync)
            assert.are.equal("i4", for_sync[4].server_id)
        end)
    end)

    describe("transport routing", function()
        it("account source goes to account fetch, direct source to feed fetch", function()
            local inst = account_sync()
            local calls = {}
            inst._fetch_account_source = function(_, source)
                table.insert(calls, "account:" .. tostring(source.server_id))
                return { { title = "A" } }
            end
            inst.fetch_feed = function(_, url)
                table.insert(calls, "direct:" .. url)
                return { { title = "D" } }
            end
            local a = inst:_fetch_by_transport({ transport = "account", server_id = "feed/x", url = "https://x/f" })
            local d = inst:_fetch_by_transport({ url = "https://x/f", name = "N" })
            assert.are.equal("account:feed/x", calls[1])
            assert.are.equal("direct:https://x/f", calls[2])
            assert.are.equal("A", a[1].title)
            assert.are.equal("D", d[1].title)
        end)
    end)

    describe("read mark queue", function()
        it("dedupes, rejects empty ids, maps epub path to server id", function()
            local inst = new_sync()
            assert.is_true(inst:queue_read_mark("srv1"))
            assert.is_false(inst:queue_read_mark("srv1"))
            assert.is_false(inst:queue_read_mark(""))
            assert.is_false(inst:queue_read_mark(nil))
            local article = {
                title = "Queued",
                url = "https://example.com/q1",
                source = "FeedQ",
                published_at = "Mon, 01 Jan 2024 00:00:00 GMT",
                server_id = "srvQ",
            }
            inst.cache = { article }
            local path = inst:epub_path(article, spec_root .. "/news")
            assert.is_true(inst:queue_read_mark_for_path(path, spec_root .. "/news"))
            assert.is_true(inst.read_marks_pending["srvQ"])
            assert.is_false(inst:queue_read_mark_for_path(spec_root .. "/news/nope.epub", spec_root .. "/news"))
        end)

        it("flush sends edit-tag batch and clears on success, keeps on failure", function()
            local inst = account_sync()
            inst.read_marks_pending = { srv1 = true, srv2 = true }
            local seen = {}
            inst._greader_token = function() return "tok" end
            inst._greader_post = function(_, path, body)
                table.insert(seen, { path = path, body = body })
                return "OK"
            end
            local sent, err = inst:_flush_read_marks()
            assert.is_nil(err)
            assert.are.equal(2, sent)
            assert.is_nil(next(inst.read_marks_pending))
            assert.is_true(seen[1].body:find("srv1", 1, true) ~= nil)
            assert.is_true(seen[1].body:find("a=user%2F-%2Fstate%2Fcom.google%2Fread", 1, true) ~= nil)

            inst.read_marks_pending = { srv9 = true }
            inst._greader_post = function() return nil, "offline" end
            local sent2, err2 = inst:_flush_read_marks()
            assert.is_nil(sent2)
            assert.are.equal("offline", err2)
            assert.is_true(inst.read_marks_pending["srv9"])
        end)
    end)

    describe("read ids fetch", function()
        it("pages items/ids with the read tag and converts decimal ids to tag ids", function()
            local inst = account_sync()
            local seen_paths = {}
            local seen_params = {}
            inst._greader_request = function(_, path, params)
                table.insert(seen_paths, path)
                table.insert(seen_params, params)
                if not params.c then
                    return {
                        itemRefs = { { id = 1797368388333113 } },
                        continuation = "tok2",
                    }
                end
                assert.are.equal("tok2", params.c)
                return { itemRefs = { { id = "1797368388333903" } } }
            end
            local ids, err = inst:_greader_read_ids("feed/97")
            assert.is_nil(err)
            assert.is_true(ids["tag:google.com,2005:reader/item/000662b270512e39"])
            assert.is_true(ids["tag:google.com,2005:reader/item/000662b27051314f"])
            assert.are.equal("reader/api/0/stream/items/ids", seen_paths[1])
            assert.are.equal("feed/97", seen_params[1].s)
            assert.are.equal("user/-/state/com.google/read", seen_params[1].it)
            assert.are.equal(2, #seen_params)
        end)

        it("returns nil and the error when the request fails", function()
            local inst = account_sync()
            inst._greader_request = function() return nil, "boom" end
            local ids, err = inst:_greader_read_ids("feed/97")
            assert.is_nil(ids)
            assert.are.equal("boom", err)
        end)
    end)

    describe("stream contents fetch", function()
        it("follows continuation and merges item pages", function()
            local inst = account_sync()
            local seen_paths = {}
            inst._greader_request = function(_, path, params)
                table.insert(seen_paths, path)
                if not params.c then
                    return {
                        items = { { id = "i1" }, { id = "i2" } },
                        continuation = "tok2",
                    }
                end
                assert.are.equal("tok2", params.c)
                return { items = { { id = "i3" } } }
            end
            local items, err = inst:_greader_stream_contents("user/-/state/com.google/reading-list")
            assert.is_nil(err)
            assert.are.equal(3, #items)
            assert.are.equal("i1", items[1].id)
            assert.are.equal("i3", items[3].id)
            assert.are.equal(
                "reader/api/0/stream/contents/user%2F-%2Fstate%2Fcom.google%2Freading-list",
                seen_paths[1])
        end)
    end)

    describe("http plumbing", function()
        it("fetch_raw passes method, headers and body through", function()
            local inst = new_sync()
            route_body = "response-body"
            local body, err = inst:fetch_raw("http://127.0.0.1:9999/api", 30, {
                method = "POST",
                headers = { ["Content-Type"] = "application/x-www-form-urlencoded" },
                body = "a=b&c=d",
            })
            assert.is_nil(err)
            assert.are.equal("response-body", body)
            assert.are.equal(1, #http_calls)
            assert.are.equal("POST", http_calls[1].method)
            assert.are.equal("application/x-www-form-urlencoded", http_calls[1].headers["Content-Type"])
            assert.are.equal("a=b&c=d", http_calls[1].body)
        end)

        it("auth posts credentials once and caches token header", function()
            local inst = account_sync()
            inst._greader_decode = function() return { Auth = "tok123" } end
            route_body = "{}"
            local token, err = inst:_greader_auth()
            assert.is_nil(err)
            assert.are.equal("tok123", token)
            assert.are.equal(1, #http_calls)
            assert.are.equal("POST", http_calls[1].method)
            assert.is_true(http_calls[1].url:find("ClientLogin", 1, true) ~= nil)
            assert.is_true(http_calls[1].body:find("Email=joe", 1, true) ~= nil)
            assert.is_true(http_calls[1].body:find("Passwd=secret", 1, true) ~= nil)
            local token2 = inst:_greader_auth()
            assert.are.equal("tok123", token2)
            assert.are.equal(1, #http_calls)
        end)

        it("auth falls back from https to http on transport failure", function()
            local inst = account_sync()
            inst.server_account = { url = "https://127.0.0.1:9999", username = "joe", password = "secret" }
            inst._greader_decode = function() return { Auth = "tokFB" } end
            route_body = "{}"
            route_fail_when = "https://"
            local token, err = inst:_greader_auth()
            assert.is_nil(err)
            assert.are.equal("tokFB", token)
            assert.are.equal(2, #http_calls)
            assert.is_true(http_calls[1].url:sub(1, 8) == "https://")
            assert.is_true(http_calls[2].url:sub(1, 7) == "http://")
        end)

        it("request follows fallback scheme after auth fallback", function()
            local inst = account_sync()
            inst.server_account = { url = "https://127.0.0.1:9999", username = "joe", password = "secret" }
            inst._greader_decode = function() return { Auth = "tokFB" } end
            route_body = "{}"
            route_fail_when = "https://"
            local body, err = inst:_greader_request_raw("GET", "reader/api/0/subscription/list", { output = "json" }, nil)
            assert.is_nil(err)
            assert.are.equal("{}", body)
            assert.are.equal(3, #http_calls)
            assert.is_true(http_calls[2].url:sub(1, 7) == "http://")
            assert.is_true(http_calls[3].url:sub(1, 7) == "http://")
        end)

        it("auth does not fall back on http error status", function()
            local inst = account_sync()
            route_code = 401
            local token, err = inst:_greader_auth()
            assert.is_nil(token)
            assert.is_true(tostring(err):find("401", 1, true) ~= nil)
            assert.are.equal(1, #http_calls)
        end)

        it("auth parses plain-text ClientLogin response", function()
            local inst = account_sync()
            inst._greader_decode = function() return nil end
            route_body = "SID=sid1\nLSID=lsid1\nAuth=tok777\n"
            local token, err = inst:_greader_auth()
            assert.is_nil(err)
            assert.are.equal("tok777", token)
        end)
    end)

    describe("request logging", function()
        local function install_capture()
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
            return lines
        end

        local function restore()
            package.loaded["logger"] = nil
            package.preload["logger"] = nil
        end

        local function text_of(lines, level)
            local out = {}
            for _, line in ipairs(lines) do
                if line.level == level then
                    table.insert(out, line.text)
                end
            end
            return table.concat(out, "\n")
        end

        it("logs dbg request line without credentials on success", function()
            local lines = install_capture()
            local inst = account_sync()
            route_body = "Auth=tok123"
            local body = inst:_greader_request_raw("GET", "reader/api/0/token", nil, nil)
            restore()
            assert.is_true(tostring(body):find("tok123", 1, true) ~= nil)
            local all = text_of(lines, "dbg") .. text_of(lines, "info") .. text_of(lines, "warn")
            assert.is_true(all:find("reader/api/0/token", 1, true) ~= nil, all)
            assert.is_true(all:find("secret", 1, true) == nil, all)
        end)

        it("warns with path when a server request fails", function()
            local lines = install_capture()
            local inst = account_sync()
            route_fail_when = "subscription/list"
            route_body = "{}"
            inst:_greader_request("reader/api/0/subscription/list", { output = "json" })
            restore()
            local warn = text_of(lines, "warn")
            assert.is_true(warn:find("subscription/list", 1, true) ~= nil, warn)
        end)
    end)

    describe("opml import", function()
        it("marks imported sources with opml origin", function()
            local inst = new_sync()
            local seen_opts = nil
            inst.add_source = function(_, name, url, enabled, fetch_images, opts)
                seen_opts = opts
                return true
            end
            local added, skipped = inst:import_feeds({ { name = "N", url = "https://x/f" } })
            assert.are.equal(1, added)
            assert.are.equal(0, skipped)
            assert.are.equal("opml", seen_opts.origin)
        end)
    end)
end)
