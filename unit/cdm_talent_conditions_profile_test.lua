local env = dofile("tools/_addon_env.lua")
local h = env.BuildHarness({ noSeed = true })
local core = h.QUICore
local db = core.db.profile.ncdm
db.essential.ownedSpells = {
    { id = 100, type = "spell", row = 2,
      talentConditions = { [101] = true, [102] = false },
      quiAlerts = { available = { enabled = true, mode = "tts", text = "Ready" } } },
}
db.essential.spellOverrides = { [100] = { sizeOverride = 44 } }
db.utility.ownedSpells = { { id = 100, type = "spell", talentConditions = { [101] = false } } }
local full = core:ExportProfileToString()
local essential = assert(core:ExportProfileSelectionToString({ "cdmEssential" }))
local function CheckEssential()
    local imported = core.db.profile.ncdm.essential
    local entry = imported.ownedSpells[1]
    assert(entry.talentConditions[101] == true and entry.talentConditions[102] == false)
    assert(entry.row == 2 and entry.quiAlerts.available.text == "Ready")
    assert(imported.spellOverrides[100].sizeOverride == 44)
end

db.essential.ownedSpells = {}
db.utility.ownedSpells = {}
assert(core:ImportProfileSelectionFromString(essential, { "cdmEssential" }))
CheckEssential()
assert(#core.db.profile.ncdm.utility.ownedSpells == 0)
core.db.profile.ncdm.essential.ownedSpells[1].talentConditions = nil
assert(core:ImportProfileFromString(full))
CheckEssential()
assert(core.db.profile.ncdm.utility.ownedSpells[1].talentConditions[101] == false)

print("OK: cdm_talent_conditions_profile_test")
