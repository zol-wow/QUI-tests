-- Run from the QUI root. Feed the two pinned native layouts and candidate
-- filters from the test side. Addon code never receives the test aura list.
local function noop() end
local function yes() return true end
local function no() return false end
local function wipeTable(t) for k in pairs(t) do t[k] = nil end end
local function loadIn(path, env, ...)
    return setfenv(assert(loadfile(path)), env)(...)
end

local function nativeLayout(root)
    local prefix = root .. "/framexml/Interface/AddOns/"
    local engine = setmetatable({
        AnchorUtil = {}, AuraContainerUtil = {}, UnitIsPlayerControlledOrGroupMember = yes,
        Enum = { SecrecyLevel = { NeverSecret = 0 } },
        C_Secrets = { GetSpellAuraSecrecy = function() return 1 end },
        CreateFromMixins = function(m) return setmetatable({}, { __index = m }) end,
        GetValueOrCallFunction = function(t, k) return t[k] end,
        secretwrap = function(...) return ... end,
    }, { __index = _G })
    local function section(path, start, stop)
        local file = assert(io.open(prefix .. path))
        local src = file:read("*a")
        file:close()
        local a = assert(src:find(start, 1, true))
        local b = stop and assert(src:find(stop, a, true)) or #src + 1
        setfenv(assert(loadstring(src:sub(a, b - 1))), engine)()
    end
    section("Blizzard_SharedXMLBase/AnchorUtil.lua", "AnchorUtil.FlowLayoutAxis =")
    section("Blizzard_AuraContainer/Blizzard_CustomAuraContainer.lua", "CustomAuraContainerFlowLayoutMixin =")
    section("Blizzard_AuraContainer/Blizzard_AuraContainerUtil.lua",
        "function AuraContainerUtil.CanApplyIdentityCandidateFilters", "local AuraContainerSortComparators")
    local flow = engine.CustomAuraContainerFlowLayoutMixin
    flow:Init()
    return function(container, auras)
        local groups = {}
        for _, g in ipairs(container.groups) do
            if g.enabled then
                local group = engine.CreateFromMixins(g.layout)
                group.elements = {}
                for _, aura in ipairs(auras) do
                    if (g.filter == "HELPFUL" or (g.filter == "HELPFUL|PLAYER" and aura.isFromPlayerOrPlayerPet))
                        and engine.AuraContainerUtil.DoesAuraPassCandidateFilters(container.unit, aura, g.filters) then
                        group.elements[1] = g.button
                        break
                    end
                end
                groups[#groups + 1] = group
            end
        end
        flow:Apply(container, groups)
    end
end

local function run(root)
    local layout = nativeLayout(root)
    local secret = {}
    local info = { present = true, connected = true, visible = true, assist = true,
        dead = false, role = "HEALER", spec = 105, known = true, range = true }
    local events, created, due = {}, 0, nil
    local function safe(v, fallback) if v == secret then return fallback end return v end
    local function region()
        local r = { ClearAllPoints = noop, SetTexCoord = noop, SetDrawLayer = noop, EnableMouse = noop,
            SetHeight = noop, SetWidth = noop }
        function r:SetPoint(point, anchor, edge, x, y) self[point] = { anchor, edge, x, y } end
        function r:SetAllPoints(target) self.target = target end
        function r:SetColorTexture(...) self.color = { ... } end
        function r:SetTexture(icon) self.icon = icon end
        function r:SetDesaturated(v) self.gray = v end
        function r:SetSize(w, h) self.w, self.h = w, h end
        function r:SetShown(v) self.shown = v end
        function r:SetAlpha(v) self.alpha = v end
        return r
    end
    local function frame(kind, _, parent, template)
        local f = region()
        f.parent, f.template, f.CreateTexture = parent, template, region
        function f:GetFrameLevel() return self.level or 1 end
        function f:SetFrameLevel(level) self.level = level end
        function f:Hide() self.shown = false end
        function f:Show() self.shown = true end
        function f:SetClipsChildren(v) self.clips = v end
        function f:SetAlphaFromBoolean(v, a, b) self.range = v; self.alpha = v and a or b end
        -- Several modules listen to the same event on frames of their own.
        function f:RegisterEvent(event)
            local listeners = events[event] or {}
            events[event] = listeners
            for _, listener in ipairs(listeners) do if listener == self then return end end
            listeners[#listeners + 1] = self
        end
        function f:SetScript(name, fn) assert(not parent, "unexpected indicator script"); self[name] = fn end
        if kind ~= "AuraContainer" then assert(kind == "Frame"); return f end
        created = created + 1
        assert(template == "CustomAuraContainerTemplate")
        f.groups = {}
        function f:SetEditModePreviewEnabled(v) assert(not v) end
        function f:SetUnit(v) self.unit = v end
        function f:SetEnabled(v) self.enabled = v end
        function f:AddAuraGroup(key, filter, opts)
            assert(opts.maxFrameCount == 1 and not self.groups[key])
            local button = region()
            opts.initializeFrame(button)
            assert(button.alpha == 0)
            function button:GetSize() return self.w, self.h end
            local g = { button = button, filter = filter, filters = opts.candidateFilters,
                layout = opts.layout, enabled = true }
            self.groups[key], self.groups[#self.groups + 1] = g, g
        end
        function f:SetAuraGroupEnabled(k, v) self.groups[k].enabled = v end
        function f:SetAuraGroupFilterString(k, v) self.groups[k].filter = v end
        function f:SetAuraGroupCandidateFilters(k, v) self.groups[k].filters = v end
        return f
    end

    local env = setmetatable({
        CreateFrame = frame, _G = { QUI = {} }, wipe = wipeTable,
        C_Secrets = { ShouldAurasBeSecret = yes }, InCombatLockdown = yes,
        C_UnitAuras = setmetatable({}, { __index = function() return function() error("aura read") end end }),
        C_SpellBook = { IsSpellKnown = function(id) return id == 10 and info.known end },
        C_Spell = { DoesSpellExist = function(id) return id < 100 end, GetSpellTexture = function(id) return id + 100 end },
        -- A timer started by an event handler runs after the whole dispatch.
        C_Timer = { After = function(_, fn) if due then due[#due + 1] = fn else fn() end end },
        UnitIsUnit = no, UnitExists = function() return info.present end, UnitIsVisible = function() return info.visible end,
        UnitCanAssist = function() return info.assist end, UnitIsConnected = function() return info.connected end,
        UnitIsDeadOrGhost = function() return info.dead end, UnitPhaseReason = function() return info.phase end,
        UnitGroupRolesAssigned = function() return info.role end,
        GetSpecialization = function() return 1 end, GetSpecializationInfo = function() return info.spec end,
    }, { __index = _G })
    local db = { party = { auras = { elementsSeeded = true, elements = {} } }, raid = {} }
    local ns = {
        Addon = { AuraSkin = {} }, SafeCall = function(_, fn, ...) return true, fn(...) end,
        Helpers = { SafeValue = safe, IsSecretValue = function(v) return v == secret end,
            CreateDBGetter = function() return function() return db end end },
        QUI_GroupFrames = { GetFrameUnit = function(f) return f.unit end,
            CheckUnitRange = function() return info.range end, unitFrameMap = {} },
        CDMAuraRuntime = { ResolveAbilityAuraSpellID = function(id) return 11, id == 10 or id == 11 end },
        CDMSpellData = { GetAuraIDsForSpell = function(_, id) if id == 11 then return { 11, 12 } end end },
        CDMIndex = { Get = function(id) if id == 11 then return { cooldownID = 33 } end end },
        CDMCatalog = { GetCooldownInfo = function(id) return { isKnown = id == 33 and info.known } end },
    }
    for _, name in ipairs({ "aura_elements", "aura_glue", "aura_slots", "aura_surface", "group_frame_chrome" }) do
        loadIn("core/" .. name .. ".lua", env, "QUI", ns)
    end
    local gf = "QUI_GroupFrames/groupframes/"
    for _, name in ipairs({ "group_frames_icon_layout", "groupframes_aura_model", "groupframes_missing_auras",
        "groupframes_auras", "groupframes_aura_render", "settings/group_frames_preview_driver" }) do
        loadIn(gf .. name .. ".lua", env, "QUI_GroupFrames", ns)
    end
    local E, G = ns.AuraElements, ns.QUI_GroupFrameAuras
    local function host(unit, raid)
        local f = frame("Frame")
        f.unit, f._isRaid, f.healthBar = unit, raid, frame("Frame")
        f.healthBar.GetStatusBarTexture = function() return "fill" end
        if unit then ns.QUI_GroupFrames.unitFrameMap[unit] = { f } end
        return f
    end
    local function fire(event)
        local listeners = assert(events[event])
        due = {}
        for i = 1, #listeners do listeners[i]:OnEvent(event) end
        local queue = due
        due = nil
        for _, fn in ipairs(queue) do fn() end
    end
    local function missing(cell, ...)
        local c, clip = cell.container, cell.parent
        assert(c.enabled and cell.root.shown and clip.clips and cell.active.parent == clip)
        assert(clip.template == "DisableUntrustedLayoutScriptsTemplate" and clip.TOPLEFT[1] == c
            and clip.TOPLEFT[2] == "TOPRIGHT" and c.TOPLEFT[1] == cell.root)
        layout(c, { ... })
        local x = c.w + clip.TOPLEFT[3]
        assert(x == 0 or x >= clip.w, "partial clipping")
        return x == 0
    end

    local icon = E.NewTrackedElement({ 10, 20 })
    assert(icon.showWhenMissing == false)
    for _, bad in ipairs({ {}, { showWhenMissing = 1 }, { showWhenMissing = true, auraType = "HARMFUL" },
        { showWhenMissing = true, displayType = "bar" } }) do
        bad.mode, bad.displayType = "tracked", bad.displayType or "icon"
        assert(E.NormalizeElement(bad).showWhenMissing == false)
    end
    icon.showWhenMissing, icon.onlyMine, icon.onlyMineSpells[20], icon.applyToRoles = true, true, false, "healer"
    local copy = { elements = { ["*"] = { icon } } }
    E.EnableSpecOverride(copy, 105)
    assert(copy.elements[105][1].showWhenMissing)
    copy.elements[105][1].showWhenMissing = false
    assert(icon.showWhenMissing, "spec override mutated the shared layout")
    local a = db.party.auras
    a.elements[105], a.elements["*"] = { icon }, {}
    local p = host("party1")
    G.UpdateStripContainers(p)
    local state = assert(p._quiMissingAuras)
    local first, second = state[1], state[2]
    assert(state.count == 2 and created == 2 and #p._quiAuraContainers == 0)
    assert(first.active.target == first.root and second.active.target == second.root,
        "icon badges must remain fixed when their clipping windows move")
    assert(first.active.texture.gray and first.active.texture.icon == 111 and second.root.TOPLEFT[3] == 18)
    assert(first.container.groups[1].filter == "HELPFUL|PLAYER" and first.container.groups[1].filters.isFromPlayerOrPlayerPet)
    assert(second.container.groups[1].filter == "HELPFUL" and second.container.groups[1].filters.isFromPlayerOrPlayerPet == nil)
    local mine = { spellId = 12, isHelpful = true, isFromPlayerOrPlayerPet = true }
    local other = { spellId = 12, isHelpful = true, isFromPlayerOrPlayerPet = false }
    local shared = { spellId = 20, isHelpful = true, isFromPlayerOrPlayerPet = false }
    assert(missing(first) and missing(first, other) and not missing(first, mine) and missing(first))
    assert(missing(second, mine) and not missing(second, shared))
    info.range = nil
    G.ApplyRangeGate(p)
    assert(first.root.alpha == 0, "unknown range painted a reminder")
    info.range = true
    G.ApplyRangeGate(p, secret)
    assert(first.root.range == secret)
    G.ApplyRangeGate(p, false)
    assert(first.root.alpha == 0)
    G.ApplyRangeGate(p, true)
    assert(first.root.alpha == 1)
    for k, v in pairs({ present = false, visible = false, connected = false, dead = true,
        phase = secret, assist = secret }) do
        local old = info[k]
        info[k] = v
        assert(G.TrackedAssistStale(p), k)
        G.UpdateStripContainers(p)
        assert(state.count == 0 and not first.root.shown and not first.container.enabled, k)
        info[k] = old
        G.UpdateStripContainers(p)
        assert(state.count == 2 and created == 2)
    end
    local normalPass = ns.AuraSurface.ApplyElementPass
    local normal
    ns.AuraSurface.ApplyElementPass = function(_, elements) normal = elements[1] end
    icon.showWhenMissing = false
    G.UpdateStripContainers(p)
    assert(normal == icon and state.count == 0 and not first.container.enabled)
    icon.showWhenMissing = true
    ns.AuraSurface.ApplyElementPass = normalPass
    G.UpdateStripContainers(p)
    assert(state.count == 2 and created == 2)
    info.role = "TANK"
    fire("PLAYER_ROLES_ASSIGNED")
    assert(state.count == 0)
    info.role = "HEALER"
    fire("GROUP_ROSTER_UPDATE")
    assert(state.count == 2)
    info.known = false
    fire("SPELLS_CHANGED")
    assert(state.count == 1 and first.active.texture.icon == 120 and not second.root.shown)
    info.known = true
    fire("COOLDOWN_VIEWER_DATA_LOADED")
    assert(state.count == 2 and first.active.texture.icon == 111)
    icon.displayType = "border"
    G.UpdateStripContainers(p)
    assert(not G.EngineRendersElement(icon) and not G.FeederRendersElement(icon))
    assert(state.count == 1 and #first.active._quiBorderEdges == 4 and #first.container.groups == 2)
    assert(missing(first, other) and not missing(first, shared) and not missing(first, mine))
    icon.spells[3] = 9999
    G.UpdateStripContainers(p)
    assert(state.count == 0, "unknown family was considered absent")
    icon.spells, icon.displayType = { 10 }, "healthTint"
    G.UpdateStripContainers(p)
    assert(first.active.tint.target == "fill" and not first.container.groups[2].enabled)
    assert(missing(first, shared) and not missing(first, mine))
    info.spec = 256
    G:InvalidateLayout()
    G.UpdateStripContainers(p)
    assert(state.count == 0)
    local square = E.NewTrackedElement({ 20 }, "square")
    square.showWhenMissing, square.color = true, { 0.3, 0.7, 0.1, 0.4 }
    db.raid.auras = { elementsSeeded = true, elements = { ["*"] = { square } } }
    local unknown = host("target", true)
    G.UpdateStripContainers(unknown)
    assert(unknown._quiMissingAuras.count == 0 and created == 2)
    local raid = host("raid1", true)
    G.UpdateStripContainers(raid)
    local cell = raid._quiMissingAuras[1]
    assert(cell.active.target == cell.root, "the square must not move with its clipping window")
    assert(cell.active.texture.color[4] == 0.4 and missing(cell) and not missing(cell, shared))
    G.DisableStripContainers(raid)
    assert(not cell.root.shown and not cell.container.enabled and raid._quiMissingAuras.unit == nil)
    raid.unit = "raid2"
    G.UpdateStripContainers(raid)
    assert(cell.container.unit == "raid2" and created == 3)
    db.raid.auras.enabled = false
    G.UpdateStripContainers(raid)
    assert(not cell.root.shown)
    local preview = host()
    local driver = ns.QUI_GroupFramesPreview
    info.spec, icon.displayType = 105, "icon"
    driver._RenderFrameAuras(preview, { role = "HEALER" }, a, 0)
    local sample = preview._quiMissingAuras[1]
    assert(sample.active.texture.gray and not sample.container and created == 3)
    driver._RenderFrameAuras(preview, { role = "TANK" }, a, 0)
    assert(not sample.root.shown)
    print("PASS missing tracked auras " .. root)
end

run("tests")
run("tests/clients/forever")
