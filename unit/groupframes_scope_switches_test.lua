-- Run from the QUI root. Reuse the two client FrameXML harnesses, with the
-- same stubbed artwork and real visibility, anchoring and unit map paths.
local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a")
    f:close()
    return s
end

local fixture = read("tests/unit/groupframes_raid_allocation_test.lua")
local prefix = assert(fixture:match("^(.-)\n    return state\nend"))
local harness = assert(loadstring(prefix .. "\n    return state, ns\nend\nreturn harness"))()

local function nativeFunctions(env, path, names)
    local source = read(path)
    for _, name in ipairs(names) do
        local body = assert(source:match("(function " .. name .. "%(.-\nend)"), name)
        setfenv(assert(loadstring(body, "@" .. path)), env)()
    end
end

local function setup(groupBy, forever)
    local h, ns = harness(groupBy, forever)
    local env = h.env
    env.IsInGroup = function() return h.party or env.IsInRaid() end
    env.GetNumSubgroupMembers = function() return h.party and 2 or 0 end
    env.IsActiveBattlefieldArena = function() return h.arena end
    env.C_PvP = { IsInBrawl = function() return h.brawl end }
    local client = forever and "tests/clients/forever/" or "tests/"
    setfenv(assert(loadfile(client .. "framexml/Interface/AddOns/Blizzard_UnitFrame/Shared/GroupFrameVisibility.lua")), env)()
    h.frameXML = client .. "framexml/Interface/AddOns/"
    local exists, name = env.UnitExists, env.UnitName
    env.UnitExists = function(unit) return (h.party and unit:match("^party%d$")) or exists(unit) end
    env.UnitName = function(unit)
        if h.party and unit:match("^party%d$") then return unit end
        return name(unit)
    end
    env.RegisterStateDriver = function(frame, key, value)
        assert((not h.combat or h.loading) and key == "visibility")
        frame.visibility = value
    end
    env.UnregisterStateDriver = function(frame, key)
        assert(not h.combat and key == "visibility")
        frame.visibility = nil
    end
    local hooks = {}
    env.hooksecurefunc = function(frame, key, fn)
        if type(frame) == "string" then
            hooks[frame] = key
        else
            local show = frame.Show
            frame.Show = function(self) show(self); fn(self) end
        end
    end
    env.CompactUnitFrame_UpdateUnitEvents = function() end
    env.CompactUnitFrame_UpdateReadyCheck = function() end
    env.CompactUnitFrame_UpdateSelectionHighlight = function() end
    local function native(key, parent)
        local f = env.CreateFrame("Frame", key, parent or env.UIParent)
        f:SetAlpha(0.7)
        f:RegisterEvent("GROUP_ROSTER_UPDATE")
        f:RegisterEvent("READY_CHECK")
        function f:RegisterUnitEvent(event, ...) self.events[event] = { ... } end
        function f:IsEventRegistered(event)
            local tokens = self.events[event]
            if type(tokens) == "table" then return true, unpack(tokens) end
            return tokens == true
        end
        function f:GetAlpha() return self.alpha end
        function f:SetParent(p) assert(not h.combat); self.parent = p end
        function f:IsMouseEnabled() return self.mouse end
        function f:EnableMouse(on) assert(not h.combat); self.mouse = on end
        f.mouse = true
        return f
    end
    local party = native("PartyFrame")
    local pooled = native("PooledMember", party)
    party.PartyMemberFramePool = {
        EnumerateActive = function() return function(_, prev) if not prev then return pooled end end end,
    }
    pooled:RegisterUnitEvent("UNIT_AURA", "party1", "partypet1")
    local compact = native("CompactPartyFrame", party)
    local member = native("CompactPartyFrameMember1", compact)
    local raid = native("CompactRaidFrameContainer")
    local unit = native("CompactRaidFrame1", raid)
    local group = native("CompactRaidGroup1", raid)
    local grouped = native("CompactRaidGroup1Member1", group)
    member.unit, unit.unit = "raid1", "player"
    member:RegisterUnitEvent("UNIT_HEALTH", "party2")
    unit:RegisterUnitEvent("UNIT_HEALTH", "raid1")
    for _, f in ipairs({ member, unit, grouped }) do
        f.selectionHighlight = native(nil, f)
        f.readyCheckIcon = native(nil, f)
        f.readyCheckDecline = native(nil, f)
    end
    local function call(_, obj, key, ...)
        if obj and obj[key] then return true, obj[key](obj, ...) end
    end
    ns.SafeCall = function(_, fn, ...) return true, fn(...) end
    ns.SafeCallMethod, ns.SafeCallMethodIfPresent = call, call
    h.combatQueue = dofile("tools/_combat_queue.lua")(ns, { env = env })
    setfenv(assert(loadfile("QUI_GroupFrames/groupframes/groupframes_blizzard.lua")), env)("QUI", ns)
    function h:checkOwnership(ownParty, ownRaid)
        local function check(f, original, owned)
            f:Show()
            assert((f:GetParent() ~= original) == owned, f.name)
            assert(f:GetAlpha() == (owned and 0 or 0.7) and f.mouse ~= owned, f.name)
            assert(f.events.READY_CHECK, "lost native ready checks on " .. f.name)
            if f.readyCheckIcon or f == pooled then
                assert((not f.events.GROUP_ROSTER_UPDATE) == owned, f.name)
            else
                assert(f.events.GROUP_ROSTER_UPDATE, "lost container event on " .. f.name)
            end
            if f.readyCheckIcon then
                hooks.CompactUnitFrame_UpdateReadyCheck(f)
                hooks.CompactUnitFrame_UpdateSelectionHighlight(f)
                assert(f.readyCheckIcon:GetAlpha() == (owned and 0 or 0.7), f.name)
                assert(f.readyCheckDecline:GetAlpha() == (owned and 0 or 0.7), f.name)
                assert(f.selectionHighlight:GetAlpha() == (owned and 0 or 0.7), f.name)
            end
        end
        check(party, env.UIParent, ownParty)
        check(pooled, party, ownParty)
        check(compact, party, ownParty)
        check(member, compact, ownParty)
        check(raid, env.UIParent, ownRaid)
        check(unit, raid, ownRaid)
        check(group, raid, ownRaid)
        check(grouped, group, ownRaid)
        if ownParty then
            assert(not pooled.events.UNIT_AURA and not member.events.UNIT_HEALTH)
            member:RegisterUnitEvent("UNIT_HEALTH", "party2")
            hooks.CompactUnitFrame_UpdateUnitEvents(member)
            assert(not member.events.UNIT_HEALTH, "hidden member was rearmed")
        else
            local registered, player, pet = pooled:IsEventRegistered("UNIT_AURA")
            assert(registered and player == "party1" and pet == "partypet1", "lost unit filters")
            assert(member.events.UNIT_HEALTH[1] == "party2")
        end
        assert((not unit.events.UNIT_HEALTH) == ownRaid)
    end
    function h:changeRoster(partyActive, raidSize)
        self.party = partyActive
        self:raid(raidSize)
        self:event("GROUP_ROSTER_UPDATE")
        local root = self.gf.anchorFrames.party
        if root and root.visibility then
            -- Evaluate the registered secure driver independently of the switches.
            local conditions = { group = env.IsInGroup(), ["group:raid"] = raidSize > 0,
                ["group:party"] = partyActive and raidSize == 0 }
            for clause in root.visibility:gmatch("[^;]+") do
                local condition = clause:match("%[(.-)%]")
                if not condition or conditions[condition] then
                    root:SetShown(clause:match("(%a+)$") == "show")
                    break
                end
            end
        end
        for _, f in ipairs(self.widgets) do
            if f.scripts.OnUpdate and f:IsVisible() then f.scripts.OnUpdate(f, 0.1) end
        end
        self:flushTimers()
    end
    function h:zone(partyActive, raidSize)
        self.party = partyActive
        self:raid(raidSize)
        self:event("PLAYER_ENTERING_WORLD")
        self:flushTimers()
    end
    function h:change(p, r)
        self.db.party.enabled, self.db.raid.enabled = p, r
        self.gf:RefreshSettings()
        self:flushTimers()
    end
    h.ns, h.native = ns, native
    return h
