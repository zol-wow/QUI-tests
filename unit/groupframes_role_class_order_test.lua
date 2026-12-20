-- Run from the QUI root. Check actual SecureGroupHeaderTemplate child bindings.
local ns = dofile("tools/_addon_env.lua").LoadCore()
assert(loadfile("core/group_frame_order.lua"))("QUI", ns)
assert(loadfile("core/group_frame_chrome.lua"))("QUI", ns)
assert(loadfile("QUI_GroupFrames/groupframes/settings/group_frames_preview_driver.lua"))("QUI", ns)
local Order = ns.QUI_GroupFrameOrder
local bad = { roleOrder = "invalid, healer, HEALER, tank , ,", classOrder = "Druid,DRUID,?,mage" }
local plan = Order.Resolve(bad, false)
assert(plan.roles.csv == "HEALER,TANK,DAMAGER,NONE" and #plan.classes.tokens == 13)
assert(plan.classes.csv:match("^DRUID,MAGE,WARRIOR,") and bad.roleOrder:match("^invalid"))
assert(Order.Resolve({ roleOrder = {}, classOrder = false }).roles.csv == "TANK,HEALER,DAMAGER,NONE")
assert(Order.Resolve({ classOrder = "unknown" }).classes.csv == Order.classes.csv)
assert(Order.Class("FUTURE") == "UNKNOWN" and Order.Role("FUTURE") == "NONE")
assert(Order.roles.csv == "TANK,HEALER,DAMAGER,NONE")

-- Exercise the actual editor callbacks, including the independent reset path.
local function testControls()
    local file = assert(io.open("QUI_GroupFrames/groupframes/settings/group_frames_schema.lua"))
    local schema = file:read("*a")
    file:close()
    local start = assert(schema:find("local function ActivateRoleOrder", 1, true))
    local finish = assert(schema:find("local function RenderLayoutSection", start, true))
    local buttons, lists, changes = {}, {}, 0
    local function noop() end
    local gui = {}
    function gui:CreateFormCheckbox(_, _, key, _, changed)
        buttons[key] = changed
        return {}
    end
    function gui:CreateButton(_, label, _, _, changed)
        buttons[label] = changed
        return { SetPoint = noop }
    end
    ns.QUI_ReorderList = { Build = function(_, _, spec)
        lists[#lists + 1] = spec
        return {}, #spec.items * 26
    end }
    local edits = 0
    local env = setmetatable({
        History = { BeginLayout = function(mode)
            assert(mode == "party")
            return function() edits = edits + 1 end
        end },
        ns = ns, GetGUI = function() return gui end, RequestTabRepaint = noop,
        GetOptionsAPI = function() return { BuildSettingRow = noop } end,
        RenderEmbeddedEditorSection = function(_, _, build) build({}) end,
    }, { __index = _G })
    local render = setfenv(assert(loadstring(schema:sub(start, finish - 1) .. "return RenderMemberOrder")), env)()
    local function build(layout, raid)
        lists = {}
        render({}, {}, { Spacer = noop, Description = noop, Header = noop, CloseCard = noop,
            Card = function() return { frame = {}, AddRow = noop } end }, layout, raid,
            function() changes = changes + 1 end)
    end
    local party, raid = { sortByRole = true }, { groupBy = "CLASS", sortByRole = false }
    build(party, false)
    assert(#lists == 1 and not party.roleOrder, "render must preserve untouched profiles")
    table.insert(lists[1].items, 1, table.remove(lists[1].items, 3))
    lists[1].onChange()
    assert(party.roleOrder == "DAMAGER,TANK,HEALER,NONE" and Order.roles.tokens[1] == "TANK")
    party.sortByClass = true
    buttons.sortByClass()
    build(party, false)
    assert(#lists == 2 and #lists[2].items == 13)
    table.insert(lists[2].items, 1, table.remove(lists[2].items, 13))
    lists[2].onChange()
    assert(party.classOrder:match("^EVOKER,") and not raid.classOrder)
    build(raid, true)
    assert(#lists == 1 and lists[1].items[1] == "WARRIOR")
    build(party, false)
    buttons["Reset Member Order"]()
    assert(edits == 3, "role, class and reset edits each finish a single history step")
    assert(changes == 4 and not party.classOrder and not party.roleOrder and not party.sortByClass)
    assert(party.sortByRole and not raid.sortByRole and raid.groupBy == "CLASS")
end
testControls()

local file = assert(io.open("QUI_GroupFrames/groupframes/groupframes.lua"))
local source = file:read("*a")
file:close()
local function run(client)
    local roster = {
        { "Zulu", "DRUID", "DAMAGER", 1 },
        { "Bram", "WARRIOR", "TANK", 1 },
        { "Aria-West", "MAGE", "DAMAGER", 1 },
        { "Heal", "DRUID", "HEALER", 1 },
        { "Aria-East", "MAGE", "DAMAGER", 1 },
        { "Sol", "MAGE", "NONE", 2 },
        { "Fin", "DRUID", "TANK", 2 },
        { "Fox", "ROGUE", "DAMAGER", 7 },
    }
    local raid, combat, player, callbacks = false, false, 1, {}
    local function member(unit)
        if unit == "player" then return roster[player] end
        local i = tonumber(unit:match("%d+"))
        return roster[unit:match("^party") and i + 1 or i]
    end
    local env = setmetatable({
        IsInRaid = function() return raid end,
        IsInGroup = function() return true end,
        GetNumSubgroupMembers = function() return 4 end,
        GetNumGroupMembers = function() return raid and #roster or 5 end,
        UnitExists = function(u) return member(u) ~= nil end,
        UnitClass = function(u) return nil, member(u)[2] end,
        UnitName = function(u) return member(u)[1]:match("^([^%-]+)%-?(.*)$") end,
        UnitIsUnit = function(a,b) return member(a) == member(b) end,
        UnitGroupRolesAssigned = function(u) return member(u)[3] end,
        GetPartyAssignment = function() return false end,
        GetRaidRosterInfo = function(i)
            local m = roster[i]
            return m[1], 0, m[4], 80, m[2], m[2], "", true, false, nil, false, m[3]
        end,
        GetInstanceInfo = function() return "Raid", "raid", 16 end,
        InCombatLockdown = function() return combat end,
        GetTime = function() return 50 end,
        C_Timer = {
            NewTicker = function() return { Cancel = function() end } end,
            After = function(_, fn) callbacks[#callbacks + 1] = fn end,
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
    local Frame = {}
    local function noop() end
    Frame.SetScript, Frame.RegisterEvent, Frame.SetPoint, Frame.ClearAllPoints = noop, noop, noop, noop
    Frame.SetWidth, Frame.SetHeight, Frame.Show, Frame.Hide = noop, noop, noop, noop
    function Frame:GetWidth() return 120 end
    function Frame:GetHeight() return 30 end
    function Frame:HookScript(event, hook) self[event] = hook end
    function Frame:IsVisible() return self.active end
    Frame.IsShown = Frame.IsVisible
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
    local path = client .. "framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureGroupHeaders.lua"
    setfenv(assert(loadfile(path)), env)()
    local db = { enabled = true, party = {}, raid = {} }
    ns.Addon.db = { profile = { quiGroupFrames = db } }
    ns.QUI_GroupFrameIconLayout = {}
    local api = setfenv(assert(loadstring(source .. [[
return { party = ConfigurePartyHeader, raid = ConfigureRaidHeader, groups = ConfigureRaidGroupHeaders,
    useSections = UseRaidSectionHeaders, state = _state, pending = _pending }
]])), env)("QUI_GroupFrames", ns)
    local gf = ns.QUI_GroupFrames
    gf.initialized, api.state.cachedModuleEnabled = true, true
    gf.headers.party, gf.headers.raid = header(), header()
    for i = 1, 14 do gf.raidGroupHeaders[i] = header() end
    local party, single, groups = gf.headers.party, gf.headers.raid, gf.raidGroupHeaders
    local function show(h)
        h.active = true
        env.SecureGroupHeader_Update(h)
    end
    local function render()
        party.active, single.active = false, false
        for _, h in ipairs(groups) do h.active = false end
        if not raid then
            api.party(party)
            show(party)
        elseif api.useSections(db) then
            local sections = api.groups()
            for i, h in ipairs(groups) do
                if sections and sections[i] or (not sections and i <= api.state.GetRaidGroupLimit(db.raid.layout)) then show(h) end
            end
        else
            api.raid(single)
            show(single)
        end
        api.state.ApplyMemberOrder()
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

    local layout = { sortByRole = true, sortMethod = "INDEX" }
    db.party.layout = layout
    render()
    expect(party, "Bram,Heal,Zulu,Aria-West,Aria-East")
    layout.roleOrder, layout.classOrder = "DAMAGER,HEALER", "MAGE,DRUID"
    layout.sortByClass = true
    render()
    expect(party, "Aria-West,Aria-East,Zulu,Heal,Bram")
    assert(party.attrs.nameList == nil and party.attrs.groupBy == "ASSIGNEDROLE")
    layout.sortMethod = "NAME"
    render()
    expect(party, "Aria-East,Aria-West,Zulu,Heal,Bram")
    db.partySelfFirst = true
    render()
    expect(party, "Aria-East,Aria-West,Heal,Bram")
    db.partySelfFirst, db.hiddenPlayers = false, "Aria-East"
    render()
    expect(party, "Aria-West,Zulu,Heal,Bram")
    layout.hideDPS = true
    render()
    expect(party, "Heal,Bram")
    db.hiddenPlayers = nil
    render()
    expect(party, "Heal,Bram")
    assert(party.attrs.roleFilter == "TANK,HEALER" and not party.attrs.nameList)
    layout.hideDPS, layout.sortByRole = false, false
    render()
    expect(party, "Aria-East,Aria-West,Heal,Zulu,Bram")
    assert(party.attrs.groupBy == "CLASS")

    raid, player = true, 7
    layout = { groupBy = "GROUP", sortByRole = true, sortMethod = "INDEX" }
    db.raid.layout = layout
    render()
    expect(groups[1], "Aria-East,Aria-West,Bram,Heal,Zulu")
    layout.roleOrder, layout.classOrder, layout.sortByClass = "DAMAGER,HEALER", "MAGE,DRUID", true
    render()
    expect(groups[1], "Aria-West,Aria-East,Zulu,Heal,Bram")
    expect(groups[2], "Fin,Sol")
    assert(groups[1].attrs.groupFilter == "1" and not groups[1].attrs.nameList)
    layout.groupBy = "NONE"
    render()
    expect(single, "Aria-West,Aria-East,Zulu,Fox,Heal,Fin,Bram,Sol")
    layout.groupBy = "CLASS"
    render()
    expect(single, "Aria-West,Aria-East,Sol,Zulu,Heal,Fin,Bram,Fox")
    assert(single.attrs.groupBy == "CLASS" and not single.attrs.nameList)
    layout.groupBy, layout.sortMethod = "ROLE", "NAME"
    render()
    expect(single, "Aria-East,Aria-West,Zulu,Fox,Heal,Fin,Bram,Sol")
    assert(single.attrs.groupBy == "ASSIGNEDROLE" and single.attrs.sortMethod == "NAME")
    env.SecureGroupHeader_OnEvent(single, "UNIT_NAME_UPDATE")
    single:OnEvent("UNIT_NAME_UPDATE")
    for _, fn in ipairs(callbacks) do fn() end
    expect(single, "Aria-East,Aria-West,Zulu,Fox,Heal,Fin,Bram,Sol")

    combat = true
    roster[9] = { "New", "MAGE", "DAMAGER", 2 }
    env.SecureGroupHeader_OnEvent(single, "GROUP_ROSTER_UPDATE")
    expect(single, "Aria-East,Aria-West,Fox,New,Zulu,Heal,Bram,Fin,Sol")
    api.state.ApplyMemberOrder()
    gf:RefreshSettings()
    assert(api.pending.refreshSettings and api.pending.visibilityUpdate and not single.attrs.nameList)
    combat = false
    render()
    expect(single, "Aria-East,Aria-West,New,Zulu,Fox,Heal,Fin,Bram,Sol")

    db.hiddenPlayers, db.raidSelfFirst = "Aria-West", true
    render()
    expect(groups[1], "Fin,Bram")
    expect(groups[2], "Aria-East,New,Zulu,Fox")
    layout.groupBy = "CLASS"
    render()
    expect(groups[1], "Fin,Zulu,Heal")
    expect(groups[2], "Aria-East,New,Sol")
    layout.groupBy = "GROUP"
    render()
    expect(groups[1], "Fin,New,Sol")
    expect(groups[2], "Aria-East,Zulu,Heal,Bram")
    layout.groupBy, layout.limitGroupsByRaidSize = "NONE", true
    render()
    expect(groups[1], "Fin,Aria-East,New,Zulu,Heal,Bram,Sol")
    local preview = ns.QUI_GroupFramesPreview._PrepareRoster("party", 5, {
        sortByRole = true, sortByClass = true, roleOrder = "DAMAGER", classOrder = "SHAMAN,PRIEST",
    }, {})
    assert(preview[1].class == "SHAMAN" and preview[2].class == "PRIEST" and preview[4].role == "TANK")
    local sample = ns.QUI_GroupFramesPreview._PrepareRoster("raid", 10, {
        groupBy = "CLASS", classOrder = "PRIEST,DRUID", roleOrder = "HEALER,TANK",
    }, { raidSelfFirst = true })
    assert(sample[1].isSelf and sample[2].class == "PRIEST" and sample[3].class == "DRUID")
    assert(db.party.layout.roleOrder == "DAMAGER,HEALER")
end

run("tests/")
run("tests/clients/forever/")
print("PASS groupframes_role_class_order_test")
