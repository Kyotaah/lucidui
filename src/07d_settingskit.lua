-- ============================================================
-- Module: 07d_settingskit.lua
-- ============================================================
--[[
    Settings Kit — small, touch-friendly row builders for the
    Settings panel. Used by the Interface and AI Assistant sections
    (and available to your own modules as LucidUI._SK).

        local SK = LucidUI._SK
        SK.Segmented(W, { Label, Options = {{Key,Text}...}, Get, Set, Width })
        SK.Toggle   (W, { Label, Get, Set })
        SK.Slider   (W, { Label, Min, Max, Step, Get, Set(v, final), Format })
        SK.Text     (W, { Label, Placeholder, Get, Set, Secret, Mask })
        SK.Action   (W, { Label, Button, Danger, Confirm, Callback })
        SK.Note     (W, "small muted paragraph")

    Every row is >= 42px tall (comfortable touch target), recolours on
    theme change, and is added through W:_addSettingFrame so the
    settings-order module and the density engine treat it like any
    other settings row.

    Wrapped in do...end: adds no top-level locals.
]]

do

if not LucidUI or not LucidUI.Window then return end

local UserInputService = game:GetService("UserInputService")
local TextService      = game:GetService("TextService")

local SK = {}
LucidUI._SK = SK

local ROW_H   = 42
local WHITE   = Color3.fromRGB(255, 255, 255)
local DANGER  = Color3.fromRGB(235, 87, 87)

-- Every row registers a Refresh so a reset (or /command) can re-sync
-- the visuals with the stored values: SK.RefreshAll(W).
local function reg(W, fn)
    W._skRefresh = W._skRefresh or {}
    table.insert(W._skRefresh, fn)
end

function SK.RefreshAll(W)
    for _, fn in ipairs(W._skRefresh or {}) do pcall(fn) end
end

local function newRow(W, h)
    local row = Create("Frame", {
        BackgroundColor3 = W.Theme.Surface,
        BackgroundTransparency = W.Theme.SurfaceTrans or 0.3,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, h or ROW_H),
    })
    Corner(10, row)
    W:_addSettingFrame(row)
    return row
end

local function newLabel(W, row, text, reserve)
    return Create("TextLabel", {
        Text = text or "",
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
        TextColor3 = W.Theme.TextPrimary,
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(14, 0),
        Size = UDim2.new(1, -((reserve or 0) + 22), 1, 0),
        Parent = row,
    })
end

local function textWidth(text, size, font)
    local ok, v = pcall(function()
        return TextService:GetTextSize(text, size, font, Vector2.new(1000, 40))
    end)
    return ok and v.X or (#text * size * 0.6)
end

-- ------------------------------------------------------------
-- Segmented control
-- ------------------------------------------------------------
function SK.Segmented(W, cfg)
    local opts = cfg.Options or {}
    local n = math.max(#opts, 1)
    local segW = cfg.Width or math.max(n * 62, 150)

    local row   = newRow(W)
    local label = newLabel(W, row, cfg.Label, segW)

    local seg = Create("Frame", {
        BackgroundColor3 = W.Theme.Background,
        BackgroundTransparency = 0.4,
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(segW, 30),
        Position = UDim2.new(1, -(segW + 8), 0.5, -15),
        Parent = row,
    })
    Corner(8, seg)
    Create("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder,
        Parent = seg,
    })
    Create("UIPadding", {
        PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2),
        PaddingTop = UDim.new(0, 2),  PaddingBottom = UDim.new(0, 2),
        Parent = seg,
    })

    local buttons = {}
    local function paint(animate)
        local cur = cfg.Get and cfg.Get() or nil
        local t = W.Theme
        for key, b in pairs(buttons) do
            local on = (key == cur)
            local props = {
                BackgroundColor3 = on and t.Accent or t.Surface,
                BackgroundTransparency = on and 0.15 or 0.5,
                TextColor3 = on and WHITE or t.TextSecondary,
            }
            if animate then
                Tween(b, 0.18, props, Enum.EasingStyle.Quart):Play()
            else
                for k, v in pairs(props) do b[k] = v end
            end
        end
    end

    for i, o in ipairs(opts) do
        local b = Create("TextButton", {
            Text = o.Text or tostring(o.Key),
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            AutoButtonColor = false,
            BorderSizePixel = 0,
            Size = UDim2.new(1 / n, -2, 1, 0),
            LayoutOrder = i,
            Parent = seg,
        })
        Corner(6, b)
        buttons[o.Key] = b
        BindTap(b, function()
            if cfg.Set then
                local ok, err = pcall(cfg.Set, o.Key)
                if not ok then warn("[LucidUI] setting error: " .. tostring(err)) end
            end
            paint(true)
        end)
    end

    paint(false)
    W:_registerTheme(function(t)
        row.BackgroundColor3 = t.Surface
        label.TextColor3 = t.TextPrimary
        seg.BackgroundColor3 = t.Background
        paint(false)
    end)

    local function refresh() paint(true) end
    reg(W, refresh)
    return { Row = row, Refresh = refresh }
