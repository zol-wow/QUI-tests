-- Run with Lua 5.1 from the repository root. All roster, timer and chat calls are local mocks.
local harness = dofile("tools/_addon_env.lua")
local ns = harness.LoadCore()
local secret = harness.MakeSecret()
local defaults = ns.defaults.char.groupFrameNicknames
assert(defaults.share == false and defaults.showShared == false and defaults.personal == "" and defaults.overrides == "")
assert(ns.defaults.profile.quiGroupFrames.groupFrameNicknames == nil, "profiles must not carry consent")

local time, channel, count, locked = 10, "PARTY", 3, false
local sent, prefix, ticker, registered = {}, nil, nil, {}
local settings = ns.Helpers.DeepCopy(defaults)
local player = {name = "Self", realm = "Home", id = "1"}
local localPeer = {name = "Aria", realm = "Home", id = "2"}
local remotePeer = {name = "Aria", realm = "Away", id = "3"}
local units = {player = player, party1 = localPeer, party2 = remotePeer}
local gui = {db = {profile = {quiGroupFrames = {enabled = true}}, char = {groupFrameNicknames = settings}}}
local frame = {}
function frame:RegisterEvent(event) registered[event] = true end
function frame:UnregisterAllEvents() registered = {} end
function frame:SetScript(key, fn) self[key] = fn end
local function fire(event, ...)
    if registered[event] then frame:OnEvent(event, ...) end
end
local function message(sender, text, route)
    fire("CHAT_MSG_ADDON", prefix, text, route or channel, sender)
end
local function tick(seconds)
    time = time + seconds
    if ticker and not ticker.cancelled then ticker.callback() end
end

local gf = {initialized = true, unitFrameMap = {}}
function gf:IsEnabled() return gui.db.profile.quiGroupFrames.enabled end
function gf.GetFrameUnit(f) return f.unit end
ns.QUI_GroupFrames = gf
ns.Client = {isForever = false}
local display = {showName = true, maxNameLength = 16}
local function button(unit)
    local text = {writes = 0}
    function text:SetText(value) self.value, self.writes = value, self.writes + 1 end
    local f = {nameText = text, unit = unit, _isRaid = unit:match("^raid") ~= nil}
    function f:SetAttribute() error("display labels must never modify secure attributes") end
    gf.unitFrameMap[unit] = {f}
    return text
end

local selfLabel, localLabel, remoteLabel = button("player"), button("party1"), button("party2")
_G.UnitName = function(unit)
    local u = units[unit]
    if u then return u.name, u.realm end
