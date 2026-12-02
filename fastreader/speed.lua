-- Speed selection, persistence and display-specific guidance.
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local Notification = require("ui/widget/notification")
local SpeedPreview = require("fastreader/speedpreview")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local T = require("ffi/util").template

local Speed = {
    minimum = 1,
    maximum = 1000,
    default = 250,
    eink_preset_maximum = 250,
}

local function in_range(value)
    return type(value) == "number" and value >= Speed.minimum and value <= Speed.maximum
end

function Speed.isValid(value)
    return in_range(value) and value == math.floor(value)
end

function Speed.fromSaved(value)
    -- Older versions allowed fractional values through the numeric picker.
    return in_range(value) and math.floor(value + 0.5) or Speed.default
end

local function show_invalid_speed()
    UIManager:show(InfoMessage:new{
        text = _("Enter a whole-number speed from 1 to 1000 WPM."),
        timeout = 3,
    })
end

local SpeedSpinWidget = SpinWidget:extend{}

function SpeedSpinWidget:openNumericInput()
    local picker = self.value_widget
    local dialog
    dialog = InputDialog:new{
        title = _("Enter speed…"),
        input_hint = T("%1 (%2 - %3)", picker:getValue(), Speed.minimum, Speed.maximum),
        input_type = "number",
        buttons = {{
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(dialog) end,
            },
            {
                text = _("OK"),
                is_enter_default = true,
                callback = function()
                    local value = tonumber(dialog:getInputText())
                    if not Speed.isValid(value) then
                        show_invalid_speed()
                        return
                    end
                    picker.value = value
                    picker:update()
                    UIManager:close(dialog)
                end,
            },
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function SpeedSpinWidget:update(...)
    SpinWidget.update(self, ...)
    -- SpinWidget recreates the number button whenever its value changes.
    self.value_widget.text_value.callback = function() self:openNumericInput() end
end

local function eink_warning(value)
    return T(_("E-ink screens may blur at %1 WPM. Test this speed before saving it, or try 200 WPM or lower."), value)
end

function Speed.warnOnStart(plugin)
    if Device:hasEinkScreen() and plugin.rsvp_speed >= Speed.eink_preset_maximum then
        UIManager:show(Notification:new{
            text = T(_("E-ink: %1 WPM may blur; try 200 or lower."), plugin.rsvp_speed),
            timeout = 5,
            toast = true,
        })
    end
end

function Speed.closePreview(plugin)
    if plugin.speed_preview then
        UIManager:close(plugin.speed_preview)
    end
end

local function needs_preview(value)
    return Device:hasEinkScreen() and value >= Speed.eink_preset_maximum
end

function Speed.select(plugin, value, on_applied, on_retry)
    if not Speed.isValid(value) then
        show_invalid_speed()
        return
    end

    local function apply()
        plugin.rsvp_speed = value
        plugin:saveSettings()
        -- A pending word should use the new interval. A pause or page-render
        -- delay has no word timer and must retain its existing state.
        if plugin.rsvp_enabled and plugin.rsvp_timer then
            UIManager:unschedule(plugin.rsvp_timer)
            plugin.rsvp_timer = function()
                plugin.rsvp_timer = nil
                plugin:rsvpTick()
            end
            UIManager:scheduleIn(60 / value, plugin.rsvp_timer)
        end
        if on_applied then on_applied() end
        UIManager:show(InfoMessage:new{
            text = T(_("RSVP speed set to %1 WPM"), value),
            timeout = 1,
        })
    end

    if needs_preview(value) then
        UIManager:show(ConfirmBox:new{
            text = eink_warning(value),
            ok_text = _("Test speed"),
            ok_callback = function()
                SpeedPreview.show(plugin, value, apply, on_retry)
            end,
            cancel_callback = on_retry,
        })
    else
        apply()
    end
end

local function open_speed_picker(plugin, touchmenu, value)
    local eink = Device:hasEinkScreen()
    local info = _("Tap the number to enter any whole-number speed from 1 to 1000 WPM.")
    if eink then
        info = info .. "\n\n" .. _("On e-ink, test speeds of 250 WPM or higher before saving. Try 200 WPM or lower if the sample looks blurry.")
    end
    UIManager:show(SpeedSpinWidget:new{
        title_text = _("RSVP Reading Speed"),
        info_text = info,
        width = math.floor(Device.screen:getWidth() * 0.6),
        value = value,
        value_min = Speed.minimum,
        value_max = Speed.maximum,
        value_step = 1,
        value_hold_step = 25,
        default_value = Speed.default,
        ok_always_enabled = eink,
        unit = "WPM",
        extra_text = _("Enter speed…"),
        extra_callback = function(spin)
            -- Keep the spinner behind its numeric-entry dialog.
            spin.keep_shown_on_apply = true
            spin:openNumericInput()
        end,
        callback = function(spin)
            spin.keep_shown_on_apply = false
            local chosen = spin.value
            Speed.select(plugin, chosen, function()
                if touchmenu then touchmenu:updateItems() end
            end, function()
                open_speed_picker(plugin, touchmenu, chosen)
            end)
        end,
    })
end

function Speed.menuItems(plugin)
    local items = {{
        text_func = function()
            return T(_("Set speed: %1 WPM…"), plugin.rsvp_speed)
        end,
        keep_menu_open = true,
        separator = true,
        callback = function(touchmenu)
            open_speed_picker(plugin, touchmenu, plugin.rsvp_speed)
        end,
    }}
    local presets = {
        { 100, _("100 WPM (Very slow)") },
        { 150, _("150 WPM (Slow)") },
        { 200, _("200 WPM (Normal)") },
        { 250, _("250 WPM (Fast)") },
        { 300, _("300 WPM (Very fast)") },
        { 400, _("400 WPM (Extreme)") },
        { 500, _("500 WPM (Ultra fast)") },
    }
    local eink = Device:hasEinkScreen()
    for _, preset in ipairs(presets) do
        local value = preset[1]
        if not eink or value <= Speed.eink_preset_maximum then
            local test_speed = needs_preview(value)
            items[#items + 1] = {
                text = preset[2],
                keep_menu_open = test_speed,
                callback = function(touchmenu)
                    Speed.select(plugin, value, function()
                        if test_speed and touchmenu then touchmenu:updateItems() end
                    end, function()
                        open_speed_picker(plugin, touchmenu, value)
                    end)
                end,
            }
        end
    end
    return items
end

return Speed
