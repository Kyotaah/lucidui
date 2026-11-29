-- ============================================================
-- Module: 10d1_density.lua
-- ============================================================
--[[
    UI Density Modes.

    LucidUI:SetDensity("compact" | "comfortable" | "spacious")

    Scales row heights and text sizes across:
      • Section headers
      • Element rows (every Create* in 09_elements.lua)
      • Settings panel rows

    Does NOT scale:
      • The window frame itself (that's user-resizable)
      • The tab strip (it's a fixed-height chrome bar)
      • The header (title + buttons stay at designed size)
      • Inter-row padding (would require touching every UIListLayout)

    Persistence:
      Saved to LucidUI/_preferences.json
      Loaded on module init
      Applied to every new window at CreateWindow

    Tween:
      Density changes animate over 220ms so the reflow reads as
      "everything is settling" rather than "everything snapped."

    Storage:
      Per-frame base values saved as attributes
        _lucidBaseH       frame Size.Y.Offset at 1.0x
        _lucidBaseW       frame Size.X.Offset at 1.0x
        _lucidBaseTS      TextSize at 1.0x
      This lets us re-apply any density from any starting state
      without accumulating rounding errors.

    Wrapped in do...end — zero top-level locals added.
]]

do

if not LucidUI or not LucidUI.Window then return end

local TweenService = game:GetService("TweenService")

-- [FIX] Compact 0.80 -> 0.86: at 0.80 two-line rows (sliders, colour
-- pickers) overlapped. `pad` also scales the gaps between rows.
local DENSITIES = {
    compact     = { height = 0.86, font = 0.92, pad = 0.60, label = "Compact",     short = "Compact" },
    comfortable = { height = 1.00, font = 1.00, pad = 1.00, label = "Comfortable", short = "Normal"  },
    spacious    = { height = 1.20, font = 1.08, pad = 1.35, label = "Spacious",    short = "Roomy"   },
}

local DEFAULT_DENSITY = "comfortable"
local TWEEN_TIME      = 0.22
local PREFS_PATH      = "LucidUI/_preferences.json"

LucidUI._density = DEFAULT_DENSITY

-- ------------------------------------------------------------
-- Persistence
-- ------------------------------------------------------------
-- [FIX] One shared prefs table (LucidUI._prefs) so other modules can
-- persist their own keys without clobbering density.
LucidUI._prefs = LucidUI._prefs or {}

local function loadPrefs()
    if not Compat or not Compat.read then return nil end
    local raw = Compat.read(PREFS_PATH)
    if not raw then return nil end
    return Compat.decode(raw)
end

function LucidUI._SavePrefs()
    if not Compat or not Compat.write then return end
    local encoded = Compat.encode(LucidUI._prefs)
    if encoded then Compat.write(PREFS_PATH, encoded) end
end

local function savePrefs()
    LucidUI._prefs.density = LucidUI._density
    LucidUI._SavePrefs()
end

-- Live collapsed height of a row (density-aware). Elements call this
-- instead of hard-coding 38/40/42/44 in their expand/collapse tweens.
function LucidUI._RH(inst, base)
    local v = inst and inst:GetAttribute("_lucidRowH")
    return v or base
end

-- ------------------------------------------------------------
-- Apply engine
-- ------------------------------------------------------------
--[[
    Rules (everything is recomputed from captured 1.0x bases, so
    switching density never accumulates rounding errors):

      row            height = base * f        (X size is never touched)
      tall child     (>= 70% of its parent)   height + Y offset * f
      fixed child    toggle tracks, knobs,     size kept, CENTRE moves
                     labels, sliders, ...      to centre * f
      icon holder    (_lucidIcon)              size kept, centre moves
      _lucidSkip     animated lists / search   geometry untouched
      relative-size  (Y.Scale ~= 0)            geometry untouched

    Geometry only recurses into things that actually change size, so
    a toggle knob inside a fixed 40x20 track can never be squashed.
    Text sizes scale everywhere.
]]
local function round(n) return math.floor(n + 0.5) end

local function capture(inst)
    local bs = inst:GetAttribute("_lbS")
    if bs == nil then
        bs = inst.Size.Y.Offset
        inst:SetAttribute("_lbS", bs)
        inst:SetAttribute("_lbP", inst.Position.Y.Offset)
    end
    return bs, inst:GetAttribute("_lbP") or 0
end

local function commit(inst, newSize, newPos, animate)
    local props = {}
    if newSize and inst.Size.Y.Offset ~= newSize then
        local s0 = inst.Size
        props.Size = UDim2.new(s0.X.Scale, s0.X.Offset, s0.Y.Scale, newSize)
    end
    if newPos and inst.Position.Y.Offset ~= newPos then
        local p0 = inst.Position
        props.Position = UDim2.new(p0.X.Scale, p0.X.Offset, p0.Y.Scale, newPos)
    end
    if next(props) == nil then return end
    if animate and inst:FindFirstChildOfClass("UIScale") == nil then
        TweenService:Create(inst, TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), props):Play()
    else
        for k, v in pairs(props) do inst[k] = v end
    end
end

local function scaleText(inst, dens, animate)
    if not (inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox")) then return end
    if inst:GetAttribute("_lucidBaseTS") == nil then
        inst:SetAttribute("_lucidBaseTS", inst.TextSize)
    end
    local base = inst:GetAttribute("_lucidBaseTS")
    if base and base > 0 then
        local target = math.max(9, round(base * dens.font))
        if inst.TextSize ~= target then
            if animate then
                TweenService:Create(inst, TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                    { TextSize = target }):Play()
            else
                inst.TextSize = target
            end
        end
    end
end

local function recenter(inst, f, animate)
    local bs, bp = capture(inst)
    local ps = inst.Position
    if ps.Y.Scale ~= 0 or inst.AnchorPoint.Y ~= 0 then return end
    commit(inst, nil, round((bp + bs / 2) * f - bs / 2), animate)
end

local function walk(parent, refH, dens, animate, textOnly)
    local f = dens.height
    for _, c in ipairs(parent:GetChildren()) do
        if c:IsA("GuiObject") then
            scaleText(c, dens, animate)

            local geo = not textOnly
                and not c:GetAttribute("_lucidSkip")
                and not c:IsA("CanvasGroup")
            local nextRef, nextTextOnly = refH, true

            if c:GetAttribute("_lucidIcon") then
                if geo then recenter(c, f, animate) end
                -- never descend into icons (they draw with fixed pixels)
            else
                if geo then
                    local bs, bp = capture(c)
                    local relative = c.Size.Y.Scale ~= 0
                        or c.AutomaticSize == Enum.AutomaticSize.Y
                        or c.AutomaticSize == Enum.AutomaticSize.XY
                    if relative then
                        nextRef = refH * c.Size.Y.Scale + bs
                        nextTextOnly = false
                    elseif bs > 0 then
                        if bs >= refH * 0.7 then
                            local simple = c.Position.Y.Scale == 0 and c.AnchorPoint.Y == 0
                            commit(c, round(bs * f), simple and round(bp * f) or nil, animate)
                            nextRef = bs
                            nextTextOnly = false
                        else
                            recenter(c, f, animate)
                            nextRef = bs
                        end
                    end
                end
                walk(c, nextRef, dens, animate, nextTextOnly)
            end
        end
    end
end

local function applyToFrame(row, dens, animate)
    if not row or not row.Parent or not row:IsA("GuiObject") then return end
    local f = dens.height

    local baseH = row:GetAttribute("_lucidBaseH")
    if baseH == nil then
        baseH = row.Size.Y.Offset
        row:SetAttribute("_lucidBaseH", baseH)
    end

    local skip = row:GetAttribute("_lucidSkip")
    local relative = row.Size.Y.Scale ~= 0
        or row.AutomaticSize == Enum.AutomaticSize.Y
        or row.AutomaticSize == Enum.AutomaticSize.XY

    if skip or relative or baseH <= 0 then
        -- fonts only; height is driven by content / layout
        scaleText(row, dens, animate)
        walk(row, baseH, dens, animate, true)
        return
    end

    local newH = round(baseH * f)
    local prevH = row:GetAttribute("_lucidRowH") or baseH
    row:SetAttribute("_lucidRowH", newH)

    -- Only resize rows that are currently COLLAPSED. An open dropdown
    -- keeps its expanded height; its collapse tween reads _lucidRowH.
    if math.abs(row.Size.Y.Offset - prevH) <= 1 then
        commit(row, newH, nil, animate)
    end

    scaleText(row, dens, animate)
    walk(row, baseH, dens, animate, false)
end

local function applyPadding(layout, dens, animate)
    if not layout then return end
    local base = layout:GetAttribute("_lbPad")
    if base == nil then
        base = layout.Padding.Offset
        layout:SetAttribute("_lbPad", base)
    end
    local target = UDim.new(0, round(base * dens.pad))
    if animate then
        TweenService:Create(layout, TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
            { Padding = target }):Play()
    else
        layout.Padding = target
    end
end

-- ------------------------------------------------------------
-- Walk a window's rows
-- ------------------------------------------------------------
local function applyToWindow(W, dens, animate)
    if not W or not W.Main or not W.Main.Parent then return end

    for _, tab in ipairs(W.Tabs or {}) do
        if tab.Page then
            pcall(applyPadding, tab.Page:FindFirstChildOfClass("UIListLayout"), dens, animate)
        end
        for _, section in ipairs(tab.Sections or {}) do
            if section.HeaderBtn then
                pcall(applyToFrame, section.HeaderBtn, dens, animate)
            end
            local container = section.Container
            if container then
                pcall(applyPadding, container:FindFirstChildOfClass("UIListLayout"), dens, animate)
                for _, child in ipairs(container:GetChildren()) do
                    if child:IsA("GuiObject") then
                        pcall(applyToFrame, child, dens, animate)
                    end
                end
            end
        end
    end

    if W._spContent then
        pcall(applyPadding, W._spContent:FindFirstChildOfClass("UIListLayout"), dens, animate)
        for _, child in ipairs(W._spContent:GetChildren()) do
            if child:IsA("GuiObject") then
                pcall(applyToFrame, child, dens, animate)
            end
        end
    end
end

-- ------------------------------------------------------------
-- Public API
-- ------------------------------------------------------------
function LucidUI:GetDensity()
    return self._density
end

function LucidUI:GetDensityFactor()
    local d = DENSITIES[self._density] or DENSITIES[DEFAULT_DENSITY]
    return d
end

function LucidUI:SetDensity(name, silent)
    if not DENSITIES[name] then
        warn("[LucidUI] Unknown density: " .. tostring(name))
        return false
    end
    if self._density == name then return true end

    self._density = name
    savePrefs()

    local dens = DENSITIES[name]
    for _, W in ipairs(self._windows or {}) do
        pcall(applyToWindow, W, dens, true)
    end

    if not silent then
        pcall(function()
            LucidUI:Notify({
                Title = "UI Density",
                Message = dens.label,
                Variant = "info",
                Duration = 2,
            })
        end)
    end
    return true
end

-- ------------------------------------------------------------
-- Auto-apply on window creation
-- ------------------------------------------------------------
local function applyCurrentDensity(W)
    local dens = DENSITIES[LucidUI._density] or DENSITIES[DEFAULT_DENSITY]
    pcall(applyToWindow, W, dens, false)
end

-- ------------------------------------------------------------
-- Track new elements as they are added
-- ------------------------------------------------------------
local _origTrack = LucidUI.Section._track
function LucidUI.Section:_track(frame)
    local result = _origTrack(self, frame)
    if result and result:IsA("GuiObject") then
        local dens = DENSITIES[LucidUI._density] or DENSITIES[DEFAULT_DENSITY]
        task.defer(function()
            if result.Parent then
                pcall(applyToFrame, result, dens, false)
            end
        end)
    end
    return result
end

-- ------------------------------------------------------------
-- Settings UI — hook into BuildSettingsPanel
-- ------------------------------------------------------------
function LucidUI.Window:_buildDensitySettings()
    self:_addSettingSection("UI Density")

    local row = Create("Frame", {
        BackgroundColor3 = self.Theme.Surface,
        BackgroundTransparency = self.Theme.SurfaceTrans,
        Size = UDim2.new(1, 0, 0, 42),
    })
    Corner(10, row)
    self:_addSettingFrame(row)

    local label = Create("TextLabel", {
        Text = "Row Density",
        Font = Enum.Font.GothamMedium, TextSize = 13,
        TextColor3 = self.Theme.TextPrimary, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(14, 0),
        Size = UDim2.new(1, -206, 1, 0),
        Parent = row,
    })

    local segRow = Create("Frame", {
        BackgroundColor3 = self.Theme.Background,
        BackgroundTransparency = 0.4,
        Size = UDim2.fromOffset(192, 28),
        Position = UDim2.new(1, -198, 0.5, -14),
        Parent = row,
    })
    Corner(8, segRow)
    Create("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = segRow,
    })
    Create("UIPadding", {
        PaddingLeft  = UDim.new(0, 2),
        PaddingRight = UDim.new(0, 2),
        PaddingTop   = UDim.new(0, 2),
        PaddingBottom = UDim.new(0, 2),
        Parent = segRow,
    })

    local buttons = {}
    local order = 0
    for _, key in ipairs({ "compact", "comfortable", "spacious" }) do
        order = order + 1
        local dens = DENSITIES[key]
        local active = (LucidUI._density == key)

        local btn = Create("TextButton", {
            Text = dens.short or dens.label,
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            TextColor3 = active and Color3.fromRGB(255, 255, 255) or self.Theme.TextSecondary,
            BackgroundColor3 = active and self.Theme.Accent or self.Theme.Surface,
            BackgroundTransparency = active and 0.15 or 0.5,
            AutoButtonColor = false,
            Size = UDim2.new(1/3, -2, 1, 0),
            LayoutOrder = order,
            Parent = segRow,
        })
        Corner(6, btn)

        buttons[key] = btn

        BindTap(btn, function()
            PlayUISound("click")
            LucidUI:SetDensity(key, true)
            for k, b in pairs(buttons) do
                local isActive = (k == key)
                Tween(b, 0.18, {
                    BackgroundColor3 = isActive and self.Theme.Accent or self.Theme.Surface,
                    BackgroundTransparency = isActive and 0.15 or 0.5,
                    TextColor3 = isActive and Color3.fromRGB(255, 255, 255) or self.Theme.TextSecondary,
                }, Enum.EasingStyle.Quart):Play()
            end
        end)
    end

    self:_registerTheme(function(t)
        row.BackgroundColor3 = t.Surface
        label.TextColor3 = t.TextPrimary
        segRow.BackgroundColor3 = t.Background
        for key, b in pairs(buttons) do
            local isActive = (LucidUI._density == key)
            b.BackgroundColor3 = isActive and t.Accent or t.Surface
            b.TextColor3 = isActive and Color3.fromRGB(255, 255, 255) or t.TextSecondary
        end
    end)
end

local _origBuildSettings = LucidUI.Window.BuildSettingsPanel
function LucidUI.Window:BuildSettingsPanel(...)
    _origBuildSettings(self, ...)
    if self._settingsBuilt and not self._densitySettingsBuilt then
        self._densitySettingsBuilt = true
        pcall(function() self:_buildDensitySettings() end)
    end
end

-- ------------------------------------------------------------
-- CreateWindow hook — apply density + reapply after settings build
-- ------------------------------------------------------------
local _origCreateWindow = LucidUI.CreateWindow
function LucidUI:CreateWindow(config)
    local W = _origCreateWindow(self, config)
    task.defer(function()
        if W and W.Main then
            pcall(applyCurrentDensity, W)
        end
    end)
    return W
end

-- ------------------------------------------------------------
-- Load saved preference at module init
-- ------------------------------------------------------------
do
    local ok, prefs = pcall(loadPrefs)
    if ok and type(prefs) == "table" then
        LucidUI._prefs = prefs
        if type(prefs.density) == "string" and DENSITIES[prefs.density] then
            LucidUI._density = prefs.density
        end
    end
end

LucidUI:OnCleanup(function()
    print("[LucidUI] Density cleaned up")
end)

end
