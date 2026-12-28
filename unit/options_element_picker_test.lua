-- Exercise live-region mappings against real settings pages, including repeated
-- labels, cached variants, and initially collapsed aura elements.
local file = assert(io.open("tools/generate_search_cache.lua", "rb"))
local source = file:read("*a")
file:close()
local cut = assert(source:find('local frame = create_stub_node("Frame", nil, false)', 1, true))
local ns = assert(loadstring(source:sub(1, cut - 1) .. "\nreturn ns"))()
local GUI = QUI.GUI
local opaque, opaqueFlag, checkedFlag = {}, {}, false
_G.issecretvalue = function(value)
    if rawequal(value, opaqueFlag) then checkedFlag = true; return true end
    return rawequal(value, opaque)
end
ns.Helpers.IsSecretValue = _G.issecretvalue
-- Reload after installing the client secret predicate captured by the picker.
for _, path in ipairs({
    "QUI_Options/element_picker.lua", "QUI_Options/element_targets.lua",
    "QUI_Options/search_cache.lua", "core/aura_glue.lua", "core/aura_slots.lua", "core/aura_preview.lua",
    "QUI_CDM/cdm/cdm_shared.lua", "QUI_CDM/cdm/cdm_reanchor_realenv.lua",
    "QUI_ActionBars/actionbars/actionbars_env.lua", "QUI_ActionBars/actionbars/actionbars.lua",
    "QUI_ActionBars/actionbars/actionbars_helpers.lua", "QUI_ActionBars/actionbars/actionbars_per_bar_builders.lua",
}) do
    assert(loadfile(path))("QUI", ns)
end
local picker = assert(GUI.ElementPicker)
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
local runWhenReady = GUI.RunWhenSettingsLayoutReady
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

local function Region(left, bottom, width, height, scale)
    return {
        IsVisible = function() return true end,
        GetEffectiveAlpha = function() return 1 end,
        GetFrameStrata = function() return "MEDIUM" end,
        GetFrameLevel = function() return 1 end,
        GetEffectiveScale = function() return scale or 1 end,
        GetRect = function() return left or 10, bottom or 20, width or 100, height or 30 end,
    }
