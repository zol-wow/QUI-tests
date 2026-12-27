-- Run from the QUI root with Lua 5.1. Exercise both live modules including the
-- delayed first/verify reads, per-subscriber deduplication and marker pool.
local secrets = dofile("tests/helpers/secret_sentinel.lua")
local previous = secrets.InstallSecretStub()
local secret = secrets.MakeSecretSentinel()
local now, combat, raid, casting, display = 0, false, false, false, true
local caster = "nameplate1"
local target = caster .. "target"
local units = { party1 = { "DRUID", "HEALER", "Tauren", 2 } }
local member, identity, comparable, restricted = true, nil, true, false
local comparisons, classReads = 0, 0
local roots, frames = {}, {}
local function noop() end
local methods = {
    SetScript = function(self, script, fn) self.scripts[script] = fn end,
    SetCooldown = function(self, start, duration)
        self._start, self._duration = start, duration
    end,
    IsShown = function(self) return self.shown end,
    Hide = function(self) self.shown = false end,
    Show = function(self) self.shown = true end,
    GetParent = function(self) return self.parent end,
    GetFrameLevel = function() return 1 end,
    CreateTexture = function() return { SetAllPoints = noop, SetTexCoord = noop, SetTexture = noop } end,
}
local mt = { __index = function(_, k)
    if k:sub(1, 1) ~= "_" then return methods[k] or noop end
end }
local function frame(parent)
    local f = setmetatable({ parent = parent, shown = true, scripts = {}, children = {} }, mt)
    if parent then parent.children[#parent.children + 1] = f end
    return f
end
for _, unit in ipairs({ "party1", "party2", "raid1", "raid2" }) do
    frames[unit] = { frame() }
end

local ns = {
    Helpers = {
        IsSecretValue = issecretvalue,
        CreateDBGetter = function() return function() return { enabled = true } end end,
    },
    QUI_GroupFrames = { unitFrameMap = frames },
}
local env = setmetatable({
    CreateFrame = function(_, _, parent)
        assert(not combat, "should reuse prepared markers in combat")
        local f = frame(parent)
        if not parent then roots[#roots + 1] = f end
        return f
    end,
    wipe = function(t) for k in pairs(t) do t[k] = nil end end,
    GetTime = function() return now end,
    InCombatLockdown = function() return combat end,
    IsInGroup = function() return true end,
    IsInRaid = function() return raid end,
    UnitExists = function(u) return units[u] ~= nil end,
    UnitClass = function(u)
        if u == target then classReads = classReads + 1 end
        return nil, units[u][1]
    end,
    UnitGroupRolesAssigned = function(u) return units[u][2] end,
    UnitRace = function(u) return nil, units[u][3] end,
    UnitSex = function(u) return units[u][4] end,
    UnitInAnyGroup = function() return member end,
    C_Secrets = {
        CanCompareUnitTokens = function() return comparable end,
        ShouldUnitComparisonBeSecret = function() return restricted end,
    },
    UnitIsUnit = function(a, b)
        comparisons = comparisons + 1
        if not identity then return secret end
        return (a == target and b == identity) or (b == target and a == identity)
    end,
    UnitShouldDisplaySpellTargetName = function() return display end,
    UnitCanAttack = function() return true end,
    UnitCastingInfo = function()
        if casting then return "Bolt", nil, 1, 100000, 104000 end
    end,
    UnitChannelInfo = noop,
}, { __index = _G })
env._G = env
dofile("tools/_combat_queue.lua")(ns, { env = env, createFrame = false })
for _, path in ipairs({
    "core/safecall.lua",
    "core/incoming_casts.lua",
    "QUI_GroupFrames/groupframes/groupframes_targeted_spells.lua",
}) do
    setfenv(assert(secrets.LoadInstrumented(path)), env)("QUI", ns)
end

local engine, group = roots[1], roots[2]
local function fire(event) engine.scripts.OnEvent(engine, event, caster) end
local function read(delay)
    now = now + delay
    assert(engine.scripts.OnUpdate, "missing queued read")(engine)
end
local function expect(expected, label)
    for unit, list in pairs(frames) do
        local count = 0
        for _, marker in ipairs(list[1].children) do
            if marker.shown then
                count = count + 1
                assert(marker._targetedCaster == caster and marker._cooldown.shown, label)
                assert(marker._cooldown._start == 100 and marker._cooldown._duration == 4,
                    "cast timestamps must reach the cooldown in seconds")
            else
                assert(not marker._targetedCaster, label)
            end
        end
        assert(count == (unit == expected and 1 or 0), label .. " on " .. unit)
    end
end
local function verify(expected, label)
    read(0.16)
    expect(expected, label)
    assert(not engine.scripts.OnUpdate, "verify should drain queue")
end
local function change(data, expected, label)
    units[target] = data
    fire("UNIT_TARGET")
    expect(nil, "clear before delayed retarget")
    read(0.06)
    expect(expected, label)
    verify(expected, label)
end

local shows, updates, hides, otherHides = 0, 0, 0, 0
local otherTarget = "player"
group.scripts.OnEvent(group, "PLAYER_LOGIN")
assert(ns.IncomingCasts.Subscribe("personal", {
    allCasts = true,
    onShow = function() shows = shows + 1 end,
    onUpdate = function() updates = updates + 1 end,
    onHide = function() hides = hides + 1 end,
}))
assert(ns.IncomingCasts.Subscribe("other", {
    resolveTarget = function() return otherTarget end,
    onShow = noop,
    onHide = function() otherHides = otherHides + 1 end,
}))
combat = true
fire("NAME_PLATE_UNIT_ADDED")
casting, units[target] = true, units.party1
fire("UNIT_SPELLCAST_START")
read(0.11)
expect("party1", "unique match")
otherTarget, units[target] = nil, { secret }
verify("party1", "unreadable verification keeps the current verdict")

units[target] = units.party1
fire("UNIT_TARGET")
read(0.06)
expect("party1", "first read")
units[target] = { "DRUID", "TANK", "Tauren", 2 }
verify(nil, "contradictory verification invalidates the first read")
change({ "DRUID", "TANK", "Tauren", 2 }, nil, "unique role conflict")
change({ "DRUID", "HEALER", "NightElf", 2 }, nil, "unique race conflict")
change({ "DRUID", "HEALER", "Tauren", 3 }, nil, "unique sex conflict")
change({ "DRUID", "NONE", secret, secret }, "party1", "unavailable optional details")
change({ "DRUID", "NONE", "", 1 }, "party1", "unknown sex and race")
change({ "MAGE" }, nil, "no matching class")
change(units.party1, "party1", "restore matching target")
change({ secret }, nil, "unreadable retarget clears old marker")
member = false
change(units.party1, nil, "nonmember with identical attributes")
member, identity = secret, "outside"
change(units.party1, nil, "readable negative comparison")
identity = nil

units.party2 = { "DRUID", "TANK", "NightElf", 3 }
group.scripts.OnEvent(group, "GROUP_ROSTER_UPDATE")
change(units.party1, "party1", "disambiguate by role")
change(units.party2, "party2", "actual mid-cast move")
change({ "DRUID", "NONE" }, nil, "ambiguous retarget")
change({ "DRUID", "DAMAGER", "Tauren", 2 }, nil, "no matching role despite matching race")
change({ "DRUID", "HEALER", "NightElf", 3 }, nil, "late contradiction after narrowing")
units.party2 = { secret, "HEALER", "Tauren", 2 }
group.scripts.OnEvent(group, "GROUP_ROSTER_UPDATE")
change(units.party1, nil, "unknown roster class cannot disprove a candidate")
identity = "party2"
change({ secret }, "party2", "direct identity despite unreadable class")
identity = nil
units.party2 = { "DRUID", secret, "Tauren", 2 }
group.scripts.OnEvent(group, "PLAYER_ROLES_ASSIGNED")
change(units.party1, nil, "unknown roster role cannot disprove a candidate")
identity = "party2"
change(units.party1, "party2", "direct identity disambiguates")
local before = comparisons
comparable = false
change(units.party1, nil, "forbidden comparison")
comparable, restricted = true, true
change(units.party1, nil, "restricted comparison")
assert(comparisons == before, "must skip forbidden and secret comparisons")
restricted, identity = false, nil

raid, units.raid1, units.raid2 = true, units.party1, { "DRUID", "TANK", "Tauren", 2 }
group.scripts.OnEvent(group, "GROUP_ROSTER_UPDATE")
change(units.raid1, "raid1", "raid healer")
local reads = classReads
display = false
change(units.raid2, nil, "display gate blocks a retarget")
assert(classReads == reads, "gated target attributes must not be read")
display = true
change(units.raid1, "raid1", "reacquire same raid frame")
assert(shows == 1 and updates > 0 and hides == 0 and otherHides == 0, "other subscriptions disturbed")
fire("UNIT_TARGET")
fire("UNIT_SPELLCAST_STOP")
expect(nil, "stop cancels queued retarget")
assert(not engine.scripts.OnUpdate and hides == 1 and otherHides == 1, "cast cleanup")
fire("UNIT_SPELLCAST_START")
read(0.11)
expect("raid1", "fresh cast")
fire("NAME_PLATE_UNIT_REMOVED")
expect(nil, "plate cleanup")
assert(not engine.scripts.OnUpdate and hides == 2 and otherHides == 1, "plate cleanup count")
secrets.RestoreSecretStub(previous)
print("OK: groupframes_targeted_spells_test")
