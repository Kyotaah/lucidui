--[[
    LucidUI Test Hub
    ----------------
    One script that builds EVERY element, setting, density, dock zone,
    notification variant and icon, plus an automatic self-test that
    reports PASS / FAIL per feature (including the dropdown-open check).

    Run it:
        loadstring(game:HttpGet(
            "https://raw.githubusercontent.com/Kyotaah/lucidui/main/examples/test_hub.lua"
        ))()

    Test a local build instead of GitHub:
        getgenv().LUCIDUI_SOURCE = readfile("lucidui.lua")   -- or any string
        loadstring(readfile("test_hub.lua"))()

    Tabs
        Overview  device info + "Run self-test" (results shown live)
        Inputs    every interactive element
        Display   every read-only element, dialogs, tables
        Void      card grids / multi toggle / void progress
        Devices   dock zones, density, UI scale, themes, toasts, pill
        Icons     every icon the library can draw
        AI        the built-in assistant (free, queued)
]]

local SOURCE_URL = "https://raw.githubusercontent.com/Kyotaah/lucidui/main/dist/lucidui.lua"

local env = (getgenv and getgenv()) or _G
local LucidUI = loadstring(env.LUCIDUI_SOURCE or game:HttpGet(SOURCE_URL))()

-- ------------------------------------------------------------
-- Tiny result recorder
-- ------------------------------------------------------------
local build = {}   -- build-time results {name, ok, note}
local function try(name, fn)
    local ok, err = pcall(fn)
    build[#build + 1] = { name = name, ok = ok, note = ok and "" or tostring(err):sub(1, 90) }
    if not ok then warn("[TestHub] " .. name .. " failed: " .. tostring(err)) end
    return ok
end

local function toast(title, msg, variant)
    LucidUI:Notify({ Title = title, Message = msg, Variant = variant or "info", Duration = 2.5 })
end

-- ------------------------------------------------------------
-- Window
-- ------------------------------------------------------------
local Window = LucidUI:CreateWindow({
    Name = "Test Hub",
    Theme = "Default",
    IntroEnabled = false,
    Width = 620,
    Height = 460,
})
Window:BuildSettingsPanel()

local refs = {}   -- element objects used by the self-test

-- ============================================================
-- Overview
-- ============================================================
local Overview = Window:CreateTab({ Name = "Overview", Icon = "home" })
local oSec = Overview:CreateSection({ Name = "This device" })

local Dev = LucidUI.Device
refs.banner = oSec:CreateBanner({
    Variant = "info",
    Title = "LucidUI " .. tostring(LucidUI._version),
    Text = string.format("%s, %dx%d, %s", Dev.Kind, math.floor(Dev.Viewport.X),
        math.floor(Dev.Viewport.Y), Dev.IsPortrait and "portrait" or "landscape"),
})
oSec:CreateStatCard({ Label = "Device", Value = Dev.Kind, Icon = "person" })
oSec:CreateStatCard({ Label = "UI scale", Value = string.format("%.2f", Window.UIScale.Scale), Icon = "zap" })

local tSec = Overview:CreateSection({ Name = "Self-test" })
local runSelfTests
local running = false
tSec:CreateButton({
    Name = "Run self-test",
    Callback = function()
        if running or not runSelfTests then return end
        running = true
        task.spawn(function()
            local ok, err = pcall(runSelfTests)
            if not ok then
                refs.report:Set("Self-test crashed: " .. tostring(err))
                warn("[TestHub] " .. tostring(err))
            end
            running = false
        end)
    end,
})
refs.progress = tSec:CreateProgressBar({ Name = "Progress", CurrentValue = 0, ShowPercent = true })
refs.report = tSec:CreateTextDisplay({ Title = "Results", Content = "Tap Run to start." })

-- ============================================================
-- Inputs
-- ============================================================
local Inputs = Window:CreateTab({ Name = "Inputs", Icon = "sliders" })

try("Buttons", function()
    local s = Inputs:CreateSection({ Name = "Buttons" })
    refs.button = s:CreateButton({
        Name = "Button", Tooltip = "Fires a toast",
        Callback = function() toast("Button", "Tapped", "success") end,
    })
    s:CreateButtonPair({
        Left  = { Name = "Left",  Callback = function() toast("Pair", "Left") end },
        Right = { Name = "Right", Callback = function() toast("Pair", "Right") end },
    })
end)

try("Toggles", function()
    local s = Inputs:CreateSection({ Name = "Toggles" })
    refs.toggle = s:CreateToggle({
        Name = "Toggle", CurrentValue = false, Flag = "th_toggle",
        Callback = function(v) print("[TestHub] toggle", v) end,
    })
    refs.checkbox = s:CreateCheckbox({
        Name = "Checkbox", CurrentValue = true, Flag = "th_checkbox",
        Callback = function(v) print("[TestHub] checkbox", v) end,
    })
    refs.radio = s:CreateRadio({
        Name = "Radio", Options = { "A", "B", "C" }, Default = "A", Flag = "th_radio",
        Callback = function(v) print("[TestHub] radio", v) end,
    })
end)

try("Slider", function()
    local s = Inputs:CreateSection({ Name = "Slider" })
    refs.slider = s:CreateSlider({
        Name = "Slider", Range = { 0, 100 }, Increment = 5, CurrentValue = 50, Flag = "th_slider",
        Callback = function(v) print("[TestHub] slider", v) end,
    })
end)

try("Dropdowns", function()
    local s = Inputs:CreateSection({ Name = "Dropdowns (the ones that must open)" })
    refs.dropdown = s:CreateDropdown({
        Name = "Dropdown", Options = { "One", "Two", "Three", "Four" }, CurrentOption = "One",
        Flag = "th_dropdown", Callback = function(v) print("[TestHub] dropdown", v) end,
    })
    local long = {}
    for i = 1, 14 do long[i] = "Option " .. i end
    refs.longDropdown = s:CreateDropdown({
        Name = "Long dropdown (search)", Options = long, CurrentOption = "Option 1",
        Callback = function(v) print("[TestHub] long dropdown", v) end,
    })
    refs.multi = s:CreateMultiDropdown({
        Name = "Multi dropdown", Options = { "Red", "Green", "Blue", "Gold" }, Default = { "Red" },
        Callback = function(v) print("[TestHub] multi", v) end,
    })
end)

try("Pickers and text", function()
    local s = Inputs:CreateSection({ Name = "Pickers and text" })
    refs.color = s:CreateColorPicker({
        Name = "Colour", Default = Color3.fromRGB(88, 130, 255), Flag = "th_color",
        Callback = function(c) print("[TestHub] colour", c) end,
    })
    refs.keybind = s:CreateKeybind({
        Name = "Keybind", CurrentKeybind = Enum.KeyCode.F, Flag = "th_keybind",
        Callback = function() toast("Keybind", "F pressed") end,
    })
    refs.input = s:CreateInput({
        Name = "Input", Placeholder = "Type here", CurrentValue = "", Flag = "th_input",
        Callback = function(t) print("[TestHub] input", t) end,
    })
    refs.search = s:CreateSearch({
        Placeholder = "Search", Debounce = 0.2,
        Callback = function(t) print("[TestHub] search", t) end,
    })
end)

-- ============================================================
-- Display
-- ============================================================
local Display = Window:CreateTab({ Name = "Display", Icon = "eye" })

try("Text", function()
    local s = Display:CreateSection({ Name = "Text" })
    refs.label = s:CreateLabel({ Text = "Label with an icon", Icon = "star" })
    s:CreateParagraph({
        Text = "Paragraph: wraps across lines on a phone without breaking the layout, "
            .. "and keeps a comfortable line length.",
    })
    s:CreateDivider({ Label = "Divider" })
    s:CreateBadge({ Text = "Badge", Dot = true })
    s:CreateSpacer({ Height = 6 })
end)

try("Status", function()
    local s = Display:CreateSection({ Name = "Status" })
    s:CreateStatCard({ Label = "Cards", Value = "42", Icon = "coins" })
    refs.status = s:CreateStatusIndicator({
        Text = "Service", Default = true, OnText = "Online", OffText = "Offline",
    })
    s:CreateBanner({ Variant = "success", Title = "Success", Text = "A success banner." })
    s:CreateBanner({ Variant = "warn",    Title = "Warning", Text = "A warning banner." })
    s:CreateBanner({ Variant = "error",   Title = "Error",   Text = "An error banner." })
    refs.spinner = s:CreateLoadingSpinner({ Text = "Loading..." })
end)

try("Table and dialog", function()
    local s = Display:CreateSection({ Name = "Table and dialog" })
    refs.table = s:CreateTable({
        Columns = { { Name = "Name" }, { Name = "Level" }, { Name = "Rank" } },
        Rows = { { "Ada", 12, "Gold" }, { "Bo", 7, "Silver" }, { "Cy", 19, "Gold" }, { "Di", 3, "Bronze" } },
        MaxHeight = 160,
        OnRowClick = function(i, row) print("[TestHub] row", i, row and row[1]) end,
    })
    refs.dialog = s:CreateConfirmDialog({
        Name = "Confirm dialog", Title = "Are you sure?", Message = "This is only a test.",
        ConfirmText = "Yes", CancelText = "No",
        OnConfirm = function() toast("Dialog", "Confirmed", "success") end,
        OnCancel  = function() toast("Dialog", "Cancelled") end,
    })
end)

-- ============================================================
-- Void components
-- ============================================================
local Void = Window:CreateTab({ Name = "Void", Icon = "diamond" })
try("Void components", function()
    local s = Void:CreateSection({ Name = "Void components" })
    refs.voidProgress = s:CreateVoidProgressBar({ Name = "Void progress", Min = 0, Max = 100, Value = 60, ShowPercent = true })
    s:CreateMultiToggle({
        Label = "Multi toggle", Options = { "Alpha", "Beta", "Gamma" },
        Callback = function(v) print("[TestHub] multitoggle", v) end,
    })
    s:CreateCardGrid({
        Columns = 3, CardHeight = 70,
        Items = { { Name = "Sword" }, { Name = "Shield" }, { Name = "Bow" }, { Name = "Staff" }, { Name = "Axe" }, { Name = "Orb" } },
        Callback = function(sel) print("[TestHub] cards", sel) end,
    })
    s:CreateFilteredCardGrid({
        Columns = 3, CardHeight = 70,
        Groups = {
            { Label = "Weapons", Items = { { Name = "Sword" }, { Name = "Bow" }, { Name = "Axe" } } },
            { Label = "Gear",    Items = { { Name = "Shield" }, { Name = "Helm" }, { Name = "Boots" } } },
        },
        Callback = function(sel) print("[TestHub] filtered cards", sel) end,
    })
end)

-- ============================================================
-- Devices
-- ============================================================
local Devices = Window:CreateTab({ Name = "Devices", Icon = "target" })

try("Docking", function()
    local s = Devices:CreateSection({ Name = "Docking" })
    for _, pair in ipairs({ { "Left", "left" }, { "Right", "right" }, { "Top", "top" }, { "Bottom", "bottom" } }) do
        s:CreateButton({ Name = "Dock " .. pair[1], Callback = function() Window:DockTo(pair[2]) end })
    end
    s:CreateButton({ Name = "Undock", Callback = function() Window:Undock() end })
    s:CreateButton({ Name = "Minimize to pill", Callback = function() Window:MinimizeToPill() end })
end)

try("Density and scale", function()
    local s = Devices:CreateSection({ Name = "Density and scale" })
    s:CreateRadio({
        Name = "Density", Options = { "compact", "comfortable", "spacious" }, Default = LucidUI._density,
        Callback = function(v) LucidUI:SetDensity(v, true) end,
    })
    s:CreateRadio({
        Name = "UI scale", Options = { "auto", "0.8", "1.0", "1.2", "1.4" }, Default = "auto",
        Callback = function(v) LucidUI:SetUIScale(v ~= "auto" and tonumber(v) or nil) end,
    })
    s:CreateRadio({
        Name = "Edge limit", Options = { "strict", "normal", "free" }, Default = LucidUI._edgeMode or "normal",
        Callback = function(v) LucidUI:SetEdgeMode(v) end,
    })
    s:CreateToggle({
        Name = "Reduce motion", CurrentValue = LucidUI._reduceMotion == true,
        Callback = function(v) LucidUI:SetReduceMotion(v) end,
    })
    s:CreateToggle({
        Name = "Side tabs", CurrentValue = false,
        Callback = function(v) Window:SetSideTabs(v, 130) end,
    })
end)

try("Themes", function()
    local s = Devices:CreateSection({ Name = "Themes" })
    s:CreateDropdown({
        Name = "Theme", Options = LucidUI.GetThemeNames(), CurrentOption = "Default",
        Callback = function(v) Window:SetTheme(v) end,
    })
end)

try("Toasts and extras", function()
    local s = Devices:CreateSection({ Name = "Toasts and extras" })
    for _, v in ipairs({ "info", "success", "warn", "error" }) do
        s:CreateButton({ Name = "Toast: " .. v, Callback = function() toast("Toast", "A " .. v .. " toast.", v) end })
    end
    s:CreateButton({ Name = "Watermark on", Callback = function() Window:SetWatermark({ Text = "Test Hub" }) end })
    s:CreateButton({ Name = "Open settings", Callback = function() Window:ToggleSettings(true) end })
    s:CreateButton({
        Name = "Copy debug info",
        Callback = function()
            local text = LucidUI:GetDebugInfo()
            if setclipboard then setclipboard(text) toast("Debug", "Copied", "success") else print(text) end
        end,
    })
end)

-- ============================================================
-- Icons
-- ============================================================
local Icons = Window:CreateTab({ Name = "Icons", Icon = "star" })
try("Icons", function()
    local s = Icons:CreateSection({ Name = "Every icon" })
    local names = {}
    for name in pairs(LucidUI.IconBuilders) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        s:CreateLabel({ Text = name, Icon = name })
    end
end)

-- ============================================================
-- AI
-- ============================================================
try("AI tab", function()
    Window:CreateAITab({ Name = "AI", Icon = "sparkles" })
end)

-- ============================================================
-- Self-test
-- ============================================================
runSelfTests = function()
    local lines, pass, fail, skipped = {}, 0, 0, 0
    local checks = {}
    local function add(name, fn) checks[#checks + 1] = { name = name, fn = fn } end
    local function expect(cond, msg) if not cond then error(msg or "assertion failed", 0) end end

    -- Build-time results first
    for _, r in ipairs(build) do
        add("Build: " .. r.name, function() expect(r.ok, r.note) end)
    end

    local function roundtrip(name, obj, value)
        add(name .. " Set/Get", function()
            expect(obj, "element missing")
            obj:Set(value)
            local got = obj:Get()
            if typeof(value) == "Color3" then
                expect(math.abs(got.R - value.R) < 0.02 and math.abs(got.G - value.G) < 0.02, "got " .. tostring(got))
            else
                expect(got == value, "got " .. tostring(got))
            end
        end)
    end
    roundtrip("Toggle",   refs.toggle,   true)
    roundtrip("Checkbox", refs.checkbox, false)
    roundtrip("Slider",   refs.slider,   30)
    roundtrip("Input",    refs.input,    "hello")
    roundtrip("Radio",    refs.radio,    "B")
    roundtrip("Dropdown", refs.dropdown, "Three")
    roundtrip("Colour",   refs.color,    Color3.fromRGB(10, 200, 90))

    add("Progress bar", function() refs.progress:Set(0.5) end)
    add("Status indicator", function() refs.status:Set(false) refs.status:Set(true) end)

    -- The reported bug: dropdowns not opening.
    local function dropdownOpens(obj)
        if type(firesignal) ~= "function" then return "skip" end
        local row = obj and obj.Instance
        expect(row, "no Instance")
        local btn = row:FindFirstChildWhichIsA("TextButton")
        expect(btn, "no header button")
        local h0 = row.Size.Y.Offset
        firesignal(btn.Activated)
        task.wait(0.5)
        local h1 = row.Size.Y.Offset
        firesignal(btn.Activated)
        task.wait(0.5)
        local h2 = row.Size.Y.Offset
        expect(h1 > h0 + 4, ("did not expand (%.0f -> %.0f)"):format(h0, h1))
        expect(math.abs(h2 - h0) < 4, ("did not collapse (%.0f -> %.0f)"):format(h0, h2))
    end
    add("Dropdown opens", function() return dropdownOpens(refs.dropdown) end)
    add("Long dropdown opens", function() return dropdownOpens(refs.longDropdown) end)
    add("Multi dropdown opens", function() return dropdownOpens(refs.multi) end)

    add("Table header vs rows", function()
        local w = refs.table and refs.table.Instance
        expect(w, "no table")
        local body
        for _, d in ipairs(w:GetDescendants()) do
            if d:IsA("ScrollingFrame") then body = d break end
        end
        expect(body, "no table body")
        local header = body.Parent:FindFirstChildWhichIsA("Frame")
        expect(header, "no table header")
        if header.AbsoluteSize.Y == 0 then return "skip" end
        expect(header.AbsolutePosition.Y + header.AbsoluteSize.Y <= body.AbsolutePosition.Y + 1,
            "first row overlaps the header")
    end)
    add("Dialog layout", function()
        expect(refs.dialog and refs.dialog.Show, "no dialog")
        refs.dialog.Show()
        task.wait(0.5)
        local modal = Window.Gui and Window.Gui:FindFirstChild("ConfirmModal")
        expect(modal, "dialog did not open")
        local card = modal:FindFirstChildWhichIsA("CanvasGroup")
        local kids = {}
        for _, c in ipairs(card and card:GetChildren() or {}) do
            if c:IsA("GuiObject") then kids[#kids + 1] = c end
        end
        table.sort(kids, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
        local bad
        for i = 2, #kids do
            local a, b = kids[i - 1], kids[i]
            if a.AbsolutePosition.Y + a.AbsoluteSize.Y > b.AbsolutePosition.Y + 1 then
                bad = ("row %d overlaps row %d"):format(i - 1, i)
                break
            end
        end
        pcall(function() modal:Destroy() end)
        expect(#kids >= 3, "dialog rows missing")
        expect(not bad, bad)
    end)

    add("Window inside screen", function()
        local m = Window.Main
        local vp = workspace.CurrentCamera.ViewportSize
        local p, sz = m.AbsolutePosition, m.AbsoluteSize
        expect(p.X >= -2 and p.Y >= -2 and p.X + sz.X <= vp.X + 2 and p.Y + sz.Y <= vp.Y + 2,
            ("pos %.0f,%.0f size %.0f,%.0f vs %.0f,%.0f"):format(p.X, p.Y, sz.X, sz.Y, vp.X, vp.Y))
    end)
    add("Device profile", function()
        expect(LucidUI.Device and LucidUI.Device.Kind, "LucidUI.Device missing")
        expect(Window.UIScale.Scale >= 0.5 and Window.UIScale.Scale <= 2, "scale out of range")
    end)
    add("Density cycle", function()
        local start = LucidUI._density
        for _, d in ipairs({ "compact", "spacious", "comfortable" }) do
            expect(LucidUI:SetDensity(d, true), "SetDensity(" .. d .. ") failed")
        end
        LucidUI:SetDensity(start, true)
    end)
    add("Theme cycle", function()
        local names = LucidUI.GetThemeNames()
        for i = 1, math.min(4, #names) do Window:SetTheme(names[i]) end
        Window:SetTheme("Default")
    end)
    add("Icons build", function()
        local holder = Instance.new("Frame")
        local bad = {}
        for name in pairs(LucidUI.IconBuilders) do
            local ok = pcall(LucidUI.BuildIcon, name, holder, 16, Color3.new(1, 1, 1))
            if not ok then bad[#bad + 1] = name end
        end
        holder:Destroy()
        expect(#bad == 0, "failed: " .. table.concat(bad, ", "))
    end)
    add("Toasts", function()
        for _, v in ipairs({ "info", "success", "warn", "error" }) do
            LucidUI:Notify({ Title = "Self-test", Message = v, Variant = v, Duration = 1.2 })
        end
    end)
    add("Dock and undock", function()
        Window:DockTo("left", true)
        task.wait(0.4)
        expect(Window:GetDockZone() == "left", "zone is " .. tostring(Window:GetDockZone()))
        Window:Undock(true)
        task.wait(0.4)
    end)
    add("Gesture tracker", function()
        expect(LucidUI.Gesture and type(LucidUI.Gesture.IsDrag) == "function", "LucidUI.Gesture missing")
        expect(LucidUI.Gesture.IsDrag() == false, "reports a drag while idle")
    end)
    add("Edge modes", function()
        local start = LucidUI._edgeMode or "normal"
        for _, m in ipairs({ "strict", "free", "normal" }) do
            expect(LucidUI:SetEdgeMode(m), "SetEdgeMode(" .. m .. ") failed")
        end
        LucidUI:SetEdgeMode(start)
    end)
    add("Reduce motion flag", function()
        LucidUI:SetReduceMotion(true)
        LucidUI:SetReduceMotion(false)
    end)
    add("AI offline commands", function()
        local AI = LucidUI.AI
        expect(AI, "LucidUI.AI missing")
        local out = AI.Commands.device.fn("", { Window = Window })
        expect(type(out) == "string" and #out > 5, "/device returned nothing")
        expect(type(AI.Commands.help.fn("", { Window = Window })) == "string", "/help failed")
    end)

    -- Run
    for i, c in ipairs(checks) do
        local ok, res = pcall(c.fn)
        local line
        if ok and res == "skip" then
            skipped = skipped + 1
            line = "SKIP  " .. c.name .. " (needs firesignal)"
        elseif ok then
            pass = pass + 1
            line = "PASS  " .. c.name
        else
            fail = fail + 1
            line = "FAIL  " .. c.name .. ": " .. tostring(res):sub(1, 80)
        end
        lines[#lines + 1] = line
        refs.progress:Set(i / #checks)
        refs.report:Set(table.concat(lines, "\n"))
    end

    local summary = ("%d passed, %d failed, %d skipped"):format(pass, fail, skipped)
    refs.report:Set(summary .. "\n" .. table.concat(lines, "\n"))
    toast("Self-test", summary, fail == 0 and "success" or "error")
    print("[TestHub] " .. summary)
    for _, l in ipairs(lines) do print("[TestHub] " .. l) end
end

toast("Test Hub", "Ready. Open Overview > Run self-test.", "info")
