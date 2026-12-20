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
