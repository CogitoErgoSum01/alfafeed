describe("alfafeed paging", function()
    local paging = dofile("alfafeed.koplugin/util/paging.lua")
    local wrap_page = paging.wrap_page

    -- The footer chevrons and swipe gestures both route through
    -- gotoPage(page - 1) / gotoPage(page + 1), so wrap_page is exercised
    -- here with exactly those targets.

    it("wraps previous from the first page to the last", function()
        assert.are.equal(24, wrap_page(1 - 1, 24))
        assert.are.equal(2, wrap_page(1 - 1, 2))
    end)

    it("wraps next from the last page to the first", function()
        assert.are.equal(1, wrap_page(24 + 1, 24))
        assert.are.equal(1, wrap_page(2 + 1, 2))
    end)

    it("moves by one from a middle page", function()
        assert.are.equal(4, wrap_page(5 - 1, 24))
        assert.are.equal(6, wrap_page(5 + 1, 24))
    end)

    it("leaves in-range pages unchanged", function()
        assert.are.equal(1, wrap_page(1, 24))
        assert.are.equal(24, wrap_page(24, 24))
    end)

    it("is a no-op target on a single page", function()
        assert.are.equal(1, wrap_page(1 - 1, 1))
        assert.are.equal(1, wrap_page(1 + 1, 1))
        assert.are.equal(1, wrap_page(1, 1))
    end)

    it("defaults a missing page count to one page", function()
        assert.are.equal(1, wrap_page(0, nil))
        assert.are.equal(1, wrap_page(2, nil))
    end)
end)