end

local function installVisibilityManager(h)
    local env = h.env
    env.EditModeManagerFrame = {
        ArePartyFramesForcedShown = function() return false end,
        AreRaidFramesForcedShown = function() return false end,
        UseRaidStylePartyFrames = function() return true end,
    }
    env.CompactRaidFrameManager = { container = env.CompactRaidFrameContainer }
    env.CompactRaidFrameContainer.enabled = true
    env.PartyFrame.UpdatePaddingAndLayout = function() end
    env.CompactPartyFrameMixin = env.CompactPartyFrame
    nativeFunctions(env, h.frameXML .. "Blizzard_UnitFrame/Shared/CompactPartyFrame.lua",
        { "CompactPartyFrameMixin:ShouldShow", "CompactPartyFrameMixin:UpdateVisibility" })
    nativeFunctions(env, h.frameXML .. "Blizzard_CompactRaidFrames/Mainline/Blizzard_CompactRaidFrameManager.lua",
        { "CompactRaidFrameManager_UpdateContainerVisibility" })
    local manager = env.CreateFrame("Frame")
    manager:RegisterEvent("GROUP_ROSTER_UPDATE")
    manager:SetScript("OnEvent", env.CompactRaidFrameManager_UpdateContainerVisibility)
    env.CompactRaidFrameManager_UpdateContainerVisibility()
end

