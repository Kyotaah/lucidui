-- ============================================================
-- Module: 00c_device.lua
-- ============================================================
--[[
    Device profile — one place that knows what we're running on.

        Compat.Device.Kind          "Phone" | "Tablet" | "Desktop" | "Console"
        Compat.Device.IsTouch       bool (touch is the primary input)
        Compat.Device.IsPortrait    bool
        Compat.Device.Viewport      Vector2
        Compat.Device.Insets        { left, top, right, bottom }  (real pixels)
        Compat.Device.UserScale     number | nil  (manual UI scale override)
        Compat.Device.Refresh()     re-read everything (auto-called)
        Compat.Device.RecommendedScale()  -> number

    The window code asks this module for its UIScale instead of using a
    single desktop-centric formula, so the same hub looks right on a
    small phone held upright, a phone in landscape, a tablet, a laptop,
    a 4K monitor and a TV.

    Exposed to scripts as LucidUI.Device once LucidUI exists.
    Wrapped in do...end: adds no top-level locals.
]]
do

local UserInputService = game:GetService("UserInputService")
local GuiService       = game:GetService("GuiService")

local Device = {
    Kind       = "Desktop",
    IsTouch    = false,
    IsPortrait = false,
    IsConsole  = false,
    Viewport   = Vector2.new(1280, 720),
    Insets     = { left = 0, top = 0, right = 0, bottom = 0 },
    UserScale  = nil,
}
Compat.Device = Device

local function currentViewport()
    local cam = workspace.CurrentCamera
    if cam and cam.ViewportSize.X > 0 and cam.ViewportSize.Y > 0 then
        return cam.ViewportSize
    end
    return Vector2.new(1280, 720)
end

function Device.Refresh()
    local vp = currentViewport()
    local minSide = math.min(vp.X, vp.Y)

    local touch   = UserInputService.TouchEnabled
    local keys    = UserInputService.KeyboardEnabled
    local ten     = false
    pcall(function() ten = GuiService:IsTenFootInterface() end)

    Device.Viewport   = vp
    Device.IsPortrait = vp.Y > vp.X
    Device.IsConsole  = ten
    Device.IsTouch    = touch and not ten

    if ten then
        Device.Kind = "Console"
    elseif touch and not keys then
        Device.Kind = (minSide < 560) and "Phone" or "Tablet"
    elseif touch and minSide < 560 then
        Device.Kind = "Phone"
    else
        Device.Kind = "Desktop"
    end

    -- Safe area (notches, rounded corners, Roblox top bar) in pixels.
    local ins = { left = 0, top = 0, right = 0, bottom = 0 }
    pcall(function()
        local tl, br = GuiService:GetGuiInset()
        if typeof(tl) == "Vector2" then ins.left, ins.top = tl.X, tl.Y end
        if typeof(br) == "Vector2" then ins.right, ins.bottom = br.X, br.Y end
    end)
    Device.Insets = ins

    return Device
end

-- ------------------------------------------------------------
-- Recommended UIScale
-- ------------------------------------------------------------
-- The window is designed at ~620x460. Phones are tuned so that design
-- fits the SHORT side with a little breathing room; text never drops
-- below ~10px at the smallest scale.
function Device.RecommendedScale()
    if Device.UserScale then
        return math.clamp(Device.UserScale, 0.5, 2)
    end

    local vp = currentViewport()
    local kind = Device.Kind

    if kind == "Console" then
        return math.clamp(vp.Y / 1080 * 1.6, 1, 1.6)
    end

    if kind == "Phone" then
        if vp.Y > vp.X then
            -- portrait: width is the scarce axis
            return math.clamp(vp.X / 430, 0.72, 0.92)
        end
        -- landscape: height is the scarce axis
        return math.clamp(vp.Y * 0.94 / 460, 0.68, 0.95)
    end

    -- Tablet / Desktop: the original proportional formula.
    return math.clamp(math.min(vp.X / 1920, vp.Y / 1080) * 1.35, 0.75, 1.35)
end

Device.Refresh()

-- Keep the profile fresh (rotation, window resize, hot-plugging input).
do
    local cam = workspace.CurrentCamera
    if cam then
        cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
            pcall(Device.Refresh)
        end)
    end
    pcall(function()
        UserInputService:GetPropertyChangedSignal("TouchEnabled"):Connect(function()
            pcall(Device.Refresh)
        end)
        UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(function()
            pcall(Device.Refresh)
        end)
    end)
end

end
