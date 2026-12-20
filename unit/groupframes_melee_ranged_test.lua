-- Run from the QUI root. Check the actual secure header bindings on both clients.
local harness = dofile("tools/_addon_env.lua")
local ns = harness.LoadCore()
assert(loadfile("core/group_frame_order.lua"))("QUI", ns)
assert(loadfile("core/group_frame_chrome.lua"))("QUI", ns)
assert(loadfile("QUI_GroupFrames/groupframes/settings/group_frames_preview_driver.lua"))("QUI", ns)
local Order = ns.QUI_GroupFrameOrder
local secret = harness.MakeSecret()
local function read(path)
    local file = assert(io.open(path, "rb"))
    local result = file:read("*a")
    file:close()
    return result
end

for class, specs in pairs({
    HUNTER = { 255, 254 }, SHAMAN = { 263, 262 }, DRUID = { 103, 102 }, DEMONHUNTER = { 577, 1480 },
}) do
    assert(Order.DamageType(class, specs[1]) == "MELEE" and Order.DamageType(class, specs[2]) == "RANGED")
    assert(not Order.DamageType(class) and not Order.DamageType(class, 0) and not Order.DamageType(class, 99999))
end
assert(Order.DamageType("HUNTER", 253) == "RANGED" and not Order.DamageType("HUNTER", 103))
assert(not Order.DamageType("UNKNOWN", 255) and not Order.DamageType("DRUID", 105))
assert(not Order.Resolve({ sortByRole = true, splitDPS = "true" }, false).damage)
assert(not Order.Resolve({ sortByRole = false, splitDPS = true }, false).damage)
assert(not Order.Resolve({ sortByRole = true, hideDPS = true, splitDPS = true }, false).damage)
assert(Order.Resolve({ groupBy = "ROLE", splitDPS = true }, true).secondary)
local previewLayout = { sortByRole = true, splitDPS = true, roleOrder = "DAMAGER" }
local preview = ns.QUI_GroupFramesPreview._PrepareRoster("party", 5, previewLayout, {})
assert(preview[1].class == "DRUID" and preview[2].class == "PRIEST" and preview[3].class == "SHAMAN")
previewLayout.rangedFirst = true
preview = ns.QUI_GroupFramesPreview._PrepareRoster("party", 5, previewLayout, { partySelfFirst = true })
assert(preview[1].isSelf and preview[2].class == "PRIEST" and preview[4].class == "DRUID")
preview = ns.QUI_GroupFramesPreview._PrepareRoster("raid", 10, previewLayout, {})
assert(preview[6].group == 2 and preview[6].class == "HUNTER" and preview[8].class == "ROGUE")

