describe("FastReader speed controls #unit", function()
    local Harness = require("support/koreader")

    local function open_speed(h)
        local menu = { updates = 0, updateItems = function(self)
            self.updates = self.updates + 1
        end }
        h:menu()[6].sub_item_table[1].callback(menu)
        return h.shown[#h.shown].widget, menu
    end

    it("labels the custom-speed action and offers an explicit numeric-entry button", function()
        local h = Harness.new()
        local item = h:menu()[6].sub_item_table[1]
        assert.matches("Set speed", item.text_func())
        assert.matches("250 WPM", item.text_func())
        local spin = open_speed(h)
        assert.matches("Enter speed", spin.extra_text)
        assert.is_function(spin.extra_callback)
    end)

    for _, device in ipairs({
        { name = "LCD", eink = false, android = false, count = 7 },
        { name = "Android LCD", eink = false, android = true, count = 7 },
        { name = "Kindle", eink = true, android = false, count = 4 },
        { name = "Android e-ink", eink = true, android = true, count = 4 },
    }) do
        local config = device
        it("offers appropriate presets on " .. config.name, function()
            local h = Harness.new(config)
            local count = 0
            for _, item in ipairs(h:menu()[6].sub_item_table) do
                local wpm = item.text and tonumber(item.text:match("^(%d+) WPM"))
                if wpm then
                    count = count + 1
                    if config.eink then assert.is_true(wpm <= 250) end
                end
            end
            assert.are.equal(config.count, count)
        end)
    end

    it("offers exact 1 WPM increments and explains direct numeric entry", function()
        local h = Harness.new()
        local spin = open_speed(h)
        assert.are.equal(1, spin.value_min)
        assert.are.equal(1000, spin.value_max)
        assert.are.equal(1, spin.value_step)
        assert.matches("Tap", spin.info_text)
        spin.callback({ value = 237 })
        assert.are.equal(237, h:newPlugin().rsvp_speed)
    end)

    it("explains the e-ink limit when opening custom speed", function()
        local h = Harness.new({ eink = true })
        local spin = open_speed(h)
        assert.matches("[Ee]%-ink", spin.info_text)
        assert.matches("250", spin.info_text)
    end)

    it("accepts a single WPM on e-ink without a high-speed confirmation", function()
        local h = Harness.new({ eink = true })
        local spin, menu = open_speed(h)
        spin.callback({ value = 1 })
        assert.are.equal(1, h.saved.rsvp_speed)
        assert.are.equal(1, menu.updates)
        assert.is_nil(h.shown[#h.shown].widget.ok_callback)
    end)

    it("offers a speed test before persisting a high custom e-ink speed", function()
        local h = Harness.new({ eink = true })
        local spin, menu = open_speed(h)
        spin.callback({ value = 333 })
        assert.are.equal(250, h.plugin.rsvp_speed)
        assert.are.equal(0, h.flushes)
        assert.are.equal(0, menu.updates)
        local warning = h.shown[#h.shown].widget
        assert.matches("333", warning.text)
        assert.matches("[Ee]%-ink", warning.text)
        assert.are.equal("Test speed", warning.ok_text)
    end)

    it("cancelling a high-speed warning leaves settings and timers alone", function()
        local h = Harness.new({ eink = true })
        h.plugin:startRSVP()
        local timer = h.plugin.rsvp_timer
        local spin, menu = open_speed(h)
        spin.callback({ value = 333 })
        local warning = h.shown[#h.shown].widget
        assert.is_function(warning.ok_callback)
        warning.cancel_callback()
        assert.are.equal(250, h.plugin.rsvp_speed)
        assert.are.equal(timer, h.plugin.rsvp_timer)
        assert.are.equal(0, h.flushes)
        assert.are.equal(0, menu.updates)
    end)

    for _, value in ipairs({ 0, -1, 1001, 2.5, math.huge, -math.huge, 0/0, "abc" }) do
        local invalid = value
        it("rejects invalid custom speed " .. tostring(invalid), function()
            local h = Harness.new()
            local spin, menu = open_speed(h)
            spin.callback({ value = invalid })
            assert.are.equal(250, h.plugin.rsvp_speed)
            assert.are.equal(0, h.flushes)
            assert.are.equal(0, menu.updates)
        end)
    end

    for _, value in ipairs({ 0, -1, 1001, math.huge, -math.huge, 0/0, "abc" }) do
        local invalid = value
        it("replaces invalid stored speed " .. tostring(invalid) .. " with the default", function()
            local h = Harness.new({ settings = { rsvp_speed = invalid } })
            assert.are.equal(250, h.plugin.rsvp_speed)
            h.plugin:startRSVP()
            assert.is_true(h.plugin.rsvp_enabled)
        end)
    end

    it("rounds a previously saved fractional speed instead of resetting it", function()
        local h = Harness.new({ settings = { rsvp_speed = 50.5 } })
        assert.are.equal(51, h.plugin.rsvp_speed)
    end)

    it("replaces the active timer without skipping a word or leaving a stale tick", function()
        local h = Harness.new({ pages = { "one two three four five" } })
        local p = h.plugin
        p:startRSVP()
        h:advance(0.1)
        local old_timer = p.rsvp_timer
        local spin = open_speed(h)
        spin.callback({ value = 333 })
        assert.are_not.equal(old_timer, p.rsvp_timer)
        assert.are.equal(1, #h.queue)
        assert.are.equal(1, p.current_word_index)
        h:advance(60/333 - 0.001)
        assert.are.equal(1, p.current_word_index)
        h:advance(0.002)
        assert.are.equal(2, p.current_word_index)
        p:stopRSVP()
        h:advance(1)
        assert.are.equal(0, #h.queue)
    end)

    it("presets also reschedule the active word timer", function()
        local h = Harness.new()
        h.plugin:startRSVP()
        h:menu()[6].sub_item_table[2].callback()
        h:advance(0.599)
        assert.are.equal(1, h.plugin.current_word_index)
        h:advance(0.001)
        assert.are.equal(2, h.plugin.current_word_index)
    end)

    it("keeps a paused session paused after changing speed", function()
        local h = Harness.new()
        h.plugin:startRSVP()
        h.plugin:onKeyPress(Harness.key("Press"))
        local spin = open_speed(h)
        spin.callback({ value = 333 })
        assert.is_nil(h.plugin.rsvp_timer)
        assert.are.equal(0, #h.queue)
        h.plugin:onKeyPress(Harness.key("Press"))
        h:advance(60/333 + 0.001)
        assert.are.equal(2, h.plugin.current_word_index)
    end)

    it("does not create a second timer while waiting for the next page", function()
        local h = Harness.new({ pages = { "one", "two three four" } })
        h.plugin:startRSVP()
        h:advance(0.24)
        local transition = h.plugin.pending_resume_task
        local spin = open_speed(h)
        spin.callback({ value = 333 })
        assert.is_nil(h.plugin.rsvp_timer)
        assert.are.equal(transition, h.plugin.pending_resume_task)
        assert.are.equal(1, #h.queue)
        h:advance(0.1)
        assert.are.equal(1, #h.queue)
        h:advance(60/333 + 0.001)
        assert.are.equal(2, h.plugin.current_word_index)
    end)

    it("warns about saved high e-ink speeds without consuming stop gestures", function()
        local h = Harness.new({ eink = true, settings = { rsvp_speed = 400 } })
        h.plugin:startRSVP()
        local found = false
        for _, shown in ipairs(h.shown) do
            if shown.widget.text and shown.widget.text:match("[Ee]%-ink") then
                assert.is_true(shown.widget.toast)
                found = true
            end
        end
        assert.is_true(found)
        assert.are.equal(400, h.plugin.rsvp_speed)
        h.plugin.rsvp_widget:onTap()
        assert.is_false(h.plugin.rsvp_enabled)
        assert.are.equal(0, #h.queue)
    end)

    it("does not show e-ink warnings on an Android LCD", function()
        local h = Harness.new({ android = true, settings = { rsvp_speed = 400 } })
        h.plugin:startRSVP()
        assert.are.equal(1, #h.shown)
        local spin = open_speed(h)
        spin.callback({ value = 733 })
        assert.are.equal(733, h.saved.rsvp_speed)
        assert.is_nil(h.shown[#h.shown].widget.ok_callback)
    end)

    it("warns at the reported 250 WPM boundary but not below it", function()
        for _, speed in ipairs({ 249, 250 }) do
            local h = Harness.new({ eink = true, settings = { rsvp_speed = speed } })
            h.plugin:startRSVP()
            assert.are.equal(speed == 250 and 2 or 1, #h.shown)
        end
    end)
end)