end
local env = setmetatable({
    QUI = gui,
    QUI_GF = gf,
    Helpers = ns.Helpers,
    IsSecretValue = issecretvalue,
    GetNameSettings = function() return display end,
    GetNormalizedRealmName = function() return "Home" end,
    UnitIsPlayer = function(unit) return units[unit] and not units[unit].npc end,
    UnitExists = function(unit) return units[unit] ~= nil end,
    UnitGUID = function(unit) return units[unit] and units[unit].id end,
    UnitIsConnected = function(unit) return units[unit] and not units[unit].offline end,
    UnitIsUnit = function(a,b) return units[a] == units[b] end,
    UnitFullName = function(unit)
        local name, realm = UnitName(unit)
        if realm == "Home" then return name, "" end
        return name, realm
    end,
    UnitNameUnmodified = function(unit) return units[unit].name, units[unit].surname end,
    Constants = {CharacterNameSeparatorConsts = {CHARACTERNAME_SURNAME_SEPARATOR = " "}},
    CreateFrame = function() return frame end,
    LE_PARTY_CATEGORY_INSTANCE = 2,
    IsInGroup = function(category) return channel ~= nil and (not category or channel == "INSTANCE_CHAT") end,
    IsInRaid = function() return channel == "RAID" end,
    GetNumGroupMembers = function() return count end,
    GetTime = function() return time end,
    C_Timer = { NewTicker = function(_, callback)
        ticker = {callback = callback, Cancel = function(self) self.cancelled = true end}
        return ticker
    end },
    C_ChatInfo = {
        InChatMessagingLockdown = function() return locked end,
        RegisterAddonMessagePrefix = function(key) prefix = key return 0 end,
        SendAddonMessage = function(key, payload, route, target)
            assert(settings.share and gf:IsEnabled() and route == channel and not locked and target == nil)
            assert(payload == "1:" .. settings.personal, "only the local personal nickname may be published")
            sent[#sent + 1] = {key, payload, route}
            return 0
        end,
    },
    Enum = {SendAddonMessageResult = {Success = 0}, RegisterAddonMessagePrefixResult = {Success = 0, DuplicatePrefix = 1}},
}, {__index = _G})
env._G = env
local function loadModule(path) setfenv(assert(loadfile(path)), env)("QUI", ns) end
loadModule("core/group_frame_nicknames.lua")
local source = assert(io.open("QUI_GroupFrames/groupframes/groupframes.lua", "r"))
local code = source:read("*a")
source:close()
local start = assert(code:find("local function UpdateName(frame)", 1, true))
local stop = assert(code:find("local function UpdateAbsorbs(", start, true))
setfenv(assert(loadstring(code:sub(start, stop - 1))), env)()
loadModule("QUI_GroupFrames/groupframes/groupframes_nicknames.lua")
local names, comm = ns.QUI_GroupFrameNicknames, gf.Nicknames
local function configure() comm.Configure() end

configure()
assert(not next(registered) and not prefix and not ticker and #sent == 0)
assert(not comm.ForUnit("party1"))
assert(names.Validate("Éloïse") and names.Validate("夜空") and names.Validate("Таня"))
assert(names.Validate(string.rep("𠀀", 16)) and not names.Validate(string.rep("𠀀", 17)))
settings.personal = "夜空"
configure()
assert(selfLabel.value == "夜空" and #sent == 0 and not ticker)
assert(names.Preview("Sample", true, 1) == "夜" and names.Preview("Sample", false, 1) == "S")
count = 2
settings.share, settings.overrides = true, "Aria=Private"
configure()
assert(not registered.CHAT_MSG_ADDON and not prefix, "publishing must work without receiving")
assert(localLabel.value == "Private" and #sent == 1 and sent[1][2] == "1:夜空")
local publishedPrefix = sent[1][1]
count = 3
settings.share, settings.overrides = false, ""
configure()
tick(6)
assert(#sent == 1 and localLabel.value == "Aria")
sent = {}
settings.showShared = true
configure()
assert(registered.CHAT_MSG_ADDON and prefix and #sent == 0)
assert(publishedPrefix == prefix, "send-only messages must use the registered receiver prefix")
for _, bad in ipairs({"", " ", " x", "x ", "a  b", "---", "a\0b", "a\nb", "a\tb", "|cff00ff00X|r",
    "|Hlink|hX|h", "|T1:2|t", "Name=Other", "Name:Other", "A,B", "{rt1}", "a\194\133b", "x\226\128\174",
    "x\226\128\139", "x\239\187\191", "\128", "\192\175", "\225\128", "\224\128\128", "\237\160\128",
    "\240\128\128\128", "\244\144\128\128", "\245\128\128\128", string.rep("a",17), string.rep("x",1000)}) do
    assert(not names.Validate(bad), "invalid nickname accepted")
    message("Aria-Away", "1:" .. bad)
    assert(not comm.ForUnit("party2"))
end
assert(not names.Validate(secret) and not names.ParseOverrides("Aria=Bad|r"))
assert(names.ParseOverrides("Aria-Other Realm=Friend")["aria-otherrealm"] == "Friend")
assert(names.ParseOverrides("Aria-Azjol-Nerub=Friend")["aria-azjolnerub"] == "Friend")
assert(names.ParseOverrides("Aria-Quel'Thalas=Friend")["aria-quelthalas"] == "Friend")
assert(not names.ParseOverrides("Aria=Friend,") and not names.ParseOverrides("Aria=Friend=A"))
message("Aria-Away", "2:Invalid")
message("Aria-Away", "1:Bad", "WHISPER")
message("Aria-Away", "1:Bad", "RAID")
message("Aria-Away", "1:Bad", "GUILD")
message("Aria-Elsewhere", "1:Bad")
message("Self-Home", "1:Bad")
message("Aria", "1:Ambiguous")
message(secret, "1:Bad")
message("Aria-Away", secret)
fire("CHAT_MSG_ADDON", "Wrong", "1:Bad", channel, "Aria-Away")
assert(not comm.ForUnit("party1") and not comm.ForUnit("party2") and selfLabel.value == "夜空")
message("Aria-Away", "1:Guest")
message("Aria-Home", "1:Friend")
assert(localLabel.value == "Friend" and remoteLabel.value == "Guest" and #sent == 0)
tick(4.95)
message("Aria-Home", "1:Updated")
assert(localLabel.value == "Updated", "a correction just under five seconds later must not be dropped")
message("Aria-Away", "1:Guest")
local before = remoteLabel.writes
message("Aria-Away", "1:Flood")
tick(6)
message("Aria-Away", "1:Guest")
assert(remoteLabel.writes == before and comm.ForUnit("party2") == "Guest")
localPeer.realm = nil
fire("GROUP_ROSTER_UPDATE")
assert(comm.ForUnit("party1") == "Updated")
localPeer.realm = "Home"
settings.overrides = "aria=Neighbor, Aria-Away=Keeper"
configure()
assert(localLabel.value == "Neighbor" and remoteLabel.value == "Keeper")
settings.overrides = "Aria=Neighbor"
configure()
assert(localLabel.value == "Neighbor" and remoteLabel.value == "Guest")
settings.overrides = ""
settings.showShared = false
configure()
assert(remoteLabel.value == "Aria" and not registered.CHAT_MSG_ADDON)
settings.showShared = true
configure()
assert(not comm.ForUnit("party2"), "toggling receive must discard cached labels")
message("Aria-Away", "1:Guest")
gui.db.profile = {quiGroupFrames = {enabled = true}}
configure()
assert(remoteLabel.value == "Aria", "profile swaps clear peer state")
message("Aria-Away", "1:Guest")
remotePeer.id = secret
assert(not comm.ForUnit("party2"))
remotePeer.id = "4"
assert(not comm.ForUnit("party2"), "a recycled token must not inherit the previous identity")
tick(6)
message("Aria-Away", "1:Stale")
assert(not comm.ForUnit("party2"))
fire("GROUP_ROSTER_UPDATE")
assert(remoteLabel.value == "Aria")
message("Aria-Away", "1:Fresh")
assert(remoteLabel.value == "Fresh")
remotePeer.offline = true
fire("UNIT_CONNECTION", "party2")
assert(remoteLabel.value == "Aria")
remotePeer.offline = nil
fire("UNIT_CONNECTION", "party2")
message("Aria-Away", "1:Fresh")
locked = true
tick(181)
assert(remoteLabel.value == "Aria" and #sent == 0, "locked chat must not extend consent")
locked = false

settings.showShared, settings.share = false, true
configure()
assert(#sent == 1 and sent[1][1] == prefix and sent[1][3] == "PARTY" and not registered.CHAT_MSG_ADDON)
for _ = 1, 10 do fire("GROUP_ROSTER_UPDATE") end
tick(6)
assert(#sent == 1)
settings.personal = "Next"
configure()
settings.personal = "Last"
configure()
assert(#sent == 2 and sent[2][2] == "1:Next")
settings.share = false
configure()
tick(100)
assert(#sent == 2, "withdrawn consent must cancel pending sends")
settings.share = true
settings.personal = "|cffff0000Bad"
configure()
assert(#sent == 2)
settings.personal = "Local"
channel = nil
configure()
assert(#sent == 2, "never send while solo")
locked, channel = true, "INSTANCE_CHAT"
fire("GROUP_ROSTER_UPDATE")
tick(6)
assert(#sent == 2)
locked = false
tick(6)
assert(#sent == 3 and sent[3][3] == "INSTANCE_CHAT")
channel = "RAID"
units.raid1, units.raid2, units.raid3 = player, remotePeer, localPeer
units.party1, units.party2 = nil, nil
gf.unitFrameMap = {}
local raidSelf, raidPeer = button("raid1"), button("raid2")
settings.showShared = true
configure()
tick(6)
assert(#sent == 4 and sent[4][3] == "RAID" and raidSelf.value == "Local")
message("Aria-Away", "1:Héloïse")
assert(raidPeer.value == "Héloïse")
display.maxNameLength = 2
gf:RefreshNameText()
assert(raidPeer.value == "Hé" and gf.unitFrameMap.raid2[1].unit == "raid2")
display.showName = false
gf:RefreshNameText()
assert(raidPeer.value == "")
display.showName, display.maxNameLength = true, 16
local getRealm = env.GetNormalizedRealmName
env.GetNormalizedRealmName = function() return nil end
message("Unknown", "1:Bad")
env.GetNormalizedRealmName = function() return secret end
message("Unknown", "1:Bad")
env.GetNormalizedRealmName = getRealm
ns.Client.isForever = true
env.RegionalUniqueNamesEnabled = function() return false end
local withSurname = env.UnitNameUnmodified
env.UnitNameUnmodified = UnitName
channel = nil
fire("GROUP_ROSTER_UPDATE")
assert(raidPeer.value == "Aria" and ticker.cancelled)
channel = "RAID"
fire("GROUP_ROSTER_UPDATE")
message("Aria Away-Away", "1:Bad")
assert(not comm.ForUnit("raid2"))
message("Aria-Away", "1:Again")
assert(raidPeer.value == "Again", "a realm must not double as a surname")
env.RegionalUniqueNamesEnabled = function() return true end
remotePeer.surname, localPeer.surname = "Moon", "Sun"
env.UnitNameUnmodified, env.UnitFullName = withSurname, withSurname
fire("GROUP_ROSTER_UPDATE")
env.GetNormalizedRealmName = function() error("regional names need no realm") end
message("Aria", "1:Bad")
assert(raidPeer.value == "Aria")
message("Aria Moon", "1:Region")
assert(raidPeer.value == "Region", "region-wide identities must include the surname exactly once")
remotePeer.surname = secret
assert(not comm.ForUnit("raid2"))
remotePeer.surname = "Moon"
env.GetNormalizedRealmName = getRealm
comm.Disable()
assert(raidPeer.value == "Aria" and not next(registered) and ticker.cancelled)
tick(180)
assert(#sent == 4)

-- Exercise both pages through the serialized search entries, which have no
-- access to the page's original callbacks.
local function testSearchFields()
    local file = assert(io.open("tools/generate_search_cache.lua", "r"))
    local source = file:read("*a")
    file:close()
    local cut = assert(source:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
    local ns = assert((loadstring or load)(source:sub(1, cut - 1) .. "\nreturn ns"))()
    local GUI = _G.QUI.GUI
    _G.QUI.db.global = {}
    assert(loadfile("core/group_frame_nicknames.lua"))("QUI", ns)
    local values = {personal = "Local", overrides = "Aria=Friend"}
    _G.QUI.db.char = {groupFrameNicknames = values}
    local parent = CreateFrame("Frame")
    assert(loadfile("core/pack.lua"))("QUI", ns)
    assert(loadfile("QUI_Options/search_cache.lua"))("QUI_Options", ns)
    local index
    for i, key in ipairs(ns.QUI_SearchCacheSchema.settings) do
        if key == "widgetDescriptor" then index = i end
    end
    local seen = {}
    local function searchField(descriptor, bad, good)
        local key = descriptor.dbKey
        seen[descriptor.providerKey .. "." .. key] = true
        local field = assert(GUI:CreateSearchWidgetFromDescriptor(parent, {widgetDescriptor = descriptor, label = key}))
        local previous = values[key]
        field:SetValue(bad)
        assert(values[key] == previous and field:GetValue() == previous)
        field:SetValue(good)
        assert(values[key] == good and field:GetValue() == good)
        field:SetValue("")
        assert(values[key] == "")
        values[key] = bad
        assert(field:GetValue() == "", "invalid saved text must not be rendered")
        values[key] = previous
    end
    for _, row in ipairs(ns.Unpack(ns.QUI_SearchCachePacked, "@QUI_Options/search_cache.lua").settings) do
        local entry = row[index]
        if entry and entry.kind == "editbox" and entry.dbPath == "char.groupFrameNicknames" then
            if entry.dbKey == "personal" then
                searchField(entry, "|cff00ff00Bad|r", "Friend")
            elseif entry.dbKey == "overrides" then
                searchField(entry, "Aria=Friend,", "Aria-Away=Buddy")
            end
        end
    end
    for _, provider in ipairs({ "partyFrames", "raidFrames" }) do
        assert(seen[provider .. ".personal"] and seen[provider .. ".overrides"])
    end
end
testSearchFields()
print("OK: groupframes_nickname_sharing_test")
