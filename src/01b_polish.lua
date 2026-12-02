-- ============================================================
-- Module: 01b_polish.lua
-- ============================================================
--[[
    Polish — ripple, hover glow, hover tooltip, press scale, UI sounds.

    [IMPROVEMENT] BindTap now cleans up its input connections when the
    target is destroyed mid-press. PlayUISound pools its Sound instances
    to prevent spam. AttachPressScale gives tactile feedback. BindTap
    accepts options.Sound and options.Ripple to toggle effects per element.

    [FIX] SOUND_IDS is now exported to LucidUI._SOUND_IDS. The
    sound-pack module (08b_soundpacks.lua) previously mutated this
    local directly, relying on chunk-scope visibility. That worked
    today but would silently break the moment this file's body is
    wrapped in a do...end block or extracted into a function. The
    export makes the reference stable regardless of future refactors.
]]

-- ============================================================
-- UI Sounds (MUST come before BindTap)
-- ============================================================
local soundPool = {}
local SOUND_IDS = {
    click = "rbxasset://sounds/electronicpingshort.wav",
    hover = "rbxasset://sounds/switch.wav",
}

-- [FIX] Stable export so 08b_soundpacks.lua can mutate SOUND_IDS
-- without depending on same-chunk scoping.
--
-- 00b_cleanup.lua sets getgenv().LucidUI = nil on every execution,
-- and 02_themes.lua is the module that actually creates the table.
-- Since 01b_polish runs before 02_themes, we bootstrap the table
-- here if it doesn't exist yet. 02_themes reuses the same instance.
getgenv().LucidUI = getgenv().LucidUI or {}
LucidUI = getgenv().LucidUI
LucidUI._SOUND_IDS = SOUND_IDS

local function PlayUISound(kind)
    local id = SOUND_IDS[kind]
    if not id or id == "" then return end

    soundPool[kind] = soundPool[kind] or {}
    local pool = soundPool[kind]

    local s
    for _, sound in ipairs(pool) do
        if not sound.Playing then s = sound break end
    end

    if not s then
        if #pool >= 4 then return end
        s = Instance.new("Sound")
        s.Volume = (kind == "click") and 0.15 or 0.07
        s.Parent = SoundService
        table.insert(pool, s)
    end

    s.SoundId = id  -- reapply every call so sound packs work on pooled sounds

    pcall(function() s:Play() end)
end

local function AttachHoverSound(element)
    local last = 0
    element.MouseEnter:Connect(function()
        local now = tick()
        if now - last < 0.12 then return end
        last = now
        PlayUISound("hover")
    end)
end

-- ============================================================
-- Press Scale
-- ============================================================
local function AttachPressScale(button, scaleAmount)
    scaleAmount = scaleAmount or 0.96
    local originalSize = button.Size

    button.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            Tween(button, 0.08, {
                Size = UDim2.new(
                    originalSize.X.Scale * scaleAmount, originalSize.X.Offset,
                    originalSize.Y.Scale * scaleAmount, originalSize.Y.Offset
                ),
            }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out):Play()
        end
    end)

    local function restore()
        Tween(button, 0.15, { Size = originalSize },
            Enum.EasingStyle.Back, Enum.EasingDirection.Out):Play()
    end

    button.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            restore()
        end
    end)
end

-- ============================================================
-- Gesture — global "did the finger swipe / scroll?" tracker
-- ============================================================
-- Every tap handler asks Gesture.IsDrag(obj) so that scrolling a list,
-- swiping the tab strip or flicking the page never activates whatever
-- button the finger happened to start on, and a tap that merely stops a
-- coasting scroll (momentum) is ignored too.
--
-- Two independent signals, so one failing never lets a swipe through:
--   * pointer travel   (finger moved more than a few pixels)
--   * scroll evidence  (a ScrollingFrame above the button changed its
--                       CanvasPosition during, or just before, the press)
local Gesture = { active = false, moved = false, blocked = false,
                  pressAt = 0, endedAt = 0, inertiaUntil = 0,
                  _conns = {}, _scroll = setmetatable({}, { __mode = "k" }) }
