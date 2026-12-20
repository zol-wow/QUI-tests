local h = dofile("tools/_addon_env.lua").BuildHarness({ noSeed = true })
local core, db = h.QUICore, h.db
local settings = db.char.loadouts
assert(not settings.autoGear and not settings.autoTalents)
assert(not next(settings.rules) and not next(settings.preferredGroups))
local original = db:GetCurrentProfile()
local full = core:ExportProfileToString()
local qol = assert(core:ExportProfileSelectionToString({ "qol" }))
settings.rules["101/party"] = { gear = { id = 0, name = "Local" }, build = { id = 52, name = "Specific" } }
settings.preferredGroups.raid = 2
settings.autoGear, settings.autoTalents = true, true
assert(core:ExportProfileToString() == full, "full profile shares no local IDs or permissions")
assert(core:ExportProfileSelectionToString({ "qol" }) == qol, "selective exports must be character independent")
db:SetProfile("Another")
db:CopyProfile(original)
assert(core:ImportProfileSelectionFromString(qol, { "qol" }))
assert(core:ImportProfileFromString(full))
db:ResetProfile()
assert(db.char.loadouts == settings and settings.autoGear and settings.autoTalents)
assert(settings.rules["101/party"].gear.id == 0 and settings.preferredGroups.raid == 2)
assert(not db.profile.loadouts and not db.profile.general.loadouts)
local cache = dofile("tests/helpers/search_cache.lua")()
local labels = {}
for _, entry in ipairs(cache.settings) do
    if entry.featureId == "loadouts" then
        assert(entry.tileId == "qol" and entry.subPageIndex == 15)
        assert(not (entry.widgetDescriptor and entry.widgetDescriptor.dbPath),
            "search must route to live character settings")
        labels[entry.label] = true
    end
end
for _, label in ipairs({ "Talent Build", "Equipment Set", "Auto Gear", "Auto Talents", "Apply Loadout" }) do
    assert(labels[label], "missing loadout search result " .. label)
end
print("OK: loadout profiles and search")
