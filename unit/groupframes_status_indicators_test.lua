-- Run from the repository root with Lua 5.1.
local function read(path)
    local file = assert(io.open(path, "rb"))
    local text = file:read("*a")
    file:close()
    return text
end

local root = "QUI_GroupFrames/groupframes/"
local env = setmetatable({}, { __index = _G })
env._G = env
local function loadModule(path, ns, extra)
    return setfenv(assert(loadstring(read(path) .. (extra or ""), "@" .. path)), env)("QUI", ns)
end

local secret, now, combat = {}, 0, false
local timers, hooks, allocations = {}, {}, 0
local hookAttempts, checked = {}, {}
local function restricted()
    local token = {}
    checked[token] = false
    return token
end
local data = {
    party1 = { guid = "A", afk = true, combat = false, objective = 0 },
    raid1 = { guid = "B", afk = false, combat = true, assignment = "MAINTANK", objective = 9 },
    raid2 = { guid = "C", afk = true, combat = false, assignment = "MAINASSIST" },
}
local function noop() end
env.issecretvalue = function(value)
    if checked[value] ~= nil then
        checked[value] = true
        return true
    end
    return value == secret
end
env.GetTime = function() return now end
env.InCombatLockdown = function() return combat end
env.UnitGUID = function(unit) return data[unit].guid end
env.UnitInRaid = function(unit) return data[unit].raid end
env.UnitIsConnected = function(unit) return not data[unit].offline end
env.UnitIsAFK = function(unit) return data[unit].afk end
env.UnitAffectingCombat = function(unit) return data[unit].combat end
env.GetPartyAssignment = function(role, unit) return data[unit].assignment == role end
env.UnitPvpClassification = function(unit) return data[unit].objective end
env.Enum = { PvPUnitClassification = { FlagCarrierHorde = 0, CartRunnerAlliance = 4, AssassinHorde = 5, OrbCarrierOrange = 9 },
    PingSubjectType = { Assist = 1 } }
