-- tests/unit/cdm_bar_renderer_mirror_ticker_test.lua
-- Run: lua tests/unit/cdm_bar_renderer_mirror_ticker_test.lua

local SECRET = newproxy and newproxy(false) or setmetatable({}, {})

local SCALAR = {}
Enum = { SecretCapability = { Scalar = 2 }, StatusBarInterpolation = { ExponentialEaseOut = 1 } }
local denied = false
function hasallsecretcaps(value, cap)
    if denied then error("secret value probe unavailable") end
    return value == SCALAR and cap == Enum.SecretCapability.Scalar
end

local hiddenState, probedState = {}, false
function issecretvalue(value)
    if value == hiddenState then probedState = true; return true end
    return value == SECRET or value == SCALAR
end

local now = 1000
function GetTime() return now end
function InCombatLockdown() return true end
function UnitClass() return "Rogue", "ROGUE" end
RAID_CLASS_COLORS = {}
C_Timer = { After = function() end }

local createdFrames = {}

function CreateFrame()
    local frame = { shown = true }
    createdFrames[#createdFrames + 1] = frame
    function frame:SetScript(script, fn)
        if script == "OnUpdate" then self.onUpdate = fn end
    end
    function frame:Show() self.shown = true end
    function frame:Hide() self.shown = false end
    function frame:IsShown() return self.shown end
    function frame:CreateAnimationGroup()
        local group = {}
        self.group = group
        function group:CreateAnimation() return { SetDuration = function() end } end
        function group:SetLooping() end
        function group:SetScript(script, callback) self[script] = callback end
        function group:IsPlaying() return false end
        function group:Play() end
        function group:Stop() end
        return group
    end
    return frame
end

local ns = {
    Helpers = {
        GetGeneralFont = function() return "Fonts\\FRIZQT__.TTF" end,
        GetGeneralFontOutline = function() return "" end,
        CanAccessFrame = function(frame)
            return frame and (not frame.CanBeAccessedInContext or frame:CanBeAccessedInContext())
        end,
        IsSecretValue = function(value) return value == SECRET end,
        IsEditModeActive = function() return false end,
        IsLayoutModeActive = function() return false end,
        SafeToNumber = function(value) return value end,
        SafeValue = function(value, fallback)
            if value == nil then return fallback end
            return value
        end,
    },
    Addon = {
        db = { profile = { hudLayering = { buffBar = 5 } } },
        PixelRound = function(_, value) return value end,
        GetHUDFrameLevel = function(_, value) return 200 + (value or 0) end,
    },
    LSM = { Fetch = function() return nil end },
    SafeCallMethodIfPresent = function() end,
    CDMSpellData = { GetSpellOverride = function() return nil end },
}

dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers)
assert(loadfile("QUI_CDM/cdm/cdm_bar_renderer.lua"))("QUI", ns)

local bars = assert(ns.CDMBars, "CDMBars table was not exported")
local mirrorFrame = assert(createdFrames[2], "paired mirror ticker frame was not created")
assert(type(mirrorFrame.onUpdate) == "function", "mirror ticker has no OnUpdate script")

local pool = bars:GetActiveBars()
local barState = { key = "trackedBar", bars = pool }
local function resetPool()
    for i = #pool, 1, -1 do pool[i] = nil end
end

local BROADSIDE_ICON = 135988
local BROADSIDE_NAME = "Broadside"

local function newBlzChild(cooldownID, active)
    local child = {
        cooldownID = cooldownID,
        Icon = { Icon = { GetTexture = function() return BROADSIDE_ICON end } },
        Bar = {
            GetValue = function() return 12 end,
            GetMinMaxValues = function() return 0, 30 end,
            Duration = { GetText = function() return "12" end },
            Name = { GetText = function() return BROADSIDE_NAME end },
        },
    }
    child.active = active
    child.IsActive = function(self) return self.active end
    return child
end

