local env = dofile("tests/helpers/character_chrome_harness.lua").Build()
local skin = env.SkinBase
local function exercise(style)
    local b = env.NewFrame("Button")
    b.Left, b.Right, b.Middle, b.Center = false, false, false, false
    b.NormalTexture, b.HighlightTexture, b.DisabledTexture, b.PushedTexture = false, false, false, false
    b.Label, b.isSelected, b.isDisabled, b.SetTabSelected = false, false, false, false
    if style == skin.SkinTab then
        function b:SetTabSelected(selected) self.isSelected = selected end
    end
    b.SetButtonState = function(self, state) self.nativeState = state end
    b.HasScript = function() return true end
    b.Text = b:CreateFontString()
    local clicks = 0
    b:SetScript("OnClick", function() clicks = clicks + 1 end)
    style(b)
    style(b)
    b:Fire("OnMouseDown", "LeftButton")
    local fill = assert(skin.GetFrameData(b, "buttonFeedback"), "missing pressed feedback")
    assert(fill:IsShown() and fill.color[4] > 0, "press must be visible")
    b:Fire("OnMouseUp", "LeftButton")
    assert(not fill:IsShown() and clicks == 0, "release must only clear visuals")
    if style == skin.SkinTab then
        b:SetTabSelected(true)
        b:SetTabSelected(false)
        b:Fire("OnMouseDown", "LeftButton")
        assert(fill:IsShown() and fill:GetAlpha() > 0, "native tab updates must preserve press feedback")
        b:Fire("OnMouseUp", "LeftButton")
    end
    b:SetButtonState("PUSHED")
    assert(fill:IsShown() and b.nativeState == "PUSHED", "programmatic presses must use the same fill")
    b:SetButtonState("NORMAL")
    assert(not fill:IsShown(), "native reset must clear feedback")
    for _, event in ipairs({"OnHide", "OnLeave"}) do
        b:Fire("OnMouseDown", "LeftButton")
        assert(fill:IsShown())
        b:Fire(event)
        assert(not fill:IsShown(), "cancel press on " .. event)
    end
    b:Fire("OnMouseDown", "LeftButton")
    b.enabled = false
    b:Fire("OnDisable")
    b:Fire("OnEnter")
    b:Fire("OnMouseDown", "LeftButton")
    assert(not fill:IsShown() or fill.color[1] == 0, "disabled buttons cannot show a press")
    if skin.GetFrameData(b, "skinKind") == "category" or skin.GetFrameData(b, "qTabArtClamped") then
        assert(select(4, b.Text:GetTextColor()) == 0.3, "category must respect the disabled token")
    end
    b.enabled = true
    b:Fire("OnEnable")
    assert(not fill:IsShown(), "re-enabling must not revive a press")
    b:Fire("OnClick")
    assert(clicks == 1, "native click must survive")
end
exercise(skin.SkinButton)
exercise(function(b) skin.SkinButton(b, { font = false }) end)
exercise(skin.SkinCategoryButton)
exercise(skin.SkinTab)
exercise(skin.SkinCheckBox)
exercise(skin.SkinDropdown)
local dropdown = env.NewFrame("DropdownButton")
dropdown.DisabledTexture = false
function dropdown:HasScript() return true end
dropdown.enabled = false
skin.SkinDropdown(dropdown, { centerArrow = true })
local caret = assert(skin.GetFrameData(dropdown, "dropdownCaret"))
assert(caret:GetAlpha() < 1 and select(2, caret:GetPoint()) == dropdown)
dropdown.enabled = true
dropdown:Fire("OnEnable")
assert(caret:GetAlpha() == 1)
dropdown.enabled = false
dropdown:Fire("OnDisable")
assert(caret:GetAlpha() < 1)
print("OK: skinning_button_feedback_test")
