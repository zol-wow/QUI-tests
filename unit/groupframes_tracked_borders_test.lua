-- Run from the QUI root with Lua 5.1. Use the actual pinned slot assignment,
-- removal and candidate filter implementations with headless frame objects.
local function noop() end
local function yes() return true end
local function no() return false end
local function wipeTable(t) for k in pairs(t) do t[k] = nil end end
local function execute(path, env, ...)
    return setfenv(assert(loadfile(path)), env)(...)
end

local function run(root)
    local prefix = root .. "/framexml/Interface/AddOns/Blizzard_AuraContainer/"
    local engine = setmetatable({
        AuraContainerUtil = {}, AuraContainerFrameRefreshResult = { None = 0 },
        Enum = { SecrecyLevel = { NeverSecret = 0 } },
        C_Secrets = { GetSpellAuraSecrecy = function(id) return id == 99 and 0 or 1 end },
        UnitIsPlayerControlledOrGroupMember = yes, UnitCanAssist = yes,
        AuraUtil = { IsValidFilterString = yes, DefaultAuraCompare = noop,
            AuraUpdateChangedType = { None = 0 } },
        CreateFromMixins = function(m) return setmetatable({}, { __index = m }) end,
        TableUtil = { Constants = {}, CreatePriorityTable = function()
            return setmetatable({}, { __index = { Clear = wipeTable, GetTop = function(t)
                local _, first = next(t)
                return first
            end } })
        end },
    }, { __index = _G })
    local file = assert(io.open(prefix .. "Blizzard_AuraContainerUtil.lua"))
    local src = file:read("*a")
    file:close()
    local first = assert(src:find("function AuraContainerUtil.CanApplyIdentityCandidateFilters", 1, true))
    local last = assert(src:find("local AuraContainerSortComparators", first, true))
    setfenv(assert(loadstring(src:sub(first, last - 1))), engine)()
    execute(prefix .. "Blizzard_AuraContainerSlots.lua", engine)

    local secret, combat, connected, role, spec = false, false, true, "TANK", 105
    local callbacks, pending, created = {}, {}, 0
    local function region()
        return {
            ClearAllPoints = noop, SetPoint = function(self, point, anchor, _, x, y)
                self[point] = { anchor, x, y }
            end,
            SetHeight = function(self, n) self.height = n end,
            SetWidth = function(self, n) self.width = n end,
            SetColorTexture = function(self, ...) self.color = { ... } end,
            SetDrawLayer = function(self, _, n) self.order = n end,
        }
    end
    local function frame(kind, _, _, template)
        local f = region()
        function f:Show() self.shown = true end
        function f:Hide() self.shown = false end
        function f:SetAlpha(a) self.alpha = a end
        function f:SetFrameLevel(n) self.level = n end
        function f:GetFrameLevel() return self.level or 1 end
        f.SetSize, f.EnableMouse, f.SetBackdrop, f.SetBackdropBorderColor = noop, noop, noop, noop
        function f:RegisterEvent(event) callbacks[event] = self end
        function f:SetScript(name, fn) self[name] = fn end
        if kind ~= "AuraContainer" then return f end
        assert(template == "CustomAuraContainerTemplate")
        local owner = engine.CreateFromMixins(engine.AuraContainerAuraSlotOwnerMixin)
        f.manager = engine.AuraContainerUtil.CreateAuraSlotManager(owner)
        function owner:InitializeAuraSlotFrame(_, b) b.present = true end
        function owner:ClearAuraSlotFrame(_, b) b.present = false end
        function f:SetUnit(unit)
            if self.unit ~= unit then self.manager:ResetFrameAssignments() end
            self.unit = unit
        end
        function f:SetEnabled(v) self.enabled = v end
        function f:AddAuraSlot(key, filter, options)
            local button = region()
            created = created + 1
            button.EnableMouse = function(_, v) assert(not v) end
            button.CreateTexture = region
            options.initializeFrame(button)
            self.manager:RegisterAuraSlot(key, {
                filterString = filter, candidateFilters = options.candidateFilters, auraFrame = button,
            })
            -- Button methods and art become inaccessible after initialization.
            return setmetatable({}, { __index = function(_, k)
                assert(not secret, "restricted slot access: " .. k)
                return button[k]
            end })
        end
        function f:SetAuraSlotEnabled(key, v)
            self.manager:SetAuraSlotEnabled(assert(self.manager:GetAuraSlot(key)), v)
        end
        function f:SetAuraSlotFilterString(key, filter)
            self.manager:GetAuraSlot(key):SetFilterString(filter)
        end
        function f:SetAuraSlotCandidateFilters(key, filters)
            self.manager:GetAuraSlot(key):SetCandidateFilters(filters)
        end
        function f:apply(aura)
            for _, slot in self.manager:EnumerateAuraSlots() do
                local filter = slot:GetFilterString()
                local base = aura.isHelpful and "HELPFUL" or "HARMFUL"
                if slot:IsEnabled() and (filter == base or (filter == base .. "|PLAYER" and aura.isFromPlayerOrPlayerPet)) then
                    self.manager:ProcessParsedAura(slot, self.unit, aura, true)
                end
            end
            self.manager:RefreshFrameAssignments(self.unit)
        end
        function f:expire(id)
            self.manager:RemoveAura(self.unit, id)
            self.manager:RefreshFrameAssignments(self.unit)
        end
        return f
    end

    local env = setmetatable({
        _G = { QUI = {} }, wipe = wipeTable, CreateFrame = frame,
        C_Timer = { After = function(_, fn) pending[#pending + 1] = fn end },
        C_Secrets = { ShouldAurasBeSecret = function() return secret end },
        InCombatLockdown = function() return combat end,
        UnitIsConnected = function() return connected end,
        UnitGroupRolesAssigned = function() return role end,
        GetSpecialization = function() return 1 end, GetSpecializationInfo = function() return spec end,
        C_UnitAuras = { GetUnitAuras = function() error("unexpected aura scan") end },
    }, { __index = _G })
    local db = { party = { auras = { enabled = true, elementsSeeded = true, elements = {} } } }
    local host = { unit = "party1", healthBar = {}, GetFrameLevel = function() return 10 end }
    local ns = {
        Addon = { AuraSkin = {} },
        SafeCall = function(_, fn, ...) return true, fn(...) end,
        Helpers = { IsSecretValue = no, SafeValue = function(v) return v end,
            CreateDBGetter = function() return function() return db end end },
        QUI_GroupFrames = { GetFrameUnit = function(f) return f.unit end, unitFrameMap = { party1 = { host } } },
    }
    local queue = dofile("tools/_combat_queue.lua")(ns, { env = env, createFrame = false })
    for _, name in ipairs({ "aura_elements", "aura_glue", "aura_slots", "aura_surface", "group_frame_chrome" }) do
        execute("core/" .. name .. ".lua", env, "QUI", ns)
    end
    for _, name in ipairs({ "aura_model", "border_feeder", "auras", "aura_render" }) do
        execute("QUI_GroupFrames/groupframes/groupframes_" .. name .. ".lua", env, "QUI_GroupFrames", ns)
    end

    local GFA, E = ns.QUI_GroupFrameAuras, ns.AuraElements
    local function aura(id, spell, mine, harmful)
        return { auraInstanceID = id, spellId = spell, isFromPlayerOrPlayerPet = mine,
            isHelpful = not harmful, isHarmful = harmful == true }
    end
    local a = E.NewTrackedElement({ 11, 12, 13 }, "border")
    a.onlyMine, a.onlyMineSpells[12], a.onlyMineSpells[13] = true, false, false
    a.applyToRoles, a.color, a.border.thickness = "tank", { 0.1, 0.7, 0.2, 0.5 }, 3
    local b = E.NewTrackedElement({ 22, 99 }, "border")
    b.auraType, b.onlyMine = "HARMFUL", true
    local buckets = db.party.auras.elements
    buckets[105], buckets["*"] = { a, b }, { E.NewTrackedElement({ 33 }, "border") }
    GFA.UpdateStripContainers(host)
    local c = assert(host._quiBorderFeeder).container
    local function slot(i) return assert(c.manager:GetAuraSlot("border" .. i)) end
    local function button(i) return slot(i):GetAuraFrame() end
    assert(c.shown and c.enabled and c.unit == host.unit and created == 3)
    assert(slot(1):GetFilterString() == "HELPFUL" and slot(1):GetCandidateFilters().includeSpellIDs[12])
    assert(slot(2):GetFilterString() == "HELPFUL|PLAYER" and slot(2):GetCandidateFilters().isFromPlayerOrPlayerPet)
    assert(slot(3):GetFilterString() == "HARMFUL|PLAYER")
    local edges = button(1)._quiBorderEdges
    assert(#edges == 4 and edges[1].height == 3 and edges[4].width == 3 and edges[1].color[4] == 0.5)
    assert(button(1).TOPLEFT[1] == host.healthBar and button(1).TOPLEFT[2] == -3)
    assert(button(3)._quiBorderEdges[1].order > edges[1].order)

    local mine, other, debuff = aura(1, 11, true), aura(2, 11, false), aura(3, 22, true, true)
    env.C_UnitAuras.GetUnitAuras = function(_, filter)
        assert(not secret, "query while restricted")
        if filter == "HARMFUL" then return { debuff } end
        return { mine, other }
    end
    GFA:RefreshFrame(host)
    local cache = assert(GFA.unitAuraCache.party1)
    assert(host._quiAuraRenderBorderOwner == b.id and c.alpha == 0)
    cache.debuffsBySpellID[22] = nil
    GFA.RenderFrameElements(host, cache, { spells = { [22] = true }, harmful = true })
    assert(host._quiAuraRenderBorderOwner == a.id, "same-ID caster fallback lost")
    local function fire(event)
        local f = assert(callbacks[event])
        f.OnEvent(f, event)
    end
    fire("ADDON_RESTRICTION_STATE_CHANGED")
    secret, combat = true, true
    table.remove(pending, 1)()
    assert(c.alpha == 1 and not host._quiAuraRenderBorderOverlay.shown, "cached border survived restriction entry")
    GFA.RenderFrameElements(host, setmetatable({}, { __index = function() error("read frozen cache") end }))
    c:apply(other)
    c:apply(debuff)
    assert(not button(2).present and not button(3).present, "caster or friendly identity filter widened")
    c:apply(mine)
    c:apply(aura(4, 99, true, true))
    assert(button(2).present and button(3).present)
    c:expire(4)
    assert(button(2).present and not button(3).present)
    c:expire(1)
    assert(not button(2).present, "removal must clear without another Lua cache dispatch")
    c:apply(aura(5, 12, false))
    c:apply(aura(6, 13, false))
    c:expire(5)
    assert(button(1).present)
    c:expire(6)
    assert(not button(1).present)
    secret = false
    GFA:RenderFrame(host)
    assert(not host._quiAuraRenderBorderOwner and c.alpha == 1, "restriction lift used a stale cache")
    env.C_UnitAuras.GetUnitAuras = function(_, filter)
        assert(not secret, "query while restricted")
        if filter == "HARMFUL" then return { debuff } end
        return {}
    end
    GFA:RefreshFrame(host)
    assert(host._quiAuraRenderBorderOwner == b.id and c.alpha == 0, "fresh readable debuff not restored")
    secret = true
    role = "HEALER"
    fire("PLAYER_ROLES_ASSIGNED")
    table.remove(pending, 1)()
    assert(not slot(1):IsEnabled() and not slot(2):IsEnabled() and slot(3):IsEnabled(),
        "role reassignment changed the ungated border or retained the tank border")
    role = "TANK"
    fire("GROUP_ROSTER_UPDATE")
    table.remove(pending, 1)()
    assert(slot(1):IsEnabled() and slot(2):IsEnabled() and created == 3)
    GFA.DisableStripContainers(host)
    assert(not c.enabled and not c.shown)
    host.unit = "party2"
    GFA.UpdateStripContainers(host)
    assert(c.unit == "party2" and c.enabled and c.shown and created == 3)
    connected = false
    GFA.UpdateStripContainers(host)
    assert(not c.shown and not c.enabled)
    connected, role = true, "HEALER"
    GFA.UpdateStripContainers(host)
    assert(not slot(1):IsEnabled() and not slot(2):IsEnabled() and slot(3):IsEnabled())
    role = "TANK"
    GFA.UpdateStripContainers(host)
    assert(slot(1):IsEnabled() and slot(2):IsEnabled(), "the previous layout must be active")
    spec = 256
    GFA:InvalidateLayout()
    GFA.UpdateStripContainers(host)
    assert(not slot(1):IsEnabled(), "stale art displayed after a restricted spec change")
    combat, secret = false, false
    queue.CombatEnd()
    assert(slot(1):IsEnabled() and slot(1):GetCandidateFilters().includeSpellIDs[33])
    assert(edges[1].height == 2 and edges[1].color[1] == 1, "regen did not restyle pooled art")
    local cold = { unit = "raid1", _isRaid = true, healthBar = {}, GetFrameLevel = host.GetFrameLevel }
    db.raid = { auras = { enabled = true, elementsSeeded = true, elements = { ["*"] = { a } } } }
    role, secret, combat = "TANK", true, true
    GFA.UpdateStripContainers(cold)
    local raid = assert(cold._quiBorderFeeder).container
    raid:apply(mine)
    local raidButton = raid.manager:GetAuraSlot("border2"):GetAuraFrame()
    assert(raidButton.present and raid.alpha == 1, "fresh restricted frame never bound the initial art")
    raid:expire(1)
    assert(not raidButton.present)
    db.raid.auras.elements["*"] = {}
    GFA.UpdateStripContainers(cold)
    assert(not raid.enabled and not raid.shown and c.shown, "profile removal leaked into another frame")
    db.party.auras.enabled = false
    GFA.UpdateStripContainers(host)
    assert(not c.enabled and not c.shown)
    print("PASS tracked borders " .. root)
end

run("tests")
run("tests/clients/forever")