local function newQUIBar(cooldownID, blzChild)
    local written = {}
    local bar = {
        _isOwnedBar = true,
        _barState = barState,
        _barIndex = 1,
        _spellID = 315508,
        _spellEntry = { id = 315508, spellID = 315508, viewerType = "trackedBar" },
        _blzCooldownID = cooldownID,
        _blzChild = blzChild,
        written = written,
        StatusBar = {
            SetMinMaxValues = function(_, minValue, maxValue)
                assert(minValue ~= SECRET and maxValue ~= SECRET, "restricted range reached SetMinMaxValues")
                written.minValue, written.maxValue = minValue, maxValue
            end,
            SetValue = function(_, value, interpolation)
                assert(value ~= SECRET, "secret value rejected by SetValue")
                written.value, written.interpolation = value, interpolation
            end,
        },
        NameText = { SetText = function(_, text) written.name = text end },
        DurationText = { SetText = function(_, text) written.duration = text end },
        IconTexture = { SetTexture = function(_, texture) written.icon = texture end },
        PermanentFill = { SetAlpha = function() end },
        IsShown = function() return false end,
        Show = function() end,
        Hide = function() end,
    }
    return bar
end

local function tick()
    mirrorFrame.onUpdate(mirrorFrame, 0.02)
end

local function setUpvalue(fn, target, value)
    for index = 1, math.huge do
        local name = debug.getupvalue(fn, index)
        if not name then return false end
        if name == target then
            debug.setupvalue(fn, index, value)
            return true
        end
    end
end

local function newViewer(...)
    local frames = { ... }
    return {
        itemFramePool = {
            EnumerateActive = function()
                local i = 0
                return function()
                    i = i + 1
                    return frames[i]
                end
            end,
        },
    }
end

---------------------------------------------------------------------------
resetPool()
local blz = newBlzChild(7001, false)
local bar = newQUIBar(7001, blz)
bar._active = false
pool[1] = bar
mirrorFrame:Show()
tick()

assert(bar.written.name == BROADSIDE_NAME,
    "mirror must forward the live Blizzard name even when the QUI bar is inactive and hidden")
assert(bar.written.icon == BROADSIDE_ICON,
    "mirror must forward the live Blizzard icon even when the QUI bar is inactive and hidden")
assert(bar.written.duration == "12", "mirror must forward the live duration text")
assert(bar.written.value == 12 and bar.written.maxValue == 30,
    "mirror must forward the live fill")
assert(mirrorFrame.shown == true, "ticker must stay armed while a paired bar exists")

---------------------------------------------------------------------------
_G.BuffBarCooldownViewer = newViewer()
bar._blzChild = nil
bar.written.name = nil
tick()

assert(mirrorFrame.shown == true,
    "a transient pairing miss must not disarm the ticker -- it would never re-arm in combat")
assert(bar.written.name == nil, "a missed pairing must not mirror anything")

---------------------------------------------------------------------------
now = now + 1
bar._blzChildMissAt = nil
_G.BuffBarCooldownViewer = newViewer(newBlzChild(9999, true), blz)
tick()

assert(bar.written.name == BROADSIDE_NAME,
    "re-pairing must scan the item pool and match on cooldownID")

---------------------------------------------------------------------------
local canAccess = false
local restricted = setmetatable({
    CanBeAccessedInContext = function() return canAccess end,
}, {
    __index = function(_, key)
        assert(canAccess, "mirror read a denied native buff bar field: " .. key)
        return blz[key]
    end,
})
bar._blzChild = restricted
bar.written.value = 9
_G.BuffBarCooldownViewer = newViewer()
tick()
assert(bar.written.value == 9 and mirrorFrame.shown,
    "a denied cached pairing must preserve the last visual and let the ticker retry")
bar._active = true
bar._hideDurationText = true
bar.IsShown = function() return true end
createdFrames[1].group.OnLoop()
assert(bar.written.value == 9, "the generic timer must leave the last native fill intact while access is denied")

now = now + 1
_G.BuffBarCooldownViewer = newViewer(restricted)
createdFrames[1].group.OnLoop()
createdFrames[1].group.OnLoop()
assert(bar.written.value == 9, "a denied pool item must preserve the native fill through the retry window")
bar._active = false
bar._hideDurationText = nil

now = now + 1
_G.BuffBarCooldownViewer = newViewer(restricted, blz)
tick()
assert(bar._blzChild == blz and bar.written.value == 12,
    "pool lookup must skip denied items and recover with an accessible match")

now = now + 1
bar._blzChild = restricted
bar.written.value = 9
canAccess = true
tick()
assert(bar.written.value == 12, "mirroring must resume when access to the cached item returns")

