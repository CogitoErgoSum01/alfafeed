describe("alfafeed sync parser module", function()
    local parser = dofile("alfafeed.koplugin/sync/parser.lua")
    local fake = {}

    it("unescapes and escapes xml entities", function()
        assert.are.equal("&<>\"'' ", parser.xml_unescape("&amp;&lt;&gt;&quot;&apos;&#39;&nbsp;"))
        assert.are.equal("a &amp; &lt;b&gt;", parser.xml_escape("a & <b>"))
        assert.is_nil(parser.xml_unescape(nil))
        assert.are.equal("a &amp; b &amp; c", parser.escape_stray_markup("a & b &amp; c"))
    end)

    it("parses RSS items with content-encoded preference", function()
        local xml = "<rss><channel><item><title>First &amp; Post</title><link>https://x/1</link>"
            .. "<pubDate>Wed, 23 Dec 2026 10:00:00 GMT</pubDate><description>Summary one</description>"
            .. "<content:encoded><![CDATA[<p>Full body</p>]]></content:encoded></item>"
            .. "<item><title>Second</title><link>https://x/2</link>"
            .. "<description>Only summary</description></item></channel></rss>"
        local items = parser.parse_feed(fake, xml, "HN", nil)
        assert.are.equal(2, #items)
        assert.are.equal("First & Post", items[1].title)
        assert.are.equal("https://x/1", items[1].url)
        assert.are.equal("<p>Full body</p>", items[1].content_html)
        assert.are.equal("Summary one", items[1].summary)
        assert.are.equal("HN", items[1].source)
        assert.are.equal("Only summary", items[2].content_html)
    end)

    it("falls back to Atom entries", function()
        local xml = "<feed><entry><title>Atom One</title><link href=\"https://x/a\"/>"
            .. "<published>2026-12-23T10:00:00Z</published><summary>Atom summary</summary></entry></feed>"
        local items = parser.parse_feed(fake, xml, "AtomSrc", nil)
        assert.are.equal(1, #items)
        assert.are.equal("Atom One", items[1].title)
        assert.are.equal("https://x/a", items[1].url)
        assert.are.equal("Atom summary", items[1].content_html)
    end)

    it("returns empty list for non-string input", function()
        assert.are.equal(0, #parser.parse_feed(fake, nil, "X", nil))
        assert.are.equal(0, #parser.parse_feed(fake, 42, "X", nil))
    end)

    it("probes channel title and icon url", function()
        local xml = "<rss><channel><title>Chan</title><image><url>https://x/icon.png</url></image></channel></rss>"
        local probe = parser.parse_probe(fake, xml, "https://x/feed")
        assert.are.equal("Chan", probe.title)
        assert.are.equal("https://x/icon.png", probe.icon_url)
        local bare = parser.parse_probe(fake, "<rss><channel><title>B</title></channel></rss>", "https://blog.example/feed.xml")
        assert.are.equal("https://blog.example/favicon.ico", bare.icon_url)
    end)

    it("normalizes article url and content fallback", function()
        local a = parser.normalize_article(fake, { link = "https://x/9", summary = "S" })
        assert.are.equal("https://x/9", a.url)
        assert.are.equal("S", a.content_html)
        local b = parser.normalize_article(fake, "notatable")
        assert.are.equal("notatable", b)
    end)

    it("applies keyword blacklist and whitelist", function()
        local article = { title = "Google AI news", summary = "Models", content_html = "" }
        assert.is_true(parser.article_matches_keywords(fake, article, {}))
        assert.is_false(parser.article_matches_keywords(fake, article, { keywords_blacklist = { "google" } }))
        assert.is_true(parser.article_matches_keywords(fake, article, { keywords_whitelist = { "models" } }))
        assert.is_false(parser.article_matches_keywords(fake, article, { keywords_whitelist = { "sports" } }))
    end)
end)
