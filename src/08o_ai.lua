-- ============================================================
-- Module: 08o_ai.lua
-- ============================================================
--[[
    Built-in AI assistant — a mobile-first chat tab.

        local tab = Window:CreateAITab({ Name = "AI", Icon = "sparkles" })
        -- or at window creation:  CreateWindow({ ..., AI = true })

    Free by default (Pollinations, no key). Because the free tier is
    rate-limited (about one reply per ~45 s per IP) messages queue
    automatically and the status bar shows a countdown. For fast
    replies, point it at any OpenAI-compatible endpoint with your own
    key (Settings > AI Assistant > Custom).

    Local slash-commands never touch the network, so they are instant:
        /help  /clear  /density  /theme  /scale  /device  /style
        /provider  /copy

    Scripting API:
        LucidUI.AI:Ask(text)               -> ok, replyOrError   (yields)
        LucidUI.AI:Clear()
        LucidUI.AI:SetSystemPrompt(text)
        LucidUI.AI:RegisterCommand(name, help, function(args, ctx) -> text end)
        LucidUI.AI:CooldownLeft()          -> seconds
        LucidUI.AI:Configure({ Provider, Url, Model, Key, Style })

    Mobile details: the window lifts above the on-screen keyboard while
    typing, replies render as bubbles with code blocks that scroll
    sideways (never wider than the screen), and every reply has a copy
    button.

    Wrapped in do...end: adds no top-level locals.
]]

do

if not LucidUI or not LucidUI.Window then return end

local HttpSvc  = game:GetService("HttpService")
local UIS      = game:GetService("UserInputService")
local RunSvc   = game:GetService("RunService")
local TextSvc  = game:GetService("TextService")

-- ============================================================
-- Core
-- ============================================================
local AI = { History = {}, Commands = {}, _clearHooks = {} }
LucidUI.AI = AI

AI.Providers = {
    pollinations = {
        Name     = "Free AI",
        Url      = "https://text.pollinations.ai/openai",
        Model    = "openai",
        Cooldown = 45,
    },
    custom = {
        Name     = "Custom",
        Cooldown = 1,
    },
}

AI.SystemPrompt = table.concat({
    "You are the in-game assistant inside a Roblox script hub GUI on a phone.",
    "Answer first, in the first sentence. Casual, direct, no greetings or filler.",
    "No tables, no headings, no long lines. Use **bold** sparingly.",
    "Give code only when asked: Luau, under 12 lines, short lines, in a fenced block.",
    "If you are unsure, say so briefly instead of guessing.",
}, " ")

local STYLE = {
    brief    = "Keep replies to 1-4 short sentences or up to 5 short bullets.",
    detailed = "You may use up to about 10 short lines when the topic needs it.",
}

local function trim(s)
    s = tostring(s or "")
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    return s
end

local function notify(title, msg, variant)
    pcall(function()
        LucidUI:Notify({ Title = title, Message = msg, Variant = variant or "info", Duration = 2 })
    end)
end

local function copyText(text)
    local fn = (type(setclipboard) == "function" and setclipboard)
        or (type(toclipboard) == "function" and toclipboard)
        or (syn and syn.setclipboard)
        or (Clipboard and Clipboard.set)
    if not fn then return false end
    return (pcall(fn, text))
end

-- ------------------------------------------------------------
-- Config (lazy: LucidUI._prefs is loaded by a later module)
-- ------------------------------------------------------------
local function cfg()
    local prefs = LucidUI._prefs
    if type(prefs) ~= "table" then prefs = {}; LucidUI._prefs = prefs end
    if type(prefs.ai) ~= "table" then prefs.ai = {} end
    local c = prefs.ai
    if not AI.Providers[c.provider] then c.provider = "pollinations" end
    if c.style ~= "detailed" then c.style = "brief" end
    return c
end
AI._cfg = cfg

local function persist()
    if LucidUI._SavePrefs then pcall(LucidUI._SavePrefs) end
end

local function getKey()
    local c = cfg()
    return AI._sessionKey or (c.remember and c.key) or nil
end

function AI:SetKey(k)
    k = trim(k)
    if k == "" then return end            -- empty input keeps the old key
    AI._sessionKey = k
    local c = cfg()
    if c.remember then c.key = k; persist() end
end

function AI:SetRemember(on)
    local c = cfg()
    c.remember = on and true or false
    c.key = (on and AI._sessionKey) or nil
    persist()
end

function AI:KeyMask()
    local k = getKey()
    if not k then return "Paste API key" end
    return "Saved ****" .. k:sub(-4)
end

function AI:Configure(o)
    o = o or {}
    local c = cfg()
    if o.Provider and AI.Providers[o.Provider] then c.provider = o.Provider end
    if o.Url   then c.url   = trim(o.Url)   end
    if o.Model then c.model = trim(o.Model) end
    if o.Style and STYLE[o.Style] then c.style = o.Style end
    if o.Key   then AI:SetKey(o.Key) end
    persist()
end

function AI:SetSystemPrompt(s)
    if type(s) == "string" and s ~= "" then AI.SystemPrompt = s end
end

function AI:RegisterCommand(name, help, fn)
    if type(name) ~= "string" or type(fn) ~= "function" then return end
    AI.Commands[name:lower()] = { help = help or "", fn = fn }
end

-- ------------------------------------------------------------
-- History (persisted, last 20 messages)
-- ------------------------------------------------------------
local function hist()
    if not AI._histLoaded then
        AI._histLoaded = true
        AI.History = {}
        local c = cfg()
        if c.keepHistory ~= false and type(c.history) == "table" then
            for _, m in ipairs(c.history) do
                if type(m) == "table"
                    and (m.role == "user" or m.role == "assistant")
                    and type(m.content) == "string" then
                    table.insert(AI.History, { role = m.role, content = m.content })
                end
            end
        end
    end
    return AI.History
end
AI._hist = hist

