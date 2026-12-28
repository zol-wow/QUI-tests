-- Run from the QUI checkout with lua tests/unit/groupframes_health_fading_test.lua
-- Only the mock engine may unwrap restricted values or drive native slot presence.
local root = "QUI_GroupFrames/groupframes/"
local function noop() end
local function yes() return true end
local function no() return false end
local function wipe(t) for k in pairs(t) do t[k] = nil end end
local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a")
    f:close()
    return s
end

-- Exercise slot assignment and removal on both client implementations.
local function slotManager(prefix)
    local native = setmetatable({
        AuraContainerUtil = { DoesAuraPassCandidateFilters = yes },
        AuraContainerFrameRefreshResult = { None = 0 },
        AuraUtil = { IsValidFilterString = yes, DefaultAuraCompare = noop, AuraUpdateChangedType = { None = 0 } },
        CreateFromMixins = function(m) return setmetatable({}, { __index = m }) end,
        TableUtil = { Constants = {}, CreatePriorityTable = function()
            return setmetatable({}, { __index = { Clear = wipe, GetTop = function(t)
                local _, first = next(t)
                return first
            end } })
        end },
    }, { __index = _G })
    local path = prefix .. "/framexml/Interface/AddOns/Blizzard_AuraContainer/Blizzard_AuraContainerSlots.lua"
    setfenv(assert(loadfile(path)), native)()
    local owner = native.CreateFromMixins(native.AuraContainerAuraSlotOwnerMixin)
    function owner:InitializeAuraSlotFrame(_, b) b.present = true end
    function owner:ClearAuraSlotFrame(_, b) b.present = false end
    return native.AuraContainerUtil.CreateAuraSlotManager(owner)
end

