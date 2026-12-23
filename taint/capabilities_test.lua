local Analyzer = dofile("tests/taint/analyzer.lua")
local Registry = dofile("tests/taint/registry.lua")
local IndexLoad = dofile("tests/taint/index_load.lua")
local cfg = dofile("tests/taint/config.lua").loadFromString(nil)
cfg.strict_paths = { "modules/" }

local function loadClient(root)
    local registry = Registry.new()
    local events = IndexLoad.populate(registry, dofile(root .. "/api-docs/api-index.lua"), cfg)
    if root == "tests" then
        assert(not events.SPELL_ACTIVATION_OVERLAY_SHOW)
        registry:addSecretPayloadEvent("UNIT_COMBAT", { 6, gateGoverned = false })
    end
    return registry
end

local retail = loadClient("tests")
local forever = loadClient("tests/clients/forever")
local function check(code, expected, severity, registry, expectedCount)
    local found = assert(Analyzer.analyze(code, "modules/example.lua", registry or retail, cfg))
    local count = 0
    for _, finding in ipairs(found) do
        if finding.sink == "<capability>" then
            assert(expected and finding.message:find(expected, 1, true), code .. ": " .. finding.message)
            assert(finding.severity == (severity or "strict"), finding.severity)
            count = count + 1
        end
    end
    assert(count == (expectedCount or expected and 1 or 0), code .. ": " .. count)
end

check("frame:SetAlpha(d:EvaluateRemainingPercent(curve))", "Color")
check("local v = d:EvaluateRemainingDuration(curve); frame:SetAlpha(v)", "Color")
check("frame:SetAlpha(d:EvaluateRemainingPercent(curve))", nil, nil, forever)
check("frame:SetDesaturation(d:EvaluateRemainingPercent(curve))")
check("frame:SetValue(UnitHealth('target'))")
check("frame:SetAlpha(UnitHealth('target'))", "Color")
check("local v = UnitHealth('target'); local w = v; frame:SetAlpha(w)", "Color")
check("local v = UnitHealth('target'); v = 1; frame:SetAlpha(v)")
check("local v = UnitHealth('target'); if not issecretvalue(v) then frame:SetAlpha(v) end")
check("local v = UnitInRange('party1'); frame:SetAlphaFromBoolean(v, 1, 0)")
check("frame:SetAlphaFromBoolean(UnitHealth('target'), 1, 0)", "Toggle")
check("frame:SetAlphaFromBoolean(true, UnitHealth('target'), 0)", "argument 2")
check("frame:SetAlphaFromBoolean(true, UnitInRange('party1'))", "Color", nil, nil, 2)
check("local _, _, icon = UnitCastingInfo('target'); frame:SetTexture(icon)")
check("local _, _, icon = UnitCastingInfo('target'); frame:SetValue(icon)", "Scalar")
check("local data = C_Spell.GetSpellCharges(123); frame:SetAlpha(data.currentCharges)", "Color")
check("frame:SetAlpha(C_CurveUtil.EvaluateColorValueFromBoolean(UnitInRange('party1'), 1, 0))")
check("frame:SetAlphaFromBoolean(UnitIsUnit('target', 'focus'), 1, 0)", "Toggle", "review")
check("local c = C_CurveUtil.CreateColorCurve(); frame:SetAlpha(c:Evaluate(d:GetRemainingPercent()).a)")
check("local c = C_CurveUtil.CreateCurve(); frame:SetAlpha(c:Evaluate(UnitHealth('target')))", "Color")
check("frame:SetValue(c:Evaluate(UnitHealth('target')))", "Scalar", "review")
check("frame:SetAlpha(1)")
check("if Enum.SecretCapability then frame:SetAlpha(d:EvaluateRemainingPercent(c)) end", "Color")
check("if Enum.SecretCapability then else frame:SetAlpha(d:EvaluateRemainingPercent(c)) end")
check("if unrelated then else frame:SetAlpha(d:EvaluateRemainingPercent(c)) end", "Color")
check([[local function OnEvent(self, event, unit, action, detail, amount)
    if event == "UNIT_COMBAT" then self:SetAlpha(amount) end
end]], "Color")
check("local _, _, class = UnitClass('target'); tex:SetSpriteSheetCell(class, 3, 4)")
check("tex:SetSpriteSheetCell(UnitHealth('target'), 3, 4)", "Index")
check("AbbreviateNumbers(UnitHealth('target'))")
check("AbbreviateNumbers((UnitInRange('party1')))", "Format")
check("tex:SetTexture(C_Spell.GetSpellTexture(UnitHealth('target')))")
check("local data = C_Spell.GetSpellCharges(UnitHealth('target')); frame:SetValue(data.currentCharges)", "Scalar", "review")
check("if not Enum.SecretCapability then frame:SetAlpha(d:EvaluateRemainingPercent(c)) end")
check("local Enum = {}; if Enum.SecretCapability then else frame:SetAlpha(UnitHealth('target')) end", "Color")
check("local ok, a = pcall(UnitHealthPercent, 'player', true, curve); pcall(overlay.SetAlpha, overlay, a)", "Color")
check("local a = UnitHealthPercent('player', true, curve); ns.SafeCallMethodIfPresent('sink-forward', frame, 'SetAlpha', a)", "Color")
check("local ok, a = pcall(function() return calc:EvaluateCurrentHealthPercent(c) end); frame:SetAlpha(a)", "Color")
check("local ok, a = ns.SafeCallMethod('sink-forward', calc, 'EvaluateCurrentHealthPercent', c); frame:SetAlphaFromBoolean(flag, a, 0)", "argument 2")
check("local get = UnitHealthPercent; local ok, a = pcall(get, 'player'); local b = a; pcall(frame.SetAlpha, frame, b)", "Color")
check("local get = UnitHealthPercent; local a = get('player'); frame:SetAlpha(a)", "Color")
check("local ok, a = pcall(UnitHealthPercent, 'player'); frame:SetAlpha(ok)")
check("local ok, a = (pcall(UnitHealthPercent, 'player')); frame:SetAlpha(a)")
check("local ok, a = pcall(UnitHealthPercent, 'player'); if not issecretvalue(a) then pcall(frame.SetAlpha, frame, a) end")
check("local ok, a = pcall(UnitHealthPercent, 'player'); ns.SafeCallMethod('sink-forward', frame, 'SetValue', a)")
check("local ok, a = pcall(UnitHealthPercent, 'player'); pcall(frame.SetAlpha, frame, a)", nil, nil, forever)
check("local ok, a = pcall(function() return calc:EvaluateCurrentHealthPercent(c) end); frame:SetAlpha(a)", nil, nil, forever)
check("local get = UnitHealthPercent; get = Other; local a = get('player'); frame:SetAlpha(a)")
check("local a = UnitHealthPercent('player'); pcall(something.SetAlpha, other, a)")
check("local a = UnitHealthPercent('player'); pcall(frame.SetAlphaFromBoolean, frame, true, 1, a)", "argument 3")
check("local ok, a = pcall(function() return UnitHealthPercent('player') end); frame:SetAlpha(a)", "Color")
check("local ok, a = ns.SafeCall('sink-forward', UnitHealthPercent, 'player'); frame:SetAlpha(a)", "Color")
check("local ok, a = xpcall(UnitHealthPercent, handler, 'player'); xpcall(frame.SetAlpha, handler, frame, a)", "Color")
check("local function test(UnitHealthPercent) local get = UnitHealthPercent; frame:SetAlpha(get('player')) end")
check("local ok, a = pcall(function() return UnitHealthPercent('player') end); frame:SetAlpha(ok)")
check("local ok, a = pcall(UnitHealthPercent, 'player'); a = 1; pcall(frame.SetAlpha, frame, a)")
check("local pcall = pcall; local ok, a = pcall(UnitHealthPercent, 'player'); pcall(frame.SetAlpha, frame, a)", "Color")

