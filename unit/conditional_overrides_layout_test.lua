-- Real registry and layout paths, with a frame that records its final point.
local h = dofile("tools/_addon_env.lua").BuildHarness({ noSeed = true })
local ns, profile = h.ns, h.db.profile
local overrides = ns.Settings.Overrides
local combat, solo = false, true
local function Noop() end
local function Frame()
    return {
        SetScript = Noop, RegisterEvent = Noop, UnregisterEvent = Noop, HookScript = Noop,
        Show = function(self) self.visible = true end, Hide = function(self) self.visible = false end,
        SetWidth = function(self, width) self.width = width end,
        SetHeight = function(self, height) self.height = height end,
        SetAlpha = function(self, alpha) self.alpha = alpha end,
        SetSize = Noop, SetBackdrop = Noop, SetBackdropColor = Noop, SetBackdropBorderColor = Noop,
        SetStatusBarTexture = Noop, SetStatusBarColor = Noop, SetMinMaxValues = Noop, SetValue = Noop,
        EnableMouse = Noop, CreateTexture = Frame, SetTexture = Noop, SetVertexColor = Noop,
        GetObjectType = function() return "Frame" end,
        GetNumPoints = function(self) return self.point and 1 or 0 end,
        GetPoint = function(self) if self.point then return unpack(self.point) end end,
        SetPoint = function(self, ...) assert(not combat); self.point = { ... } end,
        ClearAllPoints = function(self) assert(not combat); self.point = nil end,
        GetWidth = function() return 500 end, GetHeight = function() return 200 end,
        GetLeft = function() return 0 end, GetBottom = function() return 0 end,
        GetRight = function() return 500 end, GetTop = function() return 200 end,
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
frame.SetFrameStrata = Noop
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
-- The final anchor pass must preserve manual castbar width overrides.
local petCastbar = Frame()
ns.QUI_Castbar = { castbars = { pet = petCastbar } }
profile.frameAnchoring.petCastbar = { parent = "crosshair", autoWidth = false }
profile.quiUnitFrames.pet.castbar.width = 50
local changed = ns.Helpers.DeepCopy(candidate)
changed.rules[1].activities = { party = true }
changed.rules[1].values = {
    ["quiUnitFrames.pet.castbar.width"] = 333,
    ["quiUnitFrames.boss.width"] = 235,
    ["quiUnitFrames.boss.showPowerBar"] = true,
    ["quiUnitFrames.boss.powerBarHeight"] = 12,
}
local boss = profile.quiUnitFrames.boss
boss.growDirection, boss.xSpacing, boss.spacing = "RIGHT", 17, 35
boss.showPowerBar, boss.powerBarBorder, boss.borderSize = false, true, 1
boss.showName, boss.showHealth = false, false
boss.range, boss.classificationIcon = { enabled = false }, { enabled = false }
assert(overrides:Commit(profile, candidate, changed))
_G.QUI_ApplyFrameAnchor("petCastbar")
assert(petCastbar.width == 333, "anchor pass reverted the overridden castbar width")
assert(profile.quiUnitFrames.pet.castbar.width == 50)
profile.frameAnchoring.petCastbar.autoWidth = true
_G.QUI_ApplyFrameAnchor("petCastbar")
assert(petCastbar.width == frame:GetWidth(), "automatic sizing must still follow the parent")
profile.frameAnchoring.petCastbar.autoWidth = false

-- A size override must preserve explicitly configured boss row spacing.
ns.LSM = { Fetch = Noop }
function h.QUICore:Pixels(px) return px end
function h.QUICore:PixelRound(px) return px end
function h.QUICore:GetPixelSize() return 1 end
assert(loadfile("QUI_UnitFrames/unitframes/unitframes.lua"))("QUI_UnitFrames", ns)
local uf = ns.QUI_UnitFrames
uf.frames.boss1, uf.frames.boss2 = Frame(), Frame()
assert(uf._GetUnitSettings("boss").width == 235)
uf:UpdateBossFrameLayout()
assert(uf.frames.boss2.point[4] == 17, "boss spacing must survive an unrelated override")
-- Frames built with the base power bar disabled must acquire it on refresh.
for key, unit in pairs(uf.frames) do
    unit.healthBar, uf.previewMode[key] = Frame(), true
end
uf:RefreshFrame("boss")
local first = uf.frames.boss1
local power = assert(first.powerBar, "missing boss power bar after override")
assert(power.visible and power.height == 12 and power.alpha == first.healthBar.alpha)
assert(first.powerBarSeparator.visible and first.healthBar.point[5] == 14)
assert(uf.frames.boss2.powerBar.visible and not boss.showPowerBar)
-- A size-only override has no frameAnchoring entry. Layout Mode still
-- needs the dependent anchors reapplied before capturing the base geometry.
local apply, forced = _G.QUI_ApplyAllFrameAnchors, false
_G.QUI_ApplyAllFrameAnchors = function(force)
    forced = forced or force == true
    return apply(force)
end
assert(overrides.tree and not overrides.tree.frameAnchoring)
overrides:SetLayoutMode(true)
assert(forced, "size-only changes must bypass the normal anchor throttle")
_G.QUI_ApplyAllFrameAnchors = apply
assert(petCastbar.width == 50 and not power.visible and not first.powerBarSeparator.visible)
assert(first.healthBar.point[5] == 1, "unused power bar gap")
overrides:SetLayoutMode(false)
assert(first.powerBar == power and power.visible and first.powerBarSeparator.visible)
print("PASS override positions")
