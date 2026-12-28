-- Exercise the runtime against the two native ScrollBox layouts, without a client.
local function noop() end
local function forbidden() error("addon attempted a protected action") end
local secret = setmetatable({}, {
    __tostring = forbidden, __index = forbidden, __lt = forbidden, __le = forbidden,
})
local opaque = setmetatable({}, { __index = forbidden })
local function IsSecret(value) return rawequal(value, secret) end

local methods = {}
for _, name in ipairs({
    "SetWidth", "SetHeight", "SetClampedToScreen", "SetJustifyH", "SetPoint",
    "ClearAllPoints", "SetTextColor", "EnableMouseWheel", "SetTextInsets",
    "SetMaxLetters", "SetAutoFocus", "SetCursorPosition", "SetVertexColor", "SetColorTexture",
}) do methods[name] = noop end
local function Frame(parent)
    local f = setmetatable({parent = parent, shown = true, events = {}, children = {}}, {__index = methods})
    if parent then parent.children[#parent.children + 1] = f end
    return f
end
function methods:GetParent() return self.parent end
function methods:SetAllPoints(target) self.anchor = target end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:GetWidth() return self.width or 1600 end
function methods:GetLeft() return 0 end
function methods:GetRight() return 600 end
function methods:GetFrameLevel() return self.level or 3 end
function methods:SetFrameLevel(level) self.level = level end
function methods:EnableMouse(enabled) self.mouse = enabled end
function methods:IsMouseMotionFocus() return self.focusedByMouse == true end
function methods:SetScript(event, handler) self[event] = handler end
function methods:HookScript(event, handler)
    assert(not self[event], "duplicate hook")
    self[event] = handler
end
function methods:RegisterEvent(event) self.events[event] = true end
function methods:UnregisterAllEvents() self.events = {} end
function methods:CreateTexture() return Frame(self) end
function methods:SetText(text) assert(not IsSecret(text)); self.text = text end
function methods:GetText() return self.text end
function methods:HighlightText() self.highlight = true end
function methods:SetEnabled(enabled) self.enabled = enabled end
function methods:IsEnabled() return self.enabled end
function methods:SetFocus() self.focus = true end
function methods:HasFocus() return self.focus end
function methods:ClearFocus()
    local focused = self.focus
    self.focus = nil
    if focused and self.OnEditFocusLost then self:OnEditFocusLost() end
end
function methods:SetShown(shown)
    if self.shown == shown then return end
    self.shown = shown
    if shown and self.OnShow then self:OnShow() end
    if not shown and self.OnHide then self:OnHide() end
end
function methods:Hide() self:SetShown(false) end
function methods:Show() self:SetShown(true) end
function methods:IsShown() return self.shown end
function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function methods:GetDataProvider() return self.elements end
function methods:FindElementDataByPredicate(test)
    for _, element in ipairs(self.elements) do if test(element) then return element end end
end
function methods:ScrollToElementDataByPredicate(test)
    self.scrolled = self:FindElementDataByPredicate(test)
end
function methods:Child(key, value)
    for _, child in ipairs(self.children) do if child[key] == value then return child end end
    error("missing " .. key .. "=" .. tostring(value))
end
local function Panel()
    local panel = Frame()
    panel.ScrollBox, panel.SignUpButton = Frame(panel), Frame(panel)
    panel.SignUpButton:SetEnabled(true)
    panel:Hide()
    return panel
end

local function AutoCompleteLevel()
    local file = assert(io.open("tests/framexml/Interface/AddOns/Blizzard_GroupFinder/Mainline/LFGList.xml"))
    local xml = file:read("*a")
    file:close()
    return assert(tonumber(xml:match('parentKey="AutoCompleteFrame"[^>]-frameLevel="(%d+)"')))
end

local function ClientClasses(forever)
    local path = forever and "tests/clients/forever/framexml/Interface/AddOns/Blizzard_FrameXMLBase/Camelot/"
        or "tests/framexml/Interface/AddOns/Blizzard_FrameXMLBase/Mainline/"
    local constants = {}
    setfenv(assert(loadfile(path .. "Constants.lua")), constants)()
    return constants.CLASS_SORT_ORDER
end

local function CheckProviders(finder, classes, forever, byID)
    local counts = { WARRIOR = 1, ROGUE = 1, PRIEST = 1 }
    for _, token in ipairs(classes) do counts[token] = counts[token] or 0 end
    local original = byID[1]
    byID[1] = counts
    local function Result(expression)
        local panel = {results = {1}}
        return finder.Results(panel, {}, assert(finder.Parse(expression)))[1]
    end
    local function CheckAbsent()
        local row = assert(Result("not hasBL and not hasBR"), "known provider absence must match NOT")
        assert(row.hasbl == 0 and row.hasbr == 0 and Result("hasBL = 0 and hasBR = 0"))
        assert(not Result("hasBL or hasBR"))
        assert(#finder.classes == #classes)
        for _, token in ipairs(classes) do assert(row[token:lower()] == counts[token], token) end
    end
    local function CheckUnknown()
        local row = assert(Result(""))
        assert(row.hasbl == nil and row.hasbr == nil, "missing or protected provider counts are unknown")
        assert(not Result("not hasBL or not hasBR or hasBL = 0 or hasBR = 0"))
    end
    CheckAbsent()
    counts.EVOKER, counts.DEATHKNIGHT = 1, 1
    if forever then
        CheckAbsent()
        assert(not Result("evoker or deathknight"), "ignore classes outside the Browse roster")
    else
        assert(Result("hasBL and hasBR and evoker and deathknight"))
    end
    counts.EVOKER, counts.DEATHKNIGHT = nil, nil
    if not forever then
        CheckUnknown()
        counts.EVOKER, counts.DEATHKNIGHT = 0, 0
    end
    counts.MAGE, counts.DRUID = secret, nil
    CheckUnknown()
    counts.SHAMAN, counts.WARLOCK = 1, 1
    assert(Result("hasBL and hasBR"), "known providers suffice even with other counts missing")
    byID[1] = original
end

local function Run(forever, combatReload)
    local cfg = {enabled = combatReload, privacy = combatReload, expression = "hasBL and hasBR and healer > 0",
        prioritize = true, applicants = true, review = true, staleSeconds = 60, note2 = "Ready to heal"}
    local search, viewer, dialog = Panel(), Panel(), Frame()
    dialog:Hide()
    dialog.Description = {EditBox = {SetText = forbidden, GetText = forbidden}}
    local info, counts, applications = {}, {}, {}
    local classes = ClientClasses(forever)
    search.results, search.applications, search.ScrollBox.elements = {}, {}, {}
    for i = 1, 10 do
        info[i] = { searchResultID = i, partyGUID = "Party-" .. i, age = 45,
            requiredItemLevel = 230, leaderOverallDungeonScore = 2500, activityIDs = {77},
            isDelisted = false, hasSelf = false, name = "Title " .. i, leaderName = "Leader" .. i,
            numMembers = 3, censored = false }
        counts[i] = { TANK = 0, HEALER = 1, DAMAGER = 2, MAGE = 1, DRUID = 1, WARRIOR = 1, TANK_REMAINING = 1 }
        for _, token in ipairs(classes) do counts[i][token] = counts[i][token] or 0 end
        search.results[i] = i
        local entry = {resultID = i}
        search.ScrollBox.elements[i] = forever and { data = entry } or entry
    end
    local api = {
        ApplyToGroup = forbidden, CancelApplication = forbidden, InviteApplicant = forbidden, Search = forbidden,
        GetSearchResultInfo = function(id) return info[id] end,
        GetSearchResultMemberCounts = function(id) return counts[id] end,
        GetActivityInfoTable = function(id) assert(id == 77); return {fullName = "Dungeon"} end,
        GetApplicationInfo = function(id)
            assert(not forever)
            local state = applications[id] or {}
            return id, state[1] or "none", state[2], state[3] or 0
        end,
        GetApplicantInfo = function(id)
            assert(id == 54)
            return {applicantID = 54, numMembers = 2, applicationStatus = "applied"}
        end,
        GetApplicantMemberInfo = function(id, idx)
            assert(id == 54)
            if idx == 2 then
                return secret, secret, secret, 80, secret, 0, false, false, true, secret, nil, secret, 0, 0, 0, secret
            end
            return "Player-Realm", "PRIEST", "Priest", 80, 260, 0, false, true, false, "HEALER", nil, 2800, 0, 0, 0, 257
        end,
    }
    viewer.applicants, viewer.ScrollBox.elements = {54}, {{id = 54, numMembers = 2}}
    local combat, restricted, empowered = combatReload, false, true
    local watcher, timer, refresh, lfgFrame, tooltip
    local queued = {}
    local function Flush()
        while #queued > 0 do table.remove(queued, 1)() end
    end
    local restriction = { Inactive = 0, Activating = 1 }
    local chat = 5
    local env = setmetatable({
        UIParent = Frame(), PVEFrame = Frame(), LFGParentFrame = Frame(),
        CLASS_SORT_ORDER = classes,
        Enum = { AddOnRestrictionType = { Chat = chat }, AddOnRestrictionState = restriction },
        InCombatLockdown = function() return combat end,
        C_ChatInfo = { InChatMessagingLockdown = function() return restricted end },
        C_LFGList = api, HEALER = "Healer",
        GetCurrentRegionName = function() return "EU" end,
        PlayerUtil = {GetSpecNameBySpecID = function(id) assert(id == 257); return "Holy" end},
        CreateFrame = function(kind, _, parent)
            local frame = Frame(parent)
            frame.kind = kind
            if not watcher then watcher = frame end
            return frame
        end,
        C_Timer = {
            After = function(_, callback) queued[#queued + 1] = callback end,
            NewTicker = function(_, callback)
                timer = { callback = callback, Cancel = function(self) self.cancelled = true end }
                return timer
            end,
        },
        LFGListUtil_IsEntryEmpowered = function() return empowered end,
        LFGListSearchPanelUtil_CanSelectResult = function(id) return applications[id] == nil end,
        LFGListSearchPanel_SelectResult = function(panel, id)
            assert(not combat and not restricted and not forever and panel == search)
            panel.selectedResult = id
        end,
        LFGListSearchPanel_SignUp = function(panel)
            assert(panel.selectedResult and panel.SignUpButton:IsEnabled())
            dialog.resultID = panel.selectedResult
            dialog:Show()
        end,
    }, {__index = _G})
    env._G = env
    if forever then
        search.selectionBehavior = {
            SelectElementDataByPredicate = function(_, test)
                search.selectedResult = search.ScrollBox:FindElementDataByPredicate(test).data.resultID
            end,
        }
    else
        search.AutoCompleteFrame = Frame(search)
        search.AutoCompleteFrame:SetFrameLevel(AutoCompleteLevel())
        lfgFrame = {SearchPanel = search, ApplicationViewer = viewer}
        env.LFGListFrame, env.LFGListApplicationDialog = lfgFrame, dialog
        applications[2] = {"applied", nil, 15}
        applications[3] = {"applied", nil, 120}
        applications[4] = {"invited"}
        applications[10] = {"applied", nil, 110}
        search.applications = {2,3,4,10}
        search.results[10] = nil
        counts[3].HEALER = 0
        counts[10].HEALER = secret
    end
    local function color() return 1,1,1,1,0,0,0 end
    local ns = {
        Client = {isForever = forever},
        Registry = {Register = function(_, name, module) assert(name == "groupFinder"); refresh = module.refresh end},
        WhenLoggedIn = function(callback) callback() end,
        Helpers = {
            IsSecretValue = IsSecret, HasSecretValue = function(a,b) return IsSecret(a) or IsSecret(b) end,
            CanAccessTable = function(t) return t ~= opaque end,
            CreateDBGetter = function() return function() return {groupFinder = cfg} end end,
            ApplyFontWithFallback = noop,
        },
        UIKit = {
            GetWindowColors = color, GetSkinTextAccent = color, UpdateBorderLines = noop,
            ShowTooltipOption = function(owner, content)
                tooltip = { owner = owner, title = content.title, text = content.text }
            end,
            HideTooltipOption = function(owner) if tooltip and tooltip.owner == owner then tooltip = nil end end,
            AttachTooltipOption = noop, ResolveFontPath = noop,
            CreateText = Frame, CreateBackground = Frame,
            CreateButton = function(parent, opts)
                local button = Frame(parent)
                button.OnClick, button.text = opts.onClick, opts.text
                return button
            end,
        },
    }
    dofile("tests/helpers/locale.lua")(ns)
    if combatReload and not forever then
        search.AutoCompleteFrame.level = secret
        viewer.ScrollBox.level = secret
        search:Show()
    end
    for _, suffix in ipairs({"_filter", "_data", ""}) do
        local chunk = assert(loadfile("modules/qol/group_finder" .. suffix .. ".lua"))
        setfenv(chunk, env)("QUI", ns)
    end
    if not combatReload then
        assert(not search.OnShow and not next(watcher.events), "disabled by default")
        cfg.enabled = true
        refresh()
    end
    if forever then
        assert(watcher.events.ADDON_LOADED)
        env.LFGBrowseFrame = search
        watcher:OnEvent("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
    end
    assert(search.OnShow and not timer, "attach even if native panels load during combat")
    search:Show()
    if combatReload then
        local shield = search:Child("anchor", search.ScrollBox)
        assert(shield:IsVisible() and shield.mouse and not timer, "cover before the first post-reload refresh")
        for _, child in ipairs(search.children) do
            assert(child.height ~= 414, "defer building the interactive side panel")
        end
        if not forever then
            assert(not dialog.OnShow, "defer application dialog setup during combat")
            search:Hide()
            viewer:Show()
            local applicantCover = viewer:Child("anchor", viewer.ScrollBox)
            assert(applicantCover:IsVisible() and applicantCover.mouse, "cover applicants on first open")
            viewer:Hide()
            search:Show()
        end
        cfg.privacy = false
        refresh()
        assert(not shield:IsShown(), "respect privacy changes before building the side panel")
        cfg.privacy = true
        refresh()
        assert(shield:IsVisible() and not timer)
        combat = false
        if not forever then
            search.AutoCompleteFrame:SetFrameLevel(AutoCompleteLevel())
            viewer.ScrollBox:SetFrameLevel(3)
        end
        watcher:OnEvent("PLAYER_REGEN_ENABLED")
        local resumed = search:Child("height", 414)
        assert(resumed:IsVisible() and not resumed:Child("height", 40).data.title and not timer.cancelled)
        assert(shield:IsVisible() and (forever or dialog.OnShow))
        if not forever then
            assert(shield:GetFrameLevel() < search.AutoCompleteFrame:GetFrameLevel(),
                "restore autocomplete layering once frame levels are readable")
        end
        return
    end
    local dock = search:Child("height", 414)
    local cover = search:Child("anchor", search.ScrollBox)
    local first = dock:Child("height", 40)
    local box = dock:Child("kind", "EditBox")
    assert(first.data and not search.selectedResult and not dialog:IsShown())
    assert(not cover:IsShown() and dock:IsVisible())
    CheckProviders(ns.GroupFinder, classes, forever, counts)

    cfg.privacy = true
    refresh()
    local function RevealSecondPage()
        dock:Child("text", "Reveal List"):OnClick()
        dock:Child("text", "Next"):OnClick()
        assert(not cover:IsShown() and dock:Child("text", "2 / 2"))
    end
    RevealSecondPage()
    box:SetFocus()
    box:SetText("bad(")
    box:OnEnterPressed()
    box:OnEscapePressed()
    assert(box.text == cfg.expression and not cover:IsShown() and dock:Child("text", "2 / 2"),
        "Escape discards the edit without resetting privacy or pagination")
    box:SetFocus()
    box:ClearFocus()
    assert(not cover:IsShown() and dock:Child("text", "2 / 2"), "blur must preserve current view")
    box:SetFocus()
    box:OnEnterPressed()
    assert(not cover:IsShown() and dock:Child("text", "2 / 2"), "an unchanged filter keeps the current page")
    local expression = cfg.expression
    box:SetFocus()
    box:SetText("members > 0")
    box:OnEnterPressed()
    assert(cover:IsShown() and dock:Child("text", "1 / 2"), "committing a different filter resets the view")
    cfg.expression = expression
    search:Hide()
    watcher:OnEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    assert(#queued == 0)
    search:Show()
    RevealSecondPage()
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    Flush()
    assert(not cover:IsShown() and dock:Child("text", "2 / 2"), "ignore hidden search completions")
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    watcher:OnEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    search:Hide()
    search:Show()
    RevealSecondPage()
    Flush()
    assert(not cover:IsShown() and dock:Child("text", "2 / 2"), "discard a previous window's queued reset")
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    watcher:OnEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    assert(cover:IsShown(), "new results are covered before the deferred list refresh")
    Flush()
    assert(cover:IsShown() and dock:Child("text", "1 / 2"), "a live new search restores privacy and page one")
    RevealSecondPage()
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", chat, restriction.Activating)
    assert(not dock:IsVisible() and timer.cancelled and cover:IsVisible() and not first.data,
        "cover the list before chat lockdown takes effect")
    restricted = true
    Flush()
    restricted = false
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", chat, restriction.Inactive)
    Flush()
    assert(dock:IsVisible() and cover:IsVisible() and first.data)
    cfg.privacy = false
    refresh()
    if forever then
        assert(first.data.id == 1 and first.data.title == "Leader1")
        info[1].hasSelf = true
        first:OnClick()
        assert(search.ScrollBox.scrolled.data.resultID == 1 and not search.selectedResult,
            "recheck ownership before selecting a Browse result, but still locate it")
        info[1].hasSelf = secret
        first:OnClick()
        assert(not search.selectedResult, "unknown ownership must not enable selection")
        info[1].hasSelf = true
        timer.callback()
        first:OnEnter()
        assert(first.data.own and not tooltip.text:find("Click to select", 1, true))
        first:OnLeave()
        info[1].hasSelf = false
        timer.callback()
        first:OnClick()
        assert(search.selectedResult == 1 and not dialog:IsShown())
        info[1].numMembers = 1
        counts[1].LEADER_ROLE_HEALER = false
        timer.callback()
        assert(first.data.id == 2, "use the role offered by solo players")
        cfg.privacy = true
        refresh()
        assert(cover:IsShown() and not first.data.title)
        combat = true
        watcher:OnEvent("PLAYER_REGEN_DISABLED")
        assert(timer.cancelled and not dock:IsVisible() and cover:IsVisible())
        cfg.enabled = false
        refresh()
        assert(not next(watcher.events) and not cover:IsShown())
        combat, cfg.enabled = false, true
        refresh()
        assert(dock:IsVisible() and cover:IsVisible(), "do not latch combat across disable and re-enable")
        search:Hide()
        assert(timer.cancelled)
        return
    end
    assert(first.data.id == 2 and first.data.stale)
    first.focusedByMouse = true
    first:OnEnter()
    assert(tooltip.title == "Title 2" and tooltip.text:find("0:15", 1, true))
    applications[2][3] = 5
    timer.callback()
    assert(tooltip and tooltip.owner == first and tooltip.text:find("0:05", 1, true), "update the hovered countdown")
    cfg.privacy = true
    refresh()
    -- ScrollTarget shares the ScrollBox level. Rows nest DataDisplay, Enumerate and role icons.
    assert(cover:IsVisible() and cover.mouse and cover:GetFrameLevel() > search.ScrollBox:GetFrameLevel() + 4)
    assert(cover:GetFrameLevel() < search.AutoCompleteFrame:GetFrameLevel(), "keep suggestions clickable")
    assert(tooltip and tooltip.title == "Dungeon", "refresh visible tooltip text when privacy changes")
    first.focusedByMouse = false
    first:OnLeave()
    cfg.privacy = false
    refresh()
    assert(not tooltip, "do not reopen after leaving the row")
    assert(dock:Child("text", "10 groups shown"), "merge and deduplicate applications")
    first:OnClick()
    assert(search.ScrollBox.scrolled.resultID == 2 and not search.selectedResult and not dialog:IsShown())
    dock:Child("text", "Review (2)"):OnClick()
    assert(dock:Child("text", "2 groups shown") and first.data.id == 2)
    dock:Child("text", "Show All"):OnClick()
    local rows = ns.GroupFinder.Results(search, cfg, ns.GroupFinder.Filter(cfg))
    assert(rows[2].id == 3 and rows[2].mismatch)
    assert(rows[3].id == 4 and rows[3].invited and not rows[3].stale)
    assert(rows[4].id == 10 and not rows[4].mismatch, "unobservable values are not mismatches")
    assert(search.results[1] == 1 and not search.results[10], "native list must not be changed")
    dock:Child("text", "Next"):OnClick()
    assert(first.data.id == 7)
    dock:Child("text", "Previous"):OnClick()
    cfg.prioritize, cfg.review = false, false
    refresh()
    assert(first.data.id == 1)
    first:OnClick()
    assert(search.selectedResult == 1 and not dialog:IsShown())
    cfg.quickSignup = true
    first:OnMouseDown()
    dock:Child("text", "Next"):OnClick()
    first:OnClick()
    assert(not dialog:IsShown(), "never act on a different row at mouse-up")
    dock:Child("text", "Previous"):OnClick()
    search.SignUpButton:SetEnabled(false)
    first:OnClick()
    assert(not dialog:IsShown(), "never bypass the native disabled state")
    search.SignUpButton:SetEnabled(true)
    local elements = search.ScrollBox.elements
    search.ScrollBox.elements = nil
    first:OnClick()
    assert(not dialog:IsShown(), "never act after the native provider was removed")
    search.ScrollBox.elements = elements
    info[1].partyGUID = "replacement"
    first:OnClick()
    assert(not dialog:IsShown(), "reused search ID")
    info[1].partyGUID = "Party-1"
    applications[1] = {"none", "applied"}
    first:OnClick()
    assert(not dialog:IsShown())
    applications[1] = nil
    info[1].isDelisted = true
    first:OnClick()
    assert(not dialog:IsShown())
    info[1].isDelisted = false
    info[1].censored = secret
    first:OnClick()
    assert(not dialog:IsShown())
    info[1].censored = false
    first:OnClick()
    assert(dialog:IsShown() and dialog.resultID == 1)
    local notes = dialog:Child("width", 306)
    assert(notes:IsVisible() and not notes.buttons[1].enabled and notes.buttons[2].enabled)
    notes.buttons[2]:OnClick()
    assert(notes.box.text == cfg.note2 and notes.box.highlight)
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    Flush()
    assert(notes.box:HasFocus() and notes.box.text == cfg.note2, "list updates preserve the selected note")
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", 4, restriction.Activating)
    Flush()
    assert(notes.box:HasFocus() and notes.box.text == cfg.note2, "unrelated map restrictions preserve the note")
    search:Hide()
    assert(notes:IsVisible() and not viewer:IsVisible())
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", chat, restriction.Activating)
    assert(not notes:IsShown() and not notes.box:HasFocus() and notes.box.text == "",
        "clear and suspend the independent application dialog before chat lockdown")
    notes.buttons[2]:OnClick()
    assert(notes.box.text == "", "a pending restriction blocks note selection before the API changes")
    restricted = true
    Flush()
    notes.buttons[2]:OnClick()
    assert(not notes:IsVisible() and notes.box.text == "")
    restricted = false
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", chat, restriction.Inactive)
    Flush()
    assert(notes:IsVisible() and notes.buttons[2].enabled and notes.box.text == "",
        "restore the note choices without restoring private text")
    search:Show()
    notes.buttons[2]:OnClick()
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", chat, restriction.Activating)
    restricted = true
    Flush()
    assert(not notes:IsShown() and notes.box.text == "" and not dock:IsVisible())
    restricted = false
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED", chat, restriction.Inactive)
    Flush()
    assert(notes:IsVisible() and dock:IsVisible(), "resume both controls with the dialog still open")
    dialog:Hide()
    assert(notes.box.text == "" and not notes:IsShown())
    box:SetFocus()
    box:SetText("bad(")
    box:OnEnterPressed()
    assert(box:HasFocus() and cfg.expression ~= "bad(")
    box:SetText("age > 55")
    box:OnEnterPressed()
    assert(first.data.id == 2 and not first.data.stale and not first.data.mismatch)
    dock:Child("text", "Clear"):OnClick()
    assert(cfg.expression == "" and first.data.id == 1)
    info[1], info[2], info[3] = opaque, secret, nil
    info[4].isDelisted = secret
    info[5].name = secret
    counts[5] = opaque
    search.results[6] = secret
    watcher:OnEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    assert(#queued == 1, "combine update bursts")
    table.remove(queued, 1)()
    assert(first.data.id == 5 and not first.data.title and first.data.healer == nil)
    cfg.privacy = true
    refresh()
    assert(cover:IsShown() and not first.data.title)
    dock:Child("text", "Reveal List"):OnClick()
    assert(not cover:IsShown())
    search:Hide()
    assert(timer.cancelled)
    search:Show()
    assert(cover:IsShown(), "reopening the panel must restore privacy")
    dock:Child("text", "Reveal List"):OnClick()
    dialog:Show()
    notes.buttons[2]:OnClick()
    watcher:OnEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
    watcher:OnEvent("PLAYER_REGEN_DISABLED")
    assert(not dock:IsVisible() and timer.cancelled and not first.data and cover:IsShown(),
        "pause and restore privacy even when lockdown still reads false")
    assert(not notes:IsShown() and notes.box.text == "")
    table.remove(queued, 1)()
    assert(not dock:IsVisible() and not notes:IsShown(), "queued work must not resume a suspended panel")
    dialog:Hide()
    combat = true
    refresh()
    assert(not dock:IsVisible() and cover:IsShown())
    combat, restricted = false, secret
    watcher:OnEvent("PLAYER_REGEN_ENABLED")
    assert(not dock:IsVisible())
    restricted = false
    watcher:OnEvent("ADDON_RESTRICTION_STATE_CHANGED")
    table.remove(queued, 1)()
    assert(dock:IsVisible())
    search:Hide()
    viewer:Show()
    local applicants = viewer:Child("height", 414)
    local member = applicants:Child("height", 40)
    assert(not member.data.name and member.data.spec == "Holy" and member.data.rating == 2800)
    member:OnClick()
    assert(viewer.ScrollBox.scrolled.id == 54)
    cfg.privacy = false
    refresh()
    assert(member.data.name == "Player-Realm" and applicants:Child("text","Game region   EU"))
    member.focusedByMouse = true
    member:OnEnter()
    watcher:OnEvent("LFG_LIST_APPLICANT_UPDATED")
    table.remove(queued, 1)()
    assert(tooltip and tooltip.owner == member and tooltip.title:find("Player-Realm", 1, true))
    watcher:OnEvent("PLAYER_REGEN_DISABLED")
    assert(not applicants:IsShown() and not member.data and not tooltip, "clear applicants without a ticker")
    watcher:OnEvent("PLAYER_REGEN_ENABLED")
    assert(applicants:IsShown() and member.data)
    local second = ns.GroupFinder.Applicants(viewer, cfg)[2]
    assert(not second.name and not second.role and not second.rating and not second.spec)
    assert(watcher.events.PARTY_LEADER_CHANGED)
    member:OnEnter()
    member:OnMouseDown()
    assert(tooltip and member.pressed)
    watcher:OnEvent("LFG_LIST_APPLICANT_UPDATED")
    empowered = false
    watcher:OnEvent("PARTY_LEADER_CHANGED")
    assert(not member.data and not member.pressed and not tooltip and not member:IsVisible(),
        "revoke applicant access immediately, even during a queued update")
    assert(member.title.text == "" and member.stats.text == "" and member.tag.text == "",
        "discard private labels on the reused button")
    Flush()
    assert(not member.data and not tooltip)
    empowered = true
    watcher:OnEvent("PARTY_LEADER_CHANGED")
    Flush()
    assert(member:IsVisible() and member.data.name == "Player-Realm", "populate applicants after promotion")
    empowered = secret
    watcher:OnEvent("GROUP_ROSTER_UPDATE")
    assert(not member.data and not tooltip, "fail closed when roster permissions become unreadable")
    Flush()
    empowered = true
    cfg.privacy = true
    refresh()
    local shield = viewer:Child("anchor", viewer.ScrollBox)
    applicants:Child("text", "Reveal List"):OnClick()
    watcher:OnEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
    Flush()
    assert(not shield:IsShown(), "search completions cannot reset the applicant view")
    empowered = false
    watcher:OnEvent("PARTY_LEADER_CHANGED")
    assert(shield:IsVisible() and not member.data, "losing access also restores the applicant cover")
    Flush()
    empowered = true
    watcher:OnEvent("PARTY_LEADER_CHANGED")
    Flush()
    assert(shield:IsVisible() and member.data and not member.data.name)
    cfg.enabled = false
    refresh()
    assert(not applicants:IsShown() and not cover:IsShown() and not next(watcher.events))
end

Run(false, false)
Run(true, false)
Run(false, true)
Run(true, true)
print("OK: group_finder_test")