local function run(prefix)
    local env = setmetatable({}, { __index = _G })
    env._G = env
    local db = {
        enabled = true,
        party = { health = {}, range = { enabled = true, outOfRangeAlpha = 0.3 } },
        raid = { health = { fadeHealthy = true, fadeThreshold = 100, healthyAlpha = 0.2, revealDispellable = false } },
    }
    local party, raid = { hp = 90, near = true }, { hp = 99, near = true }
    local units = { party1 = party, raid1 = raid, party2 = { hp = 98, near = false } }
    local curves, queries, now = 0, 0, 0
    local secret, combat, roster, after = false, false
    local hidden = {}
    local function forbidden() error("restricted value inspected") end
    local opaque = { __lt = forbidden, __le = forbidden, __add = forbidden, __mul = forbidden, __tostring = forbidden }
    local function wrap(value)
        local key = setmetatable({}, opaque)
        hidden[key] = value
        return key
    end
    local function unpackValue(value)
        if hidden[value] ~= nil then return hidden[value] end
        return value
    end
    env.issecretvalue = function(value) return hidden[value] ~= nil end
    env.wipe = wipe
    env.InCombatLockdown = function() return combat end
    env.GetTime = function() return now end
    local retail = prefix == "tests"
    env.UnitHealthPercent = function(unit, predicted, curve)
        assert(predicted)
        local hp = units[unit].hp
        if curve == env.CurveConstants.ScaleTo100 then return wrap(hp) end
        if retail then
            assert(curve == nil, "12.2 numeric curves cannot grant Color to SetAlpha")
            return wrap(hp / 100)
        end
        assert(curve.kind == "step")
        local y = curve[1][2]
        for _, point in ipairs(curve) do if hp / 100 >= point[1] then y = point[2] end end
        return wrap(y)
    end
    env.Enum = { LuaCurveType = { Step = "step" } }
    env.CurveConstants = { ScaleTo100 = {} }
    env.C_CurveUtil = { CreateCurve = function()
        curves = curves + 1
        return {
            SetType = function(self, kind) self.kind = kind end,
            AddPoint = function(self, x, y) self[#self + 1] = { x, y } end,
        }
    end }
    if retail then
        env.Enum.SecretCapability = { Color = 1 }
        env.CreateColor = function(_, _, _, a) return { a = a } end
        env.C_CurveUtil.CreateColorCurve = function()
            local curve = env.C_CurveUtil.CreateCurve()
            function curve:Evaluate(fraction)
                assert(self.kind == "step" and env.issecretvalue(fraction))
                local point = unpackValue(fraction) >= self[2][1] and self[2] or self[1]
                return { a = wrap(point[2].a) }
            end
            return curve
        end
    end
    env.C_Secrets = { ShouldAurasBeSecret = function() return secret end }
    env.C_UnitAuras = { GetAuraDataByIndex = function(unit, index, filter)
        queries = queries + 1
        assert(not secret and filter == "HARMFUL|RAID" and index == 1)
        if units[unit].dispel then return {} end
    end }
    env.UnitExists = function(unit) return units[unit] ~= nil end
    env.UnitIsUnit, env.UnitCanAttack, env.IsInGroup = no, no, no
    env.UnitIsPlayer = yes
    env.UnitClass = function() return "Mage", "MAGE" end
    env.UnitIsConnected = function(unit) return not units[unit].offline end
    env.UnitIsDeadOrGhost = function(unit) return units[unit].dead end
    env.UnitIsGhost = function(unit) return units[unit].ghost end
    env.C_Spell = { IsSpellInRange = function(_, unit) return wrap(units[unit].near) end }
    env.C_Timer = { After = function(_, callback) after = callback end }
    local function setAlpha(self, a) self.alpha = unpackValue(a) end
    local function setAlphaFromBoolean(self, value, a, b)
        if unpackValue(value) then setAlpha(self, a) else setAlpha(self, b) end
    end
    local initializing
    local function safeStyle() assert(initializing or (not secret and not combat), "protected write") end
    local function makeFrame(kind)
        local f = {
            RegisterEvent = noop, UnregisterAllEvents = noop, SetScript = function(self, k, v) self[k] = v end,
            Hide = noop, Show = noop, IsShown = yes, SetAlpha = setAlpha, SetAlphaFromBoolean = setAlphaFromBoolean,
        }
        if kind == "AuraContainer" then
            local slots = slotManager(prefix)
            f.SetSize, f.SetPoint, f.SetFrameLevel = noop, noop, noop
            f.SetUnit = function(self, unit)
                if self.bound ~= unit then slots:ResetFrameAssignments(); slots:ClearAuraSlotCandidates() end
                self.bound = unit
            end
            f.assign = function(self, id, applied)
                local slot = slots:GetAuraSlot("healthReveal")
                if applied then
                    slots:ProcessParsedAura(slot, self.bound, { auraInstanceID = id }, true)
                else
                    slots:RemoveAura(self.bound, id)
                end
                slots:RefreshFrameAssignments(self.bound)
            end
            f.SetEnabled = function(self, enabled) self.active = enabled end
            f.SetIgnoreParentAlpha = function(self, ignore) self.ignoreParentAlpha = ignore end
            f.AddAuraSlot = function(self, key, filter, opts)
                initializing = true
                assert(filter == "HARMFUL|RAID")
                local slot = {
                    IsShown = forbidden, IsVisible = forbidden, HookScript = forbidden, SetScript = forbidden,
                    SetSize = safeStyle, SetFrameLevel = safeStyle, ClearDispelTypeTextures = safeStyle,
                    CreateTexture = function()
                        return { SetTexture = safeStyle, ClearAllPoints = safeStyle,
                            SetAllPoints = function(_, fill) safeStyle(); self.fill = fill end }
                    end,
                    AddDispelTypeTexture = function(_, _, cfg) safeStyle(); self.tint = cfg.showWhenHarmful end,
                }
                opts.initializeFrame(slot)
                initializing = false
                slots:RegisterAuraSlot(key, { filterString = filter, auraFrame = slot })
                self.native = slot
                return setmetatable({}, { __index = function(_, k)
                    assert(not secret, "restricted slot access")
                    return slot[k]
                end })
            end
        end
        return f
    end
    env.CreateFrame = makeFrame
    local ns = {
        Addon = {}, L = {}, QUI_GroupFrameIconLayout = {},
        Helpers = {
            IsSecretValue = env.issecretvalue,
            CreateStateTable = function()
                local state = {}
                return state, function(frame) state[frame] = state[frame] or {}; return state[frame] end
            end,
            CreateDBGetter = function() return function() return db end end,
        },
        SafeCall = function(_, fn, ...) return true, fn(...) end,
        AuraEvents = { Subscribe = function(_, key, callback) if key == "roster" then roster = callback end end },
    }
    local function loadModule(path, suffix)
        return setfenv(assert(loadstring(read(path) .. (suffix or ""), "@" .. path)), env)("QUI", ns)
    end
    dofile("tests/helpers/load_secret_caps.lua")(ns.Helpers, env)
    loadModule("core/group_frame_order.lua")
    loadModule("core/group_frame_chrome.lua")
    local chrome = ns.QUI_GroupFrameChrome
    chrome.SetBackdropFillColor = noop
    local state, event, tick, range = loadModule(root .. "groupframes.lua", "\nreturn _state, OnEvent, DoRangeCheck, _range")
    local feeder = loadModule(root .. "groupframes_dispel_feeder.lua")
    loadModule(root .. "groupframes_auras.lua")
    local gf = ns.QUI_GroupFrames
    gf.initialized, state.cachedModuleEnabled = true, true
    range.spell = 1
    state.rangeCheckTicker = { Cancel = noop }
    local function bind(frame, unit)
        gf.SetFrameUnit(frame, unit)
        gf.unitFrameMap[unit] = { frame }
    end
    local function host(unit, isRaid)
        local frame = makeFrame()
        frame._isRaid = isRaid
        frame.statusText = { SetText = noop, SetTextColor = noop, Show = noop, Hide = noop }
        local fill = { GetTexture = function() return "bar" end }
        frame.healthBar = {
            SetAlpha = noop, SetValue = noop, SetStatusBarColor = noop, GetFrameLevel = function() return 1 end,
            GetStatusBarTexture = function() return fill end,
        }
        bind(frame, unit)
        return frame
    end
    local function send(name, unit)
        now = now + 1
        event(nil, name, unit)
    end
    local f, r = host("party1", false), host("raid1", true)
    send("UNIT_HEALTH", "party1")
    assert(f.alpha == 1 and curves == 0 and queries == 0, "legacy profile must do no fade work")
    local health = db.party.health
    health.fadeHealthy = true
    assert(feeder.SyncHealthReveal(f, "party1", health))
    local reveal = f._quiHealthReveal
    assert(reveal.fill == f.healthBar:GetStatusBarTexture() and reveal.tint and reveal.active)
    send("UNIT_HEALTH", "party1")
    assert(f.alpha == 0.5 and reveal.alpha == 0, "inclusive threshold")
    party.hp = 89
    send("UNIT_MAXHEALTH", "party1")
    assert(f.alpha == 1, "injury lifts fade")
    party.hp = 100
    send("UNIT_HEALTH", "party1")
    assert(f.alpha == 0.5 and curves == 2 and queries == 1, "no per-health curve creation or aura scan")
    send("UNIT_HEALTH", "raid1")
    assert(r.alpha == 1)
    raid.hp = 100
    send("UNIT_HEALTH", "raid1")
    assert(r.alpha == 0.2 and f.alpha == 0.5, "raid settings stay independent")
    party.dispel = true
    roster("party1")
    assert(f.alpha == 1, "aura application alone reveals frame with overlay and icons off")
    party.near = false
    state.HandleRangeUpdate("party1")
    assert(f.alpha == 0.3, "range wins over dispel")
    party.dispel = false
    roster("party1")
    assert(f.alpha == 0.3)
    party.near = true
    now = now + 1
    tick()
    assert(f.alpha == 0.5, "range recovery restores current health fade")
    party.dispel = true
    roster("party1")
    party.dispel = false
    roster("party1")
    assert(f.alpha == 0.5, "removal alone restores fade")
    party.dispel = true
    roster("party1")
    local priorQueries = queries
    send("ADDON_RESTRICTION_STATE_CHANGED", 1)
    secret, combat = true, true
    after()
    local function rendered(frame)
        frame = frame or f
        local overlay = frame._quiHealthReveal
        if not overlay.active or not overlay.native.present then return 0 end
        return overlay.alpha * (overlay.ignoreParentAlpha and 1 or frame.alpha)
    end
    reveal:assign(4, true)
    assert(f.alpha == 0.5 and rendered() == 1, "replace stale public answer with the native fill")
    party.dispel = false
    reveal:assign(4, false)
    assert(rendered() == 0, "native removal requires no Lua aura event")
    party.dispel = true
    reveal:assign(5, true)
    assert(rendered() == 1, "native application requires no Lua aura event")
    party.hp = 22
    send("UNIT_HEALTH", "party1")
    assert(f.alpha == 1 and rendered() == 0, "reveal tint does not cover an injured bar")
    party.hp, party.near = 100, false
    send("UNIT_HEALTH", "party1")
    state.HandleRangeUpdate("party1")
    assert(f.alpha == 0.3 and rendered() == 0)
    party.dead = true
    send("UNIT_FLAGS", "party1")
    assert(f.alpha == 0.65 and rendered() == 0)
    party.near = true
    state.HandleRangeUpdate("party1")
    assert(f.alpha == 0.65, "range must not overwrite death")
    party.dead, party.offline = false, true
    send("UNIT_CONNECTION", "party1")
    assert(f.alpha == 0.5 and rendered() == 0)
    party.offline = false
    send("UNIT_CONNECTION", "party1")
    assert(rendered() == 1, "reconnect refreshes both gates")
    assert(not feeder.SyncHealthReveal(f, "party1", health), "styling must defer under restrictions")
    roster("party1")
    assert(queries == priorQueries, "restricted updates must never scan auras")
    local fresh = host("party2", false)
    ns.Addon.AuraSkin, ns.AuraSlots = {}, {}
    ns.AuraGlue = { QueueRegenWork = noop }
    ns.AuraSurface = { ApplyElementPass = noop }
    ns.QUI_GroupFrameAuras.UpdateStripContainers(fresh)
    assert(fresh._quiHealthReveal and fresh._quiHealthReveal.active, "initialize native slot on combat join")
    send("UNIT_HEALTH", "party2")
    assert(fresh.alpha == 0.3 and fresh._quiHealthReveal.alpha == 0, "newcomers respect range")
    local joined = fresh._quiHealthReveal
    assert(joined.bound == "party2" and joined.native and joined.tint, "bind the newcomer's native slot")
    joined:assign(6, true)
    assert(rendered(fresh) == 0)
    units.party2.near = true
    state.HandleRangeUpdate("party2")
    assert(fresh.alpha == 0.5 and rendered(fresh) == 1, "newcomer reveals the dispel at full opacity")
    joined:assign(6, false)
    units.party2.near = false
    state.HandleRangeUpdate("party2")
    secret = false
    send("ADDON_RESTRICTION_STATE_CHANGED", 1)
    after()
    assert(f.alpha == 1 and rendered() == 0, "restriction lift restores public reveal")
    state.unitEventRegistrationEnabled = true
    db.party = { health = { fadeHealthy = true, healthyAlpha = 0.7, revealDispellable = false } }
    gf:RefreshSettings()
    assert(f.alpha == 0.7 and rendered() == 0, "profile swap replaces fade and dispel settings in combat")
    db.party = { health = {}, range = { enabled = true, outOfRangeAlpha = 0.4 } }
    party.near = false
    gf:RefreshSettings()
    assert(f.alpha == 0.4, "disabling fade preserves range")
    db.party.range.enabled = false
    gf:RefreshSettings()
    assert(f.alpha == 1, "turning both fades off restores normal alpha")
    db.party = { health = health, range = { enabled = true, outOfRangeAlpha = 0.25 } }
    gf:RefreshSettings()
    bind(f, "party2")
    assert(not feeder.SyncHealthReveal(f, "party2", health) and reveal.bound == "party2")
    send("UNIT_HEALTH", "party2")
    assert(f.alpha == 0.25, "rebound frame uses the new unit's range")
    units.party2.near = true
    state.HandleRangeUpdate("party2")
    assert(f.alpha == 0.5, "old unit's dispel must not survive reuse")
    gf:Disable()
    assert(f.alpha == 1 and r.alpha == 1 and not reveal.active, "disable retires all fades")

    loadModule(root .. "settings/group_frames_preview_driver.lua")
    local preview = ns.QUI_GroupFramesPreview
    chrome.Apply, chrome.ResizeHealthForPower = noop, noop
    local member = { healthPct = 100, role = "HEALER", class = "MAGE" }
    local tile = makeFrame()
    tile.healthBar = { SetValue = noop, SetMinMaxValues = noop, SetStatusBarColor = noop }
    local function previewAlpha()
        preview._ApplyFrameSettings(tile, member, db.party, {}, "party")
        return tile.alpha
    end
    assert(previewAlpha() == 0.5)
    member._sampleDispel = "Magic"
    assert(previewAlpha() == 1)
    member._sampleOOR = true
    assert(previewAlpha() == 0.25)
    member._sampleDispel, member._sampleOOR = nil, false
    assert(previewAlpha() == 0.5)
    preview._state.frames = { tile }
    local ticker = preview._EnsureTicker()
    ticker:OnUpdate(7.85)
    assert(tile.alpha == 1, "animated preview responds to injury")
    ticker:OnUpdate(3)
    assert(tile.alpha == 0.5, "animated preview fades on recovery")
end
run("tests")
run("tests/clients/forever")
print("PASS groupframes_health_fading_test")
