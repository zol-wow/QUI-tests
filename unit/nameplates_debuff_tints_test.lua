-- Exercise the public nameplate element pass. The mock engine alone controls
-- slot visibility. Reading it from addon code fails even outside combat.
local function noop() end
local sentinel = dofile("tests/helpers/secret_sentinel.lua")
local restore = sentinel.InstallSecretStub()
local secret, unreadable = sentinel.MakeSecretSentinel(), {}
local IsSecretValue = issecretvalue
canaccesstable = function(t) return t ~= unreadable end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
local locked, exists, visible, dead = false, true, true, false
local private, hidden, invalid, snapshot, queries = {}, {}, {}, {}, 0
local function Aura(id, instance, mine)
    return { spellId = id, auraInstanceID = instance, isFromPlayerOrPlayerPet = mine }
end
InCombatLockdown = function() return locked end
UnitExists = function() return exists end
UnitIsVisible = function() return visible end
UnitIsDeadOrGhost = function() return dead end
C_Secrets = {
    ShouldAurasBeSecret = function() return locked end,
    ShouldSpellAuraBeSecret = function(id) return hidden[id] == true end,
}
C_Spell = { DoesSpellExist = function(id) return not invalid[id] end }
C_UnitAuras = {
    AuraIsPrivate = function(id) return private[id] == true end,
    GetUnitAuras = function(_, filter)
        queries = queries + 1
        assert(not locked, "queried a restricted unit")
        assert(filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY")
        if snapshot == "error" then error("unavailable") end
        return snapshot
    end,
}

local Frame = {}
local function New(parent)
    return setmetatable({ parent = parent, shown = true, scripts = {}, events = {} }, { __index = Frame })
end
function Frame:SetParent(parent) self.parent = parent end
function Frame:SetFrameLevel(level) self.level = level end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:GetFrameStrata() return "MEDIUM" end
function Frame:SetVertexColor(...) self.rgb = {...} end
function Frame:SetAlpha(value) self.alpha = value end
function Frame:SetAllPoints(target) self.anchor = target end
function Frame:CreateTexture() return New(self) end
function Frame:SetUnit(unit) self.unit = unit end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(value) self.shown = value end
function Frame:SetEnabled(value) self.enabled = value end
function Frame:SetScript(key, fn) self.scripts[key] = fn end
function Frame:RegisterUnitEvent(event, unit) self.events[event] = unit end
function Frame:RegisterEvent(event) self.events[event] = true end
function Frame:UnregisterAllEvents() wipe(self.events) end
function Frame:IsShown() error("addon read slot visibility") end
function Frame:AddAuraSlot(key, filter, opts)
    local button = New(self)
    button.shown = false
    opts.initializeFrame(button)
    assert(not next(button.scripts), "secret slot must be scriptless")
    self.slots[key] = { button = button, filter = filter, cf = opts.candidateFilters, enabled = true }
    return button
end
function Frame:SetAuraSlotFilterString(key, filter) self.slots[key].filter = filter end
function Frame:SetAuraSlotCandidateFilters(key, cf) self.slots[key].cf = cf end
function Frame:SetAuraSlotEnabled(key, enabled)
    self.slots[key].enabled = enabled
    if not enabled then self.slots[key].button.shown = false end
end
Frame.SetSize, Frame.SetPoint, Frame.ClearAllPoints, Frame.EnableMouse = noop, noop, noop, noop
Frame.SetTexture, Frame.SetFrameStrata, Frame.SetIgnoreParentAlpha = noop, noop, noop
CreateFrame = function(kind, _, parent, template)
    local f = New(parent)
    if kind == "AuraContainer" then
        assert(template == "CustomAuraContainerTemplate")
        f.slots = {}
    end
    return f
end

local function Visible(frame)
    while frame do
        if not frame.shown then return false end
        frame = frame.parent
    end
    return true
end
local function EngineUpdate(container, active)
    for _, slot in pairs(container.slots) do
        slot.button.shown = false
        for _, aura in ipairs(active) do
            if slot.enabled and slot.cf.includeSpellIDs[aura.spellId]
                and (not slot.cf.isFromPlayerOrPlayerPet or aura.isFromPlayerOrPlayerPet) then
                slot.button.shown = true
            end
        end
    end
end

local settings = { auras = { enabled = true, elementsSeeded = true, elements = {} } }
local ns = {
    Helpers = { IsSecretValue = IsSecretValue }, Addon = {},
    SafeCall = function(_, fn, ...)
        local ok, value = pcall(fn, ...)
        if not ok then assert(tostring(value):find("unavailable", 1, true), value) end
        return ok, value
    end,
}
QUI = { AuraSkin = {} }
assert(loadfile("core/aura_elements.lua"))("QUI", ns)
assert(loadfile("core/aura_glue.lua"))("QUI", ns)
local E = ns.AuraElements
local candidates = E.TrackedSpellCandidates
E.TrackedSpellCandidates = function(id)
    local ids = candidates(id)
    if id == 10 then ids[11] = true end
    return ids
end
for _, file in ipairs({ "shared", "plate_auras", "plate_debuff_tints" }) do
    assert(sentinel.LoadInstrumented("QUI_Nameplates/nameplates/" .. file .. ".lua"))("QUI_Nameplates", ns)
end
local NP = ns.QUI_Nameplates
NP.Extras = { GetContext = function() return { instanceKind = "world" } end }
NP.GetTypeSettings = function() return settings end
local ordinary
ns.AuraSurface = { ApplyElementPass = function(_, elements) ordinary = elements end }
local retry
ns.AuraGlue.QueueRegenWork = function(_, callback) retry = callback end
local plate = New()
plate.unit, plate.healthBar = "nameplate1", New(plate)
local fill = New(plate.healthBar)
plate.healthBar.GetStatusBarTexture = function() return fill end
local function Apply(...)
    settings.auras.elements["*"] = { ... }
    NP.Auras.ApplyAppearance(plate)
    return plate.npDebuffTints
end
local function Tint(spells, match, missing, priority)
    local e = E.NewTrackedElement(spells, "healthTint")
    e.auraType = "HARMFUL"
    if match then e.healthTint = { match = match, missing = missing, priority = priority } end
    return e
end
local legacy = Tint({ 10, 20 })
Apply(legacy)
assert(ordinary[1] == legacy and not plate.npDebuffTints, "legacy any keeps the shared feeder")
legacy.healthTint = { match = "any", priority = 0, missing = {} }
Apply(legacy)
assert(ordinary[1] == legacy and queries == 0)
local all = Tint({ 10, 10, 20 }, "all")
all.onlyMine = true
all.onlyMineSpells[20] = false
all.color = { 0.1, 0.2, 0.3, 0.5 }
local strip = E.NewFilterStripElement("HARMFUL")
local state = Apply(all, strip)
assert(#ordinary == 1 and ordinary[1] == strip and #settings.auras.elements["*"] == 2)
assert(not state.events and queries == 0, "active checks need no Lua aura reads")
local chain = state.chains[1]
local container = chain.container
assert(#chain == 2 and #state.chains == 1)
assert(container.slots.debuff1.filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY|PLAYER")
assert(container.slots.debuff2.filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY")
local art = chain[2].frame._quiFeederTint
assert(art.anchor == fill and art.alpha == 0.5 and art.rgb[1] == 0.1)
assert(not chain[1].frame._quiFeederTint)
for _, example in ipairs({
    { {}, false }, { { Aura(20, 1, true) }, false },
    { { Aura(10, 2, false), Aura(20, 3, true) }, false },
    { { Aura(11, 4, true), Aura(20, 5, false) }, true },
    { { Aura(10, 6, true), Aura(10, 7, true) }, false },
}) do
    EngineUpdate(container, example[1])
    assert(Visible(art) == example[2], "all needs distinct spells after ownership and alias resolution")
end
locked = true
Apply(all)
EngineUpdate(container, { Aura(10, 1, true), Aura(20, 2, true) })
assert(Visible(art) and queries == 0, "active checks remain driven by the engine")
local some = Tint({ 10, 20 }, "any")
some.onlyMineSpells[10] = true
Apply(some)
assert(not Visible(art) and retry, "new art cannot reuse a restricted chain")
locked = false
retry(plate)
assert(#state.rules[1].chains == 2, "mixed caster policies require separate unions")
assert(container.slots.debuff1.cf.isFromPlayerOrPlayerPet and not container.slots.debuff2.enabled)
assert(not state.chains[2].container.slots.debuff1.cf.isFromPlayerOrPlayerPet)
assert(not Visible(art))

local missing = Tint({ 10, 20 }, "all", { [10] = true, [20] = true })
missing.onlyMine = true
missing.onlyMineSpells[20] = false
Apply(missing)
local events = state.events
assert(events.events.UNIT_AURA == "nameplate1" and events.events.ADDON_RESTRICTION_STATE_CHANGED)
local function Send(event, unit, info) events.scripts.OnEvent(events, event, unit, info) end
local function Delta(info) Send("UNIT_AURA", plate.unit, info) end
local cover = state.covers[1]
assert(Visible(cover) and not container.shown and queries == 1, "readable empty scan establishes absence")
snapshot = { Aura(10, 1, false), Aura(11, 2, true), Aura(10, 3, true) }
Delta({ isFullUpdate = false, addedAuras = snapshot })
assert(not Visible(cover), "owned alias suppresses missing")
snapshot = { snapshot[1], snapshot[3] }
Delta({ isFullUpdate = false, removedAuraInstanceIDs = { 2 } })
assert(not Visible(cover), "removing one of two applications must not infer absence")
snapshot = { snapshot[1], Aura(90, 7, false) }
Delta({ isFullUpdate = false, removedAuraInstanceIDs = { 3 } })
assert(Visible(cover), "another caster's aura does not satisfy mine-only")
snapshot[1].isFromPlayerOrPlayerPet = true
Delta({ isFullUpdate = false, updatedAuraInstanceIDs = { 1 } })
assert(not Visible(cover))
local before = queries
Delta({ isFullUpdate = false, addedAuras = { Aura(30, 8, true) }, updatedAuraInstanceIDs = { 7 },
    removedAuraInstanceIDs = { 9 } })
assert(queries == before, "irrelevant deltas must not scan")
snapshot = { Aura(20, 2, false) }
Delta({ isFullUpdate = true })
assert(not Visible(cover), "per-spell any-caster override")
missing.healthTint.match = "any"
Apply(missing)
assert(Visible(cover))
snapshot = { Aura(10, 3, true), Aura(20, 2, false) }
Delta()
assert(not Visible(cover), "any missing stops when all are present")

local combo = Tint({ 10, 20 }, "all", { [20] = true })
Apply(combo)
EngineUpdate(container, { Aura(10, 4, true) })
local activeArt = chain[1].frame._quiFeederTint
assert(not Visible(activeArt) and not Visible(cover))
snapshot = { Aura(10, 4, true) }
Delta()
assert(Visible(activeArt), "active AND missing")
EngineUpdate(container, {})
assert(not Visible(activeArt))
combo.healthTint.match = "any"
Apply(combo)
assert(Visible(cover) and not container.shown, "active OR missing does not draw the color twice")
snapshot = { Aura(20, 2, true) }
Delta()
assert(not Visible(cover) and not Visible(activeArt))
EngineUpdate(container, { Aura(10, 4, true) })
assert(Visible(activeArt), "active branch remains eligible")
locked = true
Delta(secret)
assert(Visible(activeArt) and not Visible(cover), "unknown missing does not block a positive Any match")
locked = false

missing.healthTint.match = "all"
snapshot = {}
Apply(missing)
assert(Visible(cover))
for _, value in ipairs({ secret, unreadable, false, "error", { secret }, { unreadable },
    { Aura(secret, 4, true) }, { Aura(10, secret, false) }, { Aura(10, 5, secret) },
    { Aura(10, 6, nil) }, { {} }, { [2] = Aura(20, 8, false) },
    { Aura(30, 7, false), Aura(31, 7, false) } }) do
    snapshot = value
    Delta()
    assert(not Visible(cover), "indeterminate aura data must not signal missing")
end
snapshot = {}
for _, info in ipairs({ secret, unreadable, { isFullUpdate = secret }, { addedAuras = secret },
    { addedAuras = { secret } }, { updatedAuraInstanceIDs = { secret } },
    { removedAuraInstanceIDs = { secret } } }) do
    Delta()
    assert(Visible(cover))
    Delta(info)
    assert(not Visible(cover), "opaque deltas invalidate the last known absence")
end
local bound = New()
plate.npBase = bound
C_NamePlate = { GetNamePlateForUnit = function() return bound end }
Delta()
assert(Visible(cover))
bound = New()
Delta()
assert(not Visible(cover), "defer on a base/token mismatch during recycling")
plate.npBase = nil
for _, unavailable in ipairs({ private, hidden, invalid }) do
    unavailable[11] = true
    Delta()
    assert(not Visible(cover), "one private, hidden or unknown alias makes absence indeterminate")
    unavailable[11] = nil
end
local get = C_UnitAuras.GetUnitAuras
C_UnitAuras.GetUnitAuras = nil
Delta()
assert(not Visible(cover))
C_UnitAuras.GetUnitAuras = get
visible = secret
Delta()
assert(not Visible(cover))
visible, exists = true, false
Delta()
assert(not Visible(cover))
exists, dead = true, true
Send("UNIT_FLAGS", plate.unit)
assert(not Visible(cover))
dead = false
Delta()
assert(Visible(cover))
before = queries
Send("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
assert(not Visible(cover), "activation precedes the secrecy predicate")
Delta()
assert(not Visible(cover), "an event during the transition must not reopen an old gate")
locked = true
events.scripts.OnUpdate(events)
Delta(secret)
assert(not Visible(cover) and queries == before, "no reads during lockdown")
locked = false
Send("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
events.scripts.OnUpdate(events)
assert(Visible(cover) and not events.shown, "recovery requires a new snapshot")

local high = Tint({ 30 }, "any", { [30] = true }, 5)
high.color = { 0.7, 0.5, 0.3, 1 }
local equal = Tint({ 40 }, "any", { [40] = true }, 5)
Apply(missing, high, equal)
assert(state.rules[1].element == high and state.rules[2].element == equal)
assert(cover.level > state.covers[2].level and state.covers[2].level > state.covers[3].level)
NP.DebuffTints.Preview(plate, { missing, high, equal })
assert(plate.npDebuffTintPreview._quiFeederTint.rgb[1] == 0.7)
NP.DebuffTints.Preview(plate, {})
assert(not plate.npDebuffTintPreview.shown)

plate.unit = "nameplate4"
snapshot = { Aura(10, 7, true) }
Apply(missing)
assert(not Visible(cover) and events.events.UNIT_AURA == "nameplate4")
snapshot = {}
Send("UNIT_AURA", "nameplate1")
assert(not Visible(cover), "former unit must not update recycled plate")
Delta()
assert(Visible(cover))
settings.auras.enableWorld = false
Apply(missing)
assert(not Visible(cover) and not next(events.events))
settings.auras.enableWorld = true
plate.npRenderMode = "nameonly"
Apply(missing)
assert(not Visible(cover))
plate.npRenderMode = "bars"
Apply(missing)
assert(Visible(cover))
NP.Auras.Clear(plate)
assert(not Visible(cover) and not next(events.events) and not container.enabled)
Apply(Tint({}, "all"))
assert(not Visible(cover) and not next(events.events), "empty does not vacuously match")
Apply(legacy)
assert(ordinary[1] == legacy and not next(events.events), "reset returns to union path")
local another = Tint({ 30, 40 })
Apply(legacy, another)
assert(state.rules[1].element == legacy and state.rules[1].level > state.rules[2].level)
assert(#state.rules[1].active == 1 and not next(events.events), "two defaults keep native any semantics")
EngineUpdate(container, { Aura(20, 1, false) })
assert(Visible(activeArt), "second tracked spell alone still matches")
EngineUpdate(container, { Aura(10, 2, false), Aura(20, 1, false) })
assert(Visible(activeArt) and not container.slots.debuff2.enabled, "one cover per union")

-- A fresh plate can be acquired during a restriction. No old slot needs to
-- be read to initialize the native chain or keep missing checks off.
local other = New()
other.unit, other.healthBar = "nameplate5", New(other)
other.healthBar.GetStatusBarTexture = function() return New(other.healthBar) end
settings.auras.elements["*"] = { all, missing }
locked = true
before = queries
NP.Auras.ApplyAppearance(other)
local fresh = other.npDebuffTints
local active = fresh.chains[1]
EngineUpdate(active.container, { Aura(11, 6, true), Aura(20, 7, false) })
assert(Visible(active[2].frame._quiFeederTint) and not Visible(fresh.covers[1]))
assert(queries == before and not next(events.events), "separate plate state with no restricted scan")
NP.Auras.Clear(other)
assert(not active.container.shown and not next(fresh.events.events))

sentinel.RestoreSecretStub(restore)
print("OK: nameplate debuff tint conditions")
