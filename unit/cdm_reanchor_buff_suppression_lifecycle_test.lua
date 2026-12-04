local ns = {}
LibStub = function() end
assert(loadfile("core/utils.lua"))("QUI", ns)
local native = {
    BaseLayoutMixin = {},
    CooldownViewerMixin = {},
    CooldownViewerItemMixin = {},
    CooldownViewerSettings = { IsVisible = function() return false end },
}
setmetatable(native, { __index = _G })

local function LoadNativeMethod(path, name)
    local file = assert(io.open(path, "rb"))
    local source = file:read("*a")
    file:close()
    local first = assert(source:find("function " .. name .. "(", 1, true))
    local last = assert(source:find("\nend", first, true))
    local chunk = assert(loadstring(source:sub(first, last + 3)))
    setfenv(chunk, native)
    chunk()
end

local viewerSource = "tests/framexml/Interface/AddOns/Blizzard_CooldownViewer/CooldownViewer.lua"
local layoutSource = "tests/framexml/Interface/AddOns/Blizzard_SharedXML/LayoutFrame.lua"
LoadNativeMethod(layoutSource, "BaseLayoutMixin:AddLayoutChildren")
LoadNativeMethod(layoutSource, "BaseLayoutMixin:GetLayoutChildren")
LoadNativeMethod(layoutSource, "LayoutIndexComparator")
LoadNativeMethod(viewerSource, "CooldownViewerMixin:GetItemContainerFrame")
LoadNativeMethod(viewerSource, "CooldownViewerMixin:GetItemFrames")
LoadNativeMethod(viewerSource, "CooldownViewerItemMixin:IsActive")
LoadNativeMethod(viewerSource, "CooldownViewerItemMixin:ShouldBeShown")
LoadNativeMethod(viewerSource, "CooldownViewerItemMixin:UpdateShownState")
LoadNativeMethod(viewerSource, "CooldownViewerItemMixin:OnActiveStateChanged")
LoadNativeMethod(viewerSource, "CooldownViewerItemMixin:SetIsActive")

local function Hook(target, method, callback)
    local original = assert(target[method])
    target[method] = function(...)
        original(...)
        callback(...)
    end
end

for _, name in ipairs({ "cdm_reanchor.lua", "cdm_reanchor_wiring.lua", "cdm_reanchor_runtime.lua", "cdm_reanchor_hooks.lua" }) do
    assert(loadfile("QUI_CDM/cdm/" .. name))("QUI", ns)
end

local function MakeRuntime(curated, settings, identityReadable, inCombat)
    local frame = {
        alpha = 1,
        isActive = true,
        shown = true,
        hideWhenInactive = true,
        allowHideWhenInactive = true,
        layoutIndex = 1,
        includeAsLayoutChildWhenHidden = true,
        pointWrites = 0,
    }
    function frame:IsShown() return self.shown end
    function frame:SetShown(shown) self.shown = shown end
    function frame:IsEditing() return false end
    setmetatable(frame, { __index = native.CooldownViewerItemMixin })
    function frame:GetCooldownID() if identityReadable ~= false then return 123 end end
    function frame:GetSpellID() if identityReadable ~= false then return 456 end end
    function frame:SetAlpha(alpha) self.alpha = alpha end
    function frame:ClearAllPoints() self.pointWrites = self.pointWrites + 1 end
    function frame:SetPoint() self.pointWrites = self.pointWrites + 1 end
    function frame:Hide() error("suppression must not hide native lifecycle frames") end
    function frame:Show() error("suppression must not show native lifecycle frames") end
    function frame:SetParent() error("suppression must not reparent native lifecycle frames") end

    local viewer = {
        GetItemContainerFrame = native.CooldownViewerMixin.GetItemContainerFrame,
        GetItemFrames = native.CooldownViewerMixin.GetItemFrames,
        GetLayoutChildren = native.BaseLayoutMixin.GetLayoutChildren,
        AddLayoutChildren = native.BaseLayoutMixin.AddLayoutChildren,
    }
    function viewer:GetChildren() return frame end
    function viewer:GetRegions() end
    function viewer:GetAdditionalRegions() end
    function viewer:IgnoreLayoutIndex() return false end
    function viewer:GetHideWhenInactive() return frame.hideWhenInactive end

    local bridge = ns.CDMReanchor.New({
        raw = {
            SetAlpha = frame.SetAlpha,
            ClearAllPoints = frame.ClearAllPoints,
            SetPoint = frame.SetPoint,
        },
        hooksecurefunc = Hook,
    })
    local wiring = ns.CDMReanchorWiring.New({
        bridge = bridge,
        getViewerForKey = function() return viewer end,
    })
    local container = {}
    local runtime = ns.CDMReanchorRuntime.New({
        bridge = bridge,
        wiring = wiring,
        getContainer = function() return container end,
        getSettings = function() return settings end,
        getCurated = function() return curated end,
        inCombat = inCombat,
        frameIsActive = function(item) return item:IsActive() end,
        buildLayout = function(_, entries)
            local placements = {}
            for i, entry in ipairs(entries) do
                placements[i] = { icon = entry, x = 0, y = 0, w = 40, h = 40 }
            end
            return { placements = placements }
        end,
    })
    return runtime, frame, viewer, bridge
end

local settings = { iconDisplayMode = "active" }
local curated = {}
local runtime, frame, viewer, bridge = MakeRuntime(curated, settings)
assert(runtime:RefreshContainer("buff") == 0)
assert(frame.alpha == 0, "a known native buff absent from QUI's saved list must stay suppressed after reload")
assert(frame.pointWrites == 0, "unclaimed buff suppression preserves native anchors")
assert(frame:IsActive() and #viewer:GetItemFrames() == 1,
    "alpha suppression preserves native activity and layout enumeration")