local function run(client, forever, priorInspect)
    local roster = {
        { "Hero", "HUNTER", "DAMAGER", 1, 255 },
        { "Zed-West", "HUNTER", "DAMAGER", 1, 253 },
        { "Arc", "MAGE", "DAMAGER", 1 },
        { "Blade", "ROGUE", "DAMAGER", 1 },
        { "Guard", "DRUID", "TANK", 1 },
        { "Zed-East", "HUNTER", "DAMAGER", 2, 255 },
        { "Leaf", "DRUID", "HEALER", 2 },
        { "Flame", "WARLOCK", "DAMAGER", 2 },
        { "Wild", "SHAMAN", "DAMAGER", 2, 263 },
    }
    local raid, combat, callbacks, reads, requests = false, false, {}, 0, 0
    local inspectFrame, hiddenUI, itemLevel, unreadable
    local headerWrites = 0
    local now = 100
    local function noop() end
    local function member(unit)
        if unit == "player" then return roster[1] end
        local party = unit:match("^party(%d+)$")
        if party and not raid and tonumber(party) <= 4 then return roster[tonumber(party) + 1] end
        if raid then return roster[tonumber(unit:match("^raid(%d+)$"))] end
    end
    local remoteReads = 0
    local function getSpec(unit)
        reads = reads + 1
        if unit ~= "player" then remoteReads = remoteReads + 1 end
        assert(not combat)
        return member(unit)[5]
    end
    local function flush()
        local pending = callbacks
        callbacks = {}
        for _, fn in ipairs(pending) do fn() end
    end
    local env = setmetatable({
        IsInRaid = function() return raid end,
        IsInGroup = function() return true end,
        GetNumSubgroupMembers = function() return 4 end,
        GetNumGroupMembers = function() return raid and #roster or 5 end,
        UnitExists = function(u) return u == "arena1" or member(u) ~= nil end,
        UnitGUID = function(u)
            assert(not issecretvalue(u))
            if u == "arena1" then return secret end
            return member(u) and (member(u).guid or member(u)[1])
        end,
        UnitClass = function(u) return nil, member(u)[2] end,
        UnitName = function(u)
            if u == unreadable then return secret end
            return member(u)[1]:match("^([^%-]+)%-?(.*)$")
        end,
        UnitIsUnit = function(a,b) return member(a) == member(b) end,
        UnitGroupRolesAssigned = function(u) return member(u)[3] end,
        GetPartyAssignment = function() return false end,
        IsPlayerSpell = function() return false end,
        GetRaidRosterInfo = function(i)
            local m = roster[i]
            return m[1], 0, m[4], 80, m[2], m[2], "", true, false, nil, false, m[3]
        end,
        GetTime = function() return now end,
        InCombatLockdown = function() return combat end,
        RegisterStateDriver = function() assert(not combat, "protected registration in combat") end,
        UnregisterStateDriver = function() assert(not combat, "protected unregistration in combat") end,
        NotifyInspect = function() requests = requests + 1 end,
        CanInspect = function() return true end,
        UnitIsPlayer = function(u) return member(u) ~= nil end,
        C_PaperDollInfo = { GetInspectItemLevel = function() return itemLevel end },
        GetSpecializationInfoByID = function(id)
            assert(not issecretvalue(id) and id > 0)
            return id, "Test spec"
        end,
        RegisterUnitWatch = function() assert(not combat) end,
        UnregisterUnitWatch = function() assert(not combat) end,
        C_SpecializationInfo = { GetInspectSpecialization = getSpec },
        C_Timer = {
            After = function(_, fn) callbacks[#callbacks + 1] = fn end,
            NewTimer = function() return { Cancel = noop } end,
        },
        table = setmetatable({ wipe = wipe }, { __index = table }),
        string = setmetatable({ trim = function(s) return s:match("^%s*(.-)%s*$") end }, { __index = string }),
        strsplit = function(_, s)
            local result = {}
            for part in s:gmatch("[^,]+") do result[#result + 1] = part end
            return unpack(result)
        end,
    }, { __index = _G })
    env._G = env
    for i, key in ipairs({ "HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HAND", "WAIST",
        "LEGS", "FEET", "FINGER1", "FINGER2", "TRINKET1", "TRINKET2", "MAINHAND", "OFFHAND" }) do
        env["INVSLOT_" .. key] = i
    end
    local Frame = { SetPoint = noop, ClearAllPoints = noop, SetSize = noop, SetWidth = noop, SetHeight = noop,
        EnableMouse = noop, SetAlpha = noop, SetParent = noop }
    function Frame:GetNumPoints() return 1 end
    function Frame:GetParent() return self.parent end
    function Frame:GetWidth() return 120 end
    function Frame:GetHeight() return 30 end
    function Frame:RegisterEvent(event)
        self.events[event] = true
        if event == "INSPECT_READY" then inspectFrame = self end
    end
    function Frame:UnregisterEvent(event) self.events[event] = nil end
    function Frame:UnregisterAllEvents() wipe(self.events) end
    function Frame:SetScript(key, fn) self[key] = fn end
    Frame.HookScript = Frame.SetScript
    function Frame:IsVisible() return self.active and not hiddenUI and (not self.parent or self.parent:IsVisible()) end
    function Frame:IsShown() return self.active end
    function Frame:Reveal()
        if not self:IsVisible() then return end
        if self.header then env.SecureGroupHeader_Update(self) end
        if self.OnShow then self:OnShow() end
    end
    function Frame:Show()
        if self.active then return end
        self.active = true
        self:Reveal()
    end
    function Frame:Hide() self.active = false end
    function Frame:GetAttribute(key) return self.attrs[key] end
    function Frame:SetAttributeNoHandler(key, val)
        assert(not combat, "protected write in combat")
        headerWrites = headerWrites + 1
        self.attrs[key] = val
    end
    function Frame:SetAttribute(key, val)
        if self.header then
            self:SetAttributeNoHandler(key, val)
            env.SecureGroupHeader_OnAttributeChanged(self, key, val)
        else
            self.attrs[key] = val
            if self.OnAttributeChanged then self:OnAttributeChanged(key, val) end
        end
    end
    function env.CreateFrame() return setmetatable({ attrs = {}, events = {} }, { __index = Frame }) end
    local function header()
        local h = env.CreateFrame()
        h.header = true
        for i = 1, 40 do
            local child = env.CreateFrame()
            child.parent = h
            h.attrs["child" .. i] = child
        end
        return h
    end
    setfenv(assert(loadfile(client .. "framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureGroupHeaders.lua")), env)()
    setfenv(assert(loadfile("modules/qol/tooltip_inspect.lua")), env)("QUI", ns)
    setfenv(assert(loadfile("QUI_GroupFrames/groupframes/groupframes_party_targets.lua")), env)("QUI", ns)
    local layout = { sortByRole = true, sortMethod = "INDEX" }
    local db = { enabled = true, party = { layout = layout }, raid = { layout = {} } }
    ns.Addon.db = { profile = { quiGroupFrames = db } }
    ns.Client = { isForever = forever }
    ns.Helpers.GetCurrentSpecID = function() return getSpec("player") end
    ns.QUI_GroupFrameIconLayout = {}
    ns.QUI_GroupFrameChrome.Apply = noop
    ns.QUI_GroupFrameAuras = {
        RefreshFrame = function(_, frame)
            frame.auraUnit = ns.QUI_GroupFrames.GetFrameUnit(frame)
            frame.renders = (frame.renders or 0) + 1
        end,
    }
    local source = read("QUI_GroupFrames/groupframes/groupframes.lua")
    local render, event, state, pending = setfenv(assert(loadstring(source .. [[
UpdateFrame = function() end -- stub artwork, keep real unit hooks and aura refresh
return UpdateHeaderVisibility, OnEvent, _state, _pending
]])), env)("QUI_GroupFrames", ns)
    local gf = ns.QUI_GroupFrames
    state.cachedModuleEnabled, gf.initialized = true, true
    local party, single, groups = header(), header(), gf.raidGroupHeaders
    gf.headers.party, gf.headers.raid = party, single
    for i = 1, 14 do groups[i] = header() end
    local function decorate(h)
        for i = 1, 40 do gf.DecorateGroupFrame(h.attrs["child" .. i]) end
    end
    decorate(party)
    decorate(single)
    for _, h in ipairs(groups) do decorate(h) end
    local function expectAuras(h)
        for i = 1, 40 do
            local f = h.attrs["child" .. i]
            local unit = f:GetAttribute("unit")
            if not unit then break end
            assert(f.auraUnit == unit and not f._quiRosterAuraDirty, "stale aura state for " .. unit)
        end
    end
    local targets = ns.QUI_GroupFramePartyTargets
    db.party.targetFrames = { enabled = true }
    targets.targetWatch = true
    for i = 1, 4 do
        local f = env.CreateFrame()
        f.attrs.unit = "party" .. i .. "target"
        function f:ClearAllPoints() assert(not combat); self.relative = nil end
        function f:SetPoint(_, relative) assert(not combat); self.relative = relative end
        targets.frames[i] = f
    end
    local function expectAnchors()
        local checked = 0
        for i = 1, 5 do
            local child = party.attrs["child" .. i]
            local unit = child:GetAttribute("unit")
            if unit and unit ~= "player" then
                local f = targets.frames[tonumber(unit:match("^party(%d)$"))]
                assert(f.relative == child and unit .. "target" == f:GetAttribute("unit"),
                    "wrong target anchor for " .. unit)
                checked = checked + 1
            end
        end
        assert(checked > 0, "missing party bindings")
    end
    local function changeSpec(unit)
        if inspectFrame.events.PLAYER_SPECIALIZATION_CHANGED then
            inspectFrame:OnEvent("PLAYER_SPECIALIZATION_CHANGED", unit)
        end
        event(nil, "PLAYER_SPECIALIZATION_CHANGED", unit)
    end
    local function inspect(i)
        local failure
        ns.SafeCallSetObserver(function(_, err) failure = err or "inspection callback failed" end)
        inspectFrame:OnEvent("INSPECT_READY", roster[i][1])
        ns.SafeCallSetObserver(nil)
        assert(not failure, failure)
    end
    local function renderFromCache()
        local before = remoteReads
        render(true)
        assert(remoteReads == before, "sorting read live inspection data on a cache hit")
    end
    local function expect(h, wanted)
        local names = {}
        for i = 1, 40 do
            local unit = h.attrs["child" .. i].attrs.unit
            if unit then names[#names + 1] = member(unit)[1] end
        end
        local actual = table.concat(names, ",")
        assert(actual == wanted, "expected " .. wanted .. ", got " .. actual)
    end
    if priorInspect then
        -- Tooltip data may predate the sort setting. Use the actual 600s
        -- cache and hover queue, including the namespaced-only client API.
        local tooltip = ns.TooltipInspect
        itemLevel = 640
        render(true)
        if forever then
            -- A class or talent-group value is not proof of a damage type.
            -- Exercise unmapped IDs for both the player and an inspected unit.
            local unknown = 99999
            roster[1][5], roster[2][5] = unknown, unknown
            inspect(2)
            layout.splitDPS = true
            render(true)
            expect(party, "Guard,Blade,Arc,Hero,Zed-West")
            assert(requests == 0)
            local sample = ns.QUI_GroupFramesPreview._PrepareRoster("party", 5, previewLayout, {})
            assert(sample[1].class == "PRIEST" and not sample[2].damageType and not sample[3].damageType,
                "Forever preview must not invent specs for mixed classes")
            layout.splitDPS = false
            render(true)
            changeSpec("party1")
            roster[1][5], roster[2][5] = 255, 253
        end
        inspect(2)
        assert(not tooltip:QueueInspect("party1") and #callbacks == 0)
        layout.splitDPS = true
        render(true)
        expect(party, "Guard,Hero,Blade,Zed-West,Arc")
        targets:Reanchor(gf)
        assert(tooltip:GetCachedPlayerData("party1").specID == 253)
        for _, unavailable in ipairs({ 0, secret }) do
            roster[2][5] = unavailable
            inspect(2)
            assert(tooltip:GetCachedPlayerData("party1").specID == 253)
        end
        changeSpec("arena1")
        changeSpec("mouseover")
        changeSpec(secret)
        assert(#callbacks == 0 and not tooltip:QueueInspect("party1"))
        itemLevel = nil
        roster[2][5] = 255
        inspect(2)
        flush()
        expect(party, "Guard,Hero,Zed-West,Blade,Arc")
        local cached = tooltip:GetCachedPlayerData("party1")
        assert(cached.specID == 255 and cached.itemLevel == 640)
        itemLevel = 640
        roster[2][5] = 253
        event(nil, "PLAYER_ENTERING_WORLD")
        inspect(2)
        flush()
        flush()
        expect(party, "Guard,Hero,Blade,Zed-West,Arc")
        assert(not tooltip:QueueInspect("party1"))
        changeSpec("party1")
        flush()
        expect(party, "Guard,Hero,Blade,Arc,Zed-West")
        expectAnchors()
        assert(requests == 0 and not tooltip:GetCachedPlayerData("party1"))
        roster[2][5] = 255
        combat = true
        local before = reads
        inspect(2)
        assert(reads == before and not tooltip:GetCachedPlayerData("party1"))
        combat = false
        assert(tooltip:QueueInspect("party1"), "a real hover should be eligible immediately")
        flush()
        assert(requests == 1)
        inspect(2)
        flush()
        expect(party, "Guard,Hero,Zed-West,Blade,Arc")
        expectAnchors()
        assert(not tooltip:QueueInspect("party1"))

        layout.splitDPS = false
        render(true)
        changeSpec("party1")
        assert(not tooltip:GetCachedPlayerData("party1") and #callbacks == 0)
        layout.splitDPS = true
        render(true)
        expect(party, "Guard,Hero,Blade,Arc,Zed-West")
        layout.splitDPS = false
        render(true)
        roster[2][5] = 253
        inspect(2)
        assert(#callbacks == 0, "disabled split must not schedule an inspection-driven sort")
        layout.splitDPS = true
        render(true)
        expect(party, "Guard,Hero,Blade,Zed-West,Arc")
        layout.splitDPS = false
        render(true)
        now = now + 601
        layout.splitDPS = true
        render(true)
        expect(party, "Guard,Hero,Blade,Arc,Zed-West")
        assert(not tooltip:GetCachedPlayerData("party1"))
        assert(requests == 1)
        -- Two partial responses can arrive in either order. The first must
        -- not suppress hovers or make a gearless tooltip record visible.
        itemLevel = nil
        roster[2][5] = 253
        inspect(2)
        flush()
        assert(not tooltip:GetCachedPlayerData("party1"))
        layout.splitDPS = false
        render(true)
        layout.splitDPS = true
        renderFromCache()
        expect(party, "Guard,Hero,Blade,Zed-West,Arc")
        assert(requests == 1 and #callbacks == 0 and not tooltip:GetCachedPlayerData("party1"))
        itemLevel = 640
        roster[2][5] = 0
        inspect(2)
        flush()
        expect(party, "Guard,Hero,Blade,Zed-West,Arc")
        layout.splitDPS = false
        render(true)
        layout.splitDPS = true
        render(true)
        expect(party, "Guard,Hero,Blade,Zed-West,Arc")
        assert(tooltip:GetCachedPlayerData("party1").specID == 253)
        changeSpec("party1")
        flush()
        assert(not tooltip:GetCachedPlayerData("party1"))
        -- Keep the readable spec while restricted gear blocks tooltip requests.
        itemLevel, roster[2][5] = secret, 255
        inspect(2)
        flush()
        layout.splitDPS = false
        render(true)
        roster[2][5] = 0
        layout.splitDPS = true
        renderFromCache()
        expect(party, "Guard,Hero,Zed-West,Blade,Arc")
        assert(not tooltip:GetCachedPlayerData("party1") and not tooltip:QueueInspect("party1"))
        assert(#callbacks == 0 and requests == 1)
        layout.splitDPS = false
        render(true)
        now = now + 601
        layout.splitDPS = true
        render(true)
        expect(party, "Guard,Hero,Blade,Arc,Zed-West")

        itemLevel, roster[2][5] = nil, 253
        db.hiddenPlayers = "Arc"
        render(true)
        inspect(2)
        assert(#callbacks == 1)
        db.party.enabled = false
        local writes = headerWrites
        before = reads
        flush()
        changeSpec("party1")
        inspect(2)
        assert(reads == before and headerWrites == writes and #callbacks == 0,
            "inactive party must not inspect or reconfigure a hidden-player list")
        db.party.enabled = true
        render(true)
        changeSpec("party1")
        assert(#callbacks == 1)
        event(nil, "PLAYER_ENTERING_WORLD")
        gf:Disable()
        assert(not gf.initialized and db.enabled)
        db.hiddenPlayers = "Blade"
        writes = headerWrites
        before = reads
        flush()
        assert(reads == before and headerWrites == writes and not pending.visibilityUpdate, "queued callback ran after Disable")
        return
    end
    render(true)
    inspect(2)
    assert(reads == 0 and not layout.splitDPS and #callbacks == 0)
    expect(party, "Guard,Hero,Zed-West,Arc,Blade")
    layout.splitDPS = true
    render(true)
    targets:Reanchor(gf)
    expectAnchors()
    expect(party, "Guard,Hero,Blade,Arc,Zed-West")
    gf:RefreshAllFrames("roster")
    local guard = party.attrs.child1
    local guardRenders = guard.renders
    env.C_SpecializationInfo.GetInspectSpecialization = nil
    inspect(2)
    assert(#callbacks == 0, "missing specialization data must keep the fallback order")
    if forever then
        env.GetInspectSpecialization = getSpec
    else
        env.C_SpecializationInfo.GetInspectSpecialization = getSpec
    end
    inspect(2)
    flush()
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    expectAnchors()
    expectAuras(party)
    assert(guard.renders == guardRenders, "unchanged bindings should not rescan auras")
    inspect(2)
    assert(#callbacks == 0, "unchanged inspections must not trigger sorting")
    assert(not party.attrs.nameList and party.attrs.groupBy == "ASSIGNEDROLE")
    for _, unavailable in ipairs({ secret, 0 }) do
        roster[2][5] = unavailable
        inspect(2)
        assert(#callbacks == 0, "an unreadable inspect cannot supersede a confirmed spec")
    end
    roster[2][5] = 253
    local original = roster[2]
    roster[2] = { "Other", "HUNTER", "DAMAGER", 1, 255 }
    render(true)
    expect(party, "Guard,Hero,Blade,Arc,Other")
    -- The returning GUID still has a valid spec, even without gear.
    roster[2] = original
    renderFromCache()
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    assert(requests == 0 and #callbacks == 0)
    for _, unit in ipairs({ "arena1", "mouseover", secret }) do
        changeSpec(unit)
        assert(#callbacks == 0, "unrelated or unreadable token must not invalidate the roster")
    end
    unreadable = "party4"
    render(true)
    unreadable = nil
    render(true)
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    -- None of these transitions is a departure or a new specialization.
    -- No item level was available to seed the tooltip's player record.
    hiddenUI = true
    render(true)
    hiddenUI = false
    party:Reveal()
    expect(party, "Guard,Hero,Zed-West,Arc,Blade")
    flush()
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    expectAnchors()
    for _, role in ipairs({ "NONE", "DAMAGER" }) do
        roster[2][3] = role
        env.SecureGroupHeader_OnEvent(party, "GROUP_ROSTER_UPDATE")
        render(true)
    end
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    event(nil, "PLAYER_ENTERING_WORLD")
    flush()
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    flush()
    expectAnchors()
    -- If combat starts before the deferred pass, both the protected
    -- permutation and the companion anchors must wait until combat ends.
    changeSpec("party1")
    combat = true
    flush()
    assert(pending.visibilityUpdate)
    expect(party, "Guard,Hero,Blade,Zed-West,Arc")
    expectAnchors()
    combat = false
    event(nil, "PLAYER_REGEN_ENABLED")
    flush()
    expect(party, "Guard,Hero,Blade,Arc,Zed-West")
    expectAnchors()
    inspect(2)
    flush()
    expectAnchors()
    layout.rangedFirst = true
    render(true)
    expect(party, "Guard,Zed-West,Arc,Hero,Blade")
    roster[1][5] = 254
    changeSpec("player")
    flush()
    expect(party, "Guard,Hero,Zed-West,Arc,Blade")
    changeSpec("party1")
    flush()
    expect(party, "Guard,Hero,Arc,Blade,Zed-West")
    expectAnchors()
    roster[2][5] = secret
    inspect(2)
    inspectFrame:OnEvent("INSPECT_READY", secret)
    assert(#callbacks == 0)
    roster[2][5] = 255
    db.hiddenPlayers, db.partySelfFirst = "Arc", true
    render(true)
    targets:Reanchor(gf)
    expect(party, "Guard,Blade,Zed-West")
    inspect(2)
    hiddenUI = true
    flush()
    hiddenUI = false
    party:Reveal()
    flush()
    expect(party, "Guard,Zed-West,Blade")
    expectAnchors()
    expectAuras(party)
    db.hiddenPlayers, db.partySelfFirst = nil, false
    wipe(gf.unitFrameMap)
    raid = true
    layout = { groupBy = "GROUP", sortByRole = true, splitDPS = true, roleOrder = "DAMAGER,TANK,HEALER" }
    db.raid.layout = layout
    render(true)
    expect(groups[1], "Zed-West,Blade,Hero,Arc,Guard")
    expect(groups[2], "Flame,Zed-East,Wild,Leaf")
    gf:RefreshAllFrames("roster")
    inspect(6)
    inspect(9)
    assert(#callbacks == 1, "inspection burst must coalesce")
    flush()
    expect(groups[2], "Zed-East,Wild,Flame,Leaf")
    expectAuras(groups[2])
    assert(groups[2].attrs.groupFilter == "2" and not groups[2].attrs.nameList)
    for _, role in ipairs({ "NONE", "DAMAGER" }) do
        roster[9][3] = role
        env.SecureGroupHeader_OnEvent(groups[2], "GROUP_ROSTER_UPDATE")
        render(true)
    end
    expect(groups[2], "Zed-East,Wild,Flame,Leaf")
    layout.groupBy, layout.sortByClass, layout.classOrder = "NONE", true, "MAGE,HUNTER,SHAMAN,ROGUE"
    layout.sortMethod = "NAME"
    render(true)
    expect(single, "Zed-East,Zed-West,Wild,Blade,Arc,Hero,Flame,Guard,Leaf")
    layout.groupBy, layout.rangedFirst = "CLASS", true
    render(true)
    expect(single, "Arc,Hero,Zed-East,Zed-West,Wild,Blade,Guard,Leaf,Flame")
    layout.rangedFirst = false
    render(true)
    expect(single, "Arc,Zed-East,Zed-West,Hero,Wild,Blade,Guard,Leaf,Flame")
    layout.splitDPS = false
    render(true)
    expect(single, "Arc,Hero,Zed-East,Zed-West,Wild,Blade,Guard,Leaf,Flame")
    layout.splitDPS, layout.rangedFirst = true, true
    layout.groupBy, db.raidSelfFirst, db.hiddenPlayers = "ROLE", true, "Arc"
    render(true)
    inspect(2)
    inspect(6)
    inspect(9)
    hiddenUI = true
    flush()
    hiddenUI = false
    for _, group in ipairs(groups) do group:Reveal() end
    flush()
    expect(groups[1], "Hero,Flame,Zed-East,Zed-West,Wild,Blade")
    expectAuras(groups[1])
    local root = assert(gf.anchorFrames.raid)
    function root:SetSize(width, height)
        self.width, self.height = width, height
    end
    gf:UpdateAnchorFrames()
    local previousWidth = assert(root.width)
    -- Resolving a hidden name can remove the last member of a section
    -- between the native show and the deferred include-list refresh.
    hiddenUI = true
    db.hiddenPlayers = "Arc,Leaf"
    hiddenUI = false
    for _, group in ipairs(groups) do group:Reveal() end
    flush()
    local visible, seen = 0, {}
    for _, group in ipairs(groups) do
        if group:IsVisible() then
            visible = visible + 1
            for i = 1, 40 do
                local unit = group.attrs["child" .. i].attrs.unit
                if unit then
                    assert(not seen[unit], "duplicate group member after reveal: " .. unit)
                    seen[unit] = true
                end
            end
        end
    end
    assert(visible == 2 and not seen.raid7, "obsolete section was still visible")
    local refreshedWidth = root.width
    gf:UpdateAnchorFrames()
    assert(root.width < previousWidth and refreshedWidth == root.width,
        "deferred raid reorder left the anchor at its previous width")
    db.hiddenPlayers = "Arc"
    render(true)
    flush()
    db.raid.enabled = false
    local inactiveReads, inactiveWrites = reads, headerWrites
    changeSpec("raid2")
    inspect(2)
    assert(reads == inactiveReads and headerWrites == inactiveWrites and #callbacks == 0,
        "inactive raid must ignore passive changes")
    db.raid.enabled = true
    changeSpec("raid2")
    flush()
    expect(groups[1], "Hero,Flame,Zed-East,Wild,Blade,Zed-West")
    roster[2], roster[6] = roster[6], roster[2]
    db.raidSelfFirst, db.hiddenPlayers = false, nil
    render(true)
    expect(single, "Arc,Hero,Flame,Zed-East,Wild,Blade,Zed-West,Guard,Leaf")
    roster[2].guid = secret
    render(true)
    expect(single, "Arc,Hero,Flame,Wild,Blade,Zed-East,Zed-West,Guard,Leaf")
    roster[2].guid = nil
    renderFromCache()
    expect(single, "Arc,Hero,Flame,Zed-East,Wild,Blade,Zed-West,Guard,Leaf")
    changeSpec("raid2")
    flush()
    expect(single, "Arc,Hero,Flame,Wild,Blade,Zed-East,Zed-West,Guard,Leaf")
    inspect(2)
    local before = reads
    combat = true
    assert(not pending.visibilityUpdate)
    flush()
    assert(pending.visibilityUpdate, "combat must defer a queued reorder")
    inspect(6)
    changeSpec("raid2")
    roster[10] = { "New", "MONK", "DAMAGER", 2 }
    env.SecureGroupHeader_OnEvent(single, "GROUP_ROSTER_UPDATE")
    state.ApplyMemberOrder()
    assert(reads == before and pending.visibilityUpdate and not single.attrs.nameList)
    expect(single, "Arc,Blade,Flame,Hero,New,Wild,Zed-East,Zed-West,Guard,Leaf")
    combat = false
    event(nil, "PLAYER_REGEN_ENABLED")
    expect(single, "Arc,Hero,Flame,Wild,Blade,New,Zed-East,Zed-West,Guard,Leaf")
    assert(not pending.visibilityUpdate and requests == 0)
end

run("tests/", false)
run("tests/clients/forever/", true)
run("tests/", false, true)
run("tests/clients/forever/", true, true)
print("PASS groupframes_melee_ranged_test")