env.C_Ping = { GetTextureKitForType = function() return "Assist" end }
env.C_Timer = { After = function(delay, fn) timers[#timers + 1] = { when = now + delay, fn = fn } end }
local function advance(t)
    now = t
    while timers[1] and timers[1].when <= now do table.remove(timers, 1).fn() end
end
env.hooksecurefunc = function(object, method, callback)
    hookAttempts[object] = (hookAttempts[object] or 0) + 1
    hooks[object] = hooks[object] or {}
    hooks[object][method] = callback
end
env.CreateFrame = function()
    return {
        events = {}, Show = noop, Hide = noop, SetScript = noop,
        RegisterEvent = function(self, event) self.events[event] = true end,
        UnregisterEvent = function(self, event) self.events[event] = nil end,
    }
end

local function region()
    assert(not combat, "new texture in combat")
    allocations = allocations + 1
    return {
        SetAtlas = function(self, atlas) self.atlas = atlas end,
        SetTexture = function(self, texture) self.texture = texture end,
        SetShown = function(self, shown) self.shown = shown end,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        SetSize = function(self, size) self.size = size end,
        ClearAllPoints = noop,
        SetPoint = function(self, point, _, _, x, y) self.point, self.x, self.y = point, x, y end,
    }
end

local ns = { Addon = {}, QUI_GroupFrameIconLayout = {} }
loadModule("core/defaults.lua", ns)
local db = ns.defaults.profile.quiGroupFrames
local party, raid = db.party.indicators, db.raid.indicators
ns.Helpers = {
    IsSecretValue = env.issecretvalue,
    CreateDBGetter = function() return function() return db end end,
    CreateStateTable = function()
        local state = {}
        return state, function(f) state[f] = state[f] or {}; return state[f] end
    end,
}
loadModule("core/safecall.lua", ns)
loadModule("core/group_frame_order.lua", ns)
loadModule("core/group_frame_chrome.lua", ns)
local chrome = ns.QUI_GroupFrameChrome
local state, listener, dispatch = loadModule(root .. "groupframes.lua", ns, [[
-- Isolate the indicator paths in the real dispatcher.
UpdateHealth, UpdatePower, UpdateConnection = function() end, function() end, function() end
return _state, eventFrame, OnEvent
]])
loadModule(root .. "groupframes_status.lua", ns)
loadModule(root .. "settings/group_frames_preview_driver.lua", ns)
local gf, preview = ns.QUI_GroupFrames, ns.QUI_GroupFramesPreview
local status = gf.Status
gf.initialized, state.cachedModuleEnabled = true, true

local source = { ShowPing = noop, ClearPing = noop }
local owner = { unit = "raid1", pingIconFrame = source }
ns.QUI_GroupFrameBlizzard = { ForEachSuppressedFrame = function(_, callback) callback(owner) end }
state.ConfigureStatusEvents()
assert(not hooks[source], "disabled profile installed an observer")
assert(not state.unitEventActive.PLAYER_FLAGS_CHANGED and not state.unitEventActive.UNIT_CLASSIFICATION_CHANGED)
for _, spec in ipairs(chrome.STATUS_ICONS) do
    assert(party[spec.show] == false and raid[spec.show] == false)
    assert(party[spec.size] == spec.defSize and raid[spec.anchor] == spec.defAnchor)
    assert(preview._ChipEnabledInConfig({ indicators = { [spec.show] = true } }, "indicators"))
    raid[spec.show] = true
end
assert(not party.showCombat, "party and raid must not share settings")
db.enabled, db.raid.enabled = true, false
state.ConfigureStatusEvents()
assert(not status.watchPings and not hooks[source], "disabled raid should not install ping hooks")
assert(not listener.events.PLAYER_ROLES_ASSIGNED and not listener.events.RAID_ROSTER_UPDATE)
assert(not state.unitEventActive.PLAYER_FLAGS_CHANGED and not state.unitEventActive.UNIT_CLASSIFICATION_CHANGED)
db.raid.enabled = true
party.showAFK, party.showPvPObjective = true, true
raid.afkAnchor, raid.afkOffsetX, raid.afkOffsetY, raid.afkSize = "BOTTOMRIGHT", -4, 3, 21
state.ConfigureStatusEvents()
assert(state.unitEventActive.PLAYER_FLAGS_CHANGED and state.unitEventActive.UNIT_CLASSIFICATION_CHANGED)
assert(listener.events.PLAYER_ROLES_ASSIGNED and listener.events.RAID_ROSTER_UPDATE)

local function member(unit, isRaid)
    local f = { _isRaid = isRaid, _quiDecorated = true, _textFrame = { CreateTexture = region },
        healthBar = { ClearAllPoints = noop, SetPoint = noop }, IsShown = function() return true end }
    local ind = isRaid and raid or party
    chrome.PrepareStatusIcons(f, ind)
    chrome.ResizeHealthForPower(f, { indicators = ind, power = { powerBarHeight = 4 } }, true, {})
    gf.SetFrameUnit(f, unit)
    gf.AddFrameToMap(unit, f)
    gf.allFrames[#gf.allFrames + 1] = f
    status.Update(f)
    return f
end

local p, a, b, copy = member("party1", false), member("raid1", true), member("raid2", true), member("raid1", true)
assert(p.afkIcon.shown and p.pvpObjectiveIcon.atlas == "nameplates-icon-flag-horde" and not p.combatIcon)
assert(a.afkIcon.point == "BOTTOMRIGHT" and a.afkIcon.size == 21 and a.afkIcon.x == -4 and a.afkIcon.y == 9)
assert(a.mainTankIcon.shown and not a.mainAssistIcon.shown and b.mainAssistIcon.shown)
assert(a.combatIcon.shown and a.pvpObjectiveIcon.atlas == "nameplates-icon-orb-orange")
assert(not a.pingIcon.shown and not a.afkIcon.shown)
a.roleIcon, a.readyCheckIcon = { shown = true }, { shown = true }

assert(hooks[source] and hooks[source].ShowPing and hooks[source].ClearPing)
status.ObserveCompactFrame(owner)
assert(hookAttempts[source] == 2, "each ping method should be hooked once")
local blocked = { forbidden = true, IsForbidden = function() return true end, ShowPing = noop, ClearPing = noop }
status.ObserveCompactFrame({ unit = "raid1", pingIconFrame = blocked })
assert(not hookAttempts[blocked], "forbidden ping sources must be skipped")
local accessible = { ShowPing = noop, ClearPing = noop }
status.ObserveCompactFrame({ unit = "raid1", IsForbidden = function() return true end, pingIconFrame = accessible })
assert(not hookAttempts[accessible], "forbidden owners must be skipped even when their ping sources are accessible")

local before = allocations
combat = true
local late = { ShowPing = noop, ClearPing = noop }
status.ObserveCompactFrame({ unit = "raid1", pingIconFrame = late })
assert(not hookAttempts[late], "hooking a new ping source must wait for combat to end")
data.raid1.afk = true
dispatch(nil, "PLAYER_FLAGS_CHANGED", "raid1")
assert(a.afkIcon.shown and copy.afkIcon.shown and a.combatIcon.shown)
data.raid1.combat = false
dispatch(nil, "UNIT_FLAGS", "raid1")
assert(a.afkIcon.shown and not a.combatIcon.shown and not copy.combatIcon.shown)
data.raid1.assignment = "MAINASSIST"
dispatch(nil, "PLAYER_ROLES_ASSIGNED")
assert(not a.mainTankIcon.shown and a.mainAssistIcon.shown and a.roleIcon.shown and a.readyCheckIcon.shown)
data.raid1.objective = 4
dispatch(nil, "UNIT_CLASSIFICATION_CHANGED", "raid1")
assert(a.pvpObjectiveIcon.atlas == "nameplates-icon-cart-alliance" and copy.pvpObjectiveIcon.shown)
data.raid1.objective = 5
dispatch(nil, "UNIT_CLASSIFICATION_CHANGED", "raid1")
assert(not a.pvpObjectiveIcon.shown, "bounty is not a carried objective")
data.raid1.afk, data.raid1.combat, data.raid1.objective = restricted(), restricted(), restricted()
local assignments = { MAINTANK = restricted(), MAINASSIST = restricted() }
env.GetPartyAssignment = function(role) return assignments[role] end
status.Update(a)
for _, inspected in pairs(checked) do assert(inspected, "unchecked restricted status") end
assert(not a.afkIcon.shown and not a.combatIcon.shown and not a.mainAssistIcon.shown and not a.pvpObjectiveIcon.shown)
env.UnitPvpClassification = function() error("forbidden object") end
env.GetPartyAssignment = nil
status.Update(a)
assert(not a.mainTankIcon.shown and not a.pvpObjectiveIcon.shown)

local function ping(kit) hooks[source].ShowPing(source, kit) end
ping("Assist")
assert(a.pingIcon.shown and copy.pingIcon.shown and not b.pingIcon.shown and #timers == 1)
advance(3)
ping("Warning")
advance(5)
assert(a.pingIcon.shown and a.pingIcon.atlas == "Ping_Frame_Warning", "first expiry cleared a renewed ping")
owner.unit = "raid2"
ping("Assist")
assert(not a.pingIcon.shown and b.pingIcon.shown)
advance(10)
assert(not b.pingIcon.shown)
ping("Assist")
hooks[source].ClearPing(source)
assert(not b.pingIcon.shown)
data.raid2.guid = secret
ping("Assist")
assert(not b.pingIcon.shown)
data.raid2.guid = "C"
ping(secret)
assert(not b.pingIcon.shown)
ping("Assist")
dispatch(nil, "GROUP_ROSTER_UPDATE")
assert(not b.pingIcon.shown)
ping("Assist")
gf.SetFrameUnit(b, nil)
assert(not b.pingIcon.shown and not b.afkIcon.shown and not b.mainAssistIcon.shown)
ping("Assist")
assert(not b.pingIcon.shown, "stale map entry painted a recycled frame")
assert(a.roleIcon.shown and a.readyCheckIcon.shown and before == allocations)
owner.unit = "party1"
ping("Assist")
assert(not a.pingIcon.shown and not p.pingIcon, "disabled party ping setting ignored")
data.party1.raid = 1
ping("Assist")
assert(not a.pingIcon.shown, "conflicting raid alias must be rejected")
data.party1.guid = "B"
ping("Assist")
assert(a.pingIcon.shown and copy.pingIcon.shown, "readable raid alias was missed")
hooks[source].ClearPing(source)
local late = member("raid2", true)
assert(late._quiStatusPending and not late.afkIcon)
combat = false
status.Update(late)
assert(late.afkIcon.shown and late.afkIcon.y == 9)
data.raid2.offline = true
dispatch(nil, "UNIT_CONNECTION", "raid2")
assert(not late.afkIcon.shown)
status.Disable()
owner.unit = "raid1"
ping("Assist")
assert(not a.pingIcon.shown and not p.afkIcon.shown and a.roleIcon.shown)

local samples = { {}, {}, {}, {}, {} }
preview._AssignSampleFlags(samples, 5, {}, {})
for i = 1, 5 do
    chrome.PrepareStatusIcons(a, raid)
    chrome.PreviewStatusIcons(a, raid, samples[i]._sampleStatus)
    for _, spec in ipairs(chrome.STATUS_ICONS) do
        assert(a[spec.key].shown == (spec.sample == i), spec.key)
    end
end
print("OK: groupframes_status_indicators_test")