end

-- ------------------------------------------------------------
-- Toggle
-- ------------------------------------------------------------
function SK.Toggle(W, cfg)
    local row   = newRow(W)
    local label = newLabel(W, row, cfg.Label, 56)

    local track = Create("Frame", {
        Size = UDim2.fromOffset(42, 22),
        Position = UDim2.new(1, -54, 0.5, -11),
        BorderSizePixel = 0,
        Parent = row,
    })
    Corner(11, track)
    local knob = Create("Frame", {
        Size = UDim2.fromOffset(16, 16),
        Position = UDim2.fromOffset(3, 3),
        BackgroundColor3 = WHITE,
        BorderSizePixel = 0,
        Parent = track,
    })
    Corner(8, knob)

    local value = cfg.Get and cfg.Get() and true or false

    local function paint(animate)
        local t = W.Theme
        local props = { BackgroundColor3 = value and t.Accent or (t.ToggleOff or t.Surface) }
        local kprops = { Position = UDim2.fromOffset(value and 23 or 3, 3) }
        if animate then
            Tween(track, 0.18, props, Enum.EasingStyle.Quart):Play()
            Tween(knob, 0.18, kprops, Enum.EasingStyle.Quart):Play()
        else
            track.BackgroundColor3 = props.BackgroundColor3
            knob.Position = kprops.Position
        end
    end

    local function set(v, silent)
        value = v and true or false
        paint(true)
        if not silent and cfg.Set then
            local ok, err = pcall(cfg.Set, value)
            if not ok then warn("[LucidUI] setting error: " .. tostring(err)) end
        end
    end

    local hit = Create("TextButton", {
        Text = "", BackgroundTransparency = 1, AutoButtonColor = false,
        Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = row,
    })
    BindTap(hit, function() set(not value) end)

    paint(false)
    W:_registerTheme(function(t)
        row.BackgroundColor3 = t.Surface
        label.TextColor3 = t.TextPrimary
        paint(false)
    end)

    local function refresh()
        value = cfg.Get and cfg.Get() and true or false
        paint(true)
    end
    reg(W, refresh)
    return { Row = row, Get = function() return value end, Set = set, Refresh = refresh }
end

