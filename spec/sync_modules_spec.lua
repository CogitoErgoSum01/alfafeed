describe("alfafeed sync submodules", function()
    local identity = dofile("alfafeed.koplugin/sync/identity.lua")
    local images = dofile("alfafeed.koplugin/sync/images.lua")
    local greader = dofile("alfafeed.koplugin/sync/greader.lua")
    local readstate = dofile("alfafeed.koplugin/sync/readstate.lua")
    local epub = dofile("alfafeed.koplugin/sync/epub.lua")
    local store = dofile("alfafeed.koplugin/sync/store.lua")
    local sources = dofile("alfafeed.koplugin/sync/sources.lua")

    it("identity normalizes url keys", function()
        assert.are.equal("example.com/Path", identity.normalize_url_key("HTTP://Example.COM/Path/"))
        assert.are.equal("example.com/a?a=1&b=2",
            identity.normalize_url_key("https://www.example.com:443/a/?utm_source=x&b=2&a=1"))
        assert.are.equal("example.com:8080/a", identity.normalize_url_key("https://example.com:8080/a"))
        assert.are.equal("", identity.normalize_url_key(nil))
        assert.are.equal("", identity.normalize_url_key(42))
    end)

    it("images module exposes its pipeline functions", function()
        for _, name in ipairs({ "image_ext_for", "_image_urls", "_localize_html", "_fetch_image_binary",
            "_image_tmp_dir", "_cleanup_pending_images", "fetch_source_images", "fetch_kept_images",
            "download_icon", "icon_path" }) do
            assert.are.equal("function", type(images[name]), name)
        end
    end)

    it("greader module exposes its transport functions", function()
        for _, name in ipairs({ "greader_url_encode", "greader_alternate_base", "greader_transport_err",
            "_greader_account", "_greader_auth", "_greader_request_raw", "_greader_request",
            "_greader_subscriptions", "_greader_parse_stream_items", "_fetch_account_source",
            "_greader_read_ids", "_greader_stream_contents" }) do
            assert.are.equal("function", type(greader[name]), name)
        end
    end)

    it("readstate module exposes its functions", function()
        for _, name in ipairs({ "queue_read_mark", "queue_read_mark_for_path", "_flush_read_marks",
            "_targeted_heal_streams", "sync_read_state" }) do
            assert.are.equal("function", type(readstate[name]), name)
        end
    end)

    it("epub module exposes export and build", function()
        assert.are.equal("function", type(epub.export_articles))
        assert.are.equal("function", type(epub.buildEPUB))
    end)

    it("store module exposes persistence and cleanup functions", function()
        for _, name in ipairs({ "data_dir", "cache_file", "save_cache", "load_cache",
            "source_config_file", "save_source_overrides", "load_source_overrides",
            "word_count_file", "load_word_counts", "save_word_counts", "_count_words",
            "_reading_minutes", "remember_word_count", "reading_time_label", "backfill_word_counts",
            "articleKey", "storeArticle", "queueOffline", "getCachedArticles", "_note_fetch_outcome",
            "source_is_broken", "trim_cache", "make_dir", "getPickerItems", "news_dir",
            "epub_relpath", "epub_path", "_format_bytes", "storage_usage", "_scan_source_dir",
            "source_deletion_manifest", "clean_source", "clean_cache" }) do
            assert.are.equal("function", type(store[name]), name)
        end
    end)

    it("sources module exposes opml and edit functions", function()
        for _, name in ipairs({ "sourceDefaults", "applySourceOptions", "source_defaults",
            "parse_opml", "load_opml_sources", "validate_source_edit", "save_source_edit",
            "add_source", "import_feeds" }) do
            assert.are.equal("function", type(sources[name]), name)
        end
    end)
end)
