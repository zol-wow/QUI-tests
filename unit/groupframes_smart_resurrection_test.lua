-- Run from QUI root with Lua 5.1. Exercise the real frame routing and both clients'
-- SecureTemplates before inspecting the /cast text passed to C_Macro.RunMacroText.
local combat, class, spec, known, helpful, eventFrame
local names = {
    [774] = "Rejuvenation", [8921] = "Moonfire", [50769] = "Revive", [437138] = "Revive",
    [20484] = "Rebirth", [20739] = "Rebirth", [212040] = "Revitalize", [2006] = "Resurrection",
    [212036] = "Mass Resurrection", [391054] = "Intercession", [7328] = "Redemption",
    [212056] = "Absolution", [61999] = "Raise Ally", [20707] = "Soulstone",
    [2008] = "Ancestral Spirit", [212048] = "Ancestral Vision",
    [115178] = "Resuscitate", [212051] = "Reawaken",
    [361227] = "Return", [361178] = "Mass Return",
}
local function noop() end
local function no() return false end
local function yes() return true end
function InCombatLockdown() return combat end
function UnitClass() return class, class end
function wipe(t) for k in pairs(t) do t[k] = nil end end
C_Timer = { After = function(_, callback) callback() end }
C_SpellBook = { IsSpellKnown = function(id) return known[id] == true end }
C_Spell = {
    GetSpellName = function(id) return names[id] end,
    IsSpellHelpful = function(id) return helpful and id ~= 8921 end,
    GetSpellIDForSpellIdentifier = function(name)
        for id, spell in pairs(names) do if name == spell then return id end end
    end,
}

local Frame = {
    HasAccessConstraints = no, HasAnyForbiddenAspects = no, RegisterForClicks = noop, HookScript = noop, EnableMouseWheel = noop, Execute = noop,
}
Frame.__index = Frame
function Frame:SetAttribute(attr, value)
    assert(not combat, "protected write in combat: " .. attr)
    self.attrs[attr] = value
end
function Frame:GetAttribute(attr) return self.attrs[attr] end
function Frame:GetName() return self.name end
function Frame:SetScript(key, fn) self[key] = fn end
function Frame:RegisterEvent(event)
    self.events[event] = true
    if event == "PLAYER_SPECIALIZATION_CHANGED" then eventFrame = self end
end
function Frame:ClearBindings() self.bound = {} end
function Frame:SetBindingClick(_, key, target, button)
    self.bound[key] = { target = target, button = button }
end
function CreateFrame(_, name, parent)
    local f = setmetatable({ name = name, parent = parent, attrs = {}, events = {} }, Frame)
    if name then _G[name] = f end
    return f
end
function SecureHandlerWrapScript(f, event, owner, body)
    f[event] = function() assert(loadstring("local self, owner = ...\n" .. body))(f, owner) end
end
function RegisterAttributeDriver() end

