local function read(path)
    local file = assert(io.open(path, "rb"))
    local source = file:read("*a")
    file:close()
    return source
end

local source = read(os.getenv("QUI_GROUPFRAMES_SOURCE") or "QUI_GroupFrames/groupframes/groupframes.lua")
local nativeSource = read("tests/framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureGroupHeaders.lua")
local restrictedSource = read("tests/framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/RestrictedFrames.lua")
local restrictedGetter = assert(restrictedSource:match("(function HANDLE:GetAttribute%(name%).-)\nfunction HANDLE:GetFrameRef"))
local failures = 0
local function check(name, condition, detail)
    if condition then
        print("  ok  " .. name)
    else
        failures = failures + 1
        print("FAIL  " .. name .. (detail and (": " .. tostring(detail)) or ""))
    end
end

local function harness(groupBy, forever)
    local env = setmetatable({}, { __index = _G })
    env._G = env
    local function chunk(text, name)
        return setfenv(assert(loadstring(text, name)), env)
    end
    local state = { roster = {}, namesReady = true, combat = false, widgets = {}, timers = {}, styles = 0 }
    local function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
    env.wipe = wipe
    env.table = setmetatable({ wipe = wipe }, { __index = table })
    env.string = setmetatable({ trim = function(s) return s:match("^%s*(.-)%s*$") end }, { __index = string })
    env.strsplit = function(sep, text)
        local parts = {}
        for part in (text .. sep):gmatch("(.-)" .. sep) do parts[#parts + 1] = part end
        return unpack(parts)
    end
    env.strtrim = env.string.trim
    env.scrub = function(value) return value end
    env.format = string.format
    env.InCombatLockdown = function() return state.combat end
    env.IsInRaid = function() return #state.roster > 0 end
    env.IsInGroup = env.IsInRaid
    env.GetNumGroupMembers = function() return #state.roster end
    env.GetNumSubgroupMembers = function() return 0 end
    local function member(unit)
        local index = unit and tonumber(unit:match("^raid(%d+)$"))
        return index and state.roster[index] or (unit == "player" and state.roster[1])
    end
    env.UnitExists = function(unit) return unit == "player" or member(unit) ~= nil end
    env.UnitName = function(unit)
        if not state.namesReady then return nil end
        local m = member(unit)
        return m and m.name or "Player", nil
    end
    env.UnitClass = function(unit) local m = member(unit); return "Mage", m and m.class or "MAGE" end
    env.UnitGroupRolesAssigned = function(unit) local m = member(unit); return m and m.role or "DAMAGER" end
    env.UnitIsUnit = function(a, b) return a == b or (member(a) and member(a) == member(b)) end
    env.UnitGUID = function(unit) local m = member(unit); return m and m.name or unit end
    env.UnitIsPlayer = function() return true end
    env.UnitIsConnected = function() return true end
    env.UnitIsDeadOrGhost = function() return false end
    env.IsPlayerSpell = function() return false end
    env.GetPartyAssignment = function() return false end
    env.GetRaidRosterInfo = function(i)
        local m = state.roster[i]
        if m then return state.namesReady and m.name or nil, 0, m.group, 80, m.class, m.class, "", true, false, nil, false, m.role end
    end
    env.GetInstanceInfo = function() return "Raid", "raid", 14 end
    env.GetTime = function() return 10 end
    env.issecretvalue = function() return false end
    env.RAID_CLASS_COLORS = { MAGE = { r = 1, g = 1, b = 1 } }
    env.C_Timer = {
        After = function(_, fn) state.timers[#state.timers + 1] = fn end,
        NewTicker = function() return { Cancel = function() end } end,
    }
    env.RegisterUnitWatch = function() end
    env.UnregisterUnitWatch = function() end
    env.RegisterStateDriver = function() end
    env.UnregisterStateDriver = function() end
    env.GetFrameHandle = function(frame) return frame end
    env.GetManagedEnvironment = function() return env end
    local getAttribute = chunk([[local HANDLE = {}
local LOCAL_CHECK_Frame = { GetAttribute = function(frame, key) return frame:GetAttribute(key) end }
local function GetHandleFrame(handle) return handle.frame end
local function IsFrameHandle() return false end
]] .. restrictedGetter .. "\nreturn HANDLE.GetAttribute", "@RestrictedFrames.GetAttribute")()
    local function handle(frame)
        return setmetatable({ frame = frame }, { __index = function(_, key)
            if key == "GetAttribute" then return getAttribute end
            if key == "GetParent" then return function() return handle(frame:GetParent()) end end
            return function(_, ...) return frame[key](frame, ...) end
        end })
    end
    env.CallRestrictedClosure = function(_, _, _, _, code, frame)
        assert(not forever, "Forever must not invoke its unavailable restricted compiler")
        chunk("local self = ...\n" .. code, "secure header initialization")(handle(frame))
    end
    local Frame = {}
    Frame.__index = Frame
    function Frame:GetName() return self.name end
    function Frame:GetParent() return self.parent end
    function Frame:SetParent(parent) self.parent = parent end
    function Frame:GetAttribute(key) return self.attrs[key] end
    function Frame:SetAttributeNoHandler(key, value) self.attrs[key] = value end
    function Frame:SetAttribute(key, value)
        if self.attrs[key] == value then return end
        self.attrs[key] = value
        if self.secure then env.SecureGroupHeader_OnAttributeChanged(self, key, value) end
        if self.scripts.OnAttributeChanged then self.scripts.OnAttributeChanged(self, key, value) end
    end
    function Frame:CallMethod(method, ...) return self[method](self, ...) end
    function Frame:SetScript(key, fn) self.scripts[key] = fn end
    function Frame:GetScript(key) return self.scripts[key] end
    function Frame:HookScript(key, fn) self.scripts[key] = fn end
    function Frame:IsShown() return self.shown end
    function Frame:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    local function reveal(frame)
        if not frame:IsVisible() then return end
        if frame.secure then env.SecureGroupHeader_Update(frame) end
        if frame.scripts.OnShow then frame.scripts.OnShow(frame) end
        for _, child in ipairs(frame.children) do reveal(child) end
    end
    function Frame:Show()
        if self.shown then return end
        self.shown = true
        reveal(self)
    end
    local function conceal(frame)
        if frame.scripts.OnHide then frame.scripts.OnHide(frame) end
        for _, child in ipairs(frame.children) do
            if child:IsShown() then conceal(child) end
        end
    end
    function Frame:Hide()
        if not self.shown then return end
        local visible = self:IsVisible()
        self.shown = false
        if visible then conceal(self) end
    end
    function Frame:SetShown(shown) if shown then self:Show() else self:Hide() end end
    function Frame:SetSize(w, h) self.width, self.height = w, h end
    function Frame:SetWidth(w) self.width = w end
    function Frame:SetHeight(h) self.height = h end
    function Frame:GetWidth() return self.width or 100 end
    function Frame:GetHeight() return self.height or 40 end
    function Frame:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function Frame:ClearAllPoints() wipe(self.points) end
    function Frame:GetNumPoints() return #self.points end
    function Frame:GetPoint(i) return unpack(self.points[i or 1] or {}) end
    function Frame:SetFrameLevel(level) self.level = level end
    function Frame:GetFrameLevel() return self.level or 1 end
    function Frame:GetEffectiveScale() return 1 end
    function Frame:GetScale() return 1 end
    function Frame:SetAlpha(alpha) self.alpha = alpha end
    function Frame:GetAlpha() return self.alpha or 1 end
    function Frame:GetLeft() return 0 end
    function Frame:GetRight() return self:GetWidth() end
    function Frame:GetTop() return self:GetHeight() end
    function Frame:GetBottom() return 0 end
    function Frame:GetCenter() return 0, 0 end
    function Frame:RegisterEvent(event) self.events[event] = true end
    Frame.RegisterUnitEvent = Frame.RegisterEvent
    function Frame:UnregisterEvent(event) self.events[event] = nil end
    function Frame:UnregisterAllEvents() wipe(self.events) end
    for _, method in ipairs({ "EnableMouse", "SetMovable", "SetClampedToScreen", "SetAllPoints", "SetOrientation", "SetScale", "SetText", "SetFont", "SetTextColor", "SetJustifyH", "SetDrawLayer", "SetWordWrap" }) do
        Frame[method] = function() end
    end
    env.CreateFrame = function(kind, name, parent, template)
        local frame = setmetatable({ kind = kind, name = name, parent = parent, attrs = {}, scripts = {}, events = {}, children = {}, points = {}, shown = true }, Frame)
        state.widgets[#state.widgets + 1] = frame
        if name then env[name] = frame end
        if parent then parent.children[#parent.children + 1] = frame end
        frame.secure = template == "SecureGroupHeaderTemplate"
        if frame.secure then frame.shown = false end
        if frame.secure then env.SecureGroupHeader_OnLoad(frame) end
        return frame
    end
    function Frame:CreateFontString() return env.CreateFrame("FontString", nil, self) end
    env.UIParent = env.CreateFrame("Frame", "UIParent")
    chunk(forever and read("tests/clients/forever/framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureGroupHeaders.lua") or nativeSource, "@SecureGroupHeaders.lua")()
    local db = {
        enabled = true,
        party = { dimensions = { partyWidth = 200, partyHeight = 40 }, layout = {}, general = {}, power = {} },
        raid = { dimensions = { smallRaidWidth = 100, smallRaidHeight = 40, mediumRaidWidth = 90, mediumRaidHeight = 35, largeRaidWidth = 80, largeRaidHeight = 30 }, layout = { groupBy = groupBy }, general = {}, power = {} },
    }
    env.QUI = { db = { profile = { hudLayering = { groupFrames = 7 } } } }
    local ns = {
        Client = { restrictedExecutionUnavailable = forever },
        Addon = { GetHUDFrameLevel = function(_, level) return level * 10 end },
        QUI_GroupFrameIconLayout = {},
        Helpers = {
            ApplyFontWithFallback = function() end,
            IsSecretValue = env.issecretvalue,
            SafeValue = function(value, default) if value == nil then return default end; return value end,
            SafeToNumber = tonumber,
            NameListContains = function(names, name) return names and names[name] or false end,
            CreateDBGetter = function() return function() return db end end,
            GetCore = function() return env.QUI end,
            CreateStateTable = function()
                local values = {}
                return values, function(frame) values[frame] = values[frame] or {}; return values[frame] end
            end,
        },
        SafeCallMethod = function(_, obj, method, ...) return obj[method](obj, ...) end,
    }
    chunk(read("core/group_frame_order.lua"), "@core/group_frame_order.lua")("QUI", ns)
    chunk(read("core/group_frame_chrome.lua"), "@core/group_frame_chrome.lua")("QUI", ns)
    ns.QUI_GroupFrameChrome.ResizeHealthForPower = function(frame)
        state.styles = state.styles + 1
        frame.styleWrites = (frame.styleWrites or 0) + 1
    end
    ns.QUI_GroupFrameChrome.ApplyStatusBarTexture = function() end
    local api = chunk(source .. [[
return { create = CreateHeaders, spotlight = CreateSpotlightHeader, visibility = UpdateHeaderVisibility, scale = UpdateFrameScaling,
    layout = ApplyChildFrameLayout, state = _state, pending = _pending,
    preallocate = ns.QUI_GroupFrameIconLayout.PreallocateHeaderChildren }
]], "@groupframes.lua")("QUI", ns)
    local gf = ns.QUI_GroupFrames
    local function decorate(child)
        if child._quiDecorated then return end
        child._quiDecorated = true
        child._isRaid = child.parent ~= gf.headers.party and child.parent ~= gf.headers.self
        child.healthBar = env.CreateFrame("StatusBar", nil, child)
        child.powerBar = env.CreateFrame("StatusBar", nil, child)
        gf.allFrames[#gf.allFrames + 1] = child
    end
    gf.HeaderChildCreated = function(_, name) decorate(env[name]) end
    gf.InitializeHeaderChild = function(_, child) decorate(child) end
    -- Art is stubbed; header membership, visibility, event handling, and the
    -- deferred unit map rebuild all run through the real module and FrameXML.
    gf.RefreshAllFrames = function() end
    state.db, state.gf, state.api, state.env = db, gf, api, env
    function state:raid(n)
        self.roster = {}
        for i = 1, n do self.roster[i] = { name = "Member" .. i, group = math.ceil(i / 5), class = "MAGE", role = "DAMAGER" } end
    end
    function state:count()
        local count = 0
        for _, widget in ipairs(self.widgets) do
            if widget.kind == "Button" and widget.parent and widget.parent.secure then count = count + 1 end
        end
        return count
    end
    function state:refresh()
        api.visibility(true)
        api.scale()
    end
    function state:event(event, ...)
        local listeners = {}
        for _, frame in ipairs(self.widgets) do
            if frame.events[event] then listeners[#listeners + 1] = frame end
        end
        for _, frame in ipairs(listeners) do
            if frame.secure then
                env.SecureGroupHeader_OnEvent(frame, event, ...)
            elseif frame.scripts.OnEvent then
                frame.scripts.OnEvent(frame, event, ...)
            end
        end
    end
    function state:flushTimers()
        for _ = 1, 10 do
            if #self.timers == 0 then return end
            local batch = self.timers
            self.timers = {}
            for _, fn in ipairs(batch) do fn() end
        end
        error("login timers did not settle")
    end
    function state:visibleUnits()
        local units = {}
        for _, frame in ipairs(self.gf.allFrames) do
            local unit = frame:GetAttribute("unit")
            if unit and frame:IsVisible() then units[unit] = frame end
        end
        return units
    end
    return state
end

for _, mode in ipairs({ "GROUP", "NONE" }) do
    local h = harness(mode)
    h.api.create()
    check(mode .. " initializes only 40 raid and six party/self buttons", h:count() == 46, h:count())
    local selectedHeader = mode == "GROUP" and h.gf.raidGroupHeaders[1] or h.gf.headers.raid
    check(mode .. " selected header children retain the pingable template", selectedHeader:GetAttribute("template"):find("PingableUnitFrameTemplate", 1, true) ~= nil)
    local first = selectedHeader:GetAttribute("child1")
    check(mode .. " preallocated raid children inherit raid dimensions before layout", first:GetWidth() == 100 and first:GetHeight() == 40)
    h:raid(10)
    h:refresh()
    h.api.scale(true)
    local styles = h.styles
    h:raid(11)
    h:refresh()
    check(mode .. " same-size roster update performs no full child restyle", h.styles == styles, h.styles - styles)
    h.combat = true
    h:refresh()
    check(mode .. " same-size combat roster performs no child restyle", h.styles == styles, h.styles - styles)
    h.combat = false
    h:raid(20)
    h:refresh()
    check(mode .. " size-tier change still refreshes child layout", h.styles > styles)
    local child = mode == "GROUP" and h.gf.raidGroupHeaders[1]:GetAttribute("child1") or h.gf.headers.raid:GetAttribute("child1")
    check(mode .. " size-tier change applies medium dimensions", child:GetWidth() == 90 and child:GetHeight() == 35)
    styles = h.styles
    h.db.raid.dimensions.mediumRaidWidth = 111
    h.api.scale(true)
    check(mode .. " forced settings layout refreshes retained children", h.styles > styles and child:GetWidth() == 111)
    h.db.raid.layout.groupBy = mode == "GROUP" and "NONE" or "GROUP"
    h:refresh()
    local count, first = h:count(), h.gf.raidGroupHeaders[1]
    check(mode .. " first alternate layout adds only its 40 raid buttons", count == 86, count)
    check(mode .. " late-created raid headers receive current HUD layering", first:GetFrameLevel() == 70 and h.gf.headers.raid:GetFrameLevel() == 70)
    local hidden = mode == "GROUP" and first:GetAttribute("child1") or h.gf.headers.raid:GetAttribute("child1")
    local hiddenStyles = hidden.styleWrites or 0
    h.db.raid.dimensions.mediumRaidWidth = 123
    h.api.scale(true)
    check(mode .. " settings update styles hidden retained layout for later reuse", hidden:GetWidth() == 123 and (hidden.styleWrites or 0) > hiddenStyles)
    h.db.raid.layout.groupBy = mode
    h:refresh()
    h.db.raid.layout.groupBy = mode == "GROUP" and "NONE" or "GROUP"
    h:refresh()
    check(mode .. " repeated mode switches retain existing buttons", h:count() == count and h.gf.raidGroupHeaders[1] == first, h:count())
end

for _, mode in ipairs({ "ROLE", "CLASS", "NONE" }) do
    local h = harness(mode)
    h.db.raidSelfFirst = true
    h.api.create()
    check(mode .. " custom sections do not prewarm every category to 40", h:count() == 6, h:count())
    local retained = h.gf.raidGroupHeaders[1]
    h.db.raid.layout.groupBy = "GROUP"
    h:refresh()
    local ready = true
    for i = 1, 8 do
        local header = h.gf.raidGroupHeaders[i]
        ready = ready and header and header:GetAttribute("child5") ~= nil
    end
    check(mode .. " empty custom shells become eight combat-ready groups of five", ready and h:count() == 46, h:count())
    check(mode .. " grouped transition reuses the first custom header", retained == h.gf.raidGroupHeaders[1])
    h.db.raid.layout.groupBy = mode
    h:raid(40)
    h:refresh()
    local shown = 0
    for _, frame in ipairs(h.gf.allFrames) do
        if frame._isRaid and frame:IsVisible() and frame:GetAttribute("unit") then shown = shown + 1 end
    end
    check(mode .. " one custom section can display all 40 members", shown == 40, shown)
    local last = h.gf.raidGroupHeaders[1]:GetAttribute("child40")
    check(mode .. " custom section retains its fortieth actionable unit", last and last:IsVisible() and last:GetAttribute("unit") ~= nil)
end

for _, mode in ipairs({ "ROLE", "CLASS", "NONE" }) do
    local h = harness(mode)
    h.db.raidSelfFirst = true
    h.db.raid.dimensions.smallRaidWidth = 120
    h.db.raid.dimensions.smallRaidHeight = 64
    h:raid(4)
    h.api.create()
    h:refresh()
    local header = h.gf.raidGroupHeaders[1]
    local first = header:GetAttribute("child1")
    local styles = h.styles
    h:raid(6)
    h:refresh()
    local last = header:GetAttribute("child6")
    check(mode .. " same-tier newcomers inherit configured raid dimensions", last and last:GetWidth() == 120 and last:GetHeight() == 64,
        last and (last:GetWidth() .. "x" .. last:GetHeight()))
    check(mode .. " new and existing raid members match without full restyling",
        last and last:GetWidth() == first:GetWidth() and last:GetHeight() == first:GetHeight() and h.styles == styles)
    h.db.raid.dimensions.smallRaidWidth = 132
    h.db.raid.dimensions.smallRaidHeight = 58
    h.api.scale(true)
    styles = h.styles
    h:raid(7)
    h:refresh()
    last = header:GetAttribute("child7")
    check(mode .. " newcomers inherit edited dimensions without full restyling",
        last and last:GetWidth() == 132 and last:GetHeight() == 58 and h.styles == styles)

    header:SetAttribute("maxColumns", 2)
    header:SetAttribute("unitsPerColumn", 5)
    header:SetAttribute("nameList", "Member1,Member2,Member3,Member4,Member5,Member6,Member7,Member8")
    h.combat = true
    h:raid(8)
    h.env.SecureGroupHeader_Update(header)
    h:refresh()
    last = header:GetAttribute("child8")
    check(mode .. " native combat child creation inherits dimensions without full restyling",
        last and last:GetWidth() == 132 and last:GetHeight() == 58 and h.styles == styles)
end

for _, mode in ipairs({ "GROUP", "NONE" }) do
    local h = harness(mode)
    h:raid(20)
    h.api.create()
    check(mode .. " loading inside a raid still allocates only 46 buttons", h:count() == 46, h:count())
    h:refresh()
    h.combat = true
    h.db.raid.layout.groupBy = mode == "GROUP" and "NONE" or "GROUP"
    h:refresh()
    check(mode .. " first alternate layout waits until combat ends", h:count() == 46 and h.api.pending.visibilityUpdate == true, h:count())
    h.combat = false
    h:refresh()
    check(mode .. " deferred alternate layout creates its 40 buttons afterward", h:count() == 86, h:count())
end

for _, mode in ipairs({ "GROUP", "NONE", "ROLE", "CLASS" }) do
    local h = harness(mode, true)
    if mode == "ROLE" or mode == "CLASS" then h.db.raidSelfFirst = true end
    h.api.create()
    h:refresh()
    local selected = mode == "NONE" and h.gf.headers.raid or h.gf.raidGroupHeaders[1]
    local capacity = mode == "GROUP" and 5 or 40
    check("Forever " .. mode .. " preallocates native children", selected:GetAttribute("child" .. capacity) ~= nil)
    local child = selected:GetAttribute("child1")
    check("Forever " .. mode .. " children are decorated before combat", child._quiDecorated and child:GetWidth() == 100)
    check("Forever " .. mode .. " native attributes preserve unit actions", child:GetAttribute("*type1") == "target" and child:GetAttribute("*type2") == "togglemenu")
    check("Forever " .. mode .. " omits restricted initializer", selected:GetAttribute("initialConfigFunction") == nil)
    h:raid(40)
    h:refresh()
    local count = h:count()
    h.combat = true
    h:raid(1)
    for _, header in ipairs(h.gf.raidGroupHeaders) do h.env.SecureGroupHeader_Update(header) end
    if h.gf.headers.raid then h.env.SecureGroupHeader_Update(h.gf.headers.raid) end
    h:raid(40)
    for _, header in ipairs(h.gf.raidGroupHeaders) do h.env.SecureGroupHeader_Update(header) end
    if h.gf.headers.raid then h.env.SecureGroupHeader_Update(h.gf.headers.raid) end
    check("Forever " .. mode .. " combat roster changes reuse decorated children", h:count() == count)
    for _, frame in ipairs(h.gf.allFrames) do
        if frame:GetAttribute("unit") then assert(frame._quiDecorated) end
    end
    h.combat = false
    h.db.raid.layout.groupBy = "CLASS"
    h.db.raidSelfFirst = true
    h:refresh()
    for _, header in ipairs(h.gf.raidGroupHeaders) do
        assert(header:GetAttribute("child40"), "Forever changed category needs full combat capacity: " .. header:GetName() .. " shown=" .. tostring(header:IsShown()) .. " root=" .. tostring(header:GetParent():IsShown()))
    end
end

do
    local h = harness("GROUP", true)
    h.db.raid.spotlight = { enabled = true, filterMode = "ROLE", filterTank = true, frameWidth = 180, frameHeight = 36 }
    h.api.create()
    h.api.spotlight()
    local header = h.gf.spotlightHeader
    check("Forever spotlight preallocates decorated native children", header:GetAttribute("child40")._quiDecorated)
    local count = h:count()
    h.combat = true
    h:raid(40)
    for _, member in ipairs(h.roster) do member.role = "TANK" end
    h.env.SecureGroupHeader_Update(header)
    check("Forever spotlight combat newcomers reuse decorated children", h:count() == count)
    check("Forever spotlight binds the final unit in combat", header:GetAttribute("child40"):GetAttribute("unit") == "raid40")
    check("Forever spotlight preserves configured child dimensions", header:GetAttribute("child40"):GetWidth() == 180)
end

for _, mode in ipairs({ "GROUP", "NONE", "ROLE", "CLASS" }) do
    local h = harness(mode, true)
    if mode == "ROLE" or mode == "CLASS" then h.db.raidSelfFirst = true end
    h.combat = true
    h.api.state.inInitSafeWindow = true
    h:raid(1)
    h.api.create()
    h:refresh()
    local partyChild = h.gf.headers.party:GetAttribute("child1")
    check("Forever " .. mode .. " combat login sizes party children", partyChild.width == 200 and partyChild.height == 40)
    local selected = mode == "NONE" and h.gf.headers.raid or h.gf.raidGroupHeaders[1]
    local capacity = mode == "GROUP" and 5 or 40
    local last = selected:GetAttribute("child" .. capacity)
    check("Forever " .. mode .. " combat login preallocates decorated raid children", last and last._quiDecorated and last.width == 100)
    h.api.state.inInitSafeWindow = false
    local count = h:count()
    h.api.preallocate(selected, 41)
    check("Forever " .. mode .. " later combat cannot preallocate", h:count() == count and selected:GetAttribute("child41") == nil)
    h:raid(40)
    for _, header in ipairs(h.gf.raidGroupHeaders) do h.env.SecureGroupHeader_Update(header) end
    if h.gf.headers.raid then h.env.SecureGroupHeader_Update(h.gf.headers.raid) end
    check("Forever " .. mode .. " combat login roster growth reuses initialized children", h:count() == count)
end

-- Cold login can reach ADDON_LOADED before UnitName("player") is available.
-- With unchanged settings, world entry must still refresh secure membership,
-- even when no subsequent GROUP_ROSTER_UPDATE/UNIT_NAME_UPDATE is delivered.
for _, selfFirst in ipairs({ false, true }) do
    for _, cold in ipairs({ true, false }) do
        local h = harness("GROUP")
        local label = (selfFirst and "self-first" or "solo party") .. (cold and " cold login" or " reload")
        h.db.party.layout.showSolo = true
        h.db.partySelfFirst = selfFirst
        h.namesReady = not cold
        h:event("ADDON_LOADED", "QUI")
        h:flushTimers()
        check(label .. " initializes without errors", h.gf.initialized)
        if cold then check(label .. " starts without a player unit", next(h:visibleUnits()) == nil) end
        h.namesReady = true
        h:event("PLAYER_ENTERING_WORLD", cold, not cold)
        h:flushTimers()
        local player = h:visibleUnits().player
        check(label .. " displays the player after world entry", player ~= nil)
        check(label .. " maps the player for unit events", h.gf.unitFrameMap.player and h.gf.unitFrameMap.player[1] == player)
        check(label .. " reveals the party root", h.gf.anchorFrames.party:GetAlpha() == 1)

        -- An ordinary roster/layout pass must retain the attribute-change
        -- fast path; only world entry should force the membership refresh.
        local header = selfFirst and h.gf.headers.self or h.gf.headers.party
        local nativeUpdate = h.env.SecureGroupHeader_Update
        local updates = 0
        h.env.SecureGroupHeader_Update = function(frame)
            updates = updates + 1
            return nativeUpdate(frame)
        end
        h:refresh()
        check(label .. " retains unchanged-header fast path", updates == 0, updates)

        -- Exercise a second world entry so a one-shot refresh cannot pass.
        h.namesReady = false
        nativeUpdate(header)
        h.namesReady = true
        h:event("PLAYER_ENTERING_WORLD", false, false)
        h:flushTimers()
        check(label .. " refreshes membership on later world entries", h:visibleUnits().player ~= nil)
    end
end

do
    local h = harness("GROUP")
    h.db.party.layout.showSolo = true
    h.namesReady = false
    h:event("ADDON_LOADED", "QUI")
    h:flushTimers()
    h.namesReady, h.combat = true, true
    h:event("PLAYER_ENTERING_WORLD", true, false)
    h:flushTimers()
    check("combat world entry defers secure membership changes", next(h:visibleUnits()) == nil)
    h.combat = false
    h:event("PLAYER_REGEN_ENABLED")
    h:flushTimers()
    check("combat world entry recovers on regen without reload", h:visibleUnits().player ~= nil)
end

do
    local h = harness("GROUP")
    h.namesReady = false
    h:event("ADDON_LOADED", "QUI")
    h:flushTimers()
    h.namesReady = true
    h:event("PLAYER_ENTERING_WORLD", true, false)
    h:flushTimers()
    check("world entry respects disabled solo display", next(h:visibleUnits()) == nil)
end

for _, forever in ipairs({ false, true }) do
    local client = forever and "Forever" or "Retail"
    local h = harness("GROUP", forever)
    h.db.raid.groupNumber = { showGroupNumber = true }
    h.api.create()
    h:raid(5)
    h:refresh()
    local first, second = h.gf.raidGroupHeaders[1], h.gf.raidGroupHeaders[2]
    local root = h.gf.anchorFrames.raid
    check(client .. " empty subgroups do not enlarge occupied raid bounds", root:GetWidth() == 100 and root:GetHeight() == 208)
    check(client .. " empty subgroup label starts invisible", not (second._quiGroupLabel and second._quiGroupLabel:IsVisible()))
    local count = h:count()
    h.combat = true
    h:raid(6)
    h:event("GROUP_ROSTER_UPDATE")
    h:refresh()
    local newcomer = h:visibleUnits().raid6
    check(client .. " sixth raid member appears during combat", newcomer and newcomer:GetParent() == second)
    check(client .. " newcomer retains secure target and menu actions", newcomer and newcomer:GetAttribute("*type1") == "target" and newcomer:GetAttribute("*type2") == "togglemenu")
    check(client .. " combat newcomer uses existing decorated button", newcomer and newcomer._quiDecorated and h:count() == count)
    check(client .. " subgroup label follows combat newcomer", second._quiGroupLabel and second._quiGroupLabel:IsVisible())
    local _, relative = second:GetPoint()
    check(client .. " newcomer group has a prepared position after group one", relative == first)
    h:raid(5)
    h:event("GROUP_ROSTER_UPDATE")
    check(client .. " emptied subgroup loses its units and label during combat", h:visibleUnits().raid6 == nil and not (second._quiGroupLabel and second._quiGroupLabel:IsVisible()))
    h.combat = false
    h:refresh()
    check(client .. " empty subgroup collapses out of occupied bounds after combat", root:GetWidth() == 100 and root:GetHeight() == 208)
    check(client .. " group labels retain header alpha inheritance", second._quiGroupLabel:GetParent() == second)
    h.db.raid.groupNumber.showGroupNumber = false
    h:refresh()
    h.combat = true
    h:raid(6)
    h:event("GROUP_ROSTER_UPDATE")
    check(client .. " disabled group labels stay hidden on combat joins", not second._quiGroupLabel:IsVisible())

    for _, grow in ipairs({ "DOWN", "UP", "LEFT", "RIGHT" }) do
        local horizontal = grow == "LEFT" or grow == "RIGHT"
        for _, groupGrow in ipairs(horizontal and { "UP", "DOWN" } or { "LEFT", "RIGHT" }) do
            local sparse = harness("GROUP", forever)
            sparse.db.raid.layout.growDirection = grow
            sparse.db.raid.layout.groupGrowDirection = groupGrow
            sparse.api.create()
            sparse:raid(2)
            sparse.roster[2].group = 3
            sparse:refresh()
            local headers = sparse.gf.raidGroupHeaders
            local _, previous = headers[3]:GetPoint()
            local _, reservePrevious = headers[2]:GetPoint()
            local label = client .. " " .. grow .. "/" .. groupGrow
            check(label .. " populated sparse groups stay compact", previous == headers[1])
            check(label .. " empty group reserves a trailing position", reservePrevious == headers[3])
            check(label .. " reserved group keeps one frame of space", headers[2]:GetWidth() == 100 and headers[2]:GetHeight() == 40)
            sparse.combat = true
            sparse:raid(4)
            sparse.roster[2].group = 3
            sparse.roster[3].group = 2
            sparse.roster[4].group = 4
            sparse:event("GROUP_ROSTER_UPDATE")
            sparse:refresh()
            local units = sparse:visibleUnits()
            check(label .. " two new subgroups populate in combat", units.raid3 and units.raid4)
            local _, fourthPrevious, _, x, y = headers[4]:GetPoint()
            check(label .. " new subgroups keep distinct prepared positions", fourthPrevious == headers[2]
                and (groupGrow == "UP" and y == 10 or groupGrow == "DOWN" and y == -10
                    or groupGrow == "LEFT" and x == -10 or groupGrow == "RIGHT" and x == 10))
            sparse.combat = false
            sparse:refresh()
            local _, secondPrevious = headers[2]:GetPoint()
            local _, thirdPrevious = headers[3]:GetPoint()
            check(label .. " post-combat layout restores subgroup order", secondPrevious == headers[1] and thirdPrevious == headers[2])
        end
    end

    local limited = harness("GROUP", forever)
    limited.db.raid.layout.limitGroupsByRaidSize = true
    limited.api.create()
    limited:raid(1)
    limited:refresh()
    limited.combat = true
    limited:raid(3)
    limited.roster[2].group = 6
    limited.roster[3].group = 7
    limited:event("GROUP_ROSTER_UPDATE")
    limited:refresh()
    check(client .. " allowed empty subgroup populates at configured limit", limited:visibleUnits().raid2 ~= nil)
    check(client .. " excluded subgroup stays hidden in combat", limited:visibleUnits().raid3 == nil and not limited.gf.raidGroupHeaders[7]:IsShown())

    local excluded = harness("GROUP", forever)
    excluded.db.raid.layout.limitGroupsByRaidSize = true
    excluded.api.create()
    excluded:raid(1)
    excluded.roster[1].group = 7
    excluded:refresh()
    excluded.combat = true
    excluded:raid(2)
    excluded.roster[1].group = 7
    excluded:event("GROUP_ROSTER_UPDATE")
    check(client .. " allowed combat newcomer appears when prior raid members were excluded", excluded:visibleUnits().raid2 ~= nil)

    local cold = harness("GROUP", forever)
    cold:raid(1)
    cold.namesReady = false
    cold.api.create()
    cold:refresh()
    check(client .. " unresolved names leave native raid root available", cold.gf.anchorFrames.raid:IsVisible())
    cold.combat = true
    cold.namesReady = true
    cold:event("UNIT_NAME_UPDATE", "raid1")
    check(client .. " native name event can populate raid during combat", cold:visibleUnits().raid1 ~= nil)
end

for _, forever in ipairs({ false, true }) do
    local client = forever and "Forever" or "Retail"
    local h = harness("NONE", forever)
    local layout = h.db.raid.layout
    layout.sortByRole, layout.sortByClass, layout.sortMethod = true, true, "INDEX"
    layout.roleOrder, layout.classOrder = "HEALER,DAMAGER", "MAGE,DRUID"
    h:raid(3)
    h.roster[1].class = "DRUID"
    h.roster[3].role, h.roster[3].class = "HEALER", "PRIEST"
    h:event("ADDON_LOADED", "QUI")
    h:flushTimers()
    local function expectOrder(label, expected)
        local units = {}
        for i = 1, #h.roster do
            local child = h.gf.headers.raid:GetAttribute("child" .. i)
            units[i] = child and child:IsVisible() and child:GetAttribute("unit") or "hidden"
        end
        local actual = table.concat(units, ",")
        check(client .. " " .. label, actual == expected, actual)
    end
    expectOrder("initial refresh applies secondary class order", "raid3,raid2,raid1")

    h.combat = true
    h.roster[4] = { name = "Member4", group = 1, class = "MAGE", role = "DAMAGER" }
    h:event("GROUP_ROSTER_UPDATE")
    -- Roster work is coalesced until the next rendered frame.
    for _, frame in ipairs(h.widgets) do
        if frame:IsVisible() and frame.scripts.OnUpdate then frame.scripts.OnUpdate(frame, 1 / 60) end
    end
    h:flushTimers()
    expectOrder("combat join retains native role order", "raid3,raid1,raid2,raid4")
    h.combat = false
    h:event("PLAYER_REGEN_ENABLED")
    h:flushTimers()
    expectOrder("regen restores secondary class order", "raid3,raid2,raid4,raid1")
end

if failures > 0 then error(failures .. " allocation/layout/login regression(s)") end
print("PASS groupframes_raid_allocation_test")