-- ------------------------------------------------------------
-- Slider (value commits live; `final` is true on release)
-- ------------------------------------------------------------
function SK.Slider(W, cfg)
    local min  = cfg.Min or 0
    local max  = cfg.Max or 100
    local step = cfg.Step or 1
    local fmt  = cfg.Format or function(v) return tostring(v) end
    local TRACK_W, VAL_W = 150, 46

    local row   = newRow(W, 46)
    local label = newLabel(W, row, cfg.Label, TRACK_W + VAL_W + 16)

    local valLbl = Create("TextLabel", {
        Font = Enum.Font.GothamBold, TextSize = 12,
        TextColor3 = W.Theme.TextSecondary,
        BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Right,
        Size = UDim2.fromOffset(VAL_W, 20),
        Position = UDim2.new(1, -(TRACK_W + VAL_W + 22), 0.5, -10),
        Parent = row,
    })

    local track = Create("Frame", {
        BackgroundColor3 = W.Theme.SliderTrack or W.Theme.Surface,
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(TRACK_W, 6),
        Position = UDim2.new(1, -(TRACK_W + 14), 0.5, -3),
        Parent = row,
    })
    Corner(3, track)
    local fill = Create("Frame", {
        BackgroundColor3 = W.Theme.Accent, BorderSizePixel = 0,
        Size = UDim2.fromScale(0, 1), Parent = track,
    })
    Corner(3, fill)
    local knob = Create("Frame", {
        BackgroundColor3 = WHITE, BorderSizePixel = 0,
        Size = UDim2.fromOffset(16, 16),
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        ZIndex = 2, Parent = track,
    })
    Corner(8, knob)

    -- Generous invisible touch area around the track.
    local hit = Create("TextButton", {
        Text = "", BackgroundTransparency = 1, AutoButtonColor = false,
        Size = UDim2.fromOffset(TRACK_W + 24, 34),
        Position = UDim2.new(1, -(TRACK_W + 26), 0.5, -17),
        ZIndex = 3, Parent = row,
    })

    local value = cfg.Get and cfg.Get() or min
    local function snap(v)
        v = math.floor((v - min) / step + 0.5) * step + min
        return math.clamp(math.floor(v * 1000 + 0.5) / 1000, min, max)
    end
    value = snap(tonumber(value) or min)

    local function paint(animate)
        local a = (max > min) and (value - min) / (max - min) or 0
        valLbl.Text = fmt(value)
        if animate then
            Tween(fill, 0.08, { Size = UDim2.fromScale(a, 1) }):Play()
            Tween(knob, 0.08, { Position = UDim2.new(a, 0, 0.5, 0) }):Play()
        else
            fill.Size = UDim2.fromScale(a, 1)
            knob.Position = UDim2.new(a, 0, 0.5, 0)
        end
    end

    local function fire(final)
        if cfg.Set then
            local ok, err = pcall(cfg.Set, value, final)
            if not ok then warn("[LucidUI] setting error: " .. tostring(err)) end
        end
    end

    local function setFromX(px)
        local w = math.max(track.AbsoluteSize.X, 1)
        local a = math.clamp((px - track.AbsolutePosition.X) / w, 0, 1)
        local v = snap(min + a * (max - min))
        if v ~= value then
            value = v
            paint(true)
            fire(false)
        end
    end

    local scrollAncestor
    do
        local p = row.Parent
        while p do
            if p:IsA("ScrollingFrame") then scrollAncestor = p break end
            p = p.Parent
        end
    end

    hit.InputBegan:Connect(function(input)
        local t = input.UserInputType
        if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
        local act = LucidUI._activeSlider
        if act and act ~= hit and act.Parent then return end
        LucidUI._activeSlider = hit
        if not scrollAncestor then
            local p = row.Parent
            while p do
                if p:IsA("ScrollingFrame") then scrollAncestor = p break end
                p = p.Parent
            end
        end
        if scrollAncestor then scrollAncestor.ScrollingEnabled = false end
        setFromX(input.Position.X)

        local moveC, endC
        local function stop()
            if moveC then moveC:Disconnect() moveC = nil end
            if endC  then endC:Disconnect()  endC  = nil end
            if LucidUI._activeSlider == hit then LucidUI._activeSlider = nil end
            if scrollAncestor then scrollAncestor.ScrollingEnabled = true end
            fire(true)
        end
        moveC = UserInputService.InputChanged:Connect(function(c)
            if c == input
                or c.UserInputType == Enum.UserInputType.MouseMovement then
                setFromX(c.Position.X)
            end
        end)
        endC = UserInputService.InputEnded:Connect(function(e)
            if e == input
                or e.UserInputType == Enum.UserInputType.MouseButton1
                or e.UserInputType == Enum.UserInputType.Touch then
                stop()
            end
        end)
        hit.Destroying:Connect(function()
            if moveC or endC then stop() end
        end)
    end)

    paint(false)
    W:_registerTheme(function(t)
        row.BackgroundColor3 = t.Surface
        label.TextColor3 = t.TextPrimary
        valLbl.TextColor3 = t.TextSecondary
        track.BackgroundColor3 = t.SliderTrack or t.Surface
        fill.BackgroundColor3 = t.Accent
    end)

    local function refresh()
        value = snap(tonumber(cfg.Get and cfg.Get()) or min)
        paint(true)
    end
    reg(W, refresh)
    return {
        Row = row,
        Get = function() return value end,
        Set = function(v) value = snap(v) paint(true) end,
        Refresh = refresh,
    }
end

