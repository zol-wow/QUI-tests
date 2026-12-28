-- Real profile, pins, import/export, runtime getters and event dispatch.
local env = dofile("tools/_addon_env.lua")
local h = env.BuildHarness()
local ns, db, core = h.ns, h.db, h.QUICore
local p, clone = db.profile, ns.Helpers.DeepCopy
local spec, kind, grouped, raid, key, combat = 1, "none", false, false, false, false
local slot = 1
_G.IsInInstance = function() return kind ~= "none", kind end
_G.IsInGroup = function() return grouped end
_G.IsInRaid = function() return raid end
_G.C_ChallengeMode = { IsChallengeModeActive = function() return key end }
_G.C_SpecializationInfo = {
    GetSpecialization = function() return spec end,
    GetSpecializationInfo = function(index) return index + 70, "Spec " .. index end,
    GetActiveSpecGroup = function() return slot end,
}
_G.UnitClass = function() return "Warrior", "WARRIOR" end
_G.InCombatLockdown = function() return combat end
local timers, events, refreshes = {}, {}, {}
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function Drain()
    while #timers > 0 do table.remove(timers, 1)() end
end
ns.Registry = {
    RefreshByCategories = function(_, categories)
        assert(not combat, "no protected refresh in combat")
        refreshes[#refreshes + 1] = table.concat(categories, ",")
    end,
    RefreshAll = function() end,
}
local function Install(forever)
    ns.Client = { isForever = forever }
    local register = function(_, event) events[event] = true end
    local listener
    _G.CreateFrame = function()
        return {
            RegisterEvent = register, RegisterUnitEvent = register,
            SetScript = function(_, script, fn) assert(script == "OnEvent"); listener = fn end,
        }
    end
    local queue = dofile("tools/_combat_queue.lua")(ns, { createFrame = false })
    function core:RegisterPostInitialize(callback) callback(self) end
    assert(loadfile("core/settings/conditional_overrides.lua"))("QUI", ns)
    return ns.Settings.Overrides, function(event)
        if event == "PLAYER_REGEN_ENABLED" then
            queue.CombatEnd()
            queue.FlushDeferred()
        else
            assert(events[event], event)
            listener(nil, event)
        end
        Drain()
    end
end

local o, Fire = Install(false)
local pins = ns.Settings.Pins
local uf = ns.Helpers.CreateDBGetter("quiUnitFrames", true)
local gf = ns.Helpers.CreateDBGetter("quiGroupFrames", true)
local base = ns.Helpers.CreateDBGetter("quiUnitFrames")
local crosshair = ns.Helpers.CreateDBGetter("crosshair", true)
local function Anchor()
    return o:Anchor("playerFrame", db.profile.frameAnchoring.playerFrame)
end
assert(o:Activity() == "solo" and o:Spec() == "71")
Fire("PLAYER_ENTERING_WORLD")
assert(#refreshes == 0 and not p.conditionalOverrides and uf() == base())
local paths = {
    width = "quiUnitFrames.player.width", name = "quiUnitFrames.player.showName",
    cast = "quiUnitFrames.player.castbar.height", x = "frameAnchoring.playerFrame.offsetX",
    party = "quiGroupFrames.party.layout.spacing", show = "crosshair.enabled",
}
local player, pos = p.quiUnitFrames.player, p.frameAnchoring.playerFrame
player.width, player.showName, player.castbar.height, pos.offsetX = 217, true, 21, -54
p.crosshair.enabled, p.quiGroupFrames.party.layout.spacing = false, 1
local rules = {
    groups = { { name = "Melee", specs = { ["71"] = true, ["72"] = true } } },
    rules = {
        { name = "Damage", enabled = true, group = "Melee", activities = {},
          values = { [paths.width] = 270, [paths.name] = false, [paths.cast] = 30, [paths.x] = 125 } },
        { name = "Small group", enabled = true, activities = { party = true, dungeon = true },
          values = { [paths.party] = 12, [paths.width] = 300, [paths.show] = true } },
        { name = "Key", enabled = true, activities = { mythic = true }, group = "Melee",
          values = { [paths.width] = 400, [paths.x] = 0 } },
    },
}
assert(o:Commit(p, nil, rules))
assert(#refreshes == 1 and uf().player.width == 270 and uf().player.showName == false)
assert(uf().player.castbar.height == 30 and uf().player.castbar == uf().player.castbar)
assert(uf().target == base().target and uf().player.nameFontSize == player.nameFontSize)
assert(Anchor().offsetX == 125 and Anchor().parent == pos.parent and Anchor().offsetY == pos.offsetY)
assert(base().player.width == 217 and pos.offsetX == -54 and player.showName and player.castbar.height == 21)
assert(db.sv.profiles[db:GetCurrentProfile()].quiUnitFrames.player.width == 217)
Fire("GROUP_ROSTER_UPDATE")
assert(#refreshes == 1)
grouped = true
Fire("GROUP_ROSTER_UPDATE")
assert(o.activity == "party" and o.winners[paths.width] == 2 and o.matches[1])
assert(uf().player.width == 300 and not uf().player.showName and crosshair().enabled)
assert(gf().party.layout.spacing == 12 and p.quiGroupFrames.party.layout.spacing == 1)
local moved = clone(rules)
moved.rules[1], moved.rules[2] = moved.rules[2], moved.rules[1]
assert(o:Commit(p, rules, moved))
assert(uf().player.width == 270 and crosshair().enabled, "reorder must affect only conflicting values")
local disabled = clone(moved)
disabled.rules[2].enabled = false
assert(o:Commit(p, moved, disabled))
assert(uf().player.width == 300 and uf().player.showName and Anchor().offsetX == -54)
assert(o:Commit(p, disabled, rules))
local updated = clone(player.castbar)
updated.height, updated.fontSize = 17, 15
player.castbar = updated
assert(uf().player.castbar.height == 30 and uf().player.castbar.fontSize == 15)
raid = true
Fire("GROUP_ROSTER_UPDATE")
assert(o.activity == "raid" and uf().player.width == 270 and not crosshair().enabled)
for instance, expected in pairs({ arena = "arena", raid = "raid", pvp = "battleground", party = "dungeon" }) do
    kind = instance
    Fire("ZONE_CHANGED_NEW_AREA")
    assert(o.activity == expected)
end
kind, key = "party", true
Fire("CHALLENGE_MODE_START")
assert(o.activity == "mythic" and uf().player.width == 400 and Anchor().offsetX == 0)
spec = 2
Fire("PLAYER_SPECIALIZATION_CHANGED")
assert(uf().player.width == 400)
-- Only the newest state survives combat. Normal edits are always to base.
combat, key = true, false
Fire("CHALLENGE_MODE_COMPLETED")
assert(o.pending and uf().player.width == 400 and not o:Commit(p, rules, {}))
spec = 3
Fire("PLAYER_SPECIALIZATION_CHANGED")
base().player.width, pos.offsetX = 235, 70
kind, combat = "arena", false
Fire("PLAYER_REGEN_ENABLED")
assert(uf().player.width == 235 and uf().player.showName and Anchor().offsetX == 70)
assert(uf() == base() and not o.pending and uf().player.castbar.height == 17)
kind, spec, key = "party", 1, true
Fire("CHALLENGE_MODE_START")
o:SetLayoutMode(true)
assert(Anchor() == pos and uf() == base() and not o:Commit(p, rules, {}))
pos.offsetX = 77
o:SetLayoutMode(false)
assert(Anchor().offsetX == 0 and pos.offsetX == 77)

-- Unknown inputs cannot satisfy an activity filter or an unknown spec.
key = env.MakeSecret()
Fire("CHALLENGE_MODE_RESET")
assert(not o.activity and uf().player.width == 270)
spec = env.MakeSecret()
Fire("PLAYER_SPECIALIZATION_CHANGED")
assert(not o.spec and uf() == base())
kind = "scenario"
assert(not o:Activity())
kind, grouped = "none", env.MakeSecret()
assert(not o:Activity())
kind, spec, key = "party", 1, false
Fire("PLAYER_ENTERING_WORLD")
assert(uf().player.width == 300 and gf().party.layout.spacing == 12)
assert(pins:Pin(paths.width, { value = player.width, kind = "slider" }, db))
Drain()
assert(uf().player.width == 235 and not o.winners[paths.width])
assert(pins:Unpin(paths.width, db))
Drain()
assert(uf().player.width == 300)
assert(core:PinCurrentProfileSelection("groupFrames"))
Drain()
assert(gf().party.layout.spacing == 1)
assert(core:UnpinProfileSelection("groupFrames"))
Drain()
assert(gf().party.layout.spacing == 12)

local function Decode(encoded)
    local deflate = LibStub("LibDeflate")
    local bytes = deflate:DecodeForPrint(encoded:gsub("^QUI1:", ""))
    local ok, payload = LibStub("AceSerializer-3.0"):Deserialize(deflate:DecompressDeflate(bytes))
    assert(ok)
    return payload
end
local full = core:ExportProfileToString()
local snapshot = Decode(full)
assert(snapshot.quiUnitFrames.player.width == 235 and snapshot.frameAnchoring.playerFrame.offsetX == 77)
assert(snapshot.conditionalOverrides.rules[2].values[paths.width] == 300)
local selective = Decode(core:ExportProfileSelectionToString({ "unitFrames", "layout" }))
assert(not selective.conditionalOverrides and selective.quiUnitFrames.player.width == 235)
assert(selective.frameAnchoring.playerFrame.offsetX == 77)
local overrideOnly = core:ExportProfileSelectionToString({ "overrides" })
assert(Decode(overrideOnly).conditionalOverrides.groups[1].specs["71"])
assert(o:Commit(p, rules, {}) and uf() == base() and pos.offsetX == 77)
assert(core:ImportProfileSelectionFromString(overrideOnly, { "overrides" }))
assert(uf().player.width == 300 and base().player.width == 235)
local saved = p.conditionalOverrides
core._parkedProfileChange = {}
assert(not o:Commit(p, saved, {}))
core._parkedProfileChange = nil
local malformed = clone(saved)
malformed.rules[1].name = "|Hinvalid|h"
assert(not o:Validate(malformed))
malformed = clone(saved)
malformed.rules[10] = malformed.rules[1]
assert(not o:Validate(malformed))
malformed = clone(saved)
malformed.rules[1].unexpected = true
assert(not o:Validate(malformed))
db.profiles.Malformed = { conditionalOverrides = malformed }
assert(not core:CopyProfileSelection("Malformed", { "overrides" }))
assert(p.conditionalOverrides == saved and uf().player.width == 300)
for _, bad in ipairs({
    { [paths.width] = 1e99 }, { [paths.show] = "false" }, { ["general.uiScale"] = 1 },
    { [paths.width] = 0/0 }, { ["frameAnchoring.playerFrame.parent"] = "playerFrame" },
}) do
    local candidate = clone(saved)
    candidate.rules[1].values = bad
    assert(not o:Commit(p, saved, candidate))
    assert(not core:ImportProfileFromValidatedPayload({ conditionalOverrides = candidate }, "Invalid"))
    assert(db.profile == p and p.conditionalOverrides == saved and db:GetCurrentProfile() ~= "Invalid")
end
local broken = clone(saved)
broken.groups = {}
assert(not o:Validate(broken))
broken = clone(saved)
broken.rules[1].activities = {}
broken.rules[1].group = nil
assert(not o:Validate(broken))
assert(not o:Commit(p, rules, {}), "stale editor must fail")
assert(core:ImportProfileFromString(full))
assert(uf().player.width == 300 and Anchor().offsetX == 125 and base().player.width == 235)

-- AceDB swaps/copies/resets the profile before the normal profile refresh.
local old = db:GetCurrentProfile()
db:SetProfile("Another")
o:Refresh(true)
assert(not o.winners[paths.width] and uf() == base())
assert(not o:Commit(p, p.conditionalOverrides, {}))
db:CopyProfile(old)
o:Refresh(true)
assert(uf().player.width == 300)
db:ResetProfile()
o:Refresh(true)
assert(uf() == base() and not db.profile.conditionalOverrides)
db:SetProfile(old)
o:Refresh(true)
assert(uf().player.width == 300 and base().player.width == 235)

-- A profile refresh in combat sees the new base until the next resolve.
-- Even identical rules must repaint every affected category after combat.
db.profiles.CombatCopy = clone(db.profile)
db.profiles.CombatCopy.quiUnitFrames.player.width = 191
local count = #refreshes
combat = true
db:SetProfile("CombatCopy")
o:Refresh(true)
assert(uf().player.width == 191 and not crosshair().enabled and #refreshes == count)
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(uf().player.width == 300 and crosshair().enabled)
assert(#refreshes == count + 1, "identical overrides must repaint after a deferred profile switch")
for _, category in ipairs({ "unitFrames", "groupFrames", "castBars", "layout" }) do
    assert(refreshes[#refreshes]:find(category, 1, true), "missing post-combat refresh for " .. category)
end
Fire("GROUP_ROSTER_UPDATE")
assert(#refreshes == count + 1, "unchanged context should not keep refreshing")
db:SetProfile(old)
o:Refresh(true)

events = {}
local forever, Swap = Install(true)
assert(not events.PLAYER_SPECIALIZATION_CHANGED and not events.CHALLENGE_MODE_START)
assert(forever:Spec() == "WARRIOR:1" and forever:Activity() == "dungeon")
local group = clone(rules)
group.groups[1].specs = { ["WARRIOR:2"] = true }
kind = "arena"
assert(forever:Commit(db.profile, db.profile.conditionalOverrides, group))
assert(uf().player.width == 235)
slot = 2
Swap("ACTIVE_TALENT_GROUP_CHANGED")
assert(uf().player.width == 270)
_G.UnitClass = function() return "Mage", "MAGE" end
Swap("PLAYER_ENTERING_WORLD")
assert(uf().player.width == 235)
print("PASS conditional overrides")
