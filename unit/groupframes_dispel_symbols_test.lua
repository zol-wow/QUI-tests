-- Run from the QUI root with Lua 5.1. Exercise both native slot registration
-- and the readable group frame update, including reusing a frame across units.
local ns = {}
local restricted = false
_G.InCombatLockdown = function() return restricted end
_G.C_Secrets = { ShouldAurasBeSecret = function() return restricted end }
local function noop() end
local function region()
    local r = { level = 4 }
    function r:Show() self.shown = true end
    function r:Hide() self.shown = false end
    function r:SetPoint(point, _, _, x, y) self.anchor, self.x, self.y = point, x, y end
    function r:SetSize(w, h) self.w, self.h = w, h end
    function r:SetAlpha(a) self.alpha = a end
    function r:GetFrameLevel() return self.level end
    function r:SetFrameLevel(v) self.level = v end
    function r:GetStatusBarTexture() return self end
    function r:SetAtlas(atlas) self.atlas = atlas end
    r.SetStatusBarTexture, r.SetValue, r.SetMinMaxValues = noop, noop, noop
    r.ClearAllPoints, r.SetAllPoints, r.SetWidth, r.SetHeight = noop, noop, noop, noop
    r.SetTexture, r.SetTexCoord, r.SetColorTexture, r.SetBlendMode = noop, noop, noop, noop
    r.SetVertexColor = noop
    return r
end