local function loadLayout(h)
    local elements = {}
    h.ns.L = {}
    local shown = {}
    h.ns.QUI_LayoutMode = {
        isActive = true,
        IsHandleShown = function(_, key) return shown[key] == true end,
        IsElementEnabled = function(_, key) return elements[key].isEnabled() end,
        SetHandlePreviewVisible = function(self, key, visible)
            assert(visible)
            if self:IsElementEnabled(key) and not self:IsHandleShown(key) then elements[key].onOpen() end
        end,
        RegisterElement = function(_, def)
            elements[def.key] = def
            local open, close = def.onOpen, def.onClose
            def.onOpen = function() shown[def.key] = true; open() end
            def.onClose = function() shown[def.key] = false; close() end
        end,
    }
    h.env.QUI.db.profile.quiGroupFrames = h.db
    getmetatable(h.env.UIParent).__index.SetFrameStrata = function() end
    h.env.C_Timer.NewTimer = function(delay, fn)
        local timer = { Cancel = function(self) self.cancelled = true end }
        h.env.C_Timer.After(delay, function() if not timer.cancelled then fn() end end)
        return timer
    end
    -- Skip preview artwork, but use the real Layout Mode callbacks, preview
    -- containers, shared Spotlight header and deferred preview rebuild.
    local source = read("QUI_GroupFrames/groupframes/groupframes_editmode.lua")
    setfenv(assert(loadstring(source .. "\nCreateTestFrame = AcquireTestShell")), h.env)("QUI", h.ns)
    h:flushTimers()
    return elements
end

