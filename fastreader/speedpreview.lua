-- A temporary RSVP sample with independent word and expiry timers.
local BottomContainer = require("ui/widget/container/bottomcontainer")
local ButtonDialog = require("ui/widget/buttondialog")
local RSVPWidget = require("fastreader/widget")
local Screen = require("device").screen
local UIManager = require("ui/uimanager")
local T = require("ffi/util").template
local _ = require("gettext")
local util = require("util")

local SpeedPreview = ButtonDialog:extend{
    name = "fastreader_speed_preview",
    modal = true,
    duration = 10,
}

function SpeedPreview:init()
    ButtonDialog.init(self)
    self[1] = BottomContainer:new{ dimen = Screen:getSize(), self.movable }
    self.sample = RSVPWidget:new{ plugin = self.plugin }
    local text = _("Morning light crossed the quiet garden. A small bird landed on the fence and watched the leaves move in the breeze. Beyond the trees, the road turned toward the hills.")
    self.words = {}
    for _, word in ipairs(util.splitToWords(text)) do
        if word:find("[^%s%p]") then
            self.words[#self.words + 1] = word
        end
    end
    self.sample:updateWord(self.words, 1)
end

function SpeedPreview:paintTo(bb, x, y)
    self.sample:paintTo(bb, x, y)
    ButtonDialog.paintTo(self, bb, x, y)
end

function SpeedPreview:onSetDimensions(dimen)
    self[1].dimen = dimen
    self.sample:handleResize(dimen)
end

SpeedPreview.onScreenResize = SpeedPreview.onSetDimensions

function SpeedPreview:onShow()
    ButtonDialog.onShow(self)
    UIManager:setDirty(self, "fast", self.sample.box_dimen)
    self.tick = function()
        local next_word = self.sample.current_index % #self.words + 1
        self.sample:updateWord(self.words, next_word)
        UIManager:setDirty(self, "fast", self.sample.box_dimen)
        UIManager:scheduleIn(60 / self.speed, self.tick)
    end
    self.timeout = function() self:finish(false) end
    UIManager:scheduleIn(self.duration, self.timeout)
    UIManager:scheduleIn(60 / self.speed, self.tick)
end

function SpeedPreview:onCloseWidget()
    UIManager:unschedule(self.tick)
    UIManager:unschedule(self.timeout)
    self.plugin.speed_preview = nil
    self.sample:freeWidgets()
    UIManager:setDirty(nil, "ui", self.sample.box_dimen)
    ButtonDialog.onCloseWidget(self)
end

function SpeedPreview:finish(keep)
    if self.plugin.speed_preview == self then
        UIManager:close(self)
        if keep then self.on_keep() else self.on_retry() end
    end
    return true
end

function SpeedPreview:onClose()
    return self:finish(false)
end

function SpeedPreview.show(plugin, speed, on_keep, on_retry)
    local preview
    preview = SpeedPreview:new{
        plugin = plugin,
        speed = speed,
        on_keep = on_keep,
        on_retry = on_retry,
        title = T(_("%1 WPM. Confirm within %2 seconds to keep this speed."), speed, SpeedPreview.duration),
        buttons = {{
            {
                text = _("Back"),
                id = "retry_speed",
                callback = function() preview:finish(false) end,
            },
            {
                text = _("Keep this speed"),
                id = "keep_speed",
                callback = function() preview:finish(true) end,
            },
        }},
    }
    plugin.speed_preview = preview
    UIManager:show(preview)
end

return SpeedPreview
