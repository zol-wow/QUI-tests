local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local skin = env.SkinBase
local owner = env.NewFrame("Button")
local icon = owner:CreateTexture()
local masks = 0
function owner:CreateMaskTexture() return self:CreateTexture() end
function icon:GetAtlas() return self.atlas end
function icon:AddMaskTexture() masks = masks + 1 end
icon:SetAtlas("test-sprite")
icon:SetTexCoord(.2, .4, .3, .5)
local border = skin.SkinIcon(icon, { parent = owner, radius = 4, size = 32 })
assert(icon.width == 32 and icon.height == 32)
assert(icon.texCoord[1] == .2 and icon.texCoord[4] == .5, "preserve atlas coordinates")
assert(border._quiRoundedSurface.radius == 4 and masks == 1)
assert(border._quiRoundedSurface.stroke == 2 and border:GetFrameLevel() > owner:GetFrameLevel(),
    "rounded borders must remain visible over the icon at fractional scales")
assert(border.points[1][4] == -2 and border.points[2][4] == 2, "stroke must clear the icon")
env.core.GetPixelSize = function() return 0.8 end
skin.SkinIcon(icon, { parent = owner, radius = 4, pixels = 1 })
assert(border.points[1][4] == -0.8 and border.points[2][5] == -0.8)
icon.atlas = nil
local reused = skin.SkinIcon(icon, { parent = owner, radius = 20 })
assert(border.points[1][4] == -1.6 and border.points[2][5] == -1.6)
assert(reused == border and masks == 1, "never stack masks or borders on reused icons")
assert(border._quiRoundedSurface.radius == 20, "passive spells must refresh their border")
assert(icon.texCoord[1] == .08 and icon.texCoord[4] == .92)
assert(icon.width == 32 and icon.height == 32, "keep native size without an override")
function icon:IsForbidden() return true end
assert(not skin.SkinIcon(icon, { size = 24 }) and icon.width == 32)
print("OK: skinning_icon_layout_test")
