local harness = dofile("tools/_addon_env.lua").BuildHarness({ noSeed = true })
local core, db = harness.QUICore, harness.db
local source = db:GetCurrentProfile()
local cfg = db.profile.general.groupFinder
assert(not cfg.enabled and not cfg.quickSignup and not cfg.review and not cfg.privacy)
assert(cfg.expression == "" and cfg.note1 == "" and cfg.staleSeconds == 60)
cfg.enabled, cfg.privacy, cfg.quickSignup = true, true, true
cfg.expression, cfg.maxAge, cfg.note1 = "not warrior and rating >= 2000", 5, "Can heal"
local text = assert(core:ExportProfileSelectionToString({ "qol" }))
db:SetProfile("Finder test")
assert(not db.profile.general.groupFinder.enabled)
db.profile.general.skinReadyCheck = false
assert(core:ImportProfileSelectionFromString(text, { "qol" }))
local copy = db.profile.general.groupFinder
assert(copy.privacy and copy.enabled and copy.quickSignup)
assert(copy.expression == cfg.expression and copy.note1 == "Can heal" and copy.maxAge == 5)
assert(not db.profile.general.skinReadyCheck)
db:ResetProfile()
assert(not db.profile.general.groupFinder.enabled and db.profile.general.groupFinder.note1 == "")
db:SetProfile(source)
assert(db.profile.general.groupFinder.enabled and db.profile.general.groupFinder.note1 == "Can heal")
print("OK: group_finder_profile_test")