local function saveHistory()
    local c = cfg()
    if c.keepHistory == false then c.history = nil; persist(); return end
    local h, out = hist(), {}
    for i = math.max(1, #h - 19), #h do
        out[#out + 1] = { role = h[i].role, content = h[i].content:sub(1, 2000) }
    end
    c.history = out
    persist()
end

function AI:Clear()
    AI.History = {}
    AI._histLoaded = true
    cfg().history = nil
    persist()
    for _, fn in ipairs(AI._clearHooks) do pcall(fn) end
end

function AI:Pop(n)
    local h = hist()
    for _ = 1, n or 1 do table.remove(h) end
    saveHistory()
end

function AI:CooldownLeft()
    return math.max(0, (AI._nextAt or 0) - tick())
end

-- ------------------------------------------------------------
-- HTTP
-- ------------------------------------------------------------
local function requestFn()
    return (syn and syn.request)
        or (http and http.request)
        or (fluxus and fluxus.request)
        or (krnl and krnl.request)
        or request
        or http_request
end

local function headerOf(h, key)
    if type(h) ~= "table" then return nil end
    key = key:lower()
    for k, v in pairs(h) do
        if tostring(k):lower() == key then return v end
    end
    return nil
end

local function httpCall(method, url, headers, body)
    local fn = requestFn()
    if fn then
        local ok, res = pcall(fn, { Url = url, Method = method, Headers = headers, Body = body })
        if not ok then return nil, "Network error: " .. tostring(res):sub(1, 80) end
        if type(res) ~= "table" then return nil, "Bad network response." end
        return {
            status  = tonumber(res.StatusCode or res.Status or res.status) or 0,
            body    = res.Body or res.body or "",
            headers = res.Headers or res.headers or {},
        }
    end
    local ok, res = pcall(function()
        return HttpSvc:RequestAsync({ Url = url, Method = method, Headers = headers, Body = body })
    end)
    if not ok then
        return nil, "HTTP isn't available here. Local /commands still work."
    end
    return { status = res.StatusCode, body = res.Body, headers = res.Headers or {} }
end

local function errorText(body)
    if type(body) ~= "string" or body == "" then return "no details" end
    local first = body:sub(1, 1)
    if first == "{" then
        local data = Compat.decode(body)
        if type(data) == "table" and data.error then
            local e = data.error
            if type(e) == "table" then return tostring(e.message or e.code or "error"):sub(1, 140) end
            return tostring(e):sub(1, 140)
        end
    end
    return (body:gsub("%s+", " ")):sub(1, 140)
end

local function parseReply(body)
    if type(body) ~= "string" or body == "" then return nil, "Empty reply." end

    local text
    local first = body:sub(1, 1)
    local data = (first == "{" or first == "[") and Compat.decode(body) or nil
    if type(data) == "table" then
        if data.error then return nil, errorText(body) end
        local ch = data.choices and data.choices[1]
        if ch then text = (ch.message and ch.message.content) or ch.text end
        if type(text) == "table" then
            local parts = {}
            for _, p in ipairs(text) do parts[#parts + 1] = tostring(p.text or "") end
            text = table.concat(parts)
        end
        if type(text) ~= "string" then return nil, "Unexpected reply format." end
    else
        text = body
    end

    text = text:gsub("<think>.-</think>", "")
    text = trim(text)

    -- The free endpoint sometimes appends a promo paragraph. Drop it.
    local idx = text:lower():find("pollinations", 1, true)
    if idx and (#text - idx) < 400 then
        local cut = text:sub(1, idx):match("^(.*)\n\n")
        text = cut and trim(cut) or text
        text = text:gsub("%s*%-%-%-+%s*$", "")
    end

    if text == "" then return nil, "Empty reply." end
    if #text > 4000 then text = text:sub(1, 4000) .. "..." end
    return text
end

-- ------------------------------------------------------------
-- Ask
-- ------------------------------------------------------------
local function systemText()
    local c = cfg()
    local s = AI.SystemPrompt .. " " .. (STYLE[c.style] or "")
    local kind = Compat.Device and Compat.Device.Kind
    if kind then s = s .. " Player device: " .. kind .. "." end
    return s
end

local function buildMessages(userText)
    local msgs = { { role = "system", content = systemText() } }
    local h = hist()
    for i = math.max(1, #h - 9), #h do
        msgs[#msgs + 1] = { role = h[i].role, content = h[i].content }
    end
    msgs[#msgs + 1] = { role = "user", content = userText }
    return msgs
end

function AI:Ask(userText)
    userText = trim(userText)
    if userText == "" then return false, "Empty message." end

    local c    = cfg()
    local prov = AI.Providers[c.provider]
    local url, model, key = prov.Url, prov.Model, nil

    if c.provider == "custom" then
        url, model, key = trim(c.url), trim(c.model), getKey()
        if url == "" then
            return false, "Add an endpoint URL in Settings > AI Assistant."
        end
        if not url:lower():match("^https://") then
            return false, "Endpoint must start with https://"
        end
        if model == "" then
            return false, "Add a model name in Settings > AI Assistant."
        end
    end

    local headers = { ["Content-Type"] = "application/json" }
    if key then headers["Authorization"] = "Bearer " .. key end

    local function post(withModel)
        local payload = { messages = buildMessages(userText), temperature = 0.7, stream = false }
        if withModel then payload.model = model end
        local body = Compat.encode(payload)
        if not body then return nil, "Could not encode request." end
        return httpCall("POST", url, headers, body)
    end

    AI._nextAt = tick() + (prov.Cooldown or 0)

    local attempts = { function() return post(true) end }
    if c.provider == "pollinations" then
        attempts[#attempts + 1] = function() return post(false) end
        attempts[#attempts + 1] = function()
            local q = "https://text.pollinations.ai/" .. HttpSvc:UrlEncode(userText:sub(1, 1200))
                .. "?model=openai&system=" .. HttpSvc:UrlEncode(systemText():sub(1, 400))
            return httpCall("GET", q, {}, nil)
        end
    end

    local lastErr = "Request failed."
    for _, attempt in ipairs(attempts) do
        local res, err = attempt()
        if not res then
            lastErr = err or lastErr
            AI._nextAt = 0                          -- request never left: no cooldown
            break                                   -- network-level failure: don't spam retries
        end

        local st = res.status
        if st == 402 or st == 429 then
            local ra = tonumber(headerOf(res.headers, "retry-after")) or (prov.Cooldown or 30)
            AI._nextAt = tick() + ra
            return false, ("Rate limited. Try again in %ds."):format(math.ceil(ra)), { rateLimited = true }
        elseif st == 401 or st == 403 then
            AI._nextAt = 0
            return false, "Auth failed. Check your API key."
        elseif st >= 200 and st < 300 then
            local text, perr = parseReply(res.body)
            if text then
                local h = hist()
                h[#h + 1] = { role = "user", content = userText }
                h[#h + 1] = { role = "assistant", content = text }
                saveHistory()
                return true, text
            end
            lastErr = perr or lastErr
            if c.provider ~= "pollinations" then break end
        else
            lastErr = ("Error %d: %s"):format(st, errorText(res.body))
            local retryable = (st == 400 or st == 404 or st == 422 or st >= 500)
            if not retryable then break end
        end
    end
    return false, lastErr
end

-- ============================================================
-- Local commands (instant, offline)
-- ============================================================
AI:RegisterCommand("help", "list commands", function()
    local names = {}
    for n in pairs(AI.Commands) do names[#names + 1] = n end
    table.sort(names)
    local lines = { "**Commands**" }
    for _, n in ipairs(names) do
        lines[#lines + 1] = "- /" .. n .. " : " .. AI.Commands[n].help
    end
    lines[#lines + 1] = "Anything else goes to the AI."
    return table.concat(lines, "\n")
end)

AI:RegisterCommand("clear", "wipe this chat", function(_, ctx)
    ctx.Clear()
end)

AI:RegisterCommand("density", "compact, normal or roomy", function(args)
    local map = {
        compact = "compact", normal = "comfortable", comfortable = "comfortable",
        roomy = "spacious", spacious = "spacious",
    }
    local key = map[trim(args):lower()]
    if not key then return "Use **/density compact**, **normal** or **roomy**." end
    LucidUI:SetDensity(key, true)
    return "Density: **" .. key .. "**."
end)

AI:RegisterCommand("theme", "switch theme, e.g. /theme nord", function(args, ctx)
    local names = LucidUI.GetThemeNames and LucidUI.GetThemeNames() or {}
    args = trim(args):lower()
    if args == "" then
        local shown = {}
        for i = 1, math.min(#names, 12) do shown[#shown + 1] = tostring(names[i]) end
        return "Themes: " .. table.concat(shown, ", ") .. (#names > 12 and ", ..." or "")
    end
    local pick
    for _, n in ipairs(names) do
        if tostring(n):lower() == args then pick = n break end
    end
    if not pick then
        for _, n in ipairs(names) do
            if tostring(n):lower():sub(1, #args) == args then pick = n break end
        end
    end
    if not pick then
        for _, n in ipairs(names) do
            if tostring(n):lower():find(args, 1, true) then pick = n break end
        end
    end
    if not pick then return "No theme matches **" .. args .. "**." end
    ctx.Window:SetTheme(pick)
    return "Theme: **" .. tostring(pick) .. "**."
end)

AI:RegisterCommand("scale", "auto, or a number 0.5 to 2", function(args)
    local Dev = Compat.Device
    if not Dev then return "Device module missing." end
    local a = trim(args):lower()
    if a == "" or a == "auto" then
        Dev.UserScale = nil
    else
        local n = tonumber(a)
        if not n or n < 0.5 or n > 2 then return "Use **/scale auto** or a number from 0.5 to 2." end
        Dev.UserScale = n
    end
    cfg()                                  -- make sure LucidUI._prefs exists
    LucidUI._prefs.uiScale = Dev.UserScale
    persist()
    if LucidUI.RefreshScale then LucidUI:RefreshScale() end
    return Dev.UserScale and ("UI scale: **" .. Dev.UserScale .. "**.") or "UI scale: **auto**."
end)

AI:RegisterCommand("device", "show device info", function(_, ctx)
    local D = Compat.Device
    if not D then return "Device module missing." end
    D.Refresh()
    local sc = ctx.Window.UIScale and ctx.Window.UIScale.Scale or 1
    return string.format("**%s** %dx%d%s\nUI scale %.2f, density %s\nExecutor: %s",
        D.Kind, math.floor(D.Viewport.X), math.floor(D.Viewport.Y),
        D.IsPortrait and " (portrait)" or "", sc, tostring(LucidUI._density),
        tostring(Compat.getExecutorName and Compat.getExecutorName() or "unknown"))
end)

AI:RegisterCommand("style", "brief or detailed replies", function(args)
    local a = trim(args):lower()
    if a ~= "brief" and a ~= "detailed" then return "Use **/style brief** or **detailed**." end
    cfg().style = a
    persist()
    return "Reply style: **" .. a .. "**."
end)

AI:RegisterCommand("provider", "free or custom", function(args)
    local a = trim(args):lower()
    if a == "free" then cfg().provider = "pollinations"
    elseif a == "custom" then cfg().provider = "custom"
    else return "Use **/provider free** or **custom**." end
    persist()
    return "Provider: **" .. a .. "**."
end)

AI:RegisterCommand("copy", "copy the last reply", function(_, ctx)
    local last = ctx.Last()
    if not last then return "Nothing to copy yet." end
    return copyText(last) and "Copied." or "Your executor can't set the clipboard."
end)

-- ============================================================
-- Text rendering helpers
-- ============================================================
local function esc(s)
    s = s:gsub("&", "&amp;")
    s = s:gsub("<", "&lt;")
    s = s:gsub(">", "&gt;")
    return s
end

local function richText(s, accentHex)
    s = esc(s)
    s = s:gsub("^#+%s*([^\n]+)", "**%1**")
    s = s:gsub("\n#+%s*([^\n]+)", "\n**%1**")
    s = s:gsub("^[%*%-]%s+", "- ")
    s = s:gsub("\n[%*%-]%s+", "\n- ")
    s = s:gsub("%*%*(.-)%*%*", "<b>%1</b>")
    s = s:gsub("`([^`\n]+)`", '<font color="#' .. accentHex .. '">%1</font>')
    s = s:gsub("%*([^%*\n]+)%*", "<i>%1</i>")
    return s
end

local function plainText(s)
    s = s:gsub("%*%*", "")
    s = s:gsub("`", "")
    s = s:gsub("^#+%s*", "")
    s = s:gsub("\n#+%s*", "\n")
    return s
end

local function parseSegments(text)
    local segs, pos = {}, 1
    while true do
        local s, e, lang, code = text:find("```([%w_%-]*)[ \t]*\n?(.-)```", pos)
        if not s then break end
        local before = trim(text:sub(pos, s - 1))
        if before ~= "" then segs[#segs + 1] = { text = before } end
        code = code:gsub("\n+$", "")
        if code ~= "" then segs[#segs + 1] = { code = code, lang = lang or "" } end
        pos = e + 1
    end
    local rest = trim(text:sub(pos))
    if rest ~= "" then segs[#segs + 1] = { text = (rest:gsub("```", "")) } end
    if #segs == 0 then segs[1] = { text = text } end
    return segs
end

local function measure(text, size, font, maxW)
    local ok, v = pcall(function()
        return TextSvc:GetTextSize(text, size, font, Vector2.new(maxW, 10000))
    end)
    if ok then return v end
    local lines = math.max(1, math.ceil(#text * size * 0.55 / math.max(maxW, 40)))
    return Vector2.new(math.min(maxW, #text * size * 0.55), lines * size * 1.3)
end

local FONT_MULT = { compact = 0.92, comfortable = 1, spacious = 1.08 }
local function ts(base)
    return math.max(9, math.floor(base * (FONT_MULT[LucidUI._density] or 1) + 0.5))
end

local function fadeIn(root, dur)
    if LucidUI._reduceMotion then return end
    local jobs = {}
    local function add(o, prop)
        local target = o[prop]
        if target < 1 then jobs[#jobs + 1] = { o, prop, target } end
    end
    local function visit(o)
        if o:IsA("GuiObject") then
            add(o, "BackgroundTransparency")
            if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then
                add(o, "TextTransparency")
            end
        elseif o:IsA("UIStroke") then
            add(o, "Transparency")
        end
    end
    visit(root)
    for _, d in ipairs(root:GetDescendants()) do visit(d) end
    for _, j in ipairs(jobs) do j[1][j[2]] = 1 end
    for _, j in ipairs(jobs) do
        TweenService:Create(j[1], TweenInfo.new(dur or 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            { [j[2]] = j[3] }):Play()
    end
end

-- ============================================================
-- Chat tab
-- ============================================================
local ERR_COLOR = Color3.fromRGB(235, 87, 87)
local WHITE     = Color3.fromRGB(255, 255, 255)

function LucidUI.Window:CreateAITab(config)
    config = config or {}
    local W = self
    local function T() return W.Theme end

    local tab  = W:CreateTab({ Name = config.Name or "AI", Icon = config.Icon or "sparkles" })
    local page = tab.Page

    -- Turn the scrolling page into a fixed canvas: the chat manages its
    -- own scrolling.
    page.ScrollingEnabled    = false
    page.AutomaticCanvasSize = Enum.AutomaticSize.None
    page.CanvasSize          = UDim2.new()
    page.ScrollBarThickness  = 0
    for _, ch in ipairs(page:GetChildren()) do
        if ch:IsA("UIListLayout") or ch:IsA("UIPadding") then ch:Destroy() end
    end

    local TOP_H, IN_H, CHIP_H, GAP = 30, 40, 28, 6
    local PADX, PADY = 12, 8

    local root = Create("Frame", {
        Name = "AIChat", BackgroundTransparency = 1,
        Size = UDim2.fromScale(1, 1), Parent = page,
    })
    root:SetAttribute("_lucidSkip", true)

    local static  = {}      -- recolour callbacks for fixed UI
    local msgs    = {}      -- chat entries
    local queue   = {}
    local running, waiting = false, false
    local token   = 0
    local typingRow
    local order   = 0

    -- ---------- toolbar ----------
    local toolbar = Create("Frame", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, TOP_H), Parent = root,
    })
    local status = Create("TextLabel", {
        Text = "", Font = Enum.Font.GothamMedium, TextSize = 11,
        TextColor3 = T().TextMuted, BackgroundTransparency = 1,
        TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -72, 1, -4), Parent = toolbar,
    })
    local cdBack = Create("Frame", {
        BackgroundColor3 = T().Surface, BackgroundTransparency = 0.4, BorderSizePixel = 0,
        Position = UDim2.new(0, 0, 1, -3), Size = UDim2.new(1, -72, 0, 2),
        Visible = false, Parent = toolbar,
    })
    Corner(1, cdBack)
    local cdFill = Create("Frame", {
        BackgroundColor3 = T().Accent, BorderSizePixel = 0,
        Size = UDim2.fromScale(0, 1), Parent = cdBack,
    })
    Corner(1, cdFill)

    local function iconButton(parent, name, iconSize, w, h)
        local btn = Create("TextButton", {
            Text = "", AutoButtonColor = false,
            BackgroundColor3 = T().Surface, BackgroundTransparency = 0.35,
            BorderSizePixel = 0, Size = UDim2.fromOffset(w, h), Parent = parent,
        })
        Corner(8, btn)
        local ok, holder, api = pcall(LucidUI.BuildIcon, name, btn, iconSize, T().TextSecondary)
        if ok and holder then
            holder.AnchorPoint = Vector2.new(0.5, 0.5)
            holder.Position = UDim2.fromScale(0.5, 0.5)
        end
        return btn, api, holder
    end

    local regenBtn, regenApi = iconButton(toolbar, "refresh", 14, 28, 26)
    regenBtn.Position = UDim2.new(1, -62, 0, 0)
    local clearBtn, clearApi = iconButton(toolbar, "trash", 14, 28, 26)
    clearBtn.Position = UDim2.new(1, -30, 0, 0)

    -- ---------- message list ----------
    local list = Create("ScrollingFrame", {
        Name = "Messages", BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 3, ScrollBarImageColor3 = T().TextMuted,
        ScrollBarImageTransparency = 0.5,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Parent = root,
    })
    Create("UIListLayout", {
        Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list,
    })
    Create("UIPadding", {
        PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 6),
        PaddingRight = UDim.new(0, 8), Parent = list,
    })

    -- ---------- empty state ----------
    local empty = Create("Frame", {
        BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.new(0.9, 0, 0, 96),
        Parent = root,
    })
    local okI, eIcon, eApi = pcall(LucidUI.BuildIcon, "sparkles", empty, 28, T().Accent)
    if okI and eIcon then
        eIcon.AnchorPoint = Vector2.new(0.5, 0)
        eIcon.Position = UDim2.new(0.5, 0, 0, 0)
    end
    local eTitle = Create("TextLabel", {
        Text = "Ask me anything", Font = Enum.Font.GothamBold, TextSize = 15,
        TextColor3 = T().TextPrimary, BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 38), Size = UDim2.new(1, 0, 0, 20), Parent = empty,
    })
    local eHint = Create("TextLabel", {
        Text = "Luau, game tips, or hub settings. Type /help for instant commands.",
        Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
        TextColor3 = T().TextMuted, BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 60), Size = UDim2.new(1, 0, 0, 34), Parent = empty,
    })

    -- ---------- suggestion chips ----------
    local chips = Create("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X,
        ScrollingDirection = Enum.ScrollingDirection.X,
        Size = UDim2.new(1, 0, 0, CHIP_H), Parent = root,
    })
    Create("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center,
        SortOrder = Enum.SortOrder.LayoutOrder, Parent = chips,
    })

    -- ---------- input row ----------
    local inputRow = Create("Frame", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, IN_H), Parent = root,
    })
    local inputFrame = Create("Frame", {
        BackgroundColor3 = T().Background, BackgroundTransparency = 0.35, BorderSizePixel = 0,
        Size = UDim2.new(1, -48, 1, 0), Parent = inputRow,
    })
    Corner(12, inputFrame)
    local inputStroke = Stroke(T().Border, 1, 0.6, inputFrame)
    local box = Create("TextBox", {
        Text = "", PlaceholderText = "Ask or type /help",
        PlaceholderColor3 = T().TextMuted, Font = Enum.Font.Gotham, TextSize = 13,
        TextColor3 = T().TextPrimary, BackgroundTransparency = 1,
        ClearTextOnFocus = false, MultiLine = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0),
        Parent = inputFrame,
    })
    local sendBtn = Create("TextButton", {
        Text = "", AutoButtonColor = false, BorderSizePixel = 0,
        BackgroundColor3 = T().Accent, BackgroundTransparency = 0.05,
        Position = UDim2.new(1, -40, 0, 0), Size = UDim2.fromOffset(40, IN_H),
        Parent = inputRow,
    })
    Corner(12, sendBtn)
    local _, sendHolder = pcall(LucidUI.BuildIcon, "send", sendBtn, 16, WHITE)
    local _, stopHolder = pcall(LucidUI.BuildIcon, "stop", sendBtn, 14, WHITE)
    for _, h in ipairs({ sendHolder, stopHolder }) do
        if typeof(h) == "Instance" then
            h.AnchorPoint = Vector2.new(0.5, 0.5)
            h.Position = UDim2.fromScale(0.5, 0.5)
        end
    end
    if typeof(stopHolder) == "Instance" then stopHolder.Visible = false end

    -- ---------- layout ----------
    local function relayout()
        local chipsOn = chips.Visible
        local bottom = IN_H + GAP + (chipsOn and (CHIP_H + GAP) or 0)
        list.Position = UDim2.fromOffset(0, TOP_H + 2)
        list.Size = UDim2.new(1, 0, 1, -(TOP_H + 2 + bottom + 2))
        chips.Position = UDim2.new(0, 0, 1, -(IN_H + GAP + CHIP_H))
        inputRow.Position = UDim2.new(0, 0, 1, -IN_H)
    end

    local function refreshChrome()
        chips.Visible = (#msgs == 0)
        empty.Visible = (#msgs == 0)
        relayout()
    end

    -- ---------- sizing ----------
    local function uiScale()
        return (W.UIScale and W.UIScale.Scale > 0) and W.UIScale.Scale or 1
    end

    local function bubbleMax()
        local w = list.AbsoluteSize.X / uiScale()
        if w < 120 then
            local m = W.Main and W.Main.Size.X.Offset or 620
            w = math.max(m - 40, 240)
        end
        return math.floor(w * 0.88) - 8
    end

    local function scrollEnd(animate)
        task.spawn(function()
            task.wait(0.06)
            if not list.Parent then return end
            local y = math.max(0, (list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y) / uiScale())
            if animate and not LucidUI._reduceMotion then
                Tween(list, 0.25, { CanvasPosition = Vector2.new(0, y) }, Enum.EasingStyle.Quart):Play()
            else
                list.CanvasPosition = Vector2.new(0, y)
            end
        end)
    end

    -- ---------- message rows ----------
    local function newRow(kind)
        order = order + 1
        local row = Create("Frame", {
            BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y,
            Size = UDim2.new(1, 0, 0, 0), LayoutOrder = order, Parent = list,
        })
        Create("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = (kind == "user") and Enum.HorizontalAlignment.Right
                or Enum.HorizontalAlignment.Left,
            SortOrder = Enum.SortOrder.LayoutOrder, Parent = row,
        })
        return row
    end

    local function buildUser(e)
        e.row = newRow("user")
        local b = Create("TextLabel", {
            Text = e.text, Font = Enum.Font.GothamMedium, TextSize = ts(13),
            TextColor3 = WHITE, TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
            BackgroundColor3 = T().Accent, BackgroundTransparency = 0.08, BorderSizePixel = 0,
            AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromOffset(100, 0),
            Parent = e.row,
        })
        b:SetAttribute("_lucidBaseTS", 13)
        Corner(14, b)
        Create("UIPadding", {
            PaddingLeft = UDim.new(0, PADX), PaddingRight = UDim.new(0, PADX),
            PaddingTop = UDim.new(0, PADY), PaddingBottom = UDim.new(0, PADY), Parent = b,
        })
        e.fit = function()
            local maxOuter = bubbleMax()
            local sz = measure(e.text, ts(13), Enum.Font.GothamMedium, maxOuter - PADX * 2)
            b.Size = UDim2.fromOffset(math.min(maxOuter, math.ceil(sz.X * 1.04) + PADX * 2 + 2), 0)
        end
        e.recolor = function(t) b.BackgroundColor3 = t.Accent end
        e.fit()
    end

    local function buildCode(parent, seg, layoutOrder)
        local HEAD = 22
        local code = seg.code:gsub("\t", "    ")
        local sz = measure(code, 11, Enum.Font.Code, 100000)
        local bodyH = math.min(math.ceil(sz.Y) + 14, 180)

        local f = Create("Frame", {
            BackgroundColor3 = T().Background, BackgroundTransparency = 0.1, BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, HEAD + bodyH), LayoutOrder = layoutOrder, Parent = parent,
        })
        Corner(8, f)
        local fs = Stroke(T().Border, 1, 0.6, f)
        local lang = Create("TextLabel", {
            Text = (seg.lang ~= "" and seg.lang or "code"), Font = Enum.Font.GothamBold, TextSize = 10,
            TextColor3 = T().TextMuted, BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -76, 0, HEAD), Parent = f,
        })
        local copy = Create("TextButton", {
            Text = "Copy", Font = Enum.Font.GothamBold, TextSize = 10, AutoButtonColor = false,
            TextColor3 = T().TextSecondary, BackgroundColor3 = T().Surface,
            BackgroundTransparency = 0.3, BorderSizePixel = 0,
            Position = UDim2.new(1, -58, 0, 3), Size = UDim2.fromOffset(52, 16), Parent = f,
        })
        Corner(6, copy)
        BindTap(copy, function()
            if copyText(seg.code) then
                copy.Text = "Copied"
                task.delay(1.2, function() if copy.Parent then copy.Text = "Copy" end end)
            else
                notify("Copy failed", "Your executor can't set the clipboard.", "warn")
            end
        end)

        local scroll = Create("ScrollingFrame", {
            BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
            ScrollBarImageTransparency = 0.5, ScrollBarImageColor3 = T().TextMuted,
            ScrollingDirection = Enum.ScrollingDirection.XY,
            AutomaticCanvasSize = Enum.AutomaticSize.None,
            CanvasSize = UDim2.fromOffset(math.ceil(sz.X) + 22, math.ceil(sz.Y) + 14),
            Position = UDim2.fromOffset(0, HEAD), Size = UDim2.new(1, 0, 0, bodyH), Parent = f,
        })
        local codeLbl = Create("TextLabel", {
            Text = code, Font = Enum.Font.Code, TextSize = 11,
            TextColor3 = T().TextPrimary, BackgroundTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
            Position = UDim2.fromOffset(10, 6),
            Size = UDim2.fromOffset(math.ceil(sz.X) + 4, math.ceil(sz.Y) + 4), Parent = scroll,
        })
        codeLbl:SetAttribute("_lucidBaseTS", 11)
        return f, function(t)
            f.BackgroundColor3 = t.Background
            fs.Color = t.Border
            lang.TextColor3 = t.TextMuted
            copy.TextColor3 = t.TextSecondary
            copy.BackgroundColor3 = t.Surface
            codeLbl.TextColor3 = t.TextPrimary
        end
    end

    local function buildAI(e)
        local isErr = (e.kind == "err")
        e.row = newRow("ai")
        local b = Create("Frame", {
            BackgroundColor3 = T().Surface, BackgroundTransparency = 0.25, BorderSizePixel = 0,
            AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromOffset(100, 0), Parent = e.row,
        })
        Corner(14, b)
        local bs = Stroke(isErr and ERR_COLOR or T().Border, 1, isErr and 0.35 or 0.55, b)
        Create("UIPadding", {
            PaddingLeft = UDim.new(0, PADX), PaddingRight = UDim.new(0, PADX),
            PaddingTop = UDim.new(0, PADY), PaddingBottom = UDim.new(0, PADY - 2), Parent = b,
        })
        Create("UIListLayout", {
            Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = b,
        })

        local labels, recolors, hasCode = {}, {}, false
        local segs = parseSegments(e.text)
        for i, seg in ipairs(segs) do
            if seg.code then
                hasCode = true
                local _, rc = buildCode(b, seg, i)
                recolors[#recolors + 1] = rc
            else
                local lbl = Create("TextLabel", {
                    Text = richText(seg.text, T().Accent:ToHex()), RichText = true,
                    Font = Enum.Font.Gotham, TextSize = ts(13),
                    TextColor3 = isErr and ERR_COLOR or T().TextPrimary,
                    TextWrapped = true, BackgroundTransparency = 1,
                    TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
                    AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0),
                    LayoutOrder = i, Parent = b,
                })
                lbl:SetAttribute("_lucidBaseTS", 13)
                labels[#labels + 1] = { lbl = lbl, plain = plainText(seg.text) }
            end
        end

        if not isErr then
            local bar = Create("Frame", {
                BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18),
                LayoutOrder = 9999, Parent = b,
            })
            local cb, capi = iconButton(bar, "copy", 11, 24, 18)
            cb.BackgroundTransparency = 1
            cb.Position = UDim2.new(1, -24, 0, 0)
            BindTap(cb, function()
                if copyText(e.text) then
                    notify("Copied", "Reply copied to clipboard.", "success")
                else
                    notify("Copy failed", "Your executor can't set the clipboard.", "warn")
                end
            end)
            recolors[#recolors + 1] = function(t)
                if capi and capi.SetColor then capi:SetColor(t.TextMuted) end
            end
        end

        e.fit = function()
            local maxOuter = bubbleMax()
            local inner = maxOuter - PADX * 2
            local widest = 0
            for _, l in ipairs(labels) do
                local sz = measure(l.plain, ts(13), Enum.Font.Gotham, inner)
                widest = math.max(widest, sz.X)
            end
            local w = hasCode and maxOuter or math.min(maxOuter, math.ceil(widest * 1.05) + PADX * 2 + 2)
            b.Size = UDim2.fromOffset(math.max(w, 70), 0)
        end
        e.recolor = function(t)
            b.BackgroundColor3 = t.Surface
            if not isErr then bs.Color = t.Border end
            for _, l in ipairs(labels) do
                l.lbl.TextColor3 = isErr and ERR_COLOR or t.TextPrimary
            end
            for _, rc in ipairs(recolors) do pcall(rc, t) end
        end
        e.fit()
    end

    local function addMessage(kind, text, silent, isLocal)
        local e = { kind = kind, text = text, isLocal = isLocal }
        if kind == "user" then buildUser(e) else buildAI(e) end
        msgs[#msgs + 1] = e
        refreshChrome()
        if not silent then fadeIn(e.row, 0.22) end
        scrollEnd(not silent)
        return e
    end

    -- ---------- typing indicator ----------
    local function showTyping()
        if typingRow then return end
        local row = newRow("ai")
        local b = Create("Frame", {
            BackgroundColor3 = T().Surface, BackgroundTransparency = 0.25, BorderSizePixel = 0,
            Size = UDim2.fromOffset(56, 30), Parent = row,
        })
        Corner(14, b)
        Stroke(T().Border, 1, 0.55, b)
        local dots = {}
        for i = 1, 3 do
            dots[i] = Create("Frame", {
                BackgroundColor3 = T().TextSecondary, BorderSizePixel = 0,
                Size = UDim2.fromOffset(6, 6),
                Position = UDim2.new(0, 14 + (i - 1) * 12, 0.5, -3), Parent = b,
            })
            Corner(3, dots[i])
        end
        typingRow = row
        task.spawn(function()
            local t = 0
            while b.Parent do
                t = t + 1
                for i, d in ipairs(dots) do
                    Tween(d, 0.25, { BackgroundTransparency = ((t + i) % 3 == 0) and 0 or 0.65 }):Play()
                end
                task.wait(0.28)
            end
        end)
        scrollEnd(true)
    end

    local function hideTyping()
        if typingRow then typingRow:Destroy() typingRow = nil end
    end

    -- ---------- status ----------
    local function busy() return waiting or #queue > 0 end

    local function refreshStatus()
        local c = cfg()
        local prov = AI.Providers[c.provider]
        local left = AI:CooldownLeft()
        local text
        if waiting then
            text = prov.Name .. " - thinking..."
        elseif #queue > 0 then
            text = ("%s - queued, sending in %ds"):format(prov.Name, math.ceil(left))
        elseif left > 0 then
            text = ("%s - next reply in %ds"):format(prov.Name, math.ceil(left))
        else
            text = prov.Name .. " - ready"
        end
        status.Text = text

        local showBar = left > 0 and (prov.Cooldown or 0) > 1
        cdBack.Visible = showBar
        if showBar then
            Tween(cdFill, 0.5, { Size = UDim2.fromScale(math.clamp(left / prov.Cooldown, 0, 1), 1) },
                Enum.EasingStyle.Linear):Play()
        end

        if typeof(sendHolder) == "Instance" and typeof(stopHolder) == "Instance" then
            local b = busy()
            sendHolder.Visible = not b
            stopHolder.Visible = b
        end
    end

    -- ---------- sending ----------
    local function lastAIText()
        for i = #msgs, 1, -1 do
            if msgs[i].kind == "ai" and not msgs[i].isLocal then return msgs[i].text end
        end
        return nil
    end

    local function clearChat()
        for _, e in ipairs(msgs) do
            if e.row then e.row:Destroy() end
        end
        msgs = {}
        queue = {}
        token = token + 1
        waiting = false
        hideTyping()
        refreshChrome()
        refreshStatus()
    end

    local function runCommand(text)
        local name, args = text:match("^/(%S+)%s*(.-)%s*$")
        name = name and name:lower() or ""
        local cmd = AI.Commands[name]
        if not cmd then return ("Unknown command **/%s**. Try /help."):format(name) end
        local ctx = {
            Window = W,
            Last   = lastAIText,
            Clear  = function() AI:Clear() end,   -- clears every open chat via hook
        }
        local ok, res = pcall(cmd.fn, args or "", ctx)
        if not ok then return "Command failed: " .. tostring(res):sub(1, 120) end
        return res
    end

    local worker
    worker = function()
        if running then return end
        running = true
        task.spawn(function()
            while #queue > 0 and root.Parent do
                -- Peek (don't remove) so the item still counts as queued
                -- while we wait out the cooldown: busy() stays true, the
                -- button shows Stop and Regenerate can't double-send it.
                local item  = queue[1]
                local myTok = token

                while AI:CooldownLeft() > 0 and myTok == token and root.Parent do
                    task.wait(0.25)
                end
                if myTok ~= token or not root.Parent or queue[1] ~= item then break end
                table.remove(queue, 1)

                waiting = true
                showTyping()
                refreshStatus()
                local ok, text, meta = AI:Ask(item.text)
                waiting = false
                hideTyping()

                if myTok ~= token then
                    if ok then AI:Pop(2) end          -- cancelled mid-flight: drop the reply
                elseif not ok and meta and meta.rateLimited and (item.tries or 0) < 3 then
                    -- Free tier said "slow down": keep the message queued and
                    -- retry automatically once the cooldown ends.
                    item.tries = (item.tries or 0) + 1
                    table.insert(queue, 1, item)
                else
                    addMessage(ok and "ai" or "err", text)
                end
                refreshStatus()
            end
            running = false
            refreshStatus()
            if #queue > 0 and root.Parent then worker() end
        end)
    end

    local function submit(raw)
        local text = trim(raw)
        if text == "" then return end
        if text:sub(1, 1) == "/" then
            addMessage("user", text)
            local reply = runCommand(text)
            if reply and reply ~= "" then addMessage("ai", reply, false, true) end
            return
        end
        addMessage("user", text)
        queue[#queue + 1] = { text = text }
        refreshStatus()
        worker()
    end

    local function cancelAll()
        queue = {}
        token = token + 1
        hideTyping()
        waiting = false
        refreshStatus()
    end

    local function regenerate()
        if busy() then return end
        local lastUser, lastIdx
        for i = #msgs, 1, -1 do
            if msgs[i].kind == "user" and msgs[i].text:sub(1, 1) ~= "/" then
                lastUser, lastIdx = msgs[i].text, i
                break
            end
        end
        if not lastUser then return end
        -- drop everything after that user message
        for i = #msgs, lastIdx + 1, -1 do
            local e = msgs[i]
            if e.kind == "ai" and not e.isLocal then
                local h = AI._hist()
                local n = #h
                if n >= 2 and h[n].role == "assistant" and h[n - 1].role == "user" then AI:Pop(2) end
            end
            if e.row then e.row:Destroy() end
            table.remove(msgs, i)
        end
        queue[#queue + 1] = { text = lastUser }
        refreshStatus()
        worker()
    end

    -- ---------- chips ----------
    local suggestions = config.Suggestions or {
        "/help", "What is a RemoteEvent?", "Explain UIScale", "/density compact",
    }
    local chipObjs = {}
    for i, s in ipairs(suggestions) do
        local w = measure(s, 12, Enum.Font.GothamMedium, 1000).X + 24
        local chip = Create("TextButton", {
            Text = s, Font = Enum.Font.GothamMedium, TextSize = 12, AutoButtonColor = false,
            TextColor3 = T().TextSecondary, BackgroundColor3 = T().Surface,
            BackgroundTransparency = 0.35, BorderSizePixel = 0,
            Size = UDim2.fromOffset(math.ceil(w), CHIP_H - 2), LayoutOrder = i, Parent = chips,
        })
        Corner(14, chip)
        local cs = Stroke(T().Border, 1, 0.6, chip)
        chipObjs[#chipObjs + 1] = { chip = chip, stroke = cs }
        BindTap(chip, function() submit(s) end)
    end

    -- ---------- input wiring ----------
    box.Focused:Connect(function()
        Tween(inputStroke, 0.15, { Color = T().Accent, Transparency = 0.1 }):Play()
    end)

    -- Lift the window above the on-screen keyboard.
    local kbShift = 0
    local function liftForKeyboard()
        if not UIS.TouchEnabled then return end
        task.delay(0.3, function()
            if not box:IsFocused() or not UIS.OnScreenKeyboardVisible or not W.Main then return end
            local kbTop = UIS.OnScreenKeyboardPosition.Y
            local bottom = inputFrame.AbsolutePosition.Y + inputFrame.AbsoluteSize.Y
            local need = bottom + 12 - kbTop
            if need > 0 then
                local d = need / uiScale()
                kbShift = kbShift + d
                Tween(W.Main, 0.2, { Position = W.Main.Position - UDim2.fromOffset(0, d) },
                    Enum.EasingStyle.Quart):Play()
            end
        end)
    end
    local function dropKeyboard()
        if kbShift ~= 0 and W.Main then
            local d = kbShift
            kbShift = 0
            Tween(W.Main, 0.2, { Position = W.Main.Position + UDim2.fromOffset(0, d) },
                Enum.EasingStyle.Quart):Play()
        end
    end
    box.Focused:Connect(liftForKeyboard)

    box.FocusLost:Connect(function(enter)
        Tween(inputStroke, 0.15, { Color = T().Border, Transparency = 0.6 }):Play()
        dropKeyboard()
        if enter then
            local t = box.Text
            box.Text = ""
            submit(t)
            if not UIS.TouchEnabled then
                task.defer(function() if box.Parent then box:CaptureFocus() end end)
            end
        end
    end)

    BindTap(sendBtn, function()
        if busy() then
            cancelAll()
        else
            local t = box.Text
            box.Text = ""
            submit(t)
        end
    end)
    BindTap(regenBtn, regenerate)
    BindTap(clearBtn, function() AI:Clear() end)

    -- ---------- reflow / theme ----------
    local fitToken = 0
    list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        fitToken = fitToken + 1
        local mine = fitToken
        task.delay(0.15, function()
            if mine ~= fitToken or not list.Parent then return end
            for _, e in ipairs(msgs) do if e.fit then pcall(e.fit) end end
        end)
    end)

    W:_registerTheme(function(t)
        status.TextColor3 = t.TextMuted
        cdBack.BackgroundColor3 = t.Surface
        cdFill.BackgroundColor3 = t.Accent
        list.ScrollBarImageColor3 = t.TextMuted
        eTitle.TextColor3 = t.TextPrimary
        eHint.TextColor3 = t.TextMuted
        if eApi and eApi.SetColor then eApi:SetColor(t.Accent) end
        inputFrame.BackgroundColor3 = t.Background
        inputStroke.Color = t.Border
        box.TextColor3 = t.TextPrimary
        box.PlaceholderColor3 = t.TextMuted
        sendBtn.BackgroundColor3 = t.Accent
        for _, b in ipairs({ regenBtn, clearBtn }) do b.BackgroundColor3 = t.Surface end
        for _, api in ipairs({ regenApi, clearApi }) do
            if api and api.SetColor then api:SetColor(t.TextSecondary) end
        end
        for _, c in ipairs(chipObjs) do
            c.chip.BackgroundColor3 = t.Surface
            c.chip.TextColor3 = t.TextSecondary
            c.stroke.Color = t.Border
        end
        for _, e in ipairs(msgs) do if e.recolor then pcall(e.recolor, t) end end
    end)

    -- Settings > Clear (and /clear) wipes every open chat.
    table.insert(AI._clearHooks, function()
        if root.Parent then clearChat() end
    end)

    -- Restore persisted conversation.
    for _, m in ipairs(hist()) do
        addMessage(m.role == "user" and "user" or "ai", m.content, true)
    end

    refreshChrome()
    refreshStatus()
    task.spawn(function()
        while root.Parent do
            if page.Visible then pcall(refreshStatus) end
            task.wait(0.5)
        end
    end)

    tab.AI = {
        Submit = submit,
        Clear  = function() AI:Clear() end,
        Say    = function(text) addMessage("ai", tostring(text), false, true) end,
    }
    return tab
end

-- ============================================================
-- Settings section
-- ============================================================
function LucidUI.Window:_buildAISettings()
    local SK = LucidUI._SK
    if not SK then return end

    self:_addSettingSection("AI Assistant")

    SK.Segmented(self, {
        Label = "Provider", Width = 150,
        Options = { { Key = "pollinations", Text = "Free" }, { Key = "custom", Text = "Custom" } },
        Get = function() return cfg().provider end,
        Set = function(k) cfg().provider = k; persist() end,
    })
    SK.Segmented(self, {
        Label = "Reply style", Width = 170,
        Options = { { Key = "brief", Text = "Brief" }, { Key = "detailed", Text = "Detailed" } },
        Get = function() return cfg().style end,
        Set = function(k) cfg().style = k; persist() end,
    })
    SK.Text(self, {
        Label = "Custom endpoint", Placeholder = "https://.../v1/chat/completions", Width = 230,
        Get = function() return cfg().url or "" end,
        Set = function(t) cfg().url = trim(t); persist() end,
    })
    SK.Text(self, {
        Label = "Custom model", Placeholder = "gpt-4o-mini", Width = 160,
        Get = function() return cfg().model or "" end,
        Set = function(t) cfg().model = trim(t); persist() end,
    })
    SK.Text(self, {
        Label = "Custom API key", Secret = true, Width = 190,
        Mask = function() return AI:KeyMask() end,
        Set = function(t) AI:SetKey(t) end,
    })
    SK.Toggle(self, {
        Label = "Remember API key on this device",
        Get = function() return cfg().remember == true end,
        Set = function(v) AI:SetRemember(v) end,
    })
    SK.Toggle(self, {
        Label = "Keep chat history",
        Get = function() return cfg().keepHistory ~= false end,
        Set = function(v)
            cfg().keepHistory = v and true or false
            if not v then cfg().history = nil end
            persist()
        end,
    })
    SK.Action(self, {
        Label = "Chat history", Button = "Clear", Danger = true, Confirm = true,
        Callback = function()
            AI:Clear()
            notify("AI Assistant", "Chat cleared.", "success")
        end,
    })
    SK.Note(self, "Free mode allows about one reply per 45 seconds; messages queue automatically. "
        .. "For instant replies pick Custom and enter any OpenAI-compatible endpoint, model and key. "
        .. "The key stays in memory unless you turn on Remember.")
end

local _origBuildSettings = LucidUI.Window.BuildSettingsPanel
function LucidUI.Window:BuildSettingsPanel(...)
    _origBuildSettings(self, ...)
    if self._settingsBuilt and not self._aiSettingsBuilt then
        self._aiSettingsBuilt = true
        local ok, err = pcall(function() self:_buildAISettings() end)
        if not ok then warn("[LucidUI] AI settings failed: " .. tostring(err)) end
    end
end

-- ============================================================
-- CreateWindow({ AI = true | { ...tab config... } })
-- ============================================================
local _origCreateWindow = LucidUI.CreateWindow
function LucidUI:CreateWindow(config)
    local W = _origCreateWindow(self, config)
    if W and type(config) == "table" and config.AI then
        task.defer(function()
            local ok, err = pcall(function()
                W:CreateAITab(type(config.AI) == "table" and config.AI or nil)
            end)
            if not ok then warn("[LucidUI] AI tab failed: " .. tostring(err)) end
        end)
    end
    return W
end

LucidUI:OnCleanup(function()
    AI._clearHooks = {}
    print("[LucidUI] AI cleaned up")
end)

end
