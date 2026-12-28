-- Run from the QUI checkout with lua5.1. Exercise both pinned clients'
-- comparators and candidate gates, the event router and real icon pool.
local root = "QUI_GroupFrames/groupframes/"
local function noop() end
local function wipe(t) for k in pairs(t) do t[k] = nil end end
local function loadPart(path, first, last, env, tail, ...)
    local f = assert(io.open(path))
    local src = f:read("*a")
    f:close()
    local i = assert(src:find(first, 1, true))
    local j = assert(src:find(last, i, true))
    return setfenv(assert(loadstring(src:sub(i, j - 1) .. (tail or ""))), env)(...)
end
local function ids(list)
    local out = {}
    for _, data in ipairs(list) do out[#out + 1] = data.auraInstanceID end
    return table.concat(out, ",")
end

local function run(prefix)
    local callbacks, after, roster = {}, {}, {}
    local restricted, combat, connected, role, spec = false, false, true, "TANK", 105
    local secret = setmetatable({}, { __index = function() error("opaque aura indexed") end })
    local function isSecret(value) return rawequal(value, secret) end
    local function newFrame(kind, _, parent)
        local f = { parent = parent, shown = true }
        for _, name in ipairs({ "SetSize", "SetColorTexture", "ClearAllPoints",
            "SetAllPoints", "SetTexCoord", "SetStatusBarTexture", "SetStatusBarColor", "SetDrawEdge",
            "SetDrawBling", "SetBlendMode", "SetWordWrap", "SetAlpha",
            "SetHideCountdownNumbers", "SetFont", "SetTextColor", "SetMouseMotionEnabled", "SetFrameStrata", "Clear" }) do
            f[name] = noop
        end
        function f:SetParent(owner) self.parent = owner end
        function f:GetFrameLevel() return self.level or (self.parent and self.parent:GetFrameLevel() + 1) or 7 end
        function f:SetFrameLevel(level) self.level = level end
        function f:SetWidth(width) self.width = width end
        function f:SetHeight(height) self.height = height end
        function f:SetVertexColor(...) self.vertex = { ... } end
        function f:SetPoint(...) self.anchor = { ... } end
        function f:SetMouseClickEnabled(v) assert(not v) end
        function f:SetText(text) self.text = text end
        function f:SetTexture(tex) self.tex = tex end
        function f:SetBackdropBorderColor(...) self.border = { ... } end
        function f:CreateTexture() return newFrame("Texture") end
        function f:CreateFontString() return newFrame("FontString") end
        function f:Hide()
            if self.shown and self.OnHide then self:OnHide() end
            self.shown = false
        end
        function f:Show() self.shown = true end
        function f:IsShown() return self.shown end
        function f:SetUnit(unit) self.unit = unit end
        function f:SetEnabled(v) self.enabled = v end
        -- Several modules listen to the same event on frames of their own.
        function f:RegisterEvent(event)
            local listeners = callbacks[event] or {}
            callbacks[event] = listeners
            for _, listener in ipairs(listeners) do if listener == self then return end end
            listeners[#listeners + 1] = self
        end
        function f:UnregisterEvent(event)
            local listeners = callbacks[event] or {}
            for i = #listeners, 1, -1 do
                if listeners[i] == self then table.remove(listeners, i) end
            end
        end
        function f:RegisterUnitEvent(event, unit)
            assert(event == "UNIT_AURA")
            roster[unit] = self
        end
        function f:SetScript(name, fn) self[name] = fn end
        if kind == "AuraContainer" then
            function f:GetAuraGroupFrame() error("native button accessed") end
        end
        return f
    end
    local function aura(id, spell, school, boss, dispellable)
        return {
            auraInstanceID = id, spellId = spell, icon = id + 100, isHarmful = true,
            isFromPlayerOrPlayerPet = false, dispelName = school, isBossAura = boss,
            RAID = dispellable, duration = 10, expirationTime = 100 - id,
        }
    end
    local a = aura(1, 100, "Magic", true, true)
    local b = aura(2, 100, "Magic", true, true)
    local c = aura(3, 300, "Curse", true, true)
    local d = aura(4, 400, "Magic", false, false)
    local e = aura(5, 500, nil, false, false)
    c.CROWD_CONTROL, d.CROWD_CONTROL, a.IMPORTANT = true, true, true
    local list = { e, b, d, a, c }
    local buffs = {
        { auraInstanceID = 90, spellId = 900, isHelpful = true },
        { auraInstanceID = 91, spellId = 901, isHelpful = true },
    }
    local probes, scans, reads, opaqueFilter, opaqueScan = 0, 0, 0, false, false
    local assist, secrecy, assistCalls = true, 0, 0
    local anchors, registrations, failAt, rejectRemoval = {}, 0, nil, false
    local function activeAnchors(unit)
        local active = {}
        for _, args in pairs(anchors) do
            assert(args.parent.shown and args.unitToken == unit and not active[args.auraIndex])
            active[args.auraIndex] = args.parent
        end
        return active
    end
    local function get(_, id)
        assert(not restricted)
        for _, data in ipairs(buffs) do if data.auraInstanceID == id then return data end end
        for _, data in ipairs(list) do if data.auraInstanceID == id then return data end end
    end
    local function filtered(unit, id, filter)
        probes = probes + 1
        if opaqueFilter then return secret end
        local data = get(unit, id)
        if data.isHelpful then return filter ~= "HELPFUL" end
        if data.isNameplateOnly and not filter:find("INCLUDE_NAME_PLATE_ONLY", 1, true) then return true end
        for token in filter:gmatch("[^|]+") do
            if token == "HELPFUL" then return true end
            if token ~= "HARMFUL" and token ~= "INCLUDE_NAME_PLATE_ONLY" then
                local neg = token:sub(1, 1) == "!"
                if (data[neg and token:sub(2) or token] == true) == neg then return true end
            end
        end
        return false
    end
    local function scan(filter)
        if filter == "HELPFUL" then return buffs end
        if filter == "HARMFUL|INCLUDE_NAME_PLATE_ONLY" then return list end
        local visible = {}
        for _, data in ipairs(list) do
            if not data.isNameplateOnly then visible[#visible + 1] = data end
        end
        return visible
    end
    local tooltip = {}
    function tooltip:IsOwned(icon) return self.owner == icon end
    function tooltip:SetOwner(icon) self.owner = icon end
    function tooltip:Hide() self.owner = nil end
    function tooltip:SetUnitAuraByAuraInstanceID(unit, id, filter)
        self.unit, self.id, self.filter = unit, id, filter
    end
    local env = setmetatable({
        wipe = wipe, CreateFrame = newFrame, issecretvalue = isSecret,
        GameTooltip = tooltip, geterrorhandler = function() return error end,
        C_Timer = { After = function(_, fn) after[#after + 1] = fn end },
        InCombatLockdown = function() return combat end,
        UnitIsConnected = function() return connected end,
        UnitCanAssist = function(player, unit, immune, uninteractable)
            assert(player == "player" and unit == "party1" and immune and uninteractable)
            assistCalls = assistCalls + 1
            return assist
        end,
        GetUnitName = function(unit) if unit == "player" then return "Healer" end end,
        UnitClassBase = function() return "DRUID" end,
        RAID_CLASS_COLORS = { DRUID = { r = 1, g = 0.49, b = 0.04 } },
        UnitGroupRolesAssigned = function() return role end,
        UnitIsUnit = function(x, y) return x == y end,
        GetSpecialization = function() return 1 end, GetSpecializationInfo = function() return spec end,
        GetTime = function() return scans + reads + probes end,
        C_Secrets = { ShouldAurasBeSecret = function() return restricted end,
            GetSpellAuraSecrecy = function(sid)
                assert(type(sid) == "number")
                if sid == 57723 then return 0 end
                return secrecy
            end },
        C_UnitAuras = {
            AddPrivateAuraAnchor = function(args)
                assert(not restricted and args.isContainer == false)
                assert(args.parent == args.iconInfo.iconAnchor.relativeTo)
                assert(args.iconInfo.iconWidth == args.iconInfo.iconHeight and args.iconInfo.iconWidth > 0)
                assert(args.showCooldownFrame and args.showCountdownNumbers)
                if args.auraIndex == failAt then return nil end
                registrations = registrations + 1
                anchors[registrations] = args
                return registrations
            end,
            RemovePrivateAuraAnchor = function(id)
                assert(anchors[id], "unknown anchor removed")
                anchors[id] = nil
            end,
            GetUnitAuras = function(_, filter)
                assert(not restricted, "restricted scan")
                scans = scans + 1
                if filter == "HARMFUL" and opaqueScan then return secret end
                return scan(filter)
            end,
            GetAuraDataByAuraInstanceID = function(unit, id) reads = reads + 1; return get(unit, id) end,
            IsAuraFilteredOutByInstanceID = filtered,
            GetAuraDuration = noop,
        },
        Enum = { SecrecyLevel = { NeverSecret = 0 } },
        AuraUtil = { IsPriorityDebuff = function(sid) return sid == 100 end },
    }, { __index = _G })
    env._G = env
    -- Exercise the slot and legacy lists, including an opaque continuation
    -- token after otherwise usable slots.
    if prefix == "tests" then
        function env.C_UnitAuras.GetAuraSlots(_, filter, _, token)
            assert(not restricted and token == nil)
            scans = scans + 1
            local slots = {}
            for i, data in ipairs(scan(filter)) do slots[i] = data.auraInstanceID end
            return opaqueScan and secret or nil, unpack(slots)
        end
        env.C_UnitAuras.GetAuraDataBySlot = get
    end
    local path = prefix .. "/framexml/Interface/AddOns/"
    loadPart(path .. "Blizzard_FrameXMLUtil/AuraUtil.lua", "local function IsAuraFromPlayer",
        "AuraUtil.AuraFilters =", env)
    -- The container utilities live in the secure environment. Use the pinned
    -- policy as an independent oracle without exposing it to addon code.
    local native = setmetatable({ AuraContainerUtil = {} }, { __index = env })
    loadPart(path .. "Blizzard_AuraContainer/Blizzard_AuraContainerUtil.lua",
        "function AuraContainerUtil.ShouldIncludeAuraForFilterString", "function AuraContainerUtil.GetPandemicWindow", native)
    loadPart(path .. "Blizzard_AuraContainer/Blizzard_AuraContainerUtil.lua",
        "function AuraContainerUtil.CanApplyIdentityCandidateFilters", "local AuraContainerSortComparators", native)
    local db = { party = { auras = { enabled = true, elementsSeeded = true, elements = {} } } }
    local host = newFrame("Frame")
    host.unit = "party1"
    local ns = {
        Helpers = {
            CreateDBGetter = function() return function() return db end end,
            IsSecretValue = isSecret, CanAccessTable = function(t) return not t.denied end,
            HasSecretValue = function(...)
                for i = 1, select("#", ...) do if isSecret(select(i, ...)) then return true end end
                return false
            end,
            SafeValue = function(v, fallback) if isSecret(v) then return fallback end return v end,
        },
        SkinBase = { ApplyPixelBackdrop = noop },
        AuraSkin = { LayoutAnchor = function() return "BOTTOMRIGHT" end,
            Configure = function(container, _, groups) container.groups = groups end },
        QUI_GroupFrames = { initialized = true, GetFrameUnit = function(f) return f.unit end,
            unitFrameMap = { party1 = { host } } },
        SafeCall = function(_, fn, ...)
            if rejectRemoval and fn == env.C_UnitAuras.RemovePrivateAuraAnchor then return false end
            return true, fn(...)
        end,
        SafeCallMethodIfPresent = function(_, obj, key, ...)
            if obj[key] then return true, obj[key](obj, ...) end
        end,
    }
    ns.Addon = { AuraSkin = ns.AuraSkin }
    dofile("tools/_combat_queue.lua")(ns, { env = env })
    local function load(file) setfenv(assert(loadfile(file)), env)("QUI", ns) end
    for _, name in ipairs({ "aura_events", "aura_elements", "aura_glue", "aura_slots", "aura_surface" }) do
        load("core/" .. name .. ".lua")
    end
    local dispatch
    for _, entry in ipairs(ns.QUI_PerfRegistry) do
        if entry.name == "AuraDispatch" then dispatch = entry.frame end
    end
    local function queue(unit, info)
        roster[unit]:OnEvent("UNIT_AURA", unit, info)
    end
    local function flush()
        assert(dispatch:IsShown())
        dispatch:OnUpdate()
    end
    local function subscribed(unit, info)
        queue(unit, info)
        flush()
    end
    load(root .. "group_frames_icon_layout.lua")
    for _, name in ipairs({ "aura_model", "debuff_priority", "auras", "aura_render" }) do
        load(root .. "groupframes_" .. name .. ".lua")
    end
    local gfa, P, E = ns.QUI_GroupFrameAuras, ns.QUI_GFDebuffPriority, ns.AuraElements
    local function strip(rank, cap)
        local s = E.NewFilterStripElement("HARMFUL")
        s.debuffPriority, s.maxIcons = rank, cap
        return s
    end
    local high, middle, rest = strip(1, 1), strip(2, 2), strip(nil, 3)
    E.ApplyWhatToShow(high, "boss")
    high.dispelFilterMode, high.dispelTypes = "include", { Magic = true }
    E.ApplyWhatToShow(middle, "dispellable")
    local bucket = { rest, middle, high }
    local auras = db.party.auras
    auras.elements["*"] = bucket
    local function check(plan, one, two, three)
        assert(ids(plan[1].matches) == one, "first got " .. ids(plan[1].matches))
        assert(ids(plan[2].matches) == two, "second got " .. ids(plan[2].matches))
        assert(ids(plan[3].matches) == three, "last got " .. ids(plan[3].matches))
    end
    local function fire(event, unit)
        local listeners = { unpack(assert(callbacks[event])) }
        assert(#listeners > 0, event .. " has no listener")
        for _, f in ipairs(listeners) do f.OnEvent(f, event, unit) end
        local due = after
        after = {}
        for _, fn in ipairs(due) do fn() end
    end
    -- Spell secrecy and importance are static client metadata. The client
    -- announces a new spell set with SPELLS_CHANGED.
    local function setSecrecy(level)
        secrecy = level
        fire("SPELLS_CHANGED")
    end
    local plan = P.Compile(bucket)
    assert(P.Assign(plan, list, host.unit))
    check(plan, "1", "2,3", "4,5")
    assert(bucket[1] == rest and plan[1].index == 3 and rest.debuffPriority == nil)
    assert(P.Rank({ debuffPriority = "bad" }) == 4)
    for _, data in ipairs(list) do
        assert(native.AuraContainerUtil.DoesAuraPassCandidateFilters(host.unit, data, plan[1].candidates)
            == (data == a or data == b))
    end
    high.blacklist[100], middle.dispelFilterMode, middle.dispelTypes = true, "exclude", { Curse = true }
    middle.sortReverse = true
    plan = P.Compile(bucket)
    assert(P.Assign(plan, list, host.unit))
    check(plan, "", "2,1", "3,4,5")
    assert(high.blacklist[100] and middle.dispelTypes.Curse)
    high.blacklist[100], middle.dispelFilterMode, middle.sortReverse = nil, "off", false
    high.sortRule = "EXPIRY_ONLY"
    plan = P.Compile(bucket)
    assert(P.Assign(plan, list, host.unit))
    check(plan, "2", "1,3", "4,5")
    high.sortRule = "INDEX"

    local multi, last = strip(2, 1), strip(2, 0)
    multi.filterMode, multi.classifications = "classify", { dispellable = true, crowdControl = true }
    local ignored, disabled = strip(0, 1), strip(1, 2)
    disabled.enabled = false
    plan = P.Compile({ ignored, multi, E.NewFilterStripElement("HELPFUL"), disabled, last })
    assert(#plan == 2 and plan[1].element == multi and plan[2].element == last)
    assert(P.Assign(plan, list, host.unit))
    assert(ids(plan[1].matches) == "3,1" and ids(plan[2].matches) == "2,4,5")
    multi.filterMode, multi.filterFlags = "flags", { RAID = true, IMPORTANT = "exclude" }
    multi.onlyMine, b.PLAYER, b.isFromPlayerOrPlayerPet = true, true, true
    plan = P.Compile({ multi, last })
    assert(P.Assign(plan, list, host.unit) and ids(plan[1].matches) == "2")
    multi.onlyMine, b.PLAYER, b.isFromPlayerOrPlayerPet = false, false, false
    multi.filterMode, multi.whitelist, multi.blacklist = "whitelist", { [300] = true, [400] = true }, { [300] = true }
    plan = P.Compile({ multi, last })
    assert(P.Assign(plan, list, host.unit) and ids(plan[1].matches) == "4")
    assert(assistCalls == 0, "never-secret spells should not need a reaction probe")
    setSecrecy(1)
    assert(P.Assign(plan, list, host.unit) and ids(plan[1].matches) == "")
    assert(not native.AuraContainerUtil.DoesAuraPassCandidateFilters(host.unit, d, plan[1].candidates))
    assist = false
    assert(P.Assign(plan, list, host.unit) and ids(plan[1].matches) == "4")
    assert(native.AuraContainerUtil.DoesAuraPassCandidateFilters(host.unit, d, plan[1].candidates))
    assist = secret
    assert(not P.Assign(plan, list, host.unit))
    assist = true
    setSecrecy(secret)
    assert(not P.Assign(plan, list, host.unit))
    secrecy = nil
    assert(not P.Assign(plan, list, host.unit))
    -- No SPELLS_CHANGED here: an opaque or failed probe must not be cached.
    secrecy = 1
    assert(P.Assign(plan, list, host.unit) and ids(plan[1].matches) == "",
        "an unreadable secrecy probe stuck after it became readable")
    local encounter = strip(1, 0)
    E.ApplyWhatToShow(encounter, "encounter")
    encounter.blacklist[100] = true
    local encounterPlan = P.Compile({ encounter, last })
    local oldSpell = e.spellId
    e.spellId = 57723
    assert(P.Assign(encounterPlan, list, host.unit))
    assert(ids(encounterPlan[1].matches) == "1,2,3,4" and ids(encounterPlan[2].matches) == "5")
    e.spellId = oldSpell
    setSecrecy(0)
    assert(not P.Assign(plan, { secret }, host.unit))
    assert(not P.Assign(plan, { { denied = true } }, host.unit))
    for _, key in ipairs({ "spellId", "auraInstanceID", "dispelName", "duration", "isBossAura", "icon",
        "applications", "sourceUnit", "isPrivate" }) do
        local old = a[key]
        a[key] = secret
        assert(not P.Assign(plan, list, host.unit), key)
        a[key] = old
    end
    a.isPrivate = true
    assert(not P.Assign(plan, list, host.unit))
    a.isPrivate = nil
    local important = strip(1, 1)
    important.sortRule = "IMPORTANT_ONLY"
    local importantPlan = P.Compile({ important, last }, host.unit)
    env.C_Spell = { IsSpellImportant = function() return secret end }
    assert(not P.Assign(importantPlan, list, host.unit), "opaque importance reached the comparator")
    -- Readable again without SPELLS_CHANGED: the opaque result was not cached.
    env.C_Spell.IsSpellImportant = function(id) return id == 400 end
    assert(P.Assign(importantPlan, list, host.unit) and ids(importantPlan[1].matches) == "4")
    env.C_Spell.IsSpellImportant = function(id) return id == 300 end
    fire("SPELLS_CHANGED")
    assert(P.Assign(importantPlan, list, host.unit) and ids(importantPlan[1].matches) == "3",
        "SPELLS_CHANGED kept stale spell importance")

    gfa.UpdateStripContainers(host)
    local pool = host._quiAuraContainers
    assert(not host._quiDebuffPriority and pool[1].shown and pool[2].shown and pool[3].shown)
    assert(registrations == 0)
    auras.automaticDebuffPriority = true
    b.sourceUnit = "player"
    middle.casterName = { useClassColors = true }
    middle.dispelColors = { Magic = { r = 0.25, g = 0.5, b = 1 } }
    ns.QUI_GroupFrameAuraBorderCurve = function() return true end
    local register = env.C_UnitAuras.AddPrivateAuraAnchor
    env.C_UnitAuras.AddPrivateAuraAnchor = nil
    gfa.UpdateStripContainers(host)
    assert(pool[1].shown and pool[2].shown and pool[3].shown and not next(anchors))
    env.C_UnitAuras.AddPrivateAuraAnchor = register
    failAt = 2
    gfa.UpdateStripContainers(host)
    assert(pool[1].shown and pool[2].shown and pool[3].shown and not next(anchors),
        "partial private coverage must roll back before replacing any strip")
    failAt = nil
    gfa.UpdateStripContainers(host)
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    assert(not pool[1].shown and not pool[2].shown and pool[3].shown)
    assert(pool[3].groups[1].candidateFilters.isBossAura and pool[3].groups[1].candidateFilters.includeDispelTypes.Magic)
    assert(pool[2].groups[1].filter == "HARMFUL|RAID")
    local function icons(s) return assert(host._quiAuraRender[s.id]).icons end
    local function expectPoint(icon, corner, target, x, y)
        local point = icon.anchor
        assert(point[1] == corner and point[3] == target and point[4] == x and point[5] == y,
            ("got %s -> %s (%s,%s)"):format(point[1], point[3], point[4], point[5]))
    end
    local private = activeAnchors(host.unit)
    assert(#private == 5, "one private display per unit frame, independent of the number of replacements")
    expectPoint(private[1], "BOTTOMRIGHT", "BOTTOMRIGHT", -32, 0)
    local before = registrations
    gfa:RenderFrame(host)
    assert(registrations == before, "unchanged update re-registered private anchors")
    local saved = list
    list = { d, e }
    subscribed(host.unit, { isFullUpdate = true })
    assert(pool[1].shown and pool[2].shown and pool[3].shown and not next(anchors))
    list = saved
    subscribed(host.unit, { isFullUpdate = true })
    assert(#activeAnchors(host.unit) == 5)
    assert(not gfa.ApplyAuraDelta(host.unit, { addedAuras = { secret } }, true))
    assert(not gfa.ApplyAuraDelta(host.unit, { addedAuras = { { auraInstanceID = secret } } }, true))
    assert(not gfa.ApplyAuraDelta(host.unit, { updatedAuraInstanceIDs = { secret } }, true))
    assert(not gfa.ApplyAuraDelta(host.unit, { removedAuraInstanceIDs = { secret } }, true))
    rest.growDirection, rest.iconsPerRow = "CENTER", 1
    gfa.UpdateStripContainers(host)
    expectPoint(icons(rest)[1], "BOTTOMLEFT", "BOTTOMRIGHT", -7, -15)
    expectPoint(icons(rest)[2], "BOTTOMLEFT", "BOTTOMRIGHT", -7, 1)
    rest.growDirection, rest.iconsPerRow = "LEFT", 0
    gfa.UpdateStripContainers(host)
    assert(icons(middle)[1]._auraInstanceID == 2 and icons(rest)[1].icon.tex == d.icon)
    assert(icons(middle)[1]._stripCaster.text == "Healer" and icons(middle)[1].border[1] == 0.25)
    high.blacklist[100] = true
    setSecrecy(1)
    gfa.UpdateStripContainers(host)
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    local sameReaction = probes
    fire("UNIT_FLAGS", "player")
    assert(probes == sameReaction, "an unchanged reaction re-filtered the roster")
    assist = false
    fire("UNIT_FACTION", host.unit)
    check(host._quiDebuffPriority, "", "1,2", "3,4,5")
    assist = secret
    fire("UNIT_FLAGS", "player")
    assert(pool[1].shown and pool[2].shown and pool[3].shown)
    assist = true
    fire("UNIT_FACTION", "player")
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    high.blacklist[100] = nil
    setSecrecy(0)
    gfa.UpdateStripContainers(host)
    -- This addition wins the first capped slot by ID if the delta trusts
    -- isHarmful over the client's filter. It must not enter the base cache.
    local hidden = aura(0, 800, "Magic", true, true)
    hidden.isNameplateOnly = true
    list[6] = hidden
    local accepts = native.AuraContainerUtil.ShouldIncludeAuraForFilterString
    assert(not accepts(host.unit, hidden, pool[3].groups[1].filter))
    subscribed(host.unit, { addedAuras = { hidden } })
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    local cache = gfa.unitAuraCache.party1
    assert(not cache.debuffsByID[0] and not cache.debuffsBySpellID[800] and #cache.debuffs == 5,
        "filtered addition polluted the ordinary debuff cache")
    local oldIcon = icons(rest)[1]
    oldIcon:OnEnter()
    assert(tooltip.id == 4 and tooltip.filter == "HARMFUL")
    rest.nameplateOnly = true
    host:SetFrameLevel(80)
    gfa.UpdateStripContainers(host)
    check(host._quiDebuffPriority, "1", "2,3", "0,4,5")
    assert(not tooltip.owner, "released icon kept a tooltip")
    assert(accepts(host.unit, hidden, pool[1].groups[1].filter))
    local first = icons(rest)[1]
    first:OnEnter()
    assert(tooltip.unit == host.unit and tooltip.id == 0 and tooltip.filter == pool[1].groups[1].filter,
        "nameplate-only tooltip lost the strip filter")
    first:OnLeave()
    local reused = false
    for _, s in ipairs({ rest, middle }) do
        for _, icon in ipairs(icons(s)) do
            if icon == oldIcon then reused = true end
            assert(icon:GetFrameLevel() > host:GetFrameLevel()
                and icon._stripText:GetFrameLevel() == icon.cooldown:GetFrameLevel() + 1,
                "reused text fell behind its new cooldown")
        end
    end
    assert(reused)
    list[6] = nil
    subscribed(host.unit, { removedAuraInstanceIDs = { 0 } })
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    list[6] = hidden
    subscribed(host.unit, { addedAuras = { hidden } })
    check(host._quiDebuffPriority, "1", "2,3", "0,4,5")
    rest.nameplateOnly = false
    gfa.UpdateStripContainers(host)
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    list[6] = nil
    subscribed(host.unit, { removedAuraInstanceIDs = { 0 } })
    -- Exercise the curve path as well as a per-school override. The
    -- native dispel layer normally hides for an untyped debuff.
    env.C_UnitAuras.GetAuraDispelTypeColor = function(unit, id, curve)
        assert(curve)
        local typed = get(unit, id).dispelName
        return { GetRGBA = function() return typed and 0.6 or 0, 0, 0, 1 end }
    end
    rest.borderSize, rest.borderColor = 3, { 0.4, 0.3, 0.2, 0.5 }
    gfa.UpdateStripContainers(host)
    local typed, untyped = unpack(icons(rest))
    local edges = typed._quiTypeBorder
    assert(typed.icon.anchor[5] == 3 and edges.top.shown and edges.top.vertex[1] == 0.6)
    assert(edges.top.height == 3 and edges.bottom.height == 3 and edges.left.width == 3 and edges.right.width == 3,
        "type border did not fill the configured inset")
    assert(not untyped._quiTypeBorder.top.shown and untyped.border[1] == 0.4 and untyped.border[4] == 0.5,
        "untyped aura lost its configured border")
    assert(icons(middle)[1].border[1] == 0.25 and not icons(middle)[1]._quiTypeBorder.top.shown)
    rest.dispelBorderMode, rest.dispelColors = "all", { None = { r = 0.8, g = 0.2, b = 0.1 } }
    gfa.UpdateStripContainers(host)
    assert(icons(rest)[2].border[1] == 0.8, "explicit untyped override ignored")
    rest.dispelBorderMode, rest.dispelColors = "debuffs", nil
    rest.hideBorder = true
    gfa.UpdateStripContainers(host)
    assert(not icons(rest)[1]._quiTypeBorder.top.shown and icons(rest)[1].border[4] == 0)
    rest.hideBorder, rest.borderSize, rest.borderColor = false, nil, nil
    gfa.UpdateStripContainers(host)
    assert(icons(rest)[1]._quiTypeBorder.top.height == 1, "pooled border kept its old width")
    local previousScans = scans
    a = aura(1, 100, "Magic", false, true)
    list[4] = a
    a.applications = 3
    subscribed(host.unit, { updatedAuraInstanceIDs = { 1 } })
    check(host._quiDebuffPriority, "2", "1,3", "4,5")
    assert(reads == 1 and scans == previousScans and icons(middle)[1]._stripStack.text == 3)
    assert(icons(middle)[1]._stripCaster.text == "")
    local f = aura(6, 600, "Disease", false, true)
    a = aura(1, 100, "Magic", true, true)
    list[4], list[6] = a, f
    rest.growDirection, rest.iconsPerRow, rest.rowSpacing, rest.anchor = "CENTER", 2, 6, "TOP"
    subscribed(host.unit, { addedAuras = { f }, updatedAuraInstanceIDs = { 1 } })
    assert(reads == 2 and scans == previousScans)
    check(host._quiDebuffPriority, "1", "2,3", "4,5,6")
    expectPoint(icons(rest)[1], "TOPLEFT", "TOP", -15, 17)
    expectPoint(icons(rest)[2], "TOPLEFT", "TOP", 1, 17)
    expectPoint(icons(rest)[3], "TOPLEFT", "TOP", -15, -3)
    expectPoint(activeAnchors(host.unit)[1], "TOPLEFT", "TOP", 1, -3)
    rest.growDirection, rest.iconsPerRow, rest.rowSpacing, rest.anchor = "LEFT", 0, nil, "BOTTOMRIGHT"
    table.remove(list, 4)
    subscribed(host.unit, { removedAuraInstanceIDs = { 1 } })
    check(host._quiDebuffPriority, "2", "3,6", "4,5")
    assert(icons(middle)[2]._auraInstanceID == 6 and #icons(rest) == 2)
    assert(icons(middle)[1]._stripStack.text == "" and icons(middle)[1].border[1] ~= 0.25)
    opaqueScan = true
    subscribed(host.unit, { isFullUpdate = true })
    assert(gfa.unitAuraCache.party1.incompleteDebuffs and pool[1].shown and pool[2].shown)
    opaqueScan = false
    subscribed(host.unit, { updatedAuraInstanceIDs = { 2 } })
    assert(not gfa.unitAuraCache.party1.incompleteDebuffs and not pool[1].shown)
    local texture = d.icon
    d.icon = nil
    subscribed(host.unit, { updatedAuraInstanceIDs = { 4 } })
    assert(pool[1].shown and pool[2].shown, "missing texture left an old icon in place")
    d.icon = texture
    opaqueFilter = true
    subscribed(host.unit, { isFullUpdate = true })
    assert(pool[1].shown and pool[2].shown and pool[3].shown, "unreadable match must retain native strips")
    assert(not next(anchors))
    opaqueFilter = false
    subscribed(host.unit, { isFullUpdate = true })
    assert(not pool[1].shown)
    restricted, combat = true, true
    rejectRemoval = prefix == "tests/clients/forever"
    fire("ADDON_RESTRICTION_STATE_CHANGED")
    assert(pool[1].shown and pool[2].shown and pool[3].shown and not host._quiAuraRender[rest.id])
    assert(not private[1].shown, "private backup survived native restoration")
    if rejectRemoval then
        assert(next(anchors))
        for _, args in pairs(anchors) do assert(not args.parent.shown) end
    else
        assert(not next(anchors))
    end
    assert(not gfa.unitAuraCache.party1.hasFullScan)
    local frozen = setmetatable({}, { __index = function() error("read frozen cache") end })
    gfa.RenderFrameElements(host, frozen)
    restricted, combat = false, false
    if rejectRemoval then
        rejectRemoval = false
        fire("PLAYER_REGEN_ENABLED")
        assert(not next(anchors), "blocked private anchor removal was not retried")
    end
    gfa:RenderFrame(host)
    assert(pool[1].shown, "stale cache used after lift")
    subscribed(host.unit, { isFullUpdate = true })
    assert(not pool[1].shown)
    high.applyToRoles = "tank"
    role = "HEALER"
    fire("PLAYER_ROLES_ASSIGNED")
    assert(#host._quiDebuffPriority == 2 and pool[2].shown and not pool[3].shown)
    assert(ids(host._quiDebuffPriority[1].matches) == "2,3")
    middle.applyToRoles, rest.applyToRoles = "tank", "tank"
    gfa.UpdateStripContainers(host)
    assert(#host._quiDebuffPriority == 0 and not pool[1].shown)
    role = "TANK"
    fire("PLAYER_ROLES_ASSIGNED")
    check(host._quiDebuffPriority, "2", "3,6", "4,5")
    middle.applyToRoles, rest.applyToRoles = "all", "all"
    -- A claim in the first classification must leave room for a different
    -- debuff from that group and the full cap from the second classification.
    multi.filterMode, multi.whitelist, multi.blacklist = "classify", {}, {}
    local cc = strip(2, 1)
    E.ApplyWhatToShow(cc, "crowdControl")
    auras.elements["*"] = { cc, multi, last }
    gfa.UpdateStripContainers(host)
    check(host._quiDebuffPriority, "3", "4,2", "5,6")
    assert(#icons(multi) == 2 and icons(multi)[2]._auraInstanceID == 2)
    cc.debuffPriority = 0
    gfa.UpdateStripContainers(host)
    assert(pool[1].shown and ids(host._quiDebuffPriority[1].matches) == "3,2")
    auras.elements["*"] = bucket
    connected = false
    gfa.UpdateStripContainers(host)
    assert(not host._quiDebuffPriority and not pool[1].shown and not next(anchors))
    connected, role = true, "TANK"
    E.EnableSpecOverride(auras, spec)
    local override = auras.elements[spec]
    override[1].debuffPriority, override[1].maxIcons = 1, 1
    assert(rest.debuffPriority == nil and override[2].debuffPriority == 2)
    gfa.UpdateStripContainers(host)
    assert(host._quiDebuffPriority[1].element == override[1])
    spec = 256
    gfa:InvalidateLayout()
    gfa.UpdateStripContainers(host)
    assert(host._quiDebuffPriority[1].element == high)

    db.raid = { auras = { enabled = true, elementsSeeded = true, elements = { ["*"] = bucket } } }
    host._isRaid, host.unit = true, "raid1"
    gfa.UpdateStripContainers(host)
    assert(not host._quiDebuffPriority and pool[1].shown and pool[1].unit == "raid1" and not next(anchors))
    db.raid.auras.automaticDebuffPriority = true
    rest.blacklist[12345] = true
    gfa.UpdateStripContainers(host)
    assert(host._quiDebuffPriority.unit == "raid1" and not pool[1].shown)
    assert(#activeAnchors("raid1") == 5)
    -- One rendered raid, one frame budget. Half of the buff refreshes
    -- coalesce through the real router, which supplies empty add/remove lists.
    local map, stats = ns.QUI_GroupFrames.unitFrameMap, gfa.auraStats
    map.party1, map.raid1 = nil, { host }
    for i = 2, 40 do
        local frame = newFrame("Frame")
        frame.unit, frame._isRaid = "raid" .. i, true
        map[frame.unit] = { frame }
        gfa.UpdateStripContainers(frame)
        assert(#frame._quiDebuffPriority == 3 and not frame._quiAuraContainers[1].shown)
    end
    env.GetTime = function() return 100000 end
    local tracked = E.NewTrackedElement({ 900 })
    local renderer = ns.QUI_GroupFrameAuraRender
    renderer:Dispatch(host, tracked, { [900] = buffs[1] })
    local cooldown = icons(tracked)[1].cooldown
    local duration = {}
    function cooldown:SetCooldownFromDurationObject(value) self.duration = value end
    env.C_UnitAuras.GetAuraDuration = function(unit, id)
        assert(unit == "raid1" and id == 90)
        return duration
    end
    local fast, deferred, refreshed = stats.fastUpdates, stats.heavyDeferred, stats.framesRefreshed
    local beforeScans, beforeReads, beforeProbes = scans, reads, probes
    for i = 1, 40 do
        queue("raid" .. i, { updatedAuraInstanceIDs = { 90 } })
        if i % 2 == 0 then queue("raid" .. i, { updatedAuraInstanceIDs = { 91 } }) end
    end
    flush()
    assert(stats.fastUpdates == fast + 40 and stats.heavyDeferred == deferred and stats.framesRefreshed == refreshed,
        "helpful refreshes consumed raid aura budget")
    assert(reads == beforeReads and scans == beforeScans and probes == beforeProbes)
    assert(cooldown.duration == duration, "buff cooldown missed the fast update")
    fire("UNIT_FLAGS", "player")
    assert(probes == beforeProbes, "reaction-independent spell lists re-filtered the raid")

    -- A mixed update should read the changed debuff only, even when it
    -- shares the router's accumulator with a buff addition and refresh.
    local added = { auraInstanceID = 92, isHelpful = true, spellId = 902 }
    buffs[3] = added
    cooldown.duration = nil
    queue(host.unit, { addedAuras = { added } })
    queue(host.unit, { updatedAuraInstanceIDs = { 90 } })
    flush()
    assert(reads == beforeReads and scans == beforeScans and probes == beforeProbes + 1,
        "a helpful add and refresh re-evaluated ranked debuffs")
    assert(gfa.unitAuraCache.raid1.buffsByID[92] == added)
    assert(cooldown.duration == duration, "buff cooldown missed a mixed update")
    local replacement = aura(3, 300, "Curse", true, true)
    replacement.applications = 7
    for i, data in ipairs(list) do if data == c then list[i] = replacement end end
    buffs[3] = nil
    queue(host.unit, { removedAuraInstanceIDs = { 92 } })
    cooldown.duration = nil
    queue(host.unit, { updatedAuraInstanceIDs = { 90, 3 } })
    flush()
    assert(reads == beforeReads + 1 and scans == beforeScans and icons(middle)[1]._stripStack.text == 7)
    assert(cooldown.duration == duration, "buff cooldown missed a simultaneous debuff update")
    renderer:Release(host, tracked.id)
    env.C_UnitAuras.GetAuraDuration = noop
    assert(not gfa.unitAuraCache.raid1.buffsByID[92])
    subscribed(host.unit, { updatedAuraInstanceIDs = { 90, 999 } })
    assert(scans > beforeScans, "unknown refresh treated as a known buff")
    opaqueScan = true
    subscribed(host.unit, { isFullUpdate = true })
    assert(gfa.unitAuraCache.raid1.incompleteDebuffs and pool[1].shown)
    opaqueScan = false
    beforeScans = scans
    subscribed(host.unit, { updatedAuraInstanceIDs = { 90 } })
    assert(scans > beforeScans and not gfa.unitAuraCache.raid1.incompleteDebuffs and not pool[1].shown)
    for i = 2, 40 do gfa.DisableStripContainers(map["raid" .. i][1]) end
    rest.blacklist[12345] = nil
    gfa.DisableStripContainers(host)
    assert(not host._quiDebuffPriority and not pool[1].shown and not pool[2].shown and not next(anchors))
    load(root .. "settings/group_frames_preview_driver.lua")
    local preview = ns.QUI_GroupFramesPreview
    local opts
    ns.AuraPreview = { Show = function(_, _, o) opts = o end }
    restricted = true
    preview._RenderFrameAuras({}, { role = "TANK" }, auras, 0)
    assert(opts.resolve(high).maxIcons == 1 and opts.resolve(middle).maxIcons == 2)
    assert(opts.icon(high, 1) == 136207 and opts.icon(middle, 1) == 136130 and opts.icon(rest, 1) == 135813)
    local red = opts.dispelColor(middle, 1, opts.resolve(middle))
    assert(red == ns.AuraGlue.DISPEL_DEFAULT_COLORS.Curse[1])
    preview._RenderFrameAuras({}, { role = "HEALER" }, auras, 0)
    assert(opts.icon(middle, 1) == 136207, "role-ineligible strip took a preview match")
    auras.automaticDebuffPriority = false
    preview._RenderFrameAuras({}, { role = "TANK" }, auras, 0)
    assert(opts.icon(middle, 1) == nil)

    -- Render both actual previews, with a nonzero power bar. The native
    -- strips pin directly to the host, including at a bottom anchor.
    local specific, overflow = strip(1, 3), strip(2, 3)
    E.ApplyWhatToShow(specific, "whitelist")
    E.ApplyWhatToShow(overflow, "whitelist")
    specific.whitelist = { [3001] = true, [57723] = true, [25771] = true, [80354] = true }
    specific.blacklist[3001] = true
    overflow.whitelist = { [57723] = true, [3001] = true }
    specific.growDirection, specific.iconsPerRow, specific.rowSpacing = "CENTER", 2, 6
    specific.onlyMine = true
    specific.dispelFilterMode, specific.dispelTypes = "include", { Poison = true }
    auras.automaticDebuffPriority, auras.elements["*"] = true, { specific, overflow }
    env.C_Spell = { GetSpellTexture = function(sid)
        if sid == 3001 then return secret end
        return sid + 100000
    end }
    local selected = P.Preview(auras.elements["*"])
    assert(#selected[specific] == 3 and selected[specific][1].dispelName == "Poison")
    assert(#selected[overflow] == 1 and selected[overflow][1].spellId == 3001)
    assert(type(selected[overflow][1].icon) == "number", "unreadable texture needs a placeholder")
    specific.maxIcons = 1
    assert(#P.Preview(auras.elements["*"])[overflow] == 2, "whitelist overlap lost overflow")
    specific.maxIcons = 3
    env.C_Spell.GetSpellName = function(sid)
        if sid == 3001 then return secret end
        return sid == 80354 and "A" or "Z"
    end
    specific.sortRule = "NAME_ONLY"
    assert(P.Preview(auras.elements["*"])[specific][1].spellId == 80354)
    specific.sortRule = "INDEX"
    ns.AuraPreview = nil
    load("core/aura_preview.lua")
    local settingsHost = { _bottomPad = 9 }
    preview._RenderFrameAuras(settingsHost, { role = "TANK" }, auras, 0)
    local renderEdit = loadPart(root .. "groupframes_editmode.lua", "local GetSpecialization =",
        "local function CreateTestFrame(", env, [[
        return function(frame, db)
            RecycleStart(frame)
            RenderAuraElementsPreview(frame, db, 20, 9, 1, nil, "party", "TANK", false)
            RecycleFinish()
            return frame._quiRecycle
        end]], "QUI", ns)
    local edit = renderEdit({}, auras)
    for i, tex in ipairs({ 125771, 157723, 180354 }) do
        assert(settingsHost._quiAuraPreview[i]._tex.tex == tex and edit.textures[i].tex == tex)
    end
    for _, frames in ipairs({ settingsHost._quiAuraPreview, edit.backdropFrames }) do
        assert(#frames == 4)
        expectPoint(frames[1], "BOTTOMLEFT", "BOTTOMRIGHT", -15, -17)
        expectPoint(frames[2], "BOTTOMLEFT", "BOTTOMRIGHT", 1, -17)
        expectPoint(frames[3], "BOTTOMLEFT", "BOTTOMRIGHT", -15, 3)
    end
    print("OK: group frame debuff priority - " .. prefix)
end
run("tests")
run("tests/clients/forever")