local queue
local function setup(forever, restricted)
    combat, class, spec, helpful = false, "DRUID", 105, true
    known = { [20484] = true, [50769] = true, [212040] = true, [437138] = true }
    _G.QUI_ClickCastHeader = nil
    local child, party = CreateFrame("Button"), CreateFrame("Frame")
    party.attrs.child1, child.attrs.unit = child, "party1"
    local ns = {
        Helpers = { CreateStateTable = function() return {} end, GetCurrentSpecID = function() return spec end },
        Client = { isForever = forever, restrictedExecutionUnavailable = restricted },
        QUI_GroupFrames = { headers = { party = party } },
    }
    local cc = { enabled = true, smartRes = true, bindings = {
        { button = "LeftButton", spell = "Rejuvenation", spellID = 774 },
        { button = "Button5", modifiers = "shift-ctrl-alt", spell = "Rejuvenation", friend = true },
        { button = "MiddleButton", spell = "Rejuvenation", enemy = true },
        { button = "RightButton", spell = "Moonfire", spellID = 8921 },
        { button = "Button4", actionType = "item", itemID = 123 },
        { key = "F", modifiers = "ctrl", spell = "Rejuvenation", friend = true },
        { key = "G", modifiers = "alt", spell = "Rejuvenation" },
        { key = "H", spell = "Rejuvenation", enemy = true },
        { key = "R", spell = "Rebirth", spellID = 20484 },
        { key = "V", spell = "Revive", friend = true },
        { key = "M", actionType = "macro", macro = "/cast [@mouseover] Rejuvenation" },
        { button = "ScrollUp", modifiers = "shift", spell = "Rejuvenation" },
        { button = "ScrollDown", modifiers = "alt", spell = "Rejuvenation", friend = true },
    } }
    QUI = { db = { char = { clickCast = cc } } }
    queue = dofile("tools/_combat_queue.lua")(ns, { createFrame = false })
    assert(loadfile("QUI_GroupFrames/groupframes/groupframes_clickcast.lua"))("QUI", ns)
    local api = ns.QUI_GroupFrameClickCast
    api:Initialize()
    api:RegisterAllFrames()
    local proxy = assert(_G[child.attrs["clickcast-proxyname"]])
    local mods, hostile, result
    local env = setmetatable({
        CopyTable = function(t) return t end,
        GetFrameMetatable = function() return { __index = {
            GetParent = function(f) return f.parent end,
            GetAttribute = function(f, prefix, key, suffix)
                if not key then return f.attrs[prefix] end
                for _, attr in ipairs({prefix .. key .. suffix, "*" .. key .. suffix,
                    prefix .. key .. "*", "*" .. key .. "*", key}) do
                    if f.attrs[attr] ~= nil then return f.attrs[attr] end
                end
            end,
        } } end,
        IsShiftKeyDown = function() return mods:find("SHIFT") end,
        IsControlKeyDown = function() return mods:find("CTRL") end,
        IsAltKeyDown = function() return mods:find("ALT") end,
        UnitCanAttack = function() return hostile end,
        UnitCanAssist = function() return not hostile end,
        UnitHasVehicleUI = no, UnitExists = yes, GetCVarBool = no,
        SpellCanTargetItem = no, SpellCanTargetItemID = no,
        Enum = { ForbiddenAspect = { ScriptedInput = 1 } },
        C_Macro = { RunMacroText = function(text) result = text end },
    }, { __index = _G })
    env._G = env
    local root = forever and "tests/clients/forever/" or "tests/"
    setfenv(assert(loadfile(root .. "framexml/Interface/AddOns/Blizzard_FrameXML/SecureTemplates.lua")), env)()
    function proxy:Click(button) env.SecureActionButton_OnClick(self, button, false) end
    local function cast(key, enemy)
        mods, hostile, result = key, enemy, nil
        local mouse = key:match("(%w+Button%d*)$") or key:match("(Button%d+)$")
        if mouse then
            env.SecureUnitButton_OnClick(child, mouse, false)
        else
            child.OnEnter()
            local binding = assert(_G.QUI_ClickCastHeader.bound[key], "unbound: " .. key)
            assert(_G[binding.target] == proxy)
            env.SecureActionButton_OnClick(proxy, binding.button, false, true)
        end
        return result
    end
    return api, cc, proxy, cast
end

local function any(name)
    return "/cast [@mouseover,help,nodead] " .. name .. "; [@mouseover,harm,nodead] " .. name .. "; [@mouseover] " .. name
end
local function smart(battle, mass, normal)
    local macro = "/cast "
    if battle then macro = macro .. "[@mouseover,help,dead,combat] " .. battle .. "; " end
    if mass then macro = macro .. "[@mouseover,help,dead,nocombat,party][@mouseover,help,dead,nocombat,raid] " .. mass .. "; " end
    if normal then macro = macro .. "[@mouseover,help,dead,nocombat] " .. normal .. "; " end
    return macro .. "[@mouseover] Rejuvenation"
end
local function fire(event)
    assert(eventFrame.events[event], "missing " .. event)
    eventFrame:OnEvent(event)
end

local api, cc, proxy, cast = setup(false, false)
local druid = smart("Rebirth", "Revitalize", "Revive")
combat = true
for _, key in ipairs({"ALT-CTRL-SHIFT-Button5", "LeftButton", "CTRL-F", "ALT-G", "SHIFT-MOUSEWHEELUP", "ALT-MOUSEWHEELDOWN"}) do
    local macro = cast(key)
    assert(macro == druid, key .. ": " .. tostring(macro))
