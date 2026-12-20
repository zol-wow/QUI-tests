-- Real registry and layout paths, with a frame that records its final point.
local h = dofile("tools/_addon_env.lua").BuildHarness({ noSeed = true })
local ns, profile = h.ns, h.db.profile
local overrides = ns.Settings.Overrides
local combat, solo = false, true
local function Noop() end
local function Frame()
    return {
        SetScript = Noop, RegisterEvent = Noop, UnregisterEvent = Noop, HookScript = Noop, Show = Noop, Hide = Noop,
        GetObjectType = function() return "Frame" end,
        GetNumPoints = function(self) return self.point and 1 or 0 end,
        GetPoint = function(self) if self.point then return unpack(self.point) end end,
        SetPoint = function(self, ...) assert(not combat); self.point = { ... } end,
        ClearAllPoints = function(self) assert(not combat); self.point = nil end,
        GetWidth = function() return 500 end, GetHeight = function() return 200 end,
        GetEffectiveScale = function() return 1 end,
        IsShown = function() return true end, GetAlpha = function() return 1 end,
    }
end
local frame, lines = Frame(), {}
function frame:CreateTexture()
    local line = Frame()
    line.SetColorTexture = Noop
    line.SetSize = function(self, width) self.width = width end
    lines[#lines + 1] = line
    return line
end
frame.SetSize, frame.SetFrameStrata = Noop, Noop
function frame:Show() self.visible = true end
function frame:Hide() self.visible = false end
_G.UIParent = Frame()
_G.CreateFrame = function(_, name)
    if name == "QUI_Crosshair" then return frame end
    return Frame()
end
_G.hooksecurefunc = Noop
_G.C_Timer = { After = Noop }
_G.InCombatLockdown = function() return combat end
_G.IsInInstance = function() return false, "none" end
_G.IsInGroup = function() return not solo end
_G.IsInRaid = function() return false end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
assert(loadfile("core/registry.lua"))("QUI", ns)
assert(loadfile("modules/layout/anchoring.lua"))("QUI", ns)
assert(loadfile("modules/qol/crosshair.lua"))("QUI", ns)
_G.QUI_RegisterFrameResolver("crosshair", { resolver = function() return frame end })
local base = { parent = "screen", point = "CENTER", relative = "CENTER", offsetX = 12, offsetY = 7 }
profile.frameAnchoring = { crosshair = base }
profile.crosshair.enabled, profile.crosshair.size = false, 8
local candidate = {
    groups = {},
    rules = {
        { name = "Solo", enabled = true, activities = { solo = true }, values = {
            ["frameAnchoring.crosshair.offsetX"] = -30, ["crosshair.enabled"] = true, ["crosshair.size"] = 20,
        } },
    },
}
assert(overrides:Commit(profile, nil, candidate))
local function Check(x)
    assert(frame.point and frame.point[4] == x and frame.point[5] == 7, "unexpected frame position")
    assert(base.offsetX == 12 and base.offsetY == 7)
end
Check(-30)
assert(frame.visible and lines[3].width == 40)
assert(not profile.crosshair.enabled and profile.crosshair.size == 8)
overrides:SetLayoutMode(true)
Check(12)
assert(not frame.visible and lines[3].width == 16)
overrides:SetLayoutMode(false)
assert(frame.visible and lines[3].width == 40)
frame.point = nil
_G.QUI_ApplyFrameAnchor("crosshair")
Check(-30)
frame.point = nil
ns.QUI_Anchoring:ApplyFrameAnchor("crosshair", base)
Check(-30)
frame.point = nil
_G.QUI_ReanchorFramePositionOnly("crosshair")
Check(-30)
combat, solo = true, false
overrides:Refresh()
Check(-30)
combat = false
overrides:Refresh()
-- Flush the anchoring engine's normal same-frame throttle.
_G.QUI_ApplyAllFrameAnchors(true)
Check(12)
assert(not frame.visible and lines[3].width == 16)
-- A size override must preserve explicitly configured boss row spacing.
profile.quiUnitFrames.boss.growDirection = "RIGHT"
profile.quiUnitFrames.boss.xSpacing = 17
profile.quiUnitFrames.boss.spacing = 35
local changed = ns.Helpers.DeepCopy(candidate)
changed.rules[1].activities = { party = true }
changed.rules[1].values = { ["quiUnitFrames.boss.width"] = 235 }
assert(overrides:Commit(profile, candidate, changed))
assert(loadfile("QUI_UnitFrames/unitframes/unitframes.lua"))("QUI_UnitFrames", ns)
local uf = ns.QUI_UnitFrames
uf.frames.boss1, uf.frames.boss2 = Frame(), Frame()
assert(uf._GetUnitSettings("boss").width == 235)
uf:UpdateBossFrameLayout()
assert(uf.frames.boss2.point[4] == 17, "boss spacing must survive an unrelated override")
print("PASS override positions")
