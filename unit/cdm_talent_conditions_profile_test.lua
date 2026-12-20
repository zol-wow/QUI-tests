-- Real profile serialization, CDM import resnapshot, saved spec and runtime list.
local env = dofile("tools/_addon_env.lua")
_G.C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function() return 64 end,
}
local h = env.BuildHarness({ noSeed = true })
local core, ns = h.QUICore, h.ns
local ready = true
_G.InCombatLockdown = function() return false end
_G.C_Timer = { After = function() end }
_G.CopyTable = function(t)
    local result = {}
    for k, v in pairs(t) do result[k] = type(v) == "table" and CopyTable(v) or v end
    return result
end
_G.IsSpellKnown = function(id) return id == 100 or id == 200 or id == 300 or id == 401 end
_G.C_Spell = {
    GetOverrideSpell = function(id) return id == 400 and 401 or id end,
    GetBaseSpell = function(id) return id == 401 and 400 or id end,
}
_G.C_ClassTalents = { GetActiveConfigID = function() return 1 end }
_G.C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 1 } } end,
    GetTreeNodes = function() return { 1 } end,
    GetNodeInfo = function()
        return { activeRank = 1, activeEntry = { entryID = 101 }, entryIDs = { 101, 102 } }
    end,
    GetEntryInfo = function(_, id) return { definitionID = id } end,
    GetDefinitionInfo = function(id) return { spellID = id } end,
}
_G.C_CooldownViewer = {
    IsCooldownViewerAvailable = function() return ready end,
    GetCooldownViewerCategorySet = function(category)
        if category == 0 then return { 1, 2, 3, 5 } end
        if category == 1 then return { 4 } end
        return {}
    end,
    GetCooldownViewerCooldownInfo = function(id)
        if id == 1 then return { equipSlot = 100, isKnown = true } end
        if id == 5 then return { spellID = 400, overrideSpellID = 401, isKnown = true } end
        return { spellID = id == 2 and 200 or 100, isKnown = true }
    end,
}

local function Client(version, interface)
    _G.GetBuildInfo = function() return version, "69893", "", interface end
    env.LoadAddonFile("core/client.lua", "QUI", ns)
end
Client("12.1.7", 120107)
dofile("tests/helpers/load_cdm_spelldata_runtime.lua")(ns)
for _, name in ipairs({ "cdm_catalog", "cdm_sources", "cdm_talent_conditions", "cdm_spelldata", "cdm_containers" }) do
    env.LoadAddonFile("QUI_CDM/cdm/" .. name .. ".lua", "QUI", ns)
end
-- Exercise the normal login save/restore without starting the frame renderer.
local function Upvalue(fn, name)
    for i = 1, 60 do
        local key, value = debug.getupvalue(fn, i)
        if key == name then return value end
    end
    error(name)
end
local engine = Upvalue(ns.CDMProvider.InitializeEngine, "ownedEngine")
local initSpec = Upvalue(engine.Initialize, "InitSpecTracking")

local db = core.db.profile.ncdm
db.essential.ownedSpells = {
    { id = 100, type = "spell", row = 2,
      talentConditions = { [101] = true, [102] = false },
      quiAlerts = { available = { enabled = true, mode = "tts", text = "Ready" } } },
    { id = 300, type = "spell", talentConditions = { [101] = false } },
    { id = 301, type = "spell", talentConditions = { [102] = true } },
    { id = 400, type = "spell", source = "blizzardCDM", talentConditions = { [101] = false } },
    { id = 999, type = "spell", source = "blizzardCDM", talentConditions = { [101] = true } },
}
db.essential.spellOverrides = { [100] = { sizeOverride = 44 } }
db.utility.ownedSpells = { { id = 100, type = "spell", talentConditions = { [101] = false } } }
local full = core:ExportProfileToString()
local essential = assert(core:ExportProfileSelectionToString({ "cdmEssential" }))
local utility = assert(core:ExportProfileSelectionToString({ "cdmUtility" }))
local theme = assert(core:ExportProfileSelectionToString({ "theme" }))

local function CheckEssential(imported)
    local spells = {}
    for _, entry in ipairs(imported.ownedSpells) do
        if entry.type == "spell" then
            assert(not spells[entry.id], "duplicate imported spell")
            spells[entry.id] = entry
        else
            assert(entry.type == "slot" and not entry.talentConditions, "rules cannot cross entry types")
        end
    end
    local entry = assert(spells[100])
    assert(entry.talentConditions and entry.talentConditions[101] == true and entry.talentConditions[102] == false)
    assert(entry.row == 2 and entry.quiAlerts.available.text == "Ready")
    assert(spells[300].talentConditions[101] == false, "keep a known manually added spell")
    assert(spells[301].talentConditions[102], "an unready spellbook must not erase a manual talent spell")
    assert(not spells[999] and spells[200] and not spells[200].talentConditions, "reseed native spells for this player")
    assert(not spells[400] and spells[401].talentConditions[101] == false, "a converted slot must not bypass the rule")
    assert(#imported.ownedSpells == 6)
end

db._lastSpecID = 64
db.essential.ownedSpells = { { id = 200, type = "spell" } }
db.utility.ownedSpells = {}
assert(initSpec())
db.essential.ownedSpells = {}
assert(core:ImportProfileSelectionFromString(essential, { "cdmEssential" }))
CheckEssential(db.essential)
assert(db.essential.spellOverrides[100].sizeOverride == 44)
assert(#db.utility.ownedSpells == 0, "selecting Essential must not seed Utility")
local untouched = db.essential.ownedSpells
assert(core:ImportProfileSelectionFromString(utility, { "cdmUtility" }))
assert(core:ImportProfileSelectionFromString(theme, { "theme" }))
assert(db.essential.ownedSpells == untouched and db.utility.ownedSpells[1].talentConditions[101] == false)
db.essential.ownedSpells = {}
assert(core:ImportProfileSelectionFromString(full, { "cdm" }))
CheckEssential(core.db.profile.ncdm.essential)
db = core.db.profile.ncdm

-- Import into another client, then check the live and durable copies independently.
Client("1.60.1", 16001)
assert(ns.Client.isForever)
db.essential.ownedSpells = { { id = 200, type = "spell" } }
db.utility.ownedSpells = {}
ns.CDMContainers.SaveActiveSpecProfile()
assert(core:ImportProfileFromString(full))
db = core.db.profile.ncdm
CheckEssential(db.essential)
assert(db.essential.spellOverrides[100].sizeOverride == 44)
assert(db.utility.ownedSpells[1].talentConditions[101] == false)
local list = ns.CDMSpellData:BuildSpellListFromOwned("essential")
assert(#list == 3 and #ns.CDMSpellData:BuildSpellListFromOwned("utility") == 0)
db.utility.ownedSpells[1].talentConditions[101] = true
db.essential.ownedSpells = {}
assert(initSpec())
assert(db.utility.ownedSpells[1].talentConditions[101] == false)
CheckEssential(db.essential)

ready = false
assert(core:ImportProfileSelectionFromString(utility, { "cdmUtility" }))
assert(db.utility.ownedSpells[1].talentConditions[101] == false, "an unavailable viewer cannot erase rules")
ready = true
assert(ns.CDMSpellData:SnapshotBlizzardCDM("utility"))
assert(db.utility.ownedSpells[1].source == "blizzardCDM" and db.utility.ownedSpells[1].talentConditions[101] == false)
assert(ns.CDMSpellData:ResnapshotFromBlizzard("utility"))
assert(not db.utility.ownedSpells[1].talentConditions, "explicit reset must still clear rules")

print("OK: cdm_talent_conditions_profile_test")
