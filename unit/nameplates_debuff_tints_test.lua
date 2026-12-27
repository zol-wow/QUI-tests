-- Exercise the public nameplate element pass. The mock engine alone controls
-- slot visibility. Reading it from addon code fails even outside combat.
local function noop() end
local sentinel = dofile("tests/helpers/secret_sentinel.lua")
local restore = sentinel.InstallSecretStub()
local secret, unreadable = sentinel.MakeSecretSentinel(), {}
local IsSecretValue = issecretvalue
canaccesstable = function(t) return t ~= unreadable end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
local locked, combat, exists, visible, dead = false, false, true, true, false
local private, hidden, invalid, snapshot, queries = {}, {}, {}, {}, 0
local helpful = {}
local function Aura(id, instance, mine)
    -- Another player's debuff has the same flag as our own or our pet's.
    local source = mine
    if mine == true then source = "player" elseif mine == false then source = "party2" end
    return { spellId = id, auraInstanceID = instance, sourceUnit = source, isFromPlayerOrPlayerPet = true, isHarmful = true }
end
local function IsOurs(aura)
    return aura.sourceUnit == "player" or aura.sourceUnit == "pet" or aura.sourceUnit == "vehicle"
end
InCombatLockdown = function() return combat end
UnitExists = function() return exists end
UnitIsVisible = function() return visible end
UnitIsDeadOrGhost = function() return dead end
C_Secrets = {
    ShouldAurasBeSecret = function() return locked end,
    ShouldSpellAuraBeSecret = function(id) return hidden[id] == true end,
}
C_Spell = { DoesSpellExist = function(id)
    if IsSecretValue(invalid[id]) then return invalid[id] end
    return not invalid[id]
end }
C_UnitAuras = {
    AuraIsPrivate = function(id)
        if IsSecretValue(private[id]) then return private[id] end
        return private[id] == true
    end,
    IsAuraFilteredOutByInstanceID = function(_, instance, filter)
        assert(not locked, "queried a restricted aura")
        if filter == "HELPFUL|INCLUDE_NAME_PLATE_ONLY" then return not helpful[instance] end
        assert(filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY|PLAYER")
        for _, aura in ipairs(snapshot) do
            if aura.auraInstanceID == instance then
                if IsSecretValue(aura.sourceUnit) or aura.sourceUnit == nil then return aura.sourceUnit end
                return not IsOurs(aura)
            end
        end
        error("unknown aura instance")
    end,
    GetUnitAuras = function(_, filter)
        queries = queries + 1
        assert(not locked, "queried a restricted unit")
        assert(filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY")
        if snapshot == "error" then error("unavailable") end
        return snapshot
    end,
}

-- Run the client candidate filters and flow layout. Keep C-side frame
-- geometry, PLAYER filtering and secret wrapping inside the test engine.
local friendly = false
local function Native(root)
    local names = setmetatable({}, { __index = function(_, k) return k end })
    local env = setmetatable({
        CreateFromMixins = function(first)
            local copy = {}
            for k, v in pairs(first or {}) do copy[k] = v end
            return copy
        end,
        GenerateClosure = noop, GetValueOrCallFunction = function(t, k) return t[k] end,
        secretwrap = function(...) return ... end, CreateSecureDelegate = noop,
        TimerUtil = { CreateTimedSignalCallbackMap = noop },
        AuraUtil = { IsValidFilterString = function() return true end, DefaultAuraCompare = noop,
            AuraUpdateChangedType = { None = 0 } },
        AuraContainerFrameRefreshResult = { None = 0 },
        AuraContainerSortMethod = names, AuraContainerItemEnchantmentSortMethod = names,
        C_Secrets = { GetSpellAuraSecrecy = function() return 1 end },
        Enum = { SecrecyLevel = { NeverSecret = 0 } },
        UnitCanAssist = function() return friendly end,
    }, { __index = _G })
    for _, file in ipairs({ "Blizzard_SharedXMLBase/TableUtil", "Blizzard_SharedXMLBase/AnchorUtil",
        "Blizzard_AuraContainer/Blizzard_AuraContainerUtil", "Blizzard_AuraContainer/Blizzard_AuraContainerSlots",
        "Blizzard_AuraContainer/Blizzard_CustomAuraContainer" }) do
        setfenv(assert(loadfile(root .. "/framexml/Interface/AddOns/" .. file .. ".lua")), env)("Blizzard_AuraContainer", {})
    end
    env.CustomAuraContainerFlowLayoutMixin:Init()
    return env
end
local clients = { Native("tests"), Native("tests/clients/forever") }
local Frame, engine, textures = {}, false, {}
local function New(parent)
    return setmetatable({ parent = parent, shown = true, scripts = {}, events = {} }, {
        __index = function(self, k)
            assert(not (locked and not engine and rawget(self, "restricted")), "accessed a restricted button")
            return Frame[k]
        end,
    })
end
function Frame:SetParent(parent)
    assert(not self.auraButton, "ChangeParent is forbidden from AuraButton creation")
    self.parent = parent
end
function Frame:SetFrameLevel(level) self.level = level end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:GetFrameStrata() return "MEDIUM" end
function Frame:SetVertexColor(...) self.rgb = {...} end
function Frame:SetAlpha(value) self.alpha = value end
function Frame:SetAllPoints(target) self.anchor = target end
function Frame:CreateTexture()
    local t = New(self)
    textures[#textures + 1] = t
    return t
end
function Frame:SetUnit(unit) self.unit = unit end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(value) self.shown = value end
function Frame:SetEnabled(value) self.enabled = value end
function Frame:SetScript(key, fn)
    local ancestor = self
    while ancestor do
        assert(not ancestor.auraButton, "untrusted scripts are forbidden throughout the aura button subtree")
        ancestor = ancestor.parent
    end
    self.scripts[key] = fn
end
function Frame:RegisterUnitEvent(event, unit) self.events[event] = unit end
function Frame:RegisterEvent(event) self.events[event] = true end
function Frame:UnregisterAllEvents() wipe(self.events) end
function Frame:IsShown() error("addon read slot visibility") end
local function Init(container, filter, opts)
    local button = New(container)
    button.auraButton, button.shown = true, false
    opts.initializeFrame(button)
    assert(not next(button.scripts), "secret slot must be scriptless")
    button.restricted = true
    return { button = button, filter = filter, cf = opts.candidateFilters, enabled = true }
end
function Frame:AddAuraSlot(key, filter, opts)
    local button = Init(self, filter, opts).button
    for i, client in ipairs(clients) do
        local owner = client.CreateFromMixins(client.AuraContainerAuraSlotOwnerMixin)
        function owner:InitializeAuraSlotFrame(_, frame) frame.shown = true end
        function owner:ClearAuraSlotFrame(_, frame) frame.shown = false end
        local manager = client.AuraContainerUtil.CreateAuraSlotManager(owner)
        assert(not self.managers[i], "expected one union slot per container")
        self.managers[i] = manager
        manager:RegisterAuraSlot(key, {
            filterString = filter, candidateFilters = opts.candidateFilters, auraFrame = button,
        })
    end
    return button
end
function Frame:SetAuraSlotFilterString(key, filter)
    for _, manager in ipairs(self.managers) do manager:GetAuraSlot(key):SetFilterString(filter) end
end
function Frame:SetAuraSlotCandidateFilters(key, cf)
    for _, manager in ipairs(self.managers) do manager:GetAuraSlot(key):SetCandidateFilters(cf) end
end
function Frame:SetAuraSlotEnabled(key, enabled)
    for _, manager in ipairs(self.managers) do
        local slot = manager:GetAuraSlot(key)
        manager:SetAuraSlotEnabled(slot, enabled)
        assert(enabled or not slot:HasAssignedAura(), "both clients must retire the assignment synchronously")
    end
end
function Frame:AddAuraGroup(key, filter, opts)
    assert(not self.groups[key] and opts.maxFrameCount == 1)
    local group = Init(self, filter, opts)
    group.layout = opts.layout
    self.groups[key] = group
    self.order[#self.order + 1] = group
end
function Frame:SetAuraGroupFilterString(key, filter) self.groups[key].filter = filter end
function Frame:SetAuraGroupCandidateFilters(key, cf) self.groups[key].cf = cf end
function Frame:SetAuraGroupEnabled(key, enabled) self.groups[key].enabled = enabled end
function Frame:SetAuraGroupLayout(key, layout) self.groups[key].layout = layout end
function Frame:SetClipsChildren(value) self.clip = value end
function Frame:SetPoint(point, target, relative, x, y)
    self.point, self.target, self.relative, self.x, self.y = point, target, relative, x, y
end
function Frame:SetSize(w, h) self.width, self.height = w, h end
function Frame:GetSize()
    assert(engine, "addon read secret layout")
    return self.width, self.height
end
Frame.ClearAllPoints, Frame.EnableMouse = noop, noop
Frame.SetTexture, Frame.SetFrameStrata = noop, noop
function Frame:SetIgnoreParentAlpha(value) self.ignoreAlpha = value end
CreateFrame = function(kind, _, parent, template)
    local f = New(parent)
    if kind == "AuraContainer" then
        assert(template == "CustomAuraContainerTemplate")
        f.managers, f.groups, f.order = {}, {}, {}
    end
    return f
end

local function Visible(frame)
    while frame do
        if not frame.shown then return false end
        if rawget(frame, "clip") then
            local bar = frame.target
            assert(frame.point == "TOPLEFT" and frame.relative == "TOPLEFT")
            local right, bottom = frame.x + frame.width, frame.y - frame.height
            if right <= 0 or bottom >= 0 then return false end
            assert(frame.x <= 0 and frame.y >= 0 and right >= bar.width and bottom <= -bar.height,
                "a tint must cover the entire fill or none of it")
        end
        frame = frame.parent
    end
    return true
end
local function Opacity()
    local remaining = 1
    for _, t in ipairs(textures) do
        if Visible(t) then
            local alpha, frame = t.alpha, t
            while frame.parent and not frame.ignoreAlpha do
                frame = frame.parent
                alpha = alpha * (frame.alpha or 1)
            end
            remaining = remaining * (1 - alpha)
        end
    end
    return 1 - remaining
end
local function PassesFilter(filter, aura)
    return aura.isHarmful and filter:find("HARMFUL", 1, true)
        and (not aura.nameplateOnly or filter:find("INCLUDE_NAME_PLATE_ONLY", 1, true))
        and (not filter:find("|PLAYER", 1, true) or IsOurs(aura))
end
local function EngineUpdate(container, active)
    -- Native containers run their dirty phases only while visible.
    if not container.enabled or not Visible(container.parent) or not container.shown then return end
    engine = true
    for index, client in ipairs(clients) do
        local function Match(slot)
            for _, aura in ipairs(active) do
                if PassesFilter(slot.filter, aura)
                    and client.AuraContainerUtil.DoesAuraPassCandidateFilters(container.unit, aura, slot.cf) then
                    return true
                end
            end
            return false
        end
        local manager = container.managers[index]
        if manager then
            manager:ClearAuraSlotCandidates()
            for _, slot in manager:EnumerateAuraSlots() do
                for _, aura in ipairs(active) do
                    if slot:IsEnabled() and PassesFilter(slot:GetFilterString(), aura) then
                        manager:ProcessParsedAura(slot, container.unit, aura, true)
                    end
                end
            end
            manager:ResetFrameAssignments()
            manager:RefreshFrameAssignments(container.unit)
        end
        local groups = {}
        for _, group in ipairs(container.order) do
            if group.enabled then
                group.button.shown = Match(group)
                local layout = { elements = group.button.shown and { group.button } or {} }
                for k, v in pairs(group.layout) do layout[k] = v end
                groups[#groups + 1] = layout
            end
        end
        client.CustomAuraContainerFlowLayoutMixin:Apply(container, groups)
        if client == clients[1] then
            container.firstAlpha = Opacity()
        else
            assert(container.firstAlpha == Opacity(), "client tint results differ")
        end
    end
    engine = false
end

local settings = { auras = { enabled = true, elementsSeeded = true, elements = {} } }
local ns = {
    Helpers = { IsSecretValue = IsSecretValue }, Addon = { Pixels = function(_, pixels) return pixels end },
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
ns.AuraGlue.QueueRegenWork = function() error("tint binding was deferred") end
local plate = New()
plate.unit, plate.healthBar = "nameplate1", New(plate)
plate.healthBar:SetSize(210, 24)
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
local function CheckSingleTint()
    local state = Apply(legacy)
    assert(#ordinary == 0 and state and #state.slots == 1, "one native union for a default debuff tint")
    local container = state.rules[1].container
    local aura = Aura(20, 1, false)
    aura.nameplateOnly = true
    EngineUpdate(container, { aura })
    assert(Opacity() == (legacy.onlyMine and 0 or 0.25), "default tint honors plate alpha and ownership")
    aura.sourceUnit = "player"
    EngineUpdate(container, { aura })
    assert(Opacity() == 0.25 and queries == 0, "nameplate-only debuffs match even at priority zero")
end
plate:SetAlpha(0.5)
legacy.color[4] = 0.5
CheckSingleTint()
legacy.healthTint = { match = "any", priority = 0, missing = {} }
legacy.onlyMine = true
CheckSingleTint()
legacy.onlyMine = false
CheckSingleTint()
plate:SetAlpha(1)
local all = Tint({ 10, 10, 20 }, "all")
all.onlyMine = true
all.onlyMineSpells[20] = false
all.color = { 0.1, 0.2, 0.3, 0.5 }
local strip = E.NewFilterStripElement("HARMFUL")
local state = Apply(all, strip)
assert(#ordinary == 1 and ordinary[1] == strip and #settings.auras.elements["*"] == 2)
assert(not state.events and queries == 0, "active checks need no Lua aura reads")
local container = state.rules[1].container
assert(#container.order == 2 and #state.groups == 1)
assert(container.groups.debuff1.filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY|PLAYER")
assert(container.groups.debuff2.filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY")
local art = state.groups[1].art._quiFeederTint
assert(art.anchor == fill and art.alpha == 0.5 and art.rgb[1] == 0.1)
for _, example in ipairs({
    { {}, false }, { { Aura(20, 1, true) }, false },
    { { Aura(10, 2, false), Aura(20, 3, true) }, false },
    { { Aura(11, 4, true), Aura(20, 5, false) }, true },
    { { Aura(10, 6, true), Aura(10, 7, true) }, false },
}) do
    EngineUpdate(container, example[1])
    assert(Visible(art) == example[2], "all needs distinct spells after ownership and alias resolution")
end
-- A failed native update must not abort the rest of the plate pass, even
-- on the second, deferred attempt outside combat.
local configure = container.SetAuraGroupCandidateFilters
container.SetAuraGroupCandidateFilters = function() error("unavailable") end
for _ = 1, 2 do
    ordinary = nil
    Apply(all, strip)
    assert(not container.shown and ordinary[1] == strip)
end
container.SetAuraGroupCandidateFilters = configure
locked = true
NP.BumpAppearanceGeneration()
Apply(all, strip)
EngineUpdate(container, { Aura(10, 1, true), Aura(20, 2, true) })
assert(Opacity() == 0.5 and queries == 0 and ordinary[1] == strip, "generation change during restriction")
friendly = true
EngineUpdate(container, { Aura(10, 1, true), Aura(20, 2, true) })
assert(Opacity() == 0, "native identity filters reject restricted friendly debuffs")
friendly = false
combat = true
local three = Tint({ 30, 40, 50 }, "all")
settings.health = { width = 300, height = 37 }
plate.healthBar:SetSize(300, 37)
Apply(three)
EngineUpdate(container, { Aura(30, 1, true), Aura(50, 2, false) })
assert(Opacity() == 0, "the middle condition is required")
EngineUpdate(container, { Aura(30, 1, true), Aura(50, 2, false), Aura(40, 3, true) })
assert(Opacity() == 1, "can add a third condition while restricted")

local some = Tint({ 10, 20 }, "any")
some.onlyMineSpells[10] = true
some.color = { 0.8, 0.1, 0.2, 0.5 }
Apply(some)
assert(state.rules[1].container == container and not container.groups.debuff3.enabled)
assert(Opacity() == 0, "rebinding a group cannot expose the previous layout before OnUpdate")
assert(art.rgb[1] == 0.8, "restyle the same plate while restricted")
for _, example in ipairs({
    { {}, 0 }, { { Aura(10, 1, false), Aura(50, 2, true) }, 0 },
    { { Aura(20, 3, false) }, 0.5 }, { { Aura(11, 4, "pet") }, 0.5 },
    { { Aura(10, 5, true), Aura(20, 6, false) }, 0.5 },
    { { Aura(10, 7, "vehicle") }, 0.5 },
}) do
    EngineUpdate(container, example[1])
    assert(Opacity() == example[2], "mixed-caster Any draws a translucent tint at most once")
end
locked, combat = false, false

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
snapshot[1].sourceUnit = "pet"
Delta({ isFullUpdate = false, updatedAuraInstanceIDs = { 1 } })
assert(not Visible(cover), "the player's pet counts as mine")
local ownership = C_UnitAuras.IsAuraFilteredOutByInstanceID
C_UnitAuras.IsAuraFilteredOutByInstanceID = nil
snapshot[1].sourceUnit = "party2"
Delta()
assert(not Visible(cover), "missing ownership support does not certify absence")
C_UnitAuras.IsAuraFilteredOutByInstanceID = ownership
Delta()
assert(Visible(cover))
local before = queries
Delta({ isFullUpdate = false, addedAuras = { Aura(30, 8, true) }, updatedAuraInstanceIDs = { 7 },
    removedAuraInstanceIDs = { 9 } })
assert(queries == before, "irrelevant deltas must not scan")
helpful[12] = true
for _ = 1, 3 do Delta({ updatedAuraInstanceIDs = { 12 } }) end
assert(queries == before and Visible(cover), "updating a buff outside the harmful snapshot must not rescan")
snapshot = { Aura(20, 13, false) }
Delta({ updatedAuraInstanceIDs = { 12, 13 } })
assert(queries == before + 1 and not Visible(cover), "unknown harmful updates still require a new snapshot")
snapshot = {}
C_UnitAuras.IsAuraFilteredOutByInstanceID = function() return secret end
Delta({ updatedAuraInstanceIDs = { 12 } })
assert(queries == before + 2 and Visible(cover), "opaque classification must fall back to a complete scan")
C_UnitAuras.IsAuraFilteredOutByInstanceID = ownership
Delta({ updatedAuraInstanceIDs = { 12, secret } })
assert(not Visible(cover), "ignoring a buff must not skip validation of the remaining IDs")
snapshot = { Aura(20, 2, false) }
Delta({ isFullUpdate = true })
assert(not Visible(cover), "per-spell any-caster override")
missing.healthTint.match = "any"
Apply(missing)
assert(Visible(cover))
snapshot = { Aura(10, 3, true), Aura(20, 2, false) }
Delta()
assert(not Visible(cover), "any missing stops when all are present")

-- Two rules can watch the same spell with opposite ownership policies.
local anyone = Tint({ 10 }, "any", { [10] = true })
snapshot = { Aura(10, 1, false), Aura(20, 2, false) }
for _, pair in ipairs({ { missing, anyone }, { anyone, missing } }) do
    Apply(unpack(pair))
    for _, rule in ipairs(state.rules) do assert(Visible(rule.cover) == (rule.element == missing)) end
end

local mixed = Tint({ 10, 20, 30 }, "all", { [30] = true })
mixed.onlyMineSpells[10], mixed.color = true, some.color
snapshot = { Aura(10, 1, true), Aura(20, 2, false) }
Apply(mixed)
EngineUpdate(container, snapshot)
assert(Opacity() == 0.5, "two active checks and one missing all match")
locked = true
Delta()
assert(Opacity() == 0, "an unreadable missing check closes the All rule")
locked = false
mixed.healthTint.match = "any"
Apply(mixed)
assert(Opacity() == 0.5 and not container.shown, "the missing branch replaces both active policies")
locked = true
Delta()
EngineUpdate(container, snapshot)
assert(Opacity() == 0.5 and not Visible(cover), "Any keeps its active tint when missing becomes unreadable")
locked = false
Delta()
assert(Visible(cover) and not container.shown)
snapshot = { Aura(30, 3, true) }
Delta()
assert(Opacity() == 0, "resuming a group must not show its last match until OnUpdate")
EngineUpdate(container, snapshot)
assert(Opacity() == 0)

local combo = Tint({ 10, 20 }, "all", { [20] = true })
snapshot = { Aura(10, 1, true), Aura(20, 2, false) }
Apply(combo)
container = state.rules[1].container
EngineUpdate(container, { Aura(10, 4, true) })
local activeArt = state.slots[1].art._quiFeederTint
assert(not Visible(activeArt) and not Visible(cover))
snapshot = { Aura(10, 4, true) }
Delta()
EngineUpdate(container, snapshot)
assert(Visible(activeArt), "active AND missing")
snapshot = { Aura(20, 2, false) }
Delta()
assert(not container.shown and not Visible(activeArt))
snapshot = {}
Delta()
assert(container.shown and not Visible(activeArt), "resuming a slot must not show a stale assignment")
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
-- Privacy and existence are static client data, cached until the client
-- announces a new spell set. Secrecy follows the restriction and is read live.
local catalog = assert(NP.DebuffTints._cacheEventFrame, "spell metadata needs an invalidation listener")
local function SpellsChanged()
    assert(catalog.events.SPELLS_CHANGED, "spell metadata must follow SPELLS_CHANGED")
    catalog.scripts.OnEvent(catalog, "SPELLS_CHANGED")
end
for _, unavailable in ipairs({ private, hidden, invalid }) do
    unavailable[11] = true
    if unavailable ~= hidden then SpellsChanged() end
    Delta()
    assert(not Visible(cover), "one private, hidden or unknown alias makes absence indeterminate")
    unavailable[11] = nil
    if unavailable ~= hidden then SpellsChanged() end
    Delta()
    assert(Visible(cover), "absence is readable again once the alias is")
end
for _, opaque in ipairs({ private, invalid }) do
    opaque[11] = secret
    SpellsChanged()
    Delta()
    assert(not Visible(cover), "opaque spell metadata makes absence indeterminate")
    opaque[11] = nil
    Delta()
    assert(Visible(cover), "an opaque answer must not be cached")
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
Delta({ updatedAuraInstanceIDs = { 12 } })
Delta(secret)
assert(not Visible(cover) and queries == before, "no reads during lockdown")
locked = false
Send("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
events.scripts.OnUpdate(events)
assert(Visible(cover) and not events.shown, "recovery requires a new snapshot")
for _, value in ipairs({ true, false }) do
    private[11] = value
    Send("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    events.scripts.OnUpdate(events)
    assert(Visible(cover) == not value, "a restriction change must re-read aura privacy")
end
private[11] = nil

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
assert(#ordinary == 0 and state.rules[1].container == container and not next(events.events),
    "reset reuses the native union without missing checks")
local another = Tint({ 30, 40 })
Apply(legacy, another)
assert(state.rules[1].element == legacy and state.rules[1].level > state.rules[2].level)
assert(#state.rules[1].active == 1 and not next(events.events), "two defaults keep native any semantics")
EngineUpdate(container, { Aura(20, 1, false) })
assert(Visible(activeArt), "second tracked spell alone still matches")
EngineUpdate(container, { Aura(10, 2, false), Aura(20, 1, false) })
assert(Visible(activeArt) and not container.order[1], "one slot per union")

locked, combat = true, true
before = queries
NP.BumpAppearanceGeneration()
Apply(legacy, another)
EngineUpdate(container, { Aura(20, 1, false) })
assert(Visible(activeArt), "two defaults survive an appearance refresh")
NP.Auras.Clear(plate)
plate.unit, plate.npType = "nameplate8", "bossElite"
local boss = Tint({ 60, 70 })
boss.color = { 0.4, 0.1, 0.8, 0.6 }
Apply(boss, another)
assert(state.rules[1].container == container and container.unit == plate.unit)
assert(not Visible(activeArt), "a recycled slot must be blank before its first native update")
EngineUpdate(container, { Aura(20, 1, false) })
assert(not Visible(activeArt), "retired spell must not match")
EngineUpdate(container, { Aura(70, 2, false) })
assert(Visible(activeArt) and activeArt.alpha == 0.6 and activeArt.rgb[3] == 0.8 and queries == before)
NP.Auras.Clear(plate)

-- A fresh plate can be acquired during a restriction. No old slot needs to
-- be read to initialize active conditions or keep missing checks off.
local other = New()
other.unit, other.healthBar = "nameplate5", New(other)
other.healthBar:SetSize(300, 37)
other.healthBar.GetStatusBarTexture = function() return New(other.healthBar) end
settings.auras.elements["*"] = { all, missing }
locked = true
before = queries
NP.Auras.ApplyAppearance(other)
local fresh = other.npDebuffTints
local active = fresh.groups[1]
EngineUpdate(active.container, { Aura(11, 6, true), Aura(20, 7, false) })
assert(Visible(active.art._quiFeederTint) and not Visible(fresh.covers[1]))
assert(queries == before and not next(events.events), "separate plate state with no restricted scan")
NP.Auras.Clear(other)
assert(not active.container.shown and not next(fresh.events.events))

sentinel.RestoreSecretStub(restore)
print("OK: nameplate debuff tint conditions")