check("local get = UnitHealthPercent; local a = get('player'); if not issecretvalue(a) then frame:SetAlpha(a) end")
check("local get = UnitHealthPercent; local a = get('player'); if issecretvalue(a) then return end; frame:SetAlpha(a)")
check("local get = UnitHealthPercent; local a = get('player'); if not issecretvalue(a) then local a = get('focus'); frame:SetAlpha(a) end", "Color")
check("local get = UnitHealthPercent; local a = get('player'); if not issecretvalue(a) then frame:SetAlpha(a) end; frame:SetAlpha(a)", "Color")

local function checkCurveBranch(condition, expected)
    local code = condition:gsub("CALL", "curve:Evaluate(UnitHealthPercent('player'))")
    local findings = assert(Analyzer.analyze(code, "modules/example.lua", forever, cfg))
    local count = 0
    for _, finding in ipairs(findings) do
        if finding.sink == "<consumer:curve:Evaluate>" then count = count + 1 end
    end
    assert(count == expected, code .. ": " .. count)
end

checkCurveBranch("if Enum.SecretCapability then CALL end", 0)
checkCurveBranch("if not Enum.SecretCapability then else CALL end", 0)
checkCurveBranch("if Enum.SecretCapability then else CALL end", 1)
checkCurveBranch("if not Enum.SecretCapability then CALL end", 1)
checkCurveBranch("if unrelated then CALL end", 1)
checkCurveBranch("local Enum = {}; if Enum.SecretCapability then CALL end", 1)
checkCurveBranch("if Enum.SecretCapability then CALL end; CALL", 1)
print("capability checks passed")
