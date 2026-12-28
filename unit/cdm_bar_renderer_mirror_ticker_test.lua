-- tests/unit/cdm_bar_renderer_mirror_ticker_test.lua
-- Run: lua tests/unit/cdm_bar_renderer_mirror_ticker_test.lua

-- Load through the instrumented loader: a mirrored secret that reaches a
-- comparison or a truth test throws here as it does in the client.
local sentinel = dofile("tests/helpers/secret_sentinel.lua")
sentinel.InstallSecretStub()
local SECRET = sentinel.MakeSecretSentinel()
local SCALAR = sentinel.MakeSecretSentinel()
Enum = { SecretCapability = { Scalar = 2 }, StatusBarInterpolation = { ExponentialEaseOut = 1 } }
local denied = false
function hasallsecretcaps(value, cap)
    if denied then error("secret value probe unavailable") end
    return rawequal(value, SCALAR) and cap == Enum.SecretCapability.Scalar
end

local hiddenState, probedState = {}, false
function issecretvalue(value)
    if rawequal(value, hiddenState) then probedState = true; return true end
    return rawequal(value, SECRET) or rawequal(value, SCALAR)
end

local now = 1000
function GetTime() return now end
function InCombatLockdown() return true end
function UnitClass() return "Rogue", "ROGUE" end
RAID_CLASS_COLORS = {}
C_Timer = { After = function() end }
function hooksecurefunc(target, method, fn)
    local original = target[method]
    target[method] = function(...)
        original(...)
        fn(...)
    end
end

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
        IsSecretValue = issecretvalue,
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
assert(sentinel.LoadInstrumented("QUI_CDM/cdm/cdm_bar_renderer.lua"))("QUI", ns)

local bars = assert(ns.CDMBars, "CDMBars table was not exported")
local mirrorFrame = assert(createdFrames[2], "paired mirror ticker frame was not created")
assert(type(mirrorFrame.onUpdate) == "function", "mirror ticker has no OnUpdate script")

local pool = bars:GetActiveBars()
local layoutContainer, layoutSettings = {}, {}
local barState = { key = "trackedBar", bars = pool, container = layoutContainer, settings = layoutSettings }
local layoutCalls = 0
bars.LayoutBars = function(_, container, settings)
    assert(container == layoutContainer and settings == layoutSettings)
    layoutCalls = layoutCalls + 1
end

local BROADSIDE_ICON = 135988
local BROADSIDE_NAME = "Broadside"

-- A live Blizzard child. `live` holds what its regions report; `hookable`
-- gives it the methods the renderer wakes on.
local function newBlzChild(cooldownID, active, hookable)
    local live = { icon = BROADSIDE_ICON, name = BROADSIDE_NAME, value = 12, min = 0, max = 30, duration = "12" }
    local child = {
        live = live,
        cooldownID = cooldownID,
        Icon = { Icon = { GetTexture = function() return live.icon end } },
        Bar = {
            GetValue = function() return live.value end,
            GetMinMaxValues = function() return live.min, live.max end,
            Duration = { GetText = function() return live.duration end },
            Name = { GetText = function() return live.name end },
        },
    }
    child.active = active
    child.IsActive = function(self) return self.active end
    if hookable then
        for _, method in ipairs({ "OnActiveStateChanged", "SetCooldownID", "RefreshData",
            "RefreshName", "RefreshSpellTexture" }) do
            child[method] = function() end
        end
        child.scripts = {}
        function child:HookScript(script, fn) self.scripts[script] = fn end
    end
    return child
end

