-- Build the registered page using the real form controls, before search capture.
local file = assert(io.open("tools/generate_search_cache.lua", "r"))
local source = file:read("*a")
file:close()
local start = assert(source:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
local ns = assert(loadstring(source:sub(1, start - 1) .. "return ns"))()
local GUI, o = QUI.GUI, ns.Settings.Overrides
local profile = ns.Helpers.GetProfile()
for key, value in pairs(ns.defaults.profile) do profile[key] = ns.Helpers.DeepCopy(value) end
profile.conditionalOverrides = nil
setmetatable(profile, nil)
QUI.QUICore.db.global = {}
_G.IsInInstance = function() return false, "none" end
_G.IsInGroup = function() return false end
_G.GetNumSpecializations = function() return 2 end
_G.C_SpecializationInfo = {
    GetSpecialization = function() return 1 end,
    GetSpecializationInfo = function(index) return index + 70, "Spec " .. index end,
}

local buttons, fields, edits, confirm = {}, {}, {}
local button, dropdown, checkbox, edit = GUI.CreateButton, GUI.CreateFormDropdown, GUI.CreateFormCheckbox, GUI.CreateFormEditBox
function GUI:CreateButton(parent, text, w, h, onClick, ...)
    buttons[text] = onClick
    return button(self, parent, text, w, h, onClick, ...)
end
function GUI:CreateFormDropdown(parent, label, options, key, ...)
    local widget = dropdown(self, parent, label, options, key, ...)
    fields[key] = widget
    return widget
end
function GUI:CreateFormCheckbox(parent, label, key, ...)
    local widget = checkbox(self, parent, label, key, ...)
    fields[key] = widget
    return widget
end
function GUI:CreateFormEditBox(...)
    local widget = edit(self, ...)
    edits[#edits + 1] = widget.editBox
    return widget
end
function GUI:ShowConfirmation(options) confirm = options.onAccept end
local content = CreateFrame("Frame")
content:SetWidth(670)
ns.Settings.Registry:GetFeature("overridesPage").sections[1].build(content)
local groupName, ruleName, value = unpack(edits)
local function Store() return profile.conditionalOverrides end
assert(not Store())
groupName:SetText("Melee")
fields["71"]:SetValue(true)
fields["72"]:SetValue(true)
buttons["Save Group"]()
assert(Store().groups[1].specs["71"] and Store().groups[1].specs["72"])
ruleName:SetText("Damage")
fields.filter:SetValue("Melee")
buttons["Save Override"]()
assert(Store().rules[1].name == "Damage" and Store().rules[1].group == "Melee")
fields.path:SetValue("quiUnitFrames.player.width")
value:SetText("265")
buttons["Set Value"]()
assert(o.values["quiUnitFrames.player.width"] == 265)
assert(profile.quiUnitFrames.player.width ~= 265)

-- A parked copy reuses the table but replaces its rules. A newly opened page
-- cannot match the old winning indices to the incoming rules.
do
    local original = Store()
    local incoming = ns.Helpers.DeepCopy(original)
    incoming.rules[1].name = "RaidOnly"
    incoming.rules[1].activities = { raid = true }
    QUI.QUICore._parkedProfileChange = true
    profile.conditionalOverrides = incoming
    o:Refresh(true)
    assert(o.pending and o.store == original and o.winners["quiUnitFrames.player.width"])
    o.onChanged()
    local label = fields.rule.options[2].text
    assert(label:find("RaidOnly", 1, true) and label:find("Inactive", 1, true), label)
    QUI.QUICore._parkedProfileChange = nil
    profile.conditionalOverrides = original
    o:Refresh(true)
    assert(fields.rule.options[2].text:find("Active", 1, true))
    fields.path:SetValue("quiUnitFrames.player.width")
end
ruleName:SetText("Unfinished rule edit")
fields.path:SetValue("crosshair.enabled")
fields.switch:SetValue(false)
buttons["Set Value"]()
assert(o.values["crosshair.enabled"] == false and #fields.assigned.options == 2)
assert(ruleName:GetText() == "Unfinished rule edit" and Store().rules[1].name == "Damage")
fields.assigned:SetValue("quiUnitFrames.player.width")
assert(fields.path:GetValue() == "quiUnitFrames.player.width" and value:GetText() == "265")
value:SetText("bad")
buttons["Set Value"]()
assert(o.values["quiUnitFrames.player.width"] == 265)
buttons["Remove Value"]()
assert(not o.values["quiUnitFrames.player.width"])
fields.rule:SetValue(0)
ruleName:SetText("Solo")
fields.solo:SetValue(true)
buttons["Save Override"]()
assert(#Store().rules == 2 and Store().rules[2].activities.solo)
fields.path:SetValue("frameAnchoring.playerFrame.offsetY")
value:SetText("-85")
buttons["Set Value"]()
assert(o.values["frameAnchoring.playerFrame.offsetY"] == -85)
buttons["Move Up"]()
assert(Store().rules[1].name == "Solo" and fields.rule:GetValue() == 1)
buttons["Move Down"]()
assert(Store().rules[2].name == "Solo")
fields.enabled:SetValue(false)
buttons["Save Override"]()
assert(not Store().rules[2].enabled and not o.values["frameAnchoring.playerFrame.offsetY"])
buttons["Delete Override"]()
assert(#Store().rules == 2)
confirm()
assert(#Store().rules == 1)
fields.group:SetValue(1)
groupName:SetText("Physical")
fields["71"]:SetValue(false)
buttons["Save Group"]()
assert(Store().rules[1].group == "Physical" and not o.matches[1])
confirm = nil
buttons["Delete Group"]()
assert(not confirm and Store().groups[1], "used groups cannot be dropped")
fields.rule:SetValue(1)
buttons["Delete Override"]()
confirm()
buttons["Delete Group"]()
confirm()
assert(#Store().groups == 0 and #Store().rules == 0)
buttons.Reset()
confirm()
assert(not Store())
print("PASS override editor")
