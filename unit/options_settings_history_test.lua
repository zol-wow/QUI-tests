-- Load the shipped controls, bindings, pins and history in the options harness.
local file = assert(io.open("tools/generate_search_cache.lua", "rb"))
local source = file:read("*a")
file:close()
local cut = assert(source:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
local ns = assert(loadstring(source:sub(1, cut - 1) .. "\nreturn ns", "@settings-history"))()
local GUI, db = QUI.GUI, QUI.db
local history = assert(GUI.SettingsHistory)
local callbacks, pending = {}, {}
local profileName = "Test"
db.profile, db.global, db.char = { general = { optionsMotion = false } }, {}, {}
db.RegisterCallback = function(_, event, handler) callbacks[event] = handler end
db.GetCurrentProfile = function() return profileName end
local function flush()
    while #pending > 0 do table.remove(pending, 1)() end
end
_G.C_Timer.After = function(_, handler) pending[#pending + 1] = handler end
local realCreate = CreateFrame
_G.CreateFrame = function(kind, ...)
    local node = realCreate(kind, ...)
    if select(1, ...) == "QUI_ConfirmDialog" then _G.QUI_ConfirmDialog = node end
    local scripts = {}
    function node:SetScript(event, handler) scripts[event] = handler end
    function node:GetScript(event) return scripts[event] end
    function node:HookScript(event, handler)
        local before = scripts[event]
        scripts[event] = function(...)
            if before then before(...) end
            handler(...)
        end
    end
    function node:Fire(event, ...) return assert(scripts[event], event)(self, ...) end
    if kind == "Slider" then
        local thumb = node:CreateTexture()
        node.GetThumbTexture = function() return thumb end
    end
    return node
end

local frame = CreateFrame("Frame")
frame.footerBar = CreateFrame("Frame", nil, frame)
frame.footerBar:SetWidth(720)
frame._footerReloadBtn = CreateFrame("Button", nil, frame.footerBar)
local picker = CreateFrame("Frame")
_G.ColorPickerFrame = picker
picker:Hide()
local noop = function() end
GUI.CreateMainFrame = function() return frame end
GUI.MainFrame = frame
GUI.AddSidebarSearchBar, GUI.AddToolsStripButton, GUI.SeedStaticSearchRoutesFromTiles = noop, noop, noop
GUI.SelectFeatureTile, GUI.LayoutSidebarGroups, ns.QUI_Options.RegisterAllFeatureTiles = noop, noop, noop
local buttons = {}
local createButton = GUI.CreateButton
function GUI:CreateButton(parent, text, ...)
    buttons[text] = createButton(self, parent, text, ...)
    return buttons[text]
end
GUI:InitializeOptions()
local back, forward = assert(buttons.Undo), assert(buttons.Redo)
local function state(canUndo, canRedo)
    assert(back.state.enabled == canUndo and forward.state.enabled == canRedo, "history buttons out of sync")
end
state(false, false)
local function undo() assert(history.Replay(false), "expected undo") end
local function redo() assert(history.Replay(true), "expected redo") end
local a, b = CreateFrame("Frame", nil, frame), CreateFrame("Frame", nil, frame)
local settings = { enabled = false, size = 10, title = "Start", mode = "left", offset = 8 }
db.profile.demo = settings
local active, refreshes = nil, 0
local function apply(value)
    active = value
    refreshes = refreshes + 1
end
local toggle = GUI:CreateFormToggle(a, "Enable", "enabled", settings, apply)
local square = GUI:CreateFormSquareCheckbox(b, "Enable", "enabled", settings, nil)
local inverse = GUI:CreateFormToggleInverted(b, "Invert", "enabled", settings, apply)
local slider = GUI:CreateFormSlider(b, "Size", 0, 100, 1, "size", settings, apply, { deferOnDrag = true })
local sibling = GUI:CreateFormSlider(a, nil, 0, 100, 1, "size", settings)
state(false, false)
toggle.track:Fire("OnClick")
state(true, false)
assert(active == true and settings.enabled)
local function drag(widget, ...)
    widget.slider:Fire("OnMouseDown")
    for _, value in ipairs({ ... }) do
        widget.slider:SetValue(value)
        widget.slider:Fire("OnValueChanged", value, true)
    end
    assert(not history.Replay(false), "a drag must finish before replay")
    widget.slider:Fire("OnMouseUp")
end
a:Hide()
drag(slider, 14, 17, 26)
assert(active == 26 and refreshes == 2, "one deferred callback at drag end")
back:Fire("OnClick")
assert(active == 10 and settings.size == 10 and slider.slider:GetValue() == 10 and sibling.slider:GetValue() == 10)
state(true, true)
undo()
assert(settings.enabled == false and active == false and not square.checked and inverse.checked)
state(false, true)
forward:Fire("OnClick")
assert(active == true and settings.enabled and square.checked and not inverse.checked)
redo()
assert(settings.size == 26 and active == 26)
undo()
slider:SetValue(10)
state(true, true)
square:SetValue(false)
state(true, false)
undo()
inverse:SetValue(true)
assert(not settings.enabled)
undo()
assert(settings.enabled and not inverse.checked)
history.Reset()
slider:SetValue(5, true)
slider:Refresh()
state(false, false)
drag(sibling, 25, 30, 45, 50)
flush()
undo()
assert(settings.size == 5)
state(false, true)

-- Shortcut routing must leave all edit boxes (including search) alone.
local combat, focus, ctrl, shift, alt, propagate
_G.InCombatLockdown = function() return combat or false end
_G.GetCurrentKeyBoardFocus = function() return focus end
_G.IsControlKeyDown = function() return ctrl end
_G.IsShiftKeyDown = function() return shift end
_G.IsAltKeyDown = function() return alt end
function frame:SetPropagateKeyboardInput(value)
    assert(not combat, "keyboard propagation is protected in combat")
    propagate = value
end
local function keyPress(key)
    propagate = nil
    frame:Fire("OnKeyDown", key)
    return propagate
end
ctrl = true
assert(keyPress("Y") == false and settings.size == 50)
focus = slider.editBox
assert(keyPress("Z") and settings.size == 50)
frame._searchBox = CreateFrame("EditBox", nil, frame)
focus = frame._searchBox
assert(keyPress("Z") and settings.size == 50)
focus, combat = nil, true
assert(keyPress("Z") == nil and not history.Replay(false) and settings.size == 50)
combat, alt = false, true
assert(keyPress("Z") and settings.size == 50)
alt = false
assert(keyPress("Z") == false and settings.size == 5)
shift = true
assert(keyPress("Z") == false and settings.size == 50)
shift, ctrl = false, false
assert(keyPress("Z") and settings.size == 50)
history.Reset()
do
    slider:SetValue(60)
    ctrl = true
    GUI:ShowConfirmation({ title = "Confirm", message = "Pending" })
    keyPress("Z")
    assert(settings.size == 60 and not history.Replay(false))
    _G.QUI_ConfirmDialog:Hide()
    undo()
    local blank = GUI:CreateFormEditBox(b, "Optional", "optional", settings, apply)
    blank.editBox:Fire("OnEditFocusGained")
    blank.editBox:Fire("OnEscapePressed")
    blank.editBox:Fire("OnEditFocusLost")
    assert(settings.optional == nil)
    state(false, true)
    GUI:ShowConfirmation({ title = "Confirm", message = "Pending" })
    keyPress("Y")
    state(false, true)
    _G.QUI_ConfirmDialog:Hide()
    ctrl = false
    history.Reset()
end
local input = GUI:CreateFormEditBox(b, "Title", "title", settings, apply, { live = true })
for _, text in ipairs({ "A", "AB", "ABC" }) do
    input.editBox:SetText(text)
    input.editBox:Fire("OnTextChanged", true)
end
input.editBox:Fire("OnEditFocusLost")
assert(settings.title == "ABC")
undo()
state(false, true)
assert(active == "Start" and input.editBox:GetText() == active)
redo()
assert(settings.title == "ABC" and input.editBox:GetText() == active)

-- Store raw overrides independently of inherited values.
GUI:RegisterFormFallback(settings, { inherited = 17 })
local fallback = GUI:CreateFormSlider(b, nil, 1, 100, 1, "inherited", settings, apply)
fallback:SetValue(32)
undo()
assert(settings.inherited == nil and fallback.slider:GetValue() == 17 and active == 17)
redo()
assert(settings.inherited == 32)
local chooser = GUI:CreateFormDropdown(b, "Mode", {
    { text = "Left", value = "left" }, { text = "Right", value = "right" },
}, "mode", settings, function(value)
    if value == "right" then settings.offset = 0 end
    apply(value)
end)
chooser:SetValue("right")
assert(settings.offset == 0)
undo()
assert(settings.offset == 8 and settings.mode == "left" and chooser.selectedValue == "left" and active == "left")
redo()
assert(settings.offset == 0)
settings.offset = 6
assert(not history.Replay(false) and settings.mode == "right" and settings.offset == 6, "linked edits must validate atomically")
history.Reset()

-- Exercise the shipped pin store, including divergence and re-pinning.
local pins = ns.Settings.Pins
local function pin()
    assert(pins:Pin("demo.size", { kind = "slider", value = settings.size }))
end
pin()
local entry = assert(pins:GetEntry("demo.size"))
slider:SetValue(51)
assert(entry.value == 51)
undo()
assert(entry.value == 50 and settings.size == entry.value)
redo()
assert(entry.value == 51 and settings.size == entry.value)
entry.value = 52
assert(not history.Replay(false) and settings.size == 51 and entry.value == 52)
pins:DropPath("demo.size")
slider:SetValue(52)
pin()
assert(not history.Replay(false) and settings.size == 52)
slider:SetValue(53)
pins:DropPath("demo.size")
pin()
assert(not history.Replay(false) and settings.size == 53, "a different pin is a different owner")
pins:DropPath("demo.size")
history.Reset()

-- Native setup can fire swatchFunc. Retail cancels before hiding, Forever after.
local selected
function picker:SetupColorPickerAndShow(info)
    self.info = info
    info.swatchFunc()
    self:Show()
end
function picker:GetColorRGB() return self.rgb[1], self.rgb[2], self.rgb[3] end
function picker:GetColorAlpha() return self.alpha end
local function preview(widget)
    widget.swatch:Fire("OnClick")
    picker.rgb, picker.alpha = { .1, .2, .5 }, .2
    picker.info.swatchFunc()
    picker.rgb, picker.alpha = { .3, .7, .8 }, .6
    picker.info.swatchFunc()
end
local function dismiss()
    picker:Hide()
    picker:Fire("OnHide")
end
local function cancel()
    picker.info.cancelFunc(picker.info)
end
settings.tint = { 1, .9, .8 }
local swatch = GUI:CreateFormColorPicker(b, "Tint", "tint", settings, function(...) selected = { ... } end)
preview(swatch)
assert(selected[1] == .3 and selected[4] == .6 and not history.Replay(false))
dismiss()
flush()
undo()
assert(settings.tint[1] == 1 and settings.tint[4] == nil and selected[4] == 1)
state(false, true)
preview(swatch)
cancel()
dismiss()
flush()
assert(settings.tint[4] == nil and settings.tint[1] == 1)
state(false, true)
ns.Client = { isForever = true }
local inheritedColor = GUI:CreateFormColorPicker(b, "Color", "color", settings, apply)
preview(inheritedColor)
picker.alpha = .8
picker.info.opacityFunc()
assert(settings.color[4] == .8)
dismiss()
cancel()
flush()
assert(settings.color == nil)
state(false, true)
redo()
assert(settings.tint[1] == .3 and settings.tint[4] == .6 and selected[4] == .6)
preview(swatch)
dismiss()
picker.rgb = { .4, .5, .6 }
picker.info.swatchFunc()
flush()
assert(settings.tint[1] == .4)
undo()
assert(settings.tint[1] == .3)
settings.tint[2] = .25
assert(not history.Replay(true) and settings.tint[2] == .25, "in-place color drift must invalidate redo")
history.Reset()

-- A declined panel hide can replace the active callbacks without an
-- intervening OnHide. The two swatches still need independent steps.
do
    local hide = _G.HideUIPanel
    _G.HideUIPanel = function(panel) assert(panel == picker) end
    settings.tint = { 1, .9, .8 }
    preview(swatch)
    inheritedColor.swatch:Fire("OnClick")
    flush()
    picker.rgb, picker.alpha = { .5, .2, .4 }, .7
    picker.info.swatchFunc()
    dismiss()
    flush()
    assert(settings.tint[1] == .3 and settings.color[1] == .5)
    undo()
    assert(settings.tint[1] == .3 and settings.color == nil, "second color not recorded")
    undo()
    assert(settings.tint[1] == 1 and settings.color == nil)
    redo()
    redo()
    assert(settings.tint[1] == .3 and settings.color[1] == .5)
    _G.HideUIPanel = hide
    settings.color = nil
    history.Reset()
end

-- A native cancel must restore the exact pinned RGB value, including no alpha.
settings.tint = { 1, .9, .8 }
assert(pins:Pin("demo.tint", { kind = "color", value = settings.tint }))
preview(swatch)
cancel()
dismiss()
flush()
assert(pins:GetEntry("demo.tint").value[4] == nil and settings.tint[4] == nil)
pins:DropPath("demo.tint")
swatch.swatch:Fire("OnClick")
picker.rgb, picker.alpha = { 1, .9, .8 }, 1
picker.info.swatchFunc()
dismiss()
flush()
state(false, false)
assert(settings.tint[4] == nil, "confirming the original color does not create an override")
preview(swatch)
settings.tint = { .9, .9, .9 }
cancel()
dismiss()
flush()
state(false, false)
assert(settings.tint[1] == .9, "a stale picker must not overwrite an external change")

-- Combat can hide the panel before a deferred drag ends or the picker cancels.
do
    local afterCombat
    _G.EventUtil = { RegisterOnceFrameEventAndCallback = function(event, fn)
        assert(combat and event == "PLAYER_REGEN_ENABLED")
        afterCombat = fn
    end }
    local before = refreshes
    slider.slider:Fire("OnMouseDown")
    slider.slider:SetValue(64)
    slider.slider:Fire("OnValueChanged", 64, true)
    combat = true
    slider.slider:Fire("OnHide")
    assert(refreshes == before and not history.Replay(false))
    combat = false
    afterCombat()
    assert(active == 64 and refreshes == before + 1)
    undo()
    assert(settings.size == 53)
    preview(swatch)
    combat = true
    cancel()
    dismiss()
    flush()
    assert(settings.tint[1] == .9 and selected[1] == .3)
    combat = false
    afterCombat()
    assert(selected[1] == .9)
    state(false, true)
    history.Reset()
end

-- Search and multiple pages share one history. Resolve new instances after teardown.
local descriptor = { dbPath = "profile.demo", kind = "slider", dbKey = "size", min = 1, max = 100, step = 1 }
local search = GUI:CreateSearchWidgetFromDescriptor(b, { label = "Size", widgetDescriptor = descriptor })
search:SetValue(88)
assert(slider.slider:GetValue() == 88)
undo()
assert(settings.size == 53 and slider.slider:GetValue() == 53 and search.slider:GetValue() == 53 and active == 53)
local other = { [2] = { ["a.b"] = { enabled = true } } }
db.char.entries = other
local numeric = GUI:CreateFormToggle(b, "Nested", "enabled", other[2]["a.b"], apply)
numeric:SetValue(false)
undo()
assert(other[2]["a.b"].enabled == true)
db.global.options = { enabled = false }
local host = CreateFrame("Frame", nil, frame)
host._quiProviderSync = { providerKey = "test" }
local old = GUI:CreateFormToggle(host, "Global", "enabled", db.global.options, apply)
old:SetValue(true)
GUI:CleanupWidgetTree(host)
local provider, rebuilt
ns.Settings.RenderAdapters.NotifyProviderChanged = function(name, options)
    assert(options.structural)
    provider = name
end
local replacement = GUI:CreateFormToggle(b, "Global", "enabled", db.global.options, function(value)
    rebuilt = value
end)
undo()
assert(provider == "test" and rebuilt == false and replacement.checked == false and active == true)
GUI:CleanupWidgetTree(replacement)
local runtimeRefresh = 0
ns.Registry = { RefreshAll = function() runtimeRefresh = runtimeRefresh + 1 end, RefreshByCategories = noop }
redo()
assert(runtimeRefresh == 1 and rebuilt == false and db.global.options.enabled)
history.Reset()

-- Session-only, scratch, module and independently managed editors must not leak in.
local scratch = GUI:CreateFormToggle(b, "Preview", "enabled", {}, apply)
scratch:SetValue(true)
local transient = { _quiTransientOptionsProxy = true }
db.profile.proxy = transient
GUI:CreateFormToggle(b, "Transient", "enabled", transient, apply):SetValue(true)
local outside = GUI:CreateFormToggle(CreateFrame("Frame"), "Other window", "enabled", settings, apply)
outside:SetValue(false)
toggle._quiBeginFormEdit = noop
toggle:SetValue(true)
toggle._quiBeginFormEdit = nil
toggle._quiModuleFeatureId = "test"
toggle:SetValue(false)
toggle._quiModuleFeatureId = nil
state(false, false)

-- Never follow a recycled path, stale field, or unreadable value.
slider:SetValue(89)
db.profile.demo = { size = 89 }
assert(not history.Replay(false) and db.profile.demo.size == 89 and settings.size == 89)
db.profile.demo = settings
slider:SetValue(90)
settings.size = 93
assert(not history.Replay(false) and settings.size == 93)
slider:SetValue(91)
local secret = dofile("tests/helpers/secret_sentinel.lua").MakeSecretSentinel()
local isSecret = ns.Helpers.IsSecretValue
ns.Helpers.IsSecretValue = function(value) return rawequal(value, secret) end
settings.size = secret
assert(not history.Replay(false) and rawequal(settings.size, secret))
assert(not history.Begin(slider))
ns.Helpers.IsSecretValue = isSecret
settings.size = 10

for _, event in ipairs({ "OnProfileCopied", "OnProfileReset", "OnProfileChanged" }) do
    slider:SetValue(15)
    state(true, false)
    callbacks[event]()
    state(false, false)
    settings.size = 10
end
slider:SetValue(20)
profileName = "Other"
assert(not history.Replay(false) and settings.size == 20)
slider:SetValue(21)
local previous = db.profile
db.profile = { demo = { size = 21 } }
assert(not history.Replay(false) and db.profile.demo.size == 21)
db.profile = previous
preview(swatch)
dismiss()
callbacks.OnProfileReset()
flush()
state(false, false)

-- Bounded, and reversing direction must never record a separate edit.
settings.size = 0
for value = 1, 58 do slider:SetValue(value) end
for _ = 1, 50 do undo() end
state(false, true)
assert(settings.size == 8 and not history.Replay(false))
for _ = 1, 50 do redo() end
state(true, false)
assert(settings.size == 58 and not history.Replay(true))

-- Walk real page builders, their nested rows and dependent control callbacks.
do
    history.Reset()
    ns.Addon.db = db
    local crosshair = { changeColorOnRange = false, enableMeleeRangeCheck = true }
    local distance = { dynamicColor = false, useClassColor = true }
    db.profile.crosshair, db.profile.rangeCheck = crosshair, distance
    local function control(target, key)
        return assert(GUI.WidgetInstances[tostring(target) .. "_" .. key], key)[1]
    end
    local paints = 0
    ns.QUI_Options.RefreshCrosshair = function() paints = paints + 1 end
    ns.QUI_Options.RefreshRangeCheck = noop
    local gameplay = CreateFrame("Frame", nil, frame)
    local qol = CreateFrame("Frame", nil, frame)
    ns.QUI_CrosshairOptions.BuildCrosshairTab(gameplay)
    local range = control(crosshair, "changeColorOnRange")
    local melee = control(crosshair, "enableMeleeRangeCheck")
    assert(not melee.isEnabled)
    range.track:Fire("OnClick")
    assert(melee.isEnabled and paints == 1)
    gameplay:Hide()
    ns.QUI_QoLOptions.BuildGeneralTab(qol, nil, "targetDistance")
    control(distance, "dynamicColor").track:Fire("OnClick")
    assert(distance.dynamicColor and not distance.useClassColor)
    undo()
    assert(not distance.dynamicColor and distance.useClassColor and control(distance, "useClassColor").checked)
    undo()
    assert(not melee.isEnabled and paints == 2 and not crosshair.changeColorOnRange)
    redo()
    redo()
    assert(melee.isEnabled and paints == 3 and distance.dynamicColor and not distance.useClassColor)
    state(true, false)
    local anchor = { parent = "screen", offsetX = 45, offsetY = -19 }
    db.profile.frameAnchoring = { playerFrame = anchor }
    ns.QUI_Anchoring = { GetAnchorTargetList = function()
        return { { value = "screen", text = "Screen" }, { value = "targetFrame", text = "Target" } }
    end }
    local _, widgets = ns.QUI_Anchoring_Options:BuildAnchoringSection(qol, "playerFrame", { noHeader = true }, 0)
    widgets.anchorDropdown:SetValue("targetFrame")
    assert(anchor.offsetX == 0 and anchor.offsetY == 0)
    undo()
    assert(anchor.parent == "screen" and anchor.offsetX == 45 and widgets.sliderY.slider:GetValue() == -19)
    redo()
    assert(anchor.parent == "targetFrame" and anchor.offsetX == 0 and anchor.offsetY == 0)
    history.Reset()
    local _, lazy = ns.QUI_Anchoring_Options:BuildAnchoringSection(qol, "chatFrame1", { noHeader = true }, 0)
    assert(db.profile.frameAnchoring.chatFrame1 == nil)
    drag(lazy.sliderX, 20, 33)
    local saved = assert(db.profile.frameAnchoring.chatFrame1)
    lazy.anchorDropdown:SetValue("targetFrame")
    undo()
    assert(saved.offsetX == 33 and saved.parent == "screen" and lazy.sliderX.slider:GetValue() == 33)
    undo()
    assert(db.profile.frameAnchoring.chatFrame1 == nil and lazy.sliderX.slider:GetValue() == 0)
    redo()
    redo()
    assert(db.profile.frameAnchoring.chatFrame1 == saved and saved.offsetX == 0 and saved.parent == "targetFrame")
    lazy.keepInPlace:SetValue(false)
    undo()
    assert(saved.keepInPlace and lazy.keepInPlace.checked)
end

-- Build actual editors so proxy bindings, dependent writes and callbacks run together.
local function bound(target, key)
    return assert(GUI.WidgetInstances[tostring(target) .. "_" .. key], key)[1]
end
local function buildControls(build)
    local out = {}
    local original = ns.QUI_Options.BuildSettingRow
    ns.QUI_Options.BuildSettingRow = function(parent, label, widget, ...)
        if widget._syncDBKey then out[widget._syncDBKey] = widget end
        return original(parent, label, widget, ...)
    end
    build(CreateFrame("Frame", nil, frame))
    ns.QUI_Options.BuildSettingRow = original
    return out
end

-- Presets and custom colors share a single user action, even when the picker cancels.
do
    history.Reset()
    local general = db.profile.general
    general.themePreset, general.skinUseClassColor = "Custom", false
    general.addonAccentColor = { .8, .2, .4 }
    local refreshAccent = GUI.RefreshAccentColor
    GUI.RefreshAccentColor = noop
    local host = CreateFrame("Frame", nil, frame)
    ns.QUI_SkinningOptions.BuildThemeColorsTab(host)
    local preset, accent = bound(general, "themePreset"), bound(general, "addonAccentColor")
    local function expect(name, class, red)
        assert(general.themePreset == name and general.skinUseClassColor == class, name)
        assert(general.addonAccentColor[1] == red and GUI.Colors.accent[1] == red, "accent mismatch for " .. name)
        assert(preset.selectedValue == name, "stale preset dropdown")
    end
    preset:SetValue("Horde")
    local horde = general.addonAccentColor[1]
    undo()
    expect("Custom", false, .8)
    assert(general.addonAccentColor[4] == nil)
    state(false, true)
    redo()
    expect("Horde", false, horde)
    preset:SetValue("Class Colored")
    local classRed = general.addonAccentColor[1]
    preview(accent)
    cancel()
    dismiss()
    flush()
    expect("Class Colored", true, classRed)
    preview(accent)
    dismiss()
    flush()
    expect("Custom", false, .3)
    undo()
    expect("Class Colored", true, classRed)
    undo()
    expect("Horde", false, horde)
    redo()
    redo()
    expect("Custom", false, .3)
    undo()
    accent.SetColor(.2, .6, .1, 1)
    undo()
    expect("Class Colored", true, classRed)
    redo()
    expect("Custom", false, .2)
    preset:SetValue("Horde")
    general.addonAccentColor[1] = .9
    assert(not history.Replay(false) and general.themePreset == "Horde", "validate linked colors before writing")
    GUI:CleanupWidgetTree(host)
    history.Reset()
    local searchAccent = GUI:CreateSearchWidgetFromDescriptor(b, {
        label = "Accent",
        widgetDescriptor = { dbPath = "profile.general", kind = "colorpicker", dbKey = "addonAccentColor",
            featureId = "themeColorsPage", options = { noAlpha = true } },
    })
    preview(searchAccent)
    dismiss()
    flush()
    assert(general.themePreset == "Custom" and general.addonAccentColor[1] == .3)
    GUI:CleanupWidgetTree(searchAccent)
    undo()
    assert(general.themePreset == "Horde" and general.addonAccentColor[1] == .9 and GUI.Colors.accent[1] == .9)
    redo()
    assert(general.themePreset == "Custom" and GUI.Colors.accent[1] == .3)
    flush()
    GUI.RefreshAccentColor = refreshAccent
end

-- Reused element detail controls can move to a new numeric path.
do
    history.Reset()
    local bucket = { {}, { iconSize = 12 } }
    db.profile.elements = bucket
    local icon = GUI:CreateFormSlider(b, "Icon Size", 1, 60, 1, "iconSize", bucket[2])
    icon:SetValue(18)
    table.remove(bucket, 1)
    bucket[2] = { iconSize = 18 }
    icon:SetValue(21)
    undo()
    assert(bucket[1].iconSize == 18)
    assert(not history.Replay(false) and bucket[2].iconSize == 18)
    redo()
    assert(bucket[1].iconSize == 21 and bucket[2].iconSize == 18)
end

-- Search controls update the same runtime fields as the original pages.
do
    history.Reset()
    local ch = db.profile.crosshair
    ch.r, ch.g, ch.b, ch.a, ch.lineColor = 1, .9, .8, .7, { 1, .9, .8, .7 }
    local sr = { vigorFontSize = 12, speedFontSize = 9 }
    db.profile.skyriding = sr
    local searchColor = GUI:CreateSearchWidgetFromDescriptor(b, { label = "Crosshair",
        widgetDescriptor = { dbPath = "profile.crosshair", dbKey = "lineColor", kind = "colorpicker", featureId = "crosshair" } })
    local searchSize = GUI:CreateSearchWidgetFromDescriptor(b, { label = "Vigor",
        widgetDescriptor = { dbPath = "profile.skyriding", dbKey = "vigorFontSize", kind = "slider", min = 8, max = 24, step = 1,
            featureId = "skyriding" } })
    preview(searchColor)
    dismiss()
    flush()
    assert(ch.r == .3 and ch.a == .6)
    drag(searchSize, 15, 17)
    assert(sr.speedFontSize == 17)
    GUI:CleanupWidgetTree(searchColor)
    GUI:CleanupWidgetTree(searchSize)
    undo()
    assert(sr.speedFontSize == 9 and sr.vigorFontSize == 12)
    undo()
    assert(ch.r == 1 and ch.g == .9 and ch.b == .8 and ch.a == .7 and ch.lineColor[1] == 1)
    redo()
    redo()
    assert(sr.speedFontSize == 17 and ch.r == .3 and ch.a == .6)
end

-- Layout callbacks choose defaults only on a fresh edit. Replaying restores the saved plan.
do
    db.profile.quiGroupFrames = {}
    ns.Settings.RenderAdapters.NotifyProviderChanged = noop
    local previewMode
    _G.QUI_RefreshGroupFramePreview = function(mode) previewMode = mode end
    for _, mode in ipairs({ "party", "raid" }) do
        history.Reset()
        local layout = { orientation = "HORIZONTAL", growDirection = "LEFT", groupGrowDirection = "UP",
            sortByRole = true, sortMethod = "INDEX" }
        db.profile.quiGroupFrames[mode] = { layout = layout }
        local host = CreateFrame("Frame", nil, frame)
        ns.QUI_GroupFramesSettingsSurface.BindHistory({ row = host, dropdown = { SetValue = noop } })
        ns.QUI_GroupFramesSettingsSchema.RenderLayoutTab(host, mode)
        bound(layout, "orientation"):SetValue("VERTICAL")
        assert(layout.growDirection == "DOWN" and layout.groupGrowDirection == "RIGHT")
        previewMode = nil
        undo()
        assert(layout.orientation == "HORIZONTAL" and layout.growDirection == "LEFT" and layout.groupGrowDirection == "UP")
        assert(previewMode == mode)
        redo()
        assert(layout.orientation == "VERTICAL" and layout.groupGrowDirection == "RIGHT")
        for _, key in ipairs({ "sortMethod", "sortByClass" }) do
            bound(layout, key):SetValue(key == "sortMethod" and "NAME" or true)
            local order = assert(layout.roleOrder)
            undo()
            assert(layout.roleOrder == nil and layout.sortMethod == "INDEX" and layout.sortByClass == nil)
            assert(not ns.QUI_GroupFrameOrder.Resolve(layout, mode == "raid").custom)
            redo()
            assert(layout.roleOrder == order)
            undo()
        end
        bound(layout, "sortByRole"):SetValue(false)
        undo()
        assert(layout.sortByRole and layout.roleOrder == nil)
        redo()
        assert(layout.sortByRole == false)
        if mode == "raid" then
            local spotlight = db.profile.quiGroupFrames.raid.spotlight
            spotlight.orientation, spotlight.growDirection = "HORIZONTAL", "LEFT"
            bound(spotlight, "orientation"):SetValue("VERTICAL")
            undo()
            assert(spotlight.orientation == "HORIZONTAL" and spotlight.growDirection == "LEFT")
            redo()
            assert(spotlight.growDirection == "DOWN")
        end
        host:Hide()
        host:Fire("OnHide")
    end
    _G.QUI_RefreshGroupFramePreview = nil
end

-- Local histories own their visible editor, including an empty stack. A
-- hidden cached page must return keyboard and footer control to the panel.
do
    history.Reset()
    local size = settings.size
    slider:SetValue(size + 1)
    local surface, schema = ns.QUI_GroupFramesSettingsSurface, ns.QUI_GroupFramesSettingsSchema
    local context = { row = CreateFrame("Frame", nil, frame) }
    local mode, refreshed, repaints = nil, 0, 0
    context.dropdown = { SetValue = function(_, value, silent)
        assert(silent)
        mode = value
    end }
    local stored, localValue = false, false
    local localHistory = {
        Available = function() return localValue, stored and not localValue end,
        Replay = function(forward)
            if not stored or localValue == forward then return end
            localValue = forward
            return "party", { layout = true }
        end,
    }
    ns.QUI_GroupFramesHistory = localHistory
    schema.RefreshHistory = function(group, sections)
        assert(group == mode and sections.layout)
        refreshed = refreshed + 1
    end
    context.row:Hide()
    surface.BindHistory(context)
    assert(back:IsShown())
    context.row:Show()
    context.row:Fire("OnShow")
    assert(not back:IsShown() and not forward:IsShown())
    ctrl = true
    assert(keyPress("Z") == false and settings.size == size + 1 and refreshed == 0)
    toggle._quiBeginFormEdit = noop
    toggle:SetValue(true)
    toggle._quiBeginFormEdit = nil
    stored, localValue = true, true
    assert(keyPress("Z") == false and not localValue and refreshed == 1)
    assert(keyPress("Y") == false and localValue and refreshed == 2)
    local layout = db.profile.quiGroupFrames.party.layout
    local spacing = bound(layout, "spacing")
    layout.spacing = 2
    local pinPath = "quiGroupFrames.party.layout.spacing"
    assert(pins:Pin(pinPath, { kind = "slider", value = 2 }))
    spacing._quiBeginFormEdit = noop
    spacing:SetValue(4)
    assert(layout.spacing == 4 and pins:GetEntry(pinPath).value == 4)
    assert(keyPress("Z") == false and layout.spacing == 2 and pins:GetEntry(pinPath).value == 2)
    assert(keyPress("Y") == false and layout.spacing == 4 and refreshed == 2)
    undo()
    spacing._quiBeginFormEdit = nil
    pins:DropPath(pinPath)
    context.row:Hide()
    context.row:Fire("OnHide")
    assert(back:IsShown() and forward:IsShown())
    assert(keyPress("Z") == false and settings.size == size and settings.enabled)
    state(false, true)
    context.row = CreateFrame("Frame", nil, frame)
    surface.BindHistory(context, function() repaints = repaints + 1 end)
    state(true, false)
    back:Fire("OnClick")
    assert(repaints == 1 and not localValue)
    context.row:Hide()
    context.row:Fire("OnHide")
    state(false, true)
    assert(not localHistory.onChanged)
    history.Reset()
    local recorded = 0
    function localHistory.Bind(host, group)
        assert(group == "party")
        host._quiBeginFormEdit = function(widget)
            assert(widget._syncDBTable == layout and widget._syncDBKey == "spacing")
            return function()
                recorded = recorded + 1
                stored, localValue = true, true
            end
        end
    end
    function localHistory.Replay(value)
        localValue = value
        layout.spacing = value and 6 or 2
        return "party", { layout = true }
    end
    local inline = GUI:CreateSearchWidgetFromDescriptor(b, { label = "Party Spacing",
        widgetDescriptor = { dbPath = "profile.quiGroupFrames.party.layout", dbKey = "spacing", kind = "slider",
            min = 0, max = 10, step = 1 } })
    drag(inline, 4, 5, 6)
    assert(recorded == 1)
    undo()
    assert(layout.spacing == 2 and inline.slider:GetValue() == 2)
    redo()
    assert(layout.spacing == 6 and inline.slider:GetValue() == 6)
    inline:Fire("OnHide")
    state(false, false)
    ns.QUI_GroupFramesHistory, schema.RefreshHistory = nil, nil
    ctrl = false
end

-- Applying a snapshot can preserve both table identity and the last edited value.
do
    history.Reset()
    local plates = { enabled = true, health = { width = 200 } }
    db.profile.nameplates = plates
    local plateNS = { Helpers = ns.Helpers }
    assert(loadfile("QUI_Nameplates/nameplates/shared.lua"))("QUI_Nameplates", plateNS)
    local np = plateNS.QUI_Nameplates
    np.GetSettings = function() return plates end
    assert(loadfile("QUI_Nameplates/nameplates/presets.lua"))("QUI_Nameplates", plateNS)
    local presets = np.Presets
    local width = GUI:CreateFormSlider(b, "Width", 10, 500, 1, "width", plates.health)
    assert(presets.SaveProfile("Raid"))
    presets.GetProfileStore().Dungeon = { health = { width = 220 } }
    width:SetValue(220)
    state(true, false)
    assert(not presets.ApplyProfile("Missing"))
    state(true, false)
    assert(presets.ApplyProfile("Dungeon"))
    assert(not history.Replay(false) and plates.health.width == 220 and not presets.IsActiveProfileModified())
    width:SetValue(250)
    undo()
    state(false, true)
    assert(presets.AssignSpec(presets.GetCurrentSpecID(), "Dungeon"))
    assert(presets.SetAutoSwitch(true))
    presets.AutoSwitch()
    state(false, false)
    assert(not history.Replay(true) and plates.health.width == 220)
    width:SetValue(230)
    assert(presets.SaveProfile("New"))
    state(false, false)
end

-- Macro scope changes seed the character's fields, including absent and false values.
do
    history.Reset()
    local shared = { enabled = true, chatNotifications = false, selectedFlask = "shared" }
    local char = { characterSpecific = false, selectedFlask = "old", enabled = false }
    db.profile.general.consumableMacros, db.char.consumableMacros = shared, char
    local macros = buildControls(function(host) ns.QUI_QoLOptions.BuildGeneralTab(host, nil, "consumableMacros") end)
    macros.chatNotifications:SetValue(true)
    macros.characterSpecific:SetValue(true)
    macros.enabled:SetValue(false)
    macros.selectedFlask:SetValue("new")
    undo()
    assert(char.selectedFlask == "shared" and macros.selectedFlask.selectedValue == "shared")
    undo()
    assert(char.enabled and shared.enabled and macros.enabled.checked)
    undo()
    assert(not char.characterSpecific and not char.enabled and char.selectedFlask == "old" and char.chatNotifications == nil)
    assert(macros.enabled.checked and macros.selectedFlask.selectedValue == "shared")
    undo()
    assert(shared.chatNotifications == false and char.chatNotifications == nil)
    state(false, true)
    for _ = 1, 4 do redo() end
    assert(char.characterSpecific and char.chatNotifications and not char.enabled and char.selectedFlask == "new")
    assert(shared.selectedFlask == "shared" and shared.enabled)
end

-- Breakpoints are one sorted, deduplicated vector per spec, not three independent fields.
do
    history.Reset()
    local spec = 102
    local getSpec = ns.Helpers.GetCurrentSpecID
    ns.Helpers.GetCurrentSpecID = function() return spec end
    local bars = ns.QUI_ResourceBarsSettingsBuilders
    db.profile.powerBar = {}
    db.profile.secondaryPowerBar = { showText = true, textSize = 12,
        textSpecOverrides = { [102] = { showText = false, textSize = 14 }, [103] = { textSize = 11 } } }
    local primary = buildControls(bars.BuildPrimaryPowerSettings)
    local secondary = buildControls(bars.BuildSecondaryPowerSettings)
    local cfg = db.profile.secondaryPowerBar
    for _, panel in ipairs({ primary, secondary }) do
        local perSpec = (panel == primary and db.profile.powerBar or cfg).indicators.perSpec
        history.Reset()
        panel.value1:SetValue("45")
        panel.value2:SetValue("12")
        panel.value3:SetValue("26")
        panel.value1:SetValue("45")
        assert(table.concat(perSpec[spec], ",") == "26,45")
        undo()
        assert(table.concat(perSpec[spec], ",") == "12,26,45")
        assert(panel.value1.editBox:GetText() == "12" and panel.value3.editBox:GetText() == "45")
        undo()
        undo()
        undo()
        assert(next(perSpec[spec]) == nil)
        state(false, true)
        for _ = 1, 4 do redo() end
        assert(table.concat(perSpec[spec], ",") == "26,45" and panel.value3.editBox:GetText() == "")
        perSpec[spec][2] = 50
        assert(not history.Replay(false) and perSpec[spec][2] == 50)
    end
    history.Reset()
    secondary.showText:SetValue(false)
    undo()
    assert(cfg.showText and secondary.showText.checked)
    secondary.textPerSpec:SetValue(true)
    assert(not secondary.showText.checked and secondary.textSize.slider:GetValue() == 14)
    undo()
    assert(secondary.showText.checked and secondary.textSize.slider:GetValue() == 12)
    redo()
    secondary.showText:SetValue(true)
    drag(secondary.textSize, 15, 16, 17)
    undo()
    assert(cfg.textSpecOverrides[102].textSize == 14 and secondary.textSize.slider:GetValue() == 14)
    undo()
    assert(not cfg.textSpecOverrides[102].showText and cfg.showText)
    redo()
    redo()
    assert(cfg.textSpecOverrides[102].textSize == 17 and cfg.textSize == 12)
    spec = 103
    secondary.textSize:SetValue(16)
    undo()
    assert(cfg.textSpecOverrides[103].textSize == 11 and cfg.textSpecOverrides[102].textSize == 17)
    spec = 102
    assert(not history.Replay(true) and cfg.textSpecOverrides[103].textSize == 11, "scope changed during redo")
    ns.Helpers.GetCurrentSpecID = getSpec
end

-- The floating composer reuses the same controls for different spells.
-- Exercise its real proxy, widgets and spell override API without the catalog.
do
    history.Reset()
    local function section(path, first, last)
        local handle = assert(io.open(path, "rb"))
        local code = handle:read("*a")
        handle:close()
        local start = assert(code:find(first, 1, true))
        return code:sub(start, assert(code:find(last, start, true)) - 1)
    end
    local container, saves = {}, 0
    db.profile.ncdm = { essential = container }
    local function lookup(key) return db.profile.ncdm[key] end
    local data = {}
    local api = section("QUI_CDM/cdm/cdm_spelldata.lua", "function CDMSpellData:SetSpellOverride",
        "function CDMSpellData:GetAvailableSpells")
    assert(loadstring("local CDMSpellData,GetContainerDB,CombatGuard,FireChangeCallback=...\n" .. api))(
        data, lookup, InCombatLockdown, function() saves = saves + 1 end)
    local panel = CreateFrame("Frame", nil, UIParent)
    local editor = section("QUI_CDM/cdm/settings/composer.lua", "local ovUI", "ShowOverridePanel = function")
    local getState, getWidget, bind = assert(loadstring([[
        local ns, Helpers, overridePanel, GetContainerDB, GetCDMSpellData, RefreshCDM, RefreshPreview = ...
        local ACCENT_R, ACCENT_G, ACCENT_B = 1, 1, 1
    ]] .. editor .. "\nreturn EnsureOverrideState,GetOverrideWidget,BindOverrideHistory"))(
        ns, ns.Helpers, panel, lookup, function() return data end, noop, noop)
    local ui = getState()
    ui.state = { containerDB = container, parentRow = b, containerKey = "essential", spellID = 42 }
    bind(ui)
    local glow = getWidget(GUI, "glow")
    glow:SetValue(false)
    assert(container.spellOverrides[42].glowEnabled == false)
    undo()
    assert(container.spellOverrides[42] == nil and glow.checked)
    redo()
    assert(saves == 3 and not glow.checked)
    ui.state.spellID = 43
    bind(ui)
    glow:Refresh()
    glow:SetValue(false)
    undo()
    undo()
    assert(glow.checked and next(container.spellOverrides) == nil)
    redo()
    assert(glow.checked and container.spellOverrides[42].glowEnabled == false and not container.spellOverrides[43])
    local size = getWidget(GUI, "size")
    drag(size, 17, 26)
    undo()
    assert(container.spellOverrides[43] == nil and size.slider:GetValue() == 0)
    redo()
    assert(container.spellOverrides[43].sizeOverride == 26)
    local color = getWidget(GUI, "glowColor")
    preview(color)
    dismiss()
    flush()
    undo()
    assert(container.spellOverrides[43].glowColor == nil)
    redo()
    assert(container.spellOverrides[43].glowColor[1] == .3)
    preview(color)
    ui.state.spellID = 44
    bind(ui)
    picker.rgb = { .8, .2, .4 }
    picker.info.swatchFunc()
    dismiss()
    flush()
    assert(container.spellOverrides[44] == nil, "a late picker event must not edit a new spell")
end

-- Full and selective imports can mutate tables in place without profile events.
ns.Client = nil
ns.Addon.db = db
assert(ns.Addon:ImportProfileSelectionFromValidatedPayload({ general = { themePreset = "Horde" } }, { "theme" }))
state(false, false)
slider:SetValue(59)
state(true, false)
assert(ns.Addon:ImportProfileFromValidatedPayload({ general = { themePreset = "Horde" } }))
state(false, false)
print("OK: options settings history")