-- `written` is the last value each sink received, `writes` how often.
local function newQUIBar(cooldownID, blzChild)
    local written, writes = {}, { value = 0 }
    local function sink(key)
        writes[key] = 0
        return function(_, value)
            written[key] = value
            writes[key] = writes[key] + 1
        end
    end
    local bar = {
        _isOwnedBar = true,
        _barState = barState,
        _barIndex = 1,
        _spellID = 315508,
        _spellEntry = { id = 315508, spellID = 315508, viewerType = "trackedBar" },
        _blzCooldownID = cooldownID,
        _blzChild = blzChild,
        _active = false,
        written = written,
        writes = writes,
        StatusBar = {
            SetMinMaxValues = function(_, minValue, maxValue)
                assert(not rawequal(minValue, SECRET) and not rawequal(maxValue, SECRET), "restricted range reached SetMinMaxValues")
                written.minValue, written.maxValue = minValue, maxValue
                writes.minMax = (writes.minMax or 0) + 1
            end,
            SetValue = function(_, value, interpolation)
                assert(not rawequal(value, SECRET), "secret value rejected by SetValue")
                written.value, written.interpolation = value, interpolation
                writes.value = writes.value + 1
            end,
        },
        NameText = { SetText = sink("name") },
        DurationText = { SetText = sink("duration"), SetAlpha = function() end },
        IconTexture = { SetTexture = sink("icon") },
        PermanentFill = { SetAlpha = function() end },
        IsShown = function() return false end,
        Show = function() end,
        Hide = function() end,
    }
    return bar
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

-- OnUpdate only runs while the frame is shown.
local function tick(elapsed)
    if not mirrorFrame.shown then return false end
    now = now + elapsed
    mirrorFrame.onUpdate(mirrorFrame, elapsed)
    return true
end
local ACTIVE_TICK, RETRY_TICK = 0.04, 0.3

