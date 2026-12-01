--[[
    Premium icon set (outline, 24-grid, round caps).

    Replaces the old blocky solid icons with a consistent
    Lucide-style stroke set. Every icon is built from three cheap
    primitives: round-capped line frames, UIStroke rings and dots.

    Same API as before:
        LucidUI.IconBuilders.<name>(parent, size, color) -> holder, parts
        LucidUI.BuildIcon(name, parent, size, color)
    Recolouring works through parts:SetColor(c), RecolorIconParts and
    the theme tween loop (UIStroke is handled there already).

    New names: chevron, chevron_right, chevron_up, sparkles, send, bot,
    copy, sliders, code, minus, stopcircle (+ aliases: user, menu, x,
    close, bolt, alert, ai, gear, cog).

    Wrapped in do...end: zero top-level locals added.
]]
do

local ICON_DATA = {
    bars = {{"L",4,6,20,6,1},
        {"L",4,12,20,12,1},
        {"L",4,18,20,18,1}},
    bell = {{"P",{6,8.5,6.24,6.81,6.95,5.26,8.07,3.97,9.51,3.04,11.15,2.56,12.85,2.56,14.49,3.04,15.93,3.97,17.05,5.26,17.76,6.81,18,8.5,18.6,12.4,19.8,15.2,21,17,3,17,4.2,15.2,5.4,12.4,6,8.5},true,1},
        {"P",{14.13,19.87,13.87,20.45,13.46,20.94,12.93,21.29,12.32,21.48,11.68,21.48,11.07,21.29,10.54,20.94,10.13,20.45,9.87,19.87},false,1}},
    bot = {{"R",4,8,16,12,4},
        {"L",12,4.5,12,8,1},
        {"D",12,3.6,1.2},
        {"D",9,13.6,1.15},
        {"D",15,13.6,1.15},
        {"L",2,13,2,16,1},
        {"L",22,13,22,16,1},
        {"L",9.6,17.2,14.4,17.2,0.8}},
    check = {{"P",{4.5,12.5,9.5,17.5,19.5,7},false,1}},
    chevron = {{"P",{6,9,12,15,18,9},false,1}},
    chevron_right = {{"P",{9,6,15,12,9,18},false,1}},
    chevron_up = {{"P",{6,15,12,9,18,15},false,1}},
    code = {{"P",{8,7,3,12,8,17},false,1},
        {"P",{16,7,21,12,16,17},false,1},
        {"L",14,5,10,19,1}},
    coins = {{"C",9.2,9.2,6.2},
        {"D",9.2,9.2,1.5},
        {"P",{18.79,10.05,19.79,11.12,20.51,12.39,20.92,13.8,20.98,15.26,20.7,16.7,20.09,18.03,19.18,19.18,18.03,20.09,16.7,20.7,15.26,20.98,13.8,20.92,12.39,20.51,11.12,19.79,10.05,18.79},false,1}},
    copy = {{"R",9,9,12,12,2.5},
        {"P",{6,15,4.5,15,3,13.5,3,4.5,4.5,3,12.5,3,14,4.5,14,6},false,1}},
    cross = {{"L",6,6,18,18,1},
        {"L",18,6,6,18,1}},
    crown = {{"P",{2.8,6.4,7.6,10.2,12,3.8,16.4,10.2,21.2,6.4,19,16.2,5,16.2},true,1},
        {"L",5.5,20.4,18.5,20.4,1}},
    diamond = {{"P",{12,3,21,12,12,21,3,12},true,1}},
    dot = {{"D",12,12,4.5}},
    download = {{"L",12,3.5,12,15,1},
        {"P",{7,10.6,12,15.6,17,10.6},false,1},
        {"P",{4,16.5,4,19.6,5.4,21,18.6,21,20,19.6,20,16.5},false,1}},
    eye = {{"P",{2,12.01,3.03,10.18,4.39,8.58,6.03,7.27,7.9,6.3,9.91,5.7,12,5.5,14.09,5.7,16.1,6.3,17.97,7.27,19.61,8.58,20.97,10.18,22,12.01,22,11.99,20.97,13.82,19.61,15.42,17.97,16.73,16.1,17.7,14.09,18.3,12,18.5,9.91,18.3,7.9,17.7,6.03,16.73,4.39,15.42,3.03,13.82,2,11.99},true,1},
        {"C",12,12,3}},
    flame = {{"P",{12,2.6,14.6,6.2,17.6,9.4,19,13.4,18.2,17.4,15.8,20.2,12,21.3,8.2,20.2,5.8,17.4,5,13.4,6.2,10.4,8.2,12.2,9.6,9.2,10.4,5.6},true,1},
        {"P",{12,21.3,10.2,19.4,10,16.8,12,14.4,14,16.8,13.8,19.4,12,21.3},false,1}},
    gavel = {{"L",12.5,5.5,18.5,11.5,2.6},
        {"L",14,10,5.5,18.5,1},
        {"L",4,21,13,21,1}},
    home = {{"P",{3,10.5,12,3,21,10.5,21,19.5,19.5,21,4.5,21,3,19.5},true,1},
        {"P",{9.2,21,9.2,14,14.8,14,14.8,21},false,1}},
    info = {{"C",12,12,9.4},
        {"L",12,11,12,16.4,1},
        {"D",12,7.8,1}},
    lock = {{"R",4.5,10.5,15,10.5,2.5},
        {"P",{8,10.5,8,7.5,8.16,6.37,8.63,5.34,9.38,4.48,10.34,3.86,11.43,3.54,12.57,3.54,13.66,3.86,14.62,4.48,15.37,5.34,15.84,6.37,16,7.5,16,10.5},false,1},
        {"D",12,15.8,1.3}},
    minus = {{"L",5,12,19,12,1}},
    pause = {{"L",8.2,5.5,8.2,18.5,2.6},
        {"L",15.8,5.5,15.8,18.5,2.6}},
    person = {{"C",12,8,4},
        {"P",{5,21,5,19,6.2,16.2,9,15,15,15,17.8,16.2,19,19,19,21},false,1}},
    play = {{"P",{7,4.8,19,12,7,19.2},true,1}},
    plus = {{"L",5,12,19,12,1},
        {"L",12,5,12,19,1}},
    refresh = {{"P",{21,12,20.74,14.13,19.99,16.14,18.78,17.91,17.19,19.35,15.3,20.37,13.23,20.92,11.08,20.95,8.99,20.48,7.06,19.53,5.42,18.14,4.16,16.41,3.33,14.43,3.01,12.31,3.19,10.17,3.87,8.13,5.02,6.32,6.56,4.83,8.41,3.75,10.47,3.13,12.61,3.02,14.72,3.42,16.68,4.31,18.36,5.64,21,8},false,1},
        {"P",{21,3,21,8,16,8},false,1}},
    search = {{"C",10.6,10.6,6.6},
        {"L",15.6,15.6,20.6,20.6,1}},
    send = {{"P",{21.5,2.5,14.5,21.5,10.8,13.2,2.5,9.5},true,1},
        {"L",21.5,2.5,10.8,13.2,1}},
    shield = {{"P",{12,2.8,19.5,5.6,19.5,12,18.3,15.6,15.8,18.8,12,21.4,8.2,18.8,5.7,15.6,4.5,12,4.5,5.6},true,1},
        {"P",{8.8,12,11,14.2,15.4,9.6},false,1}},
    sliders = {{"L",3.5,7,20.5,7,1},
        {"L",3.5,17,20.5,17,1},
        {"C",9,7,2.6},
        {"C",15.5,17,2.6}},
    sparkles = {{"P",{11,3.5,13.2,9.8,19.5,12,13.2,14.2,11,20.5,8.8,14.2,2.5,12,8.8,9.8},true,1},
        {"L",19.5,3,19.5,7,1},
        {"L",17.5,5,21.5,5,1},
        {"L",19.5,17.5,19.5,20.5,0.8},
        {"L",18,19,21,19,0.8}},
    star = {{"P",{12,3,14.53,9.12,21.13,9.63,16.09,13.93,17.64,20.37,12,16.9,6.36,20.37,7.91,13.93,2.87,9.63,9.47,9.12},true,1}},
    stop = {{"R",5.5,5.5,13,13,3}},
    stopcircle = {{"C",12,12,9.4},
        {"R",8.6,8.6,6.8,6.8,1.6}},
    sword = {{"L",19.5,4.5,9.5,14.5,1.6},
        {"L",6.5,11.5,12.5,17.5,1},
        {"L",9,15,4.5,19.5,1},
        {"D",4,20,1.2}},
    target = {{"C",12,12,9},
        {"C",12,12,4.8},
        {"D",12,12,1.4}},
    trash = {{"L",3.5,6,20.5,6,1},
        {"P",{9,6,9,3.6,15,3.6,15,6},false,1},
        {"P",{5.6,6,6.5,19.8,7.7,21,16.3,21,17.5,19.8,18.4,6},false,1},
        {"L",10,10.4,10,16.6,1},
        {"L",14,10.4,14,16.6,1}},
    unlock = {{"R",4.5,10.5,15,10.5,2.5},
        {"P",{8,10.5,8,7.5,8.16,6.36,8.65,5.32,9.4,4.46,10.37,3.85,11.48,3.53,12.63,3.55,13.72,3.89,14.68,4.53,15.41,5.41,15.86,6.46},false,1},
        {"D",12,15.8,1.3}},
    warning = {{"P",{12,3.6,21.4,19.6,2.6,19.6},true,1},
        {"L",12,9.6,12,13.8,1},
        {"D",12,16.6,0.95}},
    zap = {{"P",{13,2.5,4.5,13.5,11,13.5,10,21.5,19.5,10,13,10},true,1}},
}