end
local region = Region()
local function Pick(path, db, key, x, y, count, index)
    local hits = picker:Collect(x or 50, y or 25)
    assert(#hits == (count or 1), "wrong target count for " .. (path or key) .. ", got " .. #hits)
    local hit = assert(hits[index or 1])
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
    return hit
end

local uf = { frames = {}, castbars = {} }
ns.QUI_UnitFrames = uf
assert(loadfile("QUI_UnitFrames/unitframes/unitframe_auras.lua"))("QUI", ns)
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
local function Secret() return opaque end
local function SecretRect() return opaque, opaque, opaque, opaque end
local function Font(parent, rect)
    return {
        GetObjectType = function() return "FontString" end,
        IsVisible = parent.IsVisible, GetParent = function() return parent end,
        GetEffectiveScale = parent.GetEffectiveScale, GetAlpha = function() return 1 end,
        GetRect = rect or SecretRect, GetStringWidth = Secret, GetStringHeight = Secret,
        GetText = function() error("picker must never read text") end,
    }
end
-- Unit health is anchored to the bar even though the text lives on an overlay.
local health = Region(10, 20, 200, 36, 2)
local healthText = Font(Region(0, 0, 1, 1, 2))
uf.frames.target = { healthBar = health, healthText = healthText }
local target = profile.quiUnitFrames.target
target.healthAnchor, target.healthOffsetX, target.healthOffsetY = "TOPLEFT", 12, -2
target.healthFontSize, target.healthDisplayStyle = 14, "percent"
local hp = Pick("quiUnitFrames.target.healthFontSize", nil, nil, 58, 96, 2)
assert(hp.preview and hp.region == healthText and hp.left == 44 and hp.bottom + hp.height == 108)
Pick("quiUnitFrames.target.texture", nil, nil, 58, 50)
Pick("quiUnitFrames.target.texture", nil, nil, 310, 96)
healthText.GetRect = health.GetRect -- public rect but unreadable ink
Pick("quiUnitFrames.target.healthFontSize", nil, nil, 58, 96, 2)
healthText.GetAlpha = function() return 0 end
Pick("quiUnitFrames.target.texture", nil, nil, 58, 96)
uf.frames.target.nameText = Font(health)
target.nameAnchor, target.nameOffsetX, target.nameOffsetY = "RIGHT", -4, 0
Pick("quiUnitFrames.target.nameFontSize", nil, nil, 402, 76, 2)
uf.frames.target.nameText = nil
uf.frames.target.powerText = Font(health)
target.showPowerText, target.powerTextAnchor = true, "BOTTOMRIGHT"
Pick("quiUnitFrames.target.powerTextFontSize", nil, nil, 402, 51, 2)
uf.frames = {}
-- Group labels have two horizontal anchors, independent justification, and
-- a bottom inset above the power bar.
local party = Region(10, 20, 200, 48)
party.healthBar, party.healthText, party._bottomPad = Region(10, 20, 200, 48), Font(party), 8
local ph = profile.quiGroupFrames.party.health
ph.showHealthText, ph.healthAnchor, ph.healthJustify = true, "BOTTOMRIGHT", "LEFT"
ph.healthOffsetX, ph.healthOffsetY, ph.healthFontSize = -5, 1, 12
group.allFrames = { party }
hp = Pick("quiGroupFrames.party.health.healthFontSize", nil, nil, 120, 35, 2)
assert(hp.left == 115 and hp.bottom == 29)
Pick("quiGroupFrames.party.general.texture", nil, nil, 120, 24)
ph.showHealthText = false
Pick("quiGroupFrames.party.general.texture", nil, nil, 120, 35)
group.allFrames = {}

-- Native viewer items stay outside the factory pool. Their font strings live
-- inside ChargeCount or Applications and the countdown is created lazily.
local native, entries = {}, {}
ns._cdmBoot = {
    GetReanchoredFrames = function(_, key) return native[key] end,
    GetEntryForFrame = function(_, item) return entries[item] end,
}
local item = Region()
item.Icon, item.ChargeCount = region, { Current = Font(region, region.GetRect) }
item.ChargeCount.Current.GetStringWidth = function() return 100 end
item.ChargeCount.Current.GetStringHeight = function() return 30 end
native.essential, entries[item] = { item }, { _assignedRow = 2 }
Pick("ncdm.essential.row2.stackSize", nil, nil, 50, 25, 2)
item.ChargeCount.Current = Font(item)
local row2 = profile.ncdm.essential.row2
row2.stackAnchor, row2.stackOffsetX, row2.stackOffsetY = "BOTTOMRIGHT", -2, 1
row2.stackSize, row2.hideStackText = 12, false
Pick("ncdm.essential.row2.stackSize", nil, nil, 102, 27, 2)
Pick("ncdm.essential.row2.iconSize", nil, nil, 43, 41)
item.ChargeCount = nil
Pick("ncdm.essential.row2.iconSize")
ns._cdmBoot.GetRowForFrame = function() return 1 end
Pick("ncdm.essential.row1.iconSize")
ns._cdmBoot.GetRowForFrame = nil
native.essential, native.utility = nil, { item }
entries[item] = { _assignedRow = 3 }
item.Cooldown = { GetCountdownFontString = function() return region end }
Pick("ncdm.utility.row3.durationSize", nil, nil, 50, 25, 2)
item.Cooldown = nil
native.utility, native.buff = nil, { item }
entries[item] = {}
local applications = Font(region, region.GetRect)
applications.GetStringWidth = function() return 100 end
applications.GetStringHeight = function() return 30 end
item.Applications = { Applications = applications }
Pick("ncdm.buff.stackSize", nil, nil, 50, 25, 2)
item.Applications = nil
Pick("ncdm.buff.iconSize")
ns._cdmBoot = nil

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
local activeBars = { trackedBar = { { NameText = region } } }
ns.CDMBars = { GetActiveBars = function(_, key) return activeBars[key] or {} end }
Pick("ncdm.trackedBar.textSize")
activeBars.trackedBar = nil
local custom = Copy(profile.ncdm.trackedBar)
custom.builtIn, custom.containerType, custom.shape = false, "customBar", "bar"
custom.entries, custom.ownedSpells = {}, nil
profile.ncdm.containers.customBars = custom
local customBar = { StatusBar = region }
activeBars.customBars = { customBar }
Pick("ncdm.containers.customBars.barHeight")
customBar.StatusBar, customBar.NameText = nil, region
Pick("ncdm.containers.customBars.textSize")
customBar.NameText, customBar.DurationText = nil, region
Pick("ncdm.containers.customBars.textSize")
customBar.DurationText, customBar.IconContainer = nil, region
Pick("ncdm.containers.customBars.iconPosition")
-- An unreserved aura run hides its pool bar, then installs a flow container
-- beneath the same public layout owner. The flow children are inaccessible.
local barOwner, run = Region(10, 20, 200, 26), Region()
run.GetRect = SecretRect
custom.barHeight, custom.barWidth, custom.textSize = 26, 200, 12
custom.orientation, custom.hideIcon, custom.hideText = "horizontal", false, false
local liveBar = Region(10, 20, 200, 26)
liveBar._barState = { container = barOwner, settings = custom }
liveBar.StatusBar = Region(36, 20, 174, 26)
liveBar.DurationText, liveBar.NameText = Font(liveBar.StatusBar), Font(liveBar.StatusBar)
activeBars.customBars = { liveBar }
assert(Pick("ncdm.containers.customBars.textSize", nil, nil, 194, 34, 2).preview)
assert(Pick("ncdm.containers.customBars.textSize", nil, nil, 51, 34, 2).preview)
Pick("ncdm.containers.customBars.barHeight", nil, nil, 154, 34)
liveBar._hideDurationText = true
Pick("ncdm.containers.customBars.barHeight", nil, nil, 194, 34)
local proxy = Region()
proxy.IsVisible = function() return false end
proxy._barState = { container = barOwner, settings = custom }
proxy._nativeAuraRun = { container = run, frames = { bar1 = {} } }
activeBars.customBars = { proxy }
assert(Pick("ncdm.containers.customBars.barHeight", nil, nil, 160, 23).preview)
Pick("ncdm.containers.customBars.iconPosition", nil, nil, 20, 34)
Pick("ncdm.containers.customBars.textSize", nil, nil, 194, 34, 2)
run.IsVisible = function() return false end
assert(#picker:Collect(160, 23) == 0)
ns.CDMBars = nil
local function Hidden() return false end
ns.ActionBarsOwned.nativeButtons = { bar4 = { { HotKey = region, IsVisible = Hidden } } }
Pick("actionBars.bars.bar4.keybindFontSize")
ns.ActionBarsOwned.nativeButtons = { pet = { { Count = region, IsVisible = Hidden } } }
Pick("actionBars.bars.pet.countFontSize")
ns.ActionBarsOwned.nativeButtons = { bar2 = { region } }
Pick("actionBars.bars.bar2.ownedLayout.buttonSize")
local function Unreadable() error("forbidden object") end
ns.ActionBarsOwned.nativeButtons = {
    bar1 = {
        { IsVisible = Hidden, cooldown = { IsForbidden = function() return opaqueFlag end, GetCountdownFontString = Unreadable } },
        { IsVisible = Hidden, cooldown = { IsForbidden = Unreadable, GetCountdownFontString = Unreadable } },
    },
    bar2 = { { IsVisible = Hidden, cooldown = { GetCountdownFontString = function() return region end } } },
}
Pick("actionBars.bars.bar2.cooldownTextFontSize")
assert(checkedFlag, "test the cooldown access flag for secrecy before branching on it")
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
    local button = part and Region(0, 0, 10, 10) or region
    if part then button[part] = region end
    local container = Region()
    container._quiProfile, container._quiButtons = ns.AuraGlue.ElementProfile(element), { button }
    return { _quiAuraContainers = { container } }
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
local slotContainer = Region()
slotContainer._quiProfile = ns.AuraGlue.ElementProfile(override)
slotContainer._quiSlots = { { frame = region } }
group.allFrames[1] = { _quiAuraContainers = { slotContainer } }
Pick(nil, override, "iconSize")
group.allFrames[1] = Aura(strip)
Pick(nil, strip, "iconSize")
group.allFrames = {}
local buff = ns.AuraElements.NewFilterStripElement("HELPFUL")
profile.buffBorders.buffAuras = { elements = { ["*"] = { buff } } }
_G.QUI_BuffIconContainer = Aura(buff, "_quiDuration")
Pick(nil, buff.duration, "fontSize")
_G.QUI_BuffIconContainer = nil

-- CustomAuraButton wraps Shown even outside instances. The native flow
-- layout also wraps the button points and the container's size.
local function LiveAura(host, element)
    local container, button = Region(), Region()
    container.GetParent = function() return host end
    container._quiProfile = ns.AuraGlue.ElementProfile(element)
    container.GetRect, button.GetRect, button.IsVisible = SecretRect, SecretRect, Secret
    button._quiDuration, button._quiCount = Font(button), Font(button)
    button._quiDuration.GetAlpha = Secret
    if element.mode == "tracked" then
        container._quiSlots = { { frame = button, parked = false } }
    else
        local unused = Region()
        unused.IsVisible = Secret
        unused.GetRect = function() return end
        container._quiButtons = { unused, button, Region() }
    end
    host._quiAuraContainers = { container }
    return container, button
end
local host = Region(10, 20, 200, 40, 2)
uf.frames.focus = host
second.anchor, second.growDirection, second.iconSize = "TOPLEFT", "RIGHT", 30
second.maxIcons, second.iconsPerRow = 2, 1
second.stack.show, second.duration.show = true, true
local container, button = LiveAura(host, second)
container._quiProfile.wrap = "UP"
local projected = Pick(nil, second, "iconSize", 26, 174)
assert(projected.left == 22 and projected.bottom == 120 and projected.width == 60)
assert(projected.preview and projected.label:find(ns.L["Preview"], 1, true))
Pick(nil, second.duration, "fontSize", 52, 150, 2)
Pick(nil, second, "iconSize", 52, 150, 2, 2)
Pick(nil, second.stack, "fontSize", 72, 130, 2)
Pick(nil, second, "iconSize", 26, 236)
assert(#picker:Collect(26, 300) == 0, "preallocated frames cannot extend the configured strip")
second.duration.show = false
Pick(nil, second, "iconSize", 52, 150)
container.IsVisible = Hidden
assert(#picker:Collect(52, 150) == 0, "retired containers must stay hidden")
uf.frames = {}
local partyHost = Region(10, 20, 100, 40)
group.allFrames = { partyHost }
local slots = LiveAura(partyHost, override)
Pick(nil, override, "iconSize", 15, 55)
slots._quiSlots[1].parked = true
assert(#picker:Collect(15, 55) == 0)
local tracked = ns.AuraElements.NewTrackedElement({ 12345, 12346 }, "bar")
tracked.bar.length, tracked.bar.thickness = 36, 8
tracked.anchor, tracked.growDirection = "TOPRIGHT", "LEFT"
local raidHost = Region(10, 20, 100, 40)
raidHost._isRaid = true
profile.quiGroupFrames.raid.auras = { elements = { ["*"] = { tracked } } }
group.allFrames = { raidHost }
local barSlots, barButton = LiveAura(raidHost, tracked)
barSlots._quiSlots[1].parked = true
barSlots._quiSlots[2] = { frame = barButton }
assert(#picker:Collect(99, 56) == 0, "parked slots still leave a gap in fixed layouts")
local projectedBar = Pick(nil, tracked.bar, "thickness", 47, 56)
assert(projectedBar.left == 36 and projectedBar.width == 36 and projectedBar.height == 8)
group.allFrames = {}
local mover = Region(10, 20, 100, 30)
buff.anchor, buff.growDirection, buff.iconSize = "TOPRIGHT", "LEFT", 30
local playerContainer, playerButton = LiveAura(mover, buff)
mover._quiLiveContainer = playerContainer
_G.QUI_BuffIconContainer = mover
Pick(nil, buff.duration, "fontSize", 95, 35, 2)
-- A button may keep public coordinates while Shown, text width and
-- duration alpha are opaque. Text lives on a separate overlay.
playerContainer._quiButtons = { playerButton }
playerButton.GetRect = Region(40, 20, 30, 30).GetRect
local overlay = Region(40, 20, 30, 30)
playerButton._quiDuration = Font(overlay)
playerButton._quiDuration.GetAlpha = Secret
playerButton._quiCount = Font(overlay)
playerButton._quiCount.IsVisible = Secret
assert(Pick(nil, buff.duration, "fontSize", 55, 35, 2).region == playerButton._quiDuration)
Pick(nil, buff.stack, "fontSize", 65, 24, 2)
playerButton._quiDuration.GetAlpha = function() return 0 end
Pick(nil, buff, "iconSize", 55, 35)
buff.casterName = { fontSize = 9, anchor = "TOP", offsetY = 3 }
playerContainer._quiProfile.casterName = buff.casterName
playerButton._quiCaster = Font(overlay)
playerButton._quiCaster.IsVisible = Secret
Pick(nil, buff.casterName, "fontSize", 55, 52)
local deniedReads = 0
local denied = setmetatable(Region(500, 300, 20, 20), { __index = function(_, field)
    if field == "IsForbidden" or field == "GetStringWidth" then return nil end
    deniedReads = deniedReads + 1
    error("forbidden object")
end })
container.IsVisible, container._quiButtons = region.IsVisible, { denied }
playerContainer._quiButtons = { denied }
uf.frames.player, uf.frames.target = host, { healthBar = region }
ns.ActionBarsOwned.nativeButtons = { bar2 = { region } }
_G.C_Secrets = { ShouldAurasBeSecret = function() return true end }
assert(#picker:Collect(50, 25) == 2 and deniedReads == 0, "restricted buttons must not be accessed")
_G.C_Secrets = nil
assert(#picker:Collect(50, 25) == 2 and deniedReads > 0, "one denied button cannot suppress later units or action bars")
container._quiButtons = { button }
button.GetRect = region.GetRect
button.IsVisible = Hidden
assert(#picker:Collect(52, 150) == 0, "readably hidden buttons cannot create preview slots")

-- A real provider schedules an OnShow rebuild before the layout driver's
-- first update. The original widget loses its visible ancestry and bounds.
uf.frames, ns.ActionBarsOwned.nativeButtons = {}, {}
_G.QUI_BuffIconContainer, _G.QUI_DebuffIconContainer = nil, nil
local createNode = CreateFrame
_G.CreateFrame = function(...)
    local node = createNode(...)
    function node:HookScript(event, handler)
        if event == "OnShow" and self._quiProviderSurfaceInfo then self.providerShow = handler end
    end
    function node:SetScript(event, handler)
        if event == "OnUpdate" then self.update = handler end
    end
    function node:IsVisible()
        local parent = self:GetParent()
        return self:IsShown() and (not parent or parent:IsVisible())
    end
    function node:GetTop() return self:IsVisible() and 300 or nil end
    return node
end
local provider
function GUI:RunWhenSettingsLayoutReady(owner, target, ...)
    provider = target
    while provider and not provider.providerShow do provider = provider:GetParent() end
    assert(provider, "expected a provider-backed widget")
    provider:providerShow()
    owner._contentBody.GetTop = function() return 900 end
    owner._scrollFrame.GetVerticalScrollRange = function() return 1800 end
    owner._scrollFrame.GetVerticalScroll = function() return scrolled or 0 end
    owner._scrollFrame.SetVerticalScroll = function(_, offset) scrolled = offset end
    runWhenReady(self, owner, target, ...)
    C_Timer.After(0, function()
        assert(not target:IsVisible(), "provider must detach the original widget")
        local driver = assert(owner._quiLayoutReadyDriver)
        for _ = 1, 4 do
            if driver.update then driver:update(0.016) end
        end
        assert(not driver.update, "navigation waited on a detached widget")
    end)
end
_G.QUI_CombatTimer = region
Pick("combatTimer.height")
local providerKey = provider._quiProviderSurfaceInfo.providerKey
_G.QUI_CombatTimer, _G.QUI_LustTimer = nil, region
Pick("lustTimer.height")
ns.SettingsBuilders.NotifyProviderChanged(providerKey)
_G.QUI_CombatTimer, _G.QUI_LustTimer = region, nil
Pick("combatTimer.height")
print("OK: live element picks resolve and highlight concrete settings")
