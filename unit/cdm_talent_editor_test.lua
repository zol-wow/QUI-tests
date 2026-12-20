-- Exercise the composer's real picker actions with minimal frame doubles.
local combat, panel, picker = false
local buttons = {}
local function noop() end
local function Frame(_, name)
    local f = {
        SetPoint = noop, SetSize = noop, SetWidth = noop, SetHeight = noop,
        SetFrameLevel = noop, SetFrameStrata = noop, SetClampedToScreen = noop,
        SetTextColor = noop, SetJustifyH = noop, SetWordWrap = noop, EnableMouse = noop,
        RegisterEvent = noop, SetScrollChild = noop, IsObjectType = noop, CreateFontString = Frame,
    }
    function f:SetText(text) self.text = text end
    function f:SetScript(key, fn) self[key] = fn end
    function f:SetEnabled(value) self.enabled = value end
    function f:Show() self.shown = true end
    function f:Hide()
        if self.shown and self.OnHide then self:OnHide() end
        self.shown = false
    end
    if name == "QUI_CDMTalentEditor" then panel = f end
    return f
end
_G.CreateFrame = Frame
_G.InCombatLockdown = function() return combat end
_G.UISpecialFrames = {}
_G.tinsert = table.insert
_G.CopyTable = function(t)
    local r = {}
    for k, v in pairs(t) do r[k] = v end
    return r
end
_G.C_ClassTalents = { GetActiveConfigID = function() return 1 end }
_G.C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 1 } } end,
    GetTreeNodes = function() return { 1, 2 } end,
    GetNodeInfo = function(_, id)
        if id == 2 then
            -- The other spec repeats one visible spell and has one unique spell.
            return { isVisible = false, activeRank = 1, activeEntry = { entryID = 3 }, entryIDs = { 1, 3 } }
        end
        return { activeRank = 1, activeEntry = { entryID = 1 }, entryIDs = { 1, 2 } }
    end,
    GetEntryInfo = function(_, id) return { definitionID = id } end,
    GetDefinitionInfo = function(id) return { spellID = id * 100 } end,
}
_G.QUI = { GUI = {
    CreateButton = function(_, parent, label, _, _, fn)
        local button = Frame()
        button.click = fn
        buttons[label] = buttons[label] or {}
        table.insert(buttons[label], button)
        return button
    end,
    CreateFormDropdown = function(_, _, _, _, _, _, _, _, opts)
        assert(opts.searchable)
        picker = Frame()
        function picker:SetValue(value) self.value = value end
        function picker:SetOptions(options) self.options = options end
        function picker.GetValue() return picker.value end
        return picker
    end,
} }
local first = { id = 11, type = "spell", talentConditions = { [100] = true } }
local other = { id = 22, type = "spell" }
local db = { utility = { ownedSpells = { first, other } } }
local ns = {
    Helpers = {},
    L = setmetatable({}, { __index = function(_, key) return key end }),
    Addon = { db = { profile = { ncdm = db } } },
    CDMSources = { QuerySpellName = function(id) return "Talent " .. id end },
    UIKit = {
        CreateRoundedSurface = function() return {} end,
        CreateScrollBar = function() return { Update = noop } end,
        AttachSmoothScroll = function() return { ScrollTo = noop, Refresh = noop } end,
    },
}
dofile("tests/helpers/load_cdm_spelldata_runtime.lua")(ns)
assert(loadfile("core/safecall.lua"))("QUI", ns)
for _, file in ipairs({ "cdm_talent_conditions", "cdm_spelldata", "settings/composer" }) do
    assert(loadfile("QUI_CDM/cdm/" .. file .. ".lua"))("QUI", ns)
end
local function Click(label, index)
    local button = buttons[label][index or 1]
    assert(button.enabled ~= false, label)
    button.click()
end
local open = ns.CDMComposer.ShowTalentConditions
open("utility", first, 1)
assert(#picker.options == 2 and picker.options[1].text:find("Talent 100", 1, true))
Click("Exclude")
assert(panel.status.text == "Select a talent first.")
picker:SetValue(100)
Click("Exclude")
assert(panel.draft[100] and panel.status.text:find("already", 1, true))
picker:SetValue(200)
Click("Require")
assert(not panel.save.enabled and panel.status.text:find("choice", 1, true))
Click("Remove", 2)
Click("Exclude")
assert(panel.draft[200] == false and first.talentConditions[200] == nil)
assert(panel.save.enabled and panel.status.text == "Talent conditions met.")
Click("Save")
assert(not panel.shown and first.talentConditions[200] == false)
open("utility", other, 2)
assert(not picker.value and next(panel.draft) == nil)
picker:SetValue(100)
Click("Exclude")
assert(panel.status.text == "Hidden by talent conditions.")
Click("Cancel")
assert(other.talentConditions == nil)
open("utility", first, 1)
Click("Clear All")
combat = true
Click("Save")
assert(first.talentConditions[100] and panel.shown)
combat = false
Click("Save")
assert(first.talentConditions == nil and not panel.shown)
-- Existing conditions on the other spec stay editable without offering
-- that spec's invisible nodes as new choices.
other.talentConditions = { [300] = false }
open("utility", other, 2)
assert(#picker.options == 2 and panel.status.text == "Talent conditions met.")
Click("Save")
assert(not panel.shown and other.talentConditions[300] == false)
other.talentConditions = { [300] = true }
open("utility", other, 2)
assert(panel.save.enabled and panel.status.text == "Hidden by talent conditions.")
Click("Cancel")
other.talentConditions = { [999] = false }
open("utility", other, 2)
assert(not panel.save.enabled)
Click("Clear All")
Click("Save")
assert(not other.talentConditions)
other.talentConditions = "malformed"
open("utility", other, 2)
assert(not panel.save.enabled and panel.status.text:find("Invalid", 1, true))
Click("Clear All")
Click("Save")
assert(not other.talentConditions)
print("OK: cdm_talent_editor_test")