for _, forever in ipairs({ false, true }) do
    for _, raidEnabled in ipairs({ false, true }) do
        local h = setup("GROUP", forever)
        h.party, h.db.raid.enabled = true, raidEnabled
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        local watched = {}
        h.gf.Status = {
            watchPings = true,
            ObserveCompactFrame = function(frame)
                if not h.combat then watched[frame] = true end
            end,
            Configure = function() end,
            ClearPings = function() end,
            Update = function() end,
            Clear = function() end,
        }
        h.combat = true
        local member = h.native("CompactPartyFrameMember2", h.env.CompactPartyFrame)
        h:changeRoster(true, 0)
        assert(not member.events.GROUP_ROSTER_UPDATE and not watched[member])
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h:flushTimers()
        assert(watched[member], "a frame paused in combat must get its ping observer on regen")
    end

    for _, disableModule in ipairs({ false, true }) do
        local h = setup("GROUP", forever)
        h.party = true
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        local frame = assert(h.gf.unitFrameMap.party1[1])
        local state = h.api.state
        h.combat = true
        if disableModule then h.gf:Disable() else h:change(false, true) end
        state.GetFadeCurves = function() error("disabled frames must not re-fade in combat") end
        state.UpdateFrameAlpha(frame, "party1", { fadeHealthy = true, revealDispellable = true }, true, false)
    end

    -- OnShow only re-registers events. Even a subsequent UNIT_HEALTH
    -- cannot recover a missed UNIT_MAXHEALTH.
    for _, scope in ipairs({ "party", "raid" }) do
        local h = setup("GROUP", forever)
        local env = h.env
        h.party = scope == "party"
        h:raid(h.party and 0 or 6)
        local frame = h.party and env.CompactPartyFrameMember1 or env.CompactRaidGroup1Member1
        local token = h.party and "party2" or "raid1"
        nativeFunctions(env, h.frameXML .. "Blizzard_UnitFrame/Shared/CompactUnitFrame.lua", {
            "CompactUnitFrame_OnShow", "CompactUnitFrame_UpdateUnitEvents", "CompactUnitFrame_OnEvent",
            "CompactUnitFrame_SetHealthDirty", "CompactUnitFrame_OnUpdate",
            "CompactUnitFrame_UpdateMaxHealth", "CompactUnitFrame_UpdateHealth",
        })
        local function noop() end
        for _, fn in ipairs({ "UpdateInRange", "UpdateDistance", "OnVisiblityChanged", "UpdateName",
            "UpdateHealthColor", "SetHealPredictionDirty", "CheckNeedsUpdate", "CheckReadyCheckDecay",
            "UpdateStatusText" }) do env["CompactUnitFrame_" .. fn] = noop end
        local hp, max = 54, 100
        env.UnitHealth = function(unit) assert(unit == token); return hp end
        env.UnitHealthMax = function(unit) assert(unit == token); return max end
        local bar = {
            SetValue = function(self, value) self.value = value end,
            SetMinMaxValues = function(self, _, limit) self.limit = limit end,
        }
        frame.unit, frame.displayedUnit, frame.healthBar, frame.optionTable = token, token, bar, {}
        frame:SetScript("OnShow", env.CompactUnitFrame_OnShow)
        env.CompactUnitFrame_OnShow(frame)
        env.CompactUnitFrame_UpdateMaxHealth(frame)
        env.CompactUnitFrame_UpdateHealth(frame)
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        assert(not frame.events.UNIT_HEALTH and not frame.events.UNIT_MAXHEALTH)
        hp, max = 137, 150
        assert(bar.value == 54 and bar.limit == 100)
        frame:Hide()
        h:change(not h.party, h.party)
        frame:Show()
        assert(frame:IsVisible() and frame.events.UNIT_HEALTH and frame.events.UNIT_MAXHEALTH)
        assert(bar.value == hp and bar.limit == max, "stale " .. scope .. " health after release")
        hp = 140
        env.CompactUnitFrame_OnEvent(frame, "UNIT_HEALTH", token)
        env.CompactUnitFrame_OnUpdate(frame, 0)
        assert(bar.value == hp and bar.limit == max, "wrong health scale after next event")
    end

    -- Only the synchronous login window may lay out protected frames in combat.
    for _, raidSize in ipairs({ 0, 6 }) do
        local h = setup("GROUP", forever)
        h.party, h.combat, h.loading = raidSize == 0, true, true
        h:raid(raidSize)
        h:event("ADDON_LOADED", "QUI")
        h.loading = false
        assert(h.gf.initialized and h:count() == 46 and not h.api.state.inInitSafeWindow, "combat reload")
        h:flushTimers()
        local key = h.party and "party2" or "raid6"
        assert(h:visibleUnits()[key] and h.gf.unitFrameMap[key], "combat reload lost " .. key)
        if not h.party then
            assert(h.gf.raidGroupHeaders[2]:GetNumPoints() > 0, "combat reload left raid groups unanchored")
        end
        h:checkOwnership(false, false)
        h:change(false, false)
        assert(h:visibleUnits()[key], "combat settings bypassed lockdown after reload")
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h:flushTimers()
        assert(not h.gf.initialized)
        h:checkOwnership(false, false)
    end

    do
        local h = setup("GROUP", forever)
        h.combat = true
        h.gf.Initialize = function() error("failed startup") end
        local ok, err = pcall(h.event, h, "ADDON_LOADED", "QUI")
        assert(not ok and err:find("failed startup") and not h.api.state.inInitSafeWindow)
    end

    -- Native party frames carry raid units in an arena, except in brawls.
    for _, partyOnly in ipairs({ false, true }) do
        local h = setup("GROUP", forever)
        h.db.party.enabled, h.db.raid.enabled = partyOnly, not partyOnly
        h.party = true
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        h:checkOwnership(partyOnly, false)
        h.arena = true
        h:zone(true, 3)
        h:checkOwnership(not partyOnly, not partyOnly)
        assert((h:visibleUnits().raid3 ~= nil) == not partyOnly, "wrong arena raid scope")
        h.brawl = true
        h:event("UPDATE_ACTIVE_BATTLEFIELD")
        h:flushTimers()
        h:checkOwnership(false, not partyOnly)
        h.brawl = false
        h:changeRoster(true, 3)
        h:checkOwnership(not partyOnly, not partyOnly)
        h:changeRoster(true, 0)
        h:checkOwnership(partyOnly, false)
        assert((h:visibleUnits().party2 ~= nil) == partyOnly)
        h:changeRoster(true, 3)
        h.combat, h.arena = true, false
        h:zone(true, 0)
        h:checkOwnership(not partyOnly, not partyOnly)
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h:flushTimers()
        h:checkOwnership(partyOnly, false)
    end

    do
        local h = setup("GROUP", forever)
        h.party = true
        h.db.raid.spotlight = { enabled = true, filterMode = "ROLE", filterTank = true }
        h:event("ADDON_LOADED", "QUI")
        local layout = loadLayout(h)
        layout.raidFrames.onOpen()
        layout.spotlightFrames.onOpen()
        local container = h.gf.spotlightContainer
        assert(h.gf.testMode and container._previewFrames[1]:IsVisible())
        h:changeRoster(true, 0)
        assert(container._previewFrames[1]:IsVisible(), "roster hid Spotlight preview")
        h.gf:RecreateSpotlightHeader()
        assert(container._previewFrames[1]:IsVisible(), "recreating Spotlight hid the shared preview")
        layout.spotlightFrames.onClose()
        layout.spotlightFrames.onOpen()
        h.env.QUI_RefreshGroupFrames()
        h:flushTimers()
        assert(container._previewFrames[1]:IsVisible(), "settings hid Spotlight preview")
        h:change(false, true)
        h:change(true, true)
        layout.partyFrames.onClose()
        assert(h.gf.testMode, "closing an inactive preview ended the raid preview")
        layout.raidFrames.onClose()
        h:flushTimers()
        assert(not h.gf.testMode and container._previewFrames[1]:IsVisible(), "closing Raid hid Spotlight")
        h:changeRoster(true, 0)
        h.gf:RecreateSpotlightHeader()
        h:flushTimers()
        assert(container._previewFrames[1]:IsVisible(), "Spotlight needs to survive without Raid preview")
        layout.spotlightFrames.onClose()
        h:flushTimers()
        assert(h:visibleUnits().party2 and h.gf.unitFrameMap.party2, "Layout Mode lost party frames")
        assert(not h.gf.testMode and not container:IsVisible(), "Spotlight preview survived Layout Mode")
        h:checkOwnership(true, true)

        -- Disabling the last previewed scope ends the preview even if the
        -- settings timer was originally scheduled to rebuild it.
        layout.raidFrames.onOpen()
        layout.spotlightFrames.onOpen()
        h:change(false, true)
        h.db.party.enabled, h.db.raid.enabled = true, false
        h.env.QUI_RefreshGroupFrames()
        h:flushTimers()
        assert(not h.gf.testMode and h:visibleUnits().party2 and not container:IsVisible())
        h:checkOwnership(true, false)
        assert(not container._previewFrames, "disabled Spotlight retained its preview shells")
        local function setRaid(enabled)
            h.db.raid.enabled = enabled
            h.env.QUI_RefreshGroupFrames()
            h:flushTimers()
        end
        setRaid(true)
        assert(h.gf.testMode and layout.raidFrames.getFrame():IsVisible(), "Raid preview did not reopen")
        assert(container._previewFrames[1]:IsVisible(), "Spotlight preview did not reopen")
        layout.raidFrames.onClose()
        setRaid(false)
        setRaid(true)
        assert(not h.gf.testMode and container._previewFrames[1]:IsVisible(), "hidden Raid was reopened")
        layout.spotlightFrames.onClose()
        layout.raidFrames.onOpen()
        setRaid(false)
        setRaid(true)
        assert(h.gf.testMode and not container:IsVisible(), "hidden Spotlight was reopened")
        h.db.raid.enabled = false
        h.env.QUI_RefreshGroupFrames()
        h.combat = true
        h:flushTimers()
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h.combatQueue.FlushDeferred()
        h:flushTimers()
        assert(not h.gf.testMode, "combat interrupted preview teardown")
        setRaid(true)
        assert(h.gf.testMode and layout.raidFrames.getFrame():IsVisible())
        layout.raidFrames.onClose()
        h.ns.QUI_LayoutMode.isActive = false
        setRaid(false)
        setRaid(true)
        assert(not h.gf.testMode and not container:IsVisible(), "preview escaped Layout Mode")
    end

    do
        local h = setup("GROUP", forever)
        h:raid(6)
        h:event("ADDON_LOADED", "QUI")
        local layout = loadLayout(h)
        layout.partyFrames.onOpen()
        h:change(true, false)
        h:change(true, true)
        local rootShown = h.gf.anchorFrames.raid:IsShown()
        assert(not h.gf.raidGroupHeaders[1]:IsShown())
        h.combat = true
        layout.partyFrames.onClose()
        h:flushTimers()
        assert(not h.gf.testMode and h.api.pending.visibilityUpdate, "combat close must defer visibility")
        assert(rootShown == h.gf.anchorFrames.raid:IsShown() and not h.gf.raidGroupHeaders[1]:IsShown(),
            "combat close changed protected raid frames")
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h:flushTimers()
        assert(h:visibleUnits().raid6 and h.gf.unitFrameMap.raid6, "combat close lost raid frames")
    end

    do
        local h = setup("GROUP", forever)
        h.ns.Helpers.ParseNameListString = function() return { Member1 = true, Member2 = true } end
        h.db.hiddenPlayers = "Member1,Member2"
        h.db.party.enabled = false
        h:raid(2)
        installVisibilityManager(h)
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        assert(not h.gf.anchorFrames.raid:IsShown() and not h.env.CompactRaidFrame1:IsVisible(),
            "a wholly filtered raid must not reveal native members")
    end

    for _, groupBy in ipairs({ "GROUP", "NONE" }) do
        -- The native manager hides the outgoing container even in combat.
        -- The incoming native members must stay usable until the secure
        -- headers can be laid out and take over after combat.
        for _, partyOnly in ipairs({ true, false }) do
            local h = setup(groupBy, forever)
            h.db.party.enabled, h.db.raid.enabled = partyOnly, not partyOnly
            h.party = true
            h:raid(partyOnly and 6 or 0)
            installVisibilityManager(h)
            h:event("ADDON_LOADED", "QUI")
            h:flushTimers()
            local incoming = partyOnly and h.env.CompactPartyFrameMember1 or h.env.CompactRaidFrame1
            local outgoing = partyOnly and h.env.CompactRaidFrame1 or h.env.CompactPartyFrameMember1
            assert(outgoing:IsVisible() and not incoming:IsVisible())
            local function guard(frame)
                for _, key in ipairs({ "Show", "Hide", "SetAttribute", "SetParent", "SetPoint", "ClearAllPoints" }) do
                    local original = frame[key]
                    frame[key] = function(self, ...)
                        assert(not h.combat, "protected " .. key .. " during conversion")
                        return original(self, ...)
                    end
                end
            end
            for _, root in pairs(h.gf.anchorFrames) do guard(root) end
            for _, header in pairs(h.gf.headers) do guard(header) end
            for _, header in ipairs(h.gf.raidGroupHeaders) do guard(header) end
            h.combat = true
            h:changeRoster(true, partyOnly and 0 or 6)
            assert(not outgoing:IsVisible(), "native manager left old group visible")
            assert(incoming:IsVisible() and incoming.mouse and incoming.events.UNIT_HEALTH,
                "no usable native frames during conversion to " .. (partyOnly and "party" or "raid"))
            assert(not next(h:visibleUnits()), "duplicate frames during conversion")
            h.combat = false
            h:event("PLAYER_REGEN_ENABLED")
            h:flushTimers()
            local token = partyOnly and "party2" or "raid6"
            assert(h:visibleUnits()[token] and h.gf.unitFrameMap[token], "lost " .. token .. " after combat")
            assert(not incoming:IsVisible(), "native fallback survived handoff")
            h:checkOwnership(partyOnly, not partyOnly)
        end

        for _, showSolo in ipairs({ false, true }) do
            local h = setup(groupBy, forever)
            h.party, h.db.party.layout.showSolo = true, showSolo
            h:event("ADDON_LOADED", "QUI")
            h:flushTimers()
            h.combat = true
            h:changeRoster(true, 6)
            h:checkOwnership(true, true)
            assert(h:visibleUnits().party2 and h.gf.unitFrameMap.party2, "conversion hid the subgroup")
            h.combat = false
            h:event("PLAYER_REGEN_ENABLED")
            h:flushTimers()
            assert(h:visibleUnits().raid6 and not h:visibleUnits().party2 and not h.gf.unitFrameMap.party2)
        end

        local h = setup(groupBy, forever)
        local gf, db = h.gf, h.db
        db.party.layout.showSolo = true
        db.raid.spotlight = { enabled = true, filterMode = "ROLE", filterTank = true }
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        assert(gf:IsEnabled() and h:visibleUnits().player)
        h:checkOwnership(true, true)
        h:changeRoster(true, 0)
        assert(gf.unitFrameMap.party1 and h:visibleUnits().party2)
        local partyHeader, spot = gf.headers.party, gf.spotlightHeader
        db.partySelfFirst = true
        h:change(false, true)
        h:checkOwnership(false, false)
        assert(not gf.anchorFrames.party:IsShown() and not gf.headers.self:IsShown())
        assert(not next(gf.unitFrameMap))
        h:zone(false, 0)
        assert(not h:visibleUnits().player, "solo self escaped disabled party")
        h:changeRoster(false, 6)
        assert(h:visibleUnits().raid6 and gf.unitFrameMap.raid6 and spot:IsVisible())
        h:change(true, false)
        h:checkOwnership(false, false)
        assert(not gf.anchorFrames.raid:IsShown() and not next(gf.unitFrameMap))
        assert(not gf.spotlightHeader and not spot:IsVisible())
        h:zone(false, 7)
        assert(not next(h:visibleUnits()), "party-only showed raid frames after zoning")
        h:zone(false, 0)
        assert(gf.headers.self:IsVisible() and h:visibleUnits().player)
        h:zone(true, 0)
        assert(h:visibleUnits().party1 and gf.headers.self:IsVisible())

        h.combat = true
        h:changeRoster(false, 6)
        assert(not gf.anchorFrames.party:IsVisible() and not next(gf.unitFrameMap))
        h:checkOwnership(true, false)
        h:changeRoster(true, 0)
        h:change(false, true)
        h:change(false, false)
        assert(gf.initialized and gf.headers.party:IsVisible())
        h:checkOwnership(true, false)
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h:flushTimers()
        h:checkOwnership(false, false)
        assert(not gf.initialized and not gf:IsEnabled() and not next(gf.unitFrameMap))
        h.combat = true
        h:change(false, true)
        assert(not gf.initialized)
        h.combat = false
        h:event("PLAYER_REGEN_ENABLED")
        h:flushTimers()
        assert(gf.initialized and gf.spotlightHeader == spot and not spot:IsVisible())
        h:checkOwnership(false, false)
        h:change(true, true)
        assert(gf.headers.party == partyHeader and h:visibleUnits().party1)
        h:change(false, true)
        db.enabled = false
        gf:RefreshSettings()
        h:flushTimers()
        h:checkOwnership(false, false)
        assert(not gf.initialized and not db.party.enabled and db.raid.enabled)
        db.enabled = true
        gf:RefreshSettings()
        h:flushTimers()
        assert(gf.initialized and not db.party.enabled and db.raid.enabled)
        h:checkOwnership(false, false)
    end
    local bosses = setup("GROUP", forever)
    bosses.db.party.enabled, bosses.db.raid.enabled = false, false
    bosses.db.friendlyBosses = { enabled = true }
    local displayed = false
    bosses.ns.QUI_GroupFrameFriendlyBosses = {
        Configure = function()
            assert(bosses.db.enabled == true and bosses.db.friendlyBosses.enabled == true,
                "boss-only setup must preserve the master and friendly boss switches")
            displayed = true
        end,
        Teardown = function() displayed = false end,
    }
    bosses:event("ADDON_LOADED", "QUI")
    bosses:flushTimers()
    assert(bosses.gf.initialized and displayed and bosses:count() == 0)
    bosses:checkOwnership(false, false)
    bosses.db.friendlyBosses.enabled = false
    bosses:change(false, false)
    assert(not displayed and not bosses.gf.initialized)

    local cold = setup("GROUP", forever)
    cold.db.raid.enabled, cold.db.party.enabled = false, false
    cold:event("ADDON_LOADED", "QUI")
    cold:zone(false, 8)
    cold:checkOwnership(false, false)
    assert(not cold.gf.initialized and cold:count() == 0)
    cold:change(false, true)
    assert(cold.gf.initialized and cold:visibleUnits().raid8)
    cold:checkOwnership(false, true)
    cold.combat = true
    cold.gf:Disable()
    cold:checkOwnership(false, true)
    cold.combat = false
    cold:event("PLAYER_REGEN_ENABLED")
    cold:flushTimers()
    assert(not cold.gf.initialized)
    cold:checkOwnership(false, false)

    for _, partyOnly in ipairs({ false, true }) do
        local h = setup("GROUP", forever)
        h.db.party.enabled, h.db.raid.enabled = partyOnly, not partyOnly
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        assert(h:count() == (partyOnly and 6 or 40), "preallocated disabled scope")
        h:checkOwnership(false, false)
        h:change(not partyOnly, partyOnly)
        assert(h:count() == 46)
        h:checkOwnership(false, false)
    end
