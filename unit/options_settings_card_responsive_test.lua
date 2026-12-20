local unpackValues = table.unpack or unpack
local compile = loadstring or load
local function Read(path)
    local file = assert(io.open(path))
    local text = file:read("*a")
    file:close()
    return text
end
local source = Read(os.getenv("QUI_CARD_SOURCE") or "QUI_Options/shared.lua")
local function Extract(first, last)
    local start = assert(source:find(first, 1, true))
    return source:sub(start, assert(source:find(last, start, true)) - 1)
end
local deferred = {}
local timer = {After = function(_, fn) deferred[#deferred + 1] = fn end}
local function Flush()
    local count = 0
    while #deferred > 0 do
        count = count + 1
        assert(count < 100, "layout must settle")
        table.remove(deferred, 1)()
    end
end
local function Region(parent)
    local region = {parent = parent, points = {}, height = 0, shown = true}
    function region:GetParent() return self.parent end
    function region:SetPoint(point, relative, relativePoint, x, y)
        for i, anchor in ipairs(self.points) do
            if anchor[1] == point then self.points[i] = {point, relative, relativePoint, x, y}; return end
        end
        self.points[#self.points + 1] = {point, relative, relativePoint, x, y}
    end
    function region:GetPoint(i) return unpackValues(self.points[i or 1]) end
    function region:GetNumPoints() return #self.points end
    function region:ClearAllPoints() self.points = {} end
    function region:SetAllPoints() end
    function region:SetWidth(value) self.width = value end
    function region:SetSize(width, height) self:SetWidth(width); self:SetHeight(height) end
    function region:GetWidth() return self.width or self.parent:GetWidth() end
    function region:SetHeight(value) self.height = value end
    function region:GetHeight() return self.height end
    function region:SetColorTexture() end
    function region:SetShown(value) self.shown = value end
    function region:IsShown() return self.shown end
    function region:Show() self.shown = true end
    function region:Hide() self.shown = false end
    function region:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    return region
end

local function Frame(_, _, parent)
    local frame = Region(parent)
    frame.children, frame.scripts = {}, {}
    if parent then parent.children[#parent.children + 1] = frame end
    function frame:SetParent(value)
        self.reparentCount = (self.reparentCount or 0) + 1
        if self.parent then
            for i, child in ipairs(self.parent.children) do
                if child == self then table.remove(self.parent.children, i); break end
            end
        end
        self.parent = value
        if value then value.children[#value.children + 1] = self end
    end
    function frame:GetParent() return self.parent end
    function frame:GetChildren() return unpackValues(self.children) end
    function frame:GetNumRegions() return 0 end
    function frame:CreateTexture() return Region(self) end
    function frame:CreateFontString()
        local text = Region(self)
        function text:GetFont() return "font", 11 end
        function text:SetFont() end
        function text:SetTextColor() end
        function text:SetText(value) self.text = value end
        function text:SetJustifyH() end
        function text:SetWordWrap(value) self.wrap = value end
        function text:SetNonSpaceWrap(value) self.nonSpace = value end
        function text:GetStringHeight() return math.ceil(#self.text * 5 / self:GetWidth()) * 12 end
        return text
    end
    function frame:SetScript(event, fn) self.scripts[event] = fn end
    function frame:HookScript(event, fn)
        self.hooks = self.hooks or {}
        self.hooks[event] = self.hooks[event] or {}
        self.hooks[event][#self.hooks[event] + 1] = fn
    end
    function frame:SetHeight(value)
        local previous = self.height
        self.height = value
        if value ~= previous then
            if self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self, self:GetWidth(), value) end
            for _, fn in ipairs(self.hooks and self.hooks.OnSizeChanged or {}) do fn(self, self:GetWidth(), value) end
        end
    end
    function frame:EnableMouse() end
    return frame
end
local ns = {QUI_Options = {}}
assert(compile(Read("core/settings_layout_shared.lua")))("QUI", ns)
local GUI = {Colors = {}, GetFontPath = function() return "font" end}
local helpers = {ApplyFontWithFallback = function() end}
local code = Extract("local function CreateSettingsCardGroup(", "local function CreatePreviewArea(")
    .. Extract("-- BEGIN setting row state", "-- END setting row state")
local loader = assert(compile("return function(ns, QUI, Helpers, CreateFrame, C_Timer)\n" .. code .. "\nend"))
loader()(ns, {GUI = GUI}, helpers, Frame, timer)
local options = ns.QUI_Options
local content = Frame()
content:SetWidth(800)
content:SetHeight(500)
local card = options.CreateSettingsCardGroup(content, -10)
local function Cell(label)
    local widget = Frame(nil, nil, content)
    widget:SetWidth(150)
    widget:SetHeight(22)
    widget._quiSearchID = label
    return options.BuildSettingRow(content, label, widget, "Description wraps too")
end
local adaptiveSlider = Frame(nil, nil, content)
adaptiveSlider:SetSize(236, 28)
adaptiveSlider._quiPreferredControlWidth = 236
adaptiveSlider._quiMinimumControlWidth = 196
local adaptiveRow = options.BuildSettingRow(content, "Out-of-Range Alpha", adaptiveSlider)
adaptiveRow:Layout(330)
assert(adaptiveSlider:GetWidth() == 232 and adaptiveRow:GetHeight() == 28,
    "slider must use available inline width before stacking its label")
adaptiveSlider._quiPinButton = Frame()
adaptiveSlider._quiPinButton:SetWidth(16)
adaptiveRow:Layout(305)
assert(adaptiveRow:GetHeight() == 28, "minimap slider must stay inline with a pin at 305 pixels")
adaptiveSlider._quiPinButton = nil
adaptiveRow:Layout(280)
assert(adaptiveSlider:GetWidth() == 196 and adaptiveRow:GetHeight() > 28,
    "narrow slider rows must stack without shrinking the usable track")
adaptiveRow:Layout(400)
assert(adaptiveSlider:GetWidth() == 236 and adaptiveRow:GetHeight() == 28,
    "slider preferred width must restore when the row grows")
local adaptiveDropdown = Frame(nil, nil, content)
adaptiveDropdown:SetSize(180, 28)
adaptiveDropdown._quiPreferredControlWidth = 180
adaptiveDropdown._quiMinimumControlWidth = 140
local dropdownRow = options.BuildSettingRow(content, "Pet Anchor", adaptiveDropdown)
dropdownRow:Layout(260)
assert(adaptiveDropdown:GetWidth() == 162 and dropdownRow:GetHeight() == 28,
    "dropdown must fit beside its label before stacking")
dropdownRow:Layout(210)
assert(adaptiveDropdown:GetWidth() == 140 and dropdownRow:GetHeight() > 28,
    "dropdown must retain readable minimum width when stacked")
dropdownRow:Layout(330)
assert(adaptiveDropdown:GetWidth() == 180 and dropdownRow:GetHeight() == 28,
    "dropdown must restore preferred width when space returns")
local left, right = Cell("A moderately long translated setting label"), Cell("Right setting")
local row = card.AddRow(left, right)
card.Finalize()
Flush()
local wideHeight = card.frame:GetHeight()
assert(left.reparentCount == 1 and right.reparentCount == 1,
    "unchanged pairs must not reparent during initial layout and deferred refresh")
assert(row:GetHeight() == math.max(left:GetHeight(), right:GetHeight()) + 4,
    "paired settings reserve four units of padding around their measured controls")
assert(select(5, left:GetPoint(1)) == -2 and select(5, right:GetPoint(1)) == -2,
    "paired controls share a compact, equal top inset")
assert(not row._stacked and row._centerDivider:IsShown(), "wide cards must pair fields")
assert(left._label.wrap and left._label.nonSpace, "translated labels must wrap")
assert(left._label:GetWidth() > 0, "label width must reserve space for the control")
local nextHeader = Frame(nil, nil, content)
nextHeader:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -10 - wideHeight - 14)
nextHeader:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -10 - wideHeight - 14)
local headerY = select(5, nextHeader:GetPoint(1))
local initialExtent = content:GetHeight()
content:SetWidth(480)
card.frame.scripts.OnSizeChanged()
Flush()
local narrowHeight = card.frame:GetHeight()
assert(row:GetHeight() == left:GetHeight() + right:GetHeight() + 8,
    "stacked settings keep a four-unit gap and four units of outer padding")
assert(select(5, right:GetPoint(1)) == -(left:GetHeight() + 6),
    "stacked controls follow the measured first cell without overlap")
assert(row._stacked and not row._centerDivider:IsShown(), "narrow cards must stack fields")
assert(narrowHeight > wideHeight, "stacking must grow the card")
assert(select(5, nextHeader:GetPoint(1)) == headerY - (narrowHeight - wideHeight), "following section must move by the card height delta")
assert(content:GetHeight() == initialExtent + narrowHeight - wideHeight, "scroll extent must grow")
assert(left._widget._quiSearchID == left._widgetLabel, "reflow must retain search identity")
content:SetWidth(800)
card.frame.scripts.OnSizeChanged()
Flush()
assert(card.frame:GetHeight() == wideHeight and content:GetHeight() == initialExtent, "wide layout must restore original extents")
assert(select(5, nextHeader:GetPoint(1)) == headerY, "following section must return without height drift")

local denseContent = Frame()
denseContent:SetWidth(900)
denseContent:SetHeight(400)
local dense = options.CreateSettingsCardGroup(denseContent, -10)
local denseCells, denseRows = {}, {}
for i = 1, 6 do
    local cell = Cell("Compact setting " .. i)
    cell._widget:SetWidth(30)
    denseCells[i] = cell
end
denseRows[1] = dense.AddRow(denseCells[1])
denseRows[2] = dense.AddRow(denseCells[2], denseCells[3])
denseRows[3] = dense.AddRow(denseCells[4], denseCells[5])
denseRows[4] = dense.AddRow(denseCells[6])
dense.Finalize()
Flush()
assert(dense.frame._quiColumnCount == 3, "wide compact cards must use three columns")
assert(denseCells[1]:GetParent() == denseCells[3]:GetParent(), "three consecutive settings share the first visual row")
assert(denseCells[4]:GetParent() == denseCells[6]:GetParent(), "remaining three settings share the second visual row")
assert(denseCells[1]:GetParent() ~= denseCells[4]:GetParent(), "settings retain their reading order across rows")
assert(not denseRows[3]:IsShown() and not denseRows[4]:IsShown(), "unused pair rows must not leave empty stripes")
local denseHeight = dense.frame:GetHeight()
for _, cell in ipairs(denseCells) do cell._widget:SetWidth(150) end
denseContent:SetWidth(700)
dense.frame.scripts.OnSizeChanged()
Flush()
assert(dense.frame._quiColumnCount == 2 and denseRows[3]:IsShown() and not denseRows[4]:IsShown(), "medium cards fill three two-column rows")
assert(denseCells[3]:GetParent() == denseRows[2], "two-column reflow retains reading order")
assert(dense.frame:GetHeight() > denseHeight, "three columns must reduce the compact card height")
for _, cell in ipairs(denseCells) do cell._widget:SetWidth(30) end
denseContent:SetWidth(900)
dense.frame.scripts.OnSizeChanged()
Flush()
assert(dense.frame:GetHeight() == denseHeight, "repeated responsive reflow must not accumulate height")
denseCells[6]._widget:SetWidth(220)
dense.frame.scripts.OnSizeChanged()
Flush()
assert(dense.frame._quiColumnCount == 3, "mixed cards retain compact columns around wider rows")
assert(denseCells[6]:GetParent() ~= denseCells[4]:GetParent() and denseCells[6]._label:GetWidth() >= 110,
    "wide controls retain a separate row with enough room for their labels")

local shortCard = options.CreateSettingsCardGroup(denseContent, -200)
local shortLeft, shortRight = Cell("One"), Cell("Two")
shortLeft._widget:SetWidth(30)
shortRight._widget:SetWidth(30)
shortCard.AddRow(shortLeft, shortRight)
shortCard.Finalize()
Flush()
assert(shortCard.frame._quiColumnCount == 2, "two settings must not leave an empty third column")
local pin = Region()
pin:SetWidth(20)
left._widget._quiPinButton = pin
left:Layout(240)
assert(left._label:GetWidth() == 240, "tight pinned controls must move below a full width label")
assert(left:GetHeight() >= left._label:GetStringHeight() + left._widget:GetHeight(), "vertical label layout must not overlap the control")
content:Hide()
content:SetWidth(480)
card.frame.scripts.OnSizeChanged()
Flush()
assert(card.frame:GetHeight() == wideHeight, "hidden cards must defer resize until shown")
content:Show()
card.frame.scripts.OnShow()
Flush()
assert(row._stacked, "show must apply the hidden width change")

_G.CreateFrame = Frame
_G.QUI = {GUI = GUI}
GUI.SetSearchContext = function() end
GUI.TeardownFrameTree = function(_, frame)
    for _, child in ipairs({frame:GetChildren()}) do child:Hide(); child:SetParent(nil) end
end
ns.Settings = {Util = {ShallowCopy = function(value)
    local copy = {}
    for key, item in pairs(value) do copy[key] = item end
    return copy
end}}
assert(loadfile(os.getenv("QUI_SCHEMA_SOURCE") or "core/settings/schema.lua"))("QUI", ns)
assert(loadfile("core/settings/renderer.lua"))("QUI", ns)
local cards = {}
local function RenderCard(host)
    local group = options.CreateSettingsCardGroup(host, -10)
    group.AddRow(Cell("First setting"), Cell("Second setting"))
    group.Finalize()
    host:SetHeight(group.frame:GetHeight() + 20)
    cards[#cards + 1] = group
    return host:GetHeight()
end
local features = {}
for _, id in ipairs({"first", "second"}) do
    features[id] = ns.Settings.Schema.Feature({id = id, sections = {
        {id = "settings", kind = "custom", render = RenderCard},
        {id = "after", kind = "custom", render = function(host) host:SetHeight(30); return 30 end},
    }})
end
ns.Settings.Registry = {GetFeature = function(_, id) return features[id] end}
ns.QUI_Options.PADDING = 15
local wrapperCode = source:sub((assert(source:find("local function MergeOptions(", 1, true))))
local wrappers = assert(compile("return function(ns, QUI, CreateFrame)\n" .. wrapperCode
    .. "\nreturn BuildFeatureTabPage, BuildFeatureStackPage\nend"))
local BuildPage, BuildStack = wrappers()(ns, _G.QUI, Frame)
local page = Frame()
page:SetWidth(800)
BuildPage(page, "first")
Flush()
local pageHost = page.children[1]
local initialPageHeight = page:GetHeight()
local runtime = pageHost._quiSettingsRuntime
local function AssertSectionBounds(active)
    local fractions = {TOPLEFT = 0, TOPRIGHT = 0, BOTTOMLEFT = 1, BOTTOMRIGHT = 1, RIGHT = 0.5, LEFT = 0.5}
    local function Top(frame)
        if frame == active.host then return 0 end
        local point, relative, relativePoint, _, offset = frame:GetPoint(1)
        return Top(relative) + relative:GetHeight() * fractions[relativePoint]
            - offset - frame:GetHeight() * fractions[point]
    end
    local function HorizontalBounds(frame)
        if frame == active.host then return 0, frame:GetWidth() end
        local left, right
        for index = 1, frame:GetNumPoints() do
            local point, relative, relativePoint, x = frame:GetPoint(index)
            local relativeLeft, relativeWidth = HorizontalBounds(relative)
            local position = relativeLeft + x + (relativePoint:find("RIGHT", 1, true) and relativeWidth or 0)
            if point:find("LEFT", 1, true) then left = position end
            if point:find("RIGHT", 1, true) then right = position end
        end
        return left, right and right - left or frame:GetWidth()
    end
    for _, id in ipairs(active.sectionOrder) do
        local frame = active.sectionHosts[id]
        local top = Top(frame)
        local left, width = HorizontalBounds(frame)
        local pad = active.surface.padding or 10
        assert(left == pad and width == active.host:GetWidth() - pad * 2,
            "schema section widths must follow the available page width across child-page changes")
        for index = 1, frame:GetNumPoints() do
            local point, relative, relativePoint, _, offset = frame:GetPoint(index)
            local anchoredTop = Top(relative) + relative:GetHeight() * fractions[relativePoint]
                - offset - frame:GetHeight() * fractions[point]
            assert(math.abs(anchoredTop - top) < 0.01,
                "schema section anchors must agree with their declared heights: " .. id)
        end
        assert(top >= 0 and top + frame:GetHeight() <= active.host:GetHeight(),
            "every schema section must stay within the measured scroll extent")
    end
end
AssertSectionBounds(runtime)
local sectionInitial = runtime.sectionHeights.settings
local afterInitialY = select(5, runtime.sectionHosts.after:GetPoint(1))
page:SetWidth(480)
cards[1].frame.scripts.OnSizeChanged()
Flush()
AssertSectionBounds(runtime)
local delta = runtime.sectionHeights.settings - sectionInitial
assert(delta > 0, "schema must update the resized section height")
assert(select(2, runtime.sectionHosts.after:GetPoint(1)) == runtime.sectionHosts.settings
    and select(3, runtime.sectionHosts.after:GetPoint(1)) == "BOTTOMLEFT"
    and select(5, runtime.sectionHosts.after:GetPoint(1)) == afterInitialY,
    "schema must follow the resized section bottom without changing its gap")
assert(page:GetHeight() == initialPageHeight + delta, "outer scroll extent must track deep schema height changes")
page:SetWidth(800)
cards[1].frame.scripts.OnSizeChanged()
Flush()
assert(page:GetHeight() == initialPageHeight, "deep schema wrappers must shrink without height drift")
AssertSectionBounds(runtime)
local singlePage = Frame()
singlePage:SetWidth(760)
ns.Settings.Schema:RenderFeature(ns.Settings.Schema.Feature({id = "singleEditor", sections = {
    {id = "settings", kind = "custom", render = function(host) host:SetHeight(200); return 200 end},
}}), singlePage, {surface = "tile"})
local singleRuntime = singlePage._quiSettingsRuntime
AssertSectionBounds(singleRuntime)
for _, width in ipairs({480, 900, 760}) do
    singlePage:SetWidth(width)
    for _, height in ipairs({1200, 300, 1800, 200}) do
        ns.Settings.Schema:ResizeSection(singleRuntime, "settings", height)
        AssertSectionBounds(singleRuntime)
    end
end
local stack = Frame()
stack:SetWidth(800)
BuildStack(stack, {"first", "second"})
Flush()
local stackHeight = stack:GetHeight()
local secondHeader = stack.children[3]
local function AnchorY(frame)
    if frame == stack then return 0 end
    local _, relative, relativePoint, _, y = frame:GetPoint(1)
    return AnchorY(relative) + y - (relativePoint == "BOTTOMLEFT" and relative:GetHeight() or 0)
end
local secondHeaderY = AnchorY(secondHeader)
local firstStackCard = cards[2]
local stackCardHeight = firstStackCard.frame:GetHeight()
stack:SetWidth(480)
firstStackCard.frame.scripts.OnSizeChanged()
Flush()
local stackDelta = firstStackCard.frame:GetHeight() - stackCardHeight
assert(stack:GetHeight() == stackHeight + stackDelta, "stacked feature scroll extent must grow")
assert(AnchorY(secondHeader) == secondHeaderY - stackDelta, "following feature header must move")
stack:SetWidth(800)
firstStackCard.frame.scripts.OnSizeChanged()
Flush()
assert(stack:GetHeight() == stackHeight and AnchorY(secondHeader) == secondHeaderY, "stacked feature extents must restore")
features.short = ns.Settings.Schema.Feature({id = "short", sections = {
    {id = "setting", kind = "custom", render = function(host) host:SetHeight(22); return 22 end},
}})
local shortStack = Frame()
shortStack:SetWidth(800)
BuildStack(shortStack, {"short", "second"})
Flush()
local shortHost = shortStack.children[2]
local followingHeader = shortStack.children[3]
assert(shortHost:GetHeight() < 80, "short settings must retain their measured height instead of a blank 80-unit slot")
assert(select(2, followingHeader:GetPoint(1)) == shortHost
    and select(3, followingHeader:GetPoint(1)) == "BOTTOMLEFT"
    and select(5, followingHeader:GetPoint(1)) == -12,
    "following feature starts after measured content and the standard section gap")

local builders = Read("core/settings_builders.lua")
local start = assert(builders:find("local function GetInitialLayoutY(", 1, true))
local finish = assert(builders:find("local function RenderWithTileChrome(", start, true))
local builderLoader = assert(compile("return function(CreateFrame, C_Timer, ns)\nlocal CARD_ROW_HEIGHT = 32\nlocal dualColumnSequence = 0\n"
    .. builders:sub(start, finish - 1) .. "\nreturn ApplyDualColumnLayoutWhenReady\nend"))
local applyColumns = builderLoader()(Frame, timer, ns)
local legacyParent = Frame()
legacyParent:SetWidth(900)
local legacySection = Frame(nil, nil, legacyParent)
local legacyBody = Frame(nil, nil, legacySection)
legacyBody:SetWidth(900)
legacySection._body = legacyBody
function legacySection:SetExpanded() end
local legacyCells = {}
for i = 1, 6 do
    local cell = Frame(nil, nil, legacyBody)
    cell:SetHeight(32)
    cell:SetPoint("TOPLEFT", legacyBody, "TOPLEFT", 0, -32 * i)
    cell.label = {}
    cell.track = Region(cell)
    cell.track:SetWidth(26)
    legacyCells[i] = cell
end
applyColumns(legacySection)
Flush()
assert(select(2, legacyCells[1]:GetPoint(1)) == select(2, legacyCells[3]:GetPoint(1)),
    "legacy forms must pack three consecutive compact toggles into one row")
local legacyHeight = legacyBody._contentHeight
legacyBody:SetWidth(520)
for _, fn in ipairs(legacyBody.hooks.OnSizeChanged) do fn(legacyBody, 520) end
Flush()
assert(select(5, legacyCells[1]:GetPoint(1)) ~= select(5, legacyCells[2]:GetPoint(1)),
    "legacy forms must stack adjacent controls below the shared breakpoint")
assert(legacyBody._contentHeight > legacyHeight, "legacy scroll extent must follow the responsive row count")
legacyBody:SetWidth(900)
for _, fn in ipairs(legacyBody.hooks.OnSizeChanged) do fn(legacyBody, 900) end
Flush()
assert(legacyBody._contentHeight == legacyHeight, "legacy reflow must shrink without height drift")

print("OK: options_settings_card_responsive_test")

local delayedContent = Frame()
delayedContent:SetWidth(900)
delayedContent:SetHeight(400)
local delayedCard = options.CreateSettingsCardGroup(delayedContent, -44)
for i = 1, 3 do
    local first, second = Cell("Compact A"), Cell("Compact B")
    first._widget:SetWidth(30)
    second._widget:SetWidth(30)
    delayedCard.AddRow(first, second)
end
local measuredHeight = delayedCard.frame.height
delayedCard.frame.GetHeight = function() return measuredHeight + 32 end
assert(delayedCard.Finalize() == measuredHeight,
    "finalizing a compact card must return its calculated height even while native bounds are stale")

local schemaSource = Read("QUI_Nameplates/nameplates/settings/nameplates_schema.lua")
local builderStart = assert(schemaSource:find("local function CreateSectionBuilder(", 1, true))
local builderCode = schemaSource:sub(builderStart, assert(schemaSource:find("local function RefreshNameplates(", builderStart, true)) - 1)
local sectionHost = Frame()
sectionHost:SetWidth(760)
local builderLoader = assert(compile("return function(ns, GetOptionsAPI, PrepareSectionHost, SetSearchContext, HEADER_GAP, DESCRIPTION_TEXT_COLOR, SECTION_BOTTOM_PAD)\n" .. builderCode .. "\nreturn CreateSectionBuilder end"))
local createBuilder = builderLoader()(ns, function() return options end, function() end, function() end, 22, {}, 6)
local builder = createBuilder(sectionHost, {}, {})
builder.Spacer(44)
local mixedCard = builder.Card()
for i = 1, 4 do
    local first, second = Cell("Compact A"), Cell("Compact B")
    first._widget:SetWidth(30)
    second._widget:SetWidth(i == 4 and 216 or 30)
    mixedCard.AddRow(first, second)
end
builder.CloseCard(mixedCard)
sectionHost:SetHeight(builder.Height())
assert(sectionHost:GetHeight() == 158, "nameplate cards must compact at ordinary docked widths before resize")
sectionHost:SetWidth(900)
Flush()
assert(sectionHost:GetHeight() == 158,
    "nameplate sections must settle to the compact card height after deferred width layout")

local coreSchema = Read("core/settings/schema.lua")
local flowStart = assert(coreSchema:find("local function LayoutSections(", 1, true))
local flowCode = coreSchema:sub(flowStart, assert(coreSchema:find("local function RenderSection(", flowStart, true)) - 1)
local layoutSections = assert(compile(flowCode .. "\nreturn LayoutSections"))()
local flowHost = Frame()
flowHost:SetWidth(900)
local firstSection, secondSection, thirdSection = Frame(nil, nil, flowHost), Frame(nil, nil, flowHost), Frame(nil, nil, flowHost)
local flow = {host = flowHost, surface = {padding = 10, topPadding = 6, bottomPadding = 16, sectionGap = 10},
    sectionOrder = {"first", "second", "third"}, sectionHosts = {first = firstSection, second = secondSection, third = thirdSection},
    sectionsById = {first = {gapAfter = 7}, second = {}, third = {}}, sectionHeights = {first = 126, second = 158, third = 158}}
layoutSections(flow)
local point, relative, relativePoint, x, y = secondSection:GetPoint(1)
assert(point == "TOPLEFT" and relative == firstSection and relativePoint == "BOTTOMLEFT" and x == 0 and y == -7,
    "sections must flow from the previous section bottom with the configured gap")
flow.sectionHeights.first = 90
layoutSections(flow)
assert(select(2, secondSection:GetPoint(1)) == firstSection and select(5, secondSection:GetPoint(1)) == -7,
    "compacting an earlier section must retain the same anchor and gap")
assert(flowHost:GetHeight() == 6 + 90 + 7 + 158 + 10 + 158 + 10 + 16,
    "flow pages must retain a measured scroll extent")

local flowingContent = Frame()
flowingContent:SetWidth(900)
flowingContent:SetHeight(400)
local flowing = options.CreateSettingsCardGroup(flowingContent, -10)
local flowingCells = {}
for i = 1, 6 do
    flowingCells[i] = Cell("Ordinary setting " .. i)
    flowingCells[i]._widget:SetWidth(200)
end
flowing.AddRow(flowingCells[1])
flowing.AddRow(flowingCells[2], flowingCells[3])
flowing.AddRow(flowingCells[4])
flowing.AddRow(flowingCells[5], flowingCells[6])
flowing.Finalize()
Flush()
assert(flowingCells[1]:GetParent() == flowingCells[2]:GetParent(),
    "ordinary settings must fill the available second column after a single field")
assert(flowingCells[3]:GetParent() == flowingCells[4]:GetParent(),
    "flow preserves field order across source row boundaries")
local flowingHeight = flowing.frame:GetHeight()
local visibleRows = 0
for _, child in ipairs({flowing.frame:GetChildren()}) do
    if child:IsShown() then visibleRows = visibleRows + 1 end
end
assert(visibleRows == 3, "six ordinary fields use three rows without empty full-width rows")
flowingContent:SetWidth(480)
flowing.frame.scripts.OnSizeChanged()
Flush()
for _, cell in ipairs(flowingCells) do assert(cell:IsVisible(), "narrow reflow retains every field") end
flowingContent:SetWidth(900)
flowing.frame.scripts.OnSizeChanged()
Flush()
assert(flowing.frame:GetHeight() == flowingHeight, "density reflow returns without height drift")

local groupSource = Read(arg[1] or "QUI_GroupFrames/groupframes/settings/group_frames_schema.lua")
local groupBuilderStart = assert(groupSource:find("local function CreateSectionBuilder(", 1, true))
local groupBuilderCode = groupSource:sub(groupBuilderStart,
    assert(groupSource:find("local function GetFontListWithDefault", groupBuilderStart, true)) - 1)
local groupBuilderLoader = assert(compile("return function(ns, GetOptionsAPI, PrepareSectionHost, SetSearchContext, GetSearchProviderKey, GetRenderContextMode, SECTION_BOTTOM_PAD)\n"
    .. groupBuilderCode .. "\nreturn CreateSectionBuilder end"))
local createGroupBuilder = groupBuilderLoader()(ns, function() return options end, function() end,
    function() end, function() return "groupFrames" end, function() return "party" end, 10)

for _, case in ipairs({{count = 1, trailing = 0}, {count = 1, trailing = 31}, {count = 3, trailing = 31}}) do
    local count = case.count
    local host = Frame()
    host:SetWidth(800)
    local build = createGroupBuilder(host, {}, {})
    build.Spacer(22)
    local groups, heights, offsets = {}, {}, {}
    for index = 1, count do
        local group = build.Card()
        group.AddRow(Cell("First setting"), Cell("Second setting"))
        build.CloseCard(group)
        groups[index], heights[index] = group, group.frame:GetHeight()
        offsets[index] = select(5, group.frame:GetPoint())
        if index < count then build.Spacer(7) end
    end
    local trailing = Frame(nil, nil, host)
    trailing:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -build.Height(0))
    build.Spacer(case.trailing)
    local initialHeight = build.Height(case.trailing == 0 and nil or 17)
    host:SetHeight(initialHeight)
    local trailingY = select(5, trailing:GetPoint())
    Flush()
    for cycle = 1, 3 do
        for _, width in ipairs({480, 800}) do
            host:SetWidth(width)
            local totalDelta = 0
            for index, group in ipairs(groups) do
                group.frame.scripts.OnSizeChanged()
                Flush()
                local delta = group.frame:GetHeight() - heights[index]
                if width == 480 then assert(delta > 0, "real group cards must grow when stacked") end
                assert(select(5, group.frame:GetPoint()) == offsets[index] - totalDelta,
                    "later group cards retain their gap after earlier cards resize")
                totalDelta = totalDelta + delta
            end
            assert(host:GetHeight() == initialHeight + totalDelta,
                ("group section extent must apply each shared LayoutRows delta exactly once (expected %s, got %s)")
                    :format(initialHeight + totalDelta, host:GetHeight()))
            assert(select(5, trailing:GetPoint()) == trailingY - totalDelta,
                "trailing editor must follow all card deltas without losing spacing")
            for _, group in ipairs(groups) do group.frame.scripts.OnSizeChanged() end
            Flush()
            assert(host:GetHeight() == initialHeight + totalDelta,
                "zero-delta layout must preserve the absolute group extent")
        end
    end
    createGroupBuilder(host, {}, {})
    assert(host._quiMeasureSettingsHeight == nil, "rebuilding must discard the previous card measurement")
end
print("OK: real Group Frames builder and shared responsive card extents")

assert(loadfile("core/settings/full_surface.lua"))("QUI", ns)
local embeddedStart = assert(groupSource:find("local function GetBuilderCursorY(", 1, true))
local embeddedEnd = assert(groupSource:find("local function RefreshGroupFrames(", embeddedStart, true))
local embeddedLoader = assert(compile("return function(FullSurface, CreateFrame)\n"
    .. groupSource:sub(embeddedStart, embeddedEnd - 1) .. "\nreturn RenderEmbeddedEditorSection end"))
for _, useFullSurface in ipairs({true, false}) do
    local renderEmbedded = embeddedLoader()(useFullSurface and ns.Settings.FullSurface or nil, Frame)
    local editor, auraCard
    local host = Frame()
    host:SetWidth(800)
    local feature = ns.Settings.Schema.Feature({id = "auraReflow", sections = {
        {id = "auras", kind = "custom", render = function(sectionHost, ctx)
            local builder = createGroupBuilder(sectionHost, ctx, {})
            auraCard = builder.Card()
            auraCard.AddRow(Cell("Enable Auras"), Cell("Editing Spec"))
            builder.CloseCard(auraCard)
            builder.Spacer(14)
            renderEmbedded(sectionHost, builder, function(editorHost)
                editor = editorHost
                editor:SetHeight(100)
                return 100
            end, {minHeight = 1})
            return builder.Height()
        end},
        {id = "targetedSpells", kind = "custom", render = function() return 160 end},
        {id = "dispelOverlay", kind = "custom", render = function() return 140 end},
    }})
    ns.Settings.Schema:RenderFeature(feature, host, {surface = "tile"})
    Flush()
    local active = host._quiSettingsRuntime
    local sectionHost = active.sectionHosts.auras
    local initialHeight = host:GetHeight()
    local initialSectionHeight = sectionHost:GetHeight()
    local initialCardHeight = auraCard.frame:GetHeight()
    local editorY = select(5, editor:GetPoint())
    local function Top(frame)
        if frame == host then return 0 end
        local _, relative, relativePoint, _, y = frame:GetPoint()
        return Top(relative) + y - (relativePoint == "BOTTOMLEFT" and relative:GetHeight() or 0)
    end
    local targetedY, dispelY = Top(active.sectionHosts.targetedSpells), Top(active.sectionHosts.dispelOverlay)
    for cycle = 1, 3 do
        for _, editorHeight in ipairs({400, 250, 100}) do
            local previousHeight = editor:GetHeight()
            editor:SetHeight(editorHeight)
            active.ctx:ResizeSection("auras", active.sectionHeights.auras + editorHeight - previousHeight)
            Flush()
            for _, width in ipairs({480, 800}) do
                sectionHost:SetWidth(width)
                auraCard.frame.scripts.OnSizeChanged()
                Flush()
                local cardDelta = auraCard.frame:GetHeight() - initialCardHeight
                local delta = editorHeight - 100 + cardDelta
                assert(sectionHost:GetHeight() == initialSectionHeight + delta,
                    "queued card layout must retain expanded aura height (expected "
                        .. (initialSectionHeight + delta) .. ", got " .. sectionHost:GetHeight() .. ")")
                assert(host:GetHeight() == initialHeight + delta,
                    "the aura page scroll extent must include editor and responsive card growth")
                assert(Top(active.sectionHosts.targetedSpells) == targetedY - delta,
                    "Targeted Spells must stay below expanded aura controls after deferred layout")
                assert(Top(active.sectionHosts.dispelOverlay) == dispelY - delta,
                    "Dispel Overlay must follow Targeted Spells after expansion and collapse")
                assert(select(5, editor:GetPoint()) == editorY - cardDelta,
                    "responsive cards must move the editor without counting its growth twice")
            end
        end
    end
end
print("OK: embedded aura expansion survives deferred card layout")

local sectionStart = assert(groupSource:find("local function RenderGeneralEnableSection", 1, true))
local sectionEnd = assert(groupSource:find("local function RenderGeneralCopySettingsSection", sectionStart, true))
local controls = {}
local groupDB = { party = {}, raid = {} }
function GUI:CreateFormCheckbox(parent, label, key, db)
    local widget = Frame(nil, nil, parent)
    widget:SetWidth(30)
    widget:SetHeight(24)
    widget._quiCompactKind = "toggle"
    controls[db == groupDB.party and "party" or db == groupDB.raid and "raid" or key] = widget
    return widget
end
function GUI:CreateFormDropdown(parent, label, choices, key)
    local widget = Frame(nil, nil, parent)
    widget:SetWidth(180)
    widget:SetHeight(30)
    controls[key] = widget
    return widget
end
local groupNS = {L = setmetatable({}, {__index = function(_, key) return key end})}
local sectionLoader = assert(compile("return function(ns, GetGUI, ResolveGroupFramesDB, SetSearchContext, CreateSearchContext, GetOptionsAPI, CreateSectionBuilder)\n"
    .. groupSource:sub(sectionStart, sectionEnd - 1) .. "\nreturn RenderGeneralEnableSection end"))
local renderEnable = sectionLoader()(groupNS, function() return GUI end,
    function() return {gfdb = groupDB, contextMode = "party"} end,
    function() end, function() return {} end, function() return options end,
    createGroupBuilder)
local groupHost = Frame()
groupHost:SetWidth(900)
groupHost:SetHeight(400)
local enableHeight = renderEnable(groupHost, {options = {contextMode = "party"}})
Flush()
local enableCell = controls.enabled:GetParent()
local enableRow = enableCell:GetParent()
local skinningRow = controls.externalSkinning:GetParent():GetParent()
assert(enableCell ~= groupHost and enableRow == controls.party:GetParent():GetParent()
    and enableRow == controls.raid:GetParent():GetParent(),
    "Group Frames master, party and raid toggles must share a measured row")
assert(skinningRow ~= enableRow and skinningRow:GetParent() == enableRow:GetParent()
    and skinningRow == controls.iconSkin:GetParent():GetParent(),
    "Skinning controls must share a separate measured row in the same card")
assert(select(5, skinningRow:GetPoint()) <= select(5, enableRow:GetPoint()) - enableRow:GetHeight(),
    "Skinning controls must sit below the enable toggles without overlap")
assert(enableHeight < 110, "Group Frames general settings must not reserve the old 142-unit gap")
local enableCard = enableCell:GetParent():GetParent()
local nextGroupSection = Frame(nil, nil, groupHost)
nextGroupSection:SetPoint("TOPLEFT", groupHost, "TOPLEFT", 0, -enableHeight - 14)
local initialGroupHeight = enableCard:GetHeight()
local initialGroupY = select(5, nextGroupSection:GetPoint())
groupHost:SetWidth(480)
enableCard.scripts.OnSizeChanged()
Flush()
assert(enableCard:GetHeight() > initialGroupHeight, "narrow Group Frames settings must stack")
assert(select(5, nextGroupSection:GetPoint()) == initialGroupY - (enableCard:GetHeight() - initialGroupHeight),
    "the next Group Frames section must follow the measured settings height")

local pinnedSource = Read(os.getenv("QUI_PINNED_SOURCE") or "QUI_ActionBars/actionbars/settings/action_bars_per_bar.lua")
local pinnedStart = assert(pinnedSource:find("local function BuildPinnedBarSection(", 1, true))
local pinnedCode = pinnedSource:sub(pinnedStart, assert(pinnedSource:find("local function PinnedLayoutRender(", pinnedStart, true)) - 1)
local prepareStart = pinnedSource:find("local function PrepareSettingsHost(", 1, true)
local prepareCode = prepareStart and pinnedSource:sub(prepareStart,
    assert(pinnedSource:find("local function RenderSettingsSection(", prepareStart, true)) - 1) or ""
local pinnedBuilder = assert(compile("return function(Schema, GetPerBarBuilder)\n" .. prepareCode .. pinnedCode .. "\nreturn BuildPinnedBarSection\nend"))()
local receivedWidth, receivedKey
local makePinned = pinnedBuilder({Section = function(section) return section end}, function()
    return function(host, key, width)
        assert(host.width == 880, "pinned action bar hosts must have explicit bounds before building controls")
        receivedWidth, receivedKey = width, key
        return 176
    end
end)
for _, key in ipairs({"totemBar", "raidMarkersBar", "bagBar", "extraActionButton", "zoneAbility"}) do
    local host = Frame()
    assert(makePinned("settings", key).build(host, {width = 900, surface = {padding = 10}}) == 176)
    assert(receivedWidth == 880 and receivedKey == key, "pinned pages must pass their actual content width to the existing builder")
end

local nativeParent = Frame()
nativeParent:SetWidth(900)
nativeParent:SetHeight(500)
function nativeParent:GetTop() return 500 end
local nativeCard = options.CreateSettingsCardGroup(nativeParent, -20)
nativeCard.frame:ClearAllPoints()
nativeCard.frame:SetPoint("TOPLEFT", nativeParent, "TOPLEFT", 15, -20)
nativeCard.frame:SetPoint("TOPRIGHT", nativeParent, "TOPRIGHT", -15, -20)
nativeCard.AddRow(Cell("Native layout setting"))
nativeCard.Finalize()
Flush()
local nativeFrame = nativeCard.frame
function nativeFrame:GetTop() if self.lostBounds then return nil end; return 480 end
local nativeGetWidth = nativeFrame.GetWidth
function nativeFrame:GetWidth() return self.lostBounds and 0 or nativeGetWidth(self) end
function nativeFrame:SetWidth(value) self.width = value; self.lostBounds = false end
local nativeShow = nativeFrame.Show
function nativeFrame:Show() self.showCount = (self.showCount or 0) + 1; nativeShow(self) end
if nativeFrame.scripts.OnUpdate then nativeFrame.scripts.OnUpdate(nativeFrame) end
nativeFrame.lostBounds = true
if nativeFrame.scripts.OnUpdate then nativeFrame.scripts.OnUpdate(nativeFrame) end
Flush()
assert(nativeFrame:GetWidth() == 870 and nativeFrame:GetTop() == 480,
    "a card that loses native bounds must recover the parent's inset width")
assert(nativeFrame:GetNumPoints() == 1 and nativeFrame.showCount == 1,
    "recovered cards must invalidate clipping with explicit bounds")
assert(nativeFrame.scripts.OnUpdate == nil, "native layout verification must remove its frame callback")
nativeParent:SetWidth(700)
for _, fn in ipairs(nativeParent.hooks.OnSizeChanged) do fn(nativeParent, 700) end
Flush()
assert(nativeFrame:GetWidth() == 670, "recovered cards must follow parent resizing")

-- A scrolled-out native card reports IsVisible=false while its page remains
-- shown. Scrolling it back does not fire OnShow, so resize must still reflow it.
do
    local priorVisible = nativeFrame.IsVisible
    nativeFrame.IsVisible = function() return false end
    -- Native anchored width can remain positive but stale in the resize callback.
    nativeFrame._quiRecoveredInset = nil
    nativeParent:SetWidth(520)
    for _, fn in ipairs(nativeParent.hooks.OnSizeChanged) do fn(nativeParent, 520) end
    Flush()
    assert(nativeFrame:GetWidth() == 490 and nativeFrame._quiColumnCount == 1,
        "scroll-clipped cards must reflow before returning to the viewport")
    nativeFrame.IsVisible = priorVisible
end

-- Reflow can reapply a stale explicit card width after the parent has already
-- settled. The next refresh must use the parent's available width again.
nativeFrame:SetWidth(670)
nativeFrame._quiRefreshSettingsRows()
Flush()
assert(nativeFrame:GetWidth() == 490 and nativeFrame._quiColumnCount == 1,
    "card reflow repairs stale bounds even when the parent width is unchanged")

-- Native GetWidth can still report the old anchor width immediately after
-- SetWidth. Packing must use the recovered parent width in that same pass.
local stableGetWidth = nativeFrame.GetWidth
function nativeFrame:GetWidth() return 670 end
nativeFrame._quiRefreshSettingsRows()
Flush()
assert(nativeFrame.width == 490 and nativeFrame._quiColumnCount == 1,
    "card packing must use the recovered width before native geometry catches up")
nativeFrame.GetWidth = stableGetWidth

-- A later sibling reflow can invalidate bounds after the one-shot native
-- verification has finished. The resize path must repair them as well.
nativeFrame._quiRecoveredInset = nil
nativeFrame:SetPoint("TOPRIGHT", nativeParent, "TOPRIGHT", -15, -20)
nativeParent:SetWidth(520)
nativeFrame.lostBounds = true
nativeFrame.scripts.OnSizeChanged()
Flush()
assert(nativeFrame:GetWidth() == 490 and nativeFrame:GetTop() == 480,
    "late resize must recover invalid card bounds after initial verification")
assert(nativeFrame:GetNumPoints() == 1 and nativeFrame._quiColumnCount == 1,
    "recovered card must lay out against the actual narrow width")
nativeParent:SetWidth(800)
for _, fn in ipairs(nativeParent.hooks.OnSizeChanged) do fn(nativeParent, 800) end
Flush()
assert(nativeFrame:GetWidth() == 770 and nativeFrame._quiColumnCount == 2,
    "late recovery must keep following parent width changes")

local nativePage = Frame()
nativePage:SetWidth(900)
nativePage:SetHeight(500)
function nativePage:GetTop() return 500 end
ns.Settings.Schema:RenderFeature(features.first, nativePage, {surface = "tile"})
local nativeRuntime = nativePage._quiSettingsRuntime
Flush()
local nativeSection = nativeRuntime.sectionHosts.settings
function nativeSection:GetTop() if self.lostBounds then return nil end; return 480 end
local sectionGetWidth = nativeSection.GetWidth
function nativeSection:GetWidth() return self.lostBounds and 0 or sectionGetWidth(self) end
function nativeSection:SetWidth(value) self.width = value; self.lostBounds = false end
if nativeSection.scripts.OnUpdate then nativeSection.scripts.OnUpdate(nativeSection) end
nativeSection.lostBounds = true
if nativeSection.scripts.OnUpdate then nativeSection.scripts.OnUpdate(nativeSection) end
Flush()
assert(nativeSection:GetWidth() == 880 and nativeSection:GetTop() == 480,
    "a schema section that loses native bounds must recover its inset width")
assert(nativeSection:GetNumPoints() == 1 and nativeSection.scripts.OnUpdate == nil,
    "recovered schema sections must retain the previous-section flow and stop frame verification")
nativePage:SetWidth(700)
for _, fn in ipairs(nativePage.hooks.OnSizeChanged) do fn(nativePage, 700) end
Flush()
assert(nativeSection:GetWidth() == 680, "recovered schema sections must follow parent resizing")

local singleCard = options.CreateSettingsCardGroup(denseContent, -300)
local singleCell = Cell("Standalone toggle")
singleCell._widget:SetWidth(30)
singleCard.AddRow(singleCell)
singleCard.Finalize()
Flush()
assert(select(3, singleCell:GetPoint(2)) == "TOP", "a single setting must end at its column boundary")
assert(singleCell._label:GetWidth() < 450, "single settings must not stretch their label across the card")

local tailCard = options.CreateSettingsCardGroup(denseContent, -350)
local tailCells = {}
for i=1,4 do
    local cell=Cell("Toggle "..i)
    cell._widget:SetWidth(26)
    tailCells[i]=cell
    tailCard.AddRow(cell)
end
tailCard.Finalize()
Flush()
assert(tailCells[4]:GetWidth()==tailCells[1]:GetWidth(), "an unmatched toggle after three columns must retain that column width")

assert(singleCell:GetParent()._centerDivider:IsShown(), "a singleton card setting retains its column-ending divider")
assert(tailCells[4]:GetParent()._centerDivider:IsShown(), "a trailing third-column setting retains its divider")
assert(not tailCells[4]:GetParent()._thirdDivider:IsShown(), "empty columns do not acquire extra dividers")

local actionCard = options.CreateSettingsCardGroup(denseContent, -400)
local actions = Frame()
actions._quiFullWidth = true
local actionWidth
actions.Layout = function(self, width) actionWidth = width; return 28 end
actionCard.AddRow(actions)
actionCard.Finalize()
Flush()
assert(actionWidth > denseContent:GetWidth() * .8, "full-width actions must use the complete card row")
assert(not actions:GetParent()._centerDivider:IsShown(), "full-width actions must not show a half-column divider")

local dockedContent = Frame()
dockedContent:SetWidth(660)
dockedContent:SetHeight(400)
local dockedCard = options.CreateSettingsCardGroup(dockedContent, -10)
local compactCells = {}
for i = 1, 6 do
    compactCells[i] = Cell("Short toggle " .. i)
    compactCells[i]._widget:SetWidth(26)
end
for i = 1, 6, 2 do dockedCard.AddRow(compactCells[i], compactCells[i + 1]) end
dockedCard.Finalize()
Flush()
assert(dockedCard.frame._quiColumnCount == 3, "docked-width compact controls must use three columns")
assert(compactCells[1]:GetParent() == compactCells[3]:GetParent(), "docked cards must pack three controls in reading order")
local compactHeight = dockedCard.frame:GetHeight()
compactCells[2]._label.GetStringWidth = function() return 260 end
dockedCard.frame.scripts.OnSizeChanged()
Flush()
assert(compactCells[1]:GetParent() ~= compactCells[3]:GetParent(), "long translated labels must keep two-column space")
assert(dockedCard.frame:GetHeight() > compactHeight, "long-label fallback must update the content height")
assert(not ns.QUI_SettingsLayoutShared.FitsThreeColumns(compactCells[1]._label, left._widget, 660), "wide controls must retain two-column space")
legacyBody:SetWidth(660)
for _, fn in ipairs(legacyBody.hooks.OnSizeChanged) do fn(legacyBody, 660) end
Flush()
assert(select(2, legacyCells[1]:GetPoint(1)) == select(2, legacyCells[3]:GetPoint(1)), "legacy toggle forms must also use three columns at docked width")
print("OK: docked three-column cards and legacy forms")

local moduleSource = Read(os.getenv("QUI_MODULES_SOURCE") or "core/settings/content/modules_page.lua")
local moduleStart = assert(moduleSource:find("local function BuildModuleCell(", 1, true))
local moduleEnd = assert(moduleSource:find("local function RelayoutVisibleRows(", moduleStart, true))
local moduleLoader = assert(compile("return function(Shared, GUI, CreateModuleTogglePill)\n" .. moduleSource:sub(moduleStart, moduleEnd - 1) .. "\nreturn BuildModuleCell end"))
local moduleCellBuilder = moduleLoader()(options, GUI, function(parent)
    local pill = Frame(nil, nil, parent)
    pill:SetSize(26, 14)
    return pill
end)
local moduleCard = options.CreateSettingsCardGroup(dockedContent, -150)
local moduleCells = {}
for i = 1, 6 do
    moduleCells[i] = moduleCellBuilder(moduleCard.frame, { id = "module" .. i, label = "Module " .. i, entry = {} })
    assert(moduleCells[i]._label and moduleCells[i]._widget == moduleCells[i]._pill, "module toggles must participate in shared responsive setting rows")
end
for i = 1, 6, 2 do moduleCard.AddRow(moduleCells[i], moduleCells[i + 1]) end
moduleCard.Finalize()
Flush()
assert(moduleCard.frame._quiColumnCount == 3, "General module toggles must use three columns at docked width")
print("OK: General uses shared three-column module cells")

local dualCard = options.CreateSettingsCardGroup(dockedContent, -200, { maxColumns = 2 })
local dualCells = {}
for i = 1, 6 do
    dualCells[i] = Cell("Toggle " .. i)
    dualCells[i]._widget:SetWidth(26)
    dualCard.AddRow(dualCells[i])
end
dualCard.Finalize()
Flush()
assert(dualCard.frame._quiColumnCount == 2, "two-column flyouts must retain two columns even when three would fit")
assert(dualCells[1]:GetParent() == dualCells[2]:GetParent(), "flyout rows must pair controls in reading order")
assert(dualCells[1]:GetParent() ~= dualCells[3]:GetParent(), "third flyout control must start the next row")
print("OK: explicit dual-column card layout")

do
    local t = { headers = {}, cards = {}, delayed = true }
    ns.L = setmetatable({}, { __index = function(_, key) return key end })
    options.CreateAccentDotLabel = function(parent, title)
        local header = Frame(nil, nil, parent)
        header.title = title
        header:SetHeight(20)
        t.headers[#t.headers + 1] = header
        return header
    end
    function GUI:CreateLabel(parent, text)
        local label = parent:CreateFontString()
        label:SetText(text)
        return label
    end
    function GUI:CreateFormEditBox(parent)
        local widget = Frame(nil, nil, parent)
        widget:SetSize(180, 28)
        return widget
    end
    function GUI:SetSearchSection() end
    t.createCard = options.CreateSettingsCardGroup
    options.CreateSettingsCardGroup = function(...)
        local card = t.createCard(...)
        t.cards[#t.cards + 1] = card
        local getHeight = card.frame.GetHeight
        card.frame.GetHeight = function(self)
            if t.delayed then return 0 end
            return getHeight(self)
        end
        return card
    end
    t.source = Read("QUI_Reminders/spell_reminders/settings/spell_reminders.lua")
    t.finish = assert(t.source:find("function O.Choices", 1, true))
    assert(compile(t.source:sub(1, t.finish - 1)))("QUI", ns)
    function ns.SpellReminderOptions.Layout(host)
        local layout = ns.QUI_SettingsLayoutShared.MakeLayout(host)
        layout.content = host
        return layout
    end
    _G.C_Spell = { GetSpellInfo = function(id) return { name = "Offensive Buff " .. id } end }
    assert(loadfile("QUI_Reminders/spell_reminders/model.lua"))("QUI", ns)
    assert(loadfile("QUI_Reminders/spell_reminders/catalog.lua"))("QUI", ns)
    assert(loadfile("QUI_Reminders/spell_reminders/settings/spell_reminder_tracking.lua"))("QUI", ns)
    t.host = Frame()
    t.host:SetWidth(660)
    ns.SpellReminderOptions.builders.buffs(t.host, ns.SpellReminderModel.New(10060))
    t.assertBounds = function()
        assert(#t.cards == #t.headers and #t.cards == 16,
            "Tracked Buffs must render its list settings, 13 class cards, potions and custom IDs")
        for index = 1, #t.cards - 1 do
            local card = t.cards[index].frame
            local cardTop = -select(5, card:GetPoint(1))
            local nextTop = -select(5, t.headers[index + 1]:GetPoint(1))
            assert(nextTop >= cardTop + card._quiMeasuredHeight + 14,
                "Tracked Buffs heading " .. t.headers[index + 1].title .. " overlaps its preceding card")
        end
        local last = t.cards[#t.cards].frame
        assert(t.host:GetHeight() >= -select(5, last:GetPoint(1)) + last._quiMeasuredHeight,
            "Tracked Buffs scroll extent must contain the final card")
    end
    t.assertBounds()
    t.delayed = false
    Flush()
    t.assertBounds()
    t.assertControls = function()
        t.controls = 0
        for index = 2, #t.cards - 1 do
            for _, row in ipairs({ t.cards[index].frame:GetChildren() }) do
                for _, cell in ipairs({ row:GetChildren() }) do
                    if cell._widget then
                        t.controls = t.controls + 1
                        assert(cell:IsVisible() and cell._widget:IsVisible(),
                            "each tracked buff control must remain visible after deferred layout")
                    end
                end
            end
        end
        assert(t.controls == #ns.SpellReminderModel.buffs,
            "deferred reflow must retain every catalogued tracked buff control")
    end
    t.assertControls()
    for _, width in ipairs({ 480, 900, 480 }) do
        t.host:SetWidth(width)
        for _, callback in ipairs(t.host.hooks.OnSizeChanged) do callback(t.host, width) end
        Flush()
        t.assertBounds()
        t.assertControls()
    end
    options.CreateSettingsCardGroup = t.createCard
    print("OK: Tracked Buffs cards reserve calculated height before native bounds settle")
end


do
    local source = Read("QUI_Options/aura_elements_editor.lua")
    local first = assert(source:find("local function RenderDetail(", 1, true))
    local last = assert(source:find("local function RelayoutList(", first, true))
    local state, controls = { basics = true }, {}
    local function BuildFields(ctx)
        local header = Frame(nil, nil, ctx.detailArea)
        ctx.BeginDetailSection(header, 28, "basics")
        for _, label in ipairs({"Max Icons", "Icon Size"}) do
            local widget = Frame(nil, nil, ctx.detailArea)
            widget:SetSize(236, 28)
            widget._quiPreferredControlWidth, widget._quiMinimumControlWidth = 236, 196
            ctx.AddFormRow(label, widget)
            controls[#controls + 1] = widget._quiSettingCell
        end
    end
    local loader = assert(compile("return function(CreateFrame, GetOptionsAPI, sectionState, AddFilterStripConfig, ns)\n"
        .. "local PAD, COL_GAP, FORM_ROW = 10, 16, 28\n"
        .. source:sub(first, last - 1) .. "\nreturn RenderDetail end"))
    local render = loader()(Frame, function() return options end, function() return state end, BuildFields, ns)
    local detail = Frame(); detail:SetWidth(800)
    local ctx = { detailArea = detail, caps = {singleStrip = true}, _detailRowPool = {},
        ClearDetailWidgets = function() end, RegisterDetailWidget = function() end }
    local element = {id = "responsive", mode = "filterStrip"}
    local wide = render(ctx, element)
    assert(#controls == 2 and controls[1]._label.wrap,
        "aura details must use shared setting-row measurement")
    assert(controls[1]._label:GetWidth() >= 80 and controls[2]._label:GetWidth() >= 80,
        "aura slider labels must reserve readable width")
    local row = controls[1]._quiDetailRow
    assert(row == controls[2]._quiDetailRow and row._quiColDiv:IsShown())
    detail:SetWidth(480)
    local narrow = ctx.RelayoutDetail()
    assert(narrow > wide and not row._quiColDiv:IsShown(),
        "narrow aura details stack controls and grow their measured height")
    assert(select(5, controls[2]:GetPoint(1)) <= -controls[1]:GetHeight(),
        "stacked aura controls cannot overlap")
    assert(controls[1]._label:GetWidth() >= 80 and controls[2]._label:GetWidth() >= 80,
        "narrow aura slider labels stay readable")
    ctx.SetDetailSectionExpanded("basics", false)
    local collapsed = detail:GetHeight()
    assert(collapsed < narrow and not row:IsShown(), "disclosure must still hide its detail rows")
    ctx.SetDetailSectionExpanded("basics", true)
    assert(detail:GetHeight() == narrow and row:IsShown())
    for _ = 1, 3 do
        detail:SetWidth(800); assert(ctx.RelayoutDetail() == wide)
        detail:SetWidth(480); assert(ctx.RelayoutDetail() == narrow)
    end
    print("OK: aura details reuse shared measured rows across width and disclosure changes")
end

-- Real Buff/Debuff provider plus the shared card/composer. Native resize fires
-- card and embedded-editor height changes independently, in either order.
do
    local t = { cards = {}, editors = {}, callbacks = {}, headers = {} }
    local createCard = options.CreateSettingsCardGroup
    options.CreateSettingsCardGroup = function(...)
        local card = createCard(...)
        t.cards[#t.cards + 1] = card
        return card
    end
    options.CreateAccentDotLabel = function(parent, title)
        local header = Frame(nil, nil, parent)
        header:SetHeight(20)
        header.title = title
        t.headers[#t.headers + 1] = header
        return header
    end
    GUI.CreateFormToggle = GUI.CreateFormCheckbox
    function GUI:CreateFormSlider(parent)
        local widget = Frame(nil, nil, parent)
        widget:SetSize(236, 28)
        widget._quiPreferredControlWidth, widget._quiMinimumControlWidth = 236, 196
        return widget
    end
    local db = { buffBorders = { buffAuras = {}, debuffAuras = {} } }
    options.GetDB = function() return db end
    ns.QUI_AuraElementsEditor = { RenderAuras = function(host, auras, _, _, opts)
        local key = auras == db.buffBorders.buffAuras and "buff" or "debuff"
        t.editors[key], t.callbacks[key] = host, opts.onLayoutChanged
        host:SetHeight(80)
        return 80
    end }
    assert(loadfile("QUI_ActionBars/actionbars/settings/action_bars_buffdebuff_content.lua"))("QUI", ns)
    t.host = Frame(); t.host:SetWidth(800)
    ns.QUI_BuffDebuffOptions.BuildBuffDebuffTab(t.host)
    Flush()
    local ordered = {t.headers[1], t.cards[1].frame, t.headers[2], t.cards[2].frame,
        t.editors.buff, t.headers[3], t.cards[3].frame, t.editors.debuff}
    local origins, heights = {}, {}
    for index, frame in ipairs(ordered) do
        origins[index], heights[index] = select(5, frame:GetPoint()), frame:GetHeight()
    end
    local initialHeight = t.host:GetHeight()
    local function AssertFlow()
        local delta = 0
        for index, frame in ipairs(ordered) do
            local y = select(5, frame:GetPoint())
            assert(y == origins[index] - delta,
                ("Buff/Debuff frame %s must retain preceding card/editor deltas: expected %s, got %s")
                    :format(index, origins[index] - delta, y))
            delta = delta + frame:GetHeight() - heights[index]
        end
        assert(t.host:GetHeight() == initialHeight + delta,
            "Buff/Debuff scroll extent must apply card and editor changes exactly once")
    end
    local function SetEditor(key, height)
        t.editors[key]:SetHeight(height)
        t.callbacks[key](height)
        Flush()
    end
    local function SetWidth(width)
        t.host:SetWidth(width)
        for _, card in ipairs(t.cards) do card.frame.scripts.OnSizeChanged() end
        Flush()
    end
    AssertFlow()
    for _ = 1, 3 do
        SetEditor("buff", 230); AssertFlow()
        SetWidth(480); AssertFlow()
        SetEditor("buff", 340); AssertFlow()
        SetEditor("debuff", 270); AssertFlow()
        SetWidth(800); AssertFlow()
        SetEditor("buff", 230); AssertFlow()
        SetEditor("debuff", 180); AssertFlow()
        SetEditor("buff", 340); AssertFlow()
        SetWidth(480); AssertFlow()
        SetEditor("buff", 80); AssertFlow()
        SetEditor("debuff", 80); AssertFlow()
        SetWidth(800); AssertFlow()
        SetEditor("buff", 80); AssertFlow()
    end
    options.CreateSettingsCardGroup = createCard
    print("OK: actual Buff/Debuff provider preserves card and editor reflow in either order")
end

-- Nested custom bodies must move following sections and extend the outer scroll.
do
    local outer = Frame()
    outer:SetWidth(700); outer:SetHeight(500)
    local body = Frame(nil, nil, outer)
    body:SetPoint("TOPLEFT", outer, "TOPLEFT", 15, -10); body:SetHeight(100)
    local following = Frame(nil, nil, outer)
    following:SetPoint("TOPLEFT", outer, "TOPLEFT", 15, -130)
    ns.QUI_SettingsLayoutShared.WatchContentHeight(body, outer)
    body:SetHeight(400)
    assert(select(5, following:GetPoint(1)) == -430 and outer:GetHeight() == 800,
        "compact custom body expansion must preserve following settings and scroll extent")
    body:SetHeight(100)
    assert(select(5, following:GetPoint(1)) == -130 and outer:GetHeight() == 500,
        "normal width must restore the original extent without drift")
    local label = outer:CreateFontString()
    label:SetPoint("TOPLEFT", outer, "TOPLEFT", 15, -10)
    label:SetText(string.rep("text ", 60))
    ns.QUI_SettingsLayoutShared.BindWrappedLabel(label, outer, 15)
    local originalHeight = label:GetHeight()
    outer:SetWidth(350)
    for _, hook in ipairs(outer.hooks.OnSizeChanged) do hook(outer, 350, outer:GetHeight()) end
    assert(label:GetWidth() == 320 and label:GetHeight() > originalHeight,
        "document text must wrap to the compact width")
    assert(select(5, following:GetPoint(1)) == -130 - label:GetHeight() + originalHeight,
        "wrapped text must push the following content down")
end

do
    local outer = Frame(); outer:SetWidth(700); outer:SetHeight(500)
    local L = ns.QUI_SettingsLayoutShared.MakeLayout(outer)
    local first = Frame(nil, nil, outer)
    L.placeCustom(first, 1)
    first:SetHeight(100)
    local nextBlock = Frame(nil, nil, outer)
    L.placeCustom(nextBlock, 50)
    assert(select(5, nextBlock:GetPoint(1)) == -124,
        "blocks placed after measured content grows must start below its current height")
end

-- Height changes must not recursively remeasure all text in a document.
do
    local outer = Frame(); outer:SetWidth(700); outer:SetHeight(500)
    local reads = 0
    for i = 1, 40 do
        local label = outer:CreateFontString()
        label:SetPoint("TOPLEFT", outer, "TOPLEFT", 15, -i * 50)
        label:SetText(string.rep("text ", 60))
        local measure = label.GetStringHeight
        label.GetStringHeight = function(self) reads = reads + 1; return measure(self) end
        ns.QUI_SettingsLayoutShared.BindWrappedLabel(label, outer, 15)
    end
    reads = 0
    outer:SetHeight(600)
    assert(reads == 0, "height-only notifications must not remeasure document text")
    outer:SetWidth(350)
    for _, hook in ipairs(outer.hooks.OnSizeChanged) do hook(outer, 350, outer:GetHeight()) end
    assert(reads == 40, "each document label must be measured once per width change")
end

-- Nested hosts retain their source width even when native anchors still resolve
-- against the preceding editor's previous width.
do
    local outer = Frame(); outer:SetWidth(700); outer:SetHeight(500)
    function outer:GetTop() return 100 end
    local host = Frame(nil, nil, outer)
    function host:GetTop() return 90 end
    ns.QUI_SettingsLayoutShared.MakeLayout(outer, nil, -40,
        {padding = 0, explicitWidth = true}).placeCustom(host, 100)
    assert(host:GetNumPoints() == 1 and host:GetWidth() == 700)
    for _, width in ipairs({480, 800, 480, 700}) do
        outer:SetWidth(width)
        for _, callback in ipairs(outer.hooks.OnSizeChanged) do callback(outer, 700) end
        assert(host:GetWidth() == width, "nested content width must follow the settled parent width")
        assert(select(5, host:GetPoint(1)) == -40, "width changes must preserve vertical placement")
    end
end

-- WoW may deliver old-width notifications while measuring text changes height.
-- Coalesce those notifications and read native width after the layout settles.
do
    local oldTimer = C_Timer
    C_Timer = timer
    local outer = Frame(); outer:SetWidth(700); outer:SetHeight(1200)
    local labels, reads = {}, 0
    for i = 1, 20 do
        local label = outer:CreateFontString()
        label:SetPoint("TOPLEFT", outer, "TOPLEFT", 15, -i * 50)
        label:SetText(string.rep("text ", 60))
        local measure = label.GetStringHeight
        label.GetStringHeight = function(self) reads = reads + 1; return measure(self) end
        ns.QUI_SettingsLayoutShared.BindWrappedLabel(label, outer, 15)
        labels[#labels + 1] = label
    end
    Flush(); reads = 0
    for _, callback in ipairs(outer.hooks.OnSizeChanged) do callback(outer, 700) end
    outer:SetWidth(350)
    for _, callback in ipairs(outer.hooks.OnSizeChanged) do callback(outer, 700) end
    assert(reads == 0, "native resize notifications must defer text measurement")
    Flush()
    assert(reads == 20, "settled resize must measure each label once without recursive height layout")
    for _, label in ipairs(labels) do assert(label:GetWidth() == 320) end
    C_Timer = oldTimer
end

do
    local host = Frame(); host:SetWidth(800); host:SetHeight(500)
    local detachedWrites, initialHooks = 0
    for rebuild = 1, 12 do
        for _, child in ipairs({host:GetChildren()}) do
            child:Hide()
            child:ClearAllPoints()
            child:SetParent(nil)
            local setWidth = child.SetWidth
            child.SetWidth = function(self, width)
                detachedWrites = detachedWrites + 1
                setWidth(self, width)
            end
        end
        host:SetWidth(800)
        local layout = ns.QUI_SettingsLayoutShared.MakeLayout(host, nil, nil, {explicitWidth = true})
        local group = layout.sectionAt()
        group.AddRow(Cell("First setting"), Cell("Second setting"))
        layout.closeSection(group)
        local custom = Frame(nil, nil, host)
        function custom:GetTop() return 100 end
        layout.placeCustom(custom, 50)
        layout.finish()
        Flush()
        initialHooks = initialHooks or #host.hooks.OnSizeChanged
        assert(#host.hooks.OnSizeChanged == initialHooks,
            "page rebuilds must not accumulate native parent resize hooks")
        assert(detachedWrites == 0,
            "rebuilding must not lay out detached widgets")
        local wideHeight = group.frame:GetHeight()
        host:SetWidth(480)
        for _, callback in ipairs(host.hooks.OnSizeChanged) do callback(host, 480, host:GetHeight()) end
        Flush()
        assert(group.frame:GetHeight() > wideHeight and custom:GetWidth() == 450,
            "the latest rebuilt page must still resize its cards and custom content")
        assert(detachedWrites == 0,
            "parent resize must not reach widgets from previous page builds")
    end
end