local ALIASES = {
    user = "person", menu = "bars", x = "cross", close = "cross",
    bolt = "zap", alert = "warning", ai = "sparkles",
    chevron_down = "chevron",
}

local function drawIcon(def, parent, size, color)
    size = size or 16
    local holder = IconHolder(parent, size)
    holder.Name = "LucidIcon"
    holder:SetAttribute("_lucidIcon", true)

    local s  = size / 24
    local sw = math.max(1.4, size / 12)
    local parts, strokes = {}, {}

    local function line(x1, y1, x2, y2, wm)
        local w = sw * (wm or 1)
        local dx, dy = (x2 - x1) * s, (y2 - y1) * s
        local len = math.sqrt(dx * dx + dy * dy)
        local f = Create("Frame", {
            Size = UDim2.fromOffset(len + w, w),
            Position = UDim2.fromOffset((x1 + x2) * 0.5 * s, (y1 + y2) * 0.5 * s),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Rotation = math.deg(math.atan2(dy, dx)),
            BackgroundColor3 = color,
            BorderSizePixel = 0,
            Parent = holder,
        })
        Corner(999, f)
        table.insert(parts, f)
    end

    local function ring(cx, cy, r)
        -- UIStroke grows OUTWARD from the frame edge, so the frame is
        -- inset by half the stroke to keep the centre-line on radius r.
        local d = math.max(2 * r * s - sw, 1)
        local f = Create("Frame", {
            Size = UDim2.fromOffset(d, d),
            Position = UDim2.fromOffset(cx * s, cy * s),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Parent = holder,
        })
        Corner(999, f)
        table.insert(strokes, Stroke(color, sw, 0, f))
    end

    local function dot(cx, cy, r)
        local d = math.max(2 * r * s, 1)
        local f = Create("Frame", {
            Size = UDim2.fromOffset(d, d),
            Position = UDim2.fromOffset(cx * s, cy * s),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = color,
            BorderSizePixel = 0,
            Parent = holder,
        })
        Corner(999, f)
        table.insert(parts, f)
    end

    local function rrect(x, y, w, h, rad)
        local f = Create("Frame", {
            Size = UDim2.fromOffset(math.max(w * s - sw, 1), math.max(h * s - sw, 1)),
            Position = UDim2.fromOffset((x + w * 0.5) * s, (y + h * 0.5) * s),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Parent = holder,
        })
        Corner(math.max(rad * s - sw * 0.5, 0), f)
        table.insert(strokes, Stroke(color, sw, 0, f))
    end

    for _, p in ipairs(def) do
        local k = p[1]
        if k == "L" then
            line(p[2], p[3], p[4], p[5], p[6])
        elseif k == "P" then
            local pts, closed, wm = p[2], p[3], p[4]
            local n = #pts // 2
            for i = 1, n - 1 do
                line(pts[2 * i - 1], pts[2 * i], pts[2 * i + 1], pts[2 * i + 2], wm)
            end
            if closed and n > 2 then
                line(pts[2 * n - 1], pts[2 * n], pts[1], pts[2], wm)
            end
        elseif k == "C" then
            ring(p[2], p[3], p[4])
        elseif k == "D" then
            dot(p[2], p[3], p[4])
        elseif k == "R" then
            rrect(p[2], p[3], p[4], p[5], p[6])
        end
    end

    return holder, AttachSetColor(parts, strokes)