end

-- Exercise party targets against the real, rebuilt unit map. Unmapped
-- slots must never be watched at the center of the screen.
do
    local h = setup("GROUP", false)
    local env, ns = h.env, h.ns
    local methods = getmetatable(env.UIParent).__index
    local function noop() end
    for _, key in ipairs({ "RegisterForClicks", "SetBackdrop", "SetBackdropColor",
        "SetBackdropBorderColor", "SetMinMaxValues", "SetValue" }) do methods[key] = noop end
    ns.LSM = { Fetch = noop }
    env.RegisterUnitWatch = function(button) button:Show() end
    env.UnregisterUnitWatch = function(button) button:Hide() end
    setfenv(assert(loadfile("QUI_GroupFrames/groupframes/groupframes_party_targets.lua")), env)("QUI", ns)
    local targets = ns.QUI_GroupFramePartyTargets
    h.db.party.targetFrames = { enabled = true }
    h.party = true
    h:event("ADDON_LOADED", "QUI")
    h:flushTimers()
    local first = assert(targets.frames[1])
    local _, relative = first:GetPoint()
    assert(first:IsVisible() and relative == h.gf.unitFrameMap.party1[1])
    assert(not targets.frames[3]._ptWatched and not targets.frames[3]:IsVisible())
    h:changeRoster(false, 6)
    assert(not first._ptWatched and not targets.targetWatch and not targets.ticker)
    h:changeRoster(true, 0)
    assert(first:IsVisible() and first._ptWatched)
    h:change(false, true)
    assert(not first:IsVisible() and not first._ptWatched and not targets.targetWatch)
