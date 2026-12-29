local function noop() end
local methods = {}
for _, key in ipairs({ "SetSize", "SetWidth", "SetHeight", "SetTexture", "SetVertexColor", "EnableMouse",
    "SetOrientation", "SetRotatesTexture", "SetStatusBarTexture", "SetTexCoord", "SetFrameLevel",
    "SetAttribute", "UpdateAction", "Update", "RegisterEvent" }) do methods[key] = noop end
local function widget(parent)
    return setmetatable({ parent = parent, shown = true, alpha = 1, points = {}, scripts = {} }, { __index = methods })
end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:IsShown() return self.shown end
function methods:SetAlpha(alpha) self.alpha = alpha end
function methods:GetAlpha() return self.alpha end
function methods:ClearAllPoints() self.points = {} end
function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
function methods:SetAllPoints() end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:GetHeight() return self.height end
function methods:GetScript(event) return self.scripts[event] end
function methods:CreateFontString() return widget(self) end
function methods:SetFont(path, size) self.font, self.fontSize = path, size end
function methods:SetText(text) self.text = text end
function methods:SetTextColor() end
function methods:GetParent() return self.parent end
function methods:GetFrameLevel() return 2 end
function methods:SetScript(event, callback) self.scripts[event] = callback end
function methods:GetNormalTexture() return nil end
function methods:GetStatusBarTexture() return self.fill end

local timers, data = {}, setmetatable({}, { __mode = "k" })
local state = { vehicle = false, health = false, mana = false, combat = false }
local env = setmetatable({ floor = math.floor, STANDARD_TEXT_FONT = "font" }, { __index = _G })
env._G = env
env.CreateFrame = function(_, _, parent)
    local frame = widget(parent)
    return frame
end
env.C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
env.InCombatLockdown = function() return state.combat end
env.UnitVehicleSkin = function() return "vehicle" end
env.UnitFrameHealthBar_Update, env.UnitFrameManaBar_Update = noop, noop
env.GetActionInfo = function() return "spell", 1 end
env.C_ActionBar = {
    HasVehicleActionBar = function() return state.vehicle end,
    ShouldOverrideBarShowHealthBar = function() return state.health end,
    ShouldOverrideBarShowManaBar = function() return state.mana end,
    GetVehicleBarIndex = function() return 12 end,
    GetOverrideBarIndex = function() return 13 end,
    GetOverrideBarSkin = function() return "override" end,
}
env.hooksecurefunc = function(target, method, callback)
    local original = assert(target[method])
    target[method] = function(...) original(...); callback(...) end
end
local function load(path, ns)
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    chunk("QUI", ns)
end
load("tests/clients/forever/framexml/Interface/AddOns/Blizzard_OverrideActionBar/OverrideActionBar.lua")
local bar = widget()
for key, value in pairs(env.OverrideActionBarMixin) do bar[key] = value end
bar.SetSkin, bar.UpdateXpBar, bar.UpdateMicroButtons = noop, noop, noop
bar.pitchFrame, bar.leaveFrame = widget(bar), widget(bar)
bar.healthBar, bar.powerBar = widget(bar), widget(bar)
for _, key in ipairs({"Divider1", "PitchOverlay", "PitchBG", "PitchButtonBG", "PitchMarker", "PitchUpButton", "PitchDownButton"}) do
    bar.pitchFrame[key] = widget(bar.pitchFrame)
end
bar.pitchFrame.PitchOverlay.height = 94
local aimUp, aimDown = function() end, function() end
bar.pitchFrame.PitchUpButton:SetScript("OnMouseDown", aimUp)
bar.pitchFrame.PitchDownButton:SetScript("OnMouseUp", aimDown)
bar.Divider2 = widget(bar)
bar.xpBar = widget(bar)
bar.xpBar.XpMid = widget(bar.xpBar)
function bar.xpBar.XpMid:GetWidth() return 500 end
for index = 1, 19 do bar.xpBar["XpDiv" .. index] = widget(bar.xpBar) end
for index = 1, 6 do
    local button = widget(bar)
    button.icon = widget(button)
    bar["SpellButton" .. index] = button
end
bar.LeaveButton = widget(bar)
bar.healthBar.fill, bar.powerBar.fill = widget(bar.healthBar), widget(bar.powerBar)
env.OverrideActionBar = bar
env.OverrideActionBarHealthBar, env.OverrideActionBarPowerBar = bar.healthBar, bar.powerBar
local core = { GetPixelSize = function() return 1 end, db = { profile = { general = { skinOverrideActionBar = true } } } }
local ns = {
    Addon = core,
    WhenLoggedIn = function(callback) callback() end,
    Helpers = { ApplyBarStyle = function(bar, path) bar:SetStatusBarTexture(path) end, ApplyIconStyle = function() end, SetFrameBackdropColor = noop, SetFrameBackdropBorderColor = noop },
    SkinBase = {
        SkinFontString = function(fs, opts) fs:SetFont("QUI", opts.size, opts.outline) end,
        GetWindowColors = function() return 1, 1, 1, 1, 0, 0, 0, 1 end,
        GetSkinColors = function() return 1, 1, 1, 1, 0, 0, 0, 1 end,
        GetFrameData = function(frame, key) return data[frame] and data[frame][key] end,
        SetFrameData = function(frame, key, value) data[frame] = data[frame] or {}; data[frame][key] = value end,
        SkinButton = function(button) button.roundedButton = true end,
        ApplyPixelBackdrop = noop,
        ApplyChromeBackdrop = function(frame, opts) frame.chromeRadius = opts.radius; frame.borderPixels = opts.borderPixels end,
        CropIcon = dofile("tests/helpers/character_chrome_harness.lua").Build().SkinBase.CropIcon,
        RoundIconTexture = function(owner, texture) owner.roundedIcon = texture end,
        RoundBarTexture = function(owner, texture) owner.roundedFill = texture end,
        SetExpandedPixelPoints = noop, MarkStyled = noop, MarkSkinned = noop,
    },
}
dofile("tests/helpers/skin_bar_fill.lua")(ns)
local function flush()
    while #timers > 0 do local batch = timers; timers = {}; for _, callback in ipairs(batch) do callback() end end
