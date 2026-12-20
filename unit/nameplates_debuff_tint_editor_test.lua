-- Run the editor against lightweight form controls, including transitions
-- between helpful and harmful and the same tracked spells in a second slot.
local f = assert(io.open("QUI_Options/aura_elements_editor.lua"))
local source = f:read("*a")
f:close()
local ns = {
    L = setmetatable({}, { __index = function(_, k) return k end }),
    QUI_SettingsLayoutShared = { BuildNinePointAnchorOptions = function() return {} end },
}
assert(loadfile("core/aura_elements.lua"))("QUI", ns)
local editor = assert(loadstring((source:gsub("return AurasEditor%s*$", "return AddTrackedConfig"))))("QUI_Options", ns)
local function noop() end
local function label()
    return { SetJustifyH = noop, SetWordWrap = noop, SetNonSpaceWrap = noop }
end
local controls, changes, rebuilds = {}, 0, 0
local function control(key, db, change, options)
    local widget = { key = key, db = db, change = change, options = options }
    controls[key] = widget
    return widget
end
local ctx = {
    GUI = {
        CreateLabel = label,
        CreateFormDropdown = function(_, _, _, options, key, db, change) return control(key, db, change, options) end,
        CreateFormCheckbox = function(_, _, _, key, db, change) return control(key, db, change) end,
        CreateFormSlider = function(_, _, _, _, _, _, key, db, change) return control(key, db, change) end,
        CreateFormColorPicker = function(_, _, _, key, db, change) return control(key, db, change) end,
    },
    _trackedMapViews = {}, detailArea = {}, browsePrefix = "editor:", C = {},
    AddFormRow = noop, AddDetailWidget = noop,
    caps = { debuffTintConditions = true, healthTintAnimation = false, roleGate = false },
    onChange = function() changes = changes + 1 end,
    rebuild = function() rebuilds = rebuilds + 1 end,
}
wipe = function(t) for k in pairs(t) do t[k] = nil end end
local function Choose(key, value)
    local w = assert(controls[key])
    w.db[key] = value
    w.change(value)
end
local e = ns.AuraElements.NewTrackedElement({ 100, 200 }, "healthTint")
editor(ctx, e)
assert(not controls.match, "helpful tint has no debuff conditions")
Choose("auraType", "HARMFUL")
assert(rebuilds == 1)
editor(ctx, e)
assert(e.healthTint.match == "any" and e.healthTint.priority == 0)
assert(controls[100].db[100] == "active" and controls[200].db[200] == "active")
assert(#controls.match.options == 2 and #controls[100].options == 2)
Choose("match", "all")
Choose("priority", 4)
Choose("onlyMine", true)
Choose(200, "missing")
assert(e.healthTint.match == "all" and e.healthTint.priority == 4 and e.onlyMine)
assert(e.healthTint.missing[200] and not e.healthTint.missing[100] and changes == 5)
editor(ctx, e)
assert(controls[200].db[200] == "missing")
Choose(200, "active")
assert(not next(e.healthTint.missing))
Choose(100, "missing")
table.remove(e.spells, 1)
editor(ctx, e)
assert(not next(e.healthTint.missing), "removing a tracked spell drops its missing flag")
local second = ns.AuraElements.NewTrackedElement({ 200 }, "healthTint")
second.auraType = "HARMFUL"
editor(ctx, second)
Choose(200, "missing")
assert(not next(e.healthTint.missing) and second.healthTint.missing[200], "independent tint slots")
local resolve = ns.AuraElements.ResolveTrackedSpellID
ns.AuraElements.ResolveTrackedSpellID = function(id) return id == 200 and 201 or id end
ns.AuraElements.NormalizeElement(second)
assert(second.spells[1] == 201 and second.healthTint.missing[201] and not second.healthTint.missing[200])
ns.AuraElements.ResolveTrackedSpellID = resolve
ctx.caps.debuffTintConditions = nil
controls = {}
editor(ctx, second)
assert(not controls.match and not controls.priority and not controls[201], "nameplate controls stay local")
print("OK: nameplate debuff tint editor")
