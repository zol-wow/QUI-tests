-- tests/unit/actionbars_cooldown_charge_cache_test.lua
-- Run: lua tests/unit/actionbars_cooldown_charge_cache_test.lua

local originalPrint = print
local actionBarsDB = {
    enabled = true,
    global = {},
    bars = {},
}

function wipe(tbl)
    for key in pairs(tbl) do
        tbl[key] = nil
    end
end

local function noop() end

local function ActionAttr(self, name)
    if name == "action" then return self.action end
end

local function readAll(path)
    local file = assert(io.open(path, "rb"))
    local data = file:read("*a")
    file:close()
    return data:gsub("\r\n", "\n")
end

local function assertActionBarsEnvDoesNotLeakGlobals()
    local source = readAll("QUI_ActionBars/actionbars/actionbars_env.lua")
    assert(source:find("nativeSetFenv(level + 1, targetEnv)", 1, true),
        "Lua 5.1 setfenv path must target the caller chunk, not the helper itself")
    assert(source:find('debug.getinfo(level + 1, "f")', 1, true),
        "Lua 5.2+ debug fallback must target the caller chunk")

    local envNs = {}
    assert(loadfile("QUI_ActionBars/actionbars/actionbars_env.lua"))("QUI", envNs)

    local loadChunk = loadstring or load
    _G.QUI_ActionBarsEnvLeakTest = nil

    local chunk = assert(loadChunk([[
local ADDON_NAME, ns = ...
local env = ns.ActionBarsEnv
env.SetChunkEnv(1, env)

QUI_ActionBarsEnvLeakTest = "env"

return rawget(_G, "QUI_ActionBarsEnvLeakTest"), QUI_ActionBarsEnvLeakTest
]], "actionbars-env-leak-test"))

    local globalValue, envValue = chunk("QUI", envNs)
    assert(globalValue == nil, "ActionBars split chunks must not write former locals into _G")
    assert(envValue == "env", "ActionBars split chunks must resolve assignments through ns.ActionBarsEnv")
    assert(envNs.ActionBarsEnv.QUI_ActionBarsEnvLeakTest == "env",
        "ActionBars split chunks must store shared symbols in ns.ActionBarsEnv")

    _G.QUI_ActionBarsEnvLeakTest = nil
end

assertActionBarsEnvDoesNotLeakGlobals()

local frameMT
local function NewFrame()
    local frame = {
        attributes = {},
        scripts = {},
        frameRefs = {},
        shown = false,
        frameLevel = 1,
    }
    frameMT = frameMT or {
        __index = function(t, key)
            if key == "SetAttribute" then
                return function(self, name, value)
                    self.attributes[name] = value
                end
            elseif key == "GetAttribute" then
                return function(self, name)
                    return self.attributes[name]
                end
            elseif key == "SetScript" then
                return function(self, script, handler)
                    self.scripts[script] = handler
                end
            elseif key == "GetScript" then
                return function(self, script)
                    return self.scripts[script]
                end
            elseif key == "HookScript" then
                return function(self, script, handler)
                    local prior = self.scripts[script]
                    if prior then
                        self.scripts[script] = function(...)
                            prior(...)
                            handler(...)
                        end
                    else
                        self.scripts[script] = handler
                    end
                end
            elseif key == "SetFrameRef" then
                return function(self, name, ref)
                    self.frameRefs[name] = ref
                end
            elseif key == "GetFrameRef" then
                return function(self, name)
                    return self.frameRefs[name]
                end
            elseif key == "Show" then
                return function(self)
                    self.shown = true
                end
            elseif key == "Hide" then
                return function(self)
                    self.shown = false
                end
            elseif key == "IsShown" then
                return function(self)
                    return self.shown
                end
            elseif key == "GetFrameLevel" then
                return function(self)
                    return self.frameLevel
                end
            elseif key == "SetFrameLevel" then
                return function(self, level)
                    self.frameLevel = level
                end
            elseif key == "SetCooldownFromDurationObject" then
                return function(self, durationObject)
                    self.lastDurationObject = durationObject
                end
            elseif key == "Clear" then
                return function(self)
                    self.cleared = (rawget(self, "cleared") or 0) + 1
                    self.lastDurationObject = nil
                end
            elseif key == "CreateTexture" or key == "CreateFontString" or key:match("^Get.*Texture$") then
                return function()
                    return NewFrame()
                end
            elseif key == "GetChildren" then
                return function()
                    return nil
                end
            elseif key == "GetParent" then
                return function(self)
                    return self.parent
                end
            elseif key == "SetParent" then
                return function(self, parent)
                    self.parent = parent
                end
            elseif key == "SetPoint" then
                return noop
            end
            return noop
        end,
    }
    return setmetatable(frame, frameMT)
end

UIParent = NewFrame()
QUI_SpellFlyout = false
SpellFlyout = false
SlashCmdList = {}
BINDING_HEADER_QUI_ACTIONBARS = ""
WOW_PROJECT_MAINLINE = 1
WOW_PROJECT_ID = WOW_PROJECT_MAINLINE
RANGE_INDICATOR = ""

function GetBuildInfo()
    return "12.0.5", "66562", "May 1 2026", 120005
end

function CreateFrame(_, _, parent)
    local frame = NewFrame()
    frame.parent = parent
    return frame
end

local inCombat = false
function InCombatLockdown() return inCombat end
local currentTime = 1
function GetTime() return currentTime end
local unavailableActions = {}
function HasAction(action) return action and action > 0 and not unavailableActions[action] end
function hooksecurefunc() end
function RegisterStateDriver() end
function UnregisterStateDriver() end
function LibStub() return nil end
function GetActionInfo() return nil end
function GetActionTexture() return nil end
function GetActionText() return nil end
function GetActionCount() return 0 end
function IsCurrentAction() return false end
function IsAutoRepeatAction() return false end
function IsEquippedAction() return false end
function GetCVar() return "0" end
function SetActionUIButton() end

