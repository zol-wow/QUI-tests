return function(helpers, env)
    local ns = {}
    env = env or _G
    local scope = setmetatable({ LibStub = function() end }, { __index = env })
    setfenv(assert(loadfile("core/utils.lua")), scope)("QUI", ns)
    setfenv(assert(loadfile("core/safecall.lua")), scope)("QUI", ns)
    helpers.TrySetScalar = ns.Helpers.TrySetScalar
    helpers.GetHealthCurveAlpha = ns.Helpers.GetHealthCurveAlpha
    helpers.CreateAlphaStepCurve = ns.Helpers.CreateAlphaStepCurve
end
