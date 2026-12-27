-- Run from the QUI checkout. Drive the editor's bound callbacks, then carry
-- their output through the real selective profile exporter and importer.
local h = dofile("tools/_addon_env.lua").BuildHarness({ noSeed = true })
local ns, E = h.ns, h.ns.AuraElements
local group = h.db.profile.quiGroupFrames
assert(group.party.auras.automaticDebuffPriority == false)
assert(group.raid.auras.automaticDebuffPriority == false)
ns.QUI_SettingsLayoutShared = { BuildNinePointAnchorOptions = function() return {} end }
ns.L = setmetatable({}, { __index = function(_, k) return k end })
local file = assert(io.open("QUI_Options/aura_elements_editor.lua"))
local source = file:read("*a")
file:close()
local stop = assert(source:find("    -- Simple Mode hoists the strip", 1, true))
local configure, whatToShow = assert(loadstring(source:sub(1, stop - 1)
    .. "end\nreturn AddFilterStripConfig, AddWhatToShowRow"))("QUI", ns)
local controls, changes, rebuilds = {}, 0, 0
local ctx = {
    caps = { debuffPriority = true },
    AddFormRow = function() end,
    NotifyChanged = function() changes = changes + 1 end,
    rebuild = function() rebuilds = rebuilds + 1 end,
    GUI = {},
}
function ctx.GUI:CreateFormDropdown(_, _, options, key, db, changed)
    local c = { value = db[key], choices = {} }
    for _, opt in ipairs(options) do c.choices[opt.value] = opt.text end
    function c.UpdateVisual(value) c.value = value end
    function c.choose(value)
        assert(c.choices[value])
        db[key] = value
        changed(value)
    end
    controls[key] = c
    return c
end
local function edit(element)
    controls = {}
    configure(ctx, element)
    whatToShow(ctx, element)
    return controls
end

local first, other = E.NewFilterStripElement("HARMFUL"), E.NewFilterStripElement("HARMFUL")
local controlsForBuff = edit(E.NewFilterStripElement("HELPFUL"))
assert(not controlsForBuff.debuffPriority and not controlsForBuff.whatToShow.choices.bossMagic)
ctx.caps.debuffPriority = nil
local outside = edit(first)
assert(not outside.debuffPriority and not outside.whatToShow.choices.bossMagic)
ctx.caps.debuffPriority = true
first.blacklist[57723] = true
local visible = edit(first)
assert(visible.debuffPriority.value == 4 and first.debuffPriority == nil)
assert(changes == 0 and rebuilds == 0)
visible.debuffPriority.choose(1)
assert(first.debuffPriority == 1 and first.blacklist[57723])
visible.whatToShow.choose("bossMagic")
local cf = E.CompileCandidateFilters(first)
assert(cf.isBossAura and cf.includeDispelTypes.Magic)
assert(edit(first).whatToShow.value == "bossMagic")
edit(other).debuffPriority.choose(0)
assert(other.debuffPriority == 0 and changes == 3 and rebuilds == 3)
local party = group.party.auras
party.automaticDebuffPriority = true
party.elements = { ["*"] = { first, other } }
local snapshot = assert(h.QUICore:ExportProfileSelectionToString({ "groupFramesParty" }))
party.automaticDebuffPriority, party.elements = false, nil
group.raid.auras.automaticDebuffPriority = true
assert(h.QUICore:ImportProfileSelectionFromString(snapshot, { "groupFramesParty" }))
group = h.db.profile.quiGroupFrames
assert(group.raid.auras.automaticDebuffPriority, "party import overwrote raid option")
assert(group.party.auras.automaticDebuffPriority)
local imported = group.party.auras.elements["*"]
assert(imported[1].debuffPriority == 1 and imported[2].debuffPriority == 0)
assert(imported[1].gateBossAura and imported[1].dispelTypes.Magic)
h.db:ResetProfile()
assert(h.db.profile.quiGroupFrames.party.auras.automaticDebuffPriority == false)
assert(h.db.profile.quiGroupFrames.raid.auras.automaticDebuffPriority == false)
print("OK: group frame debuff priority controls, profile import and reset")
