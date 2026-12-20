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

local function run(client, forever)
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
    local inspectFrame
    local function noop() end
    local function member(unit)
        if unit == "player" then return roster[1] end
        local party = unit:match("^party(%d+)$")
        if party and not raid and tonumber(party) <= 4 then return roster[tonumber(party) + 1] end
        if raid then return roster[tonumber(unit:match("^raid(%d+)$"))] end
    end
    local function getSpec(unit)
        reads = reads + 1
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
        UnitExists = function(u) return member(u) ~= nil end,
        UnitGUID = function(u) return member(u) and (member(u).guid or member(u)[1]) end,
        UnitClass = function(u) return nil, member(u)[2] end,
        UnitName = function(u) return member(u)[1]:match("^([^%-]+)%-?(.*)$") end,
        UnitIsUnit = function(a,b) return member(a) == member(b) end,
        UnitGroupRolesAssigned = function(u) return member(u)[3] end,
        GetPartyAssignment = function() return false end,
        IsPlayerSpell = function() return false end,
        GetRaidRosterInfo = function(i)
            local m = roster[i]
            return m[1], 0, m[4], 80, m[2], m[2], "", true, false, nil, false, m[3]
        end,
        GetTime = function() return 100 end,
        InCombatLockdown = function() return combat end,
        RegisterStateDriver = function() assert(not combat, "protected registration in combat") end,
        UnregisterStateDriver = function() assert(not combat, "protected unregistration in combat") end,
        NotifyInspect = function() requests = requests + 1 end,
        C_SpecializationInfo = { GetInspectSpecialization = getSpec },
        C_Timer = { After = function(_, fn) callbacks[#callbacks + 1] = fn end },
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
    function Frame:GetWidth() return 120 end
    function Frame:GetHeight() return 30 end
    function Frame:RegisterEvent(event) if event == "INSPECT_READY" then inspectFrame = self end end
    function Frame:SetScript(key, fn) self[key] = fn end
    Frame.HookScript = Frame.SetScript
    function Frame:IsVisible() return self.active end
    Frame.IsShown = Frame.IsVisible
    function Frame:Show()
        if self.active then return end
        self.active = true
        if self.header then env.SecureGroupHeader_Update(self) end
    end
    function Frame:Hide() self.active = false end
    function Frame:GetAttribute(key) return self.attrs[key] end
    function Frame:SetAttributeNoHandler(key, val)
        assert(not combat, "protected write in combat")
        self.attrs[key] = val
    end
    function Frame:SetAttribute(key, val)
        if self.header then
            self:SetAttributeNoHandler(key, val)
            env.SecureGroupHeader_OnAttributeChanged(self, key, val)
        else self.attrs[key] = val end
    end
    function env.CreateFrame() return setmetatable({ attrs = {} }, { __index = Frame }) end
    local function header()
        local h = env.CreateFrame()
        h.header = true
        for i = 1, 40 do h.attrs["child" .. i] = env.CreateFrame() end
        return h
    end
    setfenv(assert(loadfile(client .. "framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureGroupHeaders.lua")), env)()
    setfenv(assert(loadfile("modules/qol/tooltip_inspect.lua")), env)("QUI", ns)
    local layout = { sortByRole = true, sortMethod = "INDEX" }
    local db = { enabled = true, party = { layout = layout }, raid = { layout = {} } }
    ns.Addon.db = { profile = { quiGroupFrames = db } }
    ns.Client = { isForever = forever }
    ns.Helpers.GetCurrentSpecID = function() return getSpec("player") end
    ns.QUI_GroupFrameIconLayout = {}
    local source = read("QUI_GroupFrames/groupframes/groupframes.lua")
    local render, event, state, pending = setfenv(assert(loadstring(source .. [[
return UpdateHeaderVisibility, OnEvent, _state, _pending
]])), env)("QUI_GroupFrames", ns)
    local gf = ns.QUI_GroupFrames
    state.cachedModuleEnabled, gf.initialized = true, true
    local party, single, groups = header(), header(), gf.raidGroupHeaders
    gf.headers.party, gf.headers.raid = party, single
    for i = 1, 14 do groups[i] = header() end
    local function inspect(i)
        local failure
        ns.SafeCallSetObserver(function(_, err) failure = err or "inspection callback failed" end)
        inspectFrame:OnEvent("INSPECT_READY", roster[i][1])
        ns.SafeCallSetObserver(nil)
        assert(not failure, failure)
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
    render(true)
    inspect(2)
    assert(reads == 0 and not layout.splitDPS and #callbacks == 0)
    expect(party, "Guard,Hero,Zed-West,Arc,Blade")
    layout.splitDPS = true
    render(true)
    expect(party, "Guard,Hero,Blade,Arc,Zed-West")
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
    inspect(2)
    assert(#callbacks == 0, "unchanged inspections must not trigger sorting")
    assert(not party.attrs.nameList and party.attrs.groupBy == "ASSIGNEDROLE")
    layout.rangedFirst = true
    render(true)
    expect(party, "Guard,Zed-West,Arc,Hero,Blade")
    roster[1][5] = 254
    event(nil, "PLAYER_SPECIALIZATION_CHANGED", "player")
    flush()
    expect(party, "Guard,Hero,Zed-West,Arc,Blade")
    event(nil, "PLAYER_SPECIALIZATION_CHANGED", "party1")
    flush()
    expect(party, "Guard,Hero,Arc,Blade,Zed-West")
    roster[2][5] = secret
    inspect(2)
    inspectFrame:OnEvent("INSPECT_READY", secret)
    assert(#callbacks == 0)
    roster[2][5] = 255
    db.hiddenPlayers, db.partySelfFirst = "Arc", true
    render(true)
    expect(party, "Guard,Blade,Zed-West")
    inspect(2)
    flush()
    expect(party, "Guard,Zed-West,Blade")
    db.hiddenPlayers, db.partySelfFirst = nil, false
    raid = true
    layout = { groupBy = "GROUP", sortByRole = true, splitDPS = true, roleOrder = "DAMAGER,TANK,HEALER" }
    db.raid.layout = layout
    render(true)
    expect(groups[1], "Zed-West,Blade,Hero,Arc,Guard")
    expect(groups[2], "Flame,Zed-East,Wild,Leaf")
    inspect(6)
    inspect(9)
    assert(#callbacks == 1, "inspection burst must coalesce")
    flush()
    expect(groups[2], "Zed-East,Wild,Flame,Leaf")
    assert(groups[2].attrs.groupFilter == "2" and not groups[2].attrs.nameList)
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
    flush()
    expect(groups[1], "Hero,Flame,Zed-East,Zed-West,Wild,Blade")
    event(nil, "PLAYER_SPECIALIZATION_CHANGED", "raid2")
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
    render(true)
    expect(single, "Arc,Hero,Flame,Wild,Blade,Zed-East,Zed-West,Guard,Leaf")
    inspect(2)
    local before = reads
    combat = true
    assert(not pending.visibilityUpdate)
    flush()
    assert(pending.visibilityUpdate, "combat must defer a queued reorder")
    inspect(6)
    event(nil, "PLAYER_SPECIALIZATION_CHANGED", "raid2")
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
print("PASS groupframes_melee_ranged_test")