do
    local THRESH = 12            -- real pixels before a press counts as a drag
    local COAST  = 0.12          -- seconds a scroll is treated as "still coasting"
    local startPos, lastPos, lastT, speed = nil, nil, 0, 0

    local function isPress(t)
        return t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1
    end

    local function watch(sf)
        local info = Gesture._scroll[sf]
        if info then return info end
        info = { last = 0 }
        Gesture._scroll[sf] = info
        sf:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
            info.last = tick()
        end)
        return info
    end

    -- Start watching every ScrollingFrame above `obj` (now, or as soon as
    -- it is parented). Call once when a clickable is built.
    function Gesture.Arm(obj)
        local function arm()
            local p, found = obj.Parent, false
            while p do
                if p:IsA("ScrollingFrame") then watch(p); found = true end
                p = p.Parent
            end
            return found
        end
        if arm() then return end
        local conn
        conn = obj.AncestryChanged:Connect(function()
            if (arm() or obj:FindFirstAncestorWhichIsA("LayerCollector")) and conn then
                conn:Disconnect(); conn = nil
            end
        end)
    end

    -- True when a ScrollingFrame above `obj` moved at/after time `since`.
    function Gesture.ScrolledSince(obj, since)
        local p = obj and obj.Parent
        while p do
            if p:IsA("ScrollingFrame") then
                local info = Gesture._scroll[p]
                if info and info.last >= since then return true end
            end
            p = p.Parent
        end
        return false
    end

    table.insert(Gesture._conns, UserInputService.InputBegan:Connect(function(input)
        if not isPress(input.UserInputType) then return end
        startPos, lastPos, lastT, speed = input.Position, input.Position, tick(), 0
        Gesture.active  = true
        Gesture.moved   = false
        Gesture.pressAt = tick()
        Gesture.blocked = tick() < Gesture.inertiaUntil   -- landed on a coasting scroll
    end))

    table.insert(Gesture._conns, UserInputService.InputChanged:Connect(function(input)
        if not Gesture.active or not startPos then return end
        local t = input.UserInputType
        if t ~= Enum.UserInputType.Touch and t ~= Enum.UserInputType.MouseMovement then return end
        local now, pos = tick(), input.Position
        if (pos - startPos).Magnitude > THRESH then Gesture.moved = true end
        local dt = now - lastT
        if dt > 0.001 then
            speed = speed * 0.5 + ((pos - lastPos).Magnitude / dt) * 0.5
        end
        lastPos, lastT = pos, now
    end))

    table.insert(Gesture._conns, UserInputService.InputEnded:Connect(function(input)
        local t = input.UserInputType
        if not isPress(t) then return end
        if startPos and (input.Position - startPos).Magnitude > THRESH then
            Gesture.moved = true
        end
        Gesture.active  = false
        Gesture.endedAt = tick()
        if Gesture.moved and t == Enum.UserInputType.Touch and speed > 350 then
            -- A flick: the scroll frame keeps coasting for a moment.
            Gesture.inertiaUntil = tick() + math.clamp(speed / 3500, 0.15, 0.6)
        else
            Gesture.inertiaUntil = 0
        end
    end))

    -- `obj` (optional) lets the check also look at the scroll frames above
    -- the button that is being activated.
    function Gesture.IsDrag(obj)
        if not Gesture.active and tick() - Gesture.endedAt >= 0.4 then return false end
        if Gesture.moved or Gesture.blocked then return true end
        if obj and Gesture.ScrolledSince(obj, Gesture.pressAt - COAST) then return true end
        return false
    end
end

