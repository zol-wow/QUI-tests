-- Run from the QUI checkout with lua5.1. Exercise both pinned clients'
-- comparators and candidate gates, the event router callback and real icon pool.
local root = "QUI_GroupFrames/groupframes/"
local function noop() end
local function wipe(t) for k in pairs(t) do t[k] = nil end end
local function loadPart(path, first, last, env)
    local f = assert(io.open(path))
    local src = f:read("*a")
    f:close()
    local i = assert(src:find(first, 1, true))
    local j = assert(src:find(last, i, true))
    setfenv(assert(loadstring(src:sub(i, j - 1))), env)()
end
local function ids(list)
    local out = {}
    for _, data in ipairs(list) do out[#out + 1] = data.auraInstanceID end
    return table.concat(out, ",")
end

local function run(prefix)
    local callbacks, after, subscribed = {}, {}, nil
    local restricted, combat, connected, role, spec = false, false, true, "TANK", 105
    local secret = setmetatable({}, { __index = function() error("opaque aura indexed") end })
    local function isSecret(value) return rawequal(value, secret) end
    local function newFrame(kind, _, parent)
        local f = { parent = parent, shown = true }
        for _, name in ipairs({ "SetSize", "SetWidth", "SetHeight", "SetColorTexture", "ClearAllPoints",
            "SetAllPoints", "SetTexCoord", "SetStatusBarTexture", "SetStatusBarColor", "SetDrawEdge",
            "SetDrawBling", "SetBlendMode", "SetWordWrap", "SetAlpha", "SetFrameLevel",
            "SetHideCountdownNumbers", "SetFont", "SetTextColor", "SetMouseMotionEnabled", "Clear" }) do
            f[name] = noop
        end
        function f:SetParent(owner) self.parent = owner end
        function f:GetFrameLevel() return 7 end
        function f:SetPoint(...) self.anchor = { ... } end
        function f:SetMouseClickEnabled(v) assert(not v) end
        function f:SetText(text) self.text = text end
        function f:SetTexture(tex) self.tex = tex end
        function f:SetBackdropBorderColor(...) self.border = { ... } end
        function f:CreateTexture() return newFrame("Texture") end
        function f:CreateFontString() return newFrame("FontString") end
        function f:Hide() self.shown = false end
        function f:Show() self.shown = true end
        function f:IsShown() return self.shown end
        function f:SetUnit(unit) self.unit = unit end
        function f:SetEnabled(v) self.enabled = v end
        function f:RegisterEvent(event) callbacks[event] = self end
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
    local probes, scans, reads, opaqueFilter, opaqueScan = 0, 0, 0, false, false
    local function get(_, id)
        assert(not restricted)
        for _, data in ipairs(list) do if data.auraInstanceID == id then return data end end
    end
    local function filtered(unit, id, filter)
        probes = probes + 1
        if opaqueFilter then return secret end
        local data = get(unit, id)
        for token in filter:gmatch("[^|]+") do
            if token == "HELPFUL" then return true end
            if token ~= "HARMFUL" and token ~= "INCLUDE_NAME_PLATE_ONLY" then
                local neg = token:sub(1, 1) == "!"
                if (data[neg and token:sub(2) or token] == true) == neg then return true end
            end
        end
        return false
    end
    local env = setmetatable({
        wipe = wipe, CreateFrame = newFrame, issecretvalue = isSecret,
        C_Timer = { After = function(_, fn) after[#after + 1] = fn end },
        InCombatLockdown = function() return combat end,
        UnitIsConnected = function() return connected end,
        GetUnitName = function(unit) if unit == "player" then return "Healer" end end,
        UnitClassBase = function() return "DRUID" end,
        RAID_CLASS_COLORS = { DRUID = { r = 1, g = 0.49, b = 0.04 } },
        UnitGroupRolesAssigned = function() return role end,
        UnitIsUnit = function(x, y) return x == y end,
        GetSpecialization = function() return 1 end, GetSpecializationInfo = function() return spec end,
        GetTime = function() return scans + reads + probes end,
        C_Secrets = { ShouldAurasBeSecret = function() return restricted end,
            GetSpellAuraSecrecy = function() return 0 end },
        C_UnitAuras = {
            GetUnitAuras = function(_, filter)
                assert(not restricted, "restricted scan")
                scans = scans + 1
                if filter == "HARMFUL" then return opaqueScan and secret or list end
                return {}
            end,
            GetAuraDataByAuraInstanceID = function(unit, id) reads = reads + 1; return get(unit, id) end,
            IsAuraFilteredOutByInstanceID = filtered,
            GetAuraDuration = noop,
        },
        AuraContainerUtil = {}, Enum = { SecrecyLevel = { NeverSecret = 0 } },
        AuraUtil = { IsPriorityDebuff = function(sid) return sid == 100 end },
    }, { __index = _G })
    env._G = env
    -- Exercise the slot and legacy lists, including an opaque continuation
    -- token after otherwise usable slots.
    if prefix == "tests" then
        function env.C_UnitAuras.GetAuraSlots(_, filter, _, token)
            assert(not restricted and token == nil)
            scans = scans + 1
            if filter ~= "HARMFUL" then return nil end
            local slots = {}
            for i = 1, #list do slots[i] = i end
            return opaqueScan and secret or nil, unpack(slots)
        end
        function env.C_UnitAuras.GetAuraDataBySlot(_, slot) return list[slot] end
    end
    local path = prefix .. "/framexml/Interface/AddOns/"
    loadPart(path .. "Blizzard_FrameXMLUtil/AuraUtil.lua", "local function IsAuraFromPlayer",
        "AuraUtil.AuraFilters =", env)
    loadPart(path .. "Blizzard_AuraContainer/Blizzard_AuraContainerUtil.lua",
        "function AuraContainerUtil.CanApplyIdentityCandidateFilters", "local AuraContainerSortComparators", env)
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
        AuraEvents = { Subscribe = function(_, name, fn) assert(name == "roster"); subscribed = fn end },
        QUI_GroupFrames = { initialized = true, GetFrameUnit = function(f) return f.unit end,
            unitFrameMap = { party1 = { host } } },
        SafeCall = function(_, fn, ...) return true, fn(...) end,
        SafeCallMethodIfPresent = function(_, obj, key, ...)
            if obj[key] then return true, obj[key](obj, ...) end
        end,
    }
    ns.Addon = { AuraSkin = ns.AuraSkin }
    local function load(file) setfenv(assert(loadfile(file)), env)("QUI", ns) end
    for _, name in ipairs({ "aura_elements", "aura_glue", "aura_slots", "aura_surface" }) do
        load("core/" .. name .. ".lua")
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
    local function fire(event)
        local f = assert(callbacks[event])
        f.OnEvent(f, event)
        table.remove(after, 1)()
    end
    local plan = P.Compile(bucket)
    assert(P.Assign(plan, list, host.unit))
    check(plan, "1", "2,3", "4,5")
    assert(bucket[1] == rest and plan[1].index == 3 and rest.debuffPriority == nil)
    assert(P.Rank({ debuffPriority = "bad" }) == 4)
    for _, data in ipairs(list) do
        assert(env.AuraContainerUtil.DoesAuraPassCandidateFilters(host.unit, data, plan[1].candidates)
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
    local identity = env.AuraContainerUtil.CanApplyIdentityCandidateFilters
    env.AuraContainerUtil.CanApplyIdentityCandidateFilters = function() return false end
    assert(P.Assign(plan, list, host.unit) and ids(plan[1].matches) == "")
    env.AuraContainerUtil.CanApplyIdentityCandidateFilters = function() return secret end
    assert(not P.Assign(plan, list, host.unit))
    env.AuraContainerUtil.CanApplyIdentityCandidateFilters = identity
    assert(not P.Assign(plan, { secret }, host.unit))
    assert(not P.Assign(plan, { { denied = true } }, host.unit))
    for _, key in ipairs({ "spellId", "auraInstanceID", "dispelName", "duration", "isBossAura", "icon" }) do
        local old = a[key]
        a[key] = secret
        assert(not P.Assign(plan, list, host.unit), key)
        a[key] = old
    end

    gfa.UpdateStripContainers(host)
    local pool = host._quiAuraContainers
    assert(not host._quiDebuffPriority and pool[1].shown and pool[2].shown and pool[3].shown)
    auras.automaticDebuffPriority = true
    b.sourceUnit = "player"
    middle.casterName = { useClassColors = true }
    middle.dispelColors = { Magic = { r = 0.25, g = 0.5, b = 1 } }
    ns.QUI_GroupFrameAuraBorderCurve = function() return true end
    gfa.UpdateStripContainers(host)
    check(host._quiDebuffPriority, "1", "2,3", "4,5")
    assert(not pool[1].shown and not pool[2].shown and pool[3].shown)
    assert(pool[3].groups[1].candidateFilters.isBossAura and pool[3].groups[1].candidateFilters.includeDispelTypes.Magic)
    assert(pool[2].groups[1].filter == "HARMFUL|RAID")
    local function icons(s) return assert(host._quiAuraRender[s.id]).icons end
    assert(icons(middle)[1]._auraInstanceID == 2 and icons(rest)[1].icon.tex == d.icon)
    assert(icons(middle)[1]._stripCaster.text == "Healer" and icons(middle)[1].border[1] == 0.25)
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
    subscribed(host.unit, { addedAuras = { f }, updatedAuraInstanceIDs = { 1 } })
    assert(reads == 2 and scans == previousScans)
    check(host._quiDebuffPriority, "1", "2,3", "4,5,6")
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
    opaqueFilter = false
    subscribed(host.unit, { isFullUpdate = true })
    assert(not pool[1].shown)
    restricted, combat = true, true
    fire("ADDON_RESTRICTION_STATE_CHANGED")
    assert(pool[1].shown and pool[2].shown and pool[3].shown and not host._quiAuraRender[rest.id])
    assert(not gfa.unitAuraCache.party1.hasFullScan)
    local frozen = setmetatable({}, { __index = function() error("read frozen cache") end })
    gfa.RenderFrameElements(host, frozen)
    restricted, combat = false, false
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
    assert(not host._quiDebuffPriority and not pool[1].shown)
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
    assert(not host._quiDebuffPriority and pool[1].shown and pool[1].unit == "raid1")
    db.raid.auras.automaticDebuffPriority = true
    gfa.UpdateStripContainers(host)
    assert(host._quiDebuffPriority.unit == "raid1" and not pool[1].shown)
    gfa.DisableStripContainers(host)
    assert(not host._quiDebuffPriority and not pool[1].shown and not pool[2].shown)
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
    print("OK: group frame debuff priority - " .. prefix)
end
run("tests")
run("tests/clients/forever")