end
assert(cast("CTRL-F", true) == nil and cast("ALT-MOUSEWHEELDOWN", true) == nil)
assert(cast("ALT-G", true) == druid, "Any must still reach the original spell on enemies")
assert(cast("RightButton", true) == any("Moonfire"))
assert(cast("MiddleButton", true) == "/cast [@mouseover] Rejuvenation")
assert(cast("H", true) == "/cast [@mouseover] Rejuvenation")
assert(cast("R") == any("Rebirth") and cast("V") == "/cast [@mouseover] Revive")
assert(cast("M") == "/cast [@mouseover] Rejuvenation" and proxy.attrs.item4 == "item:123")
cc.smartRes = false
api:RefreshBindings()
assert(cast("CTRL-F") == druid)
combat = false
queue.CombatEnd()
assert(cast("CTRL-F") == "/cast [@mouseover] Rejuvenation" and cast("SHIFT-MOUSEWHEELUP") == any("Rejuvenation"))
cc.smartRes = true
helpful = false
api:RefreshBindings()
assert(cast("CTRL-F") == "/cast [@mouseover] Rejuvenation")
helpful = true
C_Spell.GetOverrideSpell = function(id) return id == 774 and 8921 or id end
api:RefreshBindings()
assert(cast("LeftButton") == any("Rejuvenation"), "harmful override")
C_Spell.GetOverrideSpell = nil
spec = 102
fire("PLAYER_SPECIALIZATION_CHANGED")
assert(cast("LeftButton") == smart("Rebirth", nil, "Revive"), "non-healer must skip mass res")
spec, known[212040] = 105, false
fire("PLAYER_SPECIALIZATION_CHANGED")
assert(cast("LeftButton") == smart("Rebirth", nil, "Revive"), "unlearned mass res")
known[20484], names[50769] = false, nil
combat = true
fire("SPELLS_CHANGED")
assert(cast("LeftButton") == smart("Rebirth", nil, "Revive"), "defer spellbook changes in combat")
combat = false
queue.CombatEnd()
assert(cast("LeftButton") == any("Rejuvenation"), "unknown battle res and missing normal name")
names[50769], known[212040] = "Wiederbeleben", true
fire("SPELLS_CHANGED")
assert(cast("CTRL-F") == smart(nil, "Revitalize", "Wiederbeleben"))
local book = C_SpellBook
C_SpellBook = nil
api:RefreshBindings()
assert(cast("CTRL-F") == "/cast [@mouseover] Rejuvenation", "missing knowledge API")
IsPlayerSpell = book.IsSpellKnown
api:RefreshBindings()
assert(cast("CTRL-F") == smart(nil, "Revitalize", "Wiederbeleben"))
C_SpellBook, IsPlayerSpell = book, nil
for _, row in ipairs({
    {"PRIEST", 256, { [2006] = true, [212036] = true }, smart(nil, "Mass Resurrection", "Resurrection")},
    {"PALADIN", 65, { [7328] = true, [391054] = true, [212056] = true }, smart("Intercession", "Absolution", "Redemption")},
    {"SHAMAN", 264, { [2008] = true, [212048] = true }, smart(nil, "Ancestral Vision", "Ancestral Spirit")},
    {"MONK", 270, { [115178] = true, [212051] = true }, smart(nil, "Reawaken", "Resuscitate")},
    {"EVOKER", 1468, { [361227] = true, [361178] = true }, smart(nil, "Mass Return", "Return")},
    {"DEATHKNIGHT", 250, { [61999] = true },
        "/cast [@mouseover,help,dead] Raise Ally; [@mouseover] Rejuvenation"},
    {"WARLOCK", 265, { [20707] = true },
        "/cast [@mouseover,help,dead] Soulstone; [@mouseover] Rejuvenation"},
    {"WARRIOR", 71, {}, any("Rejuvenation")},
}) do
    class, spec, known = unpack(row)
    api:RefreshBindings()
    assert(cast("LeftButton") == row[4], class)
end
cc.enabled = false
api:RefreshBindings()
assert(not proxy.attrs["ctrl-macrotext-friendkeyctrlf"] and not proxy.attrs["shift-macrotext-keyshiftmousewheelup"])
api, cc, proxy, cast = setup(true, true)
assert(not _G.QUI_ClickCastHeader and #cc.bindings == 13)
cc.bindings[1] = { button = "LeftButton", spellID = 20739, spell = "Rebirth" }
api:RefreshBindings()
assert(cast("LeftButton") == any("Rebirth"), "ranked explicit resurrection")
combat = true
assert(cast("ALT-CTRL-SHIFT-Button5") == smart("Rebirth", nil, "Revive"), "Forever native mouse path")
print("OK: groupframes_smart_resurrection_test")