-- ============================================================
-- BindTap — tap vs drag discriminator
-- ============================================================
local function BindTap(guiObject, callback, options)
    options = options or {}
    local moveThreshold = options.MoveThreshold or 14
    local maxDuration   = options.MaxDuration   or 1.0
    local onDown        = options.OnDown
    local onCancel      = options.OnCancel
    local withSound     = options.Sound  ~= false
    local withScale     = options.Scale  == true
    local useFallback   = options.Fallback ~= false

    if withScale then
        AttachPressScale(guiObject, options.ScaleAmount)
    end

    Gesture.Arm(guiObject)

    -- [FIX] One physical tap must produce exactly ONE callback.
    --   * Touch + emulated mouse (Studio emulator, touch laptops, some
    --     executors) can deliver two InputBegan events per tap. A
    --     toggling callback (dropdown!) then opened and immediately
    --     closed itself, which looked like "dropdowns won't open".
    --   * Callback errors used to vanish inside pcall; they are now
    --     reported with warn() so a broken callback is visible.
    local lastFire, suppressUntil, downAt = 0, 0, 0
    local pressBlocked = false      -- this press landed on a coasting scroll

    local function fire(input)
        local now = tick()
        if now - lastFire < 0.2 then return end
        lastFire = now
        if withSound then pcall(PlayUISound, "click") end
        local ok, err = xpcall(callback, function(e)
            return tostring(e) .. "\n" .. debug.traceback()
        end, input)
        if not ok then
            warn("[LucidUI] tap callback error: " .. tostring(err))
        end
    end

    guiObject.InputBegan:Connect(function(input)
        local itype = input.UserInputType
        if itype ~= Enum.UserInputType.MouseButton1
        and itype ~= Enum.UserInputType.Touch then
            return
        end

        local startPos  = input.Position
        local startTime = tick()
        local moved     = false
        local finished  = false
        -- landed on a coasting scroll (speed guess OR the frame really moved)
        local blocked   = tick() < Gesture.inertiaUntil
            or Gesture.ScrolledSince(guiObject, startTime - 0.12)
        pressBlocked = blocked
        downAt = startTime

        if onDown then
            pcall(onDown, input)
        end

        local changeConn, endConn, localEndConn, destroyConn

        local function cleanup()
            for _, c in ipairs({ changeConn, endConn, localEndConn, destroyConn }) do
                if c then pcall(function() c:Disconnect() end) end
            end
            changeConn, endConn, localEndConn, destroyConn = nil, nil, nil, nil
        end

        local function finish()
            if finished then return end
            finished = true
            cleanup()

            local duration = tick() - startTime
            if (input.Position - startPos).Magnitude > moveThreshold then moved = true end
            local scrolled = Gesture.ScrolledSince(guiObject, startTime - 0.12)
            local isTap = (not moved) and (not blocked) and (not scrolled)
                and (not Gesture.IsDrag()) and duration <= maxDuration

            if isTap then
                fire(input)
            else
                suppressUntil = tick() + 0.25
                if onCancel then pcall(onCancel, input) end
            end
        end

        changeConn = UserInputService.InputChanged:Connect(function(changed)
            if changed ~= input then return end
            if (changed.Position - startPos).Magnitude > moveThreshold then
                moved = true
            end
        end)

        -- Global end event (identity match) ...
        endConn = UserInputService.InputEnded:Connect(function(ended)
            if ended == input then finish() end
        end)

        -- ... and the object's own end event, which does not depend on
        -- InputObject identity surviving the round trip on every device.
        localEndConn = guiObject.InputEnded:Connect(function(ended)
            if ended == input or ended.UserInputType == itype then
                finish()
            end
        end)

        destroyConn = guiObject.Destroying:Connect(function()
            finished = true
            cleanup()
        end)
    end)

    -- Safety net for real buttons: Activated fires for tap / click on
    -- every platform. The debounce above makes it harmless when the
    -- input path already handled the tap.
    if useFallback and guiObject:IsA("GuiButton") then
        guiObject.Activated:Connect(function(input)
            local now = tick()
            if now < suppressUntil then return end
            if pressBlocked or Gesture.IsDrag(guiObject) then return end
            if downAt > 0 and (now - downAt) > maxDuration then return end
            fire(input)
        end)
    end
end

