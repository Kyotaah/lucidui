-- ============================================================
-- Module: 10d2_prefs.lua
-- ============================================================
--[[
    Interface preferences — device-aware scale, reduced motion, debug
    info and a "reset" for everything the preferences file stores.

        LucidUI:SetUIScale(nil | 0.5 .. 2)   nil = automatic per device
        LucidUI:SetReduceMotion(bool)        tweens collapse to instant
        LucidUI:RefreshScale()               re-apply on every window
        LucidUI:GetDebugInfo()               -> multi-line string
        LucidUI:ResetPreferences()

    Everything persists in LucidUI/_preferences.json through the shared
    LucidUI._prefs table owned by 10d1_density.lua.

    Wrapped in do...end: adds no top-level locals.
]]

do

if not LucidUI or not LucidUI.Window then return end

local SCALE_STEPS = {
    { Key = "auto", Text = "Auto", Value = nil },
    { Key = "s",    Text = "S",    Value = 0.80 },
    { Key = "m",    Text = "M",    Value = 1.00 },
    { Key = "l",    Text = "L",    Value = 1.20 },
    { Key = "xl",   Text = "XL",   Value = 1.40 },
}

local function prefs()
    if type(LucidUI._prefs) ~= "table" then LucidUI._prefs = {} end
    return LucidUI._prefs
end

local function persist()
    if LucidUI._SavePrefs then pcall(LucidUI._SavePrefs) end
end

local function notify(title, msg, variant)
    pcall(function()
        LucidUI:Notify({ Title = title, Message = msg, Variant = variant or "info", Duration = 2 })
    end)
end

-- ------------------------------------------------------------
-- UI scale
-- ------------------------------------------------------------
function LucidUI.Window:RefreshScale()
    if self.UIScale and self.UIScale.Parent then
        local sc = GetResponsiveScale()
        Tween(self.UIScale, 0.22, { Scale = sc }, Enum.EasingStyle.Quart):Play()
    end
    task.delay(0.26, function()
        if self.Main and self.Main.Parent then
            if self._fitToViewport then pcall(function() self:_fitToViewport() end) end
            pcall(function() ClampPosition(self.Main) end)
        end
    end)
end

function LucidUI:RefreshScale()
    for _, W in ipairs(self._windows or {}) do
        pcall(W.RefreshScale, W)
    end
end

function LucidUI:SetUIScale(value)
    local Dev = Compat.Device
    if not Dev then return false end
    if value ~= nil then
        value = tonumber(value)
        if not value then return false end
        value = math.clamp(value, 0.5, 2)
    end
    Dev.UserScale = value
    prefs().uiScale = value
    persist()
    self:RefreshScale()
    return true
end

-- ------------------------------------------------------------
-- Edge limit: strict | normal | free (see ClampPosition)
-- ------------------------------------------------------------
function LucidUI:SetEdgeMode(mode)
    if mode ~= "strict" and mode ~= "normal" and mode ~= "free" then return false end
    LucidUI._edgeMode = mode
    prefs().edgeMode = (mode ~= "normal") and mode or nil
    persist()
    for _, W in ipairs(self._windows or {}) do
        if W.Main and W.Main.Parent then
            pcall(function() W:_fitToViewport() end)
            pcall(function() ClampPosition(W.Main) end)
        end
    end
    return true
end

-- ------------------------------------------------------------
-- Reduced motion (honoured by the shared Tween helper)
-- ------------------------------------------------------------
function LucidUI:SetReduceMotion(on)
    LucidUI._reduceMotion = on and true or false
    prefs().reduceMotion = LucidUI._reduceMotion or nil
    persist()
end