end
local queue = dofile("tools/_combat_queue.lua")(ns, { env = env, createFrame = false })
load(arg[1] or "modules/skinning/frames/overrideactionbar.lua", ns)
for _, vehicle in ipairs({ false, true }) do
    state.vehicle = vehicle
    for _, health in ipairs({ false, true }) do
        state.health = health
        for _, mana in ipairs({ false, true }) do
            state.mana = mana
            for _, pitch in ipairs({ false, true }) do
                bar.HasPitch = pitch
                bar:UpdateSkin()
                flush()
                assert(bar.healthBar:IsShown() == (vehicle or health), "skin must preserve native health visibility")
                assert(bar.powerBar:IsShown() == (vehicle or mana), "skin must preserve native power visibility")
                assert(bar.pitchFrame:IsShown() == pitch, "native pitch availability must be preserved")
                assert(bar.pitchFrame:GetAlpha() == 1, "native aiming buttons must remain visible")
                assert(bar.pitchFrame.points[1][2] == bar, "pitch controls must be anchored to the compact bar")
            end
        end
    end
end
assert(bar.pitchFrame.points[1][1] == "BOTTOMRIGHT" and bar.pitchFrame.points[1][3] == "BOTTOMLEFT",
    "native pitch controls must stay above the bottom edge instead of being centered below the window")
assert(bar.pitchFrame.PitchUpButton.roundedButton and bar.pitchFrame.PitchDownButton.roundedButton,
    "both native aiming buttons must receive shared rounded chrome")
assert(bar.pitchFrame.PitchUpButton:GetScript("OnMouseDown") == aimUp and bar.pitchFrame.PitchDownButton:GetScript("OnMouseUp") == aimDown,
    "native held aiming handlers must remain owned by FrameXML")
assert(data[bar.pitchFrame.PitchUpButton].quiPitchGlyph.text == "▲" and data[bar.pitchFrame.PitchDownButton].quiPitchGlyph.text == "▼",
    "direction glyphs must remain distinguishable after stripping native button art")
assert(data[bar.pitchFrame].quiPitchTrack.height == 80 and data[bar.pitchFrame].quiPitchTrack.borderPixels == 1,
    "pitch-position marker must have a visible contained track")
bar:SetPitchValue(0)
assert(bar.pitchFrame.PitchMarker.points[#bar.pitchFrame.PitchMarker.points][5] == 14)
bar:SetPitchValue(1)
assert(bar.pitchFrame.PitchMarker.points[#bar.pitchFrame.PitchMarker.points][5] == 73,
    "native pitch mapping must retain its full 59-pixel travel range")
assert(bar.pitchFrame.PitchMarker:GetAlpha() == 1, "native pitch-position indicator must remain visible")
assert(bar.healthBar.width >= 28 and bar.powerBar.width >= 28,
    "native percentage captions need enough width inside resource meters")
assert(data[bar].backdrop.chromeRadius == 8 and data[bar].backdrop.borderPixels == 1,
    "override shell must use rounded chrome with a one-pixel border")
for index = 1, 6 do
    local button = bar["SpellButton" .. index]
    assert(data[button].backdrop.chromeRadius == 4 and button.roundedIcon == button.icon,
        "all six native action icons and borders must share rounded styling")
end
assert(data[bar.LeaveButton].backdrop.chromeRadius == 4, "native exit control must share rounded button chrome")
for _, resource in ipairs({bar.healthBar, bar.powerBar}) do
    assert(data[resource].backdrop.chromeRadius == 6 and resource.roundedFill == resource.fill,
        "both native resource bars must use rounded shells and owner-clipped fills")
end
state.combat, state.vehicle, state.health, state.mana = true, false, false, false
bar:UpdateSkin()
flush()
assert(not bar.healthBar:IsShown() and not bar.powerBar:IsShown(), "combat updates must preserve native visibility")
assert(ns.CombatQueue.IsPending("OverrideActionBarSkin"), "combat updates must queue the protected layout")
state.combat = false
queue.CombatEnd()
assert(ns.CombatQueue.IsPending("OverrideActionBarSkin"), "the skin waits for a frame after combat")
queue.FlushDeferred()
assert(not ns.CombatQueue.IsPending("OverrideActionBarSkin") and #timers > 0, "combat recovery must restyle the bar")
flush()
assert(not bar.healthBar:IsShown() and not bar.powerBar:IsShown(), "combat recovery must preserve native visibility")
print("OK: overrideactionbar_native_visibility_test")