-- ============================================================
-- Ripple
-- ============================================================
local function SpawnRipple(button, px, py)
    local parentZ = button.ZIndex or 1
    local ripple = Create("Frame", {
        Name = "LucidRipple",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(px, py),
        Size = UDim2.fromOffset(0, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.55,
        BorderSizePixel = 0,
        ZIndex = math.clamp(parentZ + 5, 1, 200),
        Parent = button,
    })
    Corner(999, ripple)

    local maxSize = math.max(button.AbsoluteSize.X, button.AbsoluteSize.Y) * 2.2
    local t = TweenService:Create(
        ripple,
        TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        {
            Size = UDim2.fromOffset(maxSize, maxSize),
            BackgroundTransparency = 1,
        }
    )
    t:Play()
    t.Completed:Connect(function()
        pcall(function() ripple:Destroy() end)
    end)
end

local function AttachRipple(button)
    button.ClipsDescendants = true
    button.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            local abs = button.AbsolutePosition
            local px = input.Position.X - abs.X
            local py = input.Position.Y - abs.Y
            SpawnRipple(button, px, py)
        end
    end)
end

-- ============================================================
-- Hover Glow
-- ============================================================
local function AttachHoverGlow(element, accent)
    accent = accent or Color3.fromRGB(90, 180, 255)
    local glow = Stroke(accent, 1.5, 1, element)

    element.MouseEnter:Connect(function()
        TweenService:Create(
            glow,
            TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { Transparency = 0.35 }
        ):Play()
    end)
    element.MouseLeave:Connect(function()
        TweenService:Create(
            glow,
            TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { Transparency = 1 }
        ):Play()
    end)

    return glow
end

-- ============================================================
-- Tooltip
-- ============================================================
local tooltipGui
local function GetTooltipGui()
    if tooltipGui and tooltipGui.Parent then return tooltipGui end
    tooltipGui = Create("ScreenGui", {
        Name = "LucidUI_Tooltip",
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        DisplayOrder = 400,
        Parent = PlayerGui,
    })
    return tooltipGui
end

local function AttachTooltip(element, text, opts)
    if not text or text == "" then return end
    opts = opts or {}
    local theme = opts.Theme or LucidUI._lastTheme or LucidUI.Themes.Default

    local tooltip
    element.MouseEnter:Connect(function()
        local gui = GetTooltipGui()
        tooltip = Create("Frame", {
            Name = "Tooltip",
            Size = UDim2.fromOffset(0, 26),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = theme.Background,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            ZIndex = 5,
            Parent = gui,
        })
        Corner(8, tooltip)
        Stroke(theme.Border, 1, 0.55, tooltip)

        local label = Create("TextLabel", {
            Text = text,
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextColor3 = theme.TextPrimary,
            BackgroundTransparency = 1,
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            ZIndex = 6,
            Parent = tooltip,
        })
        Create("UIPadding", {
            PaddingLeft  = UDim.new(0, 10),
            PaddingRight = UDim.new(0, 10),
            Parent = label,
        })

        local abs = element.AbsolutePosition
        local sz  = element.AbsoluteSize
        task.defer(function()
            if not tooltip or not tooltip.Parent then return end
            local w = tooltip.AbsoluteSize.X
            tooltip.Position = UDim2.fromOffset(
                abs.X + (sz.X - w) / 2,
                abs.Y - 34
            )
            tooltip.BackgroundTransparency = 1
            label.TextTransparency = 1
            Tween(tooltip, 0.18, { BackgroundTransparency = 0.15 }):Play()
            Tween(label,   0.18, { TextTransparency = 0 }):Play()
        end)
    end)

    element.MouseLeave:Connect(function()
        if tooltip and tooltip.Parent then
            local t = tooltip
            tooltip = nil
            Tween(t, 0.12, { BackgroundTransparency = 1 }):Play()
            for _, c in ipairs(t:GetDescendants()) do
                if c:IsA("TextLabel") then
                    Tween(c, 0.12, { TextTransparency = 1 }):Play()
                end
            end
            task.delay(0.15, function()
                pcall(function() t:Destroy() end)
            end)
        end
    end)
end