-- Bars enter the mirror through the aura update, as in production.
local function pair(bar)
    bar._barIndex = #pool + 1
    pool[#pool + 1] = bar
    bars:UpdateOwnedBarAura(bar)
end
local function unpair(bar)
    bar._blzCooldownID = nil
    for i = #pool, 1, -1 do if pool[i] == bar then table.remove(pool, i) end end
    bars:UpdateOwnedBarAura(bar)
end

assert(mirrorFrame.shown == false, "the ticker must be parked until a bar is paired")

---------------------------------------------------------------------------
-- An inactive bar follows the live identity but draws no fill or countdown.
---------------------------------------------------------------------------
local blz = newBlzChild(7001, false)
local bar = newQUIBar(7001, blz)
_G.BuffBarCooldownViewer = newViewer(blz)
pair(bar)

assert(bar._active == false, "an inactive Blizzard child must leave the bar inactive")
assert(bar.written.name == BROADSIDE_NAME,
    "mirror must forward the live Blizzard name even when the QUI bar is inactive and hidden")
assert(bar.written.icon == BROADSIDE_ICON,
    "mirror must forward the live Blizzard icon even when the QUI bar is inactive and hidden")
assert(bar.writes.value == 0 and bar.writes.duration == 0,
    "an inactive bar must not draw a fill or a countdown")
assert(mirrorFrame.shown == true,
    "a paired bar whose child cannot be hooked must be polled regardless of active state")

---------------------------------------------------------------------------
-- Without another aura refresh, the poll picks up a child turning active.
---------------------------------------------------------------------------
layoutCalls = 0
blz.active = true
tick(RETRY_TICK)
assert(bar._active == true,
    "the mirror ticker must recover a paired bar when Blizzard marks it active without another aura refresh")
assert(layoutCalls == 1,
    "the mirror ticker must re-layout once when a paired bar's active state changes")
assert(bar.written.duration == "12", "mirror must forward the live duration text")
assert(bar.written.value == 12 and bar.written.minValue == 0 and bar.written.maxValue == 30,
    "mirror must forward the live fill")

---------------------------------------------------------------------------
-- Active bars mirror at frame rate: fill every tick, readable text and
-- range only when they change.
---------------------------------------------------------------------------
local fills, texts, ranges = bar.writes.value, bar.writes.duration, bar.writes.minMax
blz.live.value = 11
tick(ACTIVE_TICK)
assert(bar.written.value == 11 and bar.writes.value == fills + 1, "an active fill must follow every tick")
assert(bar.writes.duration == texts and bar.writes.minMax == ranges, "unchanged readable values must not be rewritten")
blz.live.duration, blz.live.max = "11", 40
tick(ACTIVE_TICK)
assert(bar.written.duration == "11" and bar.written.maxValue == 40, "changed readable values must be forwarded")

---------------------------------------------------------------------------
-- Secrets pass straight to the sinks on every tick. The instrumented load
-- makes any comparison or truth test on them throw.
---------------------------------------------------------------------------
local live = blz.live
local readable = { value = live.value, min = live.min, max = live.max, duration = live.duration,
    name = live.name, icon = live.icon }
for key in pairs(readable) do live[key] = SECRET end
live.value, live.min, live.max = SCALAR, SCALAR, SCALAR
for _ = 1, 2 do
    texts, ranges = bar.writes.duration, bar.writes.minMax
    tick(ACTIVE_TICK)
    assert(rawequal(bar.written.value, SCALAR) and rawequal(bar.written.minValue, SCALAR)
        and rawequal(bar.written.maxValue, SCALAR) and rawequal(bar.written.duration, SECRET),
        "secret fill, range and countdown must reach the sinks untouched")
    assert(bar.writes.duration == texts + 1 and bar.writes.minMax == ranges + 1,
        "a secret cannot be diff-gated, so it must be written every tick")
end
assert(rawequal(bar.written.name, SECRET) and rawequal(bar.written.icon, SECRET),
    "secret name and icon must reach the sinks untouched")
for key, value in pairs(readable) do live[key] = value end
tick(ACTIVE_TICK)
assert(bar.written.duration == "11" and bar.written.maxValue == 40 and bar.written.minValue == 0
    and bar.written.name == BROADSIDE_NAME and bar.written.icon == BROADSIDE_ICON,
    "the value shown before a secret must be written again once it is readable")

blz.active = SECRET
tick(ACTIVE_TICK)
assert(bar._active == true, "an unreadable active state must keep the bar")
blz.active = true

---------------------------------------------------------------------------
-- A lost pairing keeps polling, mirrors nothing, and re-pairs by cooldownID.
---------------------------------------------------------------------------
_G.BuffBarCooldownViewer = newViewer()
blz.cooldownID = 8888
blz.live.name = "Another Spell"
fills = bar.writes.value
tick(ACTIVE_TICK)
assert(mirrorFrame.shown == true,
    "a transient pairing miss must not disarm the ticker -- it would never re-arm in combat")
assert(bar._active == true, "a transient pairing miss must preserve the last native active state")
assert(bar.written.name == BROADSIDE_NAME and bar.writes.value == fills,
    "a missed pairing must not mirror anything")

local successor = newBlzChild(7001, true)
successor.live.name = "Grand Melee"
_G.BuffBarCooldownViewer = newViewer(blz, successor)
tick(ACTIVE_TICK)
tick(RETRY_TICK)
assert(bar.written.name == "Grand Melee" and bar.writes.value > fills,
    "re-pairing must scan the item pool and match on cooldownID")
blz = successor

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
tick(RETRY_TICK)
assert(bar.written.value == 9 and mirrorFrame.shown,
    "a denied cached pairing must preserve the last visual and let the ticker retry")
bar._active = true
bar._hideDurationText = true
bar.IsShown = function() return true end
createdFrames[1].group.OnLoop()
assert(bar.written.value == 9, "the generic timer must leave the last native fill intact while access is denied")

now = now + 1
_G.BuffBarCooldownViewer = newViewer(restricted)
for _ = 1, 10 do
    assert(tick(RETRY_TICK), "restricted children must remain eligible for recovery")
    createdFrames[1].group.OnLoop()
end
assert(bar.written.value == 9 and bar._active, "a denied pool item must preserve the native fill through the retry window")
bar._hideDurationText = nil

now = now + 1
_G.BuffBarCooldownViewer = newViewer(restricted, blz)
tick(RETRY_TICK)
assert(bar._blzChild == blz and bar.written.value == 12,
    "pool lookup must skip denied items and recover with an accessible match")

now = now + 1
bar._blzChild = restricted
bar.written.value = 9
canAccess = true
tick(RETRY_TICK)
assert(bar.written.value == 12, "mirroring must resume when access to the cached item returns")

bar._blzChild = nil
bar._blzChildMissAt = nil
bar._active = true
bar._hideDurationText = true
bar.written.value = 9
_G.BuffBarCooldownViewer = newViewer()
createdFrames[1].group.OnLoop()
assert(bar.written.value == 1, "a genuinely absent pair must let the generic timer render the fallback")
bar._hideDurationText = nil

---------------------------------------------------------------------------
blz.cooldownID = 8888
fills = bar.writes.value
_G.BuffBarCooldownViewer = { GetChildren = function() error("GetChildren must never be called") end }
tick(RETRY_TICK)
assert(bar._blzChild == nil and bar.writes.value == fills, "a viewer without an item pool must yield no pairing")
assert(mirrorFrame.shown == true, "a missing item pool must not disarm the ticker")

-- The search is bounded. A child that never returns takes its bar down once.
layoutCalls = 0
local polls = 0
while polls < 50 and tick(RETRY_TICK) do polls = polls + 1 end
assert(polls > 1 and polls < 50, "a lost pairing must be retried, then given up")
assert(bar._active == false and layoutCalls == 1,
    "giving up must take the bar down with one re-layout")
assert(mirrorFrame.shown == false, "nothing left to mirror or find must park the ticker")

-- An aura update still revives it once the child is back.
blz.cooldownID = 7001
_G.BuffBarCooldownViewer = newViewer(blz)
bar._blzChild, bar._blzResolveRetries = blz, 0
bars:UpdateOwnedBarAura(bar)
assert(bar._active == true and mirrorFrame.shown == true, "a returned child must re-arm the ticker")

unpair(bar)
tick(ACTIVE_TICK)
assert(mirrorFrame.shown == false, "ticker must disarm once no owned bar carries a pairing")

---------------------------------------------------------------------------
-- A bar whose child is not known yet stays on the paired path.
---------------------------------------------------------------------------
local temporarilyUnpairedBar = newQUIBar(7002, nil)
temporarilyUnpairedBar._active = true
_G.BuffBarCooldownViewer = newViewer()
ns.CDMResolvers = {
    BuildCooldownStateContext = function() return {} end,
    ResolveCooldownState = function()
        error("a paired bar must not fall back to the base-spell resolver")
    end,
}
pair(temporarilyUnpairedBar)
assert(temporarilyUnpairedBar._active == true,
    "a transient pairing miss must preserve the last native active state")
assert(mirrorFrame.shown == true, "a bar still looking for its child must arm the ticker")
ns.CDMResolvers = nil
unpair(temporarilyUnpairedBar)
tick(RETRY_TICK)
assert(mirrorFrame.shown == false, "ticker must disarm once no owned bar carries a pairing")

---------------------------------------------------------------------------
-- A hookable child needs no polling: its own methods wake the mirror.
---------------------------------------------------------------------------
local hookedBlz = newBlzChild(7003, false, true)
local hookedBar = newQUIBar(7003, hookedBlz)
_G.BuffBarCooldownViewer = newViewer(hookedBlz)
pair(hookedBar)
assert(hookedBar.written.name == BROADSIDE_NAME, "a hooked inactive bar must still show the live name")
assert(mirrorFrame.shown == false, "an inactive bar with a hooked child must not keep the ticker running")

hookedBlz.live.name, hookedBlz.live.icon = "Ruthless Precision", 1373910
hookedBlz:RefreshName()
hookedBlz:RefreshSpellTexture()
assert(hookedBar.written.name == "Ruthless Precision" and hookedBar.written.icon == 1373910,
    "identity refreshes must reach a parked bar")

for _, wake in ipairs({
    function() hookedBlz:OnActiveStateChanged() end,
    function() hookedBlz:RefreshData() end,
    function() hookedBlz.scripts.OnShow(hookedBlz) end,
}) do
    layoutCalls = 0
    hookedBlz.active = true
    wake()
    assert(hookedBar._active == true and mirrorFrame.shown == true,
        "a child turning active must wake the ticker")
    tick(ACTIVE_TICK)
    assert(layoutCalls == 1, "one activation must re-layout once")
    assert(hookedBar.written.value == 12, "a woken bar must mirror the fill")
    hookedBlz.active = false
    hookedBlz.scripts.OnHide(hookedBlz)
    assert(hookedBar._active == false and mirrorFrame.shown == false,
        "a child turning inactive must park the ticker")
    assert(hookedBar.written.duration == "", "an ended aura must not leave its countdown behind")
end
hookedBlz.live.name, hookedBlz.live.icon = SECRET, SECRET
hookedBlz:RefreshName()
hookedBlz:RefreshSpellTexture()
assert(rawequal(hookedBar.written.name, SECRET) and rawequal(hookedBar.written.icon, SECRET),
    "a secret identity refresh must reach a parked bar untouched")

-- A recycled child must not write another spell's identity onto the bar.
hookedBlz.cooldownID, hookedBlz.live.name = 9999, "Another Spell"
hookedBlz:RefreshName()
assert(rawequal(hookedBar.written.name, SECRET), "a re-keyed child must not rename its former bar")

unpair(hookedBar)
local inactiveBlz = newBlzChild(7004, true)
local inactiveBar = newQUIBar(7004, inactiveBlz)
_G.BuffBarCooldownViewer = newViewer(inactiveBlz)
pair(inactiveBar)
local native = inactiveBlz.Bar
local written = inactiveBar.written
native.Duration.GetText = function() return "8" end
for _, values in ipairs({ {0, SECRET, 8}, {SECRET, 30, 8}, {0, 30, SECRET} }) do
    native.GetMinMaxValues = function() return values[1], values[2] end
    native.GetValue = function() return values[3] end
    tick(RETRY_TICK)
    assert(written.value == 1 and written.maxValue == 1 and written.duration == "8")
end
native.GetValue = function() return 8 end
tick(RETRY_TICK)
assert(written.maxValue == 30 and written.value == 8, "readable range must recover after a rejected fill")
inactiveBlz.active = false
tick(RETRY_TICK)
assert(written.value == 0, "inactive restricted fill must clear")
native.GetMinMaxValues = function() return 0, SCALAR end
native.GetValue = function() return SCALAR end
inactiveBlz.active = true
tick(RETRY_TICK)
assert(rawequal(written.maxValue, SCALAR) and rawequal(written.value, SCALAR) and written.interpolation == 0)
tick(RETRY_TICK)
assert(written.interpolation == 1, "readable fill must resume easing")

denied = true
tick(RETRY_TICK)
assert(rawequal(written.value, SCALAR) and rawequal(written.maxValue, SCALAR), "a denied probe must preserve compatible fills")
native.GetValue = function() return SECRET end
tick(RETRY_TICK)
assert(written.value == 1 and written.maxValue == 1, "a rejected fill must clear stale proportions")
inactiveBlz.IsActive = nil
inactiveBlz.IsShown = function() return hiddenState end
tick(RETRY_TICK)
assert(probedState and inactiveBar._active == true, "an unknown shown state must keep the paired bar visible")
inactiveBlz.IsShown = function() return false end
tick(RETRY_TICK)
assert(inactiveBar._active == false, "readable hidden state must clear the paired bar")

print("OK: cdm_bar_renderer_mirror_ticker_test")