-- ------------------------------------------------------------
-- Text input
-- ------------------------------------------------------------
function SK.Text(W, cfg)
    local boxW = cfg.Width or 200
    local row   = newRow(W)
    local label = newLabel(W, row, cfg.Label, boxW)

    local frame = Create("Frame", {
        BackgroundColor3 = W.Theme.Background,
        BackgroundTransparency = 0.35,
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(boxW, 28),
        Position = UDim2.new(1, -(boxW + 8), 0.5, -14),
        Parent = row,
    })
    Corner(8, frame)
    local stroke = Stroke(W.Theme.Border, 1, 0.6, frame)

    local box = Create("TextBox", {
        Text = (not cfg.Secret and cfg.Get and cfg.Get()) or "",
        PlaceholderText = cfg.Placeholder or "",
        PlaceholderColor3 = W.Theme.TextMuted,
        Font = Enum.Font.Gotham, TextSize = 12,
        TextColor3 = W.Theme.TextPrimary,
        BackgroundTransparency = 1,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(8, 0),
        Size = UDim2.new(1, -16, 1, 0),
        Parent = frame,
    })

    box.Focused:Connect(function()
        Tween(stroke, 0.15, { Color = W.Theme.Accent, Transparency = 0.1 }):Play()
    end)
    box.FocusLost:Connect(function()
        Tween(stroke, 0.15, { Color = W.Theme.Border, Transparency = 0.6 }):Play()
        local text = box.Text
        if cfg.Set then
            local ok, err = pcall(cfg.Set, text)
            if not ok then warn("[LucidUI] setting error: " .. tostring(err)) end
        end
        if cfg.Secret then
            box.Text = ""
            if cfg.Mask then box.PlaceholderText = cfg.Mask() end
        end
    end)

    if cfg.Secret and cfg.Mask then box.PlaceholderText = cfg.Mask() end

    W:_registerTheme(function(t)
        row.BackgroundColor3 = t.Surface
        label.TextColor3 = t.TextPrimary
        frame.BackgroundColor3 = t.Background
        box.TextColor3 = t.TextPrimary
        box.PlaceholderColor3 = t.TextMuted
    end)

    local function refresh()
        if cfg.Secret then
            box.Text = ""
            if cfg.Mask then box.PlaceholderText = cfg.Mask() end
        else
            box.Text = (cfg.Get and cfg.Get()) or ""
        end
    end
    reg(W, refresh)
    return { Row = row, Box = box, Refresh = refresh }
end

-- ------------------------------------------------------------
-- Action button (optional two-tap confirm for destructive actions)
-- ------------------------------------------------------------
function SK.Action(W, cfg)
    local text = cfg.Button or "Run"
    local btnW = math.max(textWidth(text, 12, Enum.Font.GothamBold) + 28, 84)
    if cfg.Confirm then
        btnW = math.max(btnW, textWidth("Tap again", 12, Enum.Font.GothamBold) + 28)
    end

    local row   = newRow(W)
    local label = newLabel(W, row, cfg.Label, btnW)

    local btn = Create("TextButton", {
        Text = text,
        Font = Enum.Font.GothamBold, TextSize = 12,
        TextColor3 = WHITE,
        BackgroundColor3 = cfg.Danger and DANGER or W.Theme.Accent,
        BackgroundTransparency = 0.12,
        AutoButtonColor = false,
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(btnW, 28),
        Position = UDim2.new(1, -(btnW + 8), 0.5, -14),
        Parent = row,
    })
    Corner(8, btn)

    local armed, armToken = false, 0
    BindTap(btn, function()
        if cfg.Confirm and not armed then
            armed = true
            armToken = armToken + 1
            local mine = armToken
            btn.Text = "Tap again"
            Tween(btn, 0.15, { BackgroundColor3 = DANGER, BackgroundTransparency = 0 }):Play()
            task.delay(2.5, function()
                if armToken == mine and armed and btn.Parent then
                    armed = false
                    btn.Text = text
                    Tween(btn, 0.15, {
                        BackgroundColor3 = cfg.Danger and DANGER or W.Theme.Accent,
                        BackgroundTransparency = 0.12,
                    }):Play()
                end
            end)
            return
        end
        armed = false
        armToken = armToken + 1
        btn.Text = text
        btn.BackgroundColor3 = cfg.Danger and DANGER or W.Theme.Accent
        btn.BackgroundTransparency = 0.12
        if cfg.Callback then
            local ok, err = pcall(cfg.Callback)
            if not ok then warn("[LucidUI] setting error: " .. tostring(err)) end
        end
    end)

    W:_registerTheme(function(t)
        row.BackgroundColor3 = t.Surface
        label.TextColor3 = t.TextPrimary
        if not armed and not cfg.Danger then btn.BackgroundColor3 = t.Accent end
    end)

    return { Row = row, Button = btn, Label = label }
end

-- ------------------------------------------------------------
-- Note (small muted paragraph)
-- ------------------------------------------------------------
function SK.Note(W, text)
    local lbl = Create("TextLabel", {
        Text = text or "",
        Font = Enum.Font.Gotham, TextSize = 11,
        TextColor3 = W.Theme.TextMuted,
        BackgroundTransparency = 1,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        AutomaticSize = Enum.AutomaticSize.Y,
        Size = UDim2.new(1, -8, 0, 0),
    })
    Create("UIPadding", { PaddingLeft = UDim.new(0, 6), Parent = lbl })
    W:_addSettingFrame(lbl)
    W:_registerTheme(function(t) lbl.TextColor3 = t.TextMuted end)
    return lbl
end

end
