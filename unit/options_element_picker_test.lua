-- Exercise live-region mappings against real settings pages, including repeated
-- labels, cached variants, and initially collapsed aura elements.
local file = assert(io.open("tools/generate_search_cache.lua", "rb"))
local source = file:read("*a")
file:close()
local cut = assert(source:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
local ns = assert(loadstring(source:sub(1, cut - 1) .. "\nreturn ns"))()
local GUI = QUI.GUI
local picker = assert(GUI.ElementPicker)
for _, path in ipairs({
    "QUI_Options/search_cache.lua", "core/aura_glue.lua", "QUI_CDM/cdm/cdm_shared.lua",
    "QUI_ActionBars/actionbars/actionbars_env.lua", "QUI_ActionBars/actionbars/actionbars.lua",
    "QUI_ActionBars/actionbars/actionbars_helpers.lua", "QUI_ActionBars/actionbars/actionbars_per_bar_builders.lua",
}) do
    assert(loadfile(path))("QUI", ns)
end
local function Copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, child in pairs(value) do result[key] = Copy(child) end
    return result
end
local profile = QUI.QUICore.db.profile
for key, value in pairs(ns.defaults.profile) do profile[key] = Copy(value) end
profile.general.optionsMotion = false
for _, unit in pairs(profile.quiUnitFrames) do
    if type(unit) == "table" and unit.castbar then
        unit.castbar.empoweredStageColors = unit.castbar.empoweredStageColors or {}
        unit.castbar.empoweredFillColors = unit.castbar.empoweredFillColors or {}
    end
end
local create = CreateFrame
_G.CreateFrame = function(kind, ...)
    local node = create(kind, ...)
    if kind == "Slider" then
        local thumb = node:CreateTexture()
        node.GetThumbTexture = function() return thumb end
    end
    return node
end
ns.QUI_Options.CreateScrollableContent = function(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local body = CreateFrame("Frame", nil, scroll)
    scroll:SetScrollChild(body)
    return scroll, body
end
local pending = {}
_G.C_Timer.After = function(delay, callback) if delay == 0 then pending[#pending + 1] = callback end end
local function Flush()
    for _ = 1, 100 do
        if #pending == 0 then return end
        local batch = pending
        pending = {}
        for _, fn in ipairs(batch) do fn() end
    end
    error("layout did not settle")
end
local frame = CreateFrame("Frame")
frame:SetSize(1000, 850)
frame._tiles = {}
frame.sidebar = CreateFrame("Frame", nil, frame)
frame.sidebar:SetWidth(211)
frame.contentArea = CreateFrame("Frame", nil, frame)
GUI.AddFeatureTile = function(_, owner, config)
    local tile = CreateFrame("Button", nil, owner)
    tile.id, tile.index, tile.config = config.id, #owner._tiles + 1, config
    tile.text = tile:CreateFontString()
    tile.indicator, tile.hoverBg = tile:CreateTexture(), tile:CreateTexture()
    owner._tiles[#owner._tiles + 1] = tile
    GUI:AttachTileNavigation(owner, tile)
end
GUI.MainFrame = frame
GUI.Show = function() frame:Show() end
_G.tinsert, _G.UISpecialFrames = table.insert, {}
for _, name in ipairs({ "UnitFrames", "GroupFrames", "Auras", "ActionBars", "CooldownManager", "ResourceBars", "Minimap", "Gameplay" }) do
    ns["QUI_" .. name .. "Tile"].Register(frame)
end
local pulse
function GUI:PulseWidget(widget)
    local control = widget._widget or widget
    pulse = assert(control._quiPinBinding)
end
local scrolled
function GUI:RunWhenSettingsLayoutReady(owner, target, callback, isCurrent)
    if target and target ~= owner._contentBody then
        local scroll = assert(self:_findAncestorScroll(target), "selected widget requires a scroll owner")
        local body = scroll:GetScrollChild()
        body.GetTop = function() return 900 end
        target.GetTop = function() return 300 end
        scroll.SetVerticalScroll = function(_, offset) scrolled = offset end
    end
    C_Timer.After(0, function() if not isCurrent or isCurrent() then callback() end end)
end

local function Region()
    return {
        IsVisible = function() return true end,
        GetEffectiveAlpha = function() return 1 end,
        GetFrameStrata = function() return "MEDIUM" end,
        GetFrameLevel = function() return 1 end,
        GetEffectiveScale = function() return 1 end,
        GetRect = function() return 10, 20, 100, 30 end,
    }
end
local region = Region()
local function Pick(path, db, key)
    local hits = picker:Collect(50, 25)
    assert(#hits == 1, "expected one target for " .. (path or key) .. ", got " .. #hits)
    local hit = hits[1]
    assert(hit.path == path, tostring(hit.path) .. " ~= " .. tostring(path))
    pulse, scrolled = nil, nil
    picker:Navigate(hit)
    Flush()
    assert(pulse, "no highlight for " .. hit.label)
    assert(scrolled == 550, "wrong target offset for " .. hit.label .. " (" .. tostring(scrolled) .. ")")
    if path then
        assert(pulse.path == path, tostring(pulse.path) .. " ~= " .. path)
    else
        assert(pulse.dbKey == key and (not db or pulse.dbTable == db), "wrong binding for " .. hit.label)
    end
end

local uf = { frames = {}, castbars = {} }
ns.QUI_UnitFrames = uf
for _, sample in ipairs({
    { "target", "nameText", "nameFontSize" }, { "target", "powerText", "powerTextFontSize" },
    { "player", "healthText", "healthFontSize" }, { "boss4", "healthBar", "texture" },
    { "focus", "powerBar", "powerBarHeight" }, { "player", "portrait", "portraitSize" },
    { "boss3", "targetMarker", "targetMarker.size" }, { "target", "classificationIcon", "classificationIcon.size" },
    { "target", "levelText", "levelFontSize" }, { "player", "leaderIcon", "leaderIcon.size" },
}) do
    uf.frames = { [sample[1]] = { [sample[2]] = region } }
    Pick("quiUnitFrames." .. sample[1]:gsub("boss%d", "boss") .. "." .. sample[3])
end
uf.frames = {}
for part, key in pairs({ spellText = "spellTextAnchor", timeText = "timeTextAnchor", icon = "iconSize", statusBar = "height" }) do
    uf.castbars.boss1 = { [part] = region }
    Pick("quiUnitFrames.boss.castbar." .. key)
end
uf.castbars = {}
local group = { allFrames = {} }
ns.QUI_GroupFrames = group
for _, sample in ipairs({
    { false, "nameText", "name.nameFontSize" }, { true, "healthText", "health.healthFontSize" },
    { true, "roleIcon", "indicators.roleIconSize" }, { false, "healthBar", "general.texture" },
    { true, "powerBar", "power.powerBarHeight" }, { false, "levelText", "name.levelFontSize" },
}) do
    group.allFrames[1] = { _isRaid = sample[1], [sample[2]] = region }
    Pick("quiGroupFrames." .. (sample[1] and "raid." or "party.") .. sample[3])
end
group.allFrames = {}
local factory = {}
ns.CDMIconFactory = factory
function factory:GetIconPool(key) return self[key] or {} end
factory.utility = { { _rowConfig = { rowNum = 3 }, StackText = region } }
Pick("ncdm.utility.row3.stackSize")
factory.utility = nil
factory.essential = { { _rowConfig = { rowNum = 2 }, Cooldown = { GetCountdownFontString = function() return region end } } }
Pick("ncdm.essential.row2.durationSize")
factory.essential = nil
profile.ncdm.containers = { custom = Copy(profile.ncdm.essential) }
profile.ncdm.containers.custom.builtIn = false
profile.ncdm.containers.custom.containerType = "cooldown"
factory.custom = { { _rowConfig = { rowNum = 1 }, Icon = region } }
Pick("ncdm.containers.custom.row1.iconSize")
factory.custom = nil
factory.buff = { { Icon = region } }
Pick("ncdm.buff.iconSize")
factory.buff = nil
ns.CDMBars = { GetActiveBars = function() return { { NameText = region } } end }
Pick("ncdm.trackedBar.textSize")
ns.CDMBars = nil
local function Hidden() return false end
ns.ActionBarsOwned.nativeButtons = { bar4 = { { HotKey = region, IsVisible = Hidden } } }
Pick("actionBars.bars.bar4.keybindFontSize")
ns.ActionBarsOwned.nativeButtons = { pet = { { Count = region, IsVisible = Hidden } } }
Pick("actionBars.bars.pet.countFontSize")
ns.ActionBarsOwned.nativeButtons = { bar2 = { region } }
Pick("actionBars.bars.bar2.ownedLayout.buttonSize")
ns.ActionBarsOwned.nativeButtons = {}
_G.QUIPowerBar = region
Pick("powerBar.height")
_G.QUIPowerBar, _G.QUISecondaryPowerBar = nil, { TextValue = region, IsVisible = function() return false end }
Pick(nil, nil, "textSize")
_G.QUISecondaryPowerBar, _G.QUI_MinimapBackdrop, _G.Minimap = nil, region, region
Pick("minimap.size")
_G.QUI_MinimapBackdrop, _G.QUI_XPTracker = nil, { barText = region }
Pick("xpTracker.fontSize")
_G.QUI_XPTracker = nil

local function Aura(element, part)
    local button = part and { [part] = region, IsVisible = function() return false end } or region
    return { _quiAuraContainers = { { _quiProfile = ns.AuraGlue.ElementProfile(element), _quiButtons = { button } } } }
end
local first = ns.AuraElements.NewFilterStripElement("HELPFUL")
local second = ns.AuraElements.NewFilterStripElement("HARMFUL")
first.enabled, second.enabled = false, true
profile.quiUnitFrames.focus.auras = { elements = { ["*"] = { first, second } } }
uf.frames.focus = Aura(second)
Pick(nil, second, "iconSize")
uf.frames.focus = Aura(second, "_quiCount")
Pick(nil, second.stack, "fontSize")
uf.frames.focus = Aura(second, "_quiDuration")
Pick(nil, second.duration, "fontSize")
uf.frames.focus = nil
local strip = ns.AuraElements.NewFilterStripElement("HARMFUL")
local override = ns.AuraElements.NewTrackedElement({ 12345 }, "square")
profile.quiGroupFrames.party.auras = { elements = { ["*"] = { strip }, [1] = { override } } }
group.allFrames[1] = Aura(strip)
Pick(nil, strip, "iconSize")
group.allFrames[1] = { _quiAuraContainers = { {
    _quiProfile = ns.AuraGlue.ElementProfile(override), _quiSlots = { { frame = region } },
} } }
Pick(nil, override, "iconSize")
group.allFrames[1] = Aura(strip)
Pick(nil, strip, "iconSize")
group.allFrames = {}
local buff = ns.AuraElements.NewFilterStripElement("HELPFUL")
profile.buffBorders.buffAuras = { elements = { ["*"] = { buff } } }
_G.QUI_BuffIconContainer = Aura(buff, "_quiDuration")
Pick(nil, buff.duration, "fontSize")
print("OK: live element picks resolve and highlight concrete settings")