local timerAfterCalls = 0
C_Timer = {
    After = function(_, callback)
        timerAfterCalls = timerAfterCalls + 1
        if callback then callback() end
    end,
}

C_ActionBar = {
    GetActionCooldownDuration = function() return { type = "cooldown-duration" } end,
}
local rangeCheckCalls = {}
function C_ActionBar.EnableActionRangeCheck(slot, enabled)
    rangeCheckCalls[#rangeCheckCalls + 1] = { slot = slot, enabled = enabled }
end

local chargeCalls = 0
local chargeDurationCalls = 0
local actionCooldownCalls = 0
local actionCooldownDurationCalls = 0
local actionCooldownIgnoreGCDCalls = 0
local chargeInfoByAction = {}
local chargeDurationByAction = {}
local cooldownInfoByAction = {}
local cooldownDurationByAction = {}
local secretCurrentCharges = setmetatable({}, {
    __tostring = function()
        error("currentCharges should not be read")
    end,
    __tonumber = function()
        error("currentCharges should not be converted")
    end,
    __lt = function()
        error("currentCharges should not be compared")
    end,
    __le = function()
        error("currentCharges should not be compared")
    end,
})

function C_ActionBar.GetActionCooldown(action)
    actionCooldownCalls = actionCooldownCalls + 1
    return cooldownInfoByAction[action] or { isActive = false }
end

function C_ActionBar.GetActionCharges(action)
    chargeCalls = chargeCalls + 1
    return chargeInfoByAction[action] or {
        currentCharges = secretCurrentCharges,
        maxCharges = 0,
        isActive = false,
    }
end

function C_ActionBar.GetActionLossOfControlCooldownInfo()
    return { isActive = false, shouldReplaceNormalCooldown = false }
end

function C_ActionBar.GetActionChargeDuration(action)
    chargeDurationCalls = chargeDurationCalls + 1
    return chargeDurationByAction[action]
end

function C_ActionBar.GetActionLossOfControlCooldownDuration()
    return { type = "loc-duration" }
end

local ns = {
    SafeCall = function(_policy, fn, ...) return pcall(fn, ...) end,
    SafeCallMethod = function(_policy, obj, name, ...) return pcall(function(...) return obj[name](obj, ...) end, ...) end,
    SafeCallMethodIfPresent = function(_policy, obj, name, ...) if obj == nil then return nil end local okP, m = pcall(function() return obj[name] end) if not okP then return false end if m == nil then return nil end return pcall(m, obj, ...) end,
    Helpers = {
        GetCore = function() return {} end,
        CreateDBGetter = function()
            return function()
                return actionBarsDB
            end
        end,
        CreateStateTable = function()
            local state = setmetatable({}, { __mode = "k" })
            local function get(frame)
                local entry = state[frame]
                if not entry then
                    entry = {}
                    state[frame] = entry
                end
                return entry
            end
            return state, get
        end,
        SafeToNumber = function(value, fallback)
            return type(value) == "number" and value or fallback
        end,
        SafeValue = function(value, fallback)
            return value == nil and fallback or value
        end,
        IsSecretValue = function()
            return false
        end,
        IsEditModeShown = function()
            return false
        end,
    },
    LSM = {
        Fetch = function() return nil end,
    },
}

setmetatable(_G, {
    __index = function(_, key)
        local cTable = key:match("^C_[A-Z].*")
        if cTable then
            local tbl = setmetatable({}, {
                __index = function()
                    return noop
                end,
            })
            rawset(_G, key, tbl)
            return tbl
        end
        return noop
    end,
})

assert(loadfile("QUI_ActionBars/actionbars/actionbars_env.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_helpers.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_layout.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_builder.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_petstance.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_cooldowns.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_glow.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_events.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_skinning.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_usability.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_mouseover.lua"))("QUI", ns)

local actionBars = assert(ns.ActionBarsOwned, "ActionBarsOwned should be exported")

do
    function ns.Helpers.CanAccessFrame(frame) return frame and not rawget(frame, "accessDenied") end
    local alert = NewFrame()
    alert.shown = true
    local nativeWrites = 0
    local function TrackNativeWrite() nativeWrites = nativeWrites + 1 end
    alert.Hide = TrackNativeWrite
    alert.ProcStartAnim = { Stop = TrackNativeWrite }
    alert.ProcLoop = { Stop = TrackNativeWrite }
    alert.ProcStartFlipbook = { Hide = TrackNativeWrite }
    function alert:SetAlpha(alpha) self.alpha = alpha end
    local procButton = { SpellActivationAlert = alert }

    actionBars.SuppressButtonProcVisuals(procButton)
    assert(alert.alpha == 0 and alert.shown and nativeWrites == 0,
        "QUI proc styling suppresses the wrapper without touching Blizzard alert visibility, flipbooks or animations")

    alert.alpha, alert.accessDenied = 1, true
    actionBars.SuppressButtonProcVisuals(procButton)
    assert(alert.alpha == 1 and nativeWrites == 0,
        "a context-restricted proc alert must remain under native control")
end

local clears = 0
local sets = 0
local button = {
    action = 1,
    GetAttribute = ActionAttr,
    GetFrameLevel = function()
        return 1
    end,
    cooldown = {
        Clear = function()
            clears = clears + 1
        end,
        SetCooldownFromDurationObject = function()
            sets = sets + 1
        end,
    },
}

actionBars.UpdateCooldown(button)
actionBars.UpdateCooldown(button)

assert(chargeCalls == 1, "idle non-charge actions should only query charge info once")
assert(chargeDurationCalls == 0, "idle non-charge actions should not query charge DurationObjects")
assert(clears == 0, "idle inactive buttons should not churn Clear calls")
assert(sets == 0, "idle inactive buttons should not set cooldowns")

button.action = 2
actionBars.UpdateCooldown(button)
assert(chargeCalls == 2, "changing the action should invalidate the charge-capability cache")

button.action = 3
local chargeDuration = { token = "charge-duration" }
chargeDurationByAction[3] = chargeDuration
chargeInfoByAction[3] = {
    currentCharges = secretCurrentCharges,
    maxCharges = 2,
    isActive = true,
}
actionBars.UpdateCooldown(button)
assert(chargeCalls == 3, "charge-capable actions should query charge info")
assert(chargeDurationCalls == 1, "active charge cooldowns should query the charge DurationObject")
assert(button.chargeCooldown and button.chargeCooldown.lastDurationObject == chargeDuration,
    "active charge cooldowns should use the charge DurationObject")

chargeInfoByAction[3].isActive = false
button.chargeCooldown.lastDurationObject = nil
actionBars.UpdateCooldown(button)
assert(chargeCalls == 4, "known charge-capable actions should keep querying charge activity")
assert(chargeDurationCalls == 1, "inactive charge cooldowns should not query charge DurationObjects")

local gcdDurationA = { token = "gcd-duration-a" }
local gcdDurationB = { token = "gcd-duration-b" }
function C_ActionBar.GetActionCooldownDuration(action, ignoreGCD)
    if ignoreGCD then
        actionCooldownIgnoreGCDCalls = actionCooldownIgnoreGCDCalls + 1
        return nil
    end
    actionCooldownDurationCalls = actionCooldownDurationCalls + 1
    return cooldownDurationByAction[action]
end

local batchButtonA = {
    action = 10,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
local batchButtonB = {
    action = 11,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
cooldownInfoByAction[10] = { isActive = true, isOnGCD = true }
cooldownInfoByAction[11] = { isActive = true, isOnGCD = true }
cooldownDurationByAction[10] = gcdDurationA
cooldownDurationByAction[11] = gcdDurationB
actionBars._activeButtons[batchButtonA] = true
actionBars._activeButtons[batchButtonB] = true

actionBars.UpdateAllCooldowns()

assert(actionCooldownIgnoreGCDCalls == 0,
    "GCD action bar swipes should not use the ignoreGCD cooldown-duration probe")
assert(actionCooldownDurationCalls == 2,
    "GCD swipes should fetch one DurationObject per action button")
assert(batchButtonA.cooldown.lastDurationObject == gcdDurationA,
    "first GCD button should receive its own action DurationObject")
assert(batchButtonB.cooldown.lastDurationObject == gcdDurationB,
    "second GCD button should receive its own action DurationObject")

local chargeBatchButtonA = {
    action = 20,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
local chargeBatchButtonB = {
    action = 20,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
local sharedChargeDuration = { token = "shared-charge-duration" }
cooldownInfoByAction[20] = { isActive = false }
chargeInfoByAction[20] = {
    currentCharges = secretCurrentCharges,
    maxCharges = 2,
    isActive = true,
}
chargeDurationByAction[20] = sharedChargeDuration
local chargeCallsBeforeBatch = chargeCalls
local chargeDurationCallsBeforeBatch = chargeDurationCalls
local actionCooldownCallsBeforeBatch = actionCooldownCalls
wipe(actionBars._activeButtons)
actionBars._activeButtons[chargeBatchButtonA] = true
actionBars._activeButtons[chargeBatchButtonB] = true
currentTime = currentTime + 1

actionBars.UpdateAllCooldowns()

assert(actionCooldownCalls - actionCooldownCallsBeforeBatch == 1,
    "duplicate action slots in one cooldown batch should share cooldown info queries")
assert(chargeCalls - chargeCallsBeforeBatch == 1,
    "duplicate action slots in one cooldown batch should share charge activity queries")
assert(chargeDurationCalls - chargeDurationCallsBeforeBatch == 1,
    "duplicate action slots in one cooldown batch should share charge DurationObjects")
assert(chargeBatchButtonA.chargeCooldown.lastDurationObject == sharedChargeDuration,
    "first charge button should receive the shared charge DurationObject")
assert(chargeBatchButtonB.chargeCooldown.lastDurationObject == sharedChargeDuration,
    "second charge button should receive the shared charge DurationObject")

local sharedCooldownDuration = { token = "shared-cooldown-duration" }
local cooldownBatchButtonA = {
    action = 30,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
local cooldownBatchButtonB = {
    action = 30,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
cooldownInfoByAction[30] = { isActive = true }
cooldownDurationByAction[30] = sharedCooldownDuration
local cooldownCallsBeforeDuplicateBatch = actionCooldownCalls
local durationCallsBeforeDuplicateBatch = actionCooldownDurationCalls
wipe(actionBars._activeButtons)
actionBars._activeButtons[cooldownBatchButtonA] = true
actionBars._activeButtons[cooldownBatchButtonB] = true
currentTime = currentTime + 1

actionBars.UpdateAllCooldowns()

assert(actionCooldownCalls - cooldownCallsBeforeDuplicateBatch == 1,
    "duplicate action slots in one cooldown batch should share active cooldown info queries")
assert(actionCooldownDurationCalls - durationCallsBeforeDuplicateBatch == 1,
    "duplicate action slots in one cooldown batch should share cooldown DurationObjects")
assert(cooldownBatchButtonA.cooldown.lastDurationObject == sharedCooldownDuration,
    "first cooldown button should receive the shared cooldown DurationObject")
assert(cooldownBatchButtonB.cooldown.lastDurationObject == sharedCooldownDuration,
    "second cooldown button should receive the shared cooldown DurationObject")

local activeFreshDurationA = { token = "active-fresh-a" }
local activeFreshDurationB = { token = "active-fresh-b" }
local activeFreshButton = {
    action = 40,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
currentTime = 50
cooldownInfoByAction[40] = { isActive = true, startTime = currentTime, duration = 1.5 }
cooldownDurationByAction[40] = activeFreshDurationA
local cooldownCallsBeforeFresh = actionCooldownCalls
local durationCallsBeforeFresh = actionCooldownDurationCalls
wipe(actionBars._activeButtons)
actionBars._activeButtons[activeFreshButton] = true

actionBars.UpdateAllCooldowns()
cooldownDurationByAction[40] = activeFreshDurationB
currentTime = 50.05
actionBars.UpdateAllCooldowns()

assert(actionCooldownCalls - cooldownCallsBeforeFresh == 2,
    "every batch must refetch cooldown info: a changed schedule is unreadable under combat secrecy, so no per-button memo may serve it")
assert(actionCooldownDurationCalls - durationCallsBeforeFresh == 2,
    "every batch must refetch the DurationObject while active")
assert(activeFreshButton.cooldown.lastDurationObject == activeFreshDurationB,
    "every batch must push the FRESH DurationObject: a memoized object strands the swipe on the old schedule")

local inactiveCooldownButton = {
    action = 42,
    GetAttribute = ActionAttr,
    GetFrameLevel = function() return 1 end,
    cooldown = NewFrame(),
}
currentTime = 70
cooldownInfoByAction[42] = { isActive = false }
wipe(actionBars._activeButtons)
actionBars._activeButtons[inactiveCooldownButton] = true

actionBars.UpdateAllCooldowns()
currentTime = 70.1
actionBars.UpdateAllCooldowns()

assert(rawget(inactiveCooldownButton.cooldown, "cleared") == nil,
    "a never-active idle button must not churn Clear calls")

-- (_sharedHandlers pins removed: ActionBarButtonTemplate adoption made the
-- shared per-button handler table dead code — Blizzard's mixin owns the
-- button lifecycle; QUI's presentation passes run through ActionBarsOwned.)

actionBarsDB.global = {
    skinEnabled = true,
    iconSize = 36,
    buttonSpacing = 2,
}
actionBarsDB.bars = {
    bar1 = {
        iconSize = 40,
    },
    bar2 = {
        iconSize = 44,
    },
}

local settingsA = actionBars.GetEffectiveSettings("bar1")
local settingsB = actionBars.GetEffectiveSettings("bar1")
local settingsBar2 = actionBars.GetEffectiveSettings("bar2")
assert(settingsA == settingsB, "effective per-bar settings should be cached between reads")
assert(settingsA.skinEnabled == true, "cached settings should include global values")
assert(settingsA.iconSize == 40, "cached settings should include per-bar overrides")

actionBarsDB.bars.bar1.iconSize = 48
actionBars.InvalidateEffectiveSettingsCache("bar1")
local settingsC = actionBars.GetEffectiveSettings("bar1")
assert(settingsC ~= settingsA, "invalidating a bar should rebuild only that bar cache")
assert(settingsC.iconSize == 48, "rebuilt settings should include updated per-bar values")
assert(actionBars.GetEffectiveSettings("bar2") == settingsBar2,
    "invalidating one bar should not clear other cached bar settings")

local usabilityCalls = 0
local visibleCalls = 0
actionBarsDB.global.rangeIndicator = false
actionBarsDB.global.usabilityIndicator = true
function IsUsableAction(action)
    usabilityCalls = usabilityCalls + 1
    return action ~= 102, false
end
local activeUsabilityButton = {
    action = 101,
    GetAttribute = ActionAttr,
    GetName = function()
        return "QUI_Bar1Button1"
    end,
    IsVisible = function()
        visibleCalls = visibleCalls + 1
        return true
    end,
}
local inactiveUsabilityButton = {
    action = 102,
    GetAttribute = ActionAttr,
    GetName = function()
        return "QUI_Bar1Button2"
    end,
    IsVisible = function()
        visibleCalls = visibleCalls + 1
        return true
    end,
}
wipe(actionBars._activeButtons)
assert(type(actionBars._activeStandardButtons) == "table",
    "standard action buttons should have a dedicated active registry")
actionBars.nativeButtons.bar1 = { activeUsabilityButton, inactiveUsabilityButton }
actionBars._activeButtons[activeUsabilityButton] = true
actionBars._activeStandardButtons[activeUsabilityButton] = true

actionBars.UpdateAllButtonUsability()

assert(usabilityCalls == 1, "usability refresh should scan active action buttons only")
assert(visibleCalls == 1, "usability refresh should avoid visible checks for inactive buttons")

local visibleSlotButton = {
    action = 201,
    GetAttribute = ActionAttr,
    _quiBarKey = "bar1",
    _quiButtonIndex = 1,
    IsVisible = function()
        visibleCalls = visibleCalls + 1
        return true
    end,
}
local hiddenByLayoutButton = {
    action = 202,
    GetAttribute = ActionAttr,
    _quiBarKey = "bar1",
    _quiButtonIndex = 2,
    IsVisible = function()
        visibleCalls = visibleCalls + 1
        return true
    end,
}
actionBarsDB.bars.bar1 = {
    ownedLayout = {
        iconCount = 1,
    },
}
actionBars.nativeButtons.bar1 = { visibleSlotButton, hiddenByLayoutButton }
wipe(actionBars._activeButtons)
wipe(actionBars._activeStandardButtons)
actionBars._activeButtons[visibleSlotButton] = true
actionBars._activeButtons[hiddenByLayoutButton] = true
actionBars._activeStandardButtons[visibleSlotButton] = true
actionBars._activeStandardButtons[hiddenByLayoutButton] = true
usabilityCalls = 0
visibleCalls = 0

actionBars.UpdateAllButtonUsability()

assert(usabilityCalls == 1,
    "usability refresh should respect the configured visible button count")
assert(visibleCalls == 1,
    "buttons hidden by visible-count layout should not be visibility-probed")

local rangeOverlay = NewFrame()
local rangeButton = NewFrame()
rangeButton.action = 301
rangeButton.GetAttribute = ActionAttr
rangeButton._quiBarKey = "bar1"
rangeButton._quiButtonIndex = 1
rangeButton.icon = NewFrame()
rangeButton.CreateTexture = function() return rangeOverlay end
local rangeButtonVisible = false
rangeButton.IsVisible = function() return rangeButtonVisible end
rangeButton.cooldown = false
rangeButton.Cooldown = false
rangeButton.SpellActivationAlert = false
rangeButton.OverlayGlow = false
rangeButton._ButtonGlow = false
local rangeStates = { [301] = true }
function IsActionInRange(action) return rangeStates[action] end

actionBars.nativeButtons.bar1 = { rangeButton }
actionBarsDB.bars.bar1.ownedLayout.iconCount = 1
actionBarsDB.global.rangeIndicator = true
actionBarsDB.global.usabilityIndicator = false
actionBars.UpdateUsabilityPolling()

local rangeCheckFrame = ns.ActionBarsEnv.usabilityState.checkFrame
assert(rangeCheckFrame:GetScript("OnUpdate") == nil,
    "native range events must not also run recurring full-bar scans")
local lastRangeCheck = rangeCheckCalls[#rangeCheckCalls]
assert(lastRangeCheck and lastRangeCheck.slot == 301 and lastRangeCheck.enabled,
    "hidden configured buttons must subscribe before a secure visibility driver reveals them")
rangeButtonVisible = true
rangeStates[301] = false
actionBars.UpdateUsabilityPolling()
assert(rangeOverlay:IsShown(),
    "range-only settings must retain the initial out-of-range tint without waiting for another event")
rangeStates[301] = true
local buttonsBySlot = ns.ActionBarsEnv.usabilityState.buttonsBySlot
local buttonsForSlot = buttonsBySlot[301]
inCombat = true
actionBars.RefreshUsabilityButtons()
inCombat = false
assert(ns.ActionBarsEnv.usabilityState.buttonsBySlot == buttonsBySlot
    and buttonsBySlot[301] == buttonsForSlot,
    "combat usability refreshes must reuse the slot map and button set")
rangeButton.action = 302
inCombat = true
actionBars.RefreshUsabilityButtons()
inCombat = false
assert(buttonsBySlot[301] == nil and buttonsBySlot[302] == buttonsForSlot,
    "combat page remaps must reuse the prior slot bucket")
local disabledOldSlot = rangeCheckCalls[#rangeCheckCalls - 1]
local enabledNewSlot = rangeCheckCalls[#rangeCheckCalls]
assert(disabledOldSlot and disabledOldSlot.slot == 301 and not disabledOldSlot.enabled
    and enabledNewSlot and enabledNewSlot.slot == 302 and enabledNewSlot.enabled,
    "combat page remaps must move native range subscriptions")
rangeButton.action = 301
actionBars.RefreshUsabilityButtons()
local usabilityEvent = ns.ActionBarsEnv.usabilityState.checkFrame:GetScript("OnEvent")
assert(type(usabilityEvent) == "function",
    "range and usability events should share one dispatcher")

usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
assert(rangeOverlay:IsShown(),
    "an out-of-range event should tint its button immediately")
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, true, true)
assert(not rangeOverlay:IsShown(),
    "an in-range event should clear its button tint immediately")
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, false)
assert(not rangeOverlay:IsShown(),
    "a no-range-check event should clear the prior range tint")

usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
local rangeButtonState = ns.ActionBarsEnv.GetFrameState(rangeButton)
ns.ActionBarsEnv.FadeHideTextures(rangeButtonState, rangeButton)
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, false)
ns.ActionBarsEnv.FadeShowTextures(rangeButtonState, rangeButton)
assert(not rangeOverlay:IsShown(),
    "a faded bar should not restore a range tint cleared while hidden")

ns.ActionBarsEnv.FadeHideTextures(rangeButtonState, rangeButton)
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
assert(not rangeOverlay:IsShown(),
    "a range tint created during login should remain hidden with its bar")
ns.ActionBarsEnv.FadeShowTextures(rangeButtonState, rangeButton)
assert(rangeOverlay:IsShown(),
    "a range tint created while hidden should appear when its bar returns")
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, true, true)

rangeButton._quiBarKey = "unowned"
actionBars.nativeButtons.unowned = { rangeButton }
ns.ActionBarsEnv.SetBarAlpha("unowned", 0.5)
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
assert(not rangeOverlay:IsShown(),
    "a tint created during a non-owned partial fade should remain hidden")
ns.ActionBarsEnv.SetBarAlpha("unowned", 1)
assert(rangeOverlay:IsShown(),
    "the non-owned fade path should restore a deferred tint at full alpha")
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, true, true)
actionBars.nativeButtons.unowned = nil
rangeButton._quiBarKey = "bar1"

actionBars.containers.bar1 = NewFrame()
actionBars.SetBarAlpha("bar1", 0.5)
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
assert(not rangeOverlay:IsShown(),
    "a range tint created during a partial fade should remain hidden")
actionBars.SetBarAlpha("bar1", 1)
assert(rangeOverlay:IsShown(),
    "a range tint created during a partial fade should appear at full alpha")
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, true, true)

usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
actionBars.containers.bar1 = NewFrame()
actionBars.SetBarAlpha("bar1", 0.5)
usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, false)
actionBars.SetBarAlpha("bar1", 1)
assert(not rangeOverlay:IsShown(),
    "a partially faded bar should not restore a cleared range tint")

usabilityEvent(ns.ActionBarsEnv.usabilityState.checkFrame,
    "ACTION_RANGE_CHECK_UPDATE", 301, false, true)
ns.ActionBarsEnv.GetFrameState(rangeButton).hiddenEmpty = true
unavailableActions[301] = true
actionBars.initialized = true
local realSafeUpdate = actionBars.SafeUpdate
local realUpdateCooldown = actionBars.UpdateCooldown
local realUpdateOverlayGlow = actionBars.UpdateOverlayGlow
local realUpdateAllAssistedCombatRotation = actionBars.UpdateAllAssistedCombatRotation
local realUpdateAllAssistedHighlights = ns.ActionBarsEnv.UpdateAllAssistedHighlights
actionBars.SafeUpdate = noop
actionBars.UpdateCooldown = noop
actionBars.UpdateOverlayGlow = noop
actionBars.UpdateAllAssistedCombatRotation = noop
ns.ActionBarsEnv.UpdateAllAssistedHighlights = noop
inCombat = true
ns.ActionBarsEnv._lastPagingTime = currentTime
ns.ActionBarsEnv.OnOwnedEvent(nil, "ACTIONBAR_SLOT_CHANGED", 301)
assert(ns.ActionBarsEnv.abSlotFrame:IsShown(),
    "slot changes during paging settle should still queue lifecycle refresh")
ns.ActionBarsEnv.abSlotFrame:GetScript("OnUpdate")(ns.ActionBarsEnv.abSlotFrame)
inCombat = false
actionBars.SafeUpdate = realSafeUpdate
actionBars.UpdateCooldown = realUpdateCooldown
actionBars.UpdateOverlayGlow = realUpdateOverlayGlow
actionBars.UpdateAllAssistedCombatRotation = realUpdateAllAssistedCombatRotation
ns.ActionBarsEnv.UpdateAllAssistedHighlights = realUpdateAllAssistedHighlights
assert(not rangeOverlay:IsShown(),
    "an emptied hidden slot should clear its stale tint during lifecycle refresh")

local hostA = NewFrame()
hostA.action = 301
hostA.GetAttribute = ActionAttr
local hostB = NewFrame()
hostB.action = 301
hostB.GetAttribute = ActionAttr
local hostC = NewFrame()
hostC.action = 302
hostC.GetAttribute = ActionAttr
actionBars.nativeButtons.bar1 = { hostA, hostC }
actionBars.nativeButtons.bar2 = { hostB }

local slotUpdates = {}
local function CountSlotUpdate(button, kind)
    local counts = slotUpdates[button]
    if not counts then
        counts = {}
        slotUpdates[button] = counts
    end
    counts[kind] = (counts[kind] or 0) + 1
end

actionBars.SafeUpdate = function(button) CountSlotUpdate(button, "visual") end
actionBars.UpdateCooldown = function(button) CountSlotUpdate(button, "cooldown") end
actionBars.UpdateOverlayGlow = function(button) CountSlotUpdate(button, "glow") end
inCombat = true

ns.ActionBarsEnv.OnOwnedEvent(nil, "ACTIONBAR_SLOT_CHANGED", 301)
ns.ActionBarsEnv.abSlotFrame:GetScript("OnUpdate")(ns.ActionBarsEnv.abSlotFrame)
assert(slotUpdates[hostA] and slotUpdates[hostA].visual == 1
        and slotUpdates[hostA].cooldown == 1 and slotUpdates[hostA].glow == 1
        and slotUpdates[hostB] and slotUpdates[hostB].visual == 1
        and slotUpdates[hostB].cooldown == 1 and slotUpdates[hostB].glow == 1
        and slotUpdates[hostC] == nil,
    "one slot change must refresh every button currently hosting that slot")

wipe(slotUpdates)
ns.ActionBarsEnv.OnOwnedEvent(nil, "ACTIONBAR_SLOT_CHANGED", 0)
assert(ns.ActionBarsEnv.abSlotFrame:IsShown(),
    "slot zero must queue a global action-slot invalidation")
ns.ActionBarsEnv.abSlotFrame:GetScript("OnUpdate")(ns.ActionBarsEnv.abSlotFrame)
assert(slotUpdates[hostA] and slotUpdates[hostA].glow == 1
        and slotUpdates[hostB] and slotUpdates[hostB].glow == 1
        and slotUpdates[hostC] and slotUpdates[hostC].glow == 1,
    "slot zero must refresh every owned standard action button")

wipe(slotUpdates)
ns.ActionBarsEnv.OnOwnedEvent(nil, "UPDATE_OVERRIDE_ACTIONBAR")
assert(ns.ActionBarsEnv.abSlotFrame:IsShown(),
    "override transitions must queue a settled global slot refresh")
wipe(slotUpdates)
ns.ActionBarsEnv.abSlotFrame:GetScript("OnUpdate")(ns.ActionBarsEnv.abSlotFrame)
assert(slotUpdates[hostA] and slotUpdates[hostA].glow == 1
        and slotUpdates[hostB] and slotUpdates[hostB].glow == 1
        and slotUpdates[hostC] and slotUpdates[hostC].glow == 1,
    "override transitions must reconcile every current slot host after paging settles")

local publicSource = readAll("QUI_ActionBars/actionbars/actionbars_public.lua")
local skinningSource = readAll("QUI_ActionBars/actionbars/actionbars_skinning.lua")

actionBars.SafeUpdate = realSafeUpdate
actionBars.UpdateCooldown = realUpdateCooldown
actionBars.UpdateOverlayGlow = realUpdateOverlayGlow
inCombat = false

local revealButton = NewFrame()
revealButton.action = 303
revealButton.GetAttribute = ActionAttr
revealButton._quiBarKey = "bar1"
revealButton._quiButtonIndex = 2
local firstVisibleButton = NewFrame()
firstVisibleButton._quiBarKey = "bar1"
firstVisibleButton._quiButtonIndex = 1
actionBars.nativeButtons.bar1 = { firstVisibleButton, revealButton }
actionBars.nativeButtons.bar2 = nil
actionBarsDB.bars.bar1.enabled = true
actionBarsDB.bars.bar1.ownedLayout.iconCount = 1
local originalGetActionInfo = GetActionInfo
GetActionInfo = function(slot)
    if slot == 303 then return "spell", 903 end
    return originalGetActionInfo(slot)
end
C_SpellActivationOverlay.IsSpellOverlayed = function(spellID) return spellID == 903 end
local revealGlowActive = false
ns.IconGlow = {
    Start = function(button) if button == revealButton then revealGlowActive = true end end,
    Stop = function(button) if button == revealButton then revealGlowActive = false end end,
}

ns.ActionBarsEnv.SkinButton = noop
ns.ActionBarsEnv.UpdateButtonText = noop
ns.ActionBarsEnv.AddKeybindMethods = noop
ns.ActionBarsEnv.SkinBar("bar1")
assert(type(revealButton.scripts.OnShow) == "function",
    "owned action buttons must retain a reveal lifecycle hook")
assert(not revealGlowActive,
    "a configured-hidden button must remain dormant before its reveal edge")
actionBarsDB.bars.bar1.ownedLayout.iconCount = 2
ns.ActionBarsEnv.GetFrameState(revealButton).quiProcGlow = true
revealButton.scripts.OnShow(revealButton)
assert(revealGlowActive and ns.ActionBarsEnv.GetFrameState(revealButton).quiProcGlow,
    "revealing a button must reconcile a proc that changed while it was hidden")

unavailableActions[301] = nil
ns.ActionBarsEnv.GetFrameState(rangeButton).hiddenEmpty = nil
actionBars.nativeButtons.bar1 = { rangeButton }
actionBars.RefreshUsabilityButtons()
actionBarsDB.global.rangeIndicator = false
actionBarsDB.global.usabilityIndicator = true
actionBars.UpdateUsabilityPolling()
lastRangeCheck = rangeCheckCalls[#rangeCheckCalls]
assert(lastRangeCheck and lastRangeCheck.slot == 301 and not lastRangeCheck.enabled,
    "disabling range coloring should release native range events")

assert(actionBars._perfProbesEnabled == false,
    "split actionbar perf probes should be disabled unless explicitly requested")

assert(type(actionBars.ScheduleUsabilityUpdate) == "function",
    "usability scheduling should be exposed for the persistent scheduler")
timerAfterCalls = 0
actionBars.ScheduleUsabilityUpdate()
assert(timerAfterCalls == 0,
    "usability scheduling should not allocate C_Timer.After callbacks")
assert(actionBars._usabilityUpdateFrame and actionBars._usabilityUpdateFrame:IsShown(),
    "usability scheduling should wake one persistent update frame")
local usabilityOnUpdate = actionBars._usabilityUpdateFrame:GetScript("OnUpdate")
assert(type(usabilityOnUpdate) == "function",
    "usability scheduler frame should have one shared OnUpdate handler")
usabilityOnUpdate(actionBars._usabilityUpdateFrame, 0.05)
assert(not actionBars._usabilityUpdateFrame:IsShown(),
    "usability scheduler frame should hide after flushing")

ns.ActionBarsEnv.OnOwnedEvent(nil, "PLAYER_MOUNT_DISPLAY_CHANGED")
assert(actionBars._usabilityUpdateFrame:IsShown(),
    "mount display changes should schedule a usability repaint")
usabilityOnUpdate(actionBars._usabilityUpdateFrame, 0.05)

inCombat = true
currentTime = 10
actionBars.UpdateAllButtonUsability()
currentTime = 10.1
actionBars.ScheduleUsabilityUpdate()
usabilityOnUpdate(actionBars._usabilityUpdateFrame, 0.05)
assert(actionBars._usabilityUpdateFrame:IsShown(),
    "combat usability scheduling should respect the combat scan interval")
currentTime = 10.4
actionBars.UpdateAllButtonUsability()
currentTime = 10.6
usabilityOnUpdate(actionBars._usabilityUpdateFrame, 0.45)
assert(actionBars._usabilityUpdateFrame:IsShown(),
    "combat usability scheduling should re-check the combat scan interval at flush time")
currentTime = 10.9
usabilityOnUpdate(actionBars._usabilityUpdateFrame, 0.31)
assert(not actionBars._usabilityUpdateFrame:IsShown(),
    "combat usability scheduling should flush after the combat scan interval")
inCombat = false
actionBarsDB.global.rangeIndicator = true
actionBars.UpdateUsabilityPolling()
if actionBars._usabilityUpdateFrame and actionBars._usabilityUpdateFrame:IsShown() then
    usabilityOnUpdate(actionBars._usabilityUpdateFrame, 0.05)
end
inCombat = true
actionBars.ScheduleUsabilityUpdate()
assert(actionBars._usabilityUpdateFrame:IsShown(),
    "native range events must not suppress scheduled combat usability refreshes")
currentTime = currentTime + 1
usabilityOnUpdate(actionBars._usabilityUpdateFrame, 1)
assert(not actionBars._usabilityUpdateFrame:IsShown(),
    "scheduled combat usability refreshes must still complete with native range events")

local enableActionRangeCheck = C_ActionBar.EnableActionRangeCheck
C_ActionBar.EnableActionRangeCheck = nil
actionBars.UpdateUsabilityPolling()
local fallbackOnUpdate = rangeCheckFrame:GetScript("OnUpdate")
assert(type(fallbackOnUpdate) == "function",
    "clients without native range subscriptions must retain polling")
usabilityCalls = 0
fallbackOnUpdate(rangeCheckFrame, 2)
assert(usabilityCalls > 0, "fallback polling must still update button usability")
actionBars.ScheduleUsabilityUpdate()
assert(not actionBars._usabilityUpdateFrame:IsShown(),
    "fallback combat polling must suppress duplicate scheduled scans")
C_ActionBar.EnableActionRangeCheck = enableActionRangeCheck
actionBars.UpdateUsabilityPolling()
assert(rangeCheckFrame:GetScript("OnUpdate") == nil,
    "restoring native range subscriptions must remove the fallback poll")
inCombat = false
actionBarsDB.global.rangeIndicator = false
actionBars.UpdateUsabilityPolling()

---------------------------------------------------------------------------
-- SOURCE GUARD: GetSafeCooldownTiming probe order.  startTime/duration are
-- non-nilable numbers (SpellSharedDocumentation SpellCooldownInfo) but
-- secret-capable under cooldown restriction; == / <= on a secret THROWS in
-- 12.1 while the offline Lua 5.1 sentinel silently compares false, so the
-- probe-before-compare order can only be pinned at the source level.
---------------------------------------------------------------------------

local fh = assert(io.open("QUI_ActionBars/actionbars/actionbars_cooldowns.lua", "rb"),
    "failed to open actionbars_cooldowns.lua")
local cooldownsSource = fh:read("*a")
fh:close()

-- Preserve byte offsets while blanking every non-code Lua lexical form.
-- A line-only comment scrub is insufficient: the expected guard can be
-- planted in a quoted/long string or a long comment while unsafe code runs.
local function stripLuaNonCode(source)
    local chars = {}
    for i = 1, #source do
        chars[i] = source:sub(i, i)
    end

    local function blank(first, last)
        for i = first, last do
            if chars[i] ~= "\n" and chars[i] ~= "\r" then
                chars[i] = " "
            end
        end
    end

    local function longBracketAt(at)
        local first, last, equals = source:find("%[(=*)%[", at)
        if first ~= at then return nil end
        return last, equals
    end

    local function longBracketEnd(openEnd, equals)
        local close = "]" .. equals .. "]"
        local closeAt = source:find(close, openEnd + 1, true)
        return closeAt and (closeAt + #close - 1) or #source
    end

    local cursor = 1
    while cursor <= #source do
        local char = source:sub(cursor, cursor)
        if source:sub(cursor, cursor + 1) == "--" then
            local openEnd, equals = longBracketAt(cursor + 2)
            if openEnd then
                local closeEnd = longBracketEnd(openEnd, equals)
                blank(cursor, closeEnd)
                cursor = closeEnd + 1
            else
                local newline = source:find("\n", cursor + 2, true)
                local commentEnd = newline and (newline - 1) or #source
                blank(cursor, commentEnd)
                cursor = commentEnd + 1
            end
        elseif char == "'" or char == '"' then
            local quote = char
            local stringEnd = cursor
            local scan = cursor + 1
            while scan <= #source do
                local current = source:sub(scan, scan)
                if current == "\\" then
                    scan = scan + 2
                elseif current == quote then
                    stringEnd = scan
                    scan = #source + 1
                else
                    scan = scan + 1
                end
            end
            if stringEnd == cursor then stringEnd = #source end
            blank(cursor, stringEnd)
            cursor = stringEnd + 1
        elseif char == "[" then
            local openEnd, equals = longBracketAt(cursor)
            if openEnd then
                local closeEnd = longBracketEnd(openEnd, equals)
                blank(cursor, closeEnd)
                cursor = closeEnd + 1
            else
                cursor = cursor + 1
            end
        else
            cursor = cursor + 1
        end
    end

    local code = table.concat(chars)
    assert(#code == #source, "Lua lexical scrub must preserve source offsets")
    return code
end

local combinedGuard =
    "if Helpers.IsSecretValue(start) or Helpers.IsSecretValue(duration) then"
local lexicalDecoys = table.concat({
    '"' .. combinedGuard .. '"',
    "'" .. combinedGuard .. "'",
    "[=[" .. combinedGuard .. "]=]",
    "-- " .. combinedGuard,
    "--[==[\n" .. combinedGuard .. "\n]==]",
}, "\n")
assert(not stripLuaNonCode(lexicalDecoys):find(combinedGuard, 1, true),
    "Lua lexical scrub must reject guard text hidden in strings/comments")

-- The schedule fields are secret in combat. The painter must never read them:
-- every paint goes through the DurationObject sink, so the strongest pin is
-- their total absence from executable code (scrubbed of strings/comments).
local cooldownsCode = stripLuaNonCode(cooldownsSource)
local skinningCode = stripLuaNonCode(skinningSource)
assert(publicSource:find('\n    ownedEventFrame:RegisterEvent("UPDATE_OVERRIDE_ACTIONBAR")', 1, true)
        and publicSource:find('\n    ownedEventFrame:RegisterEvent("UPDATE_POSSESS_BAR")', 1, true),
    "override and possess lifecycle events must be registered in executable code")
assert(not skinningCode:find("SuppressProcVisualFrame(button._ButtonGlow)", 1, true),
    "native proc suppression must not poison LibCustomGlow's reusable _ButtonGlow")
assert(not cooldownsCode:find("cdInfo.startTime", 1, true)
        and not cooldownsCode:find("cdInfo.duration", 1, true),
    "the cooldown painter must never read schedule fields: secret in combat; the DurationObject sink is the only paint path")
assert(not cooldownsCode:find("GetSafeCooldownTiming", 1, true),
    "no schedule-derived timing helper may return: timing memos stranded in-combat swipes on stale objects")

originalPrint("OK: actionbars_cooldown_charge_cache_test")
