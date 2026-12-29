local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local skin = env.SkinBase
_G.QUI = { GUI = {} }
assert(loadfile("core/theme.lua"))("QUI", env.ns)
local gui = _G.QUI.GUI
local class = { r = .77, g = .12, b = .23 }
local r, g, b = skin.GetClassTextRGB(class)
assert(gui:GetRelativeLuminance(r, g, b) >= .23 and r > b and b > g, "lift dark class text while retaining hue")
assert(class.r == .77 and class.g == .12, "never change shared class colors")
class.r, class.g, class.b = .2, .9, .35
assert(skin.GetClassTextRGB(class) == .2, "preserve bright overrides after class recoloring")

local button = env.NewFrame("Button")
setmetatable(button, nil)
button.Text = button:CreateFontString()
skin.SkinButton(button, { fontColor = { .7, .7, .7, 1 }, selectedTextColor = { .8, 1, .85, 1 } })
skin.SetButtonSelected(button, true)
skin.RefreshWidget(button)
assert(button.Text.textColor[1] == .8, "theme refresh must preserve selected label")
button.isDisabled = true
skin.RefreshWidget(button)
assert(button.Text.textColor[4] == gui.Colors.disabled[4], "logical disable uses shared disabled color")
button.isDisabled = false
skin.RefreshWidget(button)
assert(button.Text.textColor[1] == .8, "re-enable restores selection")

local label = button:CreateFontString()
local enabled = true
local function active() return enabled end
skin.LockNeutralLabel(label, .9, active)
skin.LockNeutralLabel(label, .55, active)
label:SetTextColor(1, .82, 0)
assert(label.textColor[1] == .55, "recycled label uses latest shade")
enabled = false
label:SetTextColor(1, .82, 0)
assert(label.textColor[2] == .82, "inactive skin releases native color")

_G.NORMAL_FONT_COLOR = { r = 1, g = .82, b = 0 }
local caption = button:CreateFontString()
function caption:SetFontObject(rgb) self:SetTextColor(unpack(rgb)) end
caption:SetTextColor(1, .82, 0, .75)
skin.SkinNormalLabel(caption)
assert(caption.textColor[1] == .9 and caption.textColor[4] == .75, "preserve native opacity")
caption:SetFontObject({ 1, .12, .12, 1 })
assert(caption.textColor[2] == .12, "a later error must keep its native color")
caption:SetFontObject({ 1, .82, 0, .6 })
assert(caption.textColor[1] == .9 and caption.textColor[4] == .6, "restore neutral color on font reset")
print("OK: skinning_text_contrast_test")
