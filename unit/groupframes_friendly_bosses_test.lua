-- Run with Lua 5.1 from the project root. Drive the pinned visibility manager
-- with simulated encounter reactions and the real click-cast registration path.
local source = "QUI_GroupFrames/groupframes/"
local function noop() end
local function wipe(t) for k in pairs(t) do t[k] = nil end end
local function forbidden() error("unexpected unit-state read or restricted execution") end
local function secret()
    return setmetatable({}, { __tostring = forbidden, __lt = forbidden, __le = forbidden, __mul = forbidden })
end

local function run(forever)
    local env = setmetatable({}, { __index = _G })
    env._G = env
    local ns = { Client = { restrictedExecutionUnavailable = forever }, L = { ["Friendly NPC"] = "Sample" } }
    local queue = dofile("tools/_combat_queue.lua")(ns, { env = env, createFrame = false })
    local function loadModule(path) setfenv(assert(loadfile(path)), env)("QUI", ns) end
    loadModule("core/defaults.lua")
    local db = ns.defaults.profile.quiGroupFrames
    local cfg = assert(db.friendlyBosses)
    assert(cfg.enabled == false)
    local ccdb = { enabled = true, _migratedFromProfile = true, bindings = {
        { button = "LeftButton", modifiers = "shift", spell = "Heal", friend = true },
    } }
    env.QUI = { db = { char = { clickCast = ccdb }, profile = { quiGroupFrames = db } } }
    env.table = setmetatable({ wipe = wipe }, { __index = table })
    env.wipe, env.strmatch = wipe, string.match
    env.GameTooltip_Hide = noop
    env.ClickCastFrames = {}
    env.CurveConstants = { ScaleTo100 = {} }
    local units, frames = {}, {}
    local combat, driving = false, false
    env.InCombatLockdown = function() return combat end
    env.UnitExists, env.UnitIsFriend, env.UnitCanAssist = forbidden, forbidden, forbidden
    env.UnitIsDeadOrGhost, env.UnitCanAttack = forbidden, forbidden
    env.UnitName = function(unit) return units[unit].name, "Realm" end
    env.UnitHealthPercent = function(unit, predicted, scale)
        assert(predicted and scale == env.CurveConstants.ScaleTo100)
        return units[unit].health
    end
    env.SecureHandlerWrapScript = forever and forbidden or noop
    env.SecureCmdOptionParse = function(condition)
        if condition == "[@mouseover,exists] true; false" then return "false" end
        local unit = assert(condition:match("^%[@(boss%d+),exists,help,nodead%] show; hide$"), condition)
        local data = units[unit]
        return data and data.help and not data.dead and "show" or "hide"
    end
    local Frame = {}
    Frame.__index = Frame
    function env.CreateFrame(kind, name, parent, template)
        assert(not combat, "unexpected frame creation in combat")
        local f = setmetatable({ kind = kind, parent = parent, name = name, template = template,
            attrs = {}, scripts = {}, events = {}, children = {}, shown = true }, Frame)
        frames[#frames + 1] = f
        if name then env[name] = f end
        if parent then parent.children[#parent.children + 1] = f end
        return f
    end
    function Frame:GetName() return self.name end
    function Frame:GetWidth() return self.width or 1600 end
    function Frame:GetAttribute(key) return self.attrs[key] end
    function Frame:SetAttribute(key, value)
        assert(not combat or (driving and key == "statehidden"))
        self.attrs[key] = value
        if self.scripts.OnAttributeChanged then self.scripts.OnAttributeChanged(self, key, value) end
    end
    function Frame:SetScript(key, fn) self.scripts[key] = fn end
    function Frame:HookScript(key, fn) self.scripts[key] = fn end
    function Frame:SetSize(w, h) assert(not combat); self.width, self.height = w, h end
    function Frame:SetPoint(...) assert(not combat); self.point = {...} end
    function Frame:ClearAllPoints() assert(not combat); self.point = nil end
    function Frame:RegisterForClicks(click) assert(not combat); self.click = click end
    function Frame:CreateFontString() return env.CreateFrame("FontString", nil, self) end
    function Frame:SetText(text) self.text = text end
    function Frame:SetFormattedText(fmt, value) assert(fmt == "%.0f%%"); self.percent = value end
    function Frame:SetValue(value) self.value = value end
    function Frame:EnableMouse(value) self.mouse = value end
    function Frame:SetStatusBarColor(r, g, b) self.color = {r, g, b} end
    function Frame:RegisterUnitEvent(event, unit) self.events[event] = unit end
    function Frame:RegisterEvent(event) self.events[event] = true end
    function Frame:UnregisterEvent(event) self.events[event] = nil end
    function Frame:UnregisterAllEvents() wipe(self.events) end
    for _, key in ipairs({"SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "SetClampedToScreen",
        "SetFrameStrata", "GetStatusBarTexture", "SetMinMaxValues", "SetJustifyH", "SetWordWrap"}) do
        Frame[key] = noop
    end
    local function notify(frame, key)
        if frame.scripts[key] then frame.scripts[key](frame) end
        for _, child in ipairs(frame.children) do if child.shown then notify(child, key) end end
    end
    function Frame:SetShown(value)
        if self.template and self.template:find("Secure") then assert(not combat or driving) end
        if self.shown == value then return end
        self.shown = value
        local wasDriving = driving
        driving = false
        notify(self, value and "OnShow" or "OnHide")
        driving = wasDriving
    end
    function Frame:Show() self:SetShown(true) end
    function Frame:Hide() self:SetShown(false) end
    env.UIParent = env.CreateFrame("Frame")
    local function fire(event, unit)
        for _, f in ipairs(frames) do
            local watch = f.events[event]
            if watch and (watch == true or watch == unit) then f.scripts.OnEvent(f, event, unit) end
        end
    end
    local function tick()
        local manager = env.SecureStateDriverManager
        driving = true
        manager.scripts.OnUpdate(manager, 1)
        driving = false
    end
    ns.Helpers = {
        CreateDBGetter = function(key) return function() return env.QUI.db.profile[key] end end,
        CreateStateTable = function() return {} end,
        ApplyFontWithFallback = function(text, _, size) text.size = size end,
        ApplyBarStyle = noop,
    }
    loadModule("core/safecall.lua")
    local gf = { headers = {}, allFrames = {}, unitFrameMap = {} }
    ns.QUI_GroupFrames = gf
    local ordinaryBoss = env.CreateFrame("Button", nil, env.UIParent, "SecureUnitButtonTemplate")
    ordinaryBoss:SetAttribute("unit", "boss1")
    ns.QUI_UnitFrames = { frames = { boss1 = ordinaryBoss } }
    ccdb.unitFrames = { boss = false }
    local path = forever and "tests/clients/forever/framexml/" or "tests/framexml/"
    loadModule(path .. "Interface/AddOns/Blizzard_RestrictedAddOnEnvironment/SecureStateDriver.lua")
    loadModule("core/group_frame_chrome.lua")
    loadModule(source .. "groupframes_friendly_bosses.lua")
    loadModule(source .. "groupframes_clickcast.lua")
    loadModule(source .. "settings/group_frames_preview_driver.lua")
    local bosses, cc = ns.QUI_GroupFrameFriendlyBosses, ns.QUI_GroupFrameClickCast
    local originalCount = #frames
    db.enabled = true
    bosses:Configure()
    db.enabled, cfg.enabled = false, true
    bosses:Configure()
    assert(#frames == originalCount and not bosses.buttons, "both switches must be enabled")
    db.enabled = true
    db.friendlyBosses = nil
    bosses:Configure()
    assert(not bosses.buttons, "older profiles must opt in")
    db.friendlyBosses = cfg
    combat = true
    bosses:Configure()
    assert(not bosses.buttons)
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    queue.CombatEnd()
    local buttons = assert(bosses.buttons)
    assert(#buttons == 5)
    cc:Initialize()
    cc:RegisterAllFrames()
    local function checkBinding(button)
        assert(button.attrs["*type1"] == "target" and button.attrs["*type2"] == "togglemenu")
        local proxy = assert(button.attrs["shift-clickbutton1"])
        assert(proxy.attrs["useparent-unit"] and proxy.parent == button)
        assert(proxy.attrs["shift-helpbutton1"] == "friend1" and proxy.attrs["shift-macrotext-friend1"] == "/cast [@mouseover] Heal")
    end
    for i, button in ipairs(buttons) do
        assert(button.attrs.unit == "boss" .. i and not button.shown and env.ClickCastFrames[button])
        assert(button.template:find("SecureUnitButtonTemplate") and button.template:find("PingableUnitFrameTemplate"))
        checkBinding(button)
    end
    ccdb.enabled = false
    cc:RefreshBindings()
    assert(not buttons[3].attrs["shift-clickbutton1"] and buttons[3].attrs["*type1"] == "target")
    ccdb.enabled = true
    cc:RefreshBindings()
    checkBinding(buttons[3])
    assert(ordinaryBoss.shown and not ordinaryBoss.attrs["clickcast-active"] and not env.ClickCastFrames[ordinaryBoss])
    assert(not next(gf.allFrames) and not next(gf.unitFrameMap) and not next(gf.headers))

    local preview = ns.QUI_GroupFramesPreview
    local toggle = env.CreateFrame("Frame")
    toggle:SetValue(true)
    preview.SetFriendlyBossPreview(toggle, cfg)
    local sample = assert(preview._state.bossSample)
    assert(sample.shown and #sample.slots == #buttons)
    assert(sample.point[4] == buttons[1].parent.point[4] and sample.point[5] == buttons[1].parent.point[5])
    for i, slot in ipairs(sample.slots) do
        assert(slot.point[5] == -(i - 1) * 38 and slot.point[5] == buttons[i].point[5])
        assert(slot.kind == "Frame" and not slot.mouse and not slot.attrs.unit and not env.ClickCastFrames[slot])
        assert(slot.healthBar.nameText.text == "Sample " .. i and slot.healthBar.value == 100 - i * 12)
    end
    combat = true
    fire("PLAYER_REGEN_DISABLED")
    assert(not toggle.value and not sample.shown)
    toggle:SetValue(true)
    preview.SetFriendlyBossPreview(toggle, cfg)
    assert(not toggle.value and not sample.shown, "combat blocks preview")
    units.boss1 = {help = false}
    units.boss2 = {help = true, dead = true}
    units.boss3 = {help = true, name = secret(), health = secret()}
    tick()
    assert(not buttons[1].shown and not buttons[2].shown and buttons[3].shown and not buttons[4].shown)
    local bar = buttons[3].healthBar
    assert(bar.nameText.text == units.boss3.name and bar.value == units.boss3.health)
    assert(bar.healthText.percent == bar.value and bar.events.UNIT_HEALTH == "boss3")
    units.boss3.health = secret()
    fire("UNIT_HEALTH", "boss3")
    assert(bar.value == units.boss3.health and bar.healthText.percent == bar.value)
    units.boss3 = {help = true, name = "Replacement", health = 25}
    fire("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
    assert(bar.nameText.text == "Replacement" and bar.value == 25)
    units.boss3.name = "Renamed"
    fire("UNIT_NAME_UPDATE", "boss3")
    assert(bar.nameText.text == "Renamed")
    units.boss3.help = false
    units.boss1 = {help = true, name = "Ally", health = 90}
    tick()
    assert(not buttons[3].shown and not next(bar.events) and buttons[1].shown)
    units.boss1 = nil
    tick()
    assert(not buttons[1].shown)
    cfg.width, cfg.height, cfg.spacing, cfg.growDirection = 150, 25, 4, "LEFT"
    cfg.position = {offsetX = 71, offsetY = -30}
    bosses:Teardown()
    bosses:Configure()
    assert(buttons[1].width == 180)
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    queue.CombatEnd()
    assert(buttons[1].width == 150 and buttons[1].point[4] == 4 * 154 and buttons[5].point[4] == 0)
    assert(buttons[1].parent.point[4] == 71 and buttons[1].parent.point[5] == -30)
    assert(buttons[1].parent.width == 766 and buttons[1].parent.height == 25)
    combat = true
    units.boss5 = {help = true, name = "Ally", health = 34}
    tick()
    bosses:Teardown()
    assert(buttons[5].shown and bosses.buttons == buttons)
    combat = false
    fire("PLAYER_REGEN_ENABLED")
    queue.CombatEnd()
    tick()
    assert(not bosses.buttons and not next(env.ClickCastFrames))
    for _, button in ipairs(buttons) do
        assert(not button.shown and not button.attrs["clickcast-active"] and not next(button.healthBar.events))
        assert(not button.attrs["shift-clickbutton1"], "teardown must release the click proxy before a refresh")
    end
    cc:RefreshBindings()
    assert(not next(env.ClickCastFrames), "refresh must not register retired boss buttons")
    bosses:Configure()
    assert(bosses.buttons == buttons and buttons[5].shown)
    checkBinding(buttons[5])
    cfg.enabled = false
    bosses:Configure()
    assert(not bosses.buttons and not buttons[5].shown)
    cfg.enabled = true
    bosses:Configure()
    db.enabled = false
    bosses:Configure()
    assert(not bosses.buttons and not buttons[5].shown)
    assert(ordinaryBoss.shown and ordinaryBoss.attrs.unit == "boss1")
end

run(false)
run(true)

-- General owns the shared settings. Layout controls whether a selective import
-- also moves the saved position.
local harness = dofile("tools/_addon_env.lua").LoadHarness({
    QUI_DB = {
        profileKeys = { ["TestChar - TestRealm"] = "Before" },
        profiles = {
            Before = { quiGroupFrames = { enabled = true, party = {} } },
            Source = { quiGroupFrames = {
                enabled = true,
                friendlyBosses = { enabled = true, width = 199, position = { offsetX = 77 } },
            } },
        },
    },
}, { noSeed = true })
local function config() return harness.db.profile.quiGroupFrames.friendlyBosses end
local core = harness.QUICore
assert(config().enabled == false and config().width == 180)
assert(core:CopyProfileSelection("Source", { "groupFramesRaid" }))
assert(not config().enabled)
assert(core:CopyProfileSelection("Source", { "groupFramesParty" }))
assert(not config().enabled)
assert(core:CopyProfileSelection("Source", { "groupFramesGeneral" }))
assert(config().enabled and config().width == 199 and config().position.offsetX == -280)
assert(core:CopyProfileSelection("Source", { "groupFramesGeneral", "layout" }))
assert(config().position.offsetX == 77)

print("OK: friendly boss frames on both clients and selective profile imports")