local function container()
    local c = region()
    c.filters, c.candidates, c.buttons = {}, {}, {}
    function c:SetUnit(unit) self.unit = unit end
    function c:SetEnabled(on) self.enabled = on end
    function c:SetAuraSlotFilterString(key, filter) self.filters[key] = filter end
    function c:SetAuraSlotCandidateFilters(key, cf) self.candidates[key] = cf end
    function c:AddAuraSlot(key, filter, opts)
        assert(not restricted and not self.buttons[key], "illegal or duplicate slot creation")
        local button = region()
        button.CreateTexture = region
        function button:IsShown() error("slot visibility is private") end
        function button:SetScript() error("no addon scripts on native slots") end
        function button:ClearDispelTypeTextures()
            assert(not restricted, "no slot restyling under secrecy")
            self.bindings = {}
        end
        function button:AddDispelTypeTexture(texture, options)
            assert(not restricted)
            self.bindings[#self.bindings + 1] = { texture = texture, options = options }
        end
        opts.initializeFrame(button)
        self.filters[key], self.candidates[key], self.buttons[key] = filter, opts.candidateFilters, button
        return button
    end
    return c
end

_G.CreateFrame = function(kind)
    if kind == "AuraContainer" then return container() end
    assert(kind == "StatusBar")
    return region()
end
assert(loadfile("core/group_frame_chrome.lua"))("QUI", ns)
local chrome = ns.QUI_GroupFrameChrome
local root = "QUI_GroupFrames/groupframes/"
local feeder = assert(loadfile(root .. "groupframes_dispel_feeder.lua"))("QUI_GroupFrames", ns)
local frame = region()
local cfg = { enabled = true, showIcon = true, scope = "PLAYER_DISPELLABLE",
    iconAnchor = "BOTTOMLEFT", iconOffsetX = 3, iconOffsetY = 4, iconSize = 14, iconOpacity = 0.6 }
local settings = { dispelOverlay = cfg, cleanseGlow = { enabled = true, scope = "ALL_TYPED" } }
local function sync(unit)
    return feeder.Sync(frame, unit or "party2", true, settings)
end

assert(sync())
local c = frame._quiDispelFeeder.container
assert(not c.buttons.symbol1 and #c.buttons.visual.bindings == 6, "old profiles use one shared icon")
assert(c.buttons.visual.bindings[6].options.style == 2)
restricted = true
cfg.maxIcons = 5
assert(not sync("raid4") and c.unit == "raid4" and not c.buttons.symbol1)
restricted = false
assert(sync())
assert(#c.buttons.visual.bindings == 5 and not c.buttons.visual._quiDispelArt.icon.shown)
assert(c.filters.glow == "HARMFUL" and c.candidates.glow.includeDispelTypes.Bleed)
local first = c.buttons.symbol1
local function symbol(i) return c.buttons["symbol" .. i].bindings[1] end
assert(first and symbol(1).texture.x == 3 and symbol(2).texture.x == -13)
assert(symbol(3).texture.alpha == 0.6 and symbol(3).texture.w == 14)
assert(symbol(5).options.customDispelAssetMap.Enrage.asset == chrome.DISPEL_ICON_ATLASES.Bleed)

-- Evaluate the actual native filter registrations against concurrent auras.
-- The first qualifying candidate occupies its slot until removed.
local all = { "Magic", "Magic", "Curse", "Disease", "Poison", "Enrage", "Bleed" }
local mine = { Magic = true, Poison = true }
local function rendered(auras)
    local names = {}
    for i = 1, 5 do
        local key = "symbol" .. i
        local cf = c.candidates[key]
        if cf and cf.maxDuration ~= 0 then
            local expected = cfg.scope == "ALL_TYPED" and "HARMFUL" or "HARMFUL|RAID"
            assert(c.filters[key] == expected, key .. " must use " .. expected)
            assert(#c.buttons[key].bindings == 1 and symbol(i).options.style == 4)
            for _, name in ipairs(auras) do
                if cf.includeDispelTypes[name] and (c.filters[key] == "HARMFUL" or mine[name]) then
                    names[#names + 1] = name
                    break
                end
            end
        end
    end
    return table.concat(names, ",")
end
assert(rendered(all) == "Magic,Poison")
cfg.scope = "BY_ME_PLUS_TYPED"
assert(sync() and rendered(all) == "Magic,Poison")
assert(c.filters.typedBleed == "HARMFUL" and c.candidates.typedBleed.includeDispelTypes.Bleed)
assert(c.filters.visual == "HARMFUL|RAID" and c.filters.glow == "HARMFUL")
cfg.scope = "ALL_TYPED"
cfg.iconGrowDirection, cfg.iconSpacing = "UP", 3
assert(sync() and rendered(all) == "Magic,Curse,Disease,Poison,Enrage")
assert(c.candidates.typedBleed.maxDuration == 0 and symbol(5).texture.y == 72)
assert(rendered({ "Poison", "Poison", "Bleed" }) == "Poison,Bleed")
local positions = {
    [2] = { Magic = 1, Curse = 2, Disease = 2, Poison = 2, Bleed = 2, Enrage = 2 },
    [3] = { Magic = 1, Curse = 2, Disease = 2, Poison = 3, Bleed = 3, Enrage = 3 },
    [4] = { Magic = 1, Curse = 2, Disease = 2, Poison = 3, Bleed = 4, Enrage = 4 },
    [5] = { Magic = 1, Curse = 2, Disease = 3, Poison = 4, Bleed = 5, Enrage = 5 },
}
for limit = 2, 5 do
    cfg.maxIcons = limit
    for _, scope in ipairs({ "PLAYER_DISPELLABLE", "BY_ME_PLUS_TYPED", "ALL_TYPED" }) do
        cfg.scope = scope
        assert(sync() and c.buttons.symbol1 == first)
        rendered(all)
    end
    for name, position in pairs(positions[limit]) do
        assert(c.candidates["symbol" .. position].includeDispelTypes[name],
            name .. " must occupy position " .. position .. " at limit " .. limit)
        assert(rendered({ name, name }) == name, "every type must match exactly one position")
    end
    local _, commas = rendered(all):gsub(",", "")
    assert(commas + 1 == limit)
    for i = limit + 1, 5 do assert(c.candidates["symbol" .. i].maxDuration == 0) end
end
cfg.enabled, cfg.iconGrowDirection = false, "CENTER"
assert(sync() and c.candidates.visual.maxDuration == 0 and symbol(3).texture.x == 3)
assert(rendered(all) == "Magic,Curse,Disease,Poison,Enrage")
restricted = true
cfg.scope = "PLAYER_DISPELLABLE"
assert(not sync("raid3") and c.unit == "raid3" and rendered(all) == "Magic,Poison")
cfg.showIcon = false
assert(not sync() and rendered(all) == "" and c.enabled, "glow remains active")
restricted = false
cfg.maxIcons, cfg.showIcon = 1, true
assert(sync() and #c.buttons.visual.bindings == 6 and rendered(all) == "")
cfg.maxIcons = 5
assert(sync() and rendered(all) == "Magic,Poison")
feeder.SetLifeGate(frame, false)
assert(not c.shown)
cfg.showIcon, settings.cleanseGlow.enabled = false, false
assert(sync() and not c.enabled and rendered(all) == "")
feeder.SetLifeGate(frame, true)
assert(not c.shown)
local idle = region()
assert(feeder.Sync(idle, "raid2", true, settings) and not idle._quiDispelFeeder)

-- Drive the real readable update with an expired first entry, a duplicate,
-- and an Enrage/Bleed pair. Changing settings must hide previously used art.
local function extract(path, start, stop)
    local f = assert(io.open(root .. path, "r"))
    local source = f:read("*a")
    f:close()
    local from = assert(source:find(start, 1, true))
    local to = assert(source:find(stop, from, true))
    return source:sub(from, to - 1)
end
local factory = assert(loadstring([[
return function(ns, Chrome, settings)
    local _dispel = { enumNames = { [4] = "Poison" } }
    local QUI_GF = { GetFrameUnit = function() return "party2" end }
    local function IsSecretValue() return false end
    local function GetHealerSettings() return settings end
    local function GetUnitLifeState() return true, false end
    local function UnitExists() return true end
    local C_UnitAuras = { GetAuraDataByAuraInstanceID = function(_, id)
        assert(not InCombatLockdown(), "restricted aura read")
        if id ~= 1 then return {} end
    end }
]] .. extract("groupframes.lua", "function _dispel.ReadableType", "local function UpdatePortrait") .. [[
    return UpdateDispelOverlay
end
]]))()
local cache = {
    typedDebuffOrder = {1, 2, 3, 4, 5, 6, 7}, playerDispellableOrder = {2, 3, 4},
    typedDebuffs = {true, true, true, true, true, true, true}, playerDispellable = {[2]=true, [3]=true, [4]=true},
    debuffsByID = {
        {dispelName="Disease"}, {dispelName="Magic"}, {dispelName="Magic"}, {dispelType=4},
        {dispelName="Enrage"}, {dispelName="Bleed"}, {dispelName="Curse"},
    },
}
ns.QUI_GroupFrameAuras = { unitAuraCache = { party2 = cache } }
local update = factory(ns, chrome, settings)
local fallback = region()
fallback.dispelOverlay = region()
local function shown()
    local names = {}
    for _, name in ipairs(chrome.DISPEL_ICON_TYPES) do
        if fallback.dispelTypeIcons[name].shown then names[#names + 1] = name end
    end
    return table.concat(names, ",")
end
cfg.showIcon, cfg.scope, cfg.iconGrowDirection = true, "ALL_TYPED", "RIGHT"
chrome.ApplyDispelIconLayout(fallback, cfg)
update(fallback)
assert(shown() == "Magic,Curse,Poison,Bleed" and fallback.dispelTypeIcons.Bleed.x == 71)
cfg.scope = "BY_ME_PLUS_TYPED"
update(fallback)
assert(shown() == "Magic,Poison")
cache.playerDispellable[4] = nil
update(fallback)
assert(shown() == "Magic")
cfg.maxIcons, cfg.scope = 2, "ALL_TYPED"
chrome.ApplyDispelIconLayout(fallback, cfg)
update(fallback)
assert(shown() == "Magic,Poison")
cfg.maxIcons = 1
chrome.ApplyDispelIconLayout(fallback, cfg)
update(fallback)
assert(shown() == "Magic")
cfg.showIcon = false
update(fallback)
assert(shown() == "")

local preview = assert(loadstring([[
return function(chrome)
    local function GetChrome() return chrome end
]] .. extract("settings/group_frames_preview_driver.lua", "local function ApplyDispelOverlay", "local function ApplyCleanseGlow") .. [[
    return ApplyDispelOverlay
end
]]))()(chrome)
cfg.maxIcons, cfg.showIcon = 5, true
chrome.ApplyDispelIconLayout(fallback, cfg)
preview(fallback, settings, "Bleed")
assert(shown() == "Magic,Curse,Disease,Poison,Bleed")
cfg.scope = "BY_ME_PLUS_TYPED"
preview(fallback, settings, "Magic")
assert(shown() == "Magic,Curse,Disease,Poison")
preview(fallback, settings, nil)
assert(shown() == "")
print("OK: groupframes_dispel_symbols_test")