bar._blzChild = nil
bar._blzChildMissAt = nil
bar._active = true
bar._hideDurationText = true
bar.written.value = 9
_G.BuffBarCooldownViewer = newViewer()
createdFrames[1].group.OnLoop()
assert(bar.written.value == 1, "a genuinely absent pair must let the generic timer render the fallback")
bar._active = false
bar._hideDurationText = nil

---------------------------------------------------------------------------
now = now + 1
bar._blzChild = nil
bar._blzChildMissAt = nil
bar.written.name = nil
_G.BuffBarCooldownViewer = { GetChildren = function() error("GetChildren must never be called") end }
tick()

assert(bar.written.name == nil, "a viewer without an item pool must yield no pairing")
assert(mirrorFrame.shown == true, "a missing item pool must not disarm the ticker")

---------------------------------------------------------------------------
resetPool()
mirrorFrame:Show()
tick()
assert(mirrorFrame.shown == false, "ticker must disarm once no owned bar carries a pairing")

---------------------------------------------------------------------------
resetPool()
local temporarilyUnpairedBar = newQUIBar(7002, nil)
temporarilyUnpairedBar._active = true
pool[1] = temporarilyUnpairedBar
_G.BuffBarCooldownViewer = newViewer()
ns.CDMResolvers = {
    BuildCooldownStateContext = function() return {} end,
    ResolveCooldownState = function()
        error("a paired bar must not fall back to the base-spell resolver")
    end,
}
bars:UpdateOwnedBarAura(temporarilyUnpairedBar)
assert(temporarilyUnpairedBar._active == true,
    "a transient pairing miss must preserve the last native active state")

---------------------------------------------------------------------------
resetPool()
local inactiveBlz = newBlzChild(7003, false)
local inactiveBar = newQUIBar(7003, inactiveBlz)
pool[1] = inactiveBar
mirrorFrame:Hide()
bars:UpdateOwnedBarAura(inactiveBar)

assert(inactiveBar._active == false, "an inactive Blizzard child must leave the bar inactive")
assert(mirrorFrame.shown == true,
    "pairing a bar must arm the ticker regardless of active state -- arming only when active leaves it dark")

local layoutContainer, layoutSettings = {}, {}
barState.container, barState.settings = layoutContainer, layoutSettings
assert(setUpvalue(mirrorFrame.onUpdate, "poolsByKey", {
    trackedBar = barState,
}))
local layoutCalls = 0
bars.LayoutBars = function(_, container, settings)
    assert(container == layoutContainer and settings == layoutSettings)
    layoutCalls = layoutCalls + 1
end
inactiveBlz.active = true
tick()
assert(inactiveBar._active == true,
    "the mirror ticker must recover a paired bar when Blizzard marks it active without another aura refresh")
assert(layoutCalls == 1,
    "the mirror ticker must re-layout once when a paired bar's active state changes")

local native = inactiveBlz.Bar
local written = inactiveBar.written
native.Duration.GetText = function() return "8" end
for _, values in ipairs({ {0, SECRET, 8}, {SECRET, 30, 8}, {0, 30, SECRET} }) do
    native.GetMinMaxValues = function() return values[1], values[2] end
    native.GetValue = function() return values[3] end
    tick()
    assert(written.value == 1 and written.maxValue == 1 and written.duration == "8")
end
inactiveBlz.active = false
tick()
assert(written.value == 0, "inactive restricted fill must clear")
native.GetMinMaxValues = function() return 0, SCALAR end
native.GetValue = function() return SCALAR end
inactiveBlz.active = true
tick()
assert(written.maxValue == SCALAR and written.value == SCALAR and written.interpolation == 0)
tick()
assert(written.interpolation == 1, "readable fill must resume easing")

denied = true
tick()
assert(written.value == SCALAR and written.maxValue == SCALAR, "a denied probe must preserve compatible fills")
native.GetValue = function() return SECRET end
tick()
assert(written.value == 1 and written.maxValue == 1, "a rejected fill must clear stale proportions")
inactiveBlz.IsActive = nil
inactiveBlz.IsShown = function() return hiddenState end
tick()
assert(probedState and inactiveBar._active == true, "an unknown shown state must keep the paired bar visible")
inactiveBlz.IsShown = function() return false end
tick()
assert(inactiveBar._active == false, "readable hidden state must clear the paired bar")

print("OK: cdm_bar_renderer_mirror_ticker_test")
