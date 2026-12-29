local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local skin = env.SkinBase
local search = env.NewFrame("EditBox")
local art = search:CreateTexture()
search.searchIcon = search:CreateTexture()
search.searchIcon:SetAlpha(.8)
search.clearButton = env.NewFrame("Button", nil, search)
search.clearButton:Hide()
local changes = 0
search:SetScript("OnTextChanged", function() changes = changes + 1 end)
function search:HasFocus() return self.focused end
function search:HasScript() return true end
function search:GetText() error("styling must never read input") end
skin.SkinEditBox(search, { font = false, borderAlpha = .5, bgAlpha = .8 })
skin.SkinEditBox(search)
local bd = skin.GetBackdrop(search)
assert(art:GetAlpha() == 0 and search.searchIcon:GetAlpha() == .8 and not search.clearButton:IsShown())
assert(#search.hooks.OnEditFocusGained == 1 and changes == 0)
search:Fire("OnEnter")
assert(bd._quiBorderA == .65)
search.focused = true
search:Fire("OnEditFocusGained")
search:Fire("OnLeave")
skin.RefreshWidget(search)
assert(bd._quiBorderA == 1 and bd._quiBgA == .8)
search.focused = false
search:Fire("OnEditFocusLost")
assert(bd._quiBorderA == .5)
search:Fire("OnEnter")
search.enabled = false
search:Fire("OnDisable")
assert(bd._quiBorderA < .5)
search.enabled = true
search:Fire("OnEnable")
assert(bd._quiBorderA == .5)
search:Fire("OnTextChanged")
assert(changes == 1)

local viewport = env.NewFrame("ScrollFrame")
local input = env.NewFrame("EditBox", nil, viewport)
function input:HasFocus() return self.focused end
skin.SkinEditBox(viewport, { input = input, font = false, borderAlpha = .5 })
input.focused = true
input:Fire("OnEditFocusGained")
assert(not skin.GetBackdrop(input) and skin.GetBackdrop(viewport)._quiBorderA == 1)
print("OK: edit box focus, search icon, disabled state and fixed multiline viewport")
