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

local function setup(groupBy, forever)
    local h, ns = harness(groupBy, forever)
    local env = h.env
    env.IsInGroup = function() return h.party or env.IsInRaid() end
    env.GetNumSubgroupMembers = function() return h.party and 2 or 0 end
    local exists, name = env.UnitExists, env.UnitName
    env.UnitExists = function(unit) return (h.party and unit:match("^party%d$")) or exists(unit) end
    env.UnitName = function(unit)
        if h.party and unit:match("^party%d$") then return unit end
        return name(unit)
    end
    env.RegisterStateDriver = function(frame, key, value)
        assert(not h.combat and key == "visibility")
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
    ns.SafeCallMethod, ns.SafeCallMethodIfPresent = call, call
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
            assert(root.visibility:match("^%[group:raid%] hide"))
            root:SetShown(raidSize == 0 and (partyActive or not root.visibility:find("group:party")))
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
    h.ns = ns
    return h
end

for _, forever in ipairs({ false, true }) do
    for _, groupBy in ipairs({ "GROUP", "NONE" }) do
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
        h:checkOwnership(false, true)
        assert(not gf.anchorFrames.party:IsShown() and not gf.headers.self:IsShown())
        assert(not next(gf.unitFrameMap))
        h:zone(false, 0)
        assert(not h:visibleUnits().player, "solo self escaped disabled party")
        h:changeRoster(false, 6)
        assert(h:visibleUnits().raid6 and gf.unitFrameMap.raid6 and spot:IsVisible())
        h:change(true, false)
        h:checkOwnership(true, false)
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
        h:checkOwnership(false, true)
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
        h:checkOwnership(false, true)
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
        h:checkOwnership(partyOnly, not partyOnly)
        h:change(not partyOnly, partyOnly)
        assert(h:count() == 46)
        h:checkOwnership(not partyOnly, partyOnly)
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
print("PASS groupframes_scope_switches_test")
