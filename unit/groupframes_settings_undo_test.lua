-- Exercise the real options body, form scripts and history against the
-- headless frame and database stubs used to build the search cache.
local file = assert(io.open("tools/generate_search_cache.lua", "r"))
local source = file:read("*a")
file:close()
local cut = assert(source:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
local ns, flush = assert((loadstring or load)(source:sub(1, cut - 1) .. "\nreturn ns, flush_timers"))()
local GUI = _G.QUI.GUI
_G.QUI.db.global = {}
local db = ns.Helpers.GetCore().db
local callbacks = {}
db.RegisterCallback = function(_, event, handler) callbacks[event] = handler end
local root = db.profile.quiGroupFrames
root.party.layout = { spacing = 2, showSolo = false, growDirection = "DOWN" }
root.raid.layout = { spacing = 4, groupBy = "GROUP" }
root.testMode.raidCount = 15
root.friendlyBosses = { width = 180, position = { offsetX = -280 } }
root.party.general = { healthBarColor = { 1, 0, 0, 1 } }
local create = _G.CreateFrame
local buttons = {}
_G.CreateFrame = function(kind, ...)
    local node = create(kind, ...)
    local scripts, events = {}, {}
    function node:RegisterEvent(event) events[event] = true end
    function node:UnregisterEvent(event) events[event] = nil end
    function node:UnregisterAllEvents() events = {} end
    function node:DispatchEvent(event)
        if events[event] then scripts.OnEvent(self, event) end
    end
    function node:SetScript(event, handler) scripts[event] = handler end
    function node:GetScript(event) return scripts[event] end
    function node:HookScript(event, handler)
        local old = scripts[event]
        scripts[event] = function(...)
            if old then old(...) end
            return handler(...)
        end
    end
    if kind == "Slider" then
        local thumb = node:CreateTexture()
        function node:GetThumbTexture() return thumb end
    end
    return node
end
local createButton = GUI.CreateButton
function GUI:CreateButton(parent, text, ...)
    local button = createButton(self, parent, text, ...)
    buttons[text] = button
    return button
end
local function fire(frame, event, ...)
    return assert(frame:GetScript(event), event)(frame, ...)
end
local function click(button)
    fire(button, "OnClick", "LeftButton")
end
local function widget(tbl, key)
    local widgets = assert(GUI.WidgetInstances[tostring(tbl) .. "_" .. key], "missing control " .. key)
    return assert(widgets[#widgets])
end
local preview, refreshes = nil, 0
_G.QUI_RefreshGroupFramePreview = function(mode) preview = mode end
_G.QUI_RefreshGroupFrames = function() refreshes = refreshes + 1 end
local surface = assert(ns.QUI_GroupFramesSettingsSurface)
local history = assert(ns.QUI_GroupFramesHistory)
local body = _G.CreateFrame("Frame")
body:SetSize(800, 640)
surface.RenderPage(body)
local undo, redo = assert(buttons.Undo), assert(buttons.Redo)
local function state(canUndo, canRedo)
    assert(undo.state.enabled == canUndo, "unexpected Undo state")
    assert(redo.state.enabled == canRedo, "unexpected Redo state")
end
state(false, false)
surface.SetActiveTab("layout")
local party, raid = root.party.layout, root.raid.layout
local toggle = widget(party, "showSolo")
click(toggle.track)
assert(party.showSolo)
state(true, false)
surface.SetContextMode("raid")
widget(root.testMode, "raidCount"):SetValue(30)
widget(raid, "spacing"):SetValue(5, true)
state(true, false)
local previous = refreshes
click(undo)
assert(refreshes > previous and preview == "party" and surface.GetContextMode() == "party")
assert(root.party.layout == party and not party.showSolo and raid.spacing == 5 and root.testMode.raidCount == 30)
assert(widget(party, "showSolo") ~= toggle and not widget(party, "showSolo"):GetValue())
state(false, true)
click(redo)
assert(party.showSolo)
state(true, false)

-- A drag writes repeatedly before the deferred callback. A new gesture
-- on the same slider must still be a separate step.
local function drag(control, ...)
    local slider = control.slider
    fire(slider, "OnMouseDown")
    for _, value in ipairs({...}) do
        slider:SetValue(value)
        fire(slider, "OnValueChanged", value, true)
    end
    fire(slider, "OnMouseUp")
end
-- Closing the window during a drag may suppress the mouse release.
-- Reusing the cached control must start a fresh gesture.
do
    local control = widget(party, "spacing")
    local slider = control.slider
    fire(slider, "OnMouseDown")
    slider:SetValue(6)
    fire(slider, "OnValueChanged", 6, true)
    fire(slider, "OnHide")
    control:SetValue(7)
    drag(control, 9)
    click(undo)
    assert(party.spacing == 7)
    click(undo)
    assert(party.spacing == 6)
    click(undo)
    assert(party.spacing == 2 and party.showSolo)
end
drag(widget(party, "spacing"), 3, 5, 6)
drag(widget(party, "spacing"), 7, 9)
party.otherSetting = 42
click(undo)
assert(party.spacing == 6)
click(undo)
assert(party.spacing == 2 and party.otherSetting == 42)
click(redo)
assert(party.spacing == 6)
widget(party, "orientation"):SetValue("HORIZONTAL")
state(true, false)
assert(party.growDirection == "RIGHT" and party.groupGrowDirection == "DOWN")
click(undo)
assert(party.orientation == "VERTICAL" and party.growDirection == "DOWN" and party.groupGrowDirection == nil)
click(redo)
assert(party.orientation == "HORIZONTAL" and party.growDirection == "RIGHT")

-- Color preview callbacks form one step. Cancel must preserve redo even
-- when the native picker hides before invoking its cancel callback.
surface.SetActiveTab("appearance")
local general = root.party.general
local picker = _G.CreateFrame("Frame")
_G.ColorPickerFrame = picker
picker:Hide()
function GUI:ShowColorPicker(info) picker.info = info end
function picker:GetColorRGB() return self.red, 0, 0 end
function picker:GetColorAlpha() return 1 end
local function choose(cancel)
    click(widget(general, "healthBarColor").swatch)
    for _, value in ipairs({ 0.9, 0.6, 0.4 }) do
        picker.red = value
        picker.info.swatchFunc()
    end
    fire(picker, "OnHide")
    if cancel then picker.info.cancelFunc(picker.info) end
    flush()
end
choose(false)
local color = general.healthBarColor
assert(color[1] == 0.4)
click(undo)
assert(general.healthBarColor == color and color[1] == 1)
choose(true)
assert(general.healthBarColor[1] == 1, "cancel must restore the original color before redo")
state(true, true)
click(redo)
assert(general.healthBarColor[1] == 0.4)

-- A panel hide can be declined. Setting up the second picker replaces
-- the live callbacks without an intervening OnHide in that case.
do
    local hide = _G.HideUIPanel
    _G.HideUIPanel = function(frame) assert(frame == picker) end
    general.defaultBgColor = { 0.1, 0, 0, 1 }
    local function previewColor(key, red)
        click(widget(general, key).swatch)
        flush()
        picker:Show()
        picker.red = red
        picker.info.swatchFunc()
    end
    previewColor("healthBarColor", 0.6)
    previewColor("defaultBgColor", 0.3)
    picker:Hide()
    fire(picker, "OnHide")
    flush()
    assert(general.healthBarColor[1] == 0.6 and general.defaultBgColor[1] == 0.3)
    click(undo)
    assert(general.healthBarColor[1] == 0.6 and general.defaultBgColor[1] == 0.1)
    click(undo)
    assert(general.healthBarColor[1] == 0.4, "replacing a visible picker lost the first color edit")
    click(redo)
    assert(general.healthBarColor[1] == 0.6 and general.defaultBgColor[1] == 0.1)
    click(redo)
    assert(general.defaultBgColor[1] == 0.3)
    _G.HideUIPanel = hide
end

-- Copy All is one action targeting the destination. The source and a
-- subsequent unrelated field on the destination must both survive.
surface.SetActiveTab("general")
local confirmation
function GUI:ShowConfirmation(options) confirmation = options end
-- Unopened tabs still have implicit layout, glow and aura defaults.
-- The target uses its own default strips when the source has never seeded.
local glow = { colors = {}, color = { 0.1, 1, 0.1, 0.7 } }
root.raid.healer = { cleanseGlow = glow, dispelOverlay = { colors = { Magic = { 0.3, 0.5, 1, 1 } } } }
local sourceGlow = root.party.healer.cleanseGlow
sourceGlow.colors.Magic, sourceGlow.opacity = { 1, 0, 0, 1 }, 0.4
raid.orientation = nil
root.raid.spotlight = { growDirection = "LEFT" }
root.party.spotlight = {
    enabled = true, filterTank = true, filterMode = "NAME", orientation = "VERTICAL",
    growDirection = "DOWN", frameWidth = 100, spacing = 2,
}
root.party.auras = { enabled = true }
root.raid.auras = { enabled = true }
local auras = root.raid.auras
ns.QUI_GroupFramesAuraModel.EnsureSeeded(auras, "raid")
local strips = auras.elements["*"]
strips[1].iconSize = 31
click(assert(buttons["Copy All: Party -> Raid"]))
assert(confirmation and confirmation.onAccept)
confirmation.onAccept()
assert(root.raid.layout == raid and raid.spacing == party.spacing)
raid.unrelated = "preserve"
party.spacing = 10
surface.SetContextMode("raid")
surface.SetActiveTab("auras")
assert(auras.elements["*"][1].iconSize == 16 and not auras.elements["*"][3].enabled)
assert(not root.party.auras.elements)
click(undo)
assert(auras.elements["*"] == strips and strips[1].iconSize == 31)
surface.SetActiveTab("layout")
assert(raid.orientation == "VERTICAL")
assert(root.raid.spotlight.filterMode == "ROLE" and root.raid.spotlight.orientation == "HORIZONTAL")
surface.SetActiveTab("appearance")
local magic = glow.colors.Magic
assert(magic[1] == 0.3 and glow.opacity == 0.7)
assert(sourceGlow.colors.Magic[1] == 1 and sourceGlow.opacity == 0.4)
assert(surface.GetContextMode() == "raid" and preview == "raid")
assert(root.raid.layout == raid and raid.spacing == 5 and raid.unrelated == "preserve")
assert(party.spacing == 10)
click(redo)
assert(raid.spacing == 6 and party.spacing == 10)
assert(raid.orientation == "HORIZONTAL" and root.raid.spotlight.filterMode == "NAME")
assert(glow.colors.Magic == magic and magic[1] == 1 and glow.opacity == 0.4)
assert(auras.elements["*"] == strips and strips[1].iconSize == 16)
surface.SetActiveTab("layout")
widget(raid, "groupBy"):SetValue("NONE")
assert(widget(raid, "unitsPerFlat"))
local combat = true
_G.InCombatLockdown = function() return combat end
undo:GetParent():DispatchEvent("PLAYER_REGEN_DISABLED")
state(false, false)
previous = refreshes
click(undo)
assert(raid.groupBy == "NONE" and refreshes == previous)
combat = false
undo:GetParent():DispatchEvent("PLAYER_REGEN_ENABLED")
state(true, false)
click(undo)
assert((raid.groupBy or "GROUP") == "GROUP" and widget(raid, "groupSpacing"))

-- An aura list action and a detail toggle are independent edits. Rebuilding
-- the editor must not introduce defaults that prevent undoing the addition.
surface.SetActiveTab("auras")
local bucket = root.raid.auras.elements["*"]
local count = #bucket
click(assert(buttons["Add Filter Strip"]))
local strip = assert(bucket[count + 1])
click(widget(strip, "enabled").track)
assert(not strip.enabled)
click(undo)
assert(strip.enabled and root.raid.auras.elements["*"] == bucket)
click(undo)
assert(#bucket == count)
click(redo)
assert(#bucket == count + 1 and bucket[count + 1].enabled)
click(redo)
assert(not bucket[count + 1].enabled)
surface.SetActiveTab("layout")

-- In-place profile resets, swaps and delayed releases of old gestures.
local oldSlider = widget(raid, "spacing").slider
fire(oldSlider, "OnMouseDown")
fire(oldSlider, "OnValueChanged", 8, true)
callbacks.OnProfileReset()
fire(oldSlider, "OnMouseUp")
state(false, false)
local original = db.profile
db.profile = { quiGroupFrames = { party = { layout = { spacing = 1 } }, raid = {} } }
callbacks.OnProfileChanged()
click(undo)
assert(db.profile.quiGroupFrames.party.layout.spacing == 1)
db.profile = original
callbacks.OnProfileChanged()
surface.InvalidateTabBodies()
surface.SetContextMode("party")
state(false, false)

-- A control outside this editor can share a binding. Silent changes,
-- refreshes, and writes from that other surface must never become steps.
local other = GUI:CreateFormCheckbox(body, nil, "showSolo", party)
click(other.track)
click(other.track)
other:Refresh()
local spacing = widget(party, "spacing")
spacing:SetValue(1, true)
spacing.UpdateVisual(1)
spacing:SetValue(1)
state(false, false)
spacing:SetValue(6)
party.spacing = 7
click(undo)
assert(party.spacing == 7, "an external edit supersedes an obsolete step")
state(false, false)

-- Hiding a slider must not claim a later external change as part of the drag.
do
    surface.InvalidateTabBodies(true)
    spacing = widget(party, "spacing")
    local slider = spacing.slider
    fire(slider, "OnMouseDown")
    slider:SetValue(6)
    fire(slider, "OnValueChanged", 6, true)
    party.spacing = 4
    fire(slider, "OnHide")
    assert(party.spacing == 4)
    state(false, false)
end

-- An external write can match the value of an earlier step. Skip all
-- conflicting steps, including those below an unrelated edit, in both directions.
do
    local function toggleSolo() click(widget(party, "showSolo").track) end
    local solo = party.showSolo
    spacing:SetValue(5)
    toggleSolo()
    spacing:SetValue(8)
    party.spacing = 5
    click(undo)
    assert(party.spacing == 5 and party.showSolo == solo)
    state(false, true)
    click(redo)
    state(true, false)
    click(undo)
    assert(party.spacing == 5 and party.showSolo == solo)
    spacing = widget(party, "spacing")
    spacing:SetValue(6)
    spacing:SetValue(7)
    toggleSolo()
    click(undo)
    click(undo)
    click(undo)
    assert(party.spacing == 5 and party.showSolo == solo)
    party.spacing = 6
    click(redo)
    assert(party.spacing == 6 and party.showSolo ~= solo)
    state(true, false)
    click(undo)
    assert(party.spacing == 6 and party.showSolo == solo)
    party.spacing = 7
end

-- A replacement and a nested edit overlap in either order. The external
-- value matches the old step, but must survive every subsequent click.
do
    local edit = history.BucketEditor("party", "*")
    local elements = {}
    root.party.auras.elements = elements
    local function change(write)
        local finish = assert(edit())
        write()
        finish()
    end
    local originalBucket = { { enabled = true } }
    change(function() elements["*"] = originalBucket end)
    change(function() originalBucket[1].enabled = false end)
    originalBucket[1].enabled = true
    assert(not history.Replay(false) and elements["*"] == originalBucket)
    state(false, false)
    change(function() originalBucket[1].enabled = false end)
    change(function() elements["*"] = nil end)
    elements["*"] = originalBucket
    assert(not history.Replay(false) and not originalBucket[1].enabled)
    state(false, false)
end
local names = widget(root, "hiddenPlayers")
names.editBox:SetText("Example")
fire(names.editBox, "OnEnterPressed")
fire(names.editBox, "OnEditFocusLost")
assert(root.hiddenPlayers == "Example")
click(undo)
assert(root.hiddenPlayers == nil)
state(false, true)

-- Only the most recent 100 committed edits survive. Use history directly
-- here to avoid rebuilding an entire page for each iteration.
local setting = widget(party, "showSolo")
for i = 1, 101 do click(setting.track) end
for i = 1, 100 do assert(history.Replay(false)) end
assert(not history.Replay(false) and not party.showSolo)
state(false, true)
callbacks.OnProfileCopied()
state(false, false)
-- Reject a restricted value even inside an otherwise valid color, and
-- never traverse unrelated profile data to record an ordinary binding.
local restricted = {}
local isolated = {
    Settings = {},
    Helpers = {
        GetCore = ns.Helpers.GetCore,
        DeepCopy = ns.Helpers.DeepCopy,
        IsSecretValue = function(value) return value == restricted end,
    },
}
assert(loadfile("QUI_GroupFrames/groupframes/settings/group_frames_history.lua"))("QUI", isolated)
local localHistory = isolated.QUI_GroupFramesHistory
local host = {}
localHistory.Bind(host, "party")
general.healthBarColor = { 1, restricted, 0, 1 }
local binding = { _syncDBTable = general, _syncDBKey = "healthBarColor" }
assert(not host._quiBeginFormEdit(binding))
local commit = assert(host._quiBeginFormEdit({ _syncDBTable = party, _syncDBKey = "spacing" }))
party.spacing = 4
commit()
assert(localHistory.Replay(false) == "party" and party.spacing == 7)
assert(general.healthBarColor[2] == restricted)
-- Shared controls belong to both views. Replay still returns to the
-- context where the edit was made, including nested position controls.
surface.SetContextMode("party")
surface.SetActiveTab("general")
local boss = root.friendlyBosses
widget(boss, "width"):SetValue(190)
widget(boss.position, "offsetX"):SetValue(77)
assert(boss.width == 190 and boss.position.offsetX == 77)
surface.SetContextMode("raid")
click(undo)
assert(boss.position.offsetX == -280 and surface.GetContextMode() == "party")
click(undo)
assert(boss.width == 180)
state(false, true)
click(redo)
click(redo)
assert(boss.width == 190 and boss.position.offsetX == 77)

-- A later pin supersedes the older step even when its value is unchanged.
local pins = ns.Settings.Pins
local path = "quiGroupFrames.friendlyBosses.width"
widget(boss, "width"):SetValue(200)
state(true, false)
assert(pins:Pin(path, { kind = "slider", value = 200 }))
assert(pins:IsPinned(path))
click(undo)
assert(boss.width == 200 and pins:GetEntry(path).value == 200)
assert(boss.position.offsetX == -280, "one click must skip the pinned edit")
state(false, true)

-- Changing a sort option materializes the implicit role order. Undo
-- must restore the absence of an override as well as the original key.
raid.sortByRole, raid.roleOrder, raid.sortMethod = true, nil, "INDEX"
local roleList
local buildList = ns.QUI_ReorderList.Build
ns.QUI_ReorderList.Build = function(parent, y, spec)
    if spec.items[1] == "TANK" then roleList = spec end
    return buildList(parent, y, spec)
end
surface.SetContextMode("raid")
surface.SetActiveTab("layout")
widget(raid, "sortMethod"):SetValue("NAME")
assert(raid.roleOrder and raid.sortMethod == "NAME")
click(undo)
assert(not raid.roleOrder and raid.sortMethod == "INDEX")
assert(roleList)
roleList.items[1], roleList.items[2] = roleList.items[2], roleList.items[1]
roleList.onChange()
local customOrder = assert(raid.roleOrder)
click(assert(buttons["Reset Member Order"]))
assert(not raid.roleOrder)
click(undo)
assert(raid.roleOrder == customOrder)
click(undo)
assert(not raid.roleOrder)
ns.QUI_ReorderList.Build = buildList

-- Replaying a change must commit a focused text field before rebuilding.
widget(raid, "spacing"):SetValue(8)
local input = widget(root, "hiddenPlayers").editBox
input:SetText("Example")
local focused = input
_G.GetCurrentKeyBoardFocus = function() return focused end
function input:ClearFocus()
    focused = nil
    fire(self, "OnEditFocusLost")
end
click(undo)
assert(not focused and not root.hiddenPlayers and raid.spacing == 8)
click(redo)
assert(root.hiddenPlayers == "Example")
-- Focusing an empty optional name list must preserve the absence of an
-- override and the pending redo, even when replay clears focus itself.
do
    local spotlight = root.raid.spotlight
    assert(spotlight.filterMode == "NAME" and not spotlight.nameList)
    widget(raid, "spacing"):SetValue(9)
    click(undo)
    assert(widget(spotlight, "nameList").isEnabled)
    local empty = widget(spotlight, "nameList").editBox
    function empty:ClearFocus()
        focused = nil
        fire(self, "OnEditFocusLost")
    end
    focused = empty
    fire(empty, "OnEditFocusGained")
    fire(empty, "OnEscapePressed")
    assert(spotlight.nameList == nil)
    state(true, true)
    focused = empty
    fire(empty, "OnEditFocusGained")
    click(redo)
    assert(not focused and spotlight.nameList == nil and raid.spacing == 9)
end
_G.GetCurrentKeyBoardFocus = nil

-- A hidden Spotlight slider must not capture a simultaneous external change.
do
    local spotlight = root.raid.spotlight
    spotlight.filterTank, spotlight.filterHealer = nil, nil
    local slider = widget(spotlight, "frameWidth").slider
    fire(slider, "OnMouseDown")
    slider:SetValue(120)
    fire(slider, "OnValueChanged", 120, true)
    spotlight.spacing = 7
    fire(slider, "OnHide")
    assert(spotlight.frameWidth == 120)
    click(undo)
    assert(spotlight.frameWidth == 100 and spotlight.spacing == 7, "undo claimed a sibling edit")
    assert(not spotlight.filterTank and not spotlight.filterHealer, "width edit changed role filters")
    click(redo)
    assert(spotlight.frameWidth == 120 and spotlight.spacing == 7)
end

surface.SetActiveTab("auras")
local revision = history.auraRevision
local targeted = root.raid.targetedSpells
local maxIcons = targeted.maxIcons
widget(targeted, "maxIcons"):SetValue(maxIcons == 3 and 4 or 3)
click(undo)
assert(targeted.maxIcons == maxIcons and history.auraRevision > revision)

-- Removing a whole element would orphan a pin on one of its controls.
local size = #bucket
click(assert(buttons["Add Filter Strip"]))
local added = assert(bucket[size + 1])
local binding = assert(widget(added, "enabled")._quiPinBinding)
local enabledPath = binding.path or pins:GetResolvedWidgetPath(binding)
assert(pins:Pin(enabledPath, { kind = "checkbox", value = true }))
click(undo)
assert(bucket[size + 1] == added and pins:IsPinned(enabledPath))
widget(targeted, "maxIcons"):SetValue(maxIcons == 3 and 4 or 3)
click(undo)
local canUndo, canRedo = history.Available()
assert(canRedo)
click(widget(added, "enabled").track)
assert(not added.enabled)
state(canUndo, canRedo)

surface.SetActiveTab("layout")
local orientation = widget(raid, "orientation")
local nextOrientation = raid.orientation == "HORIZONTAL" and "VERTICAL" or "HORIZONTAL"
orientation:SetValue(nextOrientation)
local grow, groupGrow = raid.growDirection, raid.groupGrowDirection
assert(pins:Pin("quiGroupFrames.raid.layout.orientation", { kind = "dropdown", value = nextOrientation }))
click(undo)
assert(raid.orientation == nextOrientation and raid.growDirection == grow and raid.groupGrowDirection == groupGrow)

-- A copied section is indivisible. A late pin protects both Spotlight
-- directions without blocking an independent change in another section.
root.raid.spotlight = { orientation = "VERTICAL", growDirection = "DOWN" }
local spotlight = root.raid.spotlight
local oldWidth = root.raid.general.borderSize
local finishCopy = assert(history.BeginCopy("raid", { spotlight = true, general = true }))
spotlight.orientation, spotlight.growDirection = "HORIZONTAL", "RIGHT"
root.raid.general.borderSize = oldWidth == 2 and 3 or 2
finishCopy()
assert(pins:Pin("quiGroupFrames.raid.spotlight.orientation", { kind = "dropdown", value = "HORIZONTAL" }))
assert(history.Replay(false) == "raid")
assert(spotlight.orientation == "HORIZONTAL" and spotlight.growDirection == "RIGHT")
assert(root.raid.general.borderSize == oldWidth)

-- A later edit to one copied color protects the entire healer section.
-- Undo and Redo must still replay the remaining independent section.
do
    local finish = assert(history.BeginCopy("raid", { healer = true, general = true }))
    magic[1], glow.opacity = 0.6, 0.9
    local newWidth = oldWidth == 4 and 5 or 4
    root.raid.general.borderSize = newWidth
    finish()
    magic[1] = 1
    assert(history.Replay(false) == "raid" and root.raid.general.borderSize == oldWidth)
    assert(glow.colors.Magic == magic and magic[1] == 1 and glow.opacity == 0.9)
    assert(history.Replay(true) == "raid" and root.raid.general.borderSize == newWidth)
    assert(magic[1] == 1 and glow.opacity == 0.9)
end

-- Profile operations reset history without necessarily changing modes.
-- Showing the cached Auras page must bind a fresh editor to this generation.
do
    local page = _G.CreateFrame("Frame")
    page:SetSize(800, 640)
    local feature = assert(ns.Settings.Registry:GetFeature("aurasGroupPage"))
    ns.Settings.Schema:RenderFeature(feature, page)
    local previousControl = widget(targeted, "maxIcons")
    history.Reset()
    fire(page._quiSettingsRuntime.sectionHosts.settings, "OnShow")
    local current = widget(targeted, "maxIcons")
    assert(current ~= previousControl)
    current:SetValue(maxIcons == 3 and 4 or 3)
    assert(history.Replay(false) == "raid" and targeted.maxIcons == maxIcons)
end
-- Opening a copied display creates its nested defaults. Those defaults
-- must not count as a conflicting edit when undoing the copy.
do
    surface.SetContextMode("party")
    surface.SetActiveTab("general")
    local from = { id = "from", mode = "tracked", displayType = "healthTint", spells = { 774 } }
    local to = { id = "to", mode = "tracked", displayType = "healthTint", spells = { 8936 },
        auraType = "HELPFUL", showWhenMissing = true, healthTint = { animation = "pulse" } }
    root.party.auras.elements = { ["*"] = { from } }
    local square = { id = "square", mode = "tracked", displayType = "square", spells = { 17 } }
    root.raid.auras.elements = { ["*"] = { to, square } }
    confirmation = nil
    click(assert(buttons["Copy All: Party -> Raid"]))
    assert(confirmation).onAccept()
    assert(to.spells[1] == 774 and not from.healthTint)
    to.healthTint = to.healthTint or {}
    to.color = to.color or { 0.2, 0.8, 0.2, 1 }
    click(undo)
    assert(to.spells[1] == 8936 and to.healthTint.animation == "pulse", "customized tint was lost")
    local restoredSquare = root.raid.auras.elements["*"][2]
    assert(not to.color and not restoredSquare.color, "copy must preserve implicit display colors")
    click(redo)
    assert(to.spells[1] == 774 and not to.healthTint.animation and not from.healthTint)
end
print("groupframes_settings_undo_test: ok")