curated[1] = { type = "spell", id = 456, spellID = 456, source = "blizzardCDM", isAura = true }
assert(runtime:RefreshContainer("buff") == 1)
assert(frame.alpha == 1 and bridge:IsClaimed(frame),
    "the actual spell mapper and reanchor runtime reclaim a suppressed buff")
local claimedPointWrites = frame.pointWrites
curated[1] = nil
assert(runtime:RefreshContainer("buff") == 0)
assert(frame.alpha == 0 and not bridge:IsClaimed(frame), "removing a claimed buff suppresses it")
assert(frame.pointWrites == claimedPointWrites, "releasing a buff claim preserves native anchors")

runtime, frame = MakeRuntime({}, settings, false)
assert(runtime:RefreshContainer("buff") == 0 and frame.alpha == 1,
    "an unidentified native buff retains its existing transient exemption")

runtime, frame, viewer = MakeRuntime({}, { enabled = false }, false)
assert(runtime:RefreshContainer("buff") == 0 and frame.alpha == 0,
    "an explicitly disabled buff container suppresses even unidentified native children")
assert(frame.pointWrites == 0 and frame:IsActive() and #viewer:GetItemFrames() == 1,
    "disabled buff suppression leaves the native lifecycle intact")

curated[1] = { type = "spell", id = 456, spellID = 456, source = "blizzardCDM", isAura = true }
runtime, frame, viewer, bridge = MakeRuntime(curated, settings)
assert(runtime:RefreshContainer("buff") == 1)
local accessible = false
local forbiddenTouches = 0
local denied = { layoutIndex = 2, includeAsLayoutChildWhenHidden = true }
function denied:CanBeAccessedInContext() return accessible end
function denied:IsShown()
    if not accessible then
        forbiddenTouches = forbiddenTouches + 1
        error("Attempt to access forbidden object from code tainted by an AddOn")
    end
    return false
end
function viewer:GetChildren() return denied, frame end
local pooledItems = { [frame] = true }
viewer.itemFramePool = {
    EnumerateActive = function() return next, pooledItems end,
}
curated[1] = nil
local beforeRestriction = frame.pointWrites
assert(next(runtime:RefreshContainers({ "buff" })) == nil, "a restricted native scan must defer the batch")
assert(frame.alpha == 1 and frame.pointWrites == beforeRestriction and bridge:IsClaimed(frame),
    "deferring the batch must preserve the current buff layout")
assert(forbiddenTouches == 0, "the native layout walk must not touch a forbidden child outside the active pool")

pooledItems[denied] = true
local hooked = {}
local hooks = ns.CDMReanchorHooks.New({
    keys = { "buff" },
    installGuard = function(item) hooked[item] = true end,
    installGuardKeys = { buff = true },
    hooksecurefunc = Hook,
})
hooks:InstallViewerHooks(function() return viewer end)
assert(hooked[frame] and not hooked[denied], "hooks must still see the accessible pooled item")
assert(forbiddenTouches == 0, "hook discovery must not run the native layout walk with a forbidden child")

accessible = true
local items = bridge:EnumerateItems(viewer)
assert(#items == 2 and items[1] == frame and items[2] == denied,
    "unrestricted enumeration must retain native order and include hidden native items")
local counts = runtime:DrainPendingCombatRefresh()
assert(counts and counts.buff == 0 and frame.alpha == 0 and not bridge:IsClaimed(frame),
    "the queued refresh must apply changes when access returns")
hooks:InstallViewerHooks(function() return viewer end)
assert(hooked[denied], "hook installation must recover for the newly accessible item")

curated[1] = { type = "spell", id = 456, spellID = 456, source = "blizzardCDM", isAura = true }
runtime, frame, viewer, bridge = MakeRuntime(curated, settings)
frame:SetIsActive(false)
assert(runtime:RefreshContainers({ "buff" }).buff == 0 and frame.alpha == 0,
    "normal layout should stay compact while native icons are accessible")

runtime:PrepareBuffRestriction()
assert(bridge:IsClaimed(frame) and frame.alpha == 1 and not frame:IsShown(),
    "before aura access is denied, reserve the tracked icon while letting Blizzard hide it")

accessible = false
function frame:CanBeAccessedInContext() return accessible end
frame:SetIsActive(true)
assert(frame:IsShown() and frame.alpha == 1,
    "Blizzard activating the restricted icon must make it visible in QUI")
frame:SetIsActive(false)
assert(not frame:IsShown(), "Blizzard must still hide the restricted icon on expiration")

accessible = true
assert(runtime:DrainPendingCombatRefresh().buff == 0 and not bridge:IsClaimed(frame),
    "the compact active layout must return when access is restored")

runtime, frame, viewer, bridge = MakeRuntime(curated, settings)
frame.hideWhenInactive = false
frame:SetIsActive(false)
runtime:RefreshContainers({ "buff" })
runtime:PrepareBuffRestriction()
assert(frame:IsShown() and frame.alpha == 0 and not bridge:IsClaimed(frame),
    "a viewer configured to show inactive icons must not reveal them through combat preparation")

local inCombat = false
runtime, frame, viewer, bridge = MakeRuntime(curated, { iconDisplayMode = "combat" }, true, function() return inCombat end)
frame:SetIsActive(false)
assert(runtime:RefreshContainers({ "buff" }).buff == 0 and frame.alpha == 0)
inCombat = true
runtime:PrepareBuffRestriction()
frame:SetIsActive(true)
assert(frame:IsShown() and frame.alpha == 1 and bridge:IsClaimed(frame),
    "combat display must restore a prepared icon when lockdown began before the activation event")

print("OK: cdm_reanchor_buff_suppression_lifecycle_test")
