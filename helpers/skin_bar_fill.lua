-- Exercise the real fill path in isolated widget harnesses with local skin spies.
return function(ns)
    local file = assert(io.open("core/uikit.lua"))
    local source = file:read("*a")
    file:close()
    local first = assert(source:find("function SkinBase.StyleBarFill(", 1, true))
    local last = assert(source:find("function SkinBase.SkinStatusBar(", first, true))
    local env = setmetatable({
        Helpers = ns.Helpers, SkinBase = ns.SkinBase,
        UIKit = { DisablePixelSnap = ns.UIKit and ns.UIKit.DisablePixelSnap or function() end },
        DEFAULT_BACKDROP_TEXTURE = "Interface\\Buttons\\WHITE8x8",
    }, { __index = _G })
    local body = source:sub(first, last - 1)
    if setfenv then
        setfenv(assert(loadstring(body)), env)()
    else
        assert(load(body, "StyleBarFill", "t", env))()
    end
end
