describe("alfafeed util modules", function()
    package.preload["libs/libkoreader-lfs"] = function()
        return {
            attributes = function(p, attr)
                if attr == "modification" and p == "/fake/file.epub" then
                    return 12345
                end
                return nil
            end,
        }
    end
    package.loaded["libs/libkoreader-lfs"] = nil
    package.preload["gettext"] = function()
        return function(s)
            return s
        end
    end
    package.loaded["gettext"] = nil
    package.preload["ffi/util"] = function()
        return {
            template = function(fmt, ...)
                local args = { ... }
                return (fmt:gsub("%%%d", function(m)
                    return tostring(args[tonumber(m:sub(2))])
                end))
            end,
        }
    end
    package.loaded["ffi/util"] = nil

    local paths = dofile("alfafeed.koplugin/util/paths.lua")
    local dates = dofile("alfafeed.koplugin/util/dates.lua")
    local order = dofile("alfafeed.koplugin/util/order.lua")
    local snippets = dofile("alfafeed.koplugin/util/snippets.lua")

    describe("paths", function()
        it("normalizes directory paths with a trailing slash", function()
            assert.is_nil(paths.normalizePath(nil))
            assert.is_nil(paths.normalizePath(""))
            assert.is_nil(paths.normalizePath("/"))
            assert.are.equal("/a/b/", paths.normalizePath("/a/b"))
            assert.are.equal("/a/b/", paths.normalizePath("/a/b/"))
            assert.are.equal("a/", paths.normalizePath("a"))
        end)

        it("splits and strips path parts", function()
            assert.are.equal("b.epub", paths.basename("/a/b.epub"))
            assert.are.equal("x", paths.basename("x"))
            assert.are.equal("/a", paths.dirname("/a/b"))
            assert.are.equal("x", paths.dirname("x"))
            assert.are.equal("a", paths.stripExt("a.epub"))
            assert.are.equal("a", paths.stripExt("a"))
            assert.are.equal("a.tar", paths.stripExt("a.tar.gz"))
        end)

        it("lowercases and detects news files", function()
            assert.are.equal("abc", paths.lower("AbC"))
            assert.are.equal("", paths.lower(nil))
            assert.is_truthy(paths.isNewsFile("x.epub"))
            assert.is_truthy(paths.isNewsFile("X.HTML"))
            assert.is_falsy(paths.isNewsFile("x.txt"))
        end)

        it("reads modification time through lfs", function()
            assert.are.equal(12345, paths.fileMtime("/fake/file.epub"))
            assert.are.equal(0, paths.fileMtime("/fake/other.epub"))
        end)
    end)

    describe("dates", function()
        it("passes numeric epochs through floored", function()
            assert.are.equal(123, dates.parse_published_epoch(123.9))
            assert.are.equal(12345, dates.parse_published_epoch("12345"))
        end)

        it("parses ISO and RFC822 forms to the same epoch", function()
            local iso = dates.parse_published_epoch("2026-12-23T17:52:21Z")
            local rfc = dates.parse_published_epoch("Wed, 23 Dec 2026 17:52:21 GMT")
            assert.is_number(iso)
            assert.are.equal(iso, rfc)
        end)

        it("anchors the epoch at 1970-01-01 UTC", function()
            assert.are.equal(0, dates.parse_published_epoch("1970-01-01T00:00:00Z"))
        end)

        it("honors numeric timezone offsets", function()
            local utc = dates.parse_published_epoch("2026-12-23T17:52:21Z")
            local plus2 = dates.parse_published_epoch("2026-12-23T17:52:21+02:00")
            assert.are.equal(utc - 7200, plus2)
        end)

        it("returns nil for garbage", function()
            assert.is_nil(dates.parse_published_epoch("not a date"))
            assert.is_nil(dates.parse_published_epoch(nil))
            assert.is_nil(dates.parse_published_epoch({}))
        end)
    end)

    describe("order", function()
        it("normalizes order-by values with random fallback", function()
            assert.are.equal("name", order.normalize_order_by("name"))
            assert.are.equal("random", order.normalize_order_by("bogus"))
            assert.are.equal("random", order.normalize_order_by(nil))
        end)

        it("produces a numeric random seed", function()
            assert.is_number(order.random_seed_value())
        end)

        it("arranges items with no adjacent same-source neighbours", function()
            math.randomseed(42)
            local items = {}
            for i = 1, 3 do
                table.insert(items, { source = "A", title = "a" .. i })
            end
            for i = 1, 3 do
                table.insert(items, { source = "B", title = "b" .. i })
            end
            local out = order.arrange_random_no_adjacent(items)
            assert.are.equal(6, #out)
            for i = 2, #out do
                assert.are_not.equal(out[i - 1].source, out[i].source)
            end
            local seen = {}
            for _, item in ipairs(out) do
                seen[item.title] = true
            end
            for i = 1, 3 do
                assert.is_true(seen["a" .. i])
                assert.is_true(seen["b" .. i])
            end
        end)
    end)

    describe("snippets", function()
        it("matches contains case-insensitively with empty-needle true", function()
            assert.is_true(snippets.contains("Hello World", "world"))
            assert.is_true(snippets.contains("Hello", ""))
            assert.is_false(snippets.contains("Hello", "z"))
        end)

        it("cleans markup and entities and truncates with ellipsis", function()
            assert.are.equal("Hello World", snippets.cleanSnippet("<p>Hello <b>World</b></p>"))
            assert.are.equal("a & b", snippets.cleanSnippet("a &amp; b"))
            local long = snippets.cleanSnippet(string.rep("word ", 40))
            assert.is_true(#long <= 163)
            assert.are.equal("…", long:sub(-3))
        end)

        it("formats ages", function()
            assert.are.equal("", snippets.ageText(0))
            assert.are.equal("just now", snippets.ageText(os.time() - 30))
            assert.are.equal("1 min ago", snippets.ageText(os.time() - 90))
            assert.are.equal("2 h ago", snippets.ageText(os.time() - 7200))
        end)

        it("returns empty snippet for missing epub instead of raising", function()
            assert.are.equal("", snippets.epubSnippet("/nonexistent/book.epub"))
        end)

        it("reads html file snippets through the body", function()
            local path = os.tmpname() .. ".html"
            local fh = assert(io.open(path, "w"))
            fh:write("<html><head><title>t</title></head><body><p>Hi there</p></body></html>")
            fh:close()
            assert.are.equal("Hi there", snippets.readSnippetFromFile(path))
            os.remove(path)
        end)
    end)
end)