end

-- A roster rebind must skip a disabled header, including the self header
-- and all grouped and Spotlight children. Unit-frame bindings are independent.
do
    local source = read("QUI_GroupFrames/groupframes/groupframes_clickcast.lua")
    local body = assert(source:match("(function QUI_GFCC:RegisterAllFrames%(%)%s.-\nend)"))
    local h = setup("GROUP", false)
    local gf = h.gf
    h.db.raid.spotlight = { enabled = true }
    h:event("ADDON_LOADED", "QUI")
    h:flushTimers()
    local calls, env = {}, { ns = h.ns, QUI_GFCC = {}, isEnabled = true, ipairs = ipairs, pairs = pairs,
        ReassertAllFrameClickRouting = function() end }
    env.RegisterHeaderChildren = function(header) if header then calls[header] = true end end
    setfenv(assert(loadstring(body)), env)()
    local spotlight = gf.spotlightHeader
    h.db.raid.enabled = false
    env.QUI_GFCC:RegisterAllFrames()
    assert(calls[gf.headers.party] and calls[gf.headers.self] and not calls[spotlight] and not calls[gf.raidGroupHeaders[1]])
    calls = {}
    h.db.party.enabled, h.db.raid.enabled = false, true
    env.QUI_GFCC:RegisterAllFrames()
    assert(not calls[gf.headers.party] and not calls[gf.headers.self] and calls[spotlight] and calls[gf.raidGroupHeaders[1]])

    local partyChild = assert(gf.headers.party:GetAttribute("child1"))
    local raidChild = assert(gf.raidGroupHeaders[1]:GetAttribute("child1"))
    local registered = { [partyChild] = true, [raidChild] = true }
    h.env.ClickCastFrames = { [partyChild] = true, [raidChild] = true }
    h.ns.QUI_GroupFrameClickCast = {
        IsEnabled = function() return true end,
        UnregisterFrame = function(_, child) registered[child] = nil end,
    }
    h:change(false, true)
    assert(not registered[partyChild] and not h.env.ClickCastFrames[partyChild])
    assert(registered[raidChild] and h.env.ClickCastFrames[raidChild])
