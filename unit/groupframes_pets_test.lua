-- Load each client's real secure pet header and state driver. Only the frame
-- primitives and the roster are fakes, so token assignment, layout, visibility
-- and re-use of the same button are exercised through FrameXML.
local function noop() end
local function identity(v) return v end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
table.wipe, strmatch = wipe, string.match
_G.string = setmetatable({ trim = identity }, { __index = string })
scrub, GetFrameHandle, GetPartyAssignment = identity, identity, noop
function strsplit(sep, str)
    local result = {}
    for value in str:gmatch("[^" .. sep .. "]+") do result[#result + 1] = value end
    return unpack(result)
end

local function exercise(client)
    local inRaid, size, combat = false, 1, false
    local units, frames = {}, {}
    local function guard()
        if not combat then return end
        local caller = debug.getinfo(3, "S").source
        assert(caller:find("/Blizzard_RestrictedAddOnEnvironment/", 1, true), "protected write by " .. caller)
    end
    function InCombatLockdown() return combat end
    function IsInRaid() return inRaid end
    function IsInGroup() return size > 1 end
    function GetNumGroupMembers() return size end
    function GetNumSubgroupMembers() return math.min(size - 1, 4) end
    function GetRaidRosterInfo(i) return "Member" .. i, 0, math.ceil(i / 5), 80, "", "HUNTER" end
    function UnitExists(u) return units[u] ~= nil end
    UnitIsVisible = UnitExists
    function UnitName(u) return units[u].name, "" end
    function UnitClass() return "Hunter", "HUNTER" end
    function UnitGroupRolesAssigned() return "DAMAGER" end
    function UnitIsDeadOrGhost(u) return units[u].dead end
    CurveConstants = { ScaleTo100 = {} }
    function UnitHealthPercent(u, predicted, curve)
        assert(predicted and curve == CurveConstants.ScaleTo100)
        return units[u].hp
    end
    function SecureButton_GetUnit(f) return f:GetAttribute("unit") end
    function SecureCmdOptionParse(condition)
        local yes, no = condition:match("^%[group:raid%] (%a+); (%a+)$")
        return inRaid and yes or no
    end
    SecureHandlerWrapScript = noop

    local frame = {}
    frame.__index = frame
    function frame:SetScript(key, fn) self.scripts[key] = fn end
    function frame:HookScript(key, fn)
        local prev = self.scripts[key]
        self.scripts[key] = function(...)
            if prev then prev(...) end
            fn(...)
        end
    end
    function frame:Fire(script, ...)
        local fn = self.scripts[script]
        if fn then fn(self, ...) end
    end
    function frame:SetParent(parent)
        guard()
        self.parent = parent
        if parent then parent.children[#parent.children + 1] = self end
    end
    function frame:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    function frame:Visibility()
        local visible = self:IsVisible()
        if visible == self.visible then return end
        self.visible = visible
        self:Fire(visible and "OnShow" or "OnHide")
        for _, child in ipairs(self.children) do child:Visibility() end
    end
    function frame:Show() guard() self.shown = true self:Visibility() end
    function frame:Hide() guard() self.shown = false self:Visibility() end
    function frame:GetAttribute(k) return self.attrs[k] end
    function frame:SetAttribute(k, v)
        guard()
        if self.attrs[k] == v and k ~= "setstate" then return end
        self.attrs[k] = v
        self:Fire("OnAttributeChanged", k, v)
    end
    function frame:RegisterEvent(e) self.events[e] = true end
    function frame:RegisterUnitEvent(e, unit) self.events[e] = unit end
    function frame:UnregisterEvent(e) self.events[e] = nil end
    function frame:UnregisterAllEvents() wipe(self.events) end
    function frame:GetName() return self.name end
    function frame:GetWidth() return self.w or 0 end
    function frame:GetHeight() return self.h or 0 end
    function frame:SetWidth(v) guard() self.w = v end
    function frame:SetHeight(v) guard() self.h = v end
    function frame:SetSize(w, h) guard() self.w, self.h = w, h end
    function frame:ClearAllPoints() guard() self.point = nil end
    function frame:SetPoint(...) guard() self.point = {...} end
    function frame:SetText(v) self.text = v end
    function frame:SetValue(v) self.value = v end
    function frame:CreateFontString() return CreateFrame("FontString", nil, self) end
    function frame:RegisterForClicks(...) guard() self.clicks = {...} end
    frame.SetBackdropColor, frame.SetBackdropBorderColor, frame.EnableMouse = noop, noop, noop
    frame.SetMinMaxValues, frame.SetStatusBarColor, frame.SetTextColor = noop, noop, noop
    frame.SetWordWrap, frame.SetJustifyH = noop, noop

    function CreateFrame(kind, name, parent, template)
        assert(not combat, "no new frame should be needed during combat")
        local petHeader = template == "SecureGroupPetHeaderTemplate"
        local f = setmetatable({kind = kind, template = template, name = name,
            shown = not petHeader, scripts = {}, attrs = {}, events = {}, children = {}}, frame)
        if name then _G[name] = f end
        frames[#frames + 1] = f
        f:SetParent(parent)
        f.visible = f:IsVisible()
        if petHeader then
            _G.SecureGroupPetHeader_OnLoad(f)
            f:SetScript("OnEvent", _G.SecureGroupPetHeader_OnEvent)
            f:SetScript("OnShow", _G.SecureGroupPetHeader_Update)
            f:SetScript("OnAttributeChanged", _G.SecureGroupPetHeader_OnAttributeChanged)
        end
        return f
    end
    local dir = client .. "framexml/Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/"
    assert(loadfile(dir .. "SecureGroupHeaders.lua"))()
    assert(loadfile(dir .. "SecureStateDriver.lua"))()
    local function fire(event, unit)
        for _, f in ipairs(frames) do
            local watch = f.events[event]
            if watch and (watch == true or watch == unit) and f ~= _G.QUI_ClickCastHeader then
                if f.template or f.kind == "StatusBar" or event == "PLAYER_REGEN_ENABLED" then
                    f:Fire("OnEvent", event, unit)
                end
            end
        end
        _G.SecureStateDriverManager:Fire("OnUpdate", 1)
    end

    local party, raid = {pets = {}, layout = {}}, {pets = {}}
    local gf = {headers = {}, anchorFrames = {party = CreateFrame("Frame"), raid = CreateFrame("Frame")}}
    function gf.GetVisualDB(isRaid) return isRaid and raid or party end
    local ns = { QUI_GroupFrames = gf,
        Client = {restrictedExecutionUnavailable = client ~= "tests/"},
        Helpers = {CreateStateTable = function() return {} end, ApplyFontWithFallback = noop, SafeValue = identity},
        QUI_GroupFrameChrome = {EnsureBackdrop = noop, GetCachedBackdrop = noop,
            FontPath = noop, FontOutline = noop, ApplyStatusBarTexture = noop},
    }
    ClickCastFrames = {}
    QUI = { db = { profile = {}, char = { clickCast = { enabled = true, bindings = {
        {button = "MiddleButton", actionType = "spell", spell = "Heal"},
    } } } } }
    local queue = dofile("tools/_combat_queue.lua")(ns, { createFrame = false })
    assert(loadfile("QUI_GroupFrames/groupframes/groupframes_pets.lua"))("QUI", ns)
    assert(loadfile("QUI_GroupFrames/groupframes/groupframes_clickcast.lua"))("QUI", ns)
    local pets, cc = ns.QUI_GroupFramePets, ns.QUI_GroupFrameClickCast
    local function configure(filter) pets:Configure(gf, false, filter or "1,2,3,4,5,6,7,8") end

    configure()
    assert(not next(pets.headers) and not next(ClickCastFrames))
    gf.anchorFrames.party:Hide()
    gf.anchorFrames.raid:Hide()
    party.pets = { enabled = true, width = 89, height = 13, anchorTo = "BOTTOM", anchorGap = 6 }
    raid.pets = { enabled = true, width = 65, height = 11, anchorTo = "RIGHT" }
    configure()
    cc:Initialize()
    cc:RegisterAllFrames()
    local p, r = pets.headers.party, pets.headers.raid
    assert(p[5] and not p[6] and r[40] and not r[41], "preallocation must work under hidden roots")
    assert(p.point[1] == "TOP" and p.point[5] == -6 and p[1].w == 89 and p[1].h == 13)
    assert(r.point[1] == "TOPLEFT" and r.point[4] == 2 and r[1].w == 65 and r[1].h == 11)
    assert(p[1].attrs["*type1"] == "target" and p[1].attrs["*type2"] == "togglemenu")
    assert(p[1].template:find("SecureUnitButtonTemplate", 1, true))
    assert(ClickCastFrames[r[40]] and r[40].attrs.type3 == "click" and r[40].attrs.clickbutton3.attrs["useparent-unit"])
    cc:RefreshBindings()
    assert(p[5].attrs.type3 == "click" and r[40].attrs.type3 == "click", "pet routing survives refresh")

    units.player = {name = "Self"}
    units.pet = {name = "Fox", hp = 72}
    gf.anchorFrames.party:Show()
    fire("GROUP_ROSTER_UPDATE")
    assert(not p[1]:IsVisible(), "solo disabled")
    party.layout.showSolo = true
    configure()
    fire("UNIT_PET", "player")
    local bar = p[1].healthBar
    assert(p[1]:IsVisible() and p[1].attrs.unit == "pet" and bar.nameText.text == "Fox" and bar.value == 72)

    combat, size = true, 5
    for i = 1, 4 do units["party" .. i] = {name = "Member" .. i} end
    units.partypet4 = {name = "Lion", hp = 54}
    fire("GROUP_ROSTER_UPDATE")
    assert(p[2].attrs.unit == "partypet4" and p[2].healthBar.value == 54)
    units.partypet4.hp = 34
    fire("UNIT_HEALTH", "partypet4")
    assert(p[2].healthBar.value == 34 and bar.value == 72)
    units.pet = {name = "Wolf", hp = 96}
    fire("UNIT_PET", "player")
    assert(bar.value == 96 and bar.nameText.text == "Wolf", "same token replacement")
    units.pet = nil
    fire("UNIT_PET", "player")
    assert(p[1].attrs.unit == "partypet4" and bar.events.UNIT_HEALTH == "partypet4")
    assert(not p[2]:IsVisible() and not next(p[2].healthBar.events) and p[2].healthBar.nameText.text == "")
    local pet = units.partypet4
    pet.dead = true
    fire("UNIT_FLAGS", "partypet4")
    assert(bar.value == 0)
    pet.dead, pet.hp, pet.name = false, {}, {}
    fire("UNIT_MAXHEALTH", "partypet4")
    assert(bar.value == pet.hp, "maximum health changes must repaint immediately")
    fire("UNIT_NAME_UPDATE", "partypet4")
    assert(bar.value == pet.hp and bar.nameText.text == pet.name, "opaque values must reach the sinks unmodified")

    inRaid, size = true, 40
    for i = 1, size do units["raidpet" .. i] = {name = "Companion" .. i, hp = i} end
    fire("GROUP_ROSTER_UPDATE")
    assert(not p:IsVisible() and not next(bar.events))
    combat = false
    gf.anchorFrames.raid:Show()
    fire("GROUP_ROSTER_UPDATE")
    assert(r[40].attrs.unit == "raidpet40" and r[40].healthBar.value == 40)
    raid.pets = { enabled = true, width = 76, height = 12, anchorTo = "LEFT" }
    party.pets.enabled = false
    configure("1,2,3,4")
    fire("GROUP_ROSTER_UPDATE")
    assert(r.point[1] == "TOPRIGHT" and r.point[4] == -2 and r[1].w == 76)
    assert(r[20]:IsVisible() and not r[21]:IsVisible() and not next(r[21].healthBar.events))
    cc:RefreshBindings()
    assert(not pets.headers.party and not ClickCastFrames[p[1]] and not p[1].attrs.type3)
    assert(not _G.UnitWatchRegistered(p[1]) and not next(p.events))

    combat = true
    raid.pets.width = 92
    configure()
    assert(r[1].w == 76, "combat must not resize secure buttons")
    combat = false
    queue.CombatEnd()
    fire("PLAYER_REGEN_ENABLED")
    assert(r[1].w == 92 and r[40]:IsVisible(), "deferred configuration applies the new size and group filter")

    combat = true
    configure()
    pets:Teardown()
    assert(r[1]:IsVisible(), "protected removal waits for combat to end")
    combat = false
    queue.CombatEnd()
    fire("PLAYER_REGEN_ENABLED")
    assert(not next(pets.headers) and not next(ClickCastFrames))
    assert(not r:IsVisible() and not next(r[1].healthBar.events) and not r[1].attrs.type3)
    assert(not _G.UnitWatchRegistered(r[1]) and not next(r.events))
    configure()
    fire("GROUP_ROSTER_UPDATE")
    assert(pets.headers.raid == r and r[40]:IsVisible() and r[40].attrs.type3 == "click")
    pets:Teardown()
end

exercise("tests/")
exercise("tests/clients/forever/")
print("PASS groupframes_pets_test")
