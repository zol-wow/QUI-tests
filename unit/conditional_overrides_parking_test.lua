-- Drive the actual profile parking, anchor and action bar save paths.
local h = dofile("tools/_addon_env.lua").BuildHarness({ noSeed = true })
local ns, db, core = h.ns, h.db, h.QUICore
local overrides, inKey = ns.Settings.Overrides, true
local function Noop() end
local function Frame()
    return {
        SetScript = function(self, name, fn) self[name] = fn end,
        RegisterEvent = Noop, UnregisterAllEvents = Noop, HookScript = Noop, Show = Noop, Hide = Noop,
        GetObjectType = function() return "Frame" end,
        GetNumPoints = function(self) return self.point and 1 or 0 end,
        GetPoint = function(self) if self.point then return unpack(self.point) end end,
        SetPoint = function(self, ...) self.point = { ... } end,
        ClearAllPoints = function(self) self.point = nil end,
        GetEffectiveScale = function() return 1 end,
    }
end
_G.UIParent, _G.CreateFrame = Frame(), Frame
_G.UIParent.GetScale, _G.UIParent.SetScale = _G.UIParent.GetEffectiveScale, Noop
_G.GetScreenWidth = function() return 1280 end
_G.GetScreenHeight = function() return 768 end
_G.GetPhysicalScreenSize = function() return 1280, 768 end
_G.C_Timer = { After = Noop }
_G.hooksecurefunc = Noop
_G.InCombatLockdown = function() return false end
_G.IsInInstance = function() return true, "party" end
_G.C_ChallengeMode = { IsChallengeModeActive = function() return inKey end }
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
h.QUI.NewModule = function() return core end
assert(loadfile("core/main.lua"))("QUI", ns)
assert(loadfile("core/scaling.lua"))("QUI", ns)
core.UpdatePowerBar, core.UpdateSecondaryPowerBar = Noop, Noop
db.RegisterCallback(core, "OnProfileCopied", "OnProfileChanged")
db.RegisterCallback(core, "OnProfileReset", "OnProfileChanged")
assert(loadfile("modules/layout/anchoring.lua"))("QUI", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_env.lua"))("QUI_ActionBars", ns)
local env, container = ns.ActionBarsEnv, Frame()
ns.ActionBarsOwned = { containers = { bar3 = container }, editOverlays = {} }
env.ActionBarsOwned, env.ALL_MANAGED_BAR_KEYS = ns.ActionBarsOwned, { "bar3" }
env.Helpers, env.GetCore = ns.Helpers, ns.Helpers.GetCore
assert(loadfile("QUI_ActionBars/actionbars/actionbars_layout.lua"))("QUI_ActionBars", ns)
assert(loadfile("QUI_ActionBars/actionbars/actionbars_editmode.lua"))("QUI_ActionBars", ns)
env.LayoutNativeButtons, env.SetupOwnedBarMouseover = Noop, Noop

local profile = db.profile
local rules = {
    groups = {},
    rules = {
        { name = "Key", enabled = true, activities = { mythic = true },
          values = { ["frameAnchoring.bar3.offsetX"] = 250, ["crosshair.size"] = 40 } },
    },
}
local crosshair = ns.Helpers.CreateDBGetter("crosshair", true)
local copied = ns.Helpers.DeepCopy(rules)
copied.rules[1].activities = { dungeon = true }
copied.rules[1].values["frameAnchoring.bar3.offsetX"] = -120
db.profiles.Source = { frameAnchoring = { bar3 = { offsetX = 83 } }, conditionalOverrides = copied }
for _, event in ipairs({ "OnProfileReset", "OnProfileCopied" }) do
    inKey = true
    assert(overrides:Commit(profile, nil, rules))
    _G.QUI_ApplyFrameAnchor("bar3")
    assert(container.point[4] == 250 and crosshair().size == 40)
    if event == "OnProfileReset" then db:ResetProfile() else db:CopyProfile("Source") end
    local parked = assert(core._parkedProfileChange)
    assert(parked.event == event and db.profile == profile)
    local base = profile.frameAnchoring.bar3
    local expected = event == "OnProfileReset" and 0 or 83
    assert(base.offsetX == expected)
    overrides:SetLayoutMode(true)
    env.OnEditModeExit()
    assert(base.offsetX == expected, event .. " saved a temporary offset into the profile")
    assert(container.point[4] == expected and crosshair() == profile.crosshair)
    overrides:SetLayoutMode(false)
    assert(core._parkedProfileChange == parked and not overrides.tree)
    inKey = false
    core._challengeParkWatcher:OnEvent("CHALLENGE_MODE_COMPLETED")
    assert(not core._parkedProfileChange)
    _G.QUI_ApplyFrameAnchor("bar3")
    assert(container.point[4] == (event == "OnProfileReset" and 0 or -120))
    assert(profile.frameAnchoring.bar3.offsetX == expected)
end
print("PASS parked profile layout saves")