end

-- Start both runtimes with Raid disabled, before the options harness
-- installs its own globals. Drive them through the real form and history.
local clients = {}
for _, forever in ipairs({ false, true }) do
    local h = setup("GROUP", forever)
    h.party, h.db.raid.enabled = true, false
    h.db.raid.spotlight = { enabled = true, filterMode = "ROLE", filterTank = true }
    h:event("ADDON_LOADED", "QUI")
    h.layout = loadLayout(h)
    clients[#clients + 1] = h
end

local profile = dofile("tools/_addon_env.lua").LoadHarness({ QUI_DB = {
    profileKeys = { ["TestChar - TestRealm"] = "Target" },
    profiles = {
        Target = { quiGroupFrames = { enabled = true } },
        Source = { quiGroupFrames = { enabled = false, party = { enabled = false }, raid = { enabled = false } } },
    },
} }, { noSeed = true })
local function settings() return profile.db.profile.quiGroupFrames end
assert(settings().party.enabled and settings().raid.enabled)
assert(profile.QUICore:CopyProfileSelection("Source", { "groupFramesParty" }))
assert(settings().enabled and not settings().party.enabled and settings().raid.enabled)
settings().party.enabled = true
assert(profile.QUICore:CopyProfileSelection("Source", { "groupFramesRaid" }))
assert(settings().enabled and settings().party.enabled and not settings().raid.enabled)
-- Reuse the real settings page harness up to its first form action.
local options = read("tests/unit/groupframes_settings_undo_test.lua")
local setupPage = assert(options:match('^(.-)\nstate%(false, false%)'))
assert(loadstring(setupPage .. "\n" .. [[
local synced = {}
_G.QUI_LayoutModeSyncHandle = function(key) synced[key] = true end
root.party.enabled, root.raid.enabled = true, true
surface.SetContextMode("party")
widget(root.raid, "enabled"):SetValue(false)
assert(root.party.enabled and not root.raid.enabled)
state(true, false)
synced = {}
click(undo)
assert(root.party.enabled and root.raid.enabled)
assert(synced.partyFrames and synced.raidFrames and synced.spotlightFrames)
click(redo)
assert(not root.raid.enabled)
surface.SetContextMode("raid")
widget(root.party, "enabled"):SetValue(false)
assert(not root.party.enabled and not root.raid.enabled)
click(undo)
assert(root.party.enabled and not root.raid.enabled)
click(redo)
assert(not root.party.enabled and not root.raid.enabled)
local before = refreshes
widget(root.friendlyBosses, "enabled"):SetValue(true)
assert(root.friendlyBosses.enabled and refreshes > before, "boss-only enable must initialize the module")
before = refreshes
widget(root.friendlyBosses, "enabled"):SetValue(false)
assert(not root.friendlyBosses.enabled and refreshes > before, "last scope must shut down")

for _, h in ipairs(...) do
    ns.QUI_LayoutMode = h.ns.QUI_LayoutMode
    db.profile.layoutMode = { hiddenHandles = { spotlightFrames = true } }
    root.party.enabled, root.raid.enabled = true, false
    _G.QUI_RefreshGroupFrames = function()
        h.db.party.enabled, h.db.raid.enabled = root.party.enabled, root.raid.enabled
        h.env.QUI_RefreshGroupFrames()
    end
    surface.SetContextMode("party")
    widget(root.raid, "enabled"):SetValue(true)
    h:flushTimers()
    assert(h.gf.testMode and h.layout.raidFrames.getFrame():IsVisible(), "missing new Raid handle")
    assert(not h.gf.spotlightContainer:IsVisible(), "activated explicitly hidden Spotlight")
    db.profile.layoutMode.hiddenHandles.spotlightFrames = nil
    h.layout.spotlightFrames.onOpen()
    widget(root.raid, "enabled"):SetValue(false)
    h:flushTimers()
    assert(not h.gf.testMode and not h.gf.spotlightContainer)
    -- An earlier Layout Mode session can leave hidden, reusable handles
    -- without a saved preference to keep those handles hidden.
    h.layout.raidFrames.onClose()
    h.layout.spotlightFrames.onClose()
    click(undo)
    h:flushTimers()
    assert(h.gf.testMode and h.layout.raidFrames.getFrame():IsVisible(), "undo lost Raid")
    assert(h.gf.spotlightContainer._previewFrames[1]:IsVisible(), "undo lost Spotlight")
    click(redo)
    h:flushTimers()
    assert(not h.gf.testMode and not h.gf.spotlightContainer, "redo left stale previews")
end
]]))(clients)
print("PASS groupframes_scope_switches_test")
