local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local owner = env.NewFrame("Frame")
owner.selectedTab = 1
local tabs = {}
local clicks = 0
for i = 1, 3 do
    local tab = env.NewFrame("Button", nil, owner)
    tab:SetID(i)
    tab.Text = tab:CreateFontString()
    function tab:GetTextYOffset(selected) return selected and -3 or 2 end
    function tab:SetTabSelected(selected)
        self.isSelected = selected
        self.Text:ClearAllPoints()
        self.Text:SetPoint("CENTER", self, "CENTER", 0, self:GetTextYOffset(selected))
    end
    tab:SetScript("OnClick", function() clicks = clicks + 1 end)
    tabs[i] = tab
end
env.SkinBase.SkinTabGroup(tabs, owner, { resizeToText = true, dockBottom = true })
local normal = select(4, tabs[2].Text:GetTextColor())
tabs[2]:Fire("OnEnter")
assert(select(4, tabs[2].Text:GetTextColor()) > normal, "ordinary footer tabs must brighten without opting in")
assert(env.SkinBase.GetFrameData(tabs[1], "tabUnderline"):IsShown(), "hover must preserve the selected tab")
tabs[2]:Fire("OnHide")
assert(select(4, tabs[2].Text:GetTextColor()) == normal, "hidden tabs must clear hover without a leave event")
tabs[2].enabled = false
tabs[2]:Fire("OnEnter")
assert(not env.SkinBase.GetFrameData(tabs[2], "qTabHover"), "disabled tabs must ignore hover")
tabs[2].enabled = true
local quiet = env.NewFrame("Button")
env.SkinBase.SkinTab(quiet, owner, { hover = false })
assert(not env.SkinBase.GetFrameData(quiet, "qTabHoverHooked"), "explicit hover opt-out must survive")
local row = env.NewFrame("Button")
env.SkinBase.SkinScrollRow(row)
local border = env.SkinBase.GetBackdrop(row)
local alpha = border._quiBorderA
row:Fire("OnEnter")
assert(border._quiBorderA == 1, "row hover must brighten the border")
env.SkinBase.RefreshWidget(row)
assert(border._quiBorderA == 1, "widget refresh must preserve current hover")
row:Fire("OnHide")
assert(border._quiBorderA == alpha, "pooled rows must lose hover when hidden")
local point, relative, relativePoint, x, y = tabs[1]:GetPoint()
assert(point == "TOPLEFT" and relative == owner and relativePoint == "BOTTOMLEFT" and x == 12 and y == 1,
    "first footer tab must join the window's bottom edge")
local _, previous, edge, gap = tabs[2]:GetPoint()
assert(previous == tabs[1] and edge == "TOPRIGHT" and gap == -1,
    "adjacent footer tabs must share one physical border")
assert(env.SkinBase.GetFrameData(tabs[1], "tabWindowJoin"), "footer tabs must cover their top seam with the window")
tabs[1]:SetTabSelected(true)
tabs[2]:SetTabSelected(false)
for _, tab in ipairs(tabs) do
    assert(select(5, tab.Text:GetPoint()) == 0, "flat tabs must retain one baseline on selection")
    local join = env.SkinBase.GetFrameData(tab, "tabWindowJoin")
    assert(join:IsShown() and join:GetAlpha() == 1, "native tab selection must preserve the window join")
end
tabs[1]:Fire("OnClick")
assert(clicks == 1, "docked tabs must preserve native clicks")
tabs[2]:Hide()
owner:Fire("OnShow")
assert(select(2, tabs[3]:GetPoint()) == tabs[1], "hidden tabs must not leave a gap in the joined strip")
local function selected(tab)
    return env.SkinBase.GetFrameData(tab, "tabUnderline"):IsShown()
end
local book = env.NewFrame("Frame")
book.tabSystem = { selectedTabID = 2 }
function book.tabSystem:SetTabVisuallySelected(id) self.selectedTabID = id end
local a, b = env.NewFrame("Button"), env.NewFrame("Button")
a.tabID, b.tabID = 1, 2
env.SkinBase.SkinTabGroup({a, b}, book)
assert(selected(b) and not selected(a), "native lower-case tabSystem must use selectedTabID")
book.tabSystem:SetTabVisuallySelected(1)
env.RunTimers()
assert(selected(a) and not selected(b), "programmatic selection must refresh the group")
local spec = env.NewFrame("Frame")
spec.selectedTab = tabs[2]
env.SkinBase.SkinTab(tabs[2], spec, { hover = true })
tabs[2]:Fire("OnLeave")
assert(selected(tabs[2]), "specialization selection stores the actual tab button")
local check = env.NewFrame("CheckButton")
check:SetID(2)
check.SelectedTexture = check:CreateTexture()
check.SetChecked = function(self, value) self.SelectedTexture:SetShown(value) end
check:SetChecked(true)
env.SkinBase.SkinTab(check, owner)
assert(selected(check) and check.SelectedTexture:IsShown(), "side selection is independent from footer IDs")
check:SetChecked(false)
assert(not selected(check), "native deselection must hide the side indicator")
print("OK: skinning_docked_tabs_test")