-- ------------------------------------------------------------
-- Debug info
-- ------------------------------------------------------------
function LucidUI:GetDebugInfo()
    local D = Compat.Device
    if D then D.Refresh() end
    local W = (self._windows or {})[1]
    local sc = W and W.UIScale and W.UIScale.Scale or 0
    local exec = Compat.getExecutorName and Compat.getExecutorName() or "unknown"
    local ai = prefs().ai
    local lines = {
        "LucidUI " .. tostring(self._version),
        "Executor: " .. tostring(exec),
        D and string.format("Device: %s %dx%d%s", D.Kind, math.floor(D.Viewport.X),
            math.floor(D.Viewport.Y), D.IsPortrait and " portrait" or " landscape") or "Device: ?",
        D and string.format("Safe insets: L%.0f T%.0f R%.0f B%.0f", D.Insets.left, D.Insets.top,
            D.Insets.right, D.Insets.bottom) or "",
        string.format("UI scale: %.2f (%s)", sc, (D and D.UserScale) and "manual" or "auto"),
        "Density: " .. tostring(self._density),
        "Theme: " .. tostring(W and W.ThemeName or "?"),
        "Reduce motion: " .. tostring(self._reduceMotion == true),
        "AI provider: " .. tostring(type(ai) == "table" and ai.provider or "pollinations"),
        "Windows: " .. tostring(#(self._windows or {})),
    }
    return table.concat(lines, "\n")
end

local function copyText(text)
    local fn = (type(setclipboard) == "function" and setclipboard)
        or (type(toclipboard) == "function" and toclipboard)
        or (syn and syn.setclipboard)
    if not fn then return false end
    return (pcall(fn, text))
end

-- ------------------------------------------------------------
-- Reset
-- ------------------------------------------------------------
function LucidUI:ResetPreferences()
    local p = prefs()
    for k in pairs(p) do p[k] = nil end
    if LucidUI.AI then
        LucidUI.AI._sessionKey = nil
        LucidUI.AI.History = {}
        LucidUI.AI._histLoaded = true
    end
    if Compat.Device then Compat.Device.UserScale = nil end
    LucidUI._reduceMotion = false
    LucidUI._edgeMode = nil
    pcall(function() self:SetDensity("comfortable", true) end)
    persist()
    self:RefreshScale()
    if LucidUI._SK then
        for _, W in ipairs(self._windows or {}) do pcall(LucidUI._SK.RefreshAll, W) end
    end
end

-- ------------------------------------------------------------
-- Settings section
-- ------------------------------------------------------------
local function currentScaleKey()
    local Dev = Compat.Device
    local v = Dev and Dev.UserScale
    if v == nil then return "auto" end
    for _, s in ipairs(SCALE_STEPS) do
        if s.Value and math.abs(s.Value - v) < 0.005 then return s.Key end
    end
    return nil          -- custom value (set through /scale): nothing highlighted
end

function LucidUI.Window:_buildInterfaceSettings()
    local SK = LucidUI._SK
    if not SK then return end
    local W = self

    W:_addSettingSection("Interface")

    SK.Segmented(W, {
        Label = "UI scale", Width = 236,
        Options = (function()
            local o = {}
            for _, s in ipairs(SCALE_STEPS) do o[#o + 1] = { Key = s.Key, Text = s.Text } end
            return o
        end)(),
        Get = currentScaleKey,
        Set = function(key)
            for _, s in ipairs(SCALE_STEPS) do
                if s.Key == key then LucidUI:SetUIScale(s.Value) return end
            end
        end,
    })

    SK.Segmented(W, {
        Label = "Edge limit", Width = 196,
        Options = {
            { Key = "strict", Text = "Strict" },
            { Key = "normal", Text = "Normal" },
            { Key = "free",   Text = "Free" },
        },
        Get = function() return LucidUI._edgeMode or "normal" end,
        Set = function(k) LucidUI:SetEdgeMode(k) end,
    })

    SK.Toggle(W, {
        Label = "Reduce motion",
        Get = function() return LucidUI._reduceMotion == true end,
        Set = function(v) LucidUI:SetReduceMotion(v) end,
    })

    SK.Action(W, {
        Label = "Copy debug info", Button = "Copy",
        Callback = function()
            if copyText(LucidUI:GetDebugInfo()) then
                notify("Debug info", "Copied. Paste it in your bug report.", "success")
            else
                notify("Debug info", "Your executor can't set the clipboard.", "warn")
            end
        end,
    })

    SK.Action(W, {
        Label = "Reset UI preferences", Button = "Reset", Danger = true, Confirm = true,
        Callback = function()
            LucidUI:ResetPreferences()
            notify("Preferences", "Reset to defaults.", "success")
        end,
    })

    SK.Note(W, "Edge limit: Strict keeps the whole window on screen, Normal lets part of it "
        .. "hang off the edges, Free lets you push it almost off screen.")

    local note = SK.Note(W, "")
    local function updateNote()
        local D = Compat.Device
        if not D or not note.Parent then return end
        D.Refresh()
        note.Text = string.format("Detected: %s, %dx%d, scale %.2f. Auto picks the best fit for your screen.",
            D.Kind, math.floor(D.Viewport.X), math.floor(D.Viewport.Y),
            W.UIScale and W.UIScale.Scale or 1)
    end
    updateNote()

    local cam = workspace.CurrentCamera
    if cam then
        table.insert(W._conns, cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
            task.delay(0.3, updateNote)
        end))
    end
end

local _origBuildSettings = LucidUI.Window.BuildSettingsPanel
function LucidUI.Window:BuildSettingsPanel(...)
    _origBuildSettings(self, ...)
    if self._settingsBuilt and not self._interfaceSettingsBuilt then
        self._interfaceSettingsBuilt = true
        local ok, err = pcall(function() self:_buildInterfaceSettings() end)
        if not ok then warn("[LucidUI] Interface settings failed: " .. tostring(err)) end
    end
end

-- ------------------------------------------------------------
-- Apply saved preferences at load (prefs were loaded by 10d1)
-- ------------------------------------------------------------
LucidUI.Device  = Compat.Device         -- public: LucidUI.Device.Kind / IsTouch / Insets ...
LucidUI.Gesture = Gesture               -- public: LucidUI.Gesture.IsDrag()

LucidUI:OnCleanup(function()
    for _, c in ipairs(Gesture._conns) do pcall(function() c:Disconnect() end) end
    Gesture._conns = {}
end)

do
    local p = prefs()
    if type(p.uiScale) == "number" and Compat.Device then
        Compat.Device.UserScale = math.clamp(p.uiScale, 0.5, 2)
    end
    if p.reduceMotion == true then LucidUI._reduceMotion = true end
    if p.edgeMode == "strict" or p.edgeMode == "free" then LucidUI._edgeMode = p.edgeMode end
end

end