end

for name, def in pairs(ICON_DATA) do
    IB[name] = function(parent, size, color)
        return drawIcon(def, parent, size, color or Color3.fromRGB(255, 255, 255))
    end
end

-- ------------------------------------------------------------
-- Gear (settings): 8 rounded teeth + a thick UIStroke ring, so the
-- centre is a TRUE hole (the old version painted a black "hole"
-- frame that never matched themed / glass backgrounds).
--
-- Keeps the original contract:
--   returns holder, spinTarget, parts, hole
-- `parts` holds ONLY Frames (callers tween BackgroundColor3 and
-- BackgroundTransparency on them); the ring stroke mirrors teeth[1].
-- `hole` is a zero-size dummy so legacy fade code stays harmless.
-- ------------------------------------------------------------
BuildGearIcon = function(parent, size, color, holeColor, opts)
    opts = opts or {}
    size = size or 18
    color = color or Color3.fromRGB(235, 238, 255)

    local s = size / 24
    local holder = IconHolder(parent, size)
    holder.Name = "LucidIcon"
    holder:SetAttribute("_lucidIcon", true)

    local parts = {}
    -- Chunky 8-tooth cog with a true hole and a small axle dot.
    local tw, tl, td = 3.6 * s, 4.6 * s, 9.0 * s
    for i = 1, 8 do
        local ang = (i - 1) * 45
        local rad = math.rad(ang - 90)
        local tooth = Create("Frame", {
            Size = UDim2.fromOffset(tw, tl),
            Position = UDim2.new(0.5, math.cos(rad) * td, 0.5, math.sin(rad) * td),
            AnchorPoint = Vector2.new(0.5, 0.5),
            Rotation = ang,
            BackgroundColor3 = color,
            BorderSizePixel = 0,
            Parent = holder,
        })
        Corner(tw * 0.3, tooth)
        table.insert(parts, tooth)
    end

    local ringW = 3.6 * s
    local ringD = math.max(6.8 * s, 1)
    local ringF = Create("Frame", {
        Name = "GearRing",
        Size = UDim2.fromOffset(ringD, ringD),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Parent = holder,
    })
    Corner(999, ringF)
    local ringStroke = Stroke(color, ringW, 0, ringF)

    -- Axle dot in the middle of the hole (a Frame, so it recolours and
    -- fades together with the teeth).
    local dotD = math.max(2.4 * s, 1.5)
    local dot = Create("Frame", {
        Name = "GearAxle",
        Size = UDim2.fromOffset(dotD, dotD),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = color,
        BorderSizePixel = 0,
        Parent = holder,
    })
    Corner(999, dot)
    table.insert(parts, dot)

    local lead = parts[1]
    lead:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
        ringStroke.Color = lead.BackgroundColor3
    end)
    lead:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
        ringStroke.Transparency = lead.BackgroundTransparency
    end)

    local hole = Create("Frame", {
        Name = "GearHole",
        Size = UDim2.fromOffset(0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Parent = holder,
    })

    if opts.badge then
        local bs = math.max(size * 0.28, 6)
        local badge = Create("Frame", {
            Name = "GearBadge",
            Size = UDim2.fromOffset(bs, bs),
            Position = UDim2.new(1, -size * 0.18, 0, -size * 0.05),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = Color3.fromRGB(255, 95, 87),
            BorderSizePixel = 0,
            ZIndex = 2,
            Parent = holder,
        })
        Corner(999, badge)
        table.insert(parts, badge)
    end

    return holder, holder, AttachSetColor(parts, {}), hole
end

IB.settings = function(parent, size, color)
    local holder, _, parts = BuildGearIcon(parent, size or 16, color or Color3.fromRGB(255, 255, 255))
    return holder, parts
end

for alias, target in pairs(ALIASES) do
    IB[alias] = IB[target]
end
IB.gear, IB.cog = IB.settings, IB.settings
IB.default = IB.dot

-- ------------------------------------------------------------
-- Text-glyph → icon helpers.
-- Gotham has no ▾ ▸ ★ ✓ glyphs, so on some phones they render as
-- empty boxes ("tofu"). These turn an existing TextLabel/TextButton
-- into an icon host: the text is blanked, an icon is built inside,
-- and the icon follows the label's TextColor3 (so every existing
-- theme tween / hover colour keeps working). Rotation also works,
-- because the icon is a child of the label.
-- ------------------------------------------------------------
LucidUI._IconText = function(lbl, name, size)
    if not lbl or not lbl.Parent then return nil end
    size = size or 14
    local ok, holder, api = pcall(LucidUI.BuildIcon, name, lbl, size, lbl.TextColor3)
    if not ok or not holder then return nil end
    lbl.Text = ""
    holder.AnchorPoint = Vector2.new(0.5, 0.5)
    holder.Position = UDim2.fromScale(0.5, 0.5)
    lbl:GetPropertyChangedSignal("TextColor3"):Connect(function()
        if api and api.SetColor then api:SetColor(lbl.TextColor3) end
    end)
    return api, holder
end

LucidUI._ChevronArrow = function(lbl)
    local ts = lbl and lbl.TextSize or 14
    return LucidUI._IconText(lbl, "chevron", math.max(10, math.min(ts, 14)))
end

end
