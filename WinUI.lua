--[[
    WinUI.lua - XAML + WinUI 2 (microsoft-ui-XAML) runtime for Roblox / Luau
    --------------------------------------------------------------------------
    A self-contained mini XAML + WinUI runtime that renders Fluent Design UI
    with Roblox GUI instances.  Theme tokens (colors, brushes, padding, radii)
    are taken from microsoft/microsoft-ui-XAML (Dark = Default dictionary and
    Light dictionary) so controls match real WinUI 2 / Windows 11 visuals.

    Quick start:
        local WinUI = loadstring(readfile("WinUI.lua"))()
        local app = WinUI.App({
            Width = 900, Height = 600, Theme = "Dark",
            Handlers = { OnSave = function(sender) print("save") end },
            Xaml = [=[
                <Grid Background="{ThemeResource SolidBackgroundFillColorBaseBrush}" Padding="24" RowSpacing="12">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                    </Grid.RowDefinitions>
                    <TextBlock Text="Hello WinUI" FontSize="28" FontWeight="SemiBold"/>
                    <StackPanel Grid.Row="1" Spacing="8">
                        <TextBox x:Name="NameBox" Header="Name" PlaceholderText="Type here"/>
                        <ToggleSwitch x:Name="Switch" Header="Enable feature" IsOn="True"/>
                        <Button Content="Save" Style="{StaticResource AccentButtonStyle}" Click="OnSave"/>
                    </StackPanel>
                </Grid>
            ]=],
        })
        app:Find("NameBox").Text = "Zack"
        app:Find("Switch").IsOn = false

    Notes:
      * Inline content (tags + scripts inside this file) is ASCII-only.  UI
        strings may contain any Unicode; Roblox's fallback font renders CJK.
      * Theme tokens are resolved live, so app:SetTheme("Light") switches every
        {ThemeResource ...} brush at runtime without reloading XAML.
      * Animations use TweenService: built-in ContentDialog / ComboBox entrance
        transitions plus Storyboard resources played with app:BeginStoryboard.
        Pass Animations = false to App() for instant state changes.
      * See the bottom of this file (or the companion note) for the supported
        XAML subset and control list.
]]

local WinUI = { Version = "1.0.0", Codename = "WinUI 2" }

local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")

--==========================================================================
-- U : small pure helpers (colors, units, text metrics, fonts)
--==========================================================================
local U = {}

local INF = math.huge
U.INF = INF

function U.clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

function U.round(x)
    if x ~= x then return 0 end
    if x >= 0 then return math.floor(x + 0.5) end
    return math.ceil(x - 0.5)
end

function U.isFinite(x)
    return type(x) == "number" and x == x and x ~= INF and x ~= -INF
end

function U.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function U.lerp(a, b, t)
    return a + (b - a) * t
end

-- ---- colors --------------------------------------------------------------

function U.parseHex(hex)
    if type(hex) ~= "string" then return nil end
    local h = hex:gsub("^#", "")
    if not h:match("^[%x]+$") then return nil end
    local a, r, g, b
    if #h == 3 then
        r = tonumber(h:sub(1, 1), 16) * 17
        g = tonumber(h:sub(2, 2), 16) * 17
        b = tonumber(h:sub(3, 3), 16) * 17
        a = 255
    elseif #h == 4 then
        a = tonumber(h:sub(1, 1), 16) * 17
        r = tonumber(h:sub(2, 2), 16) * 17
        g = tonumber(h:sub(3, 3), 16) * 17
        b = tonumber(h:sub(4, 4), 16) * 17
    elseif #h == 6 then
        a = 255
        r = tonumber(h:sub(1, 2), 16)
        g = tonumber(h:sub(3, 4), 16)
        b = tonumber(h:sub(5, 6), 16)
    elseif #h == 8 then
        a = tonumber(h:sub(1, 2), 16)
        r = tonumber(h:sub(3, 4), 16)
        g = tonumber(h:sub(5, 6), 16)
        b = tonumber(h:sub(7, 8), 16)
    else
        return nil
    end
    return Color3.fromRGB(r, g, b), a / 255
end

U.NAMED_COLORS = {
    transparent = "#00000000", black = "#FF000000", white = "#FFFFFFFF",
    red = "#FFFF0000", green = "#FF008000", blue = "#FF0000FF",
    yellow = "#FFFFFF00", orange = "#FFFFA500", purple = "#FF800080",
    gray = "#FF808080", grey = "#FF808080", darkgray = "#FFA9A9A9",
    lightgray = "#FFD3D3D3", silver = "#FFC0C0C0", cyan = "#FF00FFFF",
    magenta = "#FFFF00FF", lime = "#FF00FF00", navy = "#FF000080",
    teal = "#FF008080", maroon = "#FF800000", olive = "#FF808000",
    pink = "#FFFFC0CB", gold = "#FFFFD700", brown = "#FFA52A2A",
    indigo = "#FF4B0082", violet = "#FFEE82EE", coral = "#FFFF7F50",
    crimson = "#FFDC143C", skyblue = "#FF87CEEB", steelblue = "#FF4682B4",
    dodgerblue = "#FF1E90FF", royalblue = "#FF4169E1", seagreen = "#FF2E8B57",
    forestgreen = "#FF228B22", firebrick = "#FFB22222", tomato = "#FFFF6347",
    darkorange = "#FFFF8C00", slategray = "#FF708090", dimgray = "#FF696969",
    midnightblue = "#FF191970", whitesmoke = "#FFF5F5F5", gainsboro = "#FFDCDCDC",
}

function U.colorToHex(c)
    return string.format("%02X%02X%02X",
        math.floor(U.clamp(c.R, 0, 1) * 255 + 0.5),
        math.floor(U.clamp(c.G, 0, 1) * 255 + 0.5),
        math.floor(U.clamp(c.B, 0, 1) * 255 + 0.5))
end

-- Convert Color3 -> h, s, l (all 0..1)
function U.rgbToHsl(c)
    local r, g, b = c.R, c.G, c.B
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    local l = (mx + mn) / 2
    if mx == mn then return 0, 0, l end
    local d = mx - mn
    local s = (l > 0.5) and (d / (2 - mx - mn)) or (d / (mx + mn))
    local h
    if mx == r then
        h = (g - b) / d + (g < b and 6 or 0)
    elseif mx == g then
        h = (b - r) / d + 2
    else
        h = (r - g) / d + 4
    end
    return h / 6, s, l
end

function U.hslToRgb(h, s, l)
    h = h % 1
    local function hue2rgb(p, q, t)
        if t < 0 then t = t + 1 end
        if t > 1 then t = t - 1 end
        if t < 1 / 6 then return p + (q - p) * 6 * t end
        if t < 1 / 2 then return q end
        if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
        return p
    end
    if s == 0 then return Color3.new(l, l, l) end
    local q = (l < 0.5) and (l * (1 + s)) or (l + s - l * s)
    local p = 2 * l - q
    return Color3.new(hue2rgb(p, q, h + 1 / 3), hue2rgb(p, q, h), hue2rgb(p, q, h - 1 / 3))
end

-- ---- numeric / XAML value parsing ---------------------------------------

function U.toNumber(v, default)
    if type(v) == "number" then return v end
    if type(v) == "string" then
        local n = tonumber(v:match("^%s*([%-%+]?[%d%.]+)"))
        if n then return n end
    end
    return default
end

function U.toBool(v, default)
    if type(v) == "boolean" then return v end
    if type(v) == "number" then return v ~= 0 end
    if type(v) == "string" then
        local s = v:lower()
        if s == "true" or s == "1" or s == "yes" then return true end
        if s == "false" or s == "0" or s == "no" then return false end
    end
    if v == nil then return default end
    return default
end

-- Thickness: "uniform" | "horizontal,vertical" | "left,top,right,bottom" | number
function U.parseThickness(v, default)
    local d = default or 0
    if v == nil then return { l = d, t = d, r = d, b = d } end
    if type(v) == "number" then return { l = v, t = v, r = v, b = v } end
    if type(v) == "table" and v.l then return v end
    local s = tostring(v)
    local parts = {}
    for tok in s:gmatch("[^,%s]+") do
        parts[#parts + 1] = U.toNumber(tok, 0)
    end
    local n = #parts
    if n == 1 then
        return { l = parts[1], t = parts[1], r = parts[1], b = parts[1] }
    elseif n == 2 then
        return { l = parts[1], t = parts[2], r = parts[1], b = parts[2] }
    elseif n >= 4 then
        return { l = parts[1], t = parts[2], r = parts[3], b = parts[4] }
    end
    return { l = d, t = d, r = d, b = d }
end

-- CornerRadius: uniform | "topLeft,topRight,bottomRight,bottomLeft"
function U.parseCorner(v, default)
    local d = default or 0
    if v == nil then return { tl = d, tr = d, br = d, bl = d } end
    if type(v) == "number" then return { tl = v, tr = v, br = v, bl = v } end
    if type(v) == "table" and v.tl then return v end
    local parts = {}
    for tok in tostring(v):gmatch("[^,%s]+") do
        parts[#parts + 1] = U.toNumber(tok, 0)
    end
    local n = #parts
    if n == 1 then
        return { tl = parts[1], tr = parts[1], br = parts[1], bl = parts[1] }
    elseif n == 4 then
        return { tl = parts[1], tr = parts[2], br = parts[3], bl = parts[4] }
    end
    return { tl = d, tr = d, br = d, bl = d }
end

-- GridLength: "Auto" | "*" | "2*" | "120" | 120
function U.parseGridLength(v, default)
    if type(v) == "table" and v.kind then return v end
    if type(v) == "number" then return { kind = "px", value = v } end
    if v == nil then return { kind = "star", value = 1 } end
    local s = U.trim(v):lower()
    if s == "auto" then return { kind = "auto" } end
    local star = s:match("^([%d%.]*)%*$")
    if star then
        local w = tonumber(star)
        if not w or w <= 0 then w = 1 end
        return { kind = "star", value = w }
    end
    local n = U.toNumber(s, nil)
    if n then return { kind = "px", value = n } end
    return default or { kind = "star", value = 1 }
end

function U.parseList(s, sep)
    local out = {}
    if s == nil then return out end
    for tok in tostring(s):gmatch("[^" .. (sep or ",") .. "]+") do
        local t = U.trim(tok)
        if t ~= "" then out[#out + 1] = t end
    end
    return out
end

-- ---- text / fonts --------------------------------------------------------

U.FONT_FAMILY = "rbxasset://fonts/families/GothamSSm.json"
local FONT_CACHE = {}
local WEIGHT_KEYS = {
    thin = "Thin", extralight = "ExtraLight", light = "Light", normal = "Regular",
    regular = "Regular", medium = "Medium", semibold = "SemiBold", demibold = "SemiBold",
    bold = "Bold", extrabold = "ExtraBold", black = "Heavy", heavy = "Heavy",
}
local MEASURE_FONTS = {
    Thin = Enum.Font.Gotham, ExtraLight = Enum.Font.Gotham, Light = Enum.Font.Gotham,
    Regular = Enum.Font.Gotham, Medium = Enum.Font.GothamMedium,
    SemiBold = Enum.Font.GothamMedium, Bold = Enum.Font.GothamBold,
    ExtraBold = Enum.Font.GothamBold, Heavy = Enum.Font.GothamBold,
}

function U.weightKey(w)
    if w == nil then return "Regular" end
    if type(w) == "number" then
        if w >= 800 then return "Heavy" end
        if w >= 700 then return "Bold" end
        if w >= 550 then return "SemiBold" end
        if w >= 450 then return "Medium" end
        if w <= 300 then return "Light" end
        return "Regular"
    end
    local s = tostring(w):lower()
    return WEIGHT_KEYS[s] or "Regular"
end

function U.uiFont(weight, italic)
    local key = U.weightKey(weight) .. (italic and "I" or "N")
    local cached = FONT_CACHE[key]
    if cached then return cached end
    local weightEnum = Enum.FontWeight.Regular
    local okW, we = pcall(function()
        return ({
            Thin = Enum.FontWeight.Thin, ExtraLight = Enum.FontWeight.ExtraLight,
            Light = Enum.FontWeight.Light, Regular = Enum.FontWeight.Regular,
            Medium = Enum.FontWeight.Medium, SemiBold = Enum.FontWeight.SemiBold,
            Bold = Enum.FontWeight.Bold, ExtraBold = Enum.FontWeight.ExtraBold,
            Heavy = Enum.FontWeight.Heavy,
        })[U.weightKey(weight)]
    end)
    if okW and we then weightEnum = we end
    local ok, f = pcall(function()
        return Font.new(U.FONT_FAMILY, weightEnum, italic and Enum.FontStyle.Italic or Enum.FontStyle.Normal)
    end)
    if not ok or not f then
        f = Font.fromEnum(MEASURE_FONTS[U.weightKey(weight)] or Enum.Font.Gotham)
    end
    FONT_CACHE[key] = f
    return f
end

function U.measureFont(weight)
    return MEASURE_FONTS[U.weightKey(weight)] or Enum.Font.Gotham
end

function U.hasCJK(text)
    local s = tostring(text or "")
    if s == "" or not utf8.len(s) then return false end
    for _, code in utf8.codes(s) do
        if code >= 0x2E80 then return true end
    end
    return false
end

function U.hasLatin(text)
    return string.find(tostring(text or ""), "%a") ~= nil
end

-- Roblox's CJK fallback glyphs render smaller than Gotham at the same
-- TextSize; scale up CJK / mixed runs so they match Segoe UI proportions.
function U.effectiveFontSize(text, fontSize)
    if not U.hasCJK(text) then return fontSize end
    if U.hasLatin(text) then return math.max(1, U.round(fontSize * 1.2)) end
    return math.max(1, U.round(fontSize * 1.4))
end

function U.lineHeight(fontSize)
    return math.ceil(fontSize * 1.34)
end

local TEXT_CACHE = {}
local TEXT_CACHE_COUNT = 0

function U.measureTextRun(text, effSize, weightKey, maxWidth)
    local mw = maxWidth and math.max(1, math.floor(maxWidth + 0.5)) or 0
    local key = text .. "\1" .. tostring(effSize) .. "\1" .. tostring(weightKey) .. "\1" .. tostring(mw)
    local c = TEXT_CACHE[key]
    if c then return c end
    local enum = MEASURE_FONTS[weightKey] or Enum.Font.Gotham
    local bounds = Vector2.new(mw > 0 and mw or 100000, 100000)
    local ok, size = pcall(function()
        return TextService:GetTextSize(text, effSize, enum, bounds)
    end)
    if not ok or not size then
        size = Vector2.new(#text * effSize * 0.58, effSize)
    end
    if TEXT_CACHE_COUNT > 4000 then
        TEXT_CACHE = {}
        TEXT_CACHE_COUNT = 0
    end
    TEXT_CACHE_COUNT = TEXT_CACHE_COUNT + 1
    TEXT_CACHE[key] = size
    return size
end

-- Returns desired width, desired height (in DIPs) for a text block.
function U.measureText(text, fontSize, weight, wrap, maxWidth, lineHeightScale)
    text = tostring(text or "")
    local lh = math.ceil(U.lineHeight(fontSize) * (lineHeightScale or 1))
    if text == "" then return 0, 0 end
    local eff = U.effectiveFontSize(text, fontSize)
    local wk = U.weightKey(weight)
    local explicitLines = 1
    for _ in text:gmatch("\n") do explicitLines = explicitLines + 1 end
    local single = U.measureTextRun("Ag", eff, wk, nil)
    local singleH = math.max(1, single.Y)
    if wrap and U.isFinite(maxWidth) then
        local mw = math.max(1, maxWidth)
        local size = U.measureTextRun(text, eff, wk, mw)
        local lines = math.max(1, U.round(size.Y / singleH))
        return math.min(mw, math.ceil(size.X) + 1), lines * lh
    end
    local size = U.measureTextRun(text, eff, wk, nil)
    local w = math.ceil(size.X) + 1
    if explicitLines > 1 then
        local lines = math.max(explicitLines, U.round(size.Y / singleH))
        return w, lines * lh
    end
    return w, lh
end

--==========================================================================
-- Theme : WinUI theme tokens (from microsoft-ui-XAML) + accent shades
--==========================================================================
local Theme = {}

local TOKENS_D = {
    AccentButtonBackground = "@AccentFillColorDefaultBrush",
    AccentButtonBackgroundDisabled = "@AccentFillColorDisabledBrush",
    AccentButtonBackgroundPointerOver = "@AccentFillColorSecondaryBrush",
    AccentButtonBackgroundPressed = "@AccentFillColorTertiaryBrush",
    AccentButtonBorderBrush = "@AccentControlElevationBorderBrush",
    AccentButtonBorderBrushDisabled = "@ControlFillColorTransparentBrush",
    AccentButtonBorderBrushPointerOver = "@AccentControlElevationBorderBrush",
    AccentButtonBorderBrushPressed = "@ControlFillColorTransparentBrush",
    AccentButtonForeground = "@TextOnAccentFillColorPrimaryBrush",
    AccentButtonForegroundDisabled = "@TextOnAccentFillColorDisabled",
    AccentButtonForegroundPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    AccentButtonForegroundPressed = "@TextOnAccentFillColorSecondaryBrush",
    AccentControlElevationBorderBrush = "@ControlStrokeColorOnAccentDefaultBrush",
    AccentFillColorDefaultBrush = "@SystemAccentColorLight2",
    AccentFillColorDisabled = "#28FFFFFF",
    AccentFillColorDisabledBrush = "@AccentFillColorDisabled",
    AccentFillColorSecondaryBrush = "@SystemAccentColorLight2|0.9",
    AccentFillColorSelectedTextBackgroundBrush = "@SystemAccentColor",
    AccentFillColorTertiaryBrush = "@SystemAccentColorLight2|0.8",
    AccentTextFillColorDisabled = "#5DFFFFFF",
    AccentTextFillColorDisabledBrush = "@AccentTextFillColorDisabled",
    AccentTextFillColorPrimaryBrush = "@SystemAccentColorLight3",
    AccentTextFillColorSecondaryBrush = "@SystemAccentColorLight3",
    AccentTextFillColorTertiaryBrush = "@SystemAccentColorLight2",
    AcrylicBackgroundFillColorDefaultBackdrop = "#FF2C2C2C",
    AcrylicBackgroundFillColorDefaultBrush = "#FF2C2C2C",
    AcrylicInAppFillColorDefaultBrush = "#FF2C2C2C",
    ButtonBackground = "@ControlFillColorDefaultBrush",
    ButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    ButtonBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    ButtonBackgroundPressed = "@ControlFillColorTertiaryBrush",
    ButtonBorderBrush = "@ControlElevationBorderBrush",
    ButtonBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    ButtonBorderBrushPointerOver = "@ControlElevationBorderBrush",
    ButtonBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    ButtonBorderThemeThickness = "1",
    ButtonForeground = "@TextFillColorPrimaryBrush",
    ButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    ButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    CardBackgroundFillColorDefault = "#0DFFFFFF",
    CardBackgroundFillColorDefaultBrush = "@CardBackgroundFillColorDefault",
    CardBackgroundFillColorOnThinAcrylicDefault = "#A6000000",
    CardBackgroundFillColorOnThinAcrylicDefaultBrush = "@CardBackgroundFillColorOnThinAcrylicDefault",
    CardBackgroundFillColorOnThinAcrylicSecondary = "#86000000",
    CardBackgroundFillColorOnThinAcrylicSecondaryBrush = "@CardBackgroundFillColorOnThinAcrylicSecondary",
    CardBackgroundFillColorSecondary = "#08FFFFFF",
    CardBackgroundFillColorSecondaryBrush = "@CardBackgroundFillColorSecondary",
    CardBackgroundFillColorTertiary = "#12FFFFFF",
    CardBackgroundFillColorTertiaryBrush = "@CardBackgroundFillColorTertiary",
    CardStrokeColorDefault = "#19000000",
    CardStrokeColorDefaultBrush = "@CardStrokeColorDefault",
    CardStrokeColorDefaultSolid = "#1C1C1C",
    CardStrokeColorDefaultSolidBrush = "@CardStrokeColorDefaultSolid",
    CheckBoxBackgroundChecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundCheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundCheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundCheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminate = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminateDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminatePointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminatePressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUnchecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUncheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUncheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUncheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushChecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushCheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushCheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushCheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminate = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminateDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminatePointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminatePressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUnchecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUncheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUncheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUncheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxCheckBackgroundFillChecked = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundFillCheckedDisabled = "@AccentFillColorDisabledBrush",
    CheckBoxCheckBackgroundFillCheckedPointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundFillCheckedPressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundFillIndeterminate = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundFillIndeterminateDisabled = "@AccentFillColorDisabledBrush",
    CheckBoxCheckBackgroundFillIndeterminatePointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundFillIndeterminatePressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundFillUnchecked = "@ControlAltFillColorSecondaryBrush",
    CheckBoxCheckBackgroundFillUncheckedDisabled = "@ControlAltFillColorDisabledBrush",
    CheckBoxCheckBackgroundFillUncheckedPointerOver = "@ControlAltFillColorTertiaryBrush",
    CheckBoxCheckBackgroundFillUncheckedPressed = "@ControlAltFillColorQuarternaryBrush",
    CheckBoxCheckBackgroundStrokeChecked = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeCheckedDisabled = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckBackgroundStrokeCheckedPointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundStrokeCheckedPressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundStrokeIndeterminate = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeIndeterminateDisabled = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckBackgroundStrokeIndeterminatePointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundStrokeIndeterminatePressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundStrokeUnchecked = "@ControlStrongStrokeColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeUncheckedDisabled = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckBackgroundStrokeUncheckedPointerOver = "@ControlStrongStrokeColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeUncheckedPressed = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckGlyphForegroundChecked = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundCheckedDisabled = "@TextOnAccentFillColorDisabledBrush",
    CheckBoxCheckGlyphForegroundCheckedPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundCheckedPressed = "@TextOnAccentFillColorSecondaryBrush",
    CheckBoxCheckGlyphForegroundIndeterminate = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundIndeterminateDisabled = "@TextOnAccentFillColorDisabledBrush",
    CheckBoxCheckGlyphForegroundIndeterminatePointerOver = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundIndeterminatePressed = "@TextOnAccentFillColorSecondaryBrush",
    CheckBoxCheckGlyphForegroundUnchecked = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundUncheckedDisabled = "@TextOnAccentFillColorDisabledBrush",
    CheckBoxCheckGlyphForegroundUncheckedPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundUncheckedPressed = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxForegroundChecked = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundCheckedDisabled = "@TextFillColorDisabledBrush",
    CheckBoxForegroundCheckedPointerOver = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundCheckedPressed = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundIndeterminate = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundIndeterminateDisabled = "@TextFillColorDisabledBrush",
    CheckBoxForegroundIndeterminatePointerOver = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundIndeterminatePressed = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundUnchecked = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundUncheckedDisabled = "@TextFillColorDisabledBrush",
    CheckBoxForegroundUncheckedPointerOver = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundUncheckedPressed = "@TextFillColorPrimaryBrush",
    CircleElevationBorderBrush = "@ControlStrokeColorDefaultBrush",
    ComboBoxBackground = "@ControlFillColorDefaultBrush",
    ComboBoxBackgroundBorderBrushFocused = "@FocusStrokeColorOuterBrush",
    ComboBoxBackgroundBorderBrushUnfocused = "@ControlStrokeColorDefaultBrush",
    ComboBoxBackgroundDisabled = "@ControlFillColorDisabledBrush",
    ComboBoxBackgroundFocused = "@ControlFillColorDefaultBrush",
    ComboBoxBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    ComboBoxBackgroundPressed = "@ControlFillColorTertiaryBrush",
    ComboBoxBackgroundUnfocused = "@ControlFillColorDefaultBrush",
    ComboBoxBorderBrush = "@ControlElevationBorderBrush",
    ComboBoxBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    ComboBoxBorderBrushPointerOver = "@ControlElevationBorderBrush",
    ComboBoxBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    ComboBoxDropDownBackground = "@AcrylicInAppFillColorDefaultBrush",
    ComboBoxDropDownBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ComboBoxDropDownBackgroundPointerPressed = "@SubtleFillColorTertiaryBrush",
    ComboBoxDropDownBorderBrush = "@SurfaceStrokeColorFlyoutBrush",
    ComboBoxDropDownForeground = "@TextFillColorPrimaryBrush",
    ComboBoxDropDownGlyphForeground = "@TextFillColorSecondaryBrush",
    ComboBoxDropDownGlyphForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxDropDownGlyphForegroundFocused = "@TextFillColorSecondaryBrush",
    ComboBoxDropDownGlyphForegroundFocusedPressed = "@SystemControlHighlightAltBaseMediumHighBrush",
    ComboBoxDropdownBorderPadding = "0",
    ComboBoxEditableDropDownGlyphForeground = "@TextFillColorSecondaryBrush",
    ComboBoxFocusedDropDownBackgroundPointerOver = "@ControlFillColorTertiaryBrush",
    ComboBoxFocusedDropDownBackgroundPointerPressed = "@ControlAltFillColorQuarternaryBrush",
    ComboBoxForeground = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxForegroundFocused = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundFocusedPressed = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundPressed = "@TextFillColorSecondaryBrush",
    ComboBoxHeaderForeground = "@TextFillColorPrimaryBrush",
    ComboBoxHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxItemBackground = "@SubtleFillColorTransparentBrush",
    ComboBoxItemBackgroundDisabled = "@SubtleFillColorDisabledBrush",
    ComboBoxItemBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBackgroundSelected = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBackgroundSelectedPressed = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundSelectedUnfocused = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBorderBrush = "@SubtleFillColorTransparentBrush",
    ComboBoxItemBorderBrushDisabled = "@SubtleFillColorDisabledBrush",
    ComboBoxItemBorderBrushPointerOver = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushPressed = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBorderBrushSelected = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBorderBrushSelectedPressed = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushSelectedUnfocused = "@SubtleFillColorTransparentBrush",
    ComboBoxItemForeground = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxItemForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundPressed = "@TextFillColorSecondaryBrush",
    ComboBoxItemForegroundSelected = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundSelectedDisabled = "@TextFillColorDisabledBrush",
    ComboBoxItemForegroundSelectedPointerOver = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundSelectedPressed = "@TextFillColorSecondaryBrush",
    ComboBoxItemForegroundSelectedUnfocused = "@TextFillColorPrimaryBrush",
    ComboBoxItemPillFillBrush = "@AccentFillColorDefaultBrush",
    ComboBoxPlaceHolderForeground = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxPlaceHolderForegroundFocused = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundFocusedPressed = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundPointerOver = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundPressed = "@TextFillColorTertiaryBrush",
    ContentDialogBackground = "@SolidBackgroundFillColorBaseBrush",
    ContentDialogBorderBrush = "@SurfaceStrokeColorDefaultBrush",
    ContentDialogBorderWidth = "1",
    ContentDialogForeground = "@TextFillColorPrimaryBrush",
    ContentDialogMaxHeight = "756",
    ContentDialogMaxWidth = "548",
    ContentDialogMinHeight = "184",
    ContentDialogMinWidth = "320",
    ContentDialogPadding = "24",
    ContentDialogSeparatorBorderBrush = "@CardStrokeColorDefaultBrush",
    ContentDialogSeparatorThickness = "0,0,0,1",
    ContentDialogSmokeFill = "@SmokeFillColorDefaultBrush",
    ContentDialogTitleMargin = "0,0,0,12",
    ContentDialogTopOverlay = "@LayerFillColorAltBrush",
    ControlAltFillColorDisabled = "#00FFFFFF",
    ControlAltFillColorDisabledBrush = "@ControlAltFillColorDisabled",
    ControlAltFillColorQuarternary = "#12FFFFFF",
    ControlAltFillColorQuarternaryBrush = "@ControlAltFillColorQuarternary",
    ControlAltFillColorSecondary = "#19000000",
    ControlAltFillColorSecondaryBrush = "@ControlAltFillColorSecondary",
    ControlAltFillColorTertiary = "#0BFFFFFF",
    ControlAltFillColorTertiaryBrush = "@ControlAltFillColorTertiary",
    ControlAltFillColorTransparent = "#00FFFFFF",
    ControlAltFillColorTransparentBrush = "@ControlAltFillColorTransparent",
    ControlElevationBorderBrush = "@ControlStrokeColorSecondaryBrush",
    ControlFillColorDefault = "#0FFFFFFF",
    ControlFillColorDefaultBrush = "@ControlFillColorDefault",
    ControlFillColorDisabled = "#0BFFFFFF",
    ControlFillColorDisabledBrush = "@ControlFillColorDisabled",
    ControlFillColorInputActive = "#B31E1E1E",
    ControlFillColorInputActiveBrush = "@ControlFillColorInputActive",
    ControlFillColorQuarternary = "#0FFFFFFF",
    ControlFillColorQuarternaryBrush = "@ControlFillColorQuarternary",
    ControlFillColorSecondary = "#15FFFFFF",
    ControlFillColorSecondaryBrush = "@ControlFillColorSecondary",
    ControlFillColorTertiary = "#08FFFFFF",
    ControlFillColorTertiaryBrush = "@ControlFillColorTertiary",
    ControlFillColorTransparent = "#00FFFFFF",
    ControlFillColorTransparentBrush = "@ControlFillColorTransparent",
    ControlOnImageFillColorDefault = "#B31C1C1C",
    ControlOnImageFillColorDefaultBrush = "@ControlOnImageFillColorDefault",
    ControlOnImageFillColorDisabled = "#1E1E1E",
    ControlOnImageFillColorDisabledBrush = "@ControlOnImageFillColorDisabled",
    ControlOnImageFillColorSecondary = "#1A1A1A",
    ControlOnImageFillColorSecondaryBrush = "@ControlOnImageFillColorSecondary",
    ControlOnImageFillColorTertiary = "#131313",
    ControlOnImageFillColorTertiaryBrush = "@ControlOnImageFillColorTertiary",
    ControlSolidFillColorDefault = "#454545",
    ControlSolidFillColorDefaultBrush = "@ControlSolidFillColorDefault",
    ControlStrokeColorDefault = "#12FFFFFF",
    ControlStrokeColorDefaultBrush = "@ControlStrokeColorDefault",
    ControlStrokeColorForStrongFillWhenOnImage = "#6B000000",
    ControlStrokeColorForStrongFillWhenOnImageBrush = "@ControlStrokeColorForStrongFillWhenOnImage",
    ControlStrokeColorOnAccentDefault = "#14FFFFFF",
    ControlStrokeColorOnAccentDefaultBrush = "@ControlStrokeColorOnAccentDefault",
    ControlStrokeColorOnAccentDisabled = "#33000000",
    ControlStrokeColorOnAccentDisabledBrush = "@ControlStrokeColorOnAccentDisabled",
    ControlStrokeColorOnAccentSecondary = "#23000000",
    ControlStrokeColorOnAccentSecondaryBrush = "@ControlStrokeColorOnAccentSecondary",
    ControlStrokeColorOnAccentTertiary = "#37000000",
    ControlStrokeColorOnAccentTertiaryBrush = "@ControlStrokeColorOnAccentTertiary",
    ControlStrokeColorSecondary = "#18FFFFFF",
    ControlStrokeColorSecondaryBrush = "@ControlStrokeColorSecondary",
    ControlStrongFillColorDefault = "#8BFFFFFF",
    ControlStrongFillColorDefaultBrush = "@ControlStrongFillColorDefault",
    ControlStrongFillColorDisabled = "#3FFFFFFF",
    ControlStrongFillColorDisabledBrush = "@ControlStrongFillColorDisabled",
    ControlStrongStrokeColorDefault = "#8BFFFFFF",
    ControlStrongStrokeColorDefaultBrush = "@ControlStrongStrokeColorDefault",
    ControlStrongStrokeColorDisabled = "#28FFFFFF",
    ControlStrongStrokeColorDisabledBrush = "@ControlStrongStrokeColorDisabled",
    DesktopAcrylicTransparentBrush = "#FF2C2C2C",
    DividerStrokeColorDefault = "#15FFFFFF",
    DividerStrokeColorDefaultBrush = "@DividerStrokeColorDefault",
    FlyoutBorderThemeThickness = "1",
    FlyoutPresenterBackground = "@AcrylicInAppFillColorDefaultBrush",
    FocusStrokeColorInner = "#B3000000",
    FocusStrokeColorInnerBrush = "@FocusStrokeColorInner",
    FocusStrokeColorOuter = "#FFFFFF",
    FocusStrokeColorOuterBrush = "@FocusStrokeColorOuter",
    HyperlinkButtonBackground = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBackgroundDisabled = "@SubtleFillColorDisabledBrush",
    HyperlinkButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    HyperlinkButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    HyperlinkButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderThemeThickness = "1",
    HyperlinkButtonForeground = "@AccentTextFillColorPrimaryBrush",
    HyperlinkButtonForegroundDisabled = "@AccentTextFillColorDisabledBrush",
    HyperlinkButtonForegroundPointerOver = "@AccentTextFillColorSecondaryBrush",
    HyperlinkButtonForegroundPressed = "@AccentTextFillColorTertiaryBrush",
    InfoBarBorderBrush = "@CardStrokeColorDefaultBrush",
    InfoBarBorderThickness = "1",
    InfoBarErrorSeverityBackgroundBrush = "@SystemFillColorCriticalBackgroundBrush",
    InfoBarErrorSeverityIconBackground = "@SystemFillColorCriticalBrush",
    InfoBarErrorSeverityIconForeground = "@TextFillColorInverseBrush",
    InfoBarHyperlinkButtonForeground = "@AccentTextFillColorPrimaryBrush",
    InfoBarInformationalSeverityBackgroundBrush = "@SystemFillColorAttentionBackgroundBrush",
    InfoBarInformationalSeverityIconBackground = "@SystemFillColorAttentionBrush",
    InfoBarInformationalSeverityIconForeground = "@TextFillColorInverseBrush",
    InfoBarMessageForeground = "@TextFillColorPrimaryBrush",
    InfoBarSuccessSeverityBackgroundBrush = "@SystemFillColorSuccessBackgroundBrush",
    InfoBarSuccessSeverityIconBackground = "@SystemFillColorSuccessBrush",
    InfoBarSuccessSeverityIconForeground = "@TextFillColorInverseBrush",
    InfoBarTitleForeground = "@TextFillColorPrimaryBrush",
    InfoBarWarningSeverityBackgroundBrush = "@SystemFillColorCautionBackgroundBrush",
    InfoBarWarningSeverityIconBackground = "@SystemFillColorCautionBrush",
    InfoBarWarningSeverityIconForeground = "@TextFillColorInverseBrush",
    LayerFillColorAlt = "#0DFFFFFF",
    LayerFillColorAltBrush = "@LayerFillColorAlt",
    LayerFillColorDefault = "#4C3A3A3A",
    LayerFillColorDefaultBrush = "@LayerFillColorDefault",
    LayerOnAccentAcrylicFillColorDefault = "#09FFFFFF",
    LayerOnAccentAcrylicFillColorDefaultBrush = "@LayerOnAccentAcrylicFillColorDefault",
    LayerOnAcrylicFillColorDefault = "#09FFFFFF",
    LayerOnAcrylicFillColorDefaultBrush = "@LayerOnAcrylicFillColorDefault",
    LayerOnMicaBaseAltFillColorDefault = "#733A3A3A",
    LayerOnMicaBaseAltFillColorDefaultBrush = "@LayerOnMicaBaseAltFillColorDefault",
    LayerOnMicaBaseAltFillColorSecondary = "#0FFFFFFF",
    LayerOnMicaBaseAltFillColorSecondaryBrush = "@LayerOnMicaBaseAltFillColorSecondary",
    LayerOnMicaBaseAltFillColorTertiary = "#2C2C2C",
    LayerOnMicaBaseAltFillColorTertiaryBrush = "@LayerOnMicaBaseAltFillColorTertiary",
    LayerOnMicaBaseAltFillColorTransparent = "#00FFFFFF",
    LayerOnMicaBaseAltFillColorTransparentBrush = "@LayerOnMicaBaseAltFillColorTransparent",
    LayerOnThinAcrylicFillColorDefault = "#09FFFFFF",
    LayerOnThinAcrylicFillColorDefaultBrush = "@LayerOnThinAcrylicFillColorDefault",
    ListViewItemBackground = "@SubtleFillColorTransparentBrush",
    ListViewItemBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ListViewItemBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    ListViewItemBackgroundSelected = "@SubtleFillColorSecondaryBrush",
    ListViewItemBackgroundSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    ListViewItemBackgroundSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    ListViewItemBackgroundSelectedPressed = "@SubtleFillColorSecondaryBrush",
    ListViewItemBorderBackground = "@SubtleFillColorTertiaryBrush",
    ListViewItemCheckBoxBorderBrush = "@ControlStrongStrokeColorDefaultBrush",
    ListViewItemCheckBoxBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxCornerRadius = "3",
    ListViewItemCheckBoxDisabledBorderBrush = "@ControlStrongStrokeColorDisabledBrush",
    ListViewItemCheckBoxDisabledBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxPointerOverBorderBrush = "@ControlStrongStrokeColorDefaultBrush",
    ListViewItemCheckBoxPointerOverBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxPressedBorderBrush = "@ControlStrongStrokeColorDefaultBrush",
    ListViewItemCheckBoxPressedBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxSelectedBrush = "@AccentFillColorDefaultBrush",
    ListViewItemCheckBoxSelectedDisabledBrush = "@AccentFillColorDisabledBrush",
    ListViewItemCheckBoxSelectedPointerOverBrush = "@AccentFillColorSecondaryBrush",
    ListViewItemCheckBoxSelectedPressedBrush = "@AccentFillColorTertiaryBrush",
    ListViewItemCheckBrush = "@TextOnAccentFillColorPrimaryBrush",
    ListViewItemCheckDisabledBrush = "@TextOnAccentFillColorDisabledBrush",
    ListViewItemCheckPressedBrush = "@TextOnAccentFillColorSecondaryBrush",
    ListViewItemCompactSelectedBorderThemeThickness = "4",
    ListViewItemContentOffsetX = "-40.5",
    ListViewItemCornerRadius = "4",
    ListViewItemDisabledThemeOpacity = "0.3",
    ListViewItemDragBackground = "@SubtleFillColorTransparentBrush",
    ListViewItemDragForeground = "@TextOnAccentFillColorPrimaryBrush",
    ListViewItemDragThemeOpacity = "0.80",
    ListViewItemFocusBorderBrush = "@FocusStrokeColorOuterBrush",
    ListViewItemFocusSecondaryBorderBrush = "@TextFillColorPrimaryBrush",
    ListViewItemFocusVisualPrimaryBrush = "@FocusStrokeColorOuterBrush",
    ListViewItemFocusVisualSecondaryBrush = "@FocusStrokeColorInnerBrush",
    ListViewItemForeground = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundPressed = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundSelected = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundSelectedPointerOver = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundSelectedPressed = "@TextFillColorPrimaryBrush",
    ListViewItemMinHeight = "40",
    ListViewItemMinWidth = "88",
    ListViewItemMultiArrangeOverlayTextBackground = "@AccentFillColorDefaultBrush",
    ListViewItemMultiArrangeOverlayTextBorder = "@TextOnAccentFillColorPrimaryBrush",
    ListViewItemPlaceholderBackground = "@ControlStrongFillColorDisabledBrush",
    ListViewItemReorderHintThemeOffset = "10.0",
    ListViewItemReorderTargetThemeOpacity = "0.50",
    ListViewItemReorderTargetThemeScale = "0.95",
    ListViewItemReorderThemeOpacity = "0.80",
    ListViewItemSelectedBorderThemeThickness = "4",
    ListViewItemSelectionCheckMarkVisualEnabled = "True",
    ListViewItemSelectionIndicatorBrush = "@AccentFillColorDefaultBrush",
    ListViewItemSelectionIndicatorCornerRadius = "1.5",
    ListViewItemSelectionIndicatorDisabledBrush = "@AccentFillColorDisabledBrush",
    ListViewItemSelectionIndicatorPointerOverBrush = "@AccentFillColorDefaultBrush",
    ListViewItemSelectionIndicatorPressedBrush = "@AccentFillColorDefaultBrush",
    ListViewItemSelectionIndicatorVisualEnabled = "True",
    NavigationViewButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    NavigationViewButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    NavigationViewButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    NavigationViewButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    NavigationViewButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    NavigationViewContentBackground = "@LayerFillColorDefaultBrush",
    NavigationViewContentGridBorderBrush = "@CardStrokeColorDefaultBrush",
    NavigationViewDefaultPaneBackground = "@AcrylicInAppFillColorDefaultBrush",
    NavigationViewExpandedPaneBackground = "@SolidBackgroundFillColorTransparent",
    NavigationViewItemBackground = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundChecked = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundCheckedDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundCheckedPointerOver = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundCheckedPressed = "@SubtleFillColorTertiaryBrush",
    NavigationViewItemBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    NavigationViewItemBackgroundSelected = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    NavigationViewItemBackgroundSelectedPressed = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBorderBrush = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushChecked = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushCheckedDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushCheckedPointerOver = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushCheckedPressed = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelected = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelectedDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelectedPointerOver = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelectedPressed = "@SubtleFillColorTransparentBrush",
    NavigationViewItemForeground = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundChecked = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundCheckedDisabled = "@TextFillColorDisabledBrush",
    NavigationViewItemForegroundCheckedPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundCheckedPressed = "@TextFillColorSecondaryBrush",
    NavigationViewItemForegroundDisabled = "@TextFillColorDisabledBrush",
    NavigationViewItemForegroundPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundPressed = "@TextFillColorSecondaryBrush",
    NavigationViewItemForegroundSelected = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundSelectedDisabled = "@TextFillColorDisabledBrush",
    NavigationViewItemForegroundSelectedPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundSelectedPressed = "@TextFillColorSecondaryBrush",
    NavigationViewItemHeaderForeground = "@TextFillColorSecondaryBrush",
    NavigationViewItemIconBackground = "@SystemControlTransparentBrush",
    NavigationViewItemSeparatorForeground = "@DividerStrokeColorDefaultBrush",
    NavigationViewSelectionIndicatorForeground = "@AccentFillColorDefaultBrush",
    NavigationViewTopPaneBackground = "@SolidBackgroundFillColorTransparent",
    NumberBoxPopupBackground = "@AcrylicBackgroundFillColorDefaultBrush",
    NumberBoxPopupBorderBrush = "@SurfaceStrokeColorFlyoutBrush",
    NumberBoxPopupBorderThickness = "1",
    NumberBoxPopupIndicatorForeground = "@TextFillColorSecondaryBrush",
    NumberBoxPopupSpinButtonBackground = "@SubtleFillColorTransparentBrush",
    NumberBoxPopupSpinButtonBorderThickness = "0",
    ProgressBarBackground = "@ControlStrongStrokeColorDefault",
    ProgressBarBorderBrush = "@ControlStrokeColorDefaultBrush",
    ProgressBarBorderThemeThickness = "0",
    ProgressBarErrorForegroundColor = "@SystemFillColorCritical",
    ProgressBarForeground = "@AccentFillColorDefaultBrush",
    ProgressBarPausedForegroundColor = "@SystemFillColorCaution",
    RadioButtonBackground = "@ControlFillColorTransparentBrush",
    RadioButtonBackgroundDisabled = "@ControlFillColorTransparentBrush",
    RadioButtonBackgroundPointerOver = "@ControlFillColorTransparentBrush",
    RadioButtonBackgroundPressed = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrush = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrushDisabled = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrushPointerOver = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrushPressed = "@ControlFillColorTransparentBrush",
    RadioButtonBorderThemeThickness = "1",
    RadioButtonCheckGlyphFill = "@TextOnAccentFillColorPrimaryBrush",
    RadioButtonCheckGlyphFillDisabled = "@TextOnAccentFillColorPrimary",
    RadioButtonCheckGlyphFillPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    RadioButtonCheckGlyphFillPressed = "@TextOnAccentFillColorPrimaryBrush",
    RadioButtonCheckGlyphStroke = "@CircleElevationBorderBrush",
    RadioButtonCheckGlyphStrokeChecked = "@AccentControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeCheckedDisabled = "@ControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeCheckedPointerOver = "@AccentControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeCheckedPressed = "@AccentControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeDisabled = "@CircleElevationBorderBrush",
    RadioButtonCheckGlyphStrokePointerOver = "@CircleElevationBorderBrush",
    RadioButtonCheckGlyphStrokePressed = "@CircleElevationBorderBrush",
    RadioButtonForeground = "@TextFillColorPrimaryBrush",
    RadioButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    RadioButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    RadioButtonForegroundPressed = "@TextFillColorPrimaryBrush",
    RadioButtonOuterEllipseCheckedFill = "@AccentFillColorDefaultBrush",
    RadioButtonOuterEllipseCheckedFillDisabled = "@AccentFillColorDisabledBrush",
    RadioButtonOuterEllipseCheckedFillPointerOver = "@AccentFillColorSecondaryBrush",
    RadioButtonOuterEllipseCheckedFillPressed = "@AccentFillColorTertiaryBrush",
    RadioButtonOuterEllipseCheckedStroke = "@AccentFillColorDefaultBrush",
    RadioButtonOuterEllipseCheckedStrokeDisabled = "@AccentFillColorDisabledBrush",
    RadioButtonOuterEllipseCheckedStrokePointerOver = "@AccentFillColorSecondaryBrush",
    RadioButtonOuterEllipseCheckedStrokePressed = "@AccentFillColorTertiaryBrush",
    RadioButtonOuterEllipseFill = "@ControlAltFillColorSecondaryBrush",
    RadioButtonOuterEllipseFillDisabled = "@ControlAltFillColorDisabledBrush",
    RadioButtonOuterEllipseFillPointerOver = "@ControlAltFillColorTertiaryBrush",
    RadioButtonOuterEllipseFillPressed = "@ControlAltFillColorQuarternaryBrush",
    RadioButtonOuterEllipseStroke = "@ControlStrongStrokeColorDefaultBrush",
    RadioButtonOuterEllipseStrokeDisabled = "@ControlStrongStrokeColorDisabledBrush",
    RadioButtonOuterEllipseStrokePointerOver = "@ControlStrongStrokeColorDefaultBrush",
    RadioButtonOuterEllipseStrokePressed = "@ControlStrongStrokeColorDisabledBrush",
    RepeatButtonBackground = "@ControlFillColorDefaultBrush",
    RepeatButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    RepeatButtonBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    RepeatButtonBackgroundPressed = "@ControlFillColorTertiaryBrush",
    RepeatButtonBorderBrush = "@ControlElevationBorderBrush",
    RepeatButtonBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    RepeatButtonBorderBrushPointerOver = "@ControlElevationBorderBrush",
    RepeatButtonBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    RepeatButtonBorderThemeThickness = "1",
    RepeatButtonForeground = "@TextFillColorPrimaryBrush",
    RepeatButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    RepeatButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    RepeatButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    ScrollBarBackground = "@SubtleFillColorTransparentBrush",
    ScrollBarBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarBackgroundPointerOver = "@SubtleFillColorTransparentBrush",
    ScrollBarBorderBrush = "@SubtleFillColorTransparentBrush",
    ScrollBarBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonArrowForeground = "@ControlStrongFillColorDefaultBrush",
    ScrollBarButtonArrowForegroundDisabled = "@ControlStrongFillColorDisabledBrush",
    ScrollBarButtonArrowForegroundPointerOver = "@TextFillColorSecondaryBrush",
    ScrollBarButtonArrowForegroundPressed = "@TextFillColorSecondaryBrush",
    ScrollBarButtonBackground = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ScrollBarButtonBackgroundPressed = "@ControlStrongFillColorDefaultBrush",
    ScrollBarButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    ScrollBarForeground = "@SubtleFillColorTransparentBrush",
    ScrollBarPanningBorderThemeThickness = "1",
    ScrollBarPanningThumbBackground = "@ControlStrongFillColorDefaultBrush",
    ScrollBarPanningThumbBackgroundColor = "@ControlStrongFillColorDefault",
    ScrollBarPanningThumbBackgroundDisabled = "@ControlStrongFillColorDisabledBrush",
    ScrollBarThumbBackground = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbBackgroundColor = "@ControlStrongFillColorDefault",
    ScrollBarThumbBorderBrush = "@ControlFillColorTransparentBrush",
    ScrollBarThumbFill = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbFillDisabled = "@ControlStrongFillColorDisabledBrush",
    ScrollBarThumbFillPointerOver = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbFillPressed = "@ControlStrongFillColorDefaultBrush",
    ScrollBarTrackBorderThemeThickness = "0",
    ScrollBarTrackFill = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackFillDisabled = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackFillPointerOver = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackStroke = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackStrokeDisabled = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackStrokePointerOver = "@AcrylicInAppFillColorDefaultBrush",
    SliderBorderThemeThickness = "0",
    SliderContainerBackgroundDisabled = "@ControlFillColorTransparent",
    SliderContainerBackgroundPointerOver = "@ControlFillColorTransparentBrush",
    SliderContainerBackgroundPressed = "@ControlFillColorTransparentBrush",
    SliderHeaderForeground = "@TextFillColorPrimaryBrush",
    SliderHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    SliderHeaderThemeFontWeight = "Normal",
    SliderHeaderThemeMargin = "0,0,0,4",
    SliderInlineTickBarFill = "@ControlFillColorInputActiveBrush",
    SliderOuterThumbBackground = "@ControlSolidFillColorDefaultBrush",
    SliderOutsideTickBarThemeHeight = "4",
    SliderThumbBackground = "@AccentFillColorDefaultBrush",
    SliderThumbBackgroundDisabled = "@AccentFillColorDisabledBrush",
    SliderThumbBackgroundPointerOver = "@AccentFillColorSecondaryBrush",
    SliderThumbBackgroundPressed = "@AccentFillColorTertiaryBrush",
    SliderThumbBorderBrush = "@ControlElevationBorderBrush",
    SliderTickBarFill = "@ControlStrongFillColorDefaultBrush",
    SliderTickBarFillDisabled = "@ControlStrongFillColorDisabledBrush",
    SliderTrackFill = "@ControlStrongFillColorDefaultBrush",
    SliderTrackFillDisabled = "@ControlStrongFillColorDisabledBrush",
    SliderTrackFillPointerOver = "@ControlStrongFillColorDefaultBrush",
    SliderTrackFillPressed = "@ControlStrongFillColorDefaultBrush",
    SliderTrackThemeHeight = "4",
    SliderTrackValueFill = "@AccentFillColorDefaultBrush",
    SliderTrackValueFillDisabled = "@AccentFillColorDisabledBrush",
    SliderTrackValueFillPointerOver = "@AccentFillColorSecondaryBrush",
    SliderTrackValueFillPressed = "@AccentFillColorTertiaryBrush",
    SmokeFillColorDefault = "#4D000000",
    SmokeFillColorDefaultBrush = "@SmokeFillColorDefault",
    SolidBackgroundFillColorBase = "#202020",
    SolidBackgroundFillColorBaseAlt = "#0A0A0A",
    SolidBackgroundFillColorBaseAltBrush = "@SolidBackgroundFillColorBaseAlt",
    SolidBackgroundFillColorBaseBrush = "@SolidBackgroundFillColorBase",
    SolidBackgroundFillColorQuarternary = "#2C2C2C",
    SolidBackgroundFillColorQuarternaryBrush = "@SolidBackgroundFillColorQuarternary",
    SolidBackgroundFillColorQuinary = "#333333",
    SolidBackgroundFillColorQuinaryBrush = "@SolidBackgroundFillColorQuinary",
    SolidBackgroundFillColorSecondary = "#1C1C1C",
    SolidBackgroundFillColorSecondaryBrush = "@SolidBackgroundFillColorSecondary",
    SolidBackgroundFillColorSenary = "#373737",
    SolidBackgroundFillColorSenaryBrush = "@SolidBackgroundFillColorSenary",
    SolidBackgroundFillColorTertiary = "#282828",
    SolidBackgroundFillColorTertiaryBrush = "@SolidBackgroundFillColorTertiary",
    SolidBackgroundFillColorTransparent = "#00202020",
    SolidBackgroundFillColorTransparentBrush = "@SolidBackgroundFillColorTransparent",
    SubtleFillColorDisabled = "#00FFFFFF",
    SubtleFillColorDisabledBrush = "#00FFFFFF",
    SubtleFillColorSecondary = "#0FFFFFFF",
    SubtleFillColorSecondaryBrush = "#0FFFFFFF",
    SubtleFillColorTertiary = "#0AFFFFFF",
    SubtleFillColorTertiaryBrush = "#0AFFFFFF",
    SubtleFillColorTransparent = "#00FFFFFF",
    SubtleFillColorTransparentBrush = "#00FFFFFF",
    SurfaceStrokeColorDefault = "#66757575",
    SurfaceStrokeColorDefaultBrush = "@SurfaceStrokeColorDefault",
    SurfaceStrokeColorFlyout = "#33000000",
    SurfaceStrokeColorFlyoutBrush = "@SurfaceStrokeColorFlyout",
    SurfaceStrokeColorInverse = "#0F000000",
    SurfaceStrokeColorInverseBrush = "@SurfaceStrokeColorInverse",
    SystemColorButtonFaceColorBrush = "#FF00FF",
    SystemColorButtonTextColorBrush = "#FF00FF",
    SystemColorGrayTextColorBrush = "#FF00FF",
    SystemColorHighlightColorBrush = "#FF00FF",
    SystemColorHighlightTextColor = "#FFFFFFFF",
    SystemColorHighlightTextColorBrush = "#FF00FF",
    SystemColorHotlightColorBrush = "#FF00FF",
    SystemColorWindowColorBrush = "#FF00FF",
    SystemColorWindowTextColorBrush = "#FF00FF",
    SystemControlBackgroundChromeMediumLowBrush = "#FF2B2B2B",
    SystemControlHighlightAccentRevealBackgroundBrush = "@AccentFillColorDefaultBrush",
    SystemControlHighlightAltBaseMediumHighBrush = "#C5FFFFFF",
    SystemControlHighlightListLowRevealBackgroundBrush = "@SubtleFillColorSecondaryBrush",
    SystemControlHighlightListMediumRevealBackgroundBrush = "@SubtleFillColorTertiaryBrush",
    SystemControlPageBackgroundMediumAltMediumBrush = "#4D000000",
    SystemControlTransparentBrush = "Transparent",
    SystemControlTransparentRevealBackgroundBrush = "Transparent",
    SystemControlTransparentRevealBorderBrush = "Transparent",
    SystemFillColorAttentionBackground = "#08FFFFFF",
    SystemFillColorAttentionBackgroundBrush = "@SystemFillColorAttentionBackground",
    SystemFillColorAttentionBrush = "@SystemAccentColorLight2",
    SystemFillColorCaution = "#FCE100",
    SystemFillColorCautionBackground = "#433519",
    SystemFillColorCautionBackgroundBrush = "@SystemFillColorCautionBackground",
    SystemFillColorCautionBrush = "@SystemFillColorCaution",
    SystemFillColorCritical = "#FF99A4",
    SystemFillColorCriticalBackground = "#442726",
    SystemFillColorCriticalBackgroundBrush = "@SystemFillColorCriticalBackground",
    SystemFillColorCriticalBrush = "@SystemFillColorCritical",
    SystemFillColorNeutral = "#8BFFFFFF",
    SystemFillColorNeutralBackground = "#08FFFFFF",
    SystemFillColorNeutralBackgroundBrush = "@SystemFillColorNeutralBackground",
    SystemFillColorNeutralBrush = "@SystemFillColorNeutral",
    SystemFillColorSolidAttentionBackground = "#2E2E2E",
    SystemFillColorSolidAttentionBackgroundBrush = "@SystemFillColorSolidAttentionBackground",
    SystemFillColorSolidNeutral = "#9D9D9D",
    SystemFillColorSolidNeutralBackground = "#2E2E2E",
    SystemFillColorSolidNeutralBackgroundBrush = "@SystemFillColorSolidNeutralBackground",
    SystemFillColorSolidNeutralBrush = "@SystemFillColorSolidNeutral",
    SystemFillColorSuccess = "#6CCB5F",
    SystemFillColorSuccessBackground = "#393D1B",
    SystemFillColorSuccessBackgroundBrush = "@SystemFillColorSuccessBackground",
    SystemFillColorSuccessBrush = "@SystemFillColorSuccess",
    TabViewBackground = "@SubtleFillColorTransparentBrush",
    TabViewBorderBrush = "@CardStrokeColorDefault",
    TabViewButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewButtonBackgroundActiveTab = "@SubtleFillColorTransparentBrush",
    TabViewButtonBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    TabViewButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TabViewButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TabViewButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderThickness = "0",
    TabViewButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewButtonForegroundActiveTab = "@ControlStrongFillColorDefaultBrush",
    TabViewButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    TabViewButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    TabViewItemBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderBackground = "@LayerOnMicaBaseAltFillColorTransparentBrush",
    TabViewItemHeaderBackgroundDisabled = "@LayerOnMicaBaseAltFillColorTransparentBrush",
    TabViewItemHeaderBackgroundPointerOver = "@LayerOnMicaBaseAltFillColorSecondaryBrush",
    TabViewItemHeaderBackgroundPressed = "@LayerOnMicaBaseAltFillColorDefaultBrush",
    TabViewItemHeaderBackgroundSelected = "@SolidBackgroundFillColorTertiaryBrush",
    TabViewItemHeaderCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TabViewItemHeaderCloseButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TabViewItemHeaderCloseButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushSelected = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderThickness = "0",
    TabViewItemHeaderCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderCloseButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderCloseButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    TabViewItemHeaderDisabledCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderDisabledCloseButtonForeground = "@TextFillColorDisabledBrush",
    TabViewItemHeaderDragBackground = "@SolidBackgroundFillColorTertiaryBrush",
    TabViewItemHeaderForeground = "@TextFillColorSecondaryBrush",
    TabViewItemHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewItemHeaderForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TabViewItemHeaderForegroundPressed = "@TextFillColorTertiaryBrush",
    TabViewItemHeaderForegroundSelected = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderPointerOverCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderPointerOverCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderPressedCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderPressedCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderSelectedCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderSelectedCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemIconForeground = "@TextFillColorSecondaryBrush",
    TabViewItemIconForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewItemIconForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TabViewItemIconForegroundPressed = "@TextFillColorTertiaryBrush",
    TabViewItemIconForegroundSelected = "@TextFillColorPrimaryBrush",
    TabViewItemSeparator = "@DividerStrokeColorDefaultBrush",
    TabViewScrollButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TabViewScrollButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TabViewScrollButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonForeground = "@TextFillColorSecondaryBrush",
    TabViewScrollButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewScrollButtonForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TabViewScrollButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    TextControlBackground = "@ControlFillColorDefaultBrush",
    TextControlBackgroundDisabled = "@ControlFillColorDisabledBrush",
    TextControlBackgroundFocused = "@ControlFillColorInputActiveBrush",
    TextControlBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    TextControlBorderBrush = "@TextControlElevationBorderBrush",
    TextControlBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    TextControlBorderBrushFocused = "@TextControlElevationBorderFocusedBrush",
    TextControlBorderBrushPointerOver = "@TextControlElevationBorderBrush",
    TextControlButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TextControlButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TextControlButtonBorderBrush = "@ControlFillColorTransparent",
    TextControlButtonBorderBrushPointerOver = "@ControlFillColorTransparent",
    TextControlButtonBorderBrushPressed = "@ControlFillColorTransparent",
    TextControlButtonForeground = "@TextFillColorSecondaryBrush",
    TextControlButtonForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TextControlButtonForegroundPressed = "@TextFillColorTertiaryBrush",
    TextControlElevationBorderBrush = "@ControlStrokeColorDefaultBrush",
    TextControlElevationBorderFocusedBrush = "@AccentFillColorDefaultBrush",
    TextControlForeground = "@TextFillColorPrimaryBrush",
    TextControlForegroundFocused = "@TextFillColorPrimaryBrush",
    TextControlForegroundPointerOver = "@TextFillColorPrimaryBrush",
    TextControlPlaceholderForeground = "@TextFillColorSecondaryBrush",
    TextControlPlaceholderForegroundDisabled = "@TextFillColorDisabledBrush",
    TextControlPlaceholderForegroundFocused = "@TextFillColorSecondaryBrush",
    TextControlPlaceholderForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TextControlSelectionHighlightColor = "@AccentFillColorSelectedTextBackgroundBrush",
    TextFillColorDisabled = "#5DFFFFFF",
    TextFillColorDisabledBrush = "@TextFillColorDisabled",
    TextFillColorInverse = "#E4000000",
    TextFillColorInverseBrush = "#E4000000",
    TextFillColorPrimary = "#FFFFFF",
    TextFillColorPrimaryBrush = "#FFFFFF",
    TextFillColorSecondary = "#C5FFFFFF",
    TextFillColorSecondaryBrush = "#C5FFFFFF",
    TextFillColorTertiary = "#87FFFFFF",
    TextFillColorTertiaryBrush = "#87FFFFFF",
    TextOnAccentFillColorDisabled = "#87FFFFFF",
    TextOnAccentFillColorDisabledBrush = "@TextOnAccentFillColorDisabled",
    TextOnAccentFillColorPrimary = "#000000",
    TextOnAccentFillColorPrimaryBrush = "#000000",
    TextOnAccentFillColorSecondary = "#80000000",
    TextOnAccentFillColorSecondaryBrush = "#80000000",
    TextOnAccentFillColorSelectedText = "#FFFFFF",
    TextOnAccentFillColorSelectedTextBrush = "#FFFFFF",
    ToggleButtonBackground = "@ControlFillColorDefaultBrush",
    ToggleButtonBackgroundChecked = "@AccentFillColorDefaultBrush",
    ToggleButtonBackgroundCheckedDisabled = "@AccentFillColorDisabledBrush",
    ToggleButtonBackgroundCheckedPointerOver = "@AccentFillColorSecondaryBrush",
    ToggleButtonBackgroundCheckedPressed = "@AccentFillColorTertiaryBrush",
    ToggleButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    ToggleButtonBackgroundIndeterminate = "@ControlFillColorDefaultBrush",
    ToggleButtonBackgroundIndeterminateDisabled = "@ControlFillColorDisabledBrush",
    ToggleButtonBackgroundIndeterminatePointerOver = "@ControlFillColorSecondaryBrush",
    ToggleButtonBackgroundIndeterminatePressed = "@ControlFillColorTertiaryBrush",
    ToggleButtonBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    ToggleButtonBackgroundPressed = "@ControlFillColorTertiaryBrush",
    ToggleButtonBorderBrush = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushChecked = "@AccentControlElevationBorderBrush",
    ToggleButtonBorderBrushCheckedDisabled = "@ControlFillColorTransparentBrush",
    ToggleButtonBorderBrushCheckedPointerOver = "@AccentControlElevationBorderBrush",
    ToggleButtonBorderBrushCheckedPressed = "@ControlFillColorTransparentBrush",
    ToggleButtonBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderBrushIndeterminate = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushIndeterminateDisabled = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderBrushIndeterminatePointerOver = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushIndeterminatePressed = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderBrushPointerOver = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderThemeThickness = "1",
    ToggleButtonForeground = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundChecked = "@TextOnAccentFillColorPrimaryBrush",
    ToggleButtonForegroundCheckedDisabled = "@TextOnAccentFillColorDisabled",
    ToggleButtonForegroundCheckedPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    ToggleButtonForegroundCheckedPressed = "@TextOnAccentFillColorSecondaryBrush",
    ToggleButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    ToggleButtonForegroundIndeterminate = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundIndeterminateDisabled = "@TextFillColorDisabledBrush",
    ToggleButtonForegroundIndeterminatePointerOver = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundIndeterminatePressed = "@TextFillColorSecondaryBrush",
    ToggleButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    ToggleSwitchContainerBackground = "@SubtleFillColorTransparentBrush",
    ToggleSwitchContainerBackgroundDisabled = "@SubtleFillColorTransparent",
    ToggleSwitchContainerBackgroundPointerOver = "@SubtleFillColorTransparent",
    ToggleSwitchContainerBackgroundPressed = "@SubtleFillColorTransparent",
    ToggleSwitchContentForeground = "@TextFillColorPrimaryBrush",
    ToggleSwitchContentForegroundDisabled = "@TextFillColorDisabledBrush",
    ToggleSwitchFillOff = "@ControlAltFillColorSecondaryBrush",
    ToggleSwitchFillOffDisabled = "@ControlAltFillColorDisabled",
    ToggleSwitchFillOffPointerOver = "@ControlAltFillColorTertiary",
    ToggleSwitchFillOffPressed = "@ControlAltFillColorQuarternary",
    ToggleSwitchFillOn = "@AccentFillColorDefaultBrush",
    ToggleSwitchFillOnDisabled = "@AccentFillColorDisabledBrush",
    ToggleSwitchFillOnPointerOver = "@AccentFillColorSecondaryBrush",
    ToggleSwitchFillOnPressed = "@AccentFillColorTertiaryBrush",
    ToggleSwitchHeaderForeground = "@TextFillColorPrimaryBrush",
    ToggleSwitchHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    ToggleSwitchKnobFillOff = "@TextFillColorSecondaryBrush",
    ToggleSwitchKnobFillOffDisabled = "@TextFillColorDisabledBrush",
    ToggleSwitchKnobFillOffPointerOver = "@TextFillColorSecondaryBrush",
    ToggleSwitchKnobFillOffPressed = "@TextFillColorSecondaryBrush",
    ToggleSwitchKnobFillOn = "@TextOnAccentFillColorPrimaryBrush",
    ToggleSwitchKnobFillOnDisabled = "@TextOnAccentFillColorDisabledBrush",
    ToggleSwitchKnobFillOnPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    ToggleSwitchKnobFillOnPressed = "@TextOnAccentFillColorPrimaryBrush",
    ToggleSwitchKnobStrokeOn = "@CircleElevationBorderBrush",
    ToggleSwitchOnStrokeThickness = "0",
    ToggleSwitchOuterBorderStrokeThickness = "1",
    ToggleSwitchStrokeOff = "@ControlStrongStrokeColorDefaultBrush",
    ToggleSwitchStrokeOffDisabled = "@ControlStrongStrokeColorDisabled",
    ToggleSwitchStrokeOffPointerOver = "@ControlStrongStrokeColorDefault",
    ToggleSwitchStrokeOffPressed = "@ControlStrongStrokeColorDefault",
    ToggleSwitchStrokeOn = "@AccentFillColorDefaultBrush",
    ToggleSwitchStrokeOnDisabled = "@AccentFillColorDisabledBrush",
    ToggleSwitchStrokeOnPointerOver = "@AccentFillColorSecondaryBrush",
    ToggleSwitchStrokeOnPressed = "@AccentFillColorTertiaryBrush",
    ToolTipBackground = "@SystemControlBackgroundChromeMediumLowBrush",
    ToolTipBackgroundBrush = "@AcrylicInAppFillColorDefaultBrush",
    ToolTipBorderBrush = "@SurfaceStrokeColorFlyoutBrush",
    ToolTipBorderThemeThickness = "1",
    ToolTipContentThemeFontSize = "12",
    ToolTipForeground = "@TextFillColorPrimaryBrush",
    ToolTipForegroundBrush = "@TextFillColorPrimaryBrush",
}
local TOKENS_L = {
    AccentButtonBackground = "@AccentFillColorDefaultBrush",
    AccentButtonBackgroundDisabled = "@AccentFillColorDisabledBrush",
    AccentButtonBackgroundPointerOver = "@AccentFillColorSecondaryBrush",
    AccentButtonBackgroundPressed = "@AccentFillColorTertiaryBrush",
    AccentButtonBorderBrush = "@AccentControlElevationBorderBrush",
    AccentButtonBorderBrushDisabled = "@ControlFillColorTransparentBrush",
    AccentButtonBorderBrushPointerOver = "@AccentControlElevationBorderBrush",
    AccentButtonBorderBrushPressed = "@ControlFillColorTransparentBrush",
    AccentButtonForeground = "@TextOnAccentFillColorPrimaryBrush",
    AccentButtonForegroundDisabled = "@TextOnAccentFillColorDisabled",
    AccentButtonForegroundPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    AccentButtonForegroundPressed = "@TextOnAccentFillColorSecondaryBrush",
    AccentControlElevationBorderBrush = "@ControlStrokeColorOnAccentDefaultBrush",
    AccentFillColorDefaultBrush = "@SystemAccentColorDark1",
    AccentFillColorDisabled = "#37000000",
    AccentFillColorDisabledBrush = "@AccentFillColorDisabled",
    AccentFillColorSecondaryBrush = "@SystemAccentColorDark1|0.9",
    AccentFillColorSelectedTextBackgroundBrush = "@SystemAccentColor",
    AccentFillColorTertiaryBrush = "@SystemAccentColorDark1|0.8",
    AccentTextFillColorDisabled = "#5C000000",
    AccentTextFillColorDisabledBrush = "@AccentTextFillColorDisabled",
    AccentTextFillColorPrimaryBrush = "@SystemAccentColorDark2",
    AccentTextFillColorSecondaryBrush = "@SystemAccentColorDark3",
    AccentTextFillColorTertiaryBrush = "@SystemAccentColorDark1",
    AcrylicBackgroundFillColorDefaultBackdrop = "#FFF9F9F9",
    AcrylicBackgroundFillColorDefaultBrush = "#FFF9F9F9",
    AcrylicInAppFillColorDefaultBrush = "#FFF9F9F9",
    ButtonBackground = "@ControlFillColorDefaultBrush",
    ButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    ButtonBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    ButtonBackgroundPressed = "@ControlFillColorTertiaryBrush",
    ButtonBorderBrush = "@ControlElevationBorderBrush",
    ButtonBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    ButtonBorderBrushPointerOver = "@ControlElevationBorderBrush",
    ButtonBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    ButtonBorderThemeThickness = "1",
    ButtonForeground = "@TextFillColorPrimaryBrush",
    ButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    ButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    ButtonPadding = "11,5,11,6",
    CardBackgroundFillColorDefault = "#B3FFFFFF",
    CardBackgroundFillColorDefaultBrush = "@CardBackgroundFillColorDefault",
    CardBackgroundFillColorOnThinAcrylicDefault = "#E6F6F6F6",
    CardBackgroundFillColorOnThinAcrylicDefaultBrush = "@CardBackgroundFillColorOnThinAcrylicDefault",
    CardBackgroundFillColorOnThinAcrylicSecondary = "#F9F9F9",
    CardBackgroundFillColorOnThinAcrylicSecondaryBrush = "@CardBackgroundFillColorOnThinAcrylicSecondary",
    CardBackgroundFillColorSecondary = "#80F6F6F6",
    CardBackgroundFillColorSecondaryBrush = "@CardBackgroundFillColorSecondary",
    CardBackgroundFillColorTertiary = "#FFFFFF",
    CardBackgroundFillColorTertiaryBrush = "@CardBackgroundFillColorTertiary",
    CardStrokeColorDefault = "#0F000000",
    CardStrokeColorDefaultBrush = "@CardStrokeColorDefault",
    CardStrokeColorDefaultSolid = "#EBEBEB",
    CardStrokeColorDefaultSolidBrush = "@CardStrokeColorDefaultSolid",
    CheckBoxBackgroundChecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundCheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundCheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundCheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminate = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminateDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminatePointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundIndeterminatePressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUnchecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUncheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUncheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBackgroundUncheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushChecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushCheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushCheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushCheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminate = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminateDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminatePointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushIndeterminatePressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUnchecked = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUncheckedDisabled = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUncheckedPointerOver = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderBrushUncheckedPressed = "@SubtleFillColorTransparentBrush",
    CheckBoxBorderThickness = "1",
    CheckBoxCheckBackgroundFillChecked = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundFillCheckedDisabled = "@AccentFillColorDisabledBrush",
    CheckBoxCheckBackgroundFillCheckedPointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundFillCheckedPressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundFillIndeterminate = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundFillIndeterminateDisabled = "@AccentFillColorDisabledBrush",
    CheckBoxCheckBackgroundFillIndeterminatePointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundFillIndeterminatePressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundFillUnchecked = "@ControlAltFillColorSecondaryBrush",
    CheckBoxCheckBackgroundFillUncheckedDisabled = "@ControlAltFillColorDisabledBrush",
    CheckBoxCheckBackgroundFillUncheckedPointerOver = "@ControlAltFillColorTertiaryBrush",
    CheckBoxCheckBackgroundFillUncheckedPressed = "@ControlAltFillColorQuarternaryBrush",
    CheckBoxCheckBackgroundStrokeChecked = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeCheckedDisabled = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckBackgroundStrokeCheckedPointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundStrokeCheckedPressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundStrokeIndeterminate = "@AccentFillColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeIndeterminateDisabled = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckBackgroundStrokeIndeterminatePointerOver = "@AccentFillColorSecondaryBrush",
    CheckBoxCheckBackgroundStrokeIndeterminatePressed = "@AccentFillColorTertiaryBrush",
    CheckBoxCheckBackgroundStrokeUnchecked = "@ControlStrongStrokeColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeUncheckedDisabled = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckBackgroundStrokeUncheckedPointerOver = "@ControlStrongStrokeColorDefaultBrush",
    CheckBoxCheckBackgroundStrokeUncheckedPressed = "@ControlStrongStrokeColorDisabledBrush",
    CheckBoxCheckGlyphForegroundChecked = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundCheckedDisabled = "@TextOnAccentFillColorDisabledBrush",
    CheckBoxCheckGlyphForegroundCheckedPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundCheckedPressed = "@TextOnAccentFillColorSecondaryBrush",
    CheckBoxCheckGlyphForegroundIndeterminate = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundIndeterminateDisabled = "@TextOnAccentFillColorDisabledBrush",
    CheckBoxCheckGlyphForegroundIndeterminatePointerOver = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundIndeterminatePressed = "@TextOnAccentFillColorSecondaryBrush",
    CheckBoxCheckGlyphForegroundUnchecked = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundUncheckedDisabled = "@TextOnAccentFillColorDisabledBrush",
    CheckBoxCheckGlyphForegroundUncheckedPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxCheckGlyphForegroundUncheckedPressed = "@TextOnAccentFillColorPrimaryBrush",
    CheckBoxFocusVisualMargin = "-7,-3,-7,-3",
    CheckBoxForegroundChecked = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundCheckedDisabled = "@TextFillColorDisabledBrush",
    CheckBoxForegroundCheckedPointerOver = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundCheckedPressed = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundIndeterminate = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundIndeterminateDisabled = "@TextFillColorDisabledBrush",
    CheckBoxForegroundIndeterminatePointerOver = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundIndeterminatePressed = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundUnchecked = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundUncheckedDisabled = "@TextFillColorDisabledBrush",
    CheckBoxForegroundUncheckedPointerOver = "@TextFillColorPrimaryBrush",
    CheckBoxForegroundUncheckedPressed = "@TextFillColorPrimaryBrush",
    CheckBoxGlyphSize = "12",
    CheckBoxHeight = "32",
    CheckBoxMinWidth = "120",
    CheckBoxPadding = "8,5,0,0",
    CheckBoxSize = "20",
    CircleElevationBorderBrush = "@ControlStrokeColorDefaultBrush",
    ComboBoxArrowThemeFontSize = "21",
    ComboBoxBackground = "@ControlFillColorDefaultBrush",
    ComboBoxBackgroundBorderBrushFocused = "@FocusStrokeColorOuterBrush",
    ComboBoxBackgroundBorderBrushUnfocused = "@ControlStrokeColorDefaultBrush",
    ComboBoxBackgroundBorderThicknessFocused = "2",
    ComboBoxBackgroundDisabled = "@ControlFillColorDisabledBrush",
    ComboBoxBackgroundFocused = "@ControlFillColorDefaultBrush",
    ComboBoxBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    ComboBoxBackgroundPressed = "@ControlFillColorTertiaryBrush",
    ComboBoxBackgroundUnfocused = "@ControlFillColorDefaultBrush",
    ComboBoxBorderBrush = "@ControlElevationBorderBrush",
    ComboBoxBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    ComboBoxBorderBrushPointerOver = "@ControlElevationBorderBrush",
    ComboBoxBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    ComboBoxBorderThemeThickness = "1",
    ComboBoxDropDownBackground = "@AcrylicInAppFillColorDefaultBrush",
    ComboBoxDropDownBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ComboBoxDropDownBackgroundPointerPressed = "@SubtleFillColorTertiaryBrush",
    ComboBoxDropDownBorderBrush = "@SurfaceStrokeColorFlyoutBrush",
    ComboBoxDropDownButtonBackgroundCornerRadius = "4",
    ComboBoxDropDownForeground = "@TextFillColorPrimaryBrush",
    ComboBoxDropDownGlyphForeground = "@TextFillColorSecondaryBrush",
    ComboBoxDropDownGlyphForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxDropDownGlyphForegroundFocused = "@TextFillColorSecondaryBrush",
    ComboBoxDropDownGlyphForegroundFocusedPressed = "@SystemControlHighlightAltBaseMediumHighBrush",
    ComboBoxDropdownBorderPadding = "0",
    ComboBoxDropdownBorderThickness = "1",
    ComboBoxDropdownContentMargin = "0,4",
    ComboBoxEditableDropDownGlyphForeground = "@TextFillColorSecondaryBrush",
    ComboBoxEditableTextPadding = "11,5,38,6",
    ComboBoxFocusedDropDownBackgroundPointerOver = "@ControlFillColorTertiaryBrush",
    ComboBoxFocusedDropDownBackgroundPointerPressed = "@ControlAltFillColorQuarternaryBrush",
    ComboBoxForeground = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxForegroundFocused = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundFocusedPressed = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ComboBoxForegroundPressed = "@TextFillColorSecondaryBrush",
    ComboBoxHeaderForeground = "@TextFillColorPrimaryBrush",
    ComboBoxHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxHeaderThemeFontWeight = "Normal",
    ComboBoxHeaderThemeMargin = "0,0,0,4",
    ComboBoxHiglightBorderCornerRadius = "7",
    ComboBoxItemBackground = "@SubtleFillColorTransparentBrush",
    ComboBoxItemBackgroundDisabled = "@SubtleFillColorDisabledBrush",
    ComboBoxItemBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBackgroundSelected = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBackgroundSelectedPressed = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBackgroundSelectedUnfocused = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBorderBrush = "@SubtleFillColorTransparentBrush",
    ComboBoxItemBorderBrushDisabled = "@SubtleFillColorDisabledBrush",
    ComboBoxItemBorderBrushPointerOver = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushPressed = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBorderBrushSelected = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    ComboBoxItemBorderBrushSelectedPressed = "@SubtleFillColorSecondaryBrush",
    ComboBoxItemBorderBrushSelectedUnfocused = "@SubtleFillColorTransparentBrush",
    ComboBoxItemCornerRadius = "3",
    ComboBoxItemForeground = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxItemForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundPressed = "@TextFillColorSecondaryBrush",
    ComboBoxItemForegroundSelected = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundSelectedDisabled = "@TextFillColorDisabledBrush",
    ComboBoxItemForegroundSelectedPointerOver = "@TextFillColorPrimaryBrush",
    ComboBoxItemForegroundSelectedPressed = "@TextFillColorSecondaryBrush",
    ComboBoxItemForegroundSelectedUnfocused = "@TextFillColorPrimaryBrush",
    ComboBoxItemPillCornerRadius = "1.5",
    ComboBoxItemPillFillBrush = "@AccentFillColorDefaultBrush",
    ComboBoxItemPillHeight = "16",
    ComboBoxItemPillMinScale = "0.625",
    ComboBoxItemPillWidth = "3",
    ComboBoxItemThemePadding = "11,5,11,7",
    ComboBoxMinHeight = "32",
    ComboBoxPadding = "12,5,0,7",
    ComboBoxPlaceHolderForeground = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundDisabled = "@TextFillColorDisabledBrush",
    ComboBoxPlaceHolderForegroundFocused = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundFocusedPressed = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundPointerOver = "@TextFillColorSecondaryBrush",
    ComboBoxPlaceHolderForegroundPressed = "@TextFillColorTertiaryBrush",
    ComboBoxPlaceholderTextThemeFontWeight = "SemiLight",
    ComboBoxPopupBorderThemeThickness = "2",
    ComboBoxPopupMaxNumberOfItems = "15",
    ComboBoxPopupMaxNumberOfItemsThatCanBeShownOnOneSide = "7",
    ComboBoxPopupThemeMinWidth = "80",
    ComboBoxThemeMinWidth = "64",
    ComboBoxTopHeaderMargin = "0,0,0,8",
    ContentDialogBackground = "@SolidBackgroundFillColorBaseBrush",
    ContentDialogBorderBrush = "@SurfaceStrokeColorDefaultBrush",
    ContentDialogBorderWidth = "1",
    ContentDialogForeground = "@TextFillColorPrimaryBrush",
    ContentDialogMaxHeight = "756",
    ContentDialogMaxWidth = "548",
    ContentDialogMinHeight = "184",
    ContentDialogMinWidth = "320",
    ContentDialogPadding = "24",
    ContentDialogSeparatorBorderBrush = "@CardStrokeColorDefaultBrush",
    ContentDialogSeparatorThickness = "0,0,0,1",
    ContentDialogSmokeFill = "@SmokeFillColorDefaultBrush",
    ContentDialogTitleMargin = "0,0,0,12",
    ContentDialogTopOverlay = "@LayerFillColorAltBrush",
    ControlAltFillColorDisabled = "#00FFFFFF",
    ControlAltFillColorDisabledBrush = "@ControlAltFillColorDisabled",
    ControlAltFillColorQuarternary = "#18000000",
    ControlAltFillColorQuarternaryBrush = "@ControlAltFillColorQuarternary",
    ControlAltFillColorSecondary = "#06000000",
    ControlAltFillColorSecondaryBrush = "@ControlAltFillColorSecondary",
    ControlAltFillColorTertiary = "#0F000000",
    ControlAltFillColorTertiaryBrush = "@ControlAltFillColorTertiary",
    ControlAltFillColorTransparent = "#00FFFFFF",
    ControlAltFillColorTransparentBrush = "@ControlAltFillColorTransparent",
    ControlElevationBorderBrush = "@ControlStrokeColorSecondaryBrush",
    ControlFillColorDefault = "#B3FFFFFF",
    ControlFillColorDefaultBrush = "@ControlFillColorDefault",
    ControlFillColorDisabled = "#4DF9F9F9",
    ControlFillColorDisabledBrush = "@ControlFillColorDisabled",
    ControlFillColorInputActive = "#FFFFFF",
    ControlFillColorInputActiveBrush = "@ControlFillColorInputActive",
    ControlFillColorQuarternary = "#C2F3F3F3",
    ControlFillColorQuarternaryBrush = "@ControlFillColorQuarternary",
    ControlFillColorSecondary = "#80F9F9F9",
    ControlFillColorSecondaryBrush = "@ControlFillColorSecondary",
    ControlFillColorTertiary = "#4DF9F9F9",
    ControlFillColorTertiaryBrush = "@ControlFillColorTertiary",
    ControlFillColorTransparent = "#00FFFFFF",
    ControlFillColorTransparentBrush = "@ControlFillColorTransparent",
    ControlOnImageFillColorDefault = "#C9FFFFFF",
    ControlOnImageFillColorDefaultBrush = "@ControlOnImageFillColorDefault",
    ControlOnImageFillColorDisabled = "#00FFFFFF",
    ControlOnImageFillColorDisabledBrush = "@ControlOnImageFillColorDisabled",
    ControlOnImageFillColorSecondary = "#F3F3F3",
    ControlOnImageFillColorSecondaryBrush = "@ControlOnImageFillColorSecondary",
    ControlOnImageFillColorTertiary = "#EBEBEB",
    ControlOnImageFillColorTertiaryBrush = "@ControlOnImageFillColorTertiary",
    ControlSolidFillColorDefault = "#FFFFFF",
    ControlSolidFillColorDefaultBrush = "@ControlSolidFillColorDefault",
    ControlStrokeColorDefault = "#0F000000",
    ControlStrokeColorDefaultBrush = "@ControlStrokeColorDefault",
    ControlStrokeColorForStrongFillWhenOnImage = "#59FFFFFF",
    ControlStrokeColorForStrongFillWhenOnImageBrush = "@ControlStrokeColorForStrongFillWhenOnImage",
    ControlStrokeColorOnAccentDefault = "#14FFFFFF",
    ControlStrokeColorOnAccentDefaultBrush = "@ControlStrokeColorOnAccentDefault",
    ControlStrokeColorOnAccentDisabled = "#0F000000",
    ControlStrokeColorOnAccentDisabledBrush = "@ControlStrokeColorOnAccentDisabled",
    ControlStrokeColorOnAccentSecondary = "#66000000",
    ControlStrokeColorOnAccentSecondaryBrush = "@ControlStrokeColorOnAccentSecondary",
    ControlStrokeColorOnAccentTertiary = "#37000000",
    ControlStrokeColorOnAccentTertiaryBrush = "@ControlStrokeColorOnAccentTertiary",
    ControlStrokeColorSecondary = "#29000000",
    ControlStrokeColorSecondaryBrush = "@ControlStrokeColorSecondary",
    ControlStrongFillColorDefault = "#72000000",
    ControlStrongFillColorDefaultBrush = "@ControlStrongFillColorDefault",
    ControlStrongFillColorDisabled = "#51000000",
    ControlStrongFillColorDisabledBrush = "@ControlStrongFillColorDisabled",
    ControlStrongStrokeColorDefault = "#72000000",
    ControlStrongStrokeColorDefaultBrush = "@ControlStrongStrokeColorDefault",
    ControlStrongStrokeColorDisabled = "#37000000",
    ControlStrongStrokeColorDisabledBrush = "@ControlStrongStrokeColorDisabled",
    DesktopAcrylicTransparentBrush = "#FFF9F9F9",
    DividerStrokeColorDefault = "#0F000000",
    DividerStrokeColorDefaultBrush = "@DividerStrokeColorDefault",
    FlyoutBorderThemeThickness = "1",
    FlyoutContentPadding = "16,15,16,17",
    FlyoutPresenterBackground = "@AcrylicInAppFillColorDefaultBrush",
    FocusStrokeColorInner = "#B3FFFFFF",
    FocusStrokeColorInnerBrush = "@FocusStrokeColorInner",
    FocusStrokeColorOuter = "#E4000000",
    FocusStrokeColorOuterBrush = "@FocusStrokeColorOuter",
    HyperlinkButtonBackground = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBackgroundDisabled = "@SubtleFillColorDisabledBrush",
    HyperlinkButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    HyperlinkButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    HyperlinkButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    HyperlinkButtonBorderThemeThickness = "1",
    HyperlinkButtonForeground = "@AccentTextFillColorPrimaryBrush",
    HyperlinkButtonForegroundDisabled = "@AccentTextFillColorDisabledBrush",
    HyperlinkButtonForegroundPointerOver = "@AccentTextFillColorSecondaryBrush",
    HyperlinkButtonForegroundPressed = "@AccentTextFillColorTertiaryBrush",
    InfoBarBorderBrush = "@CardStrokeColorDefaultBrush",
    InfoBarBorderThickness = "1",
    InfoBarErrorSeverityBackgroundBrush = "@SystemFillColorCriticalBackgroundBrush",
    InfoBarErrorSeverityIconBackground = "@SystemFillColorCriticalBrush",
    InfoBarErrorSeverityIconForeground = "@TextFillColorInverseBrush",
    InfoBarHyperlinkButtonForeground = "@AccentTextFillColorPrimaryBrush",
    InfoBarInformationalSeverityBackgroundBrush = "@SystemFillColorAttentionBackgroundBrush",
    InfoBarInformationalSeverityIconBackground = "@SystemFillColorAttentionBrush",
    InfoBarInformationalSeverityIconForeground = "@TextFillColorInverseBrush",
    InfoBarMessageForeground = "@TextFillColorPrimaryBrush",
    InfoBarSuccessSeverityBackgroundBrush = "@SystemFillColorSuccessBackgroundBrush",
    InfoBarSuccessSeverityIconBackground = "@SystemFillColorSuccessBrush",
    InfoBarSuccessSeverityIconForeground = "@TextFillColorInverseBrush",
    InfoBarTitleForeground = "@TextFillColorPrimaryBrush",
    InfoBarWarningSeverityBackgroundBrush = "@SystemFillColorCautionBackgroundBrush",
    InfoBarWarningSeverityIconBackground = "@SystemFillColorCautionBrush",
    InfoBarWarningSeverityIconForeground = "@TextFillColorInverseBrush",
    LayerFillColorAlt = "#FFFFFF",
    LayerFillColorAltBrush = "@LayerFillColorAlt",
    LayerFillColorDefault = "#80FFFFFF",
    LayerFillColorDefaultBrush = "@LayerFillColorDefault",
    LayerOnAccentAcrylicFillColorDefault = "#40FFFFFF",
    LayerOnAccentAcrylicFillColorDefaultBrush = "@LayerOnAccentAcrylicFillColorDefault",
    LayerOnAcrylicFillColorDefault = "#40FFFFFF",
    LayerOnAcrylicFillColorDefaultBrush = "@LayerOnAcrylicFillColorDefault",
    LayerOnMicaBaseAltFillColorDefault = "#B3FFFFFF",
    LayerOnMicaBaseAltFillColorDefaultBrush = "@LayerOnMicaBaseAltFillColorDefault",
    LayerOnMicaBaseAltFillColorSecondary = "#0A000000",
    LayerOnMicaBaseAltFillColorSecondaryBrush = "@LayerOnMicaBaseAltFillColorSecondary",
    LayerOnMicaBaseAltFillColorTertiary = "#F9F9F9",
    LayerOnMicaBaseAltFillColorTertiaryBrush = "@LayerOnMicaBaseAltFillColorTertiary",
    LayerOnMicaBaseAltFillColorTransparent = "#00000000",
    LayerOnMicaBaseAltFillColorTransparentBrush = "@LayerOnMicaBaseAltFillColorTransparent",
    LayerOnThinAcrylicFillColorDefault = "#40FFFFFF",
    LayerOnThinAcrylicFillColorDefaultBrush = "@LayerOnThinAcrylicFillColorDefault",
    ListViewItemBackground = "@SubtleFillColorTransparentBrush",
    ListViewItemBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ListViewItemBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    ListViewItemBackgroundSelected = "@SubtleFillColorSecondaryBrush",
    ListViewItemBackgroundSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    ListViewItemBackgroundSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    ListViewItemBackgroundSelectedPressed = "@SubtleFillColorSecondaryBrush",
    ListViewItemBorderBackground = "@SubtleFillColorTertiaryBrush",
    ListViewItemCheckBoxBorderBrush = "@ControlStrongStrokeColorDefaultBrush",
    ListViewItemCheckBoxBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxCornerRadius = "3",
    ListViewItemCheckBoxDisabledBorderBrush = "@ControlStrongStrokeColorDisabledBrush",
    ListViewItemCheckBoxDisabledBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxPointerOverBorderBrush = "@ControlStrongStrokeColorDefaultBrush",
    ListViewItemCheckBoxPointerOverBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxPressedBorderBrush = "@ControlStrongStrokeColorDefaultBrush",
    ListViewItemCheckBoxPressedBrush = "@ControlAltFillColorSecondaryBrush",
    ListViewItemCheckBoxSelectedBrush = "@AccentFillColorDefaultBrush",
    ListViewItemCheckBoxSelectedDisabledBrush = "@AccentFillColorDisabledBrush",
    ListViewItemCheckBoxSelectedPointerOverBrush = "@AccentFillColorSecondaryBrush",
    ListViewItemCheckBoxSelectedPressedBrush = "@AccentFillColorTertiaryBrush",
    ListViewItemCheckBrush = "@TextOnAccentFillColorPrimaryBrush",
    ListViewItemCheckDisabledBrush = "@TextOnAccentFillColorDisabledBrush",
    ListViewItemCheckPressedBrush = "@TextOnAccentFillColorSecondaryBrush",
    ListViewItemCompactSelectedBorderThemeThickness = "4",
    ListViewItemContentOffsetX = "-40.5",
    ListViewItemCornerRadius = "4",
    ListViewItemDisabledThemeOpacity = "0.3",
    ListViewItemDragBackground = "@SubtleFillColorTransparentBrush",
    ListViewItemDragForeground = "@TextOnAccentFillColorPrimaryBrush",
    ListViewItemDragThemeOpacity = "0.80",
    ListViewItemFocusBorderBrush = "@FocusStrokeColorOuterBrush",
    ListViewItemFocusSecondaryBorderBrush = "@TextFillColorPrimaryBrush",
    ListViewItemFocusVisualPrimaryBrush = "@FocusStrokeColorOuterBrush",
    ListViewItemFocusVisualSecondaryBrush = "@FocusStrokeColorInnerBrush",
    ListViewItemForeground = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundPressed = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundSelected = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundSelectedPointerOver = "@TextFillColorPrimaryBrush",
    ListViewItemForegroundSelectedPressed = "@TextFillColorPrimaryBrush",
    ListViewItemMinHeight = "40",
    ListViewItemMinWidth = "88",
    ListViewItemMultiArrangeOverlayTextBackground = "@AccentFillColorDefaultBrush",
    ListViewItemMultiArrangeOverlayTextBorder = "@TextOnAccentFillColorPrimaryBrush",
    ListViewItemPlaceholderBackground = "@ControlStrongFillColorDisabledBrush",
    ListViewItemReorderHintThemeOffset = "10.0",
    ListViewItemReorderTargetThemeOpacity = "0.50",
    ListViewItemReorderTargetThemeScale = "0.95",
    ListViewItemReorderThemeOpacity = "0.80",
    ListViewItemSelectedBorderThemeThickness = "4",
    ListViewItemSelectionCheckMarkVisualEnabled = "True",
    ListViewItemSelectionIndicatorBrush = "@AccentFillColorDefaultBrush",
    ListViewItemSelectionIndicatorCornerRadius = "1.5",
    ListViewItemSelectionIndicatorDisabledBrush = "@AccentFillColorDisabledBrush",
    ListViewItemSelectionIndicatorPointerOverBrush = "@AccentFillColorDefaultBrush",
    ListViewItemSelectionIndicatorPressedBrush = "@AccentFillColorDefaultBrush",
    ListViewItemSelectionIndicatorVisualEnabled = "True",
    NavigationViewButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    NavigationViewButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    NavigationViewButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    NavigationViewButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    NavigationViewButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    NavigationViewContentBackground = "@LayerFillColorDefaultBrush",
    NavigationViewContentGridBorderBrush = "@CardStrokeColorDefaultBrush",
    NavigationViewDefaultPaneBackground = "@AcrylicInAppFillColorDefaultBrush",
    NavigationViewExpandedPaneBackground = "@SolidBackgroundFillColorTransparent",
    NavigationViewItemBackground = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundChecked = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundCheckedDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundCheckedPointerOver = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundCheckedPressed = "@SubtleFillColorTertiaryBrush",
    NavigationViewItemBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    NavigationViewItemBackgroundSelected = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundSelectedDisabled = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBackgroundSelectedPointerOver = "@SubtleFillColorTertiaryBrush",
    NavigationViewItemBackgroundSelectedPressed = "@SubtleFillColorSecondaryBrush",
    NavigationViewItemBorderBrush = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushChecked = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushCheckedDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushCheckedPointerOver = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushCheckedPressed = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelected = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelectedDisabled = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelectedPointerOver = "@SubtleFillColorTransparentBrush",
    NavigationViewItemBorderBrushSelectedPressed = "@SubtleFillColorTransparentBrush",
    NavigationViewItemForeground = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundChecked = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundCheckedDisabled = "@TextFillColorDisabledBrush",
    NavigationViewItemForegroundCheckedPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundCheckedPressed = "@TextFillColorSecondaryBrush",
    NavigationViewItemForegroundDisabled = "@TextFillColorDisabledBrush",
    NavigationViewItemForegroundPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundPressed = "@TextFillColorSecondaryBrush",
    NavigationViewItemForegroundSelected = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundSelectedDisabled = "@TextFillColorDisabledBrush",
    NavigationViewItemForegroundSelectedPointerOver = "@TextFillColorPrimaryBrush",
    NavigationViewItemForegroundSelectedPressed = "@TextFillColorSecondaryBrush",
    NavigationViewItemHeaderForeground = "@TextFillColorSecondaryBrush",
    NavigationViewItemIconBackground = "@SystemControlTransparentBrush",
    NavigationViewItemSeparatorForeground = "@DividerStrokeColorDefaultBrush",
    NavigationViewSelectionIndicatorForeground = "@AccentFillColorDefaultBrush",
    NavigationViewTopPaneBackground = "@SolidBackgroundFillColorTransparent",
    NumberBoxPopupBackground = "@AcrylicBackgroundFillColorDefaultBrush",
    NumberBoxPopupBorderBrush = "@SurfaceStrokeColorFlyoutBrush",
    NumberBoxPopupBorderThickness = "1",
    NumberBoxPopupIndicatorForeground = "@TextFillColorSecondaryBrush",
    NumberBoxPopupSpinButtonBackground = "@SubtleFillColorTransparentBrush",
    NumberBoxPopupSpinButtonBorderThickness = "0",
    ProgressBarBackground = "@ControlStrongStrokeColorDefault",
    ProgressBarBorderBrush = "@ControlStrokeColorDefaultBrush",
    ProgressBarBorderThemeThickness = "0",
    ProgressBarCornerRadius = "1.5",
    ProgressBarErrorForegroundColor = "@SystemFillColorCritical",
    ProgressBarForeground = "@AccentFillColorDefaultBrush",
    ProgressBarMinHeight = "3",
    ProgressBarPausedForegroundColor = "@SystemFillColorCaution",
    ProgressBarTrackCornerRadius = "0.5",
    ProgressBarTrackHeight = "1",
    RadioButtonBackground = "@ControlFillColorTransparentBrush",
    RadioButtonBackgroundDisabled = "@ControlFillColorTransparentBrush",
    RadioButtonBackgroundPointerOver = "@ControlFillColorTransparentBrush",
    RadioButtonBackgroundPressed = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrush = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrushDisabled = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrushPointerOver = "@ControlFillColorTransparentBrush",
    RadioButtonBorderBrushPressed = "@ControlFillColorTransparentBrush",
    RadioButtonBorderThemeThickness = "1",
    RadioButtonCheckGlyphFill = "@TextOnAccentFillColorPrimaryBrush",
    RadioButtonCheckGlyphFillDisabled = "@TextOnAccentFillColorPrimary",
    RadioButtonCheckGlyphFillPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    RadioButtonCheckGlyphFillPressed = "@TextOnAccentFillColorPrimaryBrush",
    RadioButtonCheckGlyphPointerOverSize = "14",
    RadioButtonCheckGlyphPressedOverSize = "10",
    RadioButtonCheckGlyphSize = "12",
    RadioButtonCheckGlyphStroke = "@CircleElevationBorderBrush",
    RadioButtonCheckGlyphStrokeChecked = "@AccentControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeCheckedDisabled = "@ControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeCheckedPointerOver = "@AccentControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeCheckedPressed = "@AccentControlElevationBorderBrush",
    RadioButtonCheckGlyphStrokeDisabled = "@CircleElevationBorderBrush",
    RadioButtonCheckGlyphStrokePointerOver = "@CircleElevationBorderBrush",
    RadioButtonCheckGlyphStrokePressed = "@CircleElevationBorderBrush",
    RadioButtonForeground = "@TextFillColorPrimaryBrush",
    RadioButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    RadioButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    RadioButtonForegroundPressed = "@TextFillColorPrimaryBrush",
    RadioButtonOuterEllipseCheckedFill = "@AccentFillColorDefaultBrush",
    RadioButtonOuterEllipseCheckedFillDisabled = "@AccentFillColorDisabledBrush",
    RadioButtonOuterEllipseCheckedFillPointerOver = "@AccentFillColorSecondaryBrush",
    RadioButtonOuterEllipseCheckedFillPressed = "@AccentFillColorTertiaryBrush",
    RadioButtonOuterEllipseCheckedStroke = "@AccentFillColorDefaultBrush",
    RadioButtonOuterEllipseCheckedStrokeDisabled = "@AccentFillColorDisabledBrush",
    RadioButtonOuterEllipseCheckedStrokePointerOver = "@AccentFillColorSecondaryBrush",
    RadioButtonOuterEllipseCheckedStrokePressed = "@AccentFillColorTertiaryBrush",
    RadioButtonOuterEllipseFill = "@ControlAltFillColorSecondaryBrush",
    RadioButtonOuterEllipseFillDisabled = "@ControlAltFillColorDisabledBrush",
    RadioButtonOuterEllipseFillPointerOver = "@ControlAltFillColorTertiaryBrush",
    RadioButtonOuterEllipseFillPressed = "@ControlAltFillColorQuarternaryBrush",
    RadioButtonOuterEllipseStroke = "@ControlStrongStrokeColorDefaultBrush",
    RadioButtonOuterEllipseStrokeDisabled = "@ControlStrongStrokeColorDisabledBrush",
    RadioButtonOuterEllipseStrokePointerOver = "@ControlStrongStrokeColorDefaultBrush",
    RadioButtonOuterEllipseStrokePressed = "@ControlStrongStrokeColorDisabledBrush",
    RepeatButtonBackground = "@ControlFillColorDefaultBrush",
    RepeatButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    RepeatButtonBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    RepeatButtonBackgroundPressed = "@ControlFillColorTertiaryBrush",
    RepeatButtonBorderBrush = "@ControlElevationBorderBrush",
    RepeatButtonBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    RepeatButtonBorderBrushPointerOver = "@ControlElevationBorderBrush",
    RepeatButtonBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    RepeatButtonBorderThemeThickness = "1",
    RepeatButtonForeground = "@TextFillColorPrimaryBrush",
    RepeatButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    RepeatButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    RepeatButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    ScrollBarBackground = "@SubtleFillColorTransparentBrush",
    ScrollBarBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarBackgroundPointerOver = "@SubtleFillColorTransparentBrush",
    ScrollBarBorderBrush = "@SubtleFillColorTransparentBrush",
    ScrollBarBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonArrowForeground = "@ControlStrongFillColorDefaultBrush",
    ScrollBarButtonArrowForegroundDisabled = "@ControlStrongFillColorDisabledBrush",
    ScrollBarButtonArrowForegroundPointerOver = "@TextFillColorSecondaryBrush",
    ScrollBarButtonArrowForegroundPressed = "@TextFillColorSecondaryBrush",
    ScrollBarButtonArrowIconFontSize = "8",
    ScrollBarButtonArrowScalePressed = "0.875",
    ScrollBarButtonBackground = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    ScrollBarButtonBackgroundPressed = "@ControlStrongFillColorDefaultBrush",
    ScrollBarButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    ScrollBarButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    ScrollBarCornerRadius = "3",
    ScrollBarForeground = "@SubtleFillColorTransparentBrush",
    ScrollBarHorizontalDecreaseMargin = "4,0,0,0",
    ScrollBarHorizontalIncreaseMargin = "0,0,4,0",
    ScrollBarHorizontalThumbMinHeight = "8",
    ScrollBarHorizontalThumbMinWidth = "30",
    ScrollBarPanningBorderThemeThickness = "1",
    ScrollBarPanningThumbBackground = "@ControlStrongFillColorDefaultBrush",
    ScrollBarPanningThumbBackgroundColor = "@ControlStrongFillColorDefault",
    ScrollBarPanningThumbBackgroundDisabled = "@ControlStrongFillColorDisabledBrush",
    ScrollBarSize = "12",
    ScrollBarThumbBackground = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbBackgroundColor = "@ControlStrongFillColorDefault",
    ScrollBarThumbBorderBrush = "@ControlFillColorTransparentBrush",
    ScrollBarThumbFill = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbFillDisabled = "@ControlStrongFillColorDisabledBrush",
    ScrollBarThumbFillPointerOver = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbFillPressed = "@ControlStrongFillColorDefaultBrush",
    ScrollBarThumbOffset = "2",
    ScrollBarThumbStrokeThickness = "6",
    ScrollBarTrackBorderThemeThickness = "0",
    ScrollBarTrackFill = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackFillDisabled = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackFillPointerOver = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackStroke = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackStrokeDisabled = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarTrackStrokePointerOver = "@AcrylicInAppFillColorDefaultBrush",
    ScrollBarVerticalDecreaseMargin = "0,4,0,0",
    ScrollBarVerticalIncreaseMargin = "0,0,0,4",
    ScrollBarVerticalThumbMinHeight = "30",
    ScrollBarVerticalThumbMinWidth = "8",
    SliderBorderThemeThickness = "0",
    SliderContainerBackground = "@ControlFillColorTransparentBrush",
    SliderContainerBackgroundDisabled = "@ControlFillColorTransparentBrush",
    SliderContainerBackgroundPointerOver = "@ControlFillColorTransparentBrush",
    SliderContainerBackgroundPressed = "@ControlFillColorTransparentBrush",
    SliderHeaderForeground = "@TextFillColorPrimaryBrush",
    SliderHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    SliderHeaderThemeFontWeight = "Normal",
    SliderHeaderThemeMargin = "0,0,0,4",
    SliderHorizontalHeight = "32",
    SliderHorizontalThumbHeight = "18",
    SliderHorizontalThumbWidth = "18",
    SliderInlineTickBarFill = "@ControlFillColorInputActiveBrush",
    SliderInnerThumbHeight = "12",
    SliderInnerThumbWidth = "12",
    SliderOuterThumbBackground = "@ControlSolidFillColorDefaultBrush",
    SliderOutsideTickBarThemeHeight = "4",
    SliderPostContentMargin = "14",
    SliderPreContentMargin = "14",
    SliderThumbBackground = "@AccentFillColorDefaultBrush",
    SliderThumbBackgroundDisabled = "@AccentFillColorDisabledBrush",
    SliderThumbBackgroundPointerOver = "@AccentFillColorSecondaryBrush",
    SliderThumbBackgroundPressed = "@AccentFillColorTertiaryBrush",
    SliderThumbBorderBrush = "@ControlElevationBorderBrush",
    SliderThumbCornerRadius = "10",
    SliderTickBarFill = "@ControlStrongFillColorDefaultBrush",
    SliderTickBarFillDisabled = "@ControlStrongFillColorDisabledBrush",
    SliderTopHeaderMargin = "0,0,0,4",
    SliderTrackCornerRadius = "2",
    SliderTrackFill = "@ControlStrongFillColorDefaultBrush",
    SliderTrackFillDisabled = "@ControlStrongFillColorDisabledBrush",
    SliderTrackFillPointerOver = "@ControlStrongFillColorDefaultBrush",
    SliderTrackFillPressed = "@ControlStrongFillColorDefaultBrush",
    SliderTrackThemeHeight = "4",
    SliderTrackValueFill = "@AccentFillColorDefaultBrush",
    SliderTrackValueFillDisabled = "@AccentFillColorDisabledBrush",
    SliderTrackValueFillPointerOver = "@AccentFillColorSecondaryBrush",
    SliderTrackValueFillPressed = "@AccentFillColorTertiaryBrush",
    SliderVerticalThumbHeight = "18",
    SliderVerticalThumbWidth = "18",
    SliderVerticalWidth = "32",
    SmokeFillColorDefault = "#4D000000",
    SmokeFillColorDefaultBrush = "@SmokeFillColorDefault",
    SolidBackgroundFillColorBase = "#F3F3F3",
    SolidBackgroundFillColorBaseAlt = "#DADADA",
    SolidBackgroundFillColorBaseAltBrush = "@SolidBackgroundFillColorBaseAlt",
    SolidBackgroundFillColorBaseBrush = "@SolidBackgroundFillColorBase",
    SolidBackgroundFillColorQuarternary = "#FFFFFF",
    SolidBackgroundFillColorQuarternaryBrush = "@SolidBackgroundFillColorQuarternary",
    SolidBackgroundFillColorQuinary = "#FDFDFD",
    SolidBackgroundFillColorQuinaryBrush = "@SolidBackgroundFillColorQuinary",
    SolidBackgroundFillColorSecondary = "#EEEEEE",
    SolidBackgroundFillColorSecondaryBrush = "@SolidBackgroundFillColorSecondary",
    SolidBackgroundFillColorSenary = "#FFFFFF",
    SolidBackgroundFillColorSenaryBrush = "@SolidBackgroundFillColorSenary",
    SolidBackgroundFillColorTertiary = "#F9F9F9",
    SolidBackgroundFillColorTertiaryBrush = "@SolidBackgroundFillColorTertiary",
    SolidBackgroundFillColorTransparent = "#00F3F3F3",
    SolidBackgroundFillColorTransparentBrush = "@SolidBackgroundFillColorTransparent",
    SubtleFillColorDisabled = "#00FFFFFF",
    SubtleFillColorDisabledBrush = "#00FFFFFF",
    SubtleFillColorSecondary = "#09000000",
    SubtleFillColorSecondaryBrush = "#09000000",
    SubtleFillColorTertiary = "#06000000",
    SubtleFillColorTertiaryBrush = "#06000000",
    SubtleFillColorTransparent = "#00FFFFFF",
    SubtleFillColorTransparentBrush = "#00FFFFFF",
    SurfaceStrokeColorDefault = "#66757575",
    SurfaceStrokeColorDefaultBrush = "@SurfaceStrokeColorDefault",
    SurfaceStrokeColorFlyout = "#0F000000",
    SurfaceStrokeColorFlyoutBrush = "@SurfaceStrokeColorFlyout",
    SurfaceStrokeColorInverse = "#15FFFFFF",
    SurfaceStrokeColorInverseBrush = "@SurfaceStrokeColorInverse",
    SystemColorButtonFaceColorBrush = "#FF00FF",
    SystemColorButtonTextColorBrush = "#FF00FF",
    SystemColorGrayTextColorBrush = "#FF00FF",
    SystemColorHighlightColorBrush = "#FF00FF",
    SystemColorHighlightTextColor = "#FFFFFFFF",
    SystemColorHighlightTextColorBrush = "#FF00FF",
    SystemColorHotlightColorBrush = "#FF00FF",
    SystemColorWindowColorBrush = "#FF00FF",
    SystemColorWindowTextColorBrush = "#FF00FF",
    SystemControlBackgroundChromeMediumLowBrush = "#FFF9F9F9",
    SystemControlHighlightAccentRevealBackgroundBrush = "@AccentFillColorDefaultBrush",
    SystemControlHighlightAltBaseMediumHighBrush = "#9E000000",
    SystemControlHighlightListLowRevealBackgroundBrush = "@SubtleFillColorSecondaryBrush",
    SystemControlHighlightListMediumRevealBackgroundBrush = "@SubtleFillColorTertiaryBrush",
    SystemControlPageBackgroundMediumAltMediumBrush = "#4D000000",
    SystemControlTransparentBrush = "Transparent",
    SystemControlTransparentRevealBackgroundBrush = "Transparent",
    SystemControlTransparentRevealBorderBrush = "Transparent",
    SystemFillColorAttentionBackground = "#80F6F6F6",
    SystemFillColorAttentionBackgroundBrush = "@SystemFillColorAttentionBackground",
    SystemFillColorAttentionBrush = "@SystemAccentColor",
    SystemFillColorCaution = "#9D5D00",
    SystemFillColorCautionBackground = "#FFF4CE",
    SystemFillColorCautionBackgroundBrush = "@SystemFillColorCautionBackground",
    SystemFillColorCautionBrush = "@SystemFillColorCaution",
    SystemFillColorCritical = "#C42B1C",
    SystemFillColorCriticalBackground = "#FDE7E9",
    SystemFillColorCriticalBackgroundBrush = "@SystemFillColorCriticalBackground",
    SystemFillColorCriticalBrush = "@SystemFillColorCritical",
    SystemFillColorNeutral = "#72000000",
    SystemFillColorNeutralBackground = "#06000000",
    SystemFillColorNeutralBackgroundBrush = "@SystemFillColorNeutralBackground",
    SystemFillColorNeutralBrush = "@SystemFillColorNeutral",
    SystemFillColorSolidAttentionBackground = "#F7F7F7",
    SystemFillColorSolidAttentionBackgroundBrush = "@SystemFillColorSolidAttentionBackground",
    SystemFillColorSolidNeutral = "#8A8A8A",
    SystemFillColorSolidNeutralBackground = "#F3F3F3",
    SystemFillColorSolidNeutralBackgroundBrush = "@SystemFillColorSolidNeutralBackground",
    SystemFillColorSolidNeutralBrush = "@SystemFillColorSolidNeutral",
    SystemFillColorSuccess = "#0F7B0F",
    SystemFillColorSuccessBackground = "#DFF6DD",
    SystemFillColorSuccessBackgroundBrush = "@SystemFillColorSuccessBackground",
    SystemFillColorSuccessBrush = "@SystemFillColorSuccess",
    TabViewBackground = "@SubtleFillColorTransparentBrush",
    TabViewBorderBrush = "@CardStrokeColorDefault",
    TabViewButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewButtonBackgroundActiveTab = "@SubtleFillColorTransparentBrush",
    TabViewButtonBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    TabViewButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TabViewButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TabViewButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    TabViewButtonBorderThickness = "0",
    TabViewButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewButtonForegroundActiveTab = "@ControlStrongFillColorDefaultBrush",
    TabViewButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    TabViewButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    TabViewItemBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderBackground = "@LayerOnMicaBaseAltFillColorTransparentBrush",
    TabViewItemHeaderBackgroundDisabled = "@LayerOnMicaBaseAltFillColorTransparentBrush",
    TabViewItemHeaderBackgroundPointerOver = "@LayerOnMicaBaseAltFillColorSecondaryBrush",
    TabViewItemHeaderBackgroundPressed = "@LayerOnMicaBaseAltFillColorDefaultBrush",
    TabViewItemHeaderBackgroundSelected = "@SolidBackgroundFillColorTertiaryBrush",
    TabViewItemHeaderCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TabViewItemHeaderCloseButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TabViewItemHeaderCloseButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderBrushSelected = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderCloseButtonBorderThickness = "0",
    TabViewItemHeaderCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderCloseButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderCloseButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    TabViewItemHeaderDisabledCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderDisabledCloseButtonForeground = "@TextFillColorDisabledBrush",
    TabViewItemHeaderDragBackground = "@SolidBackgroundFillColorTertiaryBrush",
    TabViewItemHeaderForeground = "@TextFillColorSecondaryBrush",
    TabViewItemHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewItemHeaderForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TabViewItemHeaderForegroundPressed = "@TextFillColorTertiaryBrush",
    TabViewItemHeaderForegroundSelected = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderPointerOverCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderPointerOverCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderPressedCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderPressedCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemHeaderSelectedCloseButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewItemHeaderSelectedCloseButtonForeground = "@TextFillColorPrimaryBrush",
    TabViewItemIconForeground = "@TextFillColorSecondaryBrush",
    TabViewItemIconForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewItemIconForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TabViewItemIconForegroundPressed = "@TextFillColorTertiaryBrush",
    TabViewItemIconForegroundSelected = "@TextFillColorPrimaryBrush",
    TabViewItemSeparator = "@DividerStrokeColorDefaultBrush",
    TabViewScrollButtonBackground = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBackgroundDisabled = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TabViewScrollButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TabViewScrollButtonBorderBrush = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBorderBrushDisabled = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBorderBrushPointerOver = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonBorderBrushPressed = "@SubtleFillColorTransparentBrush",
    TabViewScrollButtonForeground = "@TextFillColorSecondaryBrush",
    TabViewScrollButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    TabViewScrollButtonForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TabViewScrollButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    TextControlBackground = "@ControlFillColorDefaultBrush",
    TextControlBackgroundDisabled = "@ControlFillColorDisabledBrush",
    TextControlBackgroundFocused = "@ControlFillColorInputActiveBrush",
    TextControlBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    TextControlBorderBrush = "@TextControlElevationBorderBrush",
    TextControlBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    TextControlBorderBrushFocused = "@TextControlElevationBorderFocusedBrush",
    TextControlBorderBrushPointerOver = "@TextControlElevationBorderBrush",
    TextControlButtonBackgroundPointerOver = "@SubtleFillColorSecondaryBrush",
    TextControlButtonBackgroundPressed = "@SubtleFillColorTertiaryBrush",
    TextControlButtonBorderBrush = "@ControlFillColorTransparent",
    TextControlButtonBorderBrushPointerOver = "@ControlFillColorTransparent",
    TextControlButtonBorderBrushPressed = "@ControlFillColorTransparent",
    TextControlButtonForeground = "@TextFillColorSecondaryBrush",
    TextControlButtonForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TextControlButtonForegroundPressed = "@TextFillColorTertiaryBrush",
    TextControlElevationBorderBrush = "@ControlStrokeColorDefaultBrush",
    TextControlElevationBorderFocusedBrush = "@AccentFillColorDefaultBrush",
    TextControlForeground = "@TextFillColorPrimaryBrush",
    TextControlForegroundFocused = "@TextFillColorPrimaryBrush",
    TextControlForegroundPointerOver = "@TextFillColorPrimaryBrush",
    TextControlPlaceholderForeground = "@TextFillColorSecondaryBrush",
    TextControlPlaceholderForegroundDisabled = "@TextFillColorDisabledBrush",
    TextControlPlaceholderForegroundFocused = "@TextFillColorSecondaryBrush",
    TextControlPlaceholderForegroundPointerOver = "@TextFillColorSecondaryBrush",
    TextControlSelectionHighlightColor = "@AccentFillColorSelectedTextBackgroundBrush",
    TextFillColorDisabled = "#5C000000",
    TextFillColorDisabledBrush = "@TextFillColorDisabled",
    TextFillColorInverse = "#FFFFFF",
    TextFillColorInverseBrush = "#FFFFFF",
    TextFillColorPrimary = "#E4000000",
    TextFillColorPrimaryBrush = "#E4000000",
    TextFillColorSecondary = "#9E000000",
    TextFillColorSecondaryBrush = "#9E000000",
    TextFillColorTertiary = "#72000000",
    TextFillColorTertiaryBrush = "#72000000",
    TextOnAccentFillColorDisabled = "#FFFFFF",
    TextOnAccentFillColorDisabledBrush = "@TextOnAccentFillColorDisabled",
    TextOnAccentFillColorPrimary = "#FFFFFF",
    TextOnAccentFillColorPrimaryBrush = "#FFFFFF",
    TextOnAccentFillColorSecondary = "#B3FFFFFF",
    TextOnAccentFillColorSecondaryBrush = "#B3FFFFFF",
    TextOnAccentFillColorSelectedText = "#FFFFFF",
    TextOnAccentFillColorSelectedTextBrush = "#FFFFFF",
    ToggleButtonBackground = "@ControlFillColorDefaultBrush",
    ToggleButtonBackgroundChecked = "@AccentFillColorDefaultBrush",
    ToggleButtonBackgroundCheckedDisabled = "@AccentFillColorDisabledBrush",
    ToggleButtonBackgroundCheckedPointerOver = "@AccentFillColorSecondaryBrush",
    ToggleButtonBackgroundCheckedPressed = "@AccentFillColorTertiaryBrush",
    ToggleButtonBackgroundDisabled = "@ControlFillColorDisabledBrush",
    ToggleButtonBackgroundIndeterminate = "@ControlFillColorDefaultBrush",
    ToggleButtonBackgroundIndeterminateDisabled = "@ControlFillColorDisabledBrush",
    ToggleButtonBackgroundIndeterminatePointerOver = "@ControlFillColorSecondaryBrush",
    ToggleButtonBackgroundIndeterminatePressed = "@ControlFillColorTertiaryBrush",
    ToggleButtonBackgroundPointerOver = "@ControlFillColorSecondaryBrush",
    ToggleButtonBackgroundPressed = "@ControlFillColorTertiaryBrush",
    ToggleButtonBorderBrush = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushChecked = "@AccentControlElevationBorderBrush",
    ToggleButtonBorderBrushCheckedDisabled = "@ControlFillColorTransparentBrush",
    ToggleButtonBorderBrushCheckedPointerOver = "@AccentControlElevationBorderBrush",
    ToggleButtonBorderBrushCheckedPressed = "@ControlFillColorTransparentBrush",
    ToggleButtonBorderBrushDisabled = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderBrushIndeterminate = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushIndeterminateDisabled = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderBrushIndeterminatePointerOver = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushIndeterminatePressed = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderBrushPointerOver = "@ControlElevationBorderBrush",
    ToggleButtonBorderBrushPressed = "@ControlStrokeColorDefaultBrush",
    ToggleButtonBorderThemeThickness = "1",
    ToggleButtonForeground = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundChecked = "@TextOnAccentFillColorPrimaryBrush",
    ToggleButtonForegroundCheckedDisabled = "@TextOnAccentFillColorDisabled",
    ToggleButtonForegroundCheckedPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    ToggleButtonForegroundCheckedPressed = "@TextOnAccentFillColorSecondaryBrush",
    ToggleButtonForegroundDisabled = "@TextFillColorDisabledBrush",
    ToggleButtonForegroundIndeterminate = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundIndeterminateDisabled = "@TextFillColorDisabledBrush",
    ToggleButtonForegroundIndeterminatePointerOver = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundIndeterminatePressed = "@TextFillColorSecondaryBrush",
    ToggleButtonForegroundPointerOver = "@TextFillColorPrimaryBrush",
    ToggleButtonForegroundPressed = "@TextFillColorSecondaryBrush",
    ToggleSwitchContainerBackground = "@SubtleFillColorTransparentBrush",
    ToggleSwitchContainerBackgroundDisabled = "@SubtleFillColorTransparent",
    ToggleSwitchContainerBackgroundPointerOver = "@SubtleFillColorTransparent",
    ToggleSwitchContainerBackgroundPressed = "@SubtleFillColorTransparent",
    ToggleSwitchContentForeground = "@TextFillColorPrimaryBrush",
    ToggleSwitchContentForegroundDisabled = "@TextFillColorDisabledBrush",
    ToggleSwitchFillOff = "@ControlAltFillColorSecondaryBrush",
    ToggleSwitchFillOffDisabled = "@ControlAltFillColorDisabled",
    ToggleSwitchFillOffPointerOver = "@ControlAltFillColorTertiary",
    ToggleSwitchFillOffPressed = "@ControlAltFillColorQuarternary",
    ToggleSwitchFillOn = "@AccentFillColorDefaultBrush",
    ToggleSwitchFillOnDisabled = "@AccentFillColorDisabledBrush",
    ToggleSwitchFillOnPointerOver = "@AccentFillColorSecondaryBrush",
    ToggleSwitchFillOnPressed = "@AccentFillColorTertiaryBrush",
    ToggleSwitchHeaderForeground = "@TextFillColorPrimaryBrush",
    ToggleSwitchHeaderForegroundDisabled = "@TextFillColorDisabledBrush",
    ToggleSwitchKnobFillOff = "@TextFillColorSecondaryBrush",
    ToggleSwitchKnobFillOffDisabled = "@TextFillColorDisabledBrush",
    ToggleSwitchKnobFillOffPointerOver = "@TextFillColorSecondaryBrush",
    ToggleSwitchKnobFillOffPressed = "@TextFillColorSecondaryBrush",
    ToggleSwitchKnobFillOn = "@TextOnAccentFillColorPrimaryBrush",
    ToggleSwitchKnobFillOnDisabled = "@TextOnAccentFillColorDisabledBrush",
    ToggleSwitchKnobFillOnPointerOver = "@TextOnAccentFillColorPrimaryBrush",
    ToggleSwitchKnobFillOnPressed = "@TextOnAccentFillColorPrimaryBrush",
    ToggleSwitchKnobStrokeOn = "@CircleElevationBorderBrush",
    ToggleSwitchOnStrokeThickness = "0",
    ToggleSwitchOuterBorderStrokeThickness = "1",
    ToggleSwitchPostContentMargin = "10",
    ToggleSwitchPreContentMargin = "10",
    ToggleSwitchStrokeOff = "@ControlStrongStrokeColorDefaultBrush",
    ToggleSwitchStrokeOffDisabled = "@ControlStrongStrokeColorDisabled",
    ToggleSwitchStrokeOffPointerOver = "@ControlStrongStrokeColorDefault",
    ToggleSwitchStrokeOffPressed = "@ControlStrongStrokeColorDefault",
    ToggleSwitchStrokeOn = "@AccentFillColorDefaultBrush",
    ToggleSwitchStrokeOnDisabled = "@AccentFillColorDisabledBrush",
    ToggleSwitchStrokeOnPointerOver = "@AccentFillColorSecondaryBrush",
    ToggleSwitchStrokeOnPressed = "@AccentFillColorTertiaryBrush",
    ToggleSwitchThemeMinWidth = "48",
    ToggleSwitchTopHeaderMargin = "0,0,0,4",
    ToolTipBackground = "@SystemControlBackgroundChromeMediumLowBrush",
    ToolTipBackgroundBrush = "@AcrylicInAppFillColorDefaultBrush",
    ToolTipBorderBrush = "@SurfaceStrokeColorFlyoutBrush",
    ToolTipBorderPadding = "9,6,9,8",
    ToolTipBorderThemeThickness = "1",
    ToolTipContentThemeFontSize = "12",
    ToolTipForeground = "@TextFillColorPrimaryBrush",
    ToolTipForegroundBrush = "@TextFillColorPrimaryBrush",
    ToolTipMaxWidth = "320",
}


local ACCENT_ROLE_KEYS = {
    SystemAccentColor = "base",
    SystemAccentColorLight1 = "light1", SystemAccentColorLight2 = "light2", SystemAccentColorLight3 = "light3",
    SystemAccentColorDark1 = "dark1", SystemAccentColorDark2 = "dark2", SystemAccentColorDark3 = "dark3",
}
Theme.ACCENT_ROLE_KEYS = ACCENT_ROLE_KEYS

local DEFAULT_ACCENT = Color3.fromRGB(0, 120, 212)

function Theme.shades(accent)
    -- Windows 11 accent palette for the default Windows blue (as shipped by
    -- WinUI 2.8+): Light1 #479EF5, Light2 #60CDFF, Light3 #99EBFF,
    -- Dark1 #005FB8, Dark2 #004C99, Dark3 #003A75.
    if math.abs(accent.R - DEFAULT_ACCENT.R) < 0.004
        and math.abs(accent.G - DEFAULT_ACCENT.G) < 0.004
        and math.abs(accent.B - DEFAULT_ACCENT.B) < 0.004 then
        return {
            base = DEFAULT_ACCENT,
            light1 = Color3.fromRGB(71, 158, 245),
            light2 = Color3.fromRGB(96, 205, 255),
            light3 = Color3.fromRGB(153, 235, 255),
            dark1 = Color3.fromRGB(0, 95, 184),
            dark2 = Color3.fromRGB(0, 76, 153),
            dark3 = Color3.fromRGB(0, 58, 117),
        }
    end
    local h, s, l = U.rgbToHsl(accent)
    local function mk(nl, ns)
        return U.hslToRgb(h, U.clamp(ns or s, 0, 1), U.clamp(nl, 0, 1))
    end
    return {
        base = accent,
        light1 = mk(l + (1 - l) * 0.34, s * 0.94),
        light2 = mk(l + (1 - l) * 0.47, s),
        light3 = mk(l + (1 - l) * 0.66, s),
        dark1 = mk(l * 0.868, s),
        dark2 = mk(l * 0.72, s),
        dark3 = mk(l * 0.55, s),
    }
end

function Theme.parseAccent(v)
    if v == nil then return DEFAULT_ACCENT end
    if typeof(v) == "Color3" then return v end
    if type(v) == "string" then
        local s = U.trim(v)
        if U.NAMED_COLORS[s:lower()] then s = U.NAMED_COLORS[s:lower()] end
        local c = U.parseHex(s)
        if c then return c end
    end
    return DEFAULT_ACCENT
end

-- Resolve a color spec (hex, token reference "@Name", accent role, named
-- color, alias with alpha "@Name|0.9") to Color3, alpha.
function Theme.resolve(app, spec, depth)
    depth = depth or 0
    if depth > 16 then return nil end
    if typeof(spec) == "Color3" then return spec, 1 end
    if type(spec) ~= "string" then return nil end
    local s = U.trim(spec)
    if s == "" then return nil end

    if s:sub(1, 1) == "#" then
        local c, a = U.parseHex(s)
        if c then return c, a end
    end

    local alias, mul = s:match("^@([^|]+)|([%d%.]+)$")
    if alias then
        local c, a = Theme.resolve(app, "@" .. alias, depth + 1)
        if c then return c, (a or 1) * (tonumber(mul) or 1) end
        return nil
    end

    if s:sub(1, 1) == "@" then
        local name = s:sub(2)
        local role = ACCENT_ROLE_KEYS[name]
        if role then
            local shades = app and app.accentShades or Theme.shades(DEFAULT_ACCENT)
            return shades[role], 1
        end
        local raw
        if app then
            raw = app:TokenRaw(name)
        else
            raw = TOKENS_D[name]
        end
        if raw ~= nil then
            if raw == "Transparent" then return Color3.new(0, 0, 0), 0 end
            if raw == s then return nil end
            return Theme.resolve(app, raw, depth + 1)
        end
        return nil
    end

    local named = U.NAMED_COLORS[s:lower()]
    if named then
        return Theme.resolve(app, named, depth + 1)
    end

    -- convenience: raw token name without @
    local raw
    if app then raw = app:TokenRaw(s) else raw = TOKENS_D[s] end
    if raw ~= nil and raw ~= s then
        if raw == "Transparent" then return Color3.new(0, 0, 0), 0 end
        return Theme.resolve(app, raw, depth + 1)
    end
    return nil
end


--==========================================================================
-- Xaml : XML / XAML subset parser + markup extension parser
--==========================================================================
local Xaml = {}

local function decodeEntities(s)
    if not s or not s:find("&", 1, true) then return s end
    s = s:gsub("&#[xX]([0-9a-fA-F]+);", function(h)
        local cp = tonumber(h, 16)
        if cp and cp > 0 and cp <= 0x10FFFF then
            local ok, ch = pcall(utf8.char, cp)
            if ok then return ch end
        end
        return ""
    end)
    s = s:gsub("&#(%d+);", function(d)
        local cp = tonumber(d)
        if cp and cp > 0 and cp <= 0x10FFFF then
            local ok, ch = pcall(utf8.char, cp)
            if ok then return ch end
        end
        return ""
    end)
    s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
         :gsub("&apos;", "'"):gsub("&nbsp;", " ")
    -- &amp; last so &amp;lt; stays "&lt;"
    s = s:gsub("&amp;", "&")
    return s
end
Xaml.decodeEntities = decodeEntities

local function stripPrefix(name)
    local p, rest = name:match("^([%w_%-]+):(.+)$")
    if p then return rest, p end
    return name, nil
end

function Xaml.parse(src)
    if type(src) ~= "string" then return nil, "XAML source must be a string" end
    -- strip UTF-8 BOM
    if src:sub(1, 3) == "\239\187\191" then src = src:sub(4) end
    local n = #src
    local i = 1
    local line = 1
    local stack = {}
    local roots = {}
    local root = nil

    local function addNode(node)
        if #stack > 0 then
            local p = stack[#stack]
            p.children[#p.children + 1] = node
        else
            roots[#roots + 1] = node
            if not root then root = node end
        end
    end

    local function countLines(str, from, to)
        local _, cnt = str:sub(from, to):gsub("\n", "")
        return cnt
    end

    while i <= n do
        local lt = src:find("<", i, true)
        if not lt then
            local text = src:sub(i)
            if #stack > 0 and text:match("%S") then
                addNode({ text = decodeEntities(text) })
            end
            break
        end
        if lt > i then
            local text = src:sub(i, lt - 1)
            if #stack > 0 then
                local has = text:match("%S") ~= nil
                -- keep whitespace-only nodes when they might separate inline text
                if has then
                    addNode({ text = decodeEntities(text) })
                end
            end
            line = line + countLines(src, i, lt - 1)
        end
        -- comment
        if src:sub(lt, lt + 3) == "<!--" then
            local e = src:find("-->", lt + 4, true)
            if not e then return nil, "Unterminated XML comment near line " .. line end
            line = line + countLines(src, lt, e + 2)
            i = e + 3
        elseif src:sub(lt, lt + 8) == "<![CDATA[" then
            local e = src:find("]]>", lt + 9, true)
            if not e then return nil, "Unterminated CDATA near line " .. line end
            local text = src:sub(lt + 9, e - 1)
            if #stack > 0 then addNode({ text = text }) end
            line = line + countLines(src, lt, e + 2)
            i = e + 3
        elseif src:sub(lt, lt + 1) == "<?" then
            local e = src:find("?>", lt + 2, true)
            if not e then return nil, "Unterminated processing instruction near line " .. line end
            line = line + countLines(src, lt, e + 1)
            i = e + 2
        elseif src:sub(lt, lt + 1) == "<!" then
            -- DOCTYPE or similar: skip nesting-aware to '>'
            local j = lt + 2
            local depth = 0
            local inQ = nil
            while j <= n do
                local ch = src:sub(j, j)
                if inQ then
                    if ch == inQ then inQ = nil end
                elseif ch == '"' or ch == "'" then
                    inQ = ch
                elseif ch == "<" then
                    depth = depth + 1
                elseif ch == ">" then
                    if depth == 0 then break end
                    depth = depth - 1
                end
                j = j + 1
            end
            line = line + countLines(src, lt, j)
            i = j + 1
        elseif src:sub(lt, lt + 1) == "</" then
            local gt = src:find(">", lt + 2, true)
            if not gt then return nil, "Unterminated closing tag near line " .. line end
            local rawName = U.trim(src:sub(lt + 2, gt - 1))
            local localName = stripPrefix(rawName)
            local top = stack[#stack]
            if not top then
                return nil, "Unexpected closing tag </" .. rawName .. "> near line " .. line
            end
            if top.rawTag ~= rawName and top.tag ~= localName then
                return nil, string.format("Mismatched closing tag </%s> near line %d (expected </%s>)", rawName, line, top.rawTag)
            end
            stack[#stack] = nil
            line = line + countLines(src, lt, gt)
            i = gt + 1
        else
            -- opening tag
            local j = lt + 1
            local nameStart = j
            while j <= n do
                local ch = src:sub(j, j)
                if ch:match("[%w_%-%.:]") then j = j + 1 else break end
            end
            local rawName = src:sub(nameStart, j - 1)
            if rawName == "" then
                return nil, "Invalid tag near line " .. line
            end
            local node = {
                rawTag = rawName,
                tag = stripPrefix(rawName),
                attrs = {},
                attrMap = {},
                children = {},
                line = line,
            }
            local selfClose = false
            while j <= n do
                -- skip whitespace
                while j <= n and src:sub(j, j):match("%s") do
                    if src:sub(j, j) == "\n" then line = line + 1 end
                    j = j + 1
                end
                if j > n then
                    return nil, "Unterminated tag <" .. rawName .. ">"
                end
                local ch = src:sub(j, j)
                if ch == ">" then
                    j = j + 1
                    break
                elseif ch == "/" and src:sub(j + 1, j + 1) == ">" then
                    selfClose = true
                    j = j + 2
                    break
                else
                    local aStart = j
                    while j <= n do
                        local c = src:sub(j, j)
                        if c:match("[%w_%-%.:]") then j = j + 1 else break end
                    end
                    local aName = src:sub(aStart, j - 1)
                    if aName == "" then
                        return nil, string.format("Malformed attribute in <%s> near line %d", rawName, line)
                    end
                    while j <= n and src:sub(j, j):match("%s") do
                        if src:sub(j, j) == "\n" then line = line + 1 end
                        j = j + 1
                    end
                    local aValue = ""
                    if src:sub(j, j) == "=" then
                        j = j + 1
                        while j <= n and src:sub(j, j):match("%s") do
                            if src:sub(j, j) == "\n" then line = line + 1 end
                            j = j + 1
                        end
                        local q = src:sub(j, j)
                        if q == '"' or q == "'" then
                            local e = src:find(q, j + 1, true)
                            if not e then
                                return nil, string.format("Unterminated attribute value for %s near line %d", aName, line)
                            end
                            aValue = src:sub(j + 1, e - 1)
                            line = line + countLines(src, j, e)
                            j = e + 1
                        else
                            local vStart = j
                            while j <= n and not src:sub(j, j):match("[%s>]") do j = j + 1 end
                            aValue = src:sub(vStart, j - 1)
                        end
                    end
                    aValue = decodeEntities(aValue)
                    node.attrs[#node.attrs + 1] = { name = aName, value = aValue }
                    node.attrMap[aName] = aValue
                end
            end
            -- Normalize x: attribute prefixes to lowercase 'x:'
            for _, a in ipairs(node.attrs) do
                local p, rest = a.name:match("^([Xx]):(.+)$")
                if p then
                    a.name = "x:" .. rest
                    node.attrMap["x:" .. rest] = a.value
                end
            end
            addNode(node)
            if not selfClose then
                stack[#stack + 1] = node
            end
            i = j
        end
    end

    if #stack > 0 then
        return nil, "Unclosed tag <" .. stack[#stack].rawTag .. "> (opened near line " .. stack[#stack].line .. ")"
    end
    if #roots == 0 then
        return nil, "XAML source contains no root element"
    end
    return { roots = roots, root = root }
end

-- Normalize collected text children of a node into a single trimmed string.
function Xaml.textOf(node)
    if not node or not node.children then return nil end
    local parts = {}
    for _, ch in ipairs(node.children) do
        if ch.text then
            parts[#parts + 1] = ch.text
        end
    end
    if #parts == 0 then return nil end
    local s = table.concat(parts, " ")
    s = s:gsub("%s+", " ")
    s = U.trim(s)
    if s == "" then return nil end
    return s
end

-- Parse a markup extension such as "{Binding Path=Name, Mode=TwoWay}".
-- Returns { __me = true, name = "binding", pos = { ... }, named = { ... } }
-- or nil when the string is not a markup extension.  "{}literal" escapes.
function Xaml.parseMarkup(raw)
    if type(raw) ~= "string" then return nil end
    local s = U.trim(raw)
    if s:sub(1, 2) == "{}" then
        return s:sub(3)
    end
    if s:sub(1, 1) ~= "{" or s:sub(-1) ~= "}" then return nil end
    local inner = s:sub(2, -2)
    local i = 1
    local n = #inner
    while i <= n and inner:sub(i, i):match("%s") do i = i + 1 end
    local nameStart = i
    while i <= n and not inner:sub(i, i):match("[%s,]") do i = i + 1 end
    local name = inner:sub(nameStart, i - 1)
    if name == "" then return nil end
    local lname = name:lower():gsub("^x:", "")
    local rest = inner:sub(i)

    -- split rest by commas at depth 0 (outside quotes / braces)
    local parts = {}
    local buf = {}
    local depth = 0
    local quote = nil
    for k = 1, #rest do
        local ch = rest:sub(k, k)
        if quote then
            buf[#buf + 1] = ch
            if ch == quote then quote = nil end
        elseif ch == '"' or ch == "'" then
            quote = ch
            buf[#buf + 1] = ch
        elseif ch == "{" then
            depth = depth + 1
            buf[#buf + 1] = ch
        elseif ch == "}" then
            depth = depth - 1
            buf[#buf + 1] = ch
        elseif ch == "," and depth == 0 then
            parts[#parts + 1] = table.concat(buf)
            buf = {}
        else
            buf[#buf + 1] = ch
        end
    end
    local tail = table.concat(buf)
    if U.trim(tail) ~= "" or #parts > 0 then
        parts[#parts + 1] = tail
    end

    local me = { __me = true, name = lname, raw = s, pos = {}, named = {} }
    local function parseArgValue(v)
        local t = U.trim(v)
        if #t >= 2 and ((t:sub(1, 1) == '"' and t:sub(-1) == '"') or (t:sub(1, 1) == "'" and t:sub(-1) == "'")) then
            return t:sub(2, -2)
        end
        if t:sub(1, 1) == "{" and t:sub(-1) == "}" then
            local nested = Xaml.parseMarkup(t)
            if nested ~= nil then return nested end
        end
        return t
    end
    for _, part in ipairs(parts) do
        local t = U.trim(part)
        if t ~= "" then
            -- named argument: Key=Value where '=' is at depth 0 before any quote
            local eqPos = nil
            local d, qd = 0, nil
            for k = 1, #t do
                local ch = t:sub(k, k)
                if qd then
                    if ch == qd then qd = nil end
                elseif ch == '"' or ch == "'" then
                    qd = ch
                elseif ch == "{" then
                    d = d + 1
                elseif ch == "}" then
                    d = d - 1
                elseif ch == "=" and d == 0 then
                    eqPos = k
                    break
                end
            end
            if eqPos then
                local key = U.trim(t:sub(1, eqPos - 1))
                local val = parseArgValue(t:sub(eqPos + 1))
                me.named[key] = val
                -- case-insensitive fallback lookup
                me.named[key:lower()] = val
            else
                me.pos[#me.pos + 1] = parseArgValue(t)
            end
        end
    end
    return me
end


--==========================================================================
-- Icons : vector-painted Fluent icon set (no external assets required)
--==========================================================================
local Icons = {}

local function ipart(parent, cx, cy, w, h, rot, brush)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromOffset(U.round(cx), U.round(cy))
    f.Size = UDim2.fromOffset(math.max(1, U.round(w)), math.max(1, U.round(h)))
    f.Rotation = rot or 0
    f.BackgroundColor3 = brush.color
    f.BackgroundTransparency = 1 - U.clamp(brush.alpha or 1, 0, 1)
    f.BorderSizePixel = 0
    f.ZIndex = 2
    f.Parent = parent
    return f
end

local function ibar(parent, s, fx, fy, fw, fh, rot, brush)
    return ipart(parent, fx * s, fy * s, fw * s, fh * s, rot or 0, brush)
end

local function idot(parent, s, fx, fy, fd, brush, z)
    local f = ipart(parent, fx * s, fy * s, fd * s, fd * s, 0, brush)
    if z then f.ZIndex = z end
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = f
    return f
end

local function iring(parent, s, fx, fy, fd, stroke, brush, z)
    local f = ipart(parent, fx * s, fy * s, fd * s, fd * s, 0, { color = brush.color, alpha = 0 })
    if z then f.ZIndex = z end
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = f
    local st = Instance.new("UIStroke")
    st.Color = brush.color
    st.Transparency = 1 - U.clamp(brush.alpha or 1, 0, 1)
    st.Thickness = stroke * s
    st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    st.Parent = f
    return f
end

local function ioutline(parent, s, fx, fy, fw, fh, stroke, brush, radius)
    local f = ipart(parent, fx * s, fy * s, fw * s, fh * s, 0, { color = brush.color, alpha = 0 })
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, math.max(0, (radius or 0) * s))
    c.Parent = f
    local st = Instance.new("UIStroke")
    st.Color = brush.color
    st.Transparency = 1 - U.clamp(brush.alpha or 1, 0, 1)
    st.Thickness = math.max(1, stroke * s)
    st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    st.Parent = f
    return f
end

local function solidRect(parent, s, fx, fy, fw, fh, brush, radius, z)
    local f = ipart(parent, fx * s, fy * s, fw * s, fh * s, 0, brush)
    if radius and radius > 0 then
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, math.max(1, radius * s))
        c.Parent = f
    end
    if z then f.ZIndex = z end
    return f
end

local DRAW = {}

DRAW.menu = function(p, s, b)
    for _, y in ipairs({ 0.22, 0.5, 0.78 }) do
        ibar(p, s, 0.5, y, 0.74, 0.13, 0, b)
    end
end
DRAW.hamburger = DRAW.menu
DRAW.globalnavbutton = DRAW.menu

local function chevron(p, s, b, dir)
    local t = 0.13
    local l = 0.46
    if dir == "down" then
        ibar(p, s, 0.35, 0.53, l, t, 45, b); ibar(p, s, 0.65, 0.53, l, t, -45, b)
    elseif dir == "up" then
        ibar(p, s, 0.35, 0.47, l, t, -45, b); ibar(p, s, 0.65, 0.47, l, t, 45, b)
    elseif dir == "right" then
        ibar(p, s, 0.53, 0.35, l, t, 45, b); ibar(p, s, 0.53, 0.65, l, t, -45, b)
    else
        ibar(p, s, 0.47, 0.35, l, t, -45, b); ibar(p, s, 0.47, 0.65, l, t, 45, b)
    end
end
DRAW.chevron = function(p, s, b) chevron(p, s, b, "down") end
DRAW.chevrondown = function(p, s, b) chevron(p, s, b, "down") end
DRAW.chevronup = function(p, s, b) chevron(p, s, b, "up") end
DRAW.chevronright = function(p, s, b) chevron(p, s, b, "right") end
DRAW.chevronleft = function(p, s, b) chevron(p, s, b, "left") end

DRAW.checkmark = function(p, s, b)
    ibar(p, s, 0.28, 0.64, 0.35, 0.13, 45, b)
    ibar(p, s, 0.63, 0.5, 0.7, 0.13, -48, b)
end
DRAW.check = DRAW.checkmark
DRAW.checkmarkcircle = DRAW.checkmark
DRAW.indeterminate = function(p, s, b)
    ibar(p, s, 0.5, 0.5, 0.64, 0.14, 0, b)
end

DRAW.add = function(p, s, b)
    ibar(p, s, 0.5, 0.5, 0.72, 0.13, 0, b)
    ibar(p, s, 0.5, 0.5, 0.13, 0.72, 0, b)
end
DRAW.plus = DRAW.add

DRAW.cancel = function(p, s, b)
    ibar(p, s, 0.5, 0.5, 0.76, 0.12, 45, b)
    ibar(p, s, 0.5, 0.5, 0.76, 0.12, -45, b)
end
DRAW.close = DRAW.cancel
DRAW.chromeclose = DRAW.cancel
DRAW.error = function(p, s, b)
    ibar(p, s, 0.5, 0.5, 0.6, 0.13, 45, b)
    ibar(p, s, 0.5, 0.5, 0.6, 0.13, -45, b)
end

DRAW.search = function(p, s, b)
    iring(p, s, 0.42, 0.42, 0.52, 0.12, b)
    ibar(p, s, 0.73, 0.73, 0.34, 0.13, 45, b)
end

DRAW.settings = function(p, s, b)
    iring(p, s, 0.5, 0.5, 0.48, 0.125, b)
    for k = 0, 7 do
        local ang = k * math.pi / 4
        local cx = 0.5 + math.cos(ang) * 0.36
        local cy = 0.5 + math.sin(ang) * 0.36
        ibar(p, s, cx, cy, 0.22, 0.13, k * 45, b)
    end
end
DRAW.setting = DRAW.settings
DRAW.gear = DRAW.settings

DRAW.info = function(p, s, b)
    idot(p, s, 0.5, 0.26, 0.15, b)
    ibar(p, s, 0.5, 0.6, 0.15, 0.4, 0, b)
end
DRAW.info_glyph = DRAW.info
DRAW.warning = function(p, s, b)
    ibar(p, s, 0.5, 0.4, 0.15, 0.44, 0, b)
    idot(p, s, 0.5, 0.76, 0.15, b)
end
DRAW.warning_glyph = DRAW.warning
DRAW.success_glyph = function(p, s, b)
    ibar(p, s, 0.28, 0.66, 0.34, 0.14, 45, b)
    ibar(p, s, 0.64, 0.5, 0.62, 0.14, -48, b)
end
DRAW.error_glyph = function(p, s, b)
    ibar(p, s, 0.5, 0.5, 0.56, 0.14, 45, b)
    ibar(p, s, 0.5, 0.5, 0.56, 0.14, -45, b)
end

DRAW.home = function(p, s, b)
    ibar(p, s, 0.29, 0.33, 0.56, 0.11, -45, b)
    ibar(p, s, 0.71, 0.33, 0.56, 0.11, 45, b)
    ibar(p, s, 0.25, 0.64, 0.11, 0.36, 0, b)
    ibar(p, s, 0.75, 0.64, 0.11, 0.36, 0, b)
    ibar(p, s, 0.5, 0.82, 0.61, 0.11, 0, b)
    ibar(p, s, 0.5, 0.68, 0.16, 0.3, 0, b)
end

DRAW.person = function(p, s, b)
    idot(p, s, 0.5, 0.3, 0.3, b)
    solidRect(p, s, 0.5, 0.73, 0.58, 0.3, b, 0.14)
end
DRAW.contact = DRAW.person

DRAW.folder = function(p, s, b)
    solidRect(p, s, 0.34, 0.24, 0.34, 0.12, b, 0.03)
    ioutline(p, s, 0.5, 0.56, 0.78, 0.5, 0.095, b, 0.06)
end

DRAW.delete = function(p, s, b)
    ibar(p, s, 0.5, 0.15, 0.26, 0.1, 0, b)
    ibar(p, s, 0.5, 0.22, 0.56, 0.1, 0, b)
    ioutline(p, s, 0.5, 0.61, 0.54, 0.56, 0.095, b, 0.06)
    ibar(p, s, 0.42, 0.62, 0.09, 0.3, 0, b)
    ibar(p, s, 0.58, 0.62, 0.09, 0.3, 0, b)
end
DRAW.trash = DRAW.delete

DRAW.edit = function(p, s, b)
    ibar(p, s, 0.5, 0.47, 0.72, 0.16, -45, b)
    solidRect(p, s, 0.17, 0.83, 0.16, 0.16, b, 0.02)
end

DRAW.more = function(p, s, b)
    idot(p, s, 0.22, 0.5, 0.13, b)
    idot(p, s, 0.5, 0.5, 0.13, b)
    idot(p, s, 0.78, 0.5, 0.13, b)
end
DRAW.morehoriz = DRAW.more
DRAW.morevert = function(p, s, b)
    idot(p, s, 0.5, 0.22, 0.13, b)
    idot(p, s, 0.5, 0.5, 0.13, b)
    idot(p, s, 0.5, 0.78, 0.13, b)
end

DRAW.lock = function(p, s, b)
    iring(p, s, 0.5, 0.38, 0.4, 0.105, b, 2)
    solidRect(p, s, 0.5, 0.65, 0.62, 0.44, b, 0.08, 3)
    idot(p, s, 0.5, 0.65, 0.12, { color = Color3.new(0, 0, 0), alpha = 0.45 }, 4)
end

DRAW.document = function(p, s, b)
    ioutline(p, s, 0.5, 0.5, 0.6, 0.78, 0.095, b, 0.05)
    ibar(p, s, 0.5, 0.38, 0.32, 0.085, 0, b)
    ibar(p, s, 0.5, 0.54, 0.32, 0.085, 0, b)
    ibar(p, s, 0.44, 0.7, 0.2, 0.085, 0, b)
end

DRAW.globe = function(p, s, b)
    iring(p, s, 0.5, 0.5, 0.72, 0.09, b)
    ibar(p, s, 0.5, 0.5, 0.66, 0.085, 0, b)
    iring(p, s, 0.5, 0.5, 0.3, 0.085, b)
end

DRAW.palette = function(p, s, b)
    iring(p, s, 0.5, 0.5, 0.72, 0.095, b)
    idot(p, s, 0.34, 0.4, 0.12, b)
    idot(p, s, 0.58, 0.32, 0.12, b)
    idot(p, s, 0.68, 0.56, 0.12, b)
    idot(p, s, 0.42, 0.68, 0.12, b)
end
DRAW.color = DRAW.palette

DRAW.refresh = function(p, s, b)
    -- two arcs approximated with chevron heads
    iring(p, s, 0.5, 0.5, 0.62, 0.1, b)
    ibar(p, s, 0.72, 0.2, 0.24, 0.1, 45, b)
    ibar(p, s, 0.82, 0.3, 0.24, 0.1, -45, b)
end

DRAW.play = function(p, s, b)
    ibar(p, s, 0.36, 0.5, 0.62, 0.13, -60, b)
    ibar(p, s, 0.36, 0.5, 0.62, 0.13, 60, b)
    ibar(p, s, 0.66, 0.5, 0.56, 0.13, 0, b)
end
DRAW.pause = function(p, s, b)
    ibar(p, s, 0.34, 0.5, 0.13, 0.62, 0, b)
    ibar(p, s, 0.66, 0.5, 0.13, 0.62, 0, b)
end

DRAW.save = function(p, s, b)
    ioutline(p, s, 0.5, 0.5, 0.72, 0.72, 0.095, b, 0.07)
    solidRect(p, s, 0.5, 0.36, 0.4, 0.24, b, 0.02)
    solidRect(p, s, 0.5, 0.68, 0.44, 0.24, b, 0.02)
end

DRAW.copy = function(p, s, b)
    ioutline(p, s, 0.42, 0.42, 0.5, 0.56, 0.095, b, 0.05)
    ioutline(p, s, 0.6, 0.6, 0.5, 0.56, 0.095, b, 0.05)
end

-- Map Segoe Fluent / MDL2 glyph codes to painter names
local CODES = {
    [0xE700] = "menu", [0xE70D] = "chevronDown", [0xE70E] = "chevronUp",
    [0xE76B] = "chevronRight", [0xE76C] = "chevronLeft", [0xE710] = "add",
    [0xE711] = "cancel", [0xE8BB] = "cancel", [0xE713] = "settings",
    [0xE721] = "search", [0xE72C] = "refresh", [0xE74D] = "delete",
    [0xE74E] = "save", [0xE70F] = "edit", [0xE8B7] = "folder", [0xE77B] = "person",
    [0xE72E] = "lock", [0xE80F] = "home", [0xE712] = "more", [0xE10C] = "more",
    [0xE73E] = "checkmark", [0xE8FB] = "checkmark", [0xE7BA] = "warning",
    [0xE783] = "error", [0xE946] = "info", [0xE8A5] = "document",
    [0xE774] = "globe", [0xE790] = "color", [0xE768] = "play", [0xE769] = "pause",
    [0xE8C8] = "copy", [0xE8FD] = "pause",
}
Icons.CODES = CODES

local FALLBACK_TEXT = {
    star = "\u{2605}", starfilled = "\u{2605}", favorite = "\u{2605}",
    heart = "\u{2665}", addfriend = "\u{2795}", share = "\u{2197}",
    up = "\u{2191}", down = "\u{2193}", back = "\u{2190}", forward = "\u{2192}",
    sync = "\u{21BB}", undo = "\u{21B6}", redo = "\u{21B7}",
}
Icons.FALLBACK_TEXT = FALLBACK_TEXT

-- WinUI Symbol enum names (SymbolIcon Symbol="...") -> painter / fallback key
local SYMBOLS = {
    accept = "checkmark", completed = "checkmark", checkmarkcircle = "checkmark",
    remove = "indeterminate",
    clear = "cancel", close = "cancel", chromeclose = "cancel",
    setting = "settings", settings = "settings", gear = "settings", config = "settings",
    contact = "person", contactinfo = "person", people = "person", person = "person",
    addfriend = "person", blockcontact = "person",
    openfolder = "folder", newfolder = "folder",
    openfile = "document", openlocal = "document", page = "document", pages = "document", page2 = "document",
    rename = "edit", trash = "delete",
    pause = "pause", stop = "pause",
    zoom = "search", zoomin = "search", zoomout = "search",
    world = "globe", map = "globe", mappin = "globe",
    palette = "color", color = "color",
    errorbadge = "error", important = "warning",
    help = "info",
    hamburger = "menu", globalnavbutton = "menu", list = "menu",
    find = "search", save = "save", add = "add", refresh = "refresh",
    upload = "up", download = "down",
    favoritestar = "star", favoritestarfill = "star", solidstar = "star", outlinestar = "star",
    morevert = "morevert",
}
Icons.SYMBOLS = SYMBOLS

local function normalizeGlyph(glyph)
    if type(glyph) == "number" then
        return CODES[glyph] or ""
    end
    local s = U.trim(glyph or "")
    if s == "" then return "" end
    local code = tonumber(s:match("^[Ee]([0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])$") or "", 16)
    if not code and #s == 1 then
        local b = s:byte()
        if b and b >= 0xE000 and b <= 0xF8FF then code = b end
    end
    if not code and utf8.len(s) == 1 then
        local cp = utf8.codepoint(s)
        if cp >= 0xE000 and cp <= 0xF8FF then code = cp end
    end
    if code and CODES[code] then return CODES[code] end
    local sk = s:lower():gsub("[%s_%-]", "")
    if SYMBOLS[sk] then return SYMBOLS[sk] end
    return s
end
Icons.normalizeGlyph = normalizeGlyph

-- Paint an icon into `parent` (a Frame) at size s, with resolved brush.
-- Returns true if painted, false if caller should fall back to text glyph.
function Icons.paint(parent, glyph, s, brush)
    for _, ch in ipairs(parent:GetChildren()) do
        if ch:IsA("GuiObject") then ch:Destroy() end
    end
    s = math.max(4, U.round(s))
    local name = normalizeGlyph(glyph)
    local key = name:lower():gsub("[%s_%-]", "")
    local fn = DRAW[key]
    if fn then
        fn(parent, s, brush)
        return true
    end
    local txt = FALLBACK_TEXT[key]
    if txt then
        local lbl = Instance.new("TextLabel")
        lbl.Name = "GlyphText"
        lbl.BackgroundTransparency = 1
        lbl.BorderSizePixel = 0
        lbl.Size = UDim2.fromScale(1, 1)
        lbl.Position = UDim2.fromOffset(0, 0)
        lbl.Text = txt
        lbl.FontFace = U.uiFont("SemiBold", false)
        lbl.TextSize = math.max(8, math.floor(s * 0.92))
        lbl.TextScaled = false
        lbl.TextColor3 = brush.color
        lbl.TextTransparency = 1 - U.clamp(brush.alpha or 1, 0, 1)
        lbl.TextXAlignment = Enum.TextXAlignment.Center
        lbl.TextYAlignment = Enum.TextYAlignment.Center
        lbl.ZIndex = 2
        lbl.Active = false
        lbl.Parent = parent
        return true
    end
    return false, name
end

-- Paint icon as a filled status circle + glyph (InfoBar style).
function Icons.paintStatus(parent, glyph, s, bgBrush, fgBrush)
    for _, ch in ipairs(parent:GetChildren()) do
        if ch:IsA("GuiObject") then ch:Destroy() end
    end
    s = math.max(8, U.round(s))
    local circle = ipart(parent, s / 2, s / 2, s, s, 0, bgBrush)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = circle
    local key = tostring(glyph):lower()
    local fn = DRAW[key]
    if fn then
        local sub = Instance.new("Frame")
        sub.BackgroundTransparency = 1
        sub.BorderSizePixel = 0
        sub.Position = UDim2.fromOffset(U.round(s * 0.2), U.round(s * 0.2))
        sub.Size = UDim2.fromOffset(U.round(s * 0.6), U.round(s * 0.6))
        sub.ZIndex = 3
        sub.Parent = parent
        fn(sub, s * 0.6, fgBrush)
    end
end


--==========================================================================
-- Core : element model, properties, brushes, boxes, text, layout engine
--==========================================================================
local Core = {}
local Types = {}
local App = {}
local Loader = {}
-- Forward declaration: filled in by the Anim section (p3d) so Core helpers
-- can call into the animation layer.
local Anim = {}

Core.ELF = "__winuiElement"

Core.ALIASES = {
    ["grid.row"] = "GridRow",
    ["grid.column"] = "GridColumn",
    ["grid.rowspan"] = "GridRowSpan",
    ["grid.columnspan"] = "GridColumnSpan",
    ["canvas.left"] = "CanvasLeft",
    ["canvas.top"] = "CanvasTop",
    ["canvas.zindex"] = "CanvasZIndex",
    ["tooltipservice.tooltip"] = "ToolTip",
    ["x:name"] = "Name",
    ["x:key"] = "x:Key",
    ["x:class"] = "x:Class",
    ["x:uid"] = "x:Uid",
    ["x:fieldmodifier"] = "x:FieldModifier",
}

function Core.canonName(name)
    if type(name) ~= "string" then return name end
    local a = Core.ALIASES[name:lower()]
    if a then return a end
    return name
end

function Core.warn(el, key, msg)
    if el and el.app and el.app.Warn then el.app:Warn(key, msg) end
end

-- ---- brushes / boxes -----------------------------------------------------

-- RadialGradientBrush spec produced by the loader:
--   { __brush = "radial", kind = "radial", center = {x,y}, origin = {x,y},
--     radiusX, radiusY, mappingMode = "relativetoboundingbox" | "absolute",
--     spreadMethod = "pad" | "reflect" | "repeat",
--     stops = { { offset, color }, ... } }
-- Stop colors stay raw (hex / @ThemeToken strings) so theme switches re-resolve
-- them live.

function Core.isRadialBrush(spec)
    return type(spec) == "table" and (spec.__brush == "radial" or spec.kind == "radial")
        and type(spec.stops) == "table"
end

-- Sample a radial brush at gradient parameter t (0 = focal origin, 1 = outer
-- ellipse edge).  Interpolates RGB and alpha between adjacent stops; returns
-- Color3, alpha or nil when the brush has no resolvable stops.
function Core.radialColorAt(el, spec, t)
    if not Core.isRadialBrush(spec) then return nil end
    local stops = spec.stops
    local n = #stops
    if n == 0 then return nil end
    t = tonumber(t) or 0
    local function resolve(stop)
        if stop.color == nil then return nil, 0 end
        local c, a = Core.brush(el, stop.color, nil)
        return c, a or 1
    end
    local function at(stop)
        local c, a = resolve(stop)
        if not c then return Color3.new(0, 0, 0), 0 end
        return c, a
    end
    local first, last = stops[1], stops[n]
    if n == 1 or t <= (tonumber(first.offset) or 0) then
        return at(first)
    end
    if t >= (tonumber(last.offset) or 1) then
        return at(last)
    end
    for i = 1, n - 1 do
        local a, b = stops[i], stops[i + 1]
        local oa, ob = tonumber(a.offset) or 0, tonumber(b.offset) or 1
        if t >= oa and t <= ob then
            local ca, aa = at(a)
            local cb, ab = at(b)
            local f = 0
            if ob > oa then f = (t - oa) / (ob - oa) end
            f = U.clamp(f, 0, 1)
            return Color3.new(
                ca.R + (cb.R - ca.R) * f,
                ca.G + (cb.G - ca.G) * f,
                ca.B + (cb.B - ca.B) * f), aa + (ab - aa) * f
        end
    end
    return at(last)
end

-- Resolve a brush spec against the app's current theme.  Returns Color3, alpha
-- or nil when the spec is unknown / transparent.  Radial gradient specs are
-- sampled at their midpoint so solid-brush callers (text foreground, borders,
-- Path fill) get a representative color.
function Core.brush(el, spec, fallbackSpec)
    if spec == nil or spec == "" then spec = fallbackSpec end
    if spec == nil then return nil end
    local app = el and el.app or nil
    if typeof(spec) == "Color3" then return spec, 1 end
    if type(spec) == "table" then
        if spec.Color3 then return spec.Color3, spec.Alpha or 1 end
        if spec.Color then return Core.brush(el, spec.Color, nil) end
        if spec.spec then return Core.brush(el, spec.spec, nil) end
        if Core.isRadialBrush(spec) then return Core.radialColorAt(el, spec, 0.5) end
        return nil
    end
    if type(spec) ~= "string" then return nil end
    local c, a = Theme.resolve(app, spec)
    if c then return c, a or 1 end
    if spec:sub(1, 1) == "@" or spec:find("^[A-Z][%w]+$") then
        Core.warn(el, "brush:" .. spec, "Unknown brush or token: " .. tostring(spec))
    end
    return nil
end

-- Classify a brush spec into { kind = "solid", color, alpha } or
-- { kind = "radial", spec } (nil when unknown / empty).
function Core.resolveBrush(el, spec, fallbackSpec)
    if spec == nil or spec == "" then spec = fallbackSpec end
    if spec == nil then return nil end
    if Core.isRadialBrush(spec) then
        return { kind = "radial", spec = spec }
    end
    local c, a = Core.brush(el, spec, nil)
    if c then return { kind = "solid", color = c, alpha = a or 1 } end
    return nil
end

-- Per-element radial brush runtime state: { spec, role, center, origin }.
-- center/origin are reset from the spec only when the brush spec or role
-- changes, so a running GradientOrigin / Center animation survives control
-- apply passes and RefreshAll.
function Core.syncRadialRuntime(el, bgDesc, brDesc)
    local desc, role = nil, nil
    if bgDesc and bgDesc.kind == "radial" then
        desc, role = bgDesc.spec, "background"
    elseif brDesc and brDesc.kind == "radial" then
        desc, role = brDesc.spec, "border"
    end
    if not desc then
        -- Neither background nor border is a radial brush any more.  Drop a
        -- stale background binding so relayout / RefreshAll passes do not
        -- repaint a gradient over the solid fill.
        local rt = el._radial
        if rt and rt.role == "background" then
            rt.spec = nil
            rt.role = nil
            rt.center = nil
            rt.origin = nil
        end
        return rt
    end
    local rt = el._radial
    if not rt then
        rt = {}
        el._radial = rt
    end
    if rt.spec ~= desc or rt.role ~= role then
        rt.spec = desc
        rt.role = role
        local c = desc.center or {}
        local o = desc.origin or {}
        rt.center = { x = tonumber(c.x) or 0.5, y = tonumber(c.y) or 0.5 }
        rt.origin = { x = tonumber(o.x) or 0.5, y = tonumber(o.y) or 0.5 }
    end
    return rt
end

local RADIAL_RINGS = 16

-- Paint a radial brush into a clipped container inside el.box using 16
-- concentric filled ring frames ("Ring1" outermost .. "Ring16" innermost).
-- Relative coordinates map directly to scale UDim2s; absolute coordinates and
-- radii map to pixel offsets.  Non-square radii render as pill-shaped frames
-- (Roblox UICorner is circular), an approximation of an elliptical gradient.
function Core.paintRadialBrush(el, spec, rt)
    local box = el and el.box
    if not box then return end
    local layer = el._radialLayer
    if layer and layer.Parent ~= box then
        Core.clearRadialLayer(el)
        layer = nil
    end
    if not layer then
        layer = Instance.new("Frame")
        layer.Name = "RadialBrush"
        layer.BackgroundTransparency = 1
        layer.BorderSizePixel = 0
        layer.Active = false
        layer.Size = UDim2.fromScale(1, 1)
        layer.Position = UDim2.fromOffset(0, 0)
        layer.ClipsDescendants = true
        layer.ZIndex = 0
        layer.Parent = box
        local lc = Instance.new("UICorner")
        lc.CornerRadius = UDim.new(0, 0)
        lc.Parent = layer
        local base = Instance.new("Frame")
        base.Name = "Base"
        base.BorderSizePixel = 0
        base.Active = false
        base.Size = UDim2.fromScale(1, 1)
        base.Position = UDim2.fromOffset(0, 0)
        base.ZIndex = 0
        base.Parent = layer
        local rings = {}
        for i = 1, RADIAL_RINGS do
            local ring = Instance.new("Frame")
            ring.Name = "Ring" .. tostring(i)
            ring.BorderSizePixel = 0
            ring.Active = false
            ring.ZIndex = i
            ring.Parent = layer
            local rc = Instance.new("UICorner")
            rc.CornerRadius = UDim.new(0.5, 0)
            rc.Parent = ring
            rings[i] = ring
        end
        -- Roblox Instances cannot carry custom fields, so keep the part
        -- references in a plain Lua table next to the layer reference.
        el._radialLayer = layer
        el._radialParts = { corner = lc, base = base, rings = rings }
    end
    local parts = el._radialParts
    if parts and parts.corner and el.corner then
        parts.corner.CornerRadius = el.corner.CornerRadius
    end
    local mapping = tostring(spec.mappingMode or "relativetoboundingbox"):lower()
    local absolute = mapping:find("absolute", 1, true) ~= nil
    local center = (rt and rt.center) or spec.center or { x = 0.5, y = 0.5 }
    local origin = (rt and rt.origin) or spec.origin or { x = 0.5, y = 0.5 }
    local cx, cy = tonumber(center.x) or 0.5, tonumber(center.y) or 0.5
    local ox, oy = tonumber(origin.x) or 0.5, tonumber(origin.y) or 0.5
    local rx = tonumber(spec.radiusX) or 0.5
    local ry = tonumber(spec.radiusY) or 0.5
    if rx < 0 then rx = 0 end
    if ry < 0 then ry = 0 end
    local n = RADIAL_RINGS
    local rings = (parts and parts.rings) or {}
    for i = 1, n do
        local ring = rings[i]
        if ring then
            local t = (n - i) / (n - 1)
            local rcx = ox + (cx - ox) * t
            local rcy = oy + (cy - oy) * t
            local rrx = rx * t
            local rry = ry * t
            local c, a = Core.radialColorAt(el, spec, t)
            ring.BackgroundColor3 = c or Color3.new(0, 0, 0)
            ring.BackgroundTransparency = 1 - U.clamp(a or 0, 0, 1)
            if absolute then
                ring.Position = UDim2.fromOffset(rcx - rrx, rcy - rry)
                ring.Size = UDim2.fromOffset(rrx * 2, rry * 2)
            else
                ring.Position = UDim2.fromScale(rcx - rrx, rcy - rry)
                ring.Size = UDim2.fromScale(rrx * 2, rry * 2)
            end
        end
    end
    local base = parts and parts.base
    if base then
        local bc, ba = Core.radialColorAt(el, spec, 1)
        local spread = tostring(spec.spreadMethod or "pad"):lower()
        if spread == "pad" and bc then
            base.BackgroundColor3 = bc
            base.BackgroundTransparency = 1 - U.clamp(ba or 0, 0, 1)
        else
            base.BackgroundTransparency = 1
        end
    end
    layer.Visible = true
end

function Core.clearRadialLayer(el)
    local layer = el and el._radialLayer
    if layer then
        el._radialLayer = nil
        el._radialParts = nil
        pcall(function() layer:Destroy() end)
    end
end

-- Repaint the element's radial background layer after a runtime state change
-- (GradientOrigin / Center animation channels or a relayout).
function Core.refreshGradientBrush(el)
    if not el or el.destroyed then return end
    local rt = el._radial
    if not rt or not rt.spec or rt.role ~= "background" then return end
    if not el.root or not el.box then return end
    Core.paintRadialBrush(el, rt.spec, rt)
end

function Core.sizeOf(v)
    if v == nil then return nil end
    local n = U.toNumber(v, nil)
    if n == nil then return nil end
    if not U.isFinite(n) then return nil end
    return n
end

function Core.ensureEdges(el)
    if el.edges then return end
    local edges = {}
    for _, k in ipairs({ "T", "B", "L", "R" }) do
        local f = Instance.new("Frame")
        f.Name = "Edge" .. k
        f.BackgroundTransparency = 0
        f.BorderSizePixel = 0
        f.ZIndex = 3
        f.Active = false
        f.Parent = el.box
        edges[k] = f
    end
    el.edges = edges
end

function Core.positionEdges(el)
    local es = el.edgeSpec
    if not es or not el.edges then return end
    local w = U.round(el.w or 0)
    local h = U.round(el.h or 0)
    local t = es.t
    if w <= 0 or h <= 0 then
        local sz = el.root.Size
        w = math.floor(sz.X.Offset)
        h = math.floor(sz.Y.Offset)
    end
    local col = es.color
    local transp = 1 - U.clamp(es.alpha or 1, 0, 1)
    local edges = el.edges
    for _, k in ipairs({ "T", "B", "L", "R" }) do
        local f = edges[k]
        local thickness = t[({ T = "t", B = "b", L = "l", R = "r" })[k]]
        if thickness and thickness > 0 and col then
            f.Visible = true
            f.BackgroundColor3 = col
            f.BackgroundTransparency = transp
            local th = math.max(1, U.round(thickness))
            if k == "T" then
                f.Position = UDim2.fromOffset(0, 0); f.Size = UDim2.fromOffset(w, th)
            elseif k == "B" then
                f.Position = UDim2.fromOffset(0, h - th); f.Size = UDim2.fromOffset(w, th)
            elseif k == "L" then
                f.Position = UDim2.fromOffset(0, 0); f.Size = UDim2.fromOffset(th, h)
            else
                f.Position = UDim2.fromOffset(w - th, 0); f.Size = UDim2.fromOffset(th, h)
            end
        else
            f.Visible = false
        end
    end
end

-- Apply Background / BorderBrush / BorderThickness / CornerRadius to el.box.
-- Optional style defaults (bgSpec, brSpec, defRadius, defThick) are used when
-- the element's own properties are not set.
function Core.applyBox(el, bgSpec, brSpec, defRadius, defThick)
    local p = el.props
    local bgChoice = p.Background
    if bgChoice == nil then bgChoice = bgSpec end
    local brChoice = p.BorderBrush
    if brChoice == nil then brChoice = brSpec end
    local bgDesc = Core.resolveBrush(el, bgChoice, nil)
    local brDesc = Core.resolveBrush(el, brChoice, nil)
    local rt = Core.syncRadialRuntime(el, bgDesc, brDesc)

    local bgOv = Anim.getColorOverride and Anim.getColorOverride(el, "background") or nil
    local radialBg = false
    if bgDesc and bgDesc.kind == "radial" then
        if not bgOv then
            el.box.BackgroundTransparency = 1
            Core.paintRadialBrush(el, bgDesc.spec, rt)
            radialBg = true
        else
            -- A running ColorAnimation overrides the gradient with a solid fill.
            local _, ra = Core.radialColorAt(el, bgDesc.spec, 0.5)
            el.box.BackgroundColor3 = bgOv
            el.box.BackgroundTransparency = 1 - U.clamp(ra or 1, 0, 1)
        end
    end
    if not radialBg then
        Core.clearRadialLayer(el)
        if not (bgDesc and bgDesc.kind == "radial") then
            local bgC, bgA
            if bgDesc and bgDesc.kind == "solid" then bgC, bgA = bgDesc.color, bgDesc.alpha end
            if bgC and (bgA or 1) > 0 then
                el.box.BackgroundColor3 = bgOv or bgC
                el.box.BackgroundTransparency = 1 - U.clamp(bgA, 0, 1)
            else
                if bgOv then el.box.BackgroundColor3 = bgOv end
                el.box.BackgroundTransparency = 1
            end
        end
    end

    local def = el.def or {}
    local baseRadius = defRadius or def.radius or 0
    local radSpec = p.CornerRadius
    local rad = U.parseCorner(radSpec, baseRadius)
    local r = (radSpec ~= nil) and (rad.tl or 0) or baseRadius
    if el.corner then
        el.corner.CornerRadius = UDim.new(0, math.max(0, U.round(r * 2) / 2))
    end
    local radialParts = el._radialParts
    if el._radialLayer and radialParts and radialParts.corner and el.corner then
        radialParts.corner.CornerRadius = el.corner.CornerRadius
    end

    local bt = p.BorderThickness
    if bt == nil then
        if defThick ~= nil then
            bt = U.parseThickness(defThick, 0)
        elseif def.borderThickness ~= nil then
            bt = U.parseThickness(def.borderThickness, 0)
        else
            bt = { l = 0, t = 0, r = 0, b = 0 }
        end
    else
        bt = U.parseThickness(bt, 0)
    end
    local bbC, bbA
    if brDesc and brDesc.kind == "radial" then
        -- Radial border brushes are approximated with the midpoint color.
        bbC, bbA = Core.brush(el, brDesc.spec, nil)
    elseif brDesc and brDesc.kind == "solid" then
        bbC, bbA = brDesc.color, brDesc.alpha
    end
    local uniform = bt and bt.l == bt.t and bt.t == bt.r and bt.r == bt.b
    local hasBorder = bbC and (bbA or 1) > 0 and bt and (bt.l + bt.t + bt.r + bt.b) > 0
    if hasBorder and uniform and bt.l > 0 then
        if not el.stroke then
            local st = Instance.new("UIStroke")
            st.Name = "Border"
            st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            st.LineJoinMode = Enum.LineJoinMode.Round
            st.Parent = el.box
            el.stroke = st
        end
        el.stroke.Enabled = true
        el.stroke.Color = bbC
        el.stroke.Transparency = 1 - U.clamp(bbA, 0, 1)
        el.stroke.Thickness = math.max(1, bt.l)
        if el.edges and el.edgeSpec then
            el.edgeSpec = nil
            for _, k in ipairs({ "T", "B", "L", "R" }) do el.edges[k].Visible = false end
        end
        return
    end
    if el.stroke then el.stroke.Enabled = false end
    if hasBorder then
        Core.ensureEdges(el)
        el.edgeSpec = { t = bt, color = bbC, alpha = bbA }
        Core.positionEdges(el)
    else
        el.edgeSpec = nil
        if el.edges then
            for _, k in ipairs({ "T", "B", "L", "R" }) do el.edges[k].Visible = false end
        end
    end
end

-- ---- geometry objects / Path ---------------------------------------------

-- Geometry object (EllipseGeometry) shared by every Path whose Data points at
-- it.  center/radiusX/radiusY are plain data animated by the geometrycenterx /
-- geometrycentery channels; each attached Path registers itself in visuals so
-- Core.refreshGeometry can re-lay out all referencing shapes.
function Core.newGeometry(app, kind, center, radiusX, radiusY, name)
    local g = {
        __geometry = true,
        kind = kind or "EllipseGeometry",
        app = app,
        destroyed = false,
        name = name,
        center = {
            x = (center and tonumber(center.x)) or 0,
            y = (center and tonumber(center.y)) or 0,
        },
        radiusX = tonumber(radiusX) or 0,
        radiusY = tonumber(radiusY) or 0,
        visuals = {},
    }
    if name and name ~= "" and app and app.named then
        app.named[name] = g
    end
    return g
end

function Core.detachPathGeometry(el)
    if not el then return end
    local g = el._geom
    if type(g) == "table" and type(g.visuals) == "table" then
        for i = #g.visuals, 1, -1 do
            if g.visuals[i] == el then table.remove(g.visuals, i) end
        end
    end
    el._geom = nil
end

-- Position the Path's shape frame from its geometry's center / radii and apply
-- Fill / Stroke brushes.  EllipseGeometry renders as a UICorner(0.5) frame;
-- non-square radii produce a pill-shaped frame (documented approximation).
function Core.layoutPath(el)
    if not el or el.destroyed then return end
    local sh = el.shape
    local g = el._geom
    if not sh then return end
    if type(g) ~= "table" or not g.__geometry then
        sh.Visible = false
        return
    end
    local cx = (g.center and tonumber(g.center.x)) or 0
    local cy = (g.center and tonumber(g.center.y)) or 0
    local rx = tonumber(g.radiusX) or 0
    local ry = tonumber(g.radiusY) or 0
    if rx < 0 then rx = 0 end
    if ry < 0 then ry = 0 end
    sh.Visible = true
    sh.Position = UDim2.fromOffset(cx - rx, cy - ry)
    sh.Size = UDim2.fromOffset(rx * 2, ry * 2)

    local fill = Core.resolveBrush(el, el.props.Fill, nil)
    local fr, fa
    if fill and fill.kind == "radial" then
        fr, fa = Core.brush(el, fill.spec, nil)
    elseif fill and fill.kind == "solid" then
        fr, fa = fill.color, fill.alpha
    end
    if fr and (fa or 1) > 0 and rx > 0 and ry > 0 then
        sh.BackgroundColor3 = fr
        sh.BackgroundTransparency = 1 - U.clamp(fa or 1, 0, 1)
    else
        sh.BackgroundTransparency = 1
    end

    local strokeDesc = Core.resolveBrush(el, el.props.Stroke, nil)
    local sr, sa
    if strokeDesc and strokeDesc.kind == "radial" then
        sr, sa = Core.brush(el, strokeDesc.spec, nil)
    elseif strokeDesc and strokeDesc.kind == "solid" then
        sr, sa = strokeDesc.color, strokeDesc.alpha
    end
    local sth = Core.sizeOf(el.props.StrokeThickness) or 0
    if sr and (sa or 1) > 0 and sth > 0 then
        if not el.pathStroke then
            local st = Instance.new("UIStroke")
            st.Name = "PathStroke"
            st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            st.LineJoinMode = Enum.LineJoinMode.Round
            st.Parent = sh
            el.pathStroke = st
        end
        el.pathStroke.Enabled = true
        el.pathStroke.Color = sr
        el.pathStroke.Transparency = 1 - U.clamp(sa or 1, 0, 1)
        el.pathStroke.Thickness = math.max(1, sth)
    elseif el.pathStroke then
        el.pathStroke.Enabled = false
    end
end

-- Apply the Path's Data geometry: attach to (or detach from) the geometry's
-- visual list and lay out the shape frame.
function Core.applyPath(el)
    if not el or el.destroyed or not el.root or not el.box then return end
    local g = el.props.Data
    if type(g) ~= "table" or not g.__geometry then g = nil end
    if el._geom and el._geom ~= g then Core.detachPathGeometry(el) end
    el._geom = g
    if not g then
        if el.shape then el.shape.Visible = false end
        return
    end
    if not el.shape then
        local sh = Instance.new("Frame")
        sh.Name = "PathShape"
        sh.BackgroundTransparency = 1
        sh.BorderSizePixel = 0
        sh.Active = false
        sh.ZIndex = 2
        sh.Parent = el.box
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0.5, 0)
        corner.Parent = sh
        el.shape = sh
    end
    local visuals = g.visuals
    if type(visuals) ~= "table" then
        visuals = {}
        g.visuals = visuals
    end
    local found = false
    for _, v in ipairs(visuals) do
        if v == el then found = true; break end
    end
    if not found then visuals[#visuals + 1] = el end
    Core.layoutPath(el)
end

-- Re-lay out every Path attached to a geometry (after Center animation).
-- Fallback _geomState tables without visuals are accepted and ignored.
function Core.refreshGeometry(g)
    if type(g) ~= "table" or g.destroyed then return end
    local visuals = g.visuals
    if type(visuals) ~= "table" then return end
    for i = #visuals, 1, -1 do
        local v = visuals[i]
        if not v or v.destroyed or v._geom ~= g then
            table.remove(visuals, i)
        else
            Core.layoutPath(v)
        end
    end
end

-- ---- text ----------------------------------------------------------------

-- Apply WinUI-style text styling to a TextLabel.
function Core.setLabel(el, label, text, fontSize, weight, brushSpec, fallbackBrush)
    text = tostring(text or "")
    local c, a = Core.brush(el, brushSpec, fallbackBrush or "@TextFillColorPrimaryBrush")
    local fgOv = nil
    if Anim.getColorOverride and Anim.colorTarget(el, "foreground") == label then
        fgOv = Anim.getColorOverride(el, "foreground")
    end
    label.Text = text
    label.FontFace = U.uiFont(weight or "Regular", false)
    label.TextSize = U.effectiveFontSize(text, fontSize or 14)
    label.TextColor3 = fgOv or c or Color3.new(1, 1, 1)
    label.TextTransparency = 1 - U.clamp(a or 1, 0, 1)
    label.BackgroundTransparency = 1
    label.BorderSizePixel = 0
    label.RichText = false
    label.Active = false
    label.Visible = true
    return label
end

function Core.newLabel(name, parent)
    local l = Instance.new("TextLabel")
    l.Name = name or "Label"
    l.BackgroundTransparency = 1
    l.BorderSizePixel = 0
    l.Text = ""
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextYAlignment = Enum.TextYAlignment.Top
    l.TextWrapped = false
    l.TextScaled = false
    l.RichText = false
    l.Active = false
    l.ZIndex = 3
    l.Parent = parent
    return l
end

-- ---- element construction ------------------------------------------------

function Core.buildFrame(el, clickable)
    local root = Instance.new(clickable and "TextButton" or "Frame")
    root.Name = el.kind .. "Root"
    root.BackgroundTransparency = 1
    root.BorderSizePixel = 0
    root.Active = false
    if clickable then
        root.AutoButtonColor = false
        root.Text = ""
        root.Modal = false
    end
    root.ZIndex = 1
    el.root = root

    local box = Instance.new("Frame")
    box.Name = "Box"
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Size = UDim2.fromScale(1, 1)
    box.Position = UDim2.fromOffset(0, 0)
    box.Active = false
    box.ZIndex = 1
    box.Parent = root
    el.box = box

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 0)
    corner.Parent = box
    el.corner = corner

    local host = Instance.new("Frame")
    host.Name = "Host"
    host.BackgroundTransparency = 1
    host.BorderSizePixel = 0
    host.Size = UDim2.fromScale(1, 1)
    host.Position = UDim2.fromOffset(0, 0)
    host.Active = false
    host.ZIndex = 10
    host.Parent = root
    el.host = host
end

function Core.new(app, kind, props)
    local realKind = Types.KINDS and Types.KINDS[kind] or kind
    local def = Types[realKind]
    if not def then
        return nil, "Unknown XAML element <" .. tostring(kind) .. ">"
    end
    local el = setmetatable({
        [Core.ELF] = true,
        app = app,
        kind = realKind,
        def = def,
        props = {},
        children = {},
        bindings = {},
        handlers = {},
        parent = nil,
        contentEl = nil,
        name = nil,
        mw = 0, mh = 0, wantW = 0, wantH = 0, outerW = 0, outerH = 0,
        x = 0, y = 0, w = 0, h = 0,
        absX = 0, absY = 0, absW = 0, absH = 0,
        hovered = false, pressed = false, focused = false, toggled = false,
        collapsed = false, destroyed = false, batch = true,
        margin = { l = 0, t = 0, r = 0, b = 0 },
    }, Core.mt)
    def.build(el)
    for k, v in pairs(props or {}) do
        Core.setProp(el, k, v, true)
    end
    if def.apply then def.apply(el) end
    el.batch = false
    return el
end

Core.mt = {}
Core.mt.__index = function(el, k)
    local m = Core.methods[k]
    if m then return m end
    local def = el.def
    if def and def.methods then
        local dm = def.methods[k]
        if dm then return dm end
    end
    if k == "children" or k == "props" or k == "root" or k == "app" or k == "kind" or k == "def" then
        return rawget(el, k)
    end
    local name = Core.canonName(k)
    if def and def.get then
        local v = def.get(el, name)
        if v ~= nil then return v end
    end
    local p = rawget(el, "props")
    return p[name]
end

Core.mt.__newindex = function(el, k, v)
    -- Lower-case / underscore keys are internal element fields (root, box,
    -- corner, hit, headerLabel, _accentStyle, ...).  XAML property names are
    -- ALWAYS capitalised in WinUI, so route those through Core.setProp.
    if type(k) == "string" then
        local c = k:sub(1, 1)
        if c == "_" or (c ~= "" and c == c:lower()) then
            local p = rawget(el, "props")
            local cap = c:upper() .. k:sub(2)
            if p and (p[k] ~= nil or p[cap] ~= nil) then
                Core.setProp(el, cap, v)
                return
            end
            rawset(el, k, v)
            return
        end
    end
    Core.setProp(el, k, v)
end

function Core.getProp(el, name)
    name = Core.canonName(name)
    local def = el.def
    if def and def.get then
        local v = def.get(el, name)
        if v ~= nil then return v end
    end
    return el.props[name]
end

function Core.setContentEl(el, childEl)
    if el.contentEl == childEl then return end
    if el.contentEl then Core.destroy(el.contentEl) end
    el.contentEl = childEl
    el.props.Content = nil
    if childEl then
        childEl.parent = el
        childEl.root.Parent = el.host
        Core.markEntrance(el, childEl, "content")
    end
    if el.def.onContentChanged then el.def.onContentChanged(el, childEl) end
    if el.def.apply then el.def.apply(el) end
    Core.invalidate(el)
end

function Core.setProp(el, name, value, silent)
    name = Core.canonName(name)
    if name == "x:Key" or name == "x:Class" or name == "x:Uid" or name == "x:FieldModifier" then return end
    if name == "Name" then
        local old = el.name
        el.name = tostring(value)
        if el.app and el.app.named then
            if old and el.app.named[old] == el then el.app.named[old] = nil end
            el.app.named[el.name] = el
        end
        return
    end
    if type(value) == "table" and value.__me then
        -- unresolved markup extension (resource / template binding)
        return
    end
    if name == "Content" and type(value) == "table" and value[Core.ELF] then
        Core.setContentEl(el, value)
        return
    end
    if name == "RenderTransformOrigin" or name == "Center" then
        -- Static pivot: normalized 0..1 point mapped onto root AnchorPoint.
        local pt = Anim.parsePoint(value)
        if pt then
            el._centerPx = nil
            el._origin = { x = pt.x, y = pt.y }
            if el.root then Anim.applyRenderOrigin(el) end
        end
    end
    el.props[name] = value
    local def = el.def
    if def and def.set then def.set(el, name, value) end
    if name == "ToolTip" and Core.installTooltip then Core.installTooltip(el) end
    if def and def.apply then def.apply(el) end
    if not silent then
        if Core.pushBinding then Core.pushBinding(el, name) end
        if not el.batch then Core.invalidate(el) end
    end
end

function Core.invalidate(el)
    local app = el and el.app
    if app and not app.suspended and app.RequestLayout then
        app:RequestLayout()
    end
end

-- User / binding originated change (pushes TwoWay bindings, refreshes, relayout).
function Core.commit(el, prop, value)
    prop = Core.canonName(prop)
    el.props[prop] = value
    if el.def.set then el.def.set(el, prop, value) end
    if el.def.apply then el.def.apply(el) end
    Core.pushBinding(el, prop)
    Core.invalidate(el)
end

-- ---- events --------------------------------------------------------------

function Core.on(el, eventName, fn)
    if type(fn) ~= "function" then return end
    local list = el.handlers[eventName]
    if not list then
        list = {}
        el.handlers[eventName] = list
    end
    list[#list + 1] = fn
end

function Core.off(el, eventName, fn)
    local list = el.handlers[eventName]
    if not list then return end
    for i = #list, 1, -1 do
        if fn == nil or list[i] == fn then table.remove(list, i) end
    end
end

function Core.fire(el, eventName, ...)
    local function run(fn, ...)
        local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2) end, el, ...)
        if not ok then
            Core.warn(el, "handler:" .. tostring(err):sub(1, 80), "Handler error in " .. el.kind .. "." .. eventName .. ": " .. tostring(err))
        end
    end
    local list = el.handlers[eventName]
    if list then
        for _, fn in ipairs(list) do run(fn, ...) end
    end
    local app = el.app
    local gl = app and app.globalHandlers and app.globalHandlers[eventName]
    if gl then
        for _, fn in ipairs(gl) do run(fn, ...) end
    end
end

function Core.hasHandler(el, eventName)
    local list = el.handlers[eventName]
    return list ~= nil and #list > 0
end

-- ---- tree ----------------------------------------------------------------

function Core.addChild(parentEl, childEl)
    if not parentEl or not childEl then return end
    childEl.parent = parentEl
    local cs = parentEl.children
    cs[#cs + 1] = childEl
    childEl.root.Parent = parentEl.host
    childEl.root.ZIndex = 1 + #cs
    if parentEl._transitions then
        Core.markEntrance(parentEl, childEl, "children")
        if not childEl._pendingEntrance then Core.markEntrance(parentEl, childEl, "itemContainer") end
    end
    if parentEl.def and parentEl.def.onChildrenChanged then parentEl.def.onChildrenChanged(parentEl) end
    if parentEl.def and parentEl.def.apply then parentEl.def.apply(parentEl) end
    Core.invalidate(parentEl)
end

function Core.removeChild(parentEl, childEl)
    local cs = parentEl.children
    for i = #cs, 1, -1 do
        if cs[i] == childEl then table.remove(cs, i) end
    end
end

function Core.walk(el, fn)
    if not el or el.destroyed then return end
    fn(el)
    for _, c in ipairs(el.children) do Core.walk(c, fn) end
    if el.contentEl then Core.walk(el.contentEl, fn) end
    if el.def and el.def.eachExtra then
        el.def.eachExtra(el, function(extra) Core.walk(extra, fn) end)
    end
end

function Core.find(el, name)
    local found = nil
    Core.walk(el, function(e)
        if not found and e.name == name then found = e end
    end)
    return found
end

function Core.destroy(el)
    if not el or el.destroyed then return end
    el.destroyed = true
    if el.app and el.app.named and el.name and el.app.named[el.name] == el then
        el.app.named[el.name] = nil
    end
    if el.def and el.def.destroy then
        pcall(el.def.destroy, el)
    end
    el._pendingEntrance = nil
    el._colorAnims = nil
    el._colorLatest = nil
    Core.cancelTokenList(el._entranceTokens)
    el._entranceTokens = nil
    Core.cancelTokenList(el._repositionTokens)
    el._repositionTokens = nil
    if el._vsmHandles then
        for _, hs in pairs(el._vsmHandles) do
            for _, h in ipairs(hs) do
                if h and h.Stop then pcall(h.Stop) end
            end
        end
        el._vsmHandles = nil
    end
    if Core.hideTooltip then pcall(Core.hideTooltip, el) end
    for _, c in ipairs(el.children) do Core.destroy(c) end
    if el.contentEl then Core.destroy(el.contentEl) end
    if el.def and el.def.eachExtra then
        el.def.eachExtra(el, function(extra) Core.destroy(extra) end)
    end
    if el.root then el.root:Destroy() end
    el.root = nil
    el.contentEl = nil
    el._radialLayer = nil
    el._radialParts = nil
end

-- ---- layout engine -------------------------------------------------------

-- Measure returns the element's desired OUTER size (including Margin).
function Core.measure(el, availW, availH)
    local p = el.props
    local vis = p.Visibility
    if vis ~= nil and tostring(vis):lower() == "collapsed" then
        el.collapsed = true
        el.outerW, el.outerH = 0, 0
        el.wantW, el.wantH = 0, 0
        return 0, 0
    end
    el.collapsed = false
    local m = U.parseThickness(p.Margin)
    el.margin = m
    local ew = Core.sizeOf(p.Width)
    local eh = Core.sizeOf(p.Height)
    local minW = Core.sizeOf(p.MinWidth)
    local minH = Core.sizeOf(p.MinHeight)
    local maxW = Core.sizeOf(p.MaxWidth)
    local maxH = Core.sizeOf(p.MaxHeight)
    el.explicitW, el.explicitH = ew, eh
    el.minW, el.minH, el.maxW, el.maxH = minW, minH, maxW, maxH

    local innerAW, innerAH
    if ew then innerAW = ew
    elseif U.isFinite(availW) then innerAW = math.max(0, availW - m.l - m.r)
    else innerAW = INF end
    if eh then innerAH = eh
    elseif U.isFinite(availH) then innerAH = math.max(0, availH - m.t - m.b)
    else innerAH = INF end

    local w, h = el.def.measure(el, innerAW, innerAH)
    w = ew or w or 0
    h = eh or h or 0
    if not U.isFinite(w) then w = 0 end
    if not U.isFinite(h) then h = 0 end
    if minW then w = math.max(w, minW) end
    if maxW then w = math.min(w, maxW) end
    if minH then h = math.max(h, minH) end
    if maxH then h = math.min(h, maxH) end
    w = math.max(0, w)
    h = math.max(0, h)
    el.wantW, el.wantH = w, h
    el.outerW = w + m.l + m.r
    el.outerH = h + m.t + m.b
    return el.outerW, el.outerH
end

Core.axisArrange = function(slotOrigin, slotSize, mStart, mEnd, explicit, want, minS, maxS, align)
    local finite = U.isFinite(slotSize)
    local avail = finite and math.max(0, slotSize - mStart - mEnd) or math.max(0, want)
    local a = align or "Stretch"
    local size, off
    if explicit then
        size = explicit
        if a == "Stretch" then a = "Center" end
    elseif a == "Stretch" and finite then
        size = avail
    else
        size = want
        if a == "Stretch" then a = "Left" end
    end
    if minS then size = math.max(size, minS) end
    if maxS then size = math.min(size, maxS) end
    if finite then size = math.min(size, math.max(avail, 0)) end
    size = math.max(0, size)
    if a == "Right" or a == "Bottom" then
        off = finite and (slotSize - mEnd - size) or 0
    elseif a == "Center" then
        off = finite and (mStart + (avail - size) / 2) or 0
    elseif a == "Stretch" then
        -- Stretch but clamped smaller than the slot (MaxWidth): center it
        if finite and size < avail - 0.01 then
            off = mStart + (avail - size) / 2
        else
            off = mStart
        end
    else
        off = mStart
    end
    return size, slotOrigin + off
end

-- Round fractional pixel offsets to the nearest pixel instead of truncating
-- (UDim2.fromOffset truncates floats, so 0.7 * 60 could land one pixel low).
local function offsetRound(v)
    return math.floor(v + 0.5)
end

-- Arrange the element inside a parent slot (slot in parent's local coords).
function Core.arrange(el, slotX, slotY, slotW, slotH)
    local p = el.props
    local vis = p.Visibility
    local root = el.root
    if not root then return end
    if vis ~= nil and tostring(vis):lower() == "collapsed" then
        el.collapsed = true
        el.w, el.h = 0, 0
        el.outerW, el.outerH = 0, 0
        root.Visible = false
        return
    end
    el.collapsed = false
    local m = el.margin or { l = 0, t = 0, r = 0, b = 0 }
    local w, px = Core.axisArrange(slotX, slotW, m.l, m.r, el.explicitW, el.wantW, el.minW, el.maxW, p.HorizontalAlignment)
    local h, py = Core.axisArrange(slotY, slotH, m.t, m.b, el.explicitH, el.wantH, el.minH, el.maxH, p.VerticalAlignment)
    w = math.max(0, U.round(w))
    h = math.max(0, U.round(h))
    local x = U.round(px)
    local y = U.round(py)
    local oldX, oldY = el._layoutX, el._layoutY
    el.x, el.y, el.w, el.h = x, y, w, h
    -- A pixel pivot (RenderTransform CenterX/CenterY) is re-normalized against
    -- the element's current size on every arrange so the pivot keeps its
    -- element-local pixel offset across resizes.
    if el._centerPx and Anim.effectivePivot then
        local pv = Anim.effectivePivot(el)
        root.AnchorPoint = Vector2.new(pv.x, pv.y)
    end
    -- Animation offsets (TranslationX / TranslationY storyboard channels) are
    -- visual-only and keep layout facts untouched.  A non-zero AnchorPoint
    -- (RenderTransformOrigin / Center pivot or the ContentDialog center
    -- anchor) shifts the root back so the laid-out rect lands at (x, y).
    local ap = root.AnchorPoint
    local ax, ay = 0, 0
    if ap and (ap.X ~= 0 or ap.Y ~= 0) then
        ax = w * ap.X
        ay = h * ap.Y
    end
    root.Position = UDim2.fromOffset(
        offsetRound(x + ax + (el._animDX or 0)),
        offsetRound(y + ay + (el._animDY or 0)))
    root.Size = UDim2.fromOffset(w, h)
    root.Visible = true
    local par = el.parent
    local baseX = (par and par.absX or 0)
    local baseY = (par and par.absY or 0)
    el.absX, el.absY, el.absW, el.absH = baseX + x, baseY + y, w, h
    el.outerW = w + m.l + m.r
    el.outerH = h + m.t + m.b
    el.def.arrange(el, w, h)
    if el._radial and el._radial.spec and el._radial.role == "background" then
        Core.refreshGradientBrush(el)
    end
    Core.positionEdges(el)
    -- Theme transitions: RepositionThemeTransition slides moved elements from
    -- their previous layout slot; entrance transitions play on first layout.
    if el._laidOut and not el._pendingEntrance and (oldX ~= x or oldY ~= y) then
        -- RepositionThemeTransition and ReorderThemeTransition both slide a
        -- moved element from its previous layout slot.
        local tr = Core.findTransitionKind(par, "reposition") or Core.findTransitionKind(par, "reorder")
        if tr then
            Core.startReposition(el, (oldX or x) - x, (oldY or y) - y, tr)
        end
    end
    el._layoutX, el._layoutY = x, y
    el._laidOut = true
    Core.playPendingEntrance(el)
end

-- Re-apply root.Position from the element's layout rect plus the current
-- animation translation offset.  AnchorPoint-aware so elements positioned by
-- their center (ContentDialog root) keep their layout rect while animating.
function Core.applyAnimOffset(el)
    if not el or el.destroyed or not el.root or el.collapsed then return end
    if el._centerPx and Anim.effectivePivot then
        local pv = Anim.effectivePivot(el)
        el.root.AnchorPoint = Vector2.new(pv.x, pv.y)
    end
    local ap = el.root.AnchorPoint
    local ax, ay = 0, 0
    if ap and (ap.X ~= 0 or ap.Y ~= 0) then
        ax = (el.w or 0) * ap.X
        ay = (el.h or 0) * ap.Y
    end
    el.root.Position = UDim2.fromOffset(
        offsetRound((el.x or 0) + ax + (el._animDX or 0)),
        offsetRound((el.y or 0) + ay + (el._animDY or 0)))
end

-- ---- theme transitions ----------------------------------------------------

function Core.cancelTokenList(list)
    if not list then return end
    for i = #list, 1, -1 do
        local t = list[i]
        list[i] = nil
        if t and t.Cancel then pcall(t.Cancel) end
    end
end

-- Find the first theme transition descriptor of `kind` declared on el.
-- listKeys defaults to scanning children / itemContainer / content.
function Core.findTransitionKind(el, kind, listKeys)
    local tr = el and el._transitions
    if not tr then return nil end
    local keys = listKeys or { "children", "itemContainer", "content" }
    for _, k in ipairs(keys) do
        for _, t in ipairs(tr[k] or {}) do
            if t.kind == kind then return t end
        end
    end
    return nil
end

-- Offsets declared for a transition kind (e.g. PopupThemeTransition) on el.
-- Scans the kind's own list first, then children / content / itemContainer.
function Core.transitionOffsets(el, kind)
    local tr = el and el._transitions
    if not tr then return nil end
    kind = kind or "popup"
    local keys = { kind }
    for _, k in ipairs({ "children", "content", "itemContainer" }) do
        if k ~= kind then keys[#keys + 1] = k end
    end
    for _, k in ipairs(keys) do
        for _, t in ipairs(tr[k] or {}) do
            if t.kind == kind then
                return t.dx or 0, t.dy or 0, t
            end
        end
    end
    return nil
end

local function entranceDescriptor(parentEl, listKey)
    local tr = parentEl and parentEl._transitions
    local list = tr and tr[listKey]
    if not list then return nil end
    for _, t in ipairs(list) do
        if t.kind == "entrance" or t.kind == "content" then return t end
    end
    return nil
end

-- Mark childEl for a pending entrance animation when parentEl declares an
-- EntranceThemeTransition / ContentThemeTransition for `listKey`.
function Core.markEntrance(parentEl, childEl, listKey)
    if not parentEl or not childEl or childEl.destroyed then return end
    local desc = entranceDescriptor(parentEl, listKey)
    if not desc then return end
    local app = childEl.app or parentEl.app
    if not Anim.enabled(app) then return end
    local delay = 0
    if desc.kind == "entrance" and desc.stagger ~= false then
        local idx = 0
        for _, c in ipairs(parentEl.children or {}) do
            if c ~= childEl and c._pendingEntrance then idx = idx + 1 end
        end
        delay = idx * 0.033
    end
    childEl._pendingEntrance = {
        dx = desc.dx or 0,
        dy = desc.dy or 0,
        delay = delay,
        duration = 0.22,
    }
end

-- Play (and clear) the pending entrance of a laid-out element.
function Core.playPendingEntrance(el)
    local pe = el and el._pendingEntrance
    if not pe then return end
    el._pendingEntrance = nil
    if el.destroyed or el.collapsed or not el.root then return end
    local app = el.app
    if not Anim.enabled(app) then return end
    el._entranceTokens = el._entranceTokens or {}
    local opts = {
        duration = pe.duration or 0.22,
        delay = pe.delay or 0,
        style = Enum.EasingStyle.Cubic,
        dir = Enum.EasingDirection.Out,
    }
    if pe.dx and pe.dx ~= 0 then
        local t = Anim.runChannel(app, el, "translationx", pe.dx, 0, opts)
        if t then el._entranceTokens[#el._entranceTokens + 1] = t end
    end
    if pe.dy and pe.dy ~= 0 then
        local t = Anim.runChannel(app, el, "translationy", pe.dy, 0, opts)
        if t then el._entranceTokens[#el._entranceTokens + 1] = t end
    end
    local t2 = Anim.runChannel(app, el, "opacity", 0, 1, opts)
    if t2 then el._entranceTokens[#el._entranceTokens + 1] = t2 end
end

-- Slide an already laid-out element from its previous position to the new one.
function Core.startReposition(el, fromX, fromY, tr)
    if el._repositionTokens then
        Core.cancelTokenList(el._repositionTokens)
        el._repositionTokens = nil
    end
    local app = el.app
    if not Anim.enabled(app) then return end
    if app.suspended then return end
    local dur = (tr and tr.duration) or 0.18
    local opts = { duration = dur, style = Enum.EasingStyle.Cubic, dir = Enum.EasingDirection.Out }
    local tokens = {}
    if fromX ~= 0 then
        local t = Anim.runChannel(app, el, "translationx", fromX, 0, opts)
        if t then tokens[#tokens + 1] = t end
    end
    if fromY ~= 0 then
        local t = Anim.runChannel(app, el, "translationy", fromY, 0, opts)
        if t then tokens[#tokens + 1] = t end
    end
    el._repositionTokens = tokens
end

-- ---- VisualStateManager ----------------------------------------------------

local VSM_CHANNEL_PROPS = {
    Opacity = "opacity",
    TranslationX = "translationx",
    TranslateX = "translationx",
    TranslationY = "translationy",
    TranslateY = "translationy",
    Scale = "scale",
    ScaleX = "scale",
    ScaleY = "scale",
    Rotation = "rotation",
    RotationAngle = "rotation",
}

local function vsmCap(s)
    s = tostring(s)
    return s:sub(1, 1):upper() .. s:sub(2)
end

local function vsmChannels(prop)
    if prop == "Translation" or prop == "Translate" then return { "translationx", "translationy" } end
    local ch = VSM_CHANNEL_PROPS[prop]
    if ch then return { ch } end
    return nil
end

local function vsmStopHandles(el, gi)
    local hs = el._vsmHandles and el._vsmHandles[gi]
    if not hs then return end
    el._vsmHandles[gi] = nil
    for _, h in ipairs(hs) do
        if h and h.Stop then pcall(h.Stop) end
    end
end

local function vsmRestore(el, gi)
    local recs = el._vsmRecords and el._vsmRecords[gi]
    if not recs then return end
    el._vsmRecords[gi] = nil
    for i = #recs, 1, -1 do
        local rec = recs[i]
        local tEl = rec.tEl
        if tEl and not tEl.destroyed then
            if rec.channel then
                Anim.setChannel(tEl, rec.channel, rec.base)
            elseif rec.had then
                Core.setProp(tEl, rec.prop, rec.base, true)
            else
                tEl.props[rec.prop] = nil
                if (rec.prop == "RenderTransformOrigin" or rec.prop == "Center") and Anim.resetRenderOrigin then
                    Anim.resetRenderOrigin(tEl)
                end
                local def = tEl.def
                if def and def.set then pcall(def.set, tEl, rec.prop, nil) end
                if def and def.apply then pcall(def.apply, tEl) end
            end
        end
    end
end

local function vsmResolveTarget(el, opts, name)
    if not name then return el end
    local t = Core.find(el, name)
    if not t and opts and opts.target then t = Core.find(opts.target, name) end
    if not t then
        local app = el.app
        if app and app.Find then t = app:Find(name) end
    end
    return t or el
end

function Core.vsmLocate(el, name, groupName)
    local vsm = el and el._vsm
    if not vsm then return nil end
    for gi, g in ipairs(vsm.groups or {}) do
        if groupName == nil or g.name == groupName then
            local st = g.states and g.states[name]
            if st then return g, gi, st end
        end
    end
    return nil
end

function Core.vsmHasState(el, name, groupName)
    return Core.vsmLocate(el, name, groupName) ~= nil
end

-- Transition a VisualStateManager group to `name`.
-- opts = { group, target, speed, animate, skipTransitions }
function Core.goToState(el, name, opts)
    if not el or el.destroyed or type(name) ~= "string" or name == "" then return false end
    if el._vsmBusy then return false end
    opts = opts or {}
    local group, gi, state = Core.vsmLocate(el, name, opts.group)
    if not group or not state then return false end
    local active = el._vsmActive or {}
    el._vsmActive = active
    local prev = active[gi]
    if prev == name then return false end
    el._vsmBusy = true
    local ok, err = pcall(function()
        local function setterNumber(v)
            local val = tonumber(v)
            if val == nil and type(v) == "boolean" then val = v and 1 or 0 end
            return val or 0
        end
        vsmStopHandles(el, gi)
        -- Capture the previous state's settled channel values for channel
        -- setters in the new state (used by GeneratedDuration transitions).
        local preVals = {}
        for _, setter in ipairs(state.setters or {}) do
            local tEl = vsmResolveTarget(el, opts, setter.target)
            if tEl and not tEl.destroyed then
                local prop = Core.canonName(vsmCap(setter.prop))
                local chans = vsmChannels(prop)
                if chans then
                    local toVal = setterNumber(setter.value)
                    for _, ch in ipairs(chans) do
                        preVals[#preVals + 1] = { tEl = tEl, ch = ch, from = Anim.channelValue(tEl, ch), to = toVal }
                    end
                elseif prop == "RenderTransformOrigin" or prop == "Center" then
                    -- Pivot setters participate in GeneratedDuration implicit
                    -- tweens just like channel setters.
                    local pt = Anim.parsePoint(setter.value)
                    if pt then
                        preVals[#preVals + 1] = {
                            tEl = tEl, ch = "renderoriginx",
                            from = Anim.channelValue(tEl, "renderoriginx"), to = pt.x,
                        }
                        preVals[#preVals + 1] = {
                            tEl = tEl, ch = "renderoriginy",
                            from = Anim.channelValue(tEl, "renderoriginy"), to = pt.y,
                        }
                    end
                end
            end
        end
        vsmRestore(el, gi)
        local recs = {}
        el._vsmRecords = el._vsmRecords or {}
        el._vsmRecords[gi] = recs
        for _, setter in ipairs(state.setters or {}) do
            local tEl = vsmResolveTarget(el, opts, setter.target)
            if tEl and not tEl.destroyed then
                local prop = Core.canonName(vsmCap(setter.prop))
                local chans = vsmChannels(prop)
                if chans then
                    local val = tonumber(setter.value)
                    if val == nil and type(setter.value) == "boolean" then val = setter.value and 1 or 0 end
                    for _, ch in ipairs(chans) do
                        recs[#recs + 1] = { tEl = tEl, channel = ch, base = Anim.channelValue(tEl, ch) }
                        Anim.setChannel(tEl, ch, val or 0)
                    end
                else
                    recs[#recs + 1] = {
                        tEl = tEl, prop = prop,
                        had = (tEl.props[prop] ~= nil), base = tEl.props[prop],
                    }
                    Core.setProp(tEl, prop, setter.value, true)
                end
            end
        end
        active[gi] = name
        -- pick the best matching VisualTransition for prev -> name
        local best, bestScore = nil, -1
        if not opts.skipTransitions then
            local pname = prev or ""
            for _, tr in ipairs(group.transitions or {}) do
                local f, t = tr.from, tr.to
                local fw = (f == nil or f == "" or f == "*")
                local tw = (t == nil or t == "" or t == "*")
                local fm = fw or f == pname
                local tm = tw or t == name
                if fm and tm then
                    local score = (fw and 0 or 2) + (tw and 0 or 2)
                    if score > bestScore then best, bestScore = tr, score end
                end
            end
        end
        if best then
            el._vsmLastTransition = { group = group.name, from = prev, to = name, transition = best }
        end
        if el.def and el.def.apply then el.def.apply(el) end
        if Anim.reassertColors then Anim.reassertColors(el) end
        -- Re-assert channel visuals after def.apply: a control / border apply
        -- may rewrite box and stroke colors after a self-targeted opacity
        -- setter has already dimmed them.
        for _, rec in ipairs(recs) do
            local tEl = rec.tEl
            if rec.channel and tEl and not tEl.destroyed and tEl.root then
                Anim.setChannel(tEl, rec.channel, Anim.channelValue(tEl, rec.channel))
            end
        end
        Core.invalidate(el)
        local app = el.app
        if Anim.enabled(app) and not app.suspended and opts.animate ~= false then
            local handles = {}
            local function play(sb)
                if sb and sb.__storyboard and #(sb.animations or {}) > 0 then
                    local h = Anim.playStoryboard(app, sb, { target = opts.target or el, speed = opts.speed })
                    if h then handles[#handles + 1] = h end
                end
            end
            if best then play(best.storyboard) end
            -- GeneratedDuration-only VisualTransition: implicitly tween the
            -- channel setters that changed from the previous state.
            if best and (tonumber(best.duration) or 0) > 0 and not best.storyboard then
                local style = best.style or Enum.EasingStyle.Linear
                local dir = best.dir or Enum.EasingDirection.Out
                for _, pv in ipairs(preVals) do
                    local tEl = pv.tEl
                    if tEl and not tEl.destroyed and tEl.root and math.abs((pv.from or 0) - (pv.to or 0)) > 0.000001 then
                        local tok = Anim.runChannel(app, tEl, pv.ch, pv.from, pv.to, {
                            duration = best.duration, style = style, dir = dir,
                        })
                        if tok then
                            handles[#handles + 1] = {
                                Stop = function() if tok.Cancel then pcall(tok.Cancel) end end,
                                IsRunning = function() return not tok.cancelled and not tok.done end,
                            }
                        end
                    end
                end
            end
            play(state.storyboard)
            if #handles > 0 then
                el._vsmHandles = el._vsmHandles or {}
                el._vsmHandles[gi] = handles
            end
        end
    end)
    el._vsmBusy = false
    if not ok then Core.warn(el, "vsm:" .. tostring(name), "GoToState error: " .. tostring(err)) end
    return ok
end

-- VisualStateManager.GoToElementState(el, stateName, useTransitions):
-- accepts a boolean useTransitions or an opts table.
function Core.goToElementState(el, name, useTransitions)
    local opts
    if type(useTransitions) == "table" then
        opts = useTransitions
    elseif useTransitions == false then
        opts = { skipTransitions = true }
    end
    return Core.goToState(el, name, opts)
end

-- Sync every VSM group that defines one of the candidate state names.
function Core.vsmSyncControl(el, candidates)
    if not el or el.destroyed or el._vsmBusy or not el._vsm then return end
    if type(candidates) ~= "table" or #candidates == 0 then return end
    local vsm = el._vsm
    local active = el._vsmActive or {}
    el._vsmActive = active
    for gi, g in ipairs(vsm.groups or {}) do
        local chosen = nil
        for _, cand in ipairs(candidates) do
            if g.states and g.states[cand] ~= nil then chosen = cand; break end
        end
        if chosen and active[gi] ~= chosen then
            Core.goToState(el, chosen, { group = g.name })
        end
    end
end

-- ---- bindings ------------------------------------------------------------

function Core.resolveContext(el)
    local cur = el
    while cur do
        local dc = cur.props and cur.props.DataContext
        if dc ~= nil then return dc end
        cur = cur.parent
    end
    local app = el.app
    if app and app.data ~= nil then return app.data end
    return nil
end

function Core.bindingSource(el, spec)
    local base
    if spec.elementName then
        base = el.app and el.app:Find(tostring(spec.elementName)) or nil
    else
        base = Core.resolveContext(el)
    end
    if base == nil then return nil, nil end
    local path = spec.path
    if path == nil or path == "" or path == "." then return base, nil end
    local keys = {}
    for seg in tostring(path):gmatch("[^%.]+") do keys[#keys + 1] = seg end
    if #keys == 0 then return base, nil end
    local cur = base
    for i = 1, #keys - 1 do
        local k = keys[i]
        local v = cur[k]
        if v == nil and type(cur) == "table" then
            v = cur[k:sub(1, 1):lower() .. k:sub(2)]
        end
        if v == nil then return nil, nil end
        cur = v
    end
    return cur, keys[#keys]
end

function Core.applyBinding(el, prop)
    local spec = el.bindings[prop]
    if not spec then return end
    local base, key = Core.bindingSource(el, spec)
    if base == nil then return end
    local value
    if key == nil then
        value = base
    else
        value = base[key]
        if value == nil and type(base) == "table" then
            value = base[key:sub(1, 1):lower() .. key:sub(2)]
        end
    end
    if value ~= nil then
        Core.setProp(el, prop, value, true)
    end
end

function Core.pushBinding(el, prop)
    local spec = el.bindings[prop]
    if not spec then return end
    if tostring(spec.mode):lower() ~= "twoway" then return end
    local base, key = Core.bindingSource(el, spec)
    if base == nil or key == nil then return end
    local value = el.props[prop]
    local cur = base
    local keys = {}
    for seg in tostring(spec.path):gmatch("[^%.]+") do keys[#keys + 1] = seg end
    for i = 1, #keys - 1 do
        cur = cur and cur[keys[i]]
    end
    if cur == nil then return end
    local realKey = key
    if cur[key] == nil and type(cur) == "table" then
        realKey = key:sub(1, 1):lower() .. key:sub(2)
    end
    local ok, err = pcall(function() cur[realKey] = value end)
    if not ok then Core.warn(el, "bindpush:" .. tostring(err), "Binding push failed: " .. tostring(err)) end
end

function Core.setBinding(el, prop, me)
    prop = Core.canonName(prop)
    local spec = { mode = "OneWay", path = "", elementName = nil }
    local named = me.named or {}
    local pos = me.pos or {}
    local path = named.Path or named.path or pos[1]
    if type(path) == "table" then path = nil end
    spec.path = path and tostring(path) or ""
    spec.mode = tostring(named.Mode or named.mode or "OneWay")
    local en = named.ElementName or named.elementname
    if en ~= nil and type(en) ~= "table" then spec.elementName = tostring(en) end
    el.bindings[prop] = spec
    Core.applyBinding(el, prop)
end

-- ---- common methods ------------------------------------------------------

Core.methods = {}
function Core.methods.Destroy(self) Core.destroy(self) end
function Core.methods.On(self, ev, fn) Core.on(self, ev, fn) return self end
function Core.methods.Off(self, ev, fn) Core.off(self, ev, fn) return self end
function Core.methods.Set(self, k, v) Core.setProp(self, k, v) return self end
function Core.methods.Get(self, k) return Core.getProp(self, k) end
function Core.methods.GetChildren(self) return self.children end
function Core.methods.Find(self, name) return Core.find(self, name) end
function Core.methods.Refresh(self) if self.def.apply then self.def.apply(self) end end
function Core.methods.GoToState(self, name, opts) return Core.goToState(self, name, opts) end
function Core.methods.GoToElementState(self, name, useTransitions) return Core.goToElementState(self, name, useTransitions) end

-- ---- generic pointer helpers ---------------------------------------------

function Core.hookHover(el, surface, onEnter, onLeave)
    surface.MouseEnter:Connect(function()
        if el.destroyed or el.disabled then return end
        el.hovered = true
        if onEnter then onEnter(el) end
        if el.def.apply then el.def.apply(el) end
    end)
    surface.MouseLeave:Connect(function()
        if el.destroyed then return end
        el.hovered = false
        el.pressed = false
        if onLeave then onLeave(el) end
        if el.def.apply then el.def.apply(el) end
    end)
end


--==========================================================================
-- Anim : TweenService-backed animation channels + Storyboard playback
--==========================================================================
-- XAML animations/transitions are approximated with this runtime animation
-- layer.  It drives built-in control transitions (ContentDialog, ComboBox,
-- ToolTip, InfoBar, NavigationView pane), Storyboard resources declared in
-- XAML, VisualStateManager state transitions and theme transitions.
--
-- Channels map XAML properties onto Roblox transforms:
--   Opacity      -> visual transparency of the element subtree (incl. UIStroke)
--   TranslationX -> horizontal offset from the arranged position (_animDX)
--   TranslationY -> vertical offset from the arranged position (_animDY)
--   Translation  -> both axes
--   Scale        -> UIScale on the element root (created lazily)
--   Rotation     -> Frame.Rotation
--   Background / Foreground colors -> ColorAnimation / Color keyframes
--   *UsingKeyFrames -> chained segment tweens; Paced key times are weighted
--                     by value distance; KeySpline segments use a per-frame
--                     exact cubic-bezier driver
--   ObjectAnimationUsingKeyFrames -> discrete property / color timeline
--                     (honors AutoReverse and RepeatBehavior)
--   PointAnimation / PointAnimationUsingKeyFrames -> (x, y) points mapped
--                     onto the visual Translation pair (translationx/y) or,
--                     for RenderTransformOrigin / Center, onto the pivot
--                     channels renderoriginx / renderoriginy (AnchorPoint)
--   GradientOrigin (also RadialGradientBrush.GradientOrigin) -> radial brush
--                     focal point channels gradientoriginx / gradientoriginy
--   RadialGradientBrush.Center -> radial brush center channels
--                     gradientcenterx / gradientcentery
--   (EllipseGeometry.Center) (also Path.Data / prefixed forms) -> geometry
--                     center channels geometrycenterx / geometrycentery
--   CenterX / CenterY on CompositeTransform / RotateTransform /
--   ScaleTransform / SkewTransform -> pixel pivot channels
--                     transformcenterx / transformcentery (element-local
--                     pixels, re-normalized to AnchorPoint on every layout);
--                     PointAnimation targeting a qualified transform CenterX /
--                     CenterY drives the same pixel pivot pair
--   RepeatBehavior  -> iteration count ("Forever", "3x") or a time span
--                     ("0:0:2"): a time span stops the timeline after that
--                     many seconds (delay excluded), clipping the final cycle
--                     and holding the value reached at the active end

-- Anim is forward-declared by the Core section so earlier helpers can call
-- into this table; populate it in place.
WinUI.Anim = Anim

local function easingStyle(v)
    if typeof(v) == "EnumItem" then return v end
    return Enum.EasingStyle.Quad
end

-- "0:0:0.3" / "00:00:00.300" / "0.3" / number -> seconds
function Anim.parseDuration(v, default)
    default = default or 0
    if v == nil then return default end
    if type(v) == "number" then return v end
    local s = U.trim(tostring(v))
    if s == "" or s:lower() == "automatic" then return default end
    local h, m, sec = s:match("^(%-?%d+):(%d+):([%d%.]+)$")
    if h then
        return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)
    end
    local n = tonumber(s)
    if n then return n end
    return default
end

-- Parse a XAML TimeSpan string into seconds.  Supported forms:
--   "[d.]h:m:s(.f)", "h:m:s(.f)" and "m:s(.f)" (e.g. "0:0:2", "0:0:0.5").
-- Returns nil when the string is not a time span.
function Anim.parseTimeSpan(v)
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    local s = U.trim(v)
    if s == "" then return nil end
    local d, h, m, sec = s:match("^(%d+)%.(%d+):(%d+):([%d%.]+)$")
    if d then
        return tonumber(d) * 86400 + tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)
    end
    h, m, sec = s:match("^(%d+):(%d+):([%d%.]+)$")
    if h then
        return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)
    end
    m, sec = s:match("^(%d+):([%d%.]+)$")
    if m then
        return tonumber(m) * 60 + tonumber(sec)
    end
    return nil
end

-- RepeatBehavior -> { count, duration }:
--   "Forever" -> count -1, "3x"/"3" -> count 2 (extra iterations),
--   time span ("0:0:2") -> duration seconds (count 0), default -> count 0.
function Anim.parseRepeatSpec(v)
    if v == nil then return { count = 0, duration = nil } end
    local raw = tostring(v)
    local s = U.trim(raw):lower()
    if s == "" then return { count = 0, duration = nil } end
    if s == "forever" then return { count = -1, duration = nil } end
    if s:find(":", 1, true) then
        local sec = Anim.parseTimeSpan(raw)
        if sec and sec >= 0 then
            return { count = 0, duration = sec }
        end
        return { count = 0, duration = nil }
    end
    local n = tonumber(s:match("^([%d%.]+)x?$") or "")
    if n then
        n = math.floor(n)
        if n < 1 then n = 1 end
        return { count = n - 1, duration = nil }
    end
    return { count = 0, duration = nil }
end

-- RepeatBehavior -> TweenInfo repeatCount (extra iterations):
--   "Forever" -> -1, "3x"/"3" -> 2, default -> 0
function Anim.parseRepeat(v)
    return Anim.parseRepeatSpec(v).count
end

function Anim.enabled(app)
    return app ~= nil and not app.destroyed and app.animations ~= false
end

function Anim.exitEnabled(app)
    return Anim.enabled(app) and app.exitAnimations ~= false
end

-- Animation targets normally need a visual root; geometry data objects
-- (EllipseGeometry, __geometry = true) are valid root-less targets for the
-- numeric/point channel drivers.
local function isAnimTarget(el)
    if not el or el.destroyed then return false end
    return el.root ~= nil or el.__geometry == true
end

local function track(app, token)
    if not app or app.destroyed then return false end
    if not app._tweens then app._tweens = {} end
    app._tweens[token] = true
    return true
end

local function untrack(app, token)
    if app and app._tweens then app._tweens[token] = nil end
end

-- Tracked TweenService tween on a real Roblox instance (e.g.
-- BackgroundTransparency, UIScale.Scale, Frame.Position).  Returns a token
-- with :Cancel() or nil when animations are disabled / duration is zero.
function Anim.tweenInstance(app, obj, goal, duration, style, dir, delayTime, onDone)
    if not app or app.destroyed or not obj then return nil end
    duration = math.max(0, tonumber(duration) or 0)
    delayTime = math.max(0, tonumber(delayTime) or 0)
    if not Anim.enabled(app) or (duration <= 0 and delayTime <= 0) then
        for k, v in pairs(goal) do
            pcall(function() obj[k] = v end)
        end
        if onDone then pcall(onDone) end
        return nil
    end
    local token = { obj = obj, cancelled = false }
    local tw = TweenService:Create(obj, TweenInfo.new(duration, easingStyle(style), dir or Enum.EasingDirection.Out, 0, false, delayTime), goal)
    token.tween = tw
    if not track(app, token) then return nil end
    tw.Completed:Connect(function(state)
        if token.cancelled then return end
        untrack(app, token)
        token.done = true
        if state == Enum.PlaybackState.Completed and onDone and not app.destroyed then
            local ok, err = pcall(onDone)
            if not ok then app:Warn("anim:ondone", "Animation callback error: " .. tostring(err)) end
        end
    end)
    token.Cancel = function()
        if token.cancelled then return end
        token.cancelled = true
        untrack(app, token)
        pcall(function() tw:Cancel() end)
    end
    tw:Play()
    return token
end

-- ---- visual snapshots / opacity -------------------------------------------

function Anim.ensureUIScale(el)
    if el._uiScale and el._uiScale.Parent ~= nil then return el._uiScale end
    local s = Instance.new("UIScale")
    s.Name = "AnimScale"
    s.Scale = 1
    s.Parent = el.root
    el._uiScale = s
    return s
end

local function addVisual(snap, obj)
    if obj:IsA("UIStroke") then
        snap[obj] = { stroke = true, tr = obj.Transparency }
        return
    end
    if not (obj:IsA("GuiObject") and not obj:IsA("CanvasGroup")) then return end
    local entry = { bg = obj.BackgroundTransparency }
    if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
        entry.text = obj.TextTransparency
    end
    if obj:IsA("ImageLabel") then entry.img = obj.ImageTransparency end
    snap[obj] = entry
    -- UIStroke children inherit the parent element's animated opacity.
    for _, ch in ipairs(obj:GetChildren()) do
        if ch:IsA("UIStroke") then
            snap[ch] = { stroke = true, tr = ch.Transparency }
        end
    end
end

local function snapshotTree(rootObj)
    local snap = {}
    if rootObj then
        addVisual(snap, rootObj)
        for _, d in ipairs(rootObj:GetDescendants()) do addVisual(snap, d) end
    end
    return snap
end

local function restoreSnap(snap)
    for obj, s in pairs(snap) do
        if obj.Parent ~= nil then
            pcall(function()
                if s.stroke then
                    obj.Transparency = s.tr
                else
                    obj.BackgroundTransparency = s.bg
                    if s.text ~= nil then obj.TextTransparency = s.text end
                    if s.img ~= nil then obj.ImageTransparency = s.img end
                end
            end)
        end
    end
end

local function applySnap(snap, v)
    v = U.clamp(tonumber(v) or 1, 0, 1)
    if v >= 0.999 then
        restoreSnap(snap)
        return
    end
    for obj, s in pairs(snap) do
        if obj.Parent ~= nil then
            pcall(function()
                if s.stroke then
                    obj.Transparency = 1 - (1 - s.tr) * v
                else
                    obj.BackgroundTransparency = 1 - (1 - s.bg) * v
                    if s.text ~= nil then obj.TextTransparency = 1 - (1 - s.text) * v end
                    if s.img ~= nil then obj.ImageTransparency = 1 - (1 - s.img) * v end
                end
            end)
        end
    end
end

Anim.snapshotTree = snapshotTree
Anim.applyOpacitySnapshot = applySnap

local function opacitySnapshot(el)
    if el._opSnap then return el._opSnap end
    local snap = snapshotTree(el.root)
    el._opSnap = snap
    return snap
end

local function restoreOpacity(el)
    local snap = el._opSnap
    if not snap then return end
    el._opSnap = nil
    restoreSnap(snap)
end

local function applyOpacity(el, v)
    v = U.clamp(tonumber(v) or 1, 0, 1)
    if v >= 0.999 then
        restoreOpacity(el)
        el._opacity = 1
        return
    end
    local snap = opacitySnapshot(el)
    el._opacity = v
    applySnap(snap, v)
end

-- Detached visual clone used by exit transitions (ContentDialog, ComboBox
-- dropdown, ToolTip, InfoBar, NavigationView pane).  The clone is inert.
function Anim.makeGhost(app, obj, parent, zIndex)
    if not app or app.destroyed or not obj then return nil end
    local ok, ghost = pcall(function() return obj:Clone() end)
    if not ok or not ghost then return nil end
    ghost.Name = "WinUI_ExitGhost_" .. tostring(obj.Name or "Ghost")
    pcall(function() ghost.ZIndex = zIndex or ghost.ZIndex end)
    if ghost:IsA("GuiObject") then
        pcall(function() ghost.Active = false end)
    end
    ghost.Parent = parent or app.overlayLayer or app.root
    local list = { ghost }
    for _, d in ipairs(ghost:GetDescendants()) do list[#list + 1] = d end
    for _, d in ipairs(list) do
        if d:IsA("GuiButton") then
            pcall(function() d.Active = false end)
            pcall(function() d.Interactable = false end)
            pcall(function() d.AutoButtonColor = false end)
        elseif d:IsA("TextBox") then
            pcall(function() d.Active = false end)
            pcall(function() d.TextEditable = false end)
        elseif d:IsA("GuiObject") then
            pcall(function() d.Active = false end)
        end
    end
    return ghost
end

-- Animate an opacity multiplier over a tree snapshot.  Used for ghost fade
-- and ToolTip fade.  cancel calls onCancel (used to destroy ghosts early).
function Anim.fadeTree(app, snap, fromV, toV, duration, style, dir, delay, onDone, onCancel)
    if not app or app.destroyed or not snap then return nil end
    fromV = U.clamp(tonumber(fromV) or 1, 0, 1)
    toV = U.clamp(tonumber(toV) or 0, 0, 1)
    duration = math.max(0, tonumber(duration) or 0)
    delay = math.max(0, tonumber(delay) or 0)
    applySnap(snap, fromV)
    if not Anim.enabled(app) or (duration <= 0 and delay <= 0) then
        applySnap(snap, toV)
        if onDone then pcall(onDone) end
        return nil
    end
    local token = { snap = snap, cancelled = false }
    local nv = Instance.new("NumberValue")
    nv.Value = fromV
    token.nv = nv
    if not track(app, token) then
        nv:Destroy()
        return nil
    end
    token.conn = nv:GetPropertyChangedSignal("Value"):Connect(function()
        if token.cancelled then return end
        applySnap(snap, nv.Value)
    end)
    local tw = TweenService:Create(nv, TweenInfo.new(duration, easingStyle(style), dir or Enum.EasingDirection.Out, 0, false, delay), { Value = toV })
    token.tween = tw
    token.Cancel = function()
        if token.cancelled then return end
        token.cancelled = true
        untrack(app, token)
        if token.tween then pcall(function() token.tween:Cancel() end); token.tween = nil end
        if token.conn then token.conn:Disconnect(); token.conn = nil end
        if token.nv then pcall(function() token.nv:Destroy() end); token.nv = nil end
        if onCancel then pcall(onCancel) end
    end
    tw.Completed:Connect(function(state)
        if token.cancelled or state ~= Enum.PlaybackState.Completed then return end
        token.cancelled = true
        token.done = true
        untrack(app, token)
        if token.conn then token.conn:Disconnect(); token.conn = nil end
        if not app.destroyed then applySnap(snap, toV) end
        if token.nv then pcall(function() token.nv:Destroy() end); token.nv = nil end
        if onDone and not app.destroyed then
            local ok, err = pcall(onDone)
            if not ok then app:Warn("anim:ondone", "Animation callback error: " .. tostring(err)) end
        end
    end)
    tw:Play()
    return token
end

-- ---- color channel ---------------------------------------------------------

-- Map a ColorAnimation TargetProperty to "background" or "foreground".
function Anim.parseColorProperty(prop)
    local s = tostring(prop or "Background"):lower():gsub("[%s_%-%(%)]", "")
    if s:find("foreground", 1, true) or s:find("textcolor", 1, true)
        or s:find("textbrush", 1, true) or s:find("textfill", 1, true) then
        return "foreground"
    end
    if s:find("background", 1, true) or s:find("fill", 1, true) then
        return "background"
    end
    if s == "color" or s == "solidcolorbrushcolor" or s == "brushcolor" then
        return "background"
    end
    return nil
end

function Anim.colorTarget(el, role)
    if not el then return nil end
    if role == "foreground" then
        local obj = el.label or el.input or el.titleLabel or el.contentLabel or el.msgLabel or el.headerLabel
        if obj and (obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox")) then
            return obj, "TextColor3"
        end
        obj = el.root
        if obj and (obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox")) then
            return obj, "TextColor3"
        end
        return nil
    end
    local obj = el.box or el.root
    if obj and obj:IsA("GuiObject") then return obj, "BackgroundColor3" end
    return nil
end

function Anim.resolveColor(el, spec)
    if typeof(spec) == "Color3" then return spec end
    if type(spec) == "table" then
        if spec.Color3 then return spec.Color3 end
        if spec.Color then return Anim.resolveColor(el, spec.Color) end
        if spec.spec then return Anim.resolveColor(el, spec.spec) end
        return nil
    end
    if type(spec) ~= "string" then return nil end
    local app = el and el.app or nil
    local c = Theme.resolve(app, spec)
    if c then return c end
    local hex = U.parseHex(U.trim(spec))
    if hex then return hex end
    return nil
end

function Anim.colorValue(el, role)
    local obj, prop = Anim.colorTarget(el, role)
    if not obj then return nil end
    return obj[prop]
end

function Anim.setColorChannel(el, role, color, owner)
    if not el or el.destroyed or not color then return end
    if owner then
        -- An older animation must not paint over a newer one that has taken
        -- over the role (see Anim.claimColor / Anim.colorSuperseded).
        local latest = el._colorLatest and el._colorLatest[role]
        if latest ~= nil and latest ~= owner then return end
    end
    local obj, prop = Anim.colorTarget(el, role)
    if not obj then return end
    pcall(function() obj[prop] = color end)
    if owner then
        if not el._colorAnims then el._colorAnims = {} end
        if not el._colorLatest then el._colorLatest = {} end
        el._colorLatest[role] = owner
        el._colorAnims[role] = { color = color, owner = owner }
    end
end

-- Make `owner` the newest color animation for a role.  Any previously
-- running animation for that role becomes superseded: its writes are ignored
-- and its cancel / completion will not clobber the newer animation.
function Anim.claimColor(el, role, owner)
    if not el or not owner then return end
    if not el._colorLatest then el._colorLatest = {} end
    el._colorLatest[role] = owner
end

-- Active color-animation override for a role.  Control apply passes consult
-- this so hover / theme / RefreshAll passes cannot clobber a running color
-- animation.
function Anim.getColorOverride(el, role)
    if not el or not el._colorAnims then return nil end
    local rec = el._colorAnims[role]
    if rec then return rec.color end
    return nil
end

-- Drop the override only when `owner` still owns it (or owner is omitted).
function Anim.releaseColor(el, role, owner)
    if not el or not el._colorAnims then return false end
    local rec = el._colorAnims[role]
    if not rec then return false end
    if owner ~= nil and rec.owner ~= owner then return false end
    el._colorAnims[role] = nil
    return true
end

-- True when another (newer) animation has taken over the role override.
function Anim.colorSuperseded(el, role, owner)
    local latest = el and el._colorLatest and el._colorLatest[role]
    return latest ~= nil and latest ~= owner
end

-- Re-apply live color overrides after a control apply pass.
function Anim.reassertColors(el)
    if not el or el.destroyed or not el._colorAnims then return end
    for role, rec in pairs(el._colorAnims) do
        local obj, prop = Anim.colorTarget(el, role)
        if obj then pcall(function() obj[prop] = rec.color end) end
    end
end

-- ColorAnimation playback.  Token semantics mirror Anim.runChannel: cancel
-- restores the pre-animation color, completion leaves the final color.
function Anim.runColorChannel(app, el, role, fromColor, toColor, opts, onDone)
    if not app or app.destroyed or not el or el.destroyed or not el.root then return nil end
    opts = opts or {}
    if typeof(fromColor) ~= "Color3" or typeof(toColor) ~= "Color3" then return nil end
    local obj, prop = Anim.colorTarget(el, role)
    if not obj then return nil end
    local base = obj[prop]
    local duration = math.max(0, tonumber(opts.duration) or 0.3)
    local delayTime = math.max(0, tonumber(opts.delay) or tonumber(opts.beginTime) or 0)
    local repeats = opts.repeatCount or 0
    local reverses = opts.autoReverse == true
    local timeSpan = tonumber(opts.repeatDuration)
    if timeSpan and timeSpan < 0 then timeSpan = 0 end
    local finalColor = reverses and fromColor or toColor
    if not Anim.enabled(app) or (duration <= 0 and delayTime <= 0) then
        Anim.releaseColor(el, role)
        Anim.setColorChannel(el, role, finalColor)
        if onDone then pcall(onDone) end
        return nil
    end
    local token = { el = el, channel = "color:" .. tostring(role), base = base, cancelled = false }
    Anim.claimColor(el, role, token)
    Anim.setColorChannel(el, role, fromColor, token)
    local cv = Instance.new("Color3Value")
    cv.Value = fromColor
    token.nv = cv
    if not track(app, token) then
        Anim.releaseColor(el, role, token)
        cv:Destroy()
        return nil
    end
    token.conn = cv:GetPropertyChangedSignal("Value"):Connect(function()
        if token.cancelled or el.destroyed then return end
        Anim.setColorChannel(el, role, cv.Value, token)
    end)
    local style = easingStyle(opts.style)
    local dir = opts.dir or Enum.EasingDirection.Out
    local function detach()
        if token.conn then pcall(function() token.conn:Disconnect() end); token.conn = nil end
        if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
    end
    local function stopTweens()
        if token.tween then pcall(function() token.tween:Cancel() end) end
        if token.tailTween then pcall(function() token.tailTween:Cancel() end) end
    end
    local function completeColor(finalC)
        if token.cancelled then return end
        token.cancelled = true
        token.done = true
        untrack(app, token)
        stopTweens()
        detach()
        if not Anim.colorSuperseded(el, role, token) then
            Anim.releaseColor(el, role, token)
            if not el.destroyed and not app.destroyed then Anim.setColorChannel(el, role, finalC) end
        end
        if token.nv then pcall(function() token.nv:Destroy() end); token.nv = nil end
        if onDone and not app.destroyed then
            local ok, err = pcall(onDone)
            if not ok then app:Warn("anim:ondone", "Animation callback error: " .. tostring(err)) end
        end
    end
    token.Cancel = function()
        if token.cancelled then return end
        token.cancelled = true
        untrack(app, token)
        stopTweens()
        detach()
        if token.nv then pcall(function() token.nv:Destroy() end); token.nv = nil end
        if not Anim.colorSuperseded(el, role, token) then
            Anim.releaseColor(el, role, token)
            if not el.destroyed and not app.destroyed then Anim.setColorChannel(el, role, base) end
        end
    end
    if timeSpan ~= nil then
        -- RepeatBehavior as a time span: whole cycles run in one TweenService
        -- tween; the clipped tail cycle is replayed and snapshotted at the
        -- clip point (delay is not counted in the span).
        local cycleLen = duration * (reverses and 2 or 1)
        local cycles, tail = 0, 0
        if cycleLen > 0 then
            cycles = math.floor((timeSpan + 0.000000001) / cycleLen)
            tail = timeSpan - cycles * cycleLen
            if tail < 0 then tail = 0 end
            if tail <= 0.000000001 then tail = 0 end
        end
        if timeSpan <= 0.000000001 then
            completeColor(fromColor)
            return token
        end
        local function startTail(tailDelay)
            if token.cancelled then return end
            cv.Value = fromColor
            local t2 = TweenService:Create(cv, TweenInfo.new(duration, style, dir, 0, reverses, tailDelay), { Value = toColor })
            token.tailTween = t2
            local anchor = os.clock() + tailDelay
            local tailDone = false
            local function clipTail()
                if tailDone or token.cancelled then return end
                tailDone = true
                if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
                completeColor(cv.Value)
            end
            token.clipConn = RunService.Heartbeat:Connect(function()
                if tailDone or token.cancelled then return end
                local elapsed = os.clock() - anchor
                if elapsed >= 0 and elapsed >= tail - 0.000000001 then
                    clipTail()
                end
            end)
            t2.Completed:Connect(function(state)
                if token.cancelled or tailDone then return end
                if state ~= Enum.PlaybackState.Completed then return end
                tailDone = true
                if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
                completeColor(reverses and fromColor or toColor)
            end)
            t2:Play()
        end
        if cycles <= 0 then
            startTail(delayTime)
            return token
        end
        local tw = TweenService:Create(cv, TweenInfo.new(duration, style, dir, cycles - 1, reverses, 0), { Value = toColor })
        token.tween = tw
        tw.Completed:Connect(function(state)
            if token.cancelled or state ~= Enum.PlaybackState.Completed then return end
            if tail == 0 then
                completeColor(reverses and fromColor or toColor)
            else
                startTail(0)
            end
        end)
        if delayTime > 0 then
            -- TweenService applies delayTime before every repeat, so the
            -- BeginTime delay is timed here and the tween starts without one.
            local startClock = os.clock()
            local startedMain = false
            local function startMain()
                if startedMain then return end
                startedMain = true
                if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
                if not token.cancelled then tw:Play() end
            end
            token.clipConn = RunService.Heartbeat:Connect(function()
                if startedMain or token.cancelled then return end
                if os.clock() - startClock >= delayTime - 0.000000001 then startMain() end
            end)
        else
            tw:Play()
        end
        return token
    end
    local tw = TweenService:Create(cv, TweenInfo.new(duration, style, dir, repeats, reverses, delayTime), { Value = toColor })
    token.tween = tw
    tw.Completed:Connect(function(state)
        if token.cancelled or state ~= Enum.PlaybackState.Completed then return end
        completeColor(finalColor)
    end)
    tw:Play()
    return token
end

-- ---- numeric channels ------------------------------------------------------

-- Normalized (0..1 of the element box) pivot produced by either a pixel
-- pivot override (_centerPx, element-local pixels) or the static
-- RenderTransformOrigin / Center value (_origin).
function Anim.effectivePivot(el)
    if not el then return { x = 0, y = 0 } end
    local px = el._centerPx
    if px then
        local w = tonumber(el.w) or 0
        local h = tonumber(el.h) or 0
        return {
            x = (w > 0) and (px.x / w) or 0,
            y = (h > 0) and (px.y / h) or 0,
        }
    end
    local o = el._origin
    if o then return { x = o.x, y = o.y } end
    return { x = 0, y = 0 }
end

-- Radial brush runtime state for an element (created lazily; defaults match
-- RadialGradientBrush Center / GradientOrigin of 0.5, 0.5).  Core.applyBox
-- preserves an existing _radial table whose spec is unchanged.
function Anim.radialState(el)
    local rt = el._radial
    if not rt then
        rt = {}
        el._radial = rt
    end
    if not rt.center then rt.center = { x = 0.5, y = 0.5 } end
    if not rt.origin then rt.origin = { x = 0.5, y = 0.5 } end
    return rt
end

-- Geometry target for geometrycenterx / geometrycentery.  Resolves an
-- EllipseGeometry object itself, the geometry a Path is attached to, or a
-- root-less fallback state table (el._geomState) so animations on elements
-- without a geometry still run harmlessly and restore on Stop.
function Anim.geometryOf(el, create)
    if not el then return nil end
    if el.__geometry then return el end
    local g = el._geom
    if type(g) == "table" and g.__geometry then return g end
    if not create then return nil end
    local st = el._geomState
    if not st then
        st = { center = { x = 0, y = 0 } }
        el._geomState = st
    end
    if not st.center then st.center = { x = 0, y = 0 } end
    return st
end

-- Current value of an animation channel.
function Anim.channelValue(el, channel)
    if channel == "opacity" then
        return el._opacity or 1
    elseif channel == "translationx" then
        return el._animDX or 0
    elseif channel == "translationy" then
        return el._animDY or 0
    elseif channel == "scale" then
        return el._uiScale and el._uiScale.Scale or 1
    elseif channel == "rotation" then
        return el.root and el.root.Rotation or 0
    elseif channel == "renderoriginx" then
        if el._centerPx then return Anim.effectivePivot(el).x end
        if el._origin then return el._origin.x end
        local ap = el.root and el.root.AnchorPoint
        return ap and ap.X or 0
    elseif channel == "renderoriginy" then
        if el._centerPx then return Anim.effectivePivot(el).y end
        if el._origin then return el._origin.y end
        local ap = el.root and el.root.AnchorPoint
        return ap and ap.Y or 0
    elseif channel == "transformcenterx" then
        if el._centerPx then return el._centerPx.x end
        local w = tonumber(el.w) or 0
        if el._origin then return (tonumber(el._origin.x) or 0) * w end
        local ap = el.root and el.root.AnchorPoint
        return ((ap and ap.X) or 0) * w
    elseif channel == "transformcentery" then
        if el._centerPx then return el._centerPx.y end
        local h = tonumber(el.h) or 0
        if el._origin then return (tonumber(el._origin.y) or 0) * h end
        local ap = el.root and el.root.AnchorPoint
        return ((ap and ap.Y) or 0) * h
    elseif channel == "gradientoriginx" then
        return Anim.radialState(el).origin.x or 0.5
    elseif channel == "gradientoriginy" then
        return Anim.radialState(el).origin.y or 0.5
    elseif channel == "gradientcenterx" then
        return Anim.radialState(el).center.x or 0.5
    elseif channel == "gradientcentery" then
        return Anim.radialState(el).center.y or 0.5
    elseif channel == "geometrycenterx" then
        local g = Anim.geometryOf(el, true)
        return (g and g.center and tonumber(g.center.x)) or 0
    elseif channel == "geometrycentery" then
        local g = Anim.geometryOf(el, true)
        return (g and g.center and tonumber(g.center.y)) or 0
    end
    return 0
end

-- Apply the element's RenderTransformOrigin / Center pivot.  The pivot is
-- normalized (0..1 of the element box) and maps onto the root AnchorPoint;
-- Core.applyAnimOffset compensates the position so the laid-out rect stays
-- put while rotation and UIScale pivot around the anchor.  A pixel pivot
-- (_centerPx) is converted against the element's current size first.
function Anim.applyRenderOrigin(el)
    if not el or el.destroyed or not el.root then return end
    local o = Anim.effectivePivot(el)
    el.root.AnchorPoint = Vector2.new(o.x, o.y)
    Core.applyAnimOffset(el)
end

function Anim.resetRenderOrigin(el)
    if not el or el.destroyed then return end
    el._centerPx = nil
    el._origin = { x = 0, y = 0 }
    Anim.applyRenderOrigin(el)
end

-- Write a channel value to the element (visual only, layout facts unchanged).
function Anim.setChannel(el, channel, value)
    if not el or el.destroyed then return end
    value = tonumber(value) or 0
    -- Radial brush and geometry channels are data channels: they work on
    -- root-less targets (EllipseGeometry objects, root-less state tables)
    -- and never touch visual instances directly.
    if channel == "gradientoriginx" or channel == "gradientoriginy" then
        local rt = Anim.radialState(el)
        if channel == "gradientoriginx" then rt.origin.x = value else rt.origin.y = value end
        if Core.refreshGradientBrush then Core.refreshGradientBrush(el) end
        return
    elseif channel == "gradientcenterx" or channel == "gradientcentery" then
        local rt = Anim.radialState(el)
        if channel == "gradientcenterx" then rt.center.x = value else rt.center.y = value end
        if Core.refreshGradientBrush then Core.refreshGradientBrush(el) end
        return
    elseif channel == "geometrycenterx" or channel == "geometrycentery" then
        local g = Anim.geometryOf(el, true)
        if not g then return end
        if not g.center then g.center = { x = 0, y = 0 } end
        if channel == "geometrycenterx" then g.center.x = value else g.center.y = value end
        if Core.refreshGeometry then Core.refreshGeometry(g) end
        return
    end
    if not el.root then return end
    if channel == "opacity" then
        applyOpacity(el, value)
    elseif channel == "translationx" then
        el._animDX = value
        Core.applyAnimOffset(el)
    elseif channel == "translationy" then
        el._animDY = value
        Core.applyAnimOffset(el)
    elseif channel == "scale" then
        Anim.ensureUIScale(el).Scale = value
    elseif channel == "rotation" then
        el.root.Rotation = value
    elseif channel == "renderoriginx" or channel == "renderoriginy" then
        local cur = el._origin
        if el._centerPx then
            -- Writing the normalized pivot materializes a pixel pivot into
            -- normalized form and clears the pixel override.
            local pv = Anim.effectivePivot(el)
            cur = { x = pv.x, y = pv.y }
            el._origin = cur
            el._centerPx = nil
        elseif not cur then
            local ap = el.root.AnchorPoint
            cur = { x = ap and ap.X or 0, y = ap and ap.Y or 0 }
            el._origin = cur
        end
        if channel == "renderoriginx" then cur.x = value else cur.y = value end
        Anim.applyRenderOrigin(el)
    elseif channel == "transformcenterx" or channel == "transformcentery" then
        local px = el._centerPx
        if not px then
            local w = tonumber(el.w) or 0
            local h = tonumber(el.h) or 0
            local nx, ny
            if el._origin then
                nx = (tonumber(el._origin.x) or 0) * w
                ny = (tonumber(el._origin.y) or 0) * h
            else
                local ap = el.root.AnchorPoint
                nx = ((ap and ap.X) or 0) * w
                ny = ((ap and ap.Y) or 0) * h
            end
            px = { x = nx, y = ny }
            el._centerPx = px
        end
        if channel == "transformcenterx" then px.x = value else px.y = value end
        Anim.applyRenderOrigin(el)
    end
end

-- Map Storyboard.TargetProperty to one or more channel names.
function Anim.parseProperty(prop)
    local s = tostring(prop or "Opacity"):lower():gsub("[%s_%-]", "")
    if s == "opacity" then return { "opacity" } end
    if s == "translationx" or s == "translatex" then return { "translationx" } end
    if s == "translationy" or s == "translatey" then return { "translationy" } end
    if s == "translation" or s == "translate" then return { "translationx", "translationy" } end
    if s == "scale" or s == "scalex" or s == "scaley" then return { "scale" } end
    if s == "rotation" or s == "rotationangle" or s == "angle" then return { "rotation" } end
    -- Pixel pivot channels: CenterX / CenterY scalar Double properties on
    -- RenderTransform objects (CompositeTransform, RotateTransform,
    -- ScaleTransform, SkewTransform) map onto element-local pixel offsets.
    -- Checked before the generic substring rules because names such as
    -- (ScaleTransform.CenterX) also contain "scale".
    local q = s:gsub("[()%.]", "")
    local centerAxis = nil
    if #q >= 7 and q:sub(-7) == "centerx" then
        centerAxis = "x"
    elseif #q >= 7 and q:sub(-7) == "centery" then
        centerAxis = "y"
    end
    if centerAxis then
        local base = q:sub(1, #q - 7)
        base = base:gsub("^uielement", ""):gsub("^frameworkelement", ""):gsub("^rendertransform", "")
        if base == "" or base == "compositetransform" or base == "rotatetransform"
            or base == "scaletransform" or base == "skewtransform" then
            if centerAxis == "x" then return { "transformcenterx" } end
            return { "transformcentery" }
        end
    end
    -- RenderTransform paths such as (UIElement.RenderTransform).(CompositeTransform.TranslateY)
    if s:find("translatex", 1, true) then return { "translationx" } end
    if s:find("translatey", 1, true) then return { "translationy" } end
    if s:find("rotation", 1, true) then return { "rotation" } end
    if s:find("scale", 1, true) then return { "scale" } end
    return nil
end

-- Parse a XAML Point ("x,y" / "x y"), a { x, y } / { X, Y } table or a
-- Vector2 into { x, y }.  Returns nil when the value cannot be parsed.
function Anim.parsePoint(v)
    if typeof(v) == "Vector2" then
        return { x = v.X, y = v.Y }
    end
    if type(v) == "table" then
        local x = tonumber(v.x)
        if x == nil then x = tonumber(v.X) end
        if x == nil then x = tonumber(v[1]) end
        local y = tonumber(v.y)
        if y == nil then y = tonumber(v.Y) end
        if y == nil then y = tonumber(v[2]) end
        if x ~= nil and y ~= nil then return { x = x, y = y } end
        return nil
    end
    if type(v) == "string" then
        local a, b = v:match("^%s*(%-?[%d%.]+)[%s,]+(%-?[%d%.]+)%s*$")
        local x, y = tonumber(a), tonumber(b)
        if x ~= nil and y ~= nil then return { x = x, y = y } end
    end
    return nil
end

-- PointAnimation targets a 2D Point.  Points map onto the visual Translation
-- pair (the default), while RenderTransformOrigin and Center (also in
-- property-path form such as "(UIElement.RenderTransformOrigin)") map onto
-- the normalized rotation/scale pivot channels.  Qualified gradient and
-- geometry targets map onto their dedicated data channels:
--   GradientOrigin / (RadialGradientBrush.GradientOrigin) -> gradientoriginx/y
--   RadialGradientBrush.Center (also prefixed paths)      -> gradientcenterx/y
--   EllipseGeometry.Center (also prefixed paths)          -> geometrycenterx/y
-- A PointAnimation aimed at a transform-qualified CenterX / CenterY
-- (e.g. "(CompositeTransform.CenterX)") drives the element's pixel pivot pair
-- (transformcenterx/transformcentery); bare CenterX stays a scalar Double
-- property handled by Anim.parseProperty.
function Anim.parsePointProperty(prop)
    local s = tostring(prop or "Translation"):lower():gsub("[%s_%-]", ""):gsub("[()%.]", "")
    if s == "" or s == "translation" or s == "translate" then
        return { "translationx", "translationy" }
    end
    if s == "rendertransformorigin" or s == "uielementrendertransformorigin"
        or s == "frameworkelementrendertransformorigin"
        or s == "center" or s == "uielementcenter" or s == "frameworkelementcenter" then
        return { "renderoriginx", "renderoriginy" }
    end
    -- GradientOrigin (suffix match allows property-path prefixes).
    if #s >= 14 and s:sub(-14) == "gradientorigin" then
        return { "gradientoriginx", "gradientoriginy" }
    end
    -- RadialGradientBrush.Center (suffix match allows prefixed paths such as
    -- (Border.Background).(RadialGradientBrush.Center)).
    if #s >= 25 and s:sub(-25) == "radialgradientbrushcenter" then
        return { "gradientcenterx", "gradientcentery" }
    end
    -- EllipseGeometry.Center (also (Path.Data).(EllipseGeometry.Center)).
    if #s >= 21 and s:sub(-21) == "ellipsegeometrycenter" then
        return { "geometrycenterx", "geometrycentery" }
    end
    -- PointAnimation aimed at a transform-qualified CenterX / CenterY drives
    -- the element's pixel pivot pair.
    local axis = nil
    if #s >= 7 and s:sub(-7) == "centerx" then
        axis = "x"
    elseif #s >= 7 and s:sub(-7) == "centery" then
        axis = "y"
    end
    if axis then
        local base = s:sub(1, #s - 7)
        base = base:gsub("^uielement", ""):gsub("^frameworkelement", ""):gsub("^rendertransform", "")
        if base == "compositetransform" or base == "rotatetransform"
            or base == "scaletransform" or base == "skewtransform" then
            return { "transformcenterx", "transformcentery" }
        end
    end
    return nil
end

-- Animate one channel from `from` to `to` with TweenService.  The token's
-- :Cancel() stops the tween and restores the channel's pre-animation value.
-- opts: duration, delay (or beginTime), style, dir, repeatCount, autoReverse,
-- repeatDuration (RepeatBehavior time span in seconds; overrides repeatCount)
function Anim.runChannel(app, el, channel, from, to, opts, onDone)
    if not app or app.destroyed or not isAnimTarget(el) then return nil end
    opts = opts or {}
    local base = Anim.channelValue(el, channel)
    from = tonumber(from) or 0
    to = tonumber(to) or 0
    local duration = math.max(0, tonumber(opts.duration) or 0.3)
    local delayTime = math.max(0, tonumber(opts.delay) or tonumber(opts.beginTime) or 0)
    local repeats = opts.repeatCount or 0
    local reverses = opts.autoReverse == true
    local timeSpan = tonumber(opts.repeatDuration)
    if timeSpan and timeSpan < 0 then timeSpan = 0 end
    if not Anim.enabled(app) or (duration <= 0 and delayTime <= 0) then
        Anim.setChannel(el, channel, reverses and from or to)
        if onDone then pcall(onDone) end
        return nil
    end
    -- AutoReverse without extra repeats plays forward then backward, so the
    -- value ends where it started.
    local finalValue = reverses and from or to
    local token = { el = el, channel = channel, base = base, cancelled = false }
    Anim.setChannel(el, channel, from)
    local nv = Instance.new("NumberValue")
    nv.Value = from
    token.nv = nv
    if not track(app, token) then
        nv:Destroy()
        return nil
    end
    token.conn = nv:GetPropertyChangedSignal("Value"):Connect(function()
        if token.cancelled or el.destroyed then return end
        Anim.setChannel(el, channel, nv.Value)
    end)
    local style = easingStyle(opts.style)
    local dir = opts.dir or Enum.EasingDirection.Out
    local function detach()
        if token.conn then pcall(function() token.conn:Disconnect() end); token.conn = nil end
        if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
    end
    local function stopTweens()
        if token.tween then pcall(function() token.tween:Cancel() end) end
        if token.tailTween then pcall(function() token.tailTween:Cancel() end) end
    end
    local function complete(finalV)
        if token.cancelled then return end
        token.cancelled = true
        token.done = true
        untrack(app, token)
        stopTweens()
        detach()
        if not el.destroyed and not app.destroyed then Anim.setChannel(el, channel, finalV) end
        if token.nv then pcall(function() token.nv:Destroy() end); token.nv = nil end
        if onDone and not app.destroyed then
            local ok, err = pcall(onDone)
            if not ok then app:Warn("anim:ondone", "Animation callback error: " .. tostring(err)) end
        end
    end
    token.Cancel = function()
        if token.cancelled then return end
        token.cancelled = true
        untrack(app, token)
        stopTweens()
        detach()
        if token.nv then pcall(function() token.nv:Destroy() end); token.nv = nil end
        if not el.destroyed and not app.destroyed then Anim.setChannel(el, channel, base) end
    end
    if timeSpan ~= nil then
        -- RepeatBehavior as a time span: whole cycles run in one TweenService
        -- tween; the clipped tail cycle is replayed and snapshotted at the
        -- clip point (delay is not counted in the span).
        local cycleLen = duration * (reverses and 2 or 1)
        local cycles, tail = 0, 0
        if cycleLen > 0 then
            cycles = math.floor((timeSpan + 0.000000001) / cycleLen)
            tail = timeSpan - cycles * cycleLen
            if tail < 0 then tail = 0 end
            if tail <= 0.000000001 then tail = 0 end
        end
        if timeSpan <= 0.000000001 then
            complete(from)
            return token
        end
        local function startTail(tailDelay)
            if token.cancelled then return end
            nv.Value = from
            local t2 = TweenService:Create(nv, TweenInfo.new(duration, style, dir, 0, reverses, tailDelay), { Value = to })
            token.tailTween = t2
            local anchor = os.clock() + tailDelay
            local tailDone = false
            local function clipTail()
                if tailDone or token.cancelled then return end
                tailDone = true
                if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
                complete(nv.Value)
            end
            token.clipConn = RunService.Heartbeat:Connect(function()
                if tailDone or token.cancelled then return end
                local elapsed = os.clock() - anchor
                if elapsed >= 0 and elapsed >= tail - 0.000000001 then
                    clipTail()
                end
            end)
            t2.Completed:Connect(function(state)
                if token.cancelled or tailDone then return end
                if state ~= Enum.PlaybackState.Completed then return end
                tailDone = true
                if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
                complete(reverses and from or to)
            end)
            t2:Play()
        end
        if cycles <= 0 then
            startTail(delayTime)
            return token
        end
        local tw = TweenService:Create(nv, TweenInfo.new(duration, style, dir, cycles - 1, reverses, 0), { Value = to })
        token.tween = tw
        tw.Completed:Connect(function(state)
            if token.cancelled or state ~= Enum.PlaybackState.Completed then return end
            if tail == 0 then
                complete(reverses and from or to)
            else
                startTail(0)
            end
        end)
        if delayTime > 0 then
            -- TweenService applies delayTime before every repeat, so the
            -- BeginTime delay is timed here and the tween starts without one.
            local startClock = os.clock()
            local startedMain = false
            local function startMain()
                if startedMain then return end
                startedMain = true
                if token.clipConn then pcall(function() token.clipConn:Disconnect() end); token.clipConn = nil end
                if not token.cancelled then tw:Play() end
            end
            token.clipConn = RunService.Heartbeat:Connect(function()
                if startedMain or token.cancelled then return end
                if os.clock() - startClock >= delayTime - 0.000000001 then startMain() end
            end)
        else
            tw:Play()
        end
        return token
    end
    local tw = TweenService:Create(nv, TweenInfo.new(duration, style, dir, repeats, reverses, delayTime), { Value = to })
    token.tween = tw
    tw.Completed:Connect(function(state)
        if token.cancelled or state ~= Enum.PlaybackState.Completed then return end
        complete(finalValue)
    end)
    tw:Play()
    return token
end

-- ---- keyframe animations ---------------------------------------------------

local function bezierAxis(a, b, t)
    local u = 1 - t
    return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
end

local function bezierSlope(a, b, t)
    local u = 1 - t
    return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b)
end

-- Exact XAML KeySpline evaluation: cubic bezier with P0=(0,0), P1=(x1,y1),
-- P2=(x2,y2), P3=(1,1).  Solve Bx(t) = p then return By(t).  X control
-- points are clamped to 0..1 (monotone x); Y control points are not clamped
-- so the curve can overshoot.
function Anim.evalKeySpline(x1, y1, x2, y2, p)
    p = tonumber(p) or 0
    if p <= 0 then return 0 end
    if p >= 1 then return 1 end
    x1 = U.clamp(tonumber(x1) or 0, 0, 1)
    x2 = U.clamp(tonumber(x2) or 1, 0, 1)
    y1 = tonumber(y1) or 0
    y2 = tonumber(y2) or 1
    local t = p
    for _ = 1, 8 do
        local x = bezierAxis(x1, x2, t) - p
        if math.abs(x) < 0.000001 then break end
        local dx = bezierSlope(x1, x2, t)
        if math.abs(dx) < 0.000001 then break end
        local nt = t - x / dx
        if nt < 0 then nt = 0 elseif nt > 1 then nt = 1 end
        t = nt
    end
    if math.abs(bezierAxis(x1, x2, t) - p) > 0.00001 then
        local lo, hi = 0, 1
        for _ = 1, 48 do
            t = (lo + hi) * 0.5
            local x = bezierAxis(x1, x2, t)
            if math.abs(x - p) < 0.0000001 then break end
            if x < p then lo = t else hi = t end
        end
    end
    return bezierAxis(y1, y2, t)
end

function Anim.reverseKeySpline(sp)
    return { x1 = 1 - sp.x2, y1 = 1 - sp.y2, x2 = 1 - sp.x1, y2 = 1 - sp.y1 }
end

function Anim.lerpKeyValue(from, to, p, isColor)
    if isColor then
        return Color3.new(
            U.clamp(from.R + (to.R - from.R) * p, 0, 1),
            U.clamp(from.G + (to.G - from.G) * p, 0, 1),
            U.clamp(from.B + (to.B - from.B) * p, 0, 1))
    end
    return from + (to - from) * p
end

function Anim.keyValueDistance(a, b, isColor)
    if isColor then
        local dr = (b.R or 0) - (a.R or 0)
        local dg = (b.G or 0) - (a.G or 0)
        local db = (b.B or 0) - (a.B or 0)
        return math.sqrt(dr * dr + dg * dg + db * db)
    end
    return math.abs((tonumber(b) or 0) - (tonumber(a) or 0))
end

-- Play a keyframe timeline on one channel (numeric or color).  Segments are
-- chained TweenService tweens; Discrete keyframes hold the prior value for
-- the whole segment; KeySpline segments are driven per frame with an exact
-- cubic-bezier evaluation; Paced keyframes distribute their total duration
-- by value distance; AutoReverse and RepeatBehavior expand the timeline.
function Anim.runKeyFrameDriver(app, el, targetRef, keyframes, isColor, opts, onDone)
    if not app or app.destroyed or not isAnimTarget(el) then return nil end
    opts = opts or {}
    local timeScale = tonumber(opts.timeScale) or 1
    if timeScale <= 0 then timeScale = 1 end

    if isColor then
        local obj = Anim.colorTarget(el, targetRef)
        if not obj then return nil, "No color target for " .. tostring(targetRef) end
    end

    local function getVal()
        if isColor then return Anim.colorValue(el, targetRef) end
        return Anim.channelValue(el, targetRef)
    end
    local function setVal(v, owner)
        if isColor then Anim.setColorChannel(el, targetRef, v, owner)
        else Anim.setChannel(el, targetRef, v) end
    end

    local kfs = {}
    local hasPaced = false
    for _, kf in ipairs(keyframes or {}) do
        local v = kf.value
        if isColor then
            if typeof(v) ~= "Color3" then v = Anim.resolveColor(el, v) end
        else
            v = tonumber(v)
        end
        if v ~= nil then
            local style = kf.style
            local dir = kf.dir
            local spline = kf.spline
            if opts.style then
                style = opts.style
                spline = nil
            end
            if opts.dir then dir = opts.dir end
            local rawTime = tonumber(kf.time)
            local paced = (rawTime == nil) and (kf.pacing == "paced" or kf.paced == true)
            if paced then hasPaced = true end
            kfs[#kfs + 1] = {
                time = rawTime,
                paced = paced,
                value = v,
                discrete = kf.discrete == true,
                style = style,
                dir = dir,
                spline = spline,
            }
        end
    end
    if #kfs == 0 then return nil, "No keyframes" end

    local base = getVal()

    -- Paced timing: when every keyframe is paced, distribute the animation
    -- Duration across segments in proportion to value distance from the
    -- previous value (the pre-animation value for the first keyframe).
    if hasPaced then
        local allPaced = true
        for _, kf in ipairs(kfs) do
            if not kf.paced then allPaced = false; break end
        end
        if allPaced then
            local dur = math.max(0, tonumber(opts.duration) or 0.3)
            local total = 0
            local dists = {}
            local prev = base
            for i, kf in ipairs(kfs) do
                local d = Anim.keyValueDistance(prev, kf.value, isColor)
                if d < 0.000001 then d = 0 end
                dists[i] = d
                total = total + d
                prev = kf.value
            end
            local acc = 0
            for i, kf in ipairs(kfs) do
                local frac
                if total > 0.000001 then frac = dists[i] / total else frac = 1 / #kfs end
                acc = acc + frac
                kf.time = dur * acc
            end
        end
    end
    for _, kf in ipairs(kfs) do
        if kf.time == nil then kf.time = 0 end
        kf.paced = nil
        kf.time = math.max(0, kf.time) * timeScale
    end
    table.sort(kfs, function(a, b) return a.time < b.time end)

    local startVal = base
    local curVal = base
    local curTime = 0
    local segs = {}
    for _, kf in ipairs(kfs) do
        local t = kf.time
        if t <= 0.000001 then
            startVal = kf.value
            curVal = kf.value
        elseif t > curTime + 0.000001 then
            segs[#segs + 1] = { d = t - curTime, from = curVal, to = kf.value, discrete = kf.discrete, style = kf.style, dir = kf.dir, spline = kf.spline }
            curTime = t
            curVal = kf.value
        else
            segs[#segs + 1] = { d = 0, from = curVal, to = kf.value, discrete = kf.discrete, style = kf.style, dir = kf.dir, spline = kf.spline }
            curVal = kf.value
        end
    end
    local lastVal = curVal
    local autoReverse = opts.autoReverse == true
    local repeats = opts.repeatCount or 0
    local timeSpanMode = opts.repeatDuration ~= nil
    local timeSpan = 0
    if timeSpanMode then
        timeSpan = math.max(0, tonumber(opts.repeatDuration) or 0) * timeScale
    end
    local finalValue
    if timeSpanMode then finalValue = startVal
    elseif repeats < 0 then finalValue = lastVal
    elseif autoReverse then finalValue = startVal
    else finalValue = lastVal end

    if #segs == 0 then
        if isColor then Anim.releaseColor(el, targetRef) end
        if not el.destroyed then setVal(finalValue) end
        if onDone then pcall(onDone) end
        return nil
    end
    if not Anim.enabled(app) or (timeSpanMode and timeSpan <= 0.000000001) then
        if isColor then Anim.releaseColor(el, targetRef) end
        if not el.destroyed then setVal(finalValue) end
        if onDone then pcall(onDone) end
        return nil
    end

    local cycleSegs = {}
    for _, s in ipairs(segs) do cycleSegs[#cycleSegs + 1] = s end
    if autoReverse then
        for i = #segs, 1, -1 do
            local s = segs[i]
            local dir = s.dir or Enum.EasingDirection.Out
            if dir == Enum.EasingDirection.Out then dir = Enum.EasingDirection.In
            elseif dir == Enum.EasingDirection.In then dir = Enum.EasingDirection.Out end
            cycleSegs[#cycleSegs + 1] = {
                d = s.d, from = s.to, to = s.from, discrete = s.discrete,
                style = s.style, dir = dir,
                spline = s.spline and Anim.reverseKeySpline(s.spline) or nil,
            }
        end
    end
    local cycleDur = 0
    for _, s in ipairs(cycleSegs) do cycleDur = cycleDur + s.d end
    if timeSpanMode and cycleDur <= 0.000001 then
        if isColor then Anim.releaseColor(el, targetRef) end
        if not el.destroyed then setVal(finalValue) end
        if onDone then pcall(onDone) end
        return nil
    end
    local cycles = timeSpanMode and math.huge or ((repeats < 0) and math.huge or (1 + repeats))
    local delayTime = math.max(0, tonumber(opts.delay) or 0)
    local activeLeft = timeSpan

    local token = { el = el, channel = targetRef, base = base, cancelled = false }
    if not track(app, token) then
        if isColor then Anim.releaseColor(el, targetRef) end
        return nil
    end
    if isColor then Anim.claimColor(el, targetRef, token) end
    setVal(startVal, token)
    local cycleIndex, segIndex = 0, 0
    local finished = false

    local function clearActive()
        local act = token.active
        token.active = nil
        if not act then return end
        if act.conn then pcall(function() act.conn:Disconnect() end) end
        if act.clipConn then pcall(function() act.clipConn:Disconnect() end) end
        if act.nv then pcall(function() act.nv:Destroy() end) end
    end
    token.Cancel = function()
        if token.cancelled then return end
        token.cancelled = true
        untrack(app, token)
        local act = token.active
        if act then
            if act.tween then pcall(function() act.tween:Cancel() end) end
            clearActive()
        end
        if isColor then
            if not Anim.colorSuperseded(el, targetRef, token) then
                Anim.releaseColor(el, targetRef, token)
                if not el.destroyed and not app.destroyed then setVal(base) end
            end
        elseif not el.destroyed and not app.destroyed then
            setVal(base)
        end
    end

    local function finish(valueOverride)
        if finished or token.cancelled then return end
        finished = true
        token.done = true
        token.cancelled = true
        untrack(app, token)
        clearActive()
        local fv = valueOverride
        if fv == nil then fv = finalValue end
        if isColor then
            if not Anim.colorSuperseded(el, targetRef, token) then
                Anim.releaseColor(el, targetRef, token)
                if not el.destroyed and not app.destroyed then setVal(fv) end
            end
        elseif not el.destroyed and not app.destroyed then
            setVal(fv)
        end
        if onDone and not app.destroyed then
            local ok, err = pcall(onDone)
            if not ok then app:Warn("anim:ondone", "Animation callback error: " .. tostring(err)) end
        end
    end

    local function advance()
        segIndex = segIndex + 1
        if segIndex > #cycleSegs then
            cycleIndex = cycleIndex + 1
            if repeats < 0 or cycleIndex < cycles then
                segIndex = 1
            else
                return false
            end
        end
        return true
    end

    local function runNext(delay)
        if token.cancelled then return end
        local pendingDelay = delay or 0
        while true do
            if not advance() then finish(); return end
            local seg = cycleSegs[segIndex]
            if seg.d <= 0.000001 then
                setVal(seg.to, token)
            elseif timeSpanMode and activeLeft < seg.d - 0.000000001 then
                -- RepeatBehavior time span ends inside this segment: hold the
                -- value reached at the clip point.
                if seg.discrete then
                    finish(seg.from)
                elseif seg.spline then
                    setVal(seg.from, token)
                    local act = { spline = true }
                    token.active = act
                    local sp = seg.spline
                    local clipLeft = activeLeft
                    local anchor = os.clock() + pendingDelay
                    pendingDelay = 0
                    local conn
                    conn = RunService.Heartbeat:Connect(function()
                        if token.cancelled or finished then
                            if conn then pcall(function() conn:Disconnect() end); conn = nil end
                            return
                        end
                        local elapsed = os.clock() - anchor
                        if elapsed >= clipLeft - 0.000000001 then
                            if conn then pcall(function() conn:Disconnect() end); conn = nil end
                            act.conn = nil
                            if token.active == act then token.active = nil end
                            if el.destroyed then return end
                            local p = math.max(0, math.min(1, clipLeft / seg.d))
                            local eased = Anim.evalKeySpline(sp.x1, sp.y1, sp.x2, sp.y2, p)
                            finish(Anim.lerpKeyValue(seg.from, seg.to, eased, isColor))
                            return
                        end
                        local p = math.min(1, elapsed / seg.d)
                        local eased = Anim.evalKeySpline(sp.x1, sp.y1, sp.x2, sp.y2, p)
                        setVal(Anim.lerpKeyValue(seg.from, seg.to, eased, isColor), token)
                    end)
                    act.conn = conn
                else
                    setVal(seg.from, token)
                    local nv
                    if isColor then nv = Instance.new("Color3Value") else nv = Instance.new("NumberValue") end
                    nv.Value = seg.from
                    local style = seg.style or Enum.EasingStyle.Linear
                    local dir = seg.dir or Enum.EasingDirection.Out
                    local tDelay = pendingDelay
                    pendingDelay = 0
                    local tw = TweenService:Create(nv, TweenInfo.new(seg.d, style, dir, 0, false, tDelay), { Value = seg.to })
                    local act = { nv = nv, tween = tw }
                    token.active = act
                    if not seg.discrete then
                        act.conn = nv:GetPropertyChangedSignal("Value"):Connect(function()
                            if token.cancelled or finished then return end
                            setVal(nv.Value, token)
                        end)
                    end
                    local clipLeft = activeLeft
                    local clipAnchor = os.clock() + tDelay
                    local clipped = false
                    act.clipConn = RunService.Heartbeat:Connect(function()
                        if token.cancelled or finished or clipped then return end
                        local elapsed = os.clock() - clipAnchor
                        if elapsed >= 0 and elapsed >= clipLeft - 0.000000001 then
                            clipped = true
                            if act.clipConn then pcall(function() act.clipConn:Disconnect() end); act.clipConn = nil end
                            if act.conn then pcall(function() act.conn:Disconnect() end); act.conn = nil end
                            local held = nv.Value
                            if seg.discrete then held = seg.from end
                            pcall(function() tw:Cancel() end)
                            if el.destroyed then return end
                            finish(held)
                        end
                    end)
                    tw.Completed:Connect(function(state)
                        if token.cancelled or finished or clipped then return end
                        if state ~= Enum.PlaybackState.Completed then return end
                        clipped = true
                        if act.clipConn then pcall(function() act.clipConn:Disconnect() end); act.clipConn = nil end
                        if act.conn then pcall(function() act.conn:Disconnect() end); act.conn = nil end
                        if el.destroyed then return end
                        finish(seg.discrete and seg.from or seg.to)
                    end)
                    tw:Play()
                end
                return
            elseif seg.spline and not seg.discrete then
                setVal(seg.from, token)
                local act = { spline = true }
                token.active = act
                local anchor = os.clock() + pendingDelay
                pendingDelay = 0
                local sp = seg.spline
                local conn
                conn = RunService.Heartbeat:Connect(function()
                    if token.cancelled or finished then
                        if conn then pcall(function() conn:Disconnect() end); conn = nil end
                        return
                    end
                    local elapsed = os.clock() - anchor
                    if elapsed < 0 then return end
                    local p = elapsed / seg.d
                    if p >= 1 then
                        if conn then pcall(function() conn:Disconnect() end); conn = nil end
                        act.conn = nil
                        if token.active == act then token.active = nil end
                        if el.destroyed then return end
                        setVal(seg.to, token)
                        if timeSpanMode then
                            activeLeft = activeLeft - seg.d
                            if activeLeft <= 0.000000001 then finish(seg.to); return end
                        end
                        runNext(0)
                        return
                    end
                    local eased = Anim.evalKeySpline(sp.x1, sp.y1, sp.x2, sp.y2, p)
                    setVal(Anim.lerpKeyValue(seg.from, seg.to, eased, isColor), token)
                end)
                act.conn = conn
                return
            else
                setVal(seg.from, token)
                local nv
                if isColor then nv = Instance.new("Color3Value") else nv = Instance.new("NumberValue") end
                nv.Value = seg.from
                local style = seg.style or Enum.EasingStyle.Linear
                local dir = seg.dir or Enum.EasingDirection.Out
                local tDelay = pendingDelay
                pendingDelay = 0
                local tw = TweenService:Create(nv, TweenInfo.new(seg.d, style, dir, 0, false, tDelay), { Value = seg.to })
                local act = { nv = nv, tween = tw }
                token.active = act
                if not seg.discrete then
                    act.conn = nv:GetPropertyChangedSignal("Value"):Connect(function()
                        if token.cancelled or finished then return end
                        setVal(nv.Value, token)
                    end)
                end
                tw.Completed:Connect(function(state)
                    if token.cancelled or finished then return end
                    if state ~= Enum.PlaybackState.Completed then return end
                    if token.active == act then token.active = nil end
                    if act.conn then pcall(function() act.conn:Disconnect() end); act.conn = nil end
                    if act.nv then pcall(function() act.nv:Destroy() end); act.nv = nil end
                    if el.destroyed then return end
                    setVal(seg.to, token)
                    if timeSpanMode then
                        activeLeft = activeLeft - seg.d
                        if activeLeft <= 0.000000001 then finish(seg.to); return end
                    end
                    runNext(0)
                end)
                tw:Play()
                return
            end
        end
    end

    runNext(delayTime)
    return token
end

-- Discrete object timeline (ObjectAnimationUsingKeyFrames).  Values switch
-- instantly at each keyframe's KeyTime and hold until the next one; the last
-- value is held to the end of the Duration.  RepeatBehavior repeats the
-- timeline (Forever loops until stopped) and AutoReverse appends a reversed
-- leg per cycle, stepping back through the key times and finishing on the
-- pre-animation value.  A RepeatBehavior time span stops the timeline after
-- that many seconds and holds the value at the active end.  Cancel restores
-- the captured pre-animation value.
function Anim.runObjectKeyFrameDriver(app, el, targetProp, keyframes, opts, onDone)
    if not app or app.destroyed or not el or el.destroyed or not el.root then return nil end
    opts = opts or {}
    local prop = tostring(targetProp or "")
    local timeScale = tonumber(opts.timeScale) or 1
    if timeScale <= 0 then timeScale = 1 end
    local kfs = {}
    for i, kf in ipairs(keyframes or {}) do
        local v = kf.value
        if v ~= nil then
            kfs[#kfs + 1] = {
                time = math.max(0, (tonumber(kf.time) or 0) * timeScale),
                value = v,
                order = i,
            }
        end
    end
    if #kfs == 0 then return nil, "No keyframes" end
    table.sort(kfs, function(a, b)
        if a.time == b.time then return a.order < b.order end
        return a.time < b.time
    end)

    -- A keyframe carrying a RadialGradientBrush spec is a brush object value:
    -- assign it through Core.setProp (background / border / fill properties)
    -- instead of the color-channel path.
    local hasBrushSpec = false
    for _, kf in ipairs(kfs) do
        if Core.isRadialBrush(kf.value) then hasBrushSpec = true; break end
    end
    local colorRole = Anim.parseColorProperty(prop)
    if hasBrushSpec then colorRole = nil end
    if colorRole and not Anim.colorTarget(el, colorRole) then colorRole = nil end
    local channels = nil
    if not colorRole then channels = Anim.parseProperty(prop) end

    local autoReverse = opts.autoReverse == true
    local repeats = tonumber(opts.repeatCount) or 0
    local timeSpanMode = opts.repeatDuration ~= nil
    local duration = math.max(0, tonumber(opts.duration) or 0.3) * timeScale
    local legLen = math.max(duration, kfs[#kfs].time)
    local cycleLen = legLen * (autoReverse and 2 or 1)

    local startIdx = 0
    for i, kf in ipairs(kfs) do
        if kf.time <= 0.000001 then startIdx = i end
    end

    local function valueIndexAt(u)
        local idx = 0
        for i, kf in ipairs(kfs) do
            if kf.time <= u + 0.000000001 then idx = i else break end
        end
        return idx
    end

    local timeSpan = 0
    local finalIdx, finalIsBase
    local cycles, totalTime
    if timeSpanMode then
        -- Active duration is the time span: hold the value reached at the
        -- active end (exact multiples land on the end of the forward or
        -- reversed leg; a clipped point maps through the AutoReverse leg).
        timeSpan = math.max(0, tonumber(opts.repeatDuration) or 0) * timeScale
        local rem = (cycleLen > 0) and (timeSpan % cycleLen) or 0
        local uEnd
        if timeSpan <= 0.000000001 then
            uEnd = 0
        elseif rem <= 0.000000001 or cycleLen - rem <= 0.000000001 then
            uEnd = autoReverse and 0 or legLen
        elseif autoReverse and rem >= legLen then
            uEnd = (2 * legLen) - rem
        else
            uEnd = rem
        end
        finalIdx = valueIndexAt(uEnd)
        finalIsBase = (finalIdx == 0)
        totalTime = timeSpan
    else
        cycles = (repeats < 0) and math.huge or (1 + repeats)
        if cycles < 1 then cycles = 1 end
        totalTime = cycleLen * cycles
        finalIdx = #kfs
        if repeats >= 0 and autoReverse then finalIdx = startIdx end
        finalIsBase = autoReverse and repeats >= 0 and startIdx == 0
    end

    local token
    local function applyValue(v, owner)
        if el.destroyed then return end
        if colorRole then
            local c = Anim.resolveColor(el, v)
            if c then Anim.setColorChannel(el, colorRole, c, owner) end
        elseif channels then
            local n = tonumber(v)
            if n == nil and type(v) == "boolean" then n = v and 1 or 0 end
            if n ~= nil then
                for _, ch in ipairs(channels) do Anim.setChannel(el, ch, n) end
            end
        else
            local pn = Core.canonName(prop)
            Core.setProp(el, pn, v, true)
            if Anim.reassertColors then Anim.reassertColors(el) end
            Core.invalidate(el)
        end
    end

    local baseInfo
    if colorRole then
        baseInfo = { color = Anim.colorValue(el, colorRole) }
    elseif channels then
        baseInfo = { channels = {} }
        for _, ch in ipairs(channels) do baseInfo.channels[ch] = Anim.channelValue(el, ch) end
    else
        local pn = Core.canonName(prop)
        baseInfo = { prop = pn, had = (el.props[pn] ~= nil), value = el.props[pn] }
    end

    local function applyBase(owner)
        if el.destroyed then return end
        if colorRole then
            if baseInfo.color then Anim.setColorChannel(el, colorRole, baseInfo.color, owner) end
        elseif channels then
            for _, ch in ipairs(channels) do Anim.setChannel(el, ch, baseInfo.channels[ch]) end
        else
            if baseInfo.had then
                Core.setProp(el, baseInfo.prop, baseInfo.value, true)
            else
                el.props[baseInfo.prop] = nil
                if (baseInfo.prop == "RenderTransformOrigin" or baseInfo.prop == "Center") and Anim.resetRenderOrigin then
                    Anim.resetRenderOrigin(el)
                end
                local def = el.def
                if def and def.set then pcall(def.set, el, baseInfo.prop, nil) end
                if def and def.apply then pcall(def.apply, el) end
            end
            Core.invalidate(el)
        end
    end

    local function applyIndex(idx, owner)
        if idx <= 0 then
            -- Base intervals inside the timeline (before the first keyframe
            -- or the AutoReverse return leg) release the color override so a
            -- refresh re-applies the base color from props, matching the
            -- pre-keyframe state of a one-way timeline.
            if colorRole and owner then
                if Anim.colorSuperseded(el, colorRole, owner) then return end
                Anim.releaseColor(el, colorRole, owner)
            end
            applyBase(nil)
        else
            applyValue(kfs[idx].value, owner)
        end
    end

    if not Anim.enabled(app) or legLen <= 0.000001
        or (timeSpanMode and timeSpan <= 0.000000001) then
        if finalIsBase then
            applyBase(nil)
        else
            applyValue(kfs[finalIdx].value, nil)
        end
        if onDone then pcall(onDone) end
        return nil
    end

    token = { el = el, channel = "object:" .. prop, prop = prop, cancelled = false }
    token.baseInfo = baseInfo
    if not track(app, token) then
        if colorRole then Anim.releaseColor(el, colorRole, token) end
        return nil
    end
    if colorRole then Anim.claimColor(el, colorRole, token) end

    local finished = false
    local function stopConn()
        if token.conn then
            pcall(function() token.conn:Disconnect() end)
            token.conn = nil
        end
    end
    local function finish()
        if finished or token.cancelled then return end
        finished = true
        token.done = true
        token.cancelled = true
        untrack(app, token)
        stopConn()
        if not el.destroyed and not app.destroyed then
            if finalIsBase then
                if colorRole then
                    if not Anim.colorSuperseded(el, colorRole, token) then
                        Anim.releaseColor(el, colorRole, token)
                        applyBase(nil)
                    end
                else
                    applyBase(nil)
                end
            elseif colorRole then
                if not Anim.colorSuperseded(el, colorRole, token) then
                    Anim.releaseColor(el, colorRole, token)
                    local c = Anim.resolveColor(el, kfs[finalIdx].value)
                    if c then Anim.setColorChannel(el, colorRole, c) end
                end
            else
                applyValue(kfs[finalIdx].value, nil)
            end
        end
        if onDone and not app.destroyed then
            local ok, err = pcall(onDone)
            if not ok then app:Warn("anim:ondone", "Animation callback error: " .. tostring(err)) end
        end
    end
    token.Cancel = function()
        if token.cancelled then return end
        token.cancelled = true
        untrack(app, token)
        stopConn()
        if colorRole then
            if not Anim.colorSuperseded(el, colorRole, token) then
                Anim.releaseColor(el, colorRole, token)
                if not el.destroyed and not app.destroyed then applyBase(nil) end
            end
        elseif not el.destroyed and not app.destroyed then
            applyBase(nil)
        end
    end

    local startClock = os.clock() + math.max(0, tonumber(opts.delay) or 0)
    local lastIdx = -1
    token.conn = RunService.Heartbeat:Connect(function()
        if token.cancelled or finished then return end
        local elapsed = os.clock() - startClock
        if elapsed < 0 then return end
        if elapsed >= totalTime - 0.000000001 then
            finish()
            return
        end
        local ct = elapsed % cycleLen
        local u = ct
        if autoReverse and ct >= legLen then
            u = (2 * legLen) - ct
        end
        local idx = valueIndexAt(u)
        if idx ~= lastIdx then
            lastIdx = idx
            applyIndex(idx, token)
        end
    end)
    return token
end

-- PointAnimation: two parallel channel tweens (x and y) built from the same
-- From/To/By point.  The runtime maps the Point onto the visual Translation
-- pair, so the target property defaults to Translation.
function Anim.runPointAnimation(app, el, spec, opts)
    if not app or app.destroyed or not isAnimTarget(el) then return {} end
    opts = opts or {}
    local channels = Anim.parsePointProperty(spec.targetProperty or "Translation")
    if not channels then
        return nil, "Unsupported point property: " .. tostring(spec.targetProperty or "Translation")
    end
    local base = { x = Anim.channelValue(el, channels[1]), y = Anim.channelValue(el, channels[2]) }
    local fromSpec = Anim.parsePoint(spec.from)
    local toSpec = Anim.parsePoint(spec.to)
    local bySpec = Anim.parsePoint(spec.by)
    local from = fromSpec or base
    local to = toSpec
    if to == nil and bySpec ~= nil then
        to = { x = from.x + bySpec.x, y = from.y + bySpec.y }
    end
    if to == nil then to = from end
    local speed = tonumber(opts.speed) or 1
    if speed <= 0 then speed = 1 end
    local tokens = {}
    for i, ch in ipairs(channels) do
        local key = (i == 1) and "x" or "y"
        local token = Anim.runChannel(app, el, ch, from[key], to[key], {
            duration = (spec.duration or 0.3) / speed,
            delay = (spec.beginTime or 0) / speed,
            style = opts.style,
            dir = opts.dir,
            repeatCount = spec.repeatCount or 0,
            repeatDuration = spec.repeatDuration and (spec.repeatDuration / speed) or nil,
            autoReverse = spec.autoReverse == true,
        })
        if token then tokens[#tokens + 1] = token end
    end
    return tokens
end

-- PointAnimationUsingKeyFrames: both axes share the same key times.  Paced
-- timing weights segments by the Euclidean distance between consecutive
-- points (the first segment starts at the current translation offset).
function Anim.runPointKeyFrameSpec(app, el, targetProperty, keyframes, opts, onDone)
    if not app or app.destroyed or not isAnimTarget(el) then return nil end
    opts = opts or {}
    local channels = Anim.parsePointProperty(targetProperty or "Translation")
    if not channels then
        return nil, "Unsupported point property: " .. tostring(targetProperty or "Translation")
    end
    local kfs = {}
    local hasPaced = false
    for _, kf in ipairs(keyframes or {}) do
        local p = Anim.parsePoint(kf.value)
        if p then
            local rawTime = tonumber(kf.time)
            local paced = (rawTime == nil) and (kf.pacing == "paced" or kf.paced == true)
            if paced then hasPaced = true end
            kfs[#kfs + 1] = {
                time = rawTime, paced = paced, x = p.x, y = p.y,
                discrete = kf.discrete == true, style = kf.style, dir = kf.dir, spline = kf.spline,
            }
        end
    end
    if #kfs == 0 then return nil, "No keyframes" end

    if hasPaced then
        local allPaced = true
        for _, kf in ipairs(kfs) do
            if not kf.paced then allPaced = false; break end
        end
        if allPaced then
            local dur = math.max(0, tonumber(opts.duration) or 0.3)
            local total = 0
            local dists = {}
            local prev = { x = Anim.channelValue(el, channels[1]), y = Anim.channelValue(el, channels[2]) }
            for i, kf in ipairs(kfs) do
                local dx = kf.x - prev.x
                local dy = kf.y - prev.y
                local d = math.sqrt(dx * dx + dy * dy)
                if d < 0.000001 then d = 0 end
                dists[i] = d
                total = total + d
                prev = { x = kf.x, y = kf.y }
            end
            local acc = 0
            for i, kf in ipairs(kfs) do
                local frac
                if total > 0.000001 then frac = dists[i] / total else frac = 1 / #kfs end
                acc = acc + frac
                kf.time = dur * acc
            end
        end
    end

    local kx, ky = {}, {}
    for i, kf in ipairs(kfs) do
        local t = kf.time
        if t == nil then t = 0 end
        kx[i] = { time = t, value = kf.x, discrete = kf.discrete, style = kf.style, dir = kf.dir, spline = kf.spline }
        ky[i] = { time = t, value = kf.y, discrete = kf.discrete, style = kf.style, dir = kf.dir, spline = kf.spline }
    end
    local shared = {}
    for k, v in pairs(opts) do shared[k] = v end
    local tokX, errX = Anim.runKeyFrameDriver(app, el, channels[1], kx, false, shared)
    if errX then return nil, errX end
    local tokY, errY = Anim.runKeyFrameDriver(app, el, channels[2], ky, false, shared)
    if errY then
        if tokX and tokX.Cancel then pcall(tokX.Cancel) end
        return nil, errY
    end
    local tokens = {}
    if tokX then tokens[#tokens + 1] = tokX end
    if tokY then tokens[#tokens + 1] = tokY end
    if #tokens == 0 and onDone then pcall(onDone) end
    return tokens
end

-- Run a keyframe animation descriptor (from Loader) on its target.
function Anim.runKeyFrameSpec(app, el, spec, opts)
    opts = opts or {}
    local speed = tonumber(opts.speed) or 1
    if speed <= 0 then speed = 1 end
    local timeScale = 1 / speed
    local isColor = spec.kind == "colorKeyframes"
    local common = {
        timeScale = timeScale,
        duration = spec.duration or 0.3,
        delay = (spec.beginTime or 0) * timeScale,
        autoReverse = spec.autoReverse == true,
        repeatCount = spec.repeatCount or 0,
        repeatDuration = spec.repeatDuration,
        style = opts.style,
        dir = opts.dir,
    }
    local tokens = {}
    if spec.kind == "objectKeyframes" then
        local tok, oerr = Anim.runObjectKeyFrameDriver(app, el, spec.targetProperty, spec.keyframes, common)
        if oerr then return nil, oerr end
        if tok then tokens[#tokens + 1] = tok end
        return tokens
    end
    if spec.kind == "pointKeyframes" then
        local toks, perr = Anim.runPointKeyFrameSpec(app, el, spec.targetProperty, spec.keyframes, common)
        if perr then return nil, perr end
        if toks then
            for _, t in ipairs(toks) do tokens[#tokens + 1] = t end
        end
        return tokens
    end
    if isColor then
        local role = Anim.parseColorProperty(spec.targetProperty or "Background")
        if not role then return nil, "Unsupported color property: " .. tostring(spec.targetProperty) end
        local tok, err = Anim.runKeyFrameDriver(app, el, role, spec.keyframes, true, common)
        if err then return nil, err end
        if tok then tokens[#tokens + 1] = tok end
    else
        local channels = Anim.parseProperty(spec.targetProperty or "Opacity")
        if not channels then return nil, "Unsupported storyboard property: " .. tostring(spec.targetProperty) end
        for _, ch in ipairs(channels) do
            local tok, err = Anim.runKeyFrameDriver(app, el, ch, spec.keyframes, false, common)
            if err then return nil, err end
            if tok then tokens[#tokens + 1] = tok end
        end
    end
    return tokens
end

-- ---- storyboards ----------------------------------------------------------

function Anim.resolveStoryboard(app, spec)
    if type(spec) == "string" then
        local r = app and app.resources and app.resources[spec]
        if type(r) == "table" and r.__storyboard then return r end
        r = app and app._storyboards and app._storyboards[spec]
        if type(r) == "table" and r.__storyboard then return r end
        return nil, "Unknown storyboard: " .. tostring(spec)
    end
    if type(spec) == "table" and spec.__storyboard then return spec end
    return nil, "Not a Storyboard: " .. tostring(spec)
end

-- Play a Storyboard resource (key or definition table).  opts.target is the
-- default target for animations that omit Storyboard.TargetName; opts.speed
-- multiplies playback speed; opts.style / opts.dir override easing.
-- Returns a handle with :Stop() and :IsRunning().
function Anim.playStoryboard(app, spec, opts)
    if not app or app.destroyed then return nil end
    opts = opts or {}
    local def, err = Anim.resolveStoryboard(app, spec)
    if not def then
        app:Warn("storyboard:" .. tostring(spec), tostring(err))
        return nil
    end
    local handle = { key = def.key, name = def.key, tokens = {}, stopped = false }
    local speed = tonumber(opts.speed) or 1
    if speed <= 0 then speed = 1 end
    for _, a in ipairs(def.animations or {}) do
        local target = nil
        if a.targetName and a.targetName ~= "" then
            target = app:Find(a.targetName)
            if not target and opts.target and Core.find then
                target = Core.find(opts.target, a.targetName)
            end
            if not target then
                app:Warn("storyboard:" .. tostring(def.key) .. ":" .. tostring(a.targetName), "Storyboard target not found: " .. tostring(a.targetName))
            end
        else
            target = opts.target
        end
        if target then
            if a.keyframes then
                local toks, kerr = Anim.runKeyFrameSpec(app, target, a, { speed = speed, style = opts.style, dir = opts.dir })
                if toks then
                    for _, t in ipairs(toks) do handle.tokens[#handle.tokens + 1] = t end
                else
                    app:Warn("storyboard:" .. tostring(def.key) .. ":" .. tostring(a.targetProperty or a.kind),
                        kerr or ("Unsupported keyframe animation: " .. tostring(a.targetProperty)))
                end
            elseif a.kind == "point" then
                local toks, perr = Anim.runPointAnimation(app, target, a, { speed = speed, style = opts.style, dir = opts.dir })
                if toks then
                    for _, t in ipairs(toks) do handle.tokens[#handle.tokens + 1] = t end
                else
                    app:Warn("storyboard:" .. tostring(def.key) .. ":" .. tostring(a.targetProperty or a.kind),
                        perr or ("Unsupported point animation: " .. tostring(a.targetProperty)))
                end
            elseif a.kind == "color" then
                local role = Anim.parseColorProperty(a.targetProperty or "Background")
                if not role then
                    app:Warn("storyboard:" .. tostring(def.key) .. ":" .. tostring(a.targetProperty),
                        "Unsupported color property: " .. tostring(a.targetProperty))
                else
                    local fromC = a.from ~= nil and Anim.resolveColor(target, a.from) or Anim.colorValue(target, role)
                    local toC = a.to ~= nil and Anim.resolveColor(target, a.to) or fromC
                    if fromC == nil then fromC = Color3.new(0, 0, 0) end
                    if toC == nil then toC = fromC end
                    local token = Anim.runColorChannel(app, target, role, fromC, toC, {
                        duration = (a.duration or 0.3) / speed,
                        delay = (a.beginTime or 0) / speed,
                        style = opts.style,
                        dir = opts.dir,
                        repeatCount = a.repeatCount or 0,
                        repeatDuration = a.repeatDuration and (a.repeatDuration / speed) or nil,
                        autoReverse = a.autoReverse == true,
                    })
                    if token then handle.tokens[#handle.tokens + 1] = token end
                end
            else
                local channels = Anim.parseProperty(a.targetProperty)
                if not channels then
                    app:Warn("storyboard:" .. tostring(def.key) .. ":" .. tostring(a.targetProperty), "Unsupported storyboard property: " .. tostring(a.targetProperty))
                else
                    for _, ch in ipairs(channels) do
                        local from = a.from
                        if from == nil then from = Anim.channelValue(target, ch) end
                        local to = a.to
                        if to == nil and a.by ~= nil then to = from + a.by end
                        if to == nil then to = from end
                        local token = Anim.runChannel(app, target, ch, from, to, {
                            duration = (a.duration or 0.3) / speed,
                            delay = (a.beginTime or 0) / speed,
                            style = opts.style,
                            dir = opts.dir,
                            repeatCount = a.repeatCount or 0,
                            repeatDuration = a.repeatDuration and (a.repeatDuration / speed) or nil,
                            autoReverse = a.autoReverse == true,
                        })
                        if token then handle.tokens[#handle.tokens + 1] = token end
                    end
                end
            end
        end
    end
    handle.IsRunning = function()
        for _, t in ipairs(handle.tokens) do
            if t and not t.cancelled and not t.done then return true end
        end
        return false
    end
    handle.Stop = function()
        if handle.stopped then return end
        handle.stopped = true
        for _, t in ipairs(handle.tokens) do
            if t and t.Cancel then pcall(t.Cancel) end
        end
    end
    return handle
end


--==========================================================================
-- App : window / root layout host, theme switching, bindings, dialogs
--==========================================================================

App._count = 0
App.__index = App

function App.new(opts)
    opts = opts or {}
    local self = setmetatable({}, App)
    self.opts = opts
    self.theme = (tostring(opts.Theme or opts.RequestedTheme or "Dark"):lower() == "light") and "Light" or "Dark"
    self.accent = Theme.parseAccent(opts.Accent)
    self.accentShades = Theme.shades(self.accent)
    self.warnings = {}
    self.warned = {}
    self.handlers = opts.Handlers or {}
    self.globalHandlers = {}
    self.named = {}
    self.resources = {}
    self.dialogs = {}
    self.layoutHooks = {}
    self._tweens = {}
    self.animations = opts.Animations ~= false
    self.exitAnimations = opts.ExitAnimations ~= false
    self.data = opts.Data or opts.DataContext or {}
    self.suspended = true
    self.inLayout = false
    self.destroyed = false
    self.xamlRoot = nil
    self.contentEl = nil

    for k, v in pairs(opts.Resources or {}) do self.resources[k] = v end

    App._count = App._count + 1
    self.id = App._count
    if getgenv then getgenv().WinUI_LastApp = self end

    local parent
    local container = opts.Container
    local W = opts.Width or opts.width
    local H = opts.Height or opts.height
    local gui = nil
    local root = Instance.new("Frame")
    root.Name = opts.Name or ("WinUI_App_" .. tostring(self.id))
    root.BackgroundTransparency = 1
    root.BorderSizePixel = 0
    root.Active = false
    if container then
        parent = container
        if not W and container.AbsoluteSize and container.AbsoluteSize.X > 0 then W = math.floor(container.AbsoluteSize.X) end
        if not H and container.AbsoluteSize and container.AbsoluteSize.Y > 0 then H = math.floor(container.AbsoluteSize.Y) end
        root.Position = UDim2.fromOffset(0, 0)
        if opts.Width or opts.Height or opts.width or opts.height then
            root.Size = UDim2.fromOffset(W or 900, H or 600)
        else
            root.Size = UDim2.fromScale(1, 1)
        end
        root.Parent = container
    else
        gui = Instance.new("ScreenGui")
        gui.Name = "WinUI_ScreenGui_" .. tostring(self.id)
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.DisplayOrder = opts.DisplayOrder or 100
        local okParent = pcall(function()
            gui.Parent = opts.Parent or (gethui and gethui()) or CoreGui
        end)
        if not okParent or not gui.Parent then
            local players = game:GetService("Players")
            gui.Parent = players.LocalPlayer:WaitForChild("PlayerGui")
        end
        root.AnchorPoint = Vector2.new(0.5, 0.5)
        root.Position = UDim2.fromScale(0.5, 0.5)
        root.Size = UDim2.fromOffset(W or 900, H or 600)
        root.Parent = gui
    end
    self.gui = gui
    self.root = root
    self.width = math.floor(W or 900)
    self.height = math.floor(H or 600)

    local bg = Instance.new("Frame")
    bg.Name = "Background"
    bg.BackgroundTransparency = 1
    bg.BorderSizePixel = 0
    bg.Size = UDim2.fromScale(1, 1)
    bg.Position = UDim2.fromOffset(0, 0)
    bg.Active = false
    bg.ZIndex = 0
    bg.Parent = root
    self.bgFrame = bg
    local bgCorner = Instance.new("UICorner")
    bgCorner.CornerRadius = UDim.new(0, U.toNumber(opts.CornerRadius, 0) or 0)
    bgCorner.Parent = bg
    self.bgSpec = opts.Background or "@SolidBackgroundFillColorBaseBrush"

    local contentLayer = Instance.new("Frame")
    contentLayer.Name = "ContentLayer"
    contentLayer.BackgroundTransparency = 1
    contentLayer.BorderSizePixel = 0
    contentLayer.Size = UDim2.fromScale(1, 1)
    contentLayer.Position = UDim2.fromOffset(0, 0)
    contentLayer.Active = false
    contentLayer.ZIndex = 1
    contentLayer.Parent = root
    self.contentLayer = contentLayer

    local overlayLayer = Instance.new("Frame")
    overlayLayer.Name = "OverlayLayer"
    overlayLayer.BackgroundTransparency = 1
    overlayLayer.BorderSizePixel = 0
    overlayLayer.Size = UDim2.fromScale(1, 1)
    overlayLayer.Position = UDim2.fromOffset(0, 0)
    overlayLayer.Active = false
    overlayLayer.ZIndex = 500
    overlayLayer.Parent = root
    self.overlayLayer = overlayLayer

    self:ApplyBackground()

    Loader.buildApp(self, opts)

    self.suspended = false
    self:Relayout()
    -- Fire Loaded handlers after the first layout pass.
    local loaded = {}
    self:EachRoot(function(r)
        Core.walk(r, function(e)
            if Core.hasHandler(e, "Loaded") then loaded[#loaded + 1] = e end
        end)
    end)
    for _, e in ipairs(loaded) do Core.fire(e, "Loaded") end
    if type(opts.OnLoaded) == "function" then
        local ok, err = xpcall(opts.OnLoaded, debug.traceback, self)
        if not ok then self:Warn("OnLoaded", "OnLoaded error: " .. tostring(err)) end
    end
    return self
end

function App:EachRoot(fn)
    if self.xamlRoot then fn(self.xamlRoot) end
    for i = #self.dialogs, 1, -1 do
        local d = self.dialogs[i]
        if d and not d.destroyed then fn(d) end
    end
end

function App:Warn(key, msg)
    key = tostring(key or msg)
    if self.warned[key] then return end
    self.warned[key] = true
    local full = "WinUI: " .. tostring(msg)
    self.warnings[#self.warnings + 1] = full
    if #self.warnings <= 200 then
        pcall(warn, full)
    end
end

function App:TokenRaw(name)
    local t = (self.theme == "Light") and TOKENS_L or TOKENS_D
    local v = t[name]
    if v == nil and self.theme == "Light" then v = TOKENS_D[name] end
    if v == nil then
        local r = self.resources[name]
        if type(r) == "string" then v = r end
    end
    return v
end

function App:ApplyBackground()
    local c, a = Theme.resolve(self, self.bgSpec)
    local bg = self.bgFrame
    if not bg then return end
    if c and (a or 1) > 0 then
        bg.BackgroundColor3 = c
        bg.BackgroundTransparency = 1 - U.clamp(a, 0, 1)
    else
        bg.BackgroundColor3 = Color3.fromRGB(32, 32, 32)
        bg.BackgroundTransparency = 0
    end
end

function App:RequestLayout()
    if self.destroyed then return end
    if self.suspended or self.inLayout then
        self.dirty = true
        return
    end
    self:Relayout()
end

function App:Relayout()
    if self.destroyed or not self.root then return end
    if self.suspended then self.dirty = true; return end
    self.inLayout = true
    local W, H = self.width, self.height
    local ok, err = pcall(function()
        if self.xamlRoot and not self.xamlRoot.destroyed then
            Core.measure(self.xamlRoot, W, H)
            Core.arrange(self.xamlRoot, 0, 0, W, H)
        end
        for i = #self.dialogs, 1, -1 do
            local d = self.dialogs[i]
            if d and not d.destroyed and d.isOpen and d.def then
                local ldf = d.def.layoutDialog or (d.def.methods and d.def.methods.layoutDialog)
                if ldf then ldf(d, W, H) end
            end
        end
        for key, hook in pairs(self.layoutHooks) do
            local okH, errH = pcall(hook, W, H)
            if not okH then self:Warn("hook:" .. tostring(key), "Layout hook error: " .. tostring(errH)) end
        end
    end)
    self.inLayout = false
    if not ok then
        self:Warn("relayout", "Layout error: " .. tostring(err))
    end
    if self.dirty and not self.destroyed then
        self.dirty = false
        self:Relayout()
    end
end

function App:RegisterDialog(dlg)
    if not dlg then return end
    for _, d in ipairs(self.dialogs) do
        if d == dlg then return end
    end
    self.dialogs[#self.dialogs + 1] = dlg
end

function App:AddLayoutHook(key, fn)
    self.layoutHooks[key] = fn
end

function App:RemoveLayoutHook(key)
    self.layoutHooks[key] = nil
end

function App:RefreshAll()
    self:EachRoot(function(r)
        Core.walk(r, function(e)
            if e.def and e.def.apply then e.def.apply(e) end
        end)
    end)
end

function App:SetTheme(theme)
    local t = (tostring(theme):lower() == "light") and "Light" or "Dark"
    if self.theme == t then return end
    self.theme = t
    self:ApplyBackground()
    self:RefreshAll()
    self:Relayout()
end

function App:SetAccent(color)
    self.accent = Theme.parseAccent(color)
    self.accentShades = Theme.shades(self.accent)
    self:RefreshAll()
    self:Relayout()
end

function App:RefreshBindings()
    self:EachRoot(function(r)
        Core.walk(r, function(e)
            for prop in pairs(e.bindings) do
                Core.applyBinding(e, prop)
            end
        end)
    end)
    self:Relayout()
end

function App:SetData(data)
    self.data = data or {}
    self:RefreshBindings()
end

function App:Find(name)
    local e = self.named[name]
    if e and not e.destroyed then return e end
    local found = nil
    self:EachRoot(function(r)
        if not found then found = Core.find(r, name) end
    end)
    return found
end

function App:FindHandler(name)
    if type(name) == "function" then return name end
    local h = self.handlers[name]
    if h ~= nil then return h end
    local lname = tostring(name):lower()
    for k, v in pairs(self.handlers) do
        if type(k) == "string" and k:lower() == lname then return v end
    end
    return nil
end

function App:Handler(name)
    local fn = self:FindHandler(name)
    if fn then
        return function(sender, ...)
            return fn(sender, ...)
        end
    end
    self:Warn("handler:" .. tostring(name), "Handler not found in Handlers: " .. tostring(name))
    return function() end
end

function App:On(eventName, fn)
    local list = self.globalHandlers[eventName]
    if not list then
        list = {}
        self.globalHandlers[eventName] = list
    end
    list[#list + 1] = fn
    return self
end

function App:Resize(w, h)
    self.width = math.floor(w or self.width)
    self.height = math.floor(h or self.height)
    if self.root then
        self.root.Size = UDim2.fromOffset(self.width, self.height)
    end
    self:Relayout()
end

-- Create a ContentDialog from XAML string / table and show it.
function App:ShowDialog(spec)
    local dlg
    if type(spec) == "string" then
        local node, err = Xaml.parse(spec)
        if not node then self:Warn("dialogxaml", "ContentDialog XAML error: " .. tostring(err)); return nil end
        dlg = Loader.buildNode(self, node.root, nil)
    elseif type(spec) == "table" and spec[Core.ELF] then
        dlg = spec
    else
        dlg = Core.new(self, "ContentDialog", spec or {})
    end
    if not dlg then return nil end
    if dlg.Show then dlg:Show() end
    return dlg
end

function App:CloseDialogs(result)
    for i = #self.dialogs, 1, -1 do
        local d = self.dialogs[i]
        if d and not d.destroyed and d.Hide then
            pcall(d.Hide, d, result)
        end
    end
end

-- ---- animations / storyboards --------------------------------------------

-- Play a Storyboard resource declared in XAML resources (or a definition
-- table).  opts.target is the default animation target; opts.speed scales
-- playback; opts.style / opts.dir override easing.  Returns a handle with
-- :Stop() and :IsRunning(), or nil when the storyboard is unknown.
function App:BeginStoryboard(spec, opts)
    return Anim.playStoryboard(self, spec, opts)
end

-- Toggle the animation layer ("Animations = false" at App creation does the
-- same).  Disabling cancels running tweens; later animations apply instantly.
function App:SetAnimations(enabled)
    self.animations = enabled ~= false
    if not self.animations then self:CancelAnimations() end
    return self
end

function App:SetExitAnimations(enabled)
    self.exitAnimations = enabled ~= false
    return self
end

-- VisualStateManager.GoToState(el, stateName, opts)
function App:GoToState(el, name, opts)
    return Core.goToState(el, name, opts)
end

-- VisualStateManager.GoToElementState(el, stateName, useTransitions)
function App:GoToElementState(el, name, useTransitions)
    return Core.goToElementState(el, name, useTransitions)
end

function App:CancelAnimations()
    local map = self._tweens
    if not map then return end
    self._tweens = {}
    local list = {}
    for token in pairs(map) do list[#list + 1] = token end
    for _, token in ipairs(list) do
        if type(token) == "table" and token.Cancel then pcall(token.Cancel) end
    end
end

function App:Destroy()
    if self.destroyed then return end
    self.destroyed = true
    self:CancelAnimations()
    if type(self.opts.OnDestroy) == "function" then pcall(self.opts.OnDestroy, self) end
    if self.xamlRoot then Core.destroy(self.xamlRoot); self.xamlRoot = nil end
    if self.contentEl then Core.destroy(self.contentEl); self.contentEl = nil end
    for i = #self.dialogs, 1, -1 do
        local d = self.dialogs[i]
        if d and not d.destroyed then Core.destroy(d) end
    end
    self.dialogs = {}
    self.layoutHooks = {}
    self.named = {}
    if self.root then self.root:Destroy() end
    if self.gui then self.gui:Destroy() end
    self.root = nil
    self.gui = nil
    if getgenv().WinUI_LastApp == self then getgenv().WinUI_LastApp = nil end
end


--==========================================================================
-- Types p4 : layout panels and basic content elements
--==========================================================================

Types.Border = {
    build = function(el) Core.buildFrame(el, false) end,
    radius = 0,
    measure = function(el, availW, availH)
        local pad = U.parseThickness(el.props.Padding or 0)
        local c = el.contentEl
        local w, h = 0, 0
        if c then
            local aw = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r) or INF
            local ah = U.isFinite(availH) and math.max(0, availH - pad.t - pad.b) or INF
            w, h = Core.measure(c, aw, ah)
        end
        return w + pad.l + pad.r, h + pad.t + pad.b
    end,
    arrange = function(el, w, h)
        local pad = U.parseThickness(el.props.Padding or 0)
        local c = el.contentEl
        if c then
            Core.arrange(c, pad.l, pad.t, math.max(0, w - pad.l - pad.r), math.max(0, h - pad.t - pad.b))
        end
    end,
    apply = function(el) Core.applyBox(el) end,
}

-- Path : minimal shape host.  Data accepts a shared EllipseGeometry (inline
-- via <Path.Data> or a StaticResource); Fill / Stroke / StrokeThickness style
-- its shape frame.  Path has no intrinsic size (measure 0,0): give it
-- Width / Height or let a Stretch slot arrange it.
Types.Path = {
    build = function(el) Core.buildFrame(el, false) end,
    radius = 0,
    measure = function(el, availW, availH) return 0, 0 end,
    arrange = function(el, w, h) Core.applyPath(el) end,
    apply = function(el) Core.applyPath(el) end,
    destroy = function(el) Core.detachPathGeometry(el) end,
}

-- ---- Grid ----------------------------------------------------------------

Types._grid = {}

function Types._grid.parseDefs(list)
    local out = {}
    if type(list) == "table" then
        for _, item in ipairs(list) do
            local v = item
            if type(item) == "table" then
                if item.Height ~= nil then v = item.Height end
                if item.Width ~= nil then v = item.Width end
            end
            out[#out + 1] = U.parseGridLength(v, { kind = "star", value = 1 })
        end
    elseif type(list) == "string" then
        for tok in tostring(list):gmatch("[^,%s]+") do
            out[#out + 1] = U.parseGridLength(tok, { kind = "star", value = 1 })
        end
    end
    if #out == 0 then out[1] = { kind = "star", value = 1 } end
    return out
end

function Types._grid.prepareChildren(el, nC, nR)
    for _, c in ipairs(el.children) do
        local cp = c.props
        local col = math.floor(U.toNumber(cp.GridColumn, 0) or 0) + 1
        local row = math.floor(U.toNumber(cp.GridRow, 0) or 0) + 1
        local cspan = math.max(1, math.floor(U.toNumber(cp.GridColumnSpan, 1) or 1))
        local rspan = math.max(1, math.floor(U.toNumber(cp.GridRowSpan, 1) or 1))
        col = U.clamp(col, 1, nC)
        row = U.clamp(row, 1, nR)
        c._gc1 = col
        c._gc2 = math.min(nC, col + cspan - 1)
        c._gr1 = row
        c._gr2 = math.min(nR, row + rspan - 1)
    end
end

Types.Grid = {
    build = function(el) Core.buildFrame(el, false) end,
    radius = 0,
    measure = function(el, availW, availH)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local cols = Types._grid.parseDefs(p.ColumnDefinitions)
        local rows = Types._grid.parseDefs(p.RowDefinitions)
        local nC, nR = #cols, #rows
        local cGap = U.toNumber(p.ColumnSpacing, 0) or 0
        local rGap = U.toNumber(p.RowSpacing, 0) or 0
        Types._grid.prepareChildren(el, nC, nR)
        local contentW = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r - cGap * (nC - 1)) or INF
        local contentH = U.isFinite(availH) and math.max(0, availH - pad.t - pad.b - rGap * (nR - 1)) or INF

        local px = {}
        local auto = {}
        local star = {}
        local starWeight = 0
        local colHasStar = {}
        for j, d in ipairs(cols) do
            if d.kind == "px" then px[j] = d.value
            elseif d.kind == "auto" then auto[j] = 0
            else
                -- Keep the star weight until the infinite-width branch, which
                -- resets these to 0 and accumulates desired widths instead.
                star[j] = d.value or 1
                colHasStar[j] = true
                starWeight = starWeight + (d.value or 1)
            end
        end

        local function sumRange(arr, a, b)
            local s = 0
            for j = a, b do s = s + (arr[j] or 0) end
            return s
        end

        local function spanHasStar(a, b)
            for j = a, b do if colHasStar[j] then return true end end
            return false
        end

        local function distributeAuto(child, ow)
            local c1, c2 = child._gc1, child._gc2
            local fixedPart = sumRange(px, c1, c2) + cGap * (c2 - c1)
            local autoSum = sumRange(auto, c1, c2)
            local deficit = ow - fixedPart - autoSum
            if deficit > 0 then
                local slots = {}
                for j = c1, c2 do if auto[j] ~= nil and not colHasStar[j] then slots[#slots + 1] = j end end
                if #slots > 0 then
                    local add = deficit / #slots
                    for _, j in ipairs(slots) do auto[j] = auto[j] + add end
                end
            end
        end

        local function colAvailFor(child)
            local c1, c2 = child._gc1, child._gc2
            local known = sumRange(px, c1, c2) + sumRange(auto, c1, c2) + cGap * (c2 - c1)
            if known <= 0 then
                if U.isFinite(contentW) then return contentW end
                return INF
            end
            return known
        end

        -- Pass 1 : children in non-star columns
        for _, c in ipairs(el.children) do
            if not spanHasStar(c._gc1, c._gc2) then
                local aw = colAvailFor(c)
                local ow = Core.measure(c, aw, INF)
                distributeAuto(c, ow)
            end
        end

        local colW = {}
        if U.isFinite(contentW) then
            local base = sumRange(px, 1, nC) + sumRange(auto, 1, nC)
            local remaining = math.max(0, contentW - base)
            for j = 1, nC do
                if colHasStar[j] then
                    colW[j] = remaining * (star[j] / (starWeight > 0 and starWeight or 1))
                else
                    colW[j] = (px[j] or 0) + (auto[j] or 0)
                end
            end
            -- spanning children in star columns still need a measure for row pass
            for _, c in ipairs(el.children) do
                if spanHasStar(c._gc1, c._gc2) then
                    local wAvail = sumRange(colW, c._gc1, c._gc2) + cGap * (c._gc2 - c._gc1)
                    Core.measure(c, wAvail, INF)
                end
            end
        else
            -- Infinite width: star columns size to content like Auto.
            for j = 1, nC do if colHasStar[j] then star[j] = 0 end end
            for _, c in ipairs(el.children) do
                if spanHasStar(c._gc1, c._gc2) then
                    local aw, _ = Core.measure(c, INF, INF)
                    local c1, c2 = c._gc1, c._gc2
                    local fixedPart = sumRange(px, c1, c2) + sumRange(auto, c1, c2) + cGap * (c2 - c1)
                    local starSum = sumRange(star, c1, c2)
                    local deficit = aw - fixedPart - starSum
                    if deficit > 0 then
                        local slots = {}
                        for j = c1, c2 do if colHasStar[j] then slots[#slots + 1] = j end end
                        if #slots > 0 then
                            local add = deficit / #slots
                            for _, j in ipairs(slots) do star[j] = star[j] + add end
                        end
                    end
                end
            end
            for j = 1, nC do
                colW[j] = (px[j] or 0) + (auto[j] or 0) + (star[j] or 0)
            end
        end

        el._autoCol = auto
        el._colDefs = cols
        el._starWeightC = starWeight
        el._colHasStar = colHasStar

        -- Rows
        local rPx = {}
        local rAuto = {}
        local rStar = {}
        local rStarWeight = 0
        local rowHasStar = {}
        for i, d in ipairs(rows) do
            if d.kind == "px" then rPx[i] = d.value
            elseif d.kind == "auto" then rAuto[i] = 0
            else
                rStar[i] = d.value or 1
                rowHasStar[i] = true
                rStarWeight = rStarWeight + (d.value or 1)
            end
        end

        local function rowSpanHasStar(a, b)
            for i = a, b do if rowHasStar[i] then return true end end
            return false
        end

        local function cellWidth(child)
            return sumRange(colW, child._gc1, child._gc2) + cGap * (child._gc2 - child._gc1)
        end

        local function distributeRowAuto(child, oh)
            local r1, r2 = child._gr1, child._gr2
            local fixedPart = sumRange(rPx, r1, r2) + rGap * (r2 - r1)
            local autoSum = sumRange(rAuto, r1, r2)
            local deficit = oh - fixedPart - autoSum
            if deficit > 0 then
                local slots = {}
                for i = r1, r2 do if rAuto[i] ~= nil and not rowHasStar[i] then slots[#slots + 1] = i end end
                if #slots > 0 then
                    local add = deficit / #slots
                    for _, i in ipairs(slots) do rAuto[i] = rAuto[i] + add end
                end
            end
        end

        -- Pass 1 : children in non-star rows
        for _, c in ipairs(el.children) do
            if not rowSpanHasStar(c._gr1, c._gr2) then
                local _, oh = Core.measure(c, cellWidth(c), INF)
                distributeRowAuto(c, oh)
            end
        end

        local rowH = {}
        if U.isFinite(contentH) then
            local base = sumRange(rPx, 1, nR) + sumRange(rAuto, 1, nR)
            local remaining = math.max(0, contentH - base)
            for i = 1, nR do
                if rowHasStar[i] then
                    rowH[i] = remaining * (rStar[i] / (rStarWeight > 0 and rStarWeight or 1))
                else
                    rowH[i] = (rPx[i] or 0) + (rAuto[i] or 0)
                end
            end
        else
            for i = 1, nR do if rowHasStar[i] then rStar[i] = 0 end end
            for _, c in ipairs(el.children) do
                if rowSpanHasStar(c._gr1, c._gr2) then
                    local _, oh = Core.measure(c, cellWidth(c), INF)
                    local r1, r2 = c._gr1, c._gr2
                    local fixedPart = sumRange(rPx, r1, r2) + sumRange(rAuto, r1, r2) + rGap * (r2 - r1)
                    local starSum = sumRange(rStar, r1, r2)
                    local deficit = oh - fixedPart - starSum
                    if deficit > 0 then
                        local slots = {}
                        for i = r1, r2 do if rowHasStar[i] then slots[#slots + 1] = i end end
                        if #slots > 0 then
                            local add = deficit / #slots
                            for _, i in ipairs(slots) do rStar[i] = rStar[i] + add end
                        end
                    end
                end
            end
            for i = 1, nR do
                rowH[i] = (rPx[i] or 0) + (rAuto[i] or 0) + (rStar[i] or 0)
            end
        end

        el._autoRow = rAuto
        el._rowDefs = rows
        el._starWeightR = rStarWeight
        el._rowHasStar = rowHasStar

        local totalW = sumRange(colW, 1, nC) + cGap * (nC - 1) + pad.l + pad.r
        local totalH = sumRange(rowH, 1, nR) + rGap * (nR - 1) + pad.t + pad.b
        return totalW, totalH
    end,
    arrange = function(el, w, h)
        local p = el.props
        local cols = el._colDefs or { { kind = "star", value = 1 } }
        local rows = el._rowDefs or { { kind = "star", value = 1 } }
        local nC, nR = #cols, #rows
        local cGap = U.toNumber(p.ColumnSpacing, 0) or 0
        local rGap = U.toNumber(p.RowSpacing, 0) or 0
        local pad = U.parseThickness(p.Padding or 0)
        if not el._autoCol then return end

        local innerW = math.max(0, w - pad.l - pad.r - cGap * (nC - 1))
        local innerH = math.max(0, h - pad.t - pad.b - rGap * (nR - 1))

        local colW = {}
        local baseW, remW = 0, 0
        for j = 1, nC do
            local d = cols[j]
            if d.kind ~= "star" then baseW = baseW + (d.kind == "px" and d.value or (el._autoCol[j] or 0)) end
        end
        remW = math.max(0, innerW - baseW)
        for j = 1, nC do
            local d = cols[j]
            if d.kind == "star" then
                colW[j] = remW * ((d.value or 1) / (el._starWeightC > 0 and el._starWeightC or 1))
            elseif d.kind == "px" then
                colW[j] = d.value
            else
                colW[j] = el._autoCol[j] or 0
            end
        end

        local rowH = {}
        local baseH = 0
        for i = 1, nR do
            local d = rows[i]
            if d.kind ~= "star" then baseH = baseH + (d.kind == "px" and d.value or (el._autoRow[i] or 0)) end
        end
        local remH = math.max(0, innerH - baseH)
        for i = 1, nR do
            local d = rows[i]
            if d.kind == "star" then
                rowH[i] = remH * ((d.value or 1) / (el._starWeightR > 0 and el._starWeightR or 1))
            elseif d.kind == "px" then
                rowH[i] = d.value
            else
                rowH[i] = el._autoRow[i] or 0
            end
        end

        local function sumRange(arr, a, b)
            local s = 0
            for j = a, b do s = s + (arr[j] or 0) end
            return s
        end

        local colX, rowY = {}, {}
        local acc = pad.l
        for j = 1, nC do colX[j] = acc; acc = acc + colW[j] + cGap end
        acc = pad.t
        for i = 1, nR do rowY[i] = acc; acc = acc + rowH[i] + rGap end

        for _, c in ipairs(el.children) do
            local c1, c2 = c._gc1 or 1, c._gc2 or 1
            local r1, r2 = c._gr1 or 1, c._gr2 or 1
            local cx = colX[c1] or pad.l
            local cy = rowY[r1] or pad.t
            local cw = sumRange(colW, c1, c2) + cGap * (c2 - c1)
            local ch = sumRange(rowH, r1, r2) + rGap * (r2 - r1)
            Core.arrange(c, cx, cy, cw, ch)
        end
    end,
    apply = function(el) Core.applyBox(el) end,
}

-- ---- StackPanel ----------------------------------------------------------

Types.StackPanel = {
    build = function(el) Core.buildFrame(el, false) end,
    radius = 0,
    measure = function(el, availW, availH)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local spacing = U.toNumber(p.Spacing, 0) or 0
        local orient = tostring(p.Orientation or "Vertical"):lower()
        local vertical = orient ~= "horizontal"
        local innerAW = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r) or INF
        local innerAH = U.isFinite(availH) and math.max(0, availH - pad.t - pad.b) or INF
        local sumW, sumH = 0, 0
        -- Collapsed children contribute neither size nor Spacing (WinUI behaviour).
        if vertical then
            local first = true
            for _, c in ipairs(el.children) do
                local ow, oh = Core.measure(c, innerAW, INF)
                if not c.collapsed then
                    sumW = math.max(sumW, ow)
                    if not first then sumH = sumH + spacing end
                    sumH = sumH + oh
                    first = false
                end
            end
            return sumW + pad.l + pad.r, sumH + pad.t + pad.b
        else
            local first = true
            for _, c in ipairs(el.children) do
                local ow, oh = Core.measure(c, INF, innerAH)
                if not c.collapsed then
                    if not first then sumW = sumW + spacing end
                    sumW = sumW + ow
                    sumH = math.max(sumH, oh)
                    first = false
                end
            end
            return sumW + pad.l + pad.r, sumH + pad.t + pad.b
        end
    end,
    arrange = function(el, w, h)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local spacing = U.toNumber(p.Spacing, 0) or 0
        local orient = tostring(p.Orientation or "Vertical"):lower()
        local vertical = orient ~= "horizontal"
        local innerW = math.max(0, w - pad.l - pad.r)
        local innerH = math.max(0, h - pad.t - pad.b)
        local function isCollapsed(c)
            local vis = c.props and c.props.Visibility
            return vis ~= nil and tostring(vis):lower() == "collapsed"
        end
        if vertical then
            local cy = pad.t
            local first = true
            for _, c in ipairs(el.children) do
                if isCollapsed(c) then
                    Core.arrange(c, pad.l, cy, innerW, 0)
                else
                    if not first then cy = cy + spacing end
                    Core.arrange(c, pad.l, cy, innerW, c.outerH)
                    cy = cy + c.outerH
                    first = false
                end
            end
        else
            local cx = pad.l
            local first = true
            for _, c in ipairs(el.children) do
                if isCollapsed(c) then
                    Core.arrange(c, cx, pad.t, 0, innerH)
                else
                    if not first then cx = cx + spacing end
                    Core.arrange(c, cx, pad.t, c.outerW, innerH)
                    cx = cx + c.outerW
                    first = false
                end
            end
        end
    end,
    apply = function(el) Core.applyBox(el) end,
}

-- ---- Canvas --------------------------------------------------------------

Types.Canvas = {
    build = function(el) Core.buildFrame(el, false) end,
    radius = 0,
    measure = function(el, availW, availH)
        local maxW, maxH = 0, 0
        for _, c in ipairs(el.children) do
            local ow, oh = Core.measure(c, INF, INF)
            local lx = U.toNumber(c.props.CanvasLeft, 0) or 0
            local ly = U.toNumber(c.props.CanvasTop, 0) or 0
            maxW = math.max(maxW, lx + ow)
            maxH = math.max(maxH, ly + oh)
        end
        return maxW, maxH
    end,
    arrange = function(el, w, h)
        for i, c in ipairs(el.children) do
            local z = U.toNumber(c.props.CanvasZIndex, 0) or 0
            c.root.ZIndex = math.max(1, math.floor(50 + z + i * 0.001))
            local lx = U.toNumber(c.props.CanvasLeft, 0) or 0
            local ly = U.toNumber(c.props.CanvasTop, 0) or 0
            Core.arrange(c, lx, ly, c.outerW, c.outerH)
        end
    end,
    apply = function(el) Core.applyBox(el) end,
}

-- ---- TextBlock -----------------------------------------------------------

Types.TextBlock = {
    build = function(el)
        Core.buildFrame(el, false)
        el.label = Core.newLabel("Text", el.root)
        el.label.Size = UDim2.fromScale(1, 1)
        el.label.Position = UDim2.fromOffset(0, 0)
        el.label.ZIndex = 3
    end,
    radius = 0,
    get = function(el, name)
        if name == "Text" then return el.props.Text or "" end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local text = tostring(p.Text or "")
        local fs = U.toNumber(p.FontSize, 14) or 14
        local wrap = tostring(p.TextWrapping or "NoWrap"):lower() ~= "nowrap"
        local maxW = wrap and availW or nil
        if wrap and not U.isFinite(availW) then maxW = nil end
        local lh = U.toNumber(p.LineHeight, nil)
        local scale = nil
        if lh and lh > 0 then scale = lh / math.max(1, U.lineHeight(fs)) end
        return U.measureText(text, fs, p.FontWeight, wrap, maxW, scale)
    end,
    arrange = function(el, w, h)
        el.label.Position = UDim2.fromOffset(0, 0)
        el.label.Size = UDim2.fromOffset(w, h)
    end,
    apply = function(el)
        Core.applyBox(el)
        local p = el.props
        local fs = U.toNumber(p.FontSize, 14) or 14
        local weight = p.FontWeight or "Regular"
        local text = tostring(p.Text or "")
        local label = el.label
        Core.setLabel(el, label, text, fs, weight, p.Foreground, "@TextFillColorPrimaryBrush")
        local wrap = tostring(p.TextWrapping or "NoWrap"):lower() ~= "nowrap"
        label.TextWrapped = wrap
        local align = tostring(p.TextAlignment or "Left"):lower()
        if align == "center" then
            label.TextXAlignment = Enum.TextXAlignment.Center
        elseif align == "right" then
            label.TextXAlignment = Enum.TextXAlignment.Right
        else
            label.TextXAlignment = Enum.TextXAlignment.Left
        end
        label.TextYAlignment = Enum.TextYAlignment.Top
        local trim = tostring(p.TextTrimming or "None"):lower()
        if trim ~= "none" and not wrap then
            label.TextTruncate = Enum.TextTruncate.AtEnd
        else
            label.TextTruncate = Enum.TextTruncate.None
        end
        local lh = U.toNumber(p.LineHeight, nil)
        if lh and lh > 0 then
            label.TextYAlignment = Enum.TextYAlignment.Top
        end
    end,
}

-- ---- FontIcon ------------------------------------------------------------

Types.FontIcon = {
    build = function(el)
        Core.buildFrame(el, false)
        local host = Instance.new("Frame")
        host.Name = "GlyphHost"
        host.BackgroundTransparency = 1
        host.BorderSizePixel = 0
        host.Active = false
        host.Size = UDim2.fromOffset(16, 16)
        host.Position = UDim2.fromOffset(0, 0)
        host.ZIndex = 3
        host.Parent = el.root
        el.glyphHost = host
        el.fallback = Core.newLabel("GlyphFallback", el.root)
        el.fallback.TextXAlignment = Enum.TextXAlignment.Center
        el.fallback.TextYAlignment = Enum.TextYAlignment.Center
        el.fallback.Visible = false
        el.fallback.ZIndex = 3
        el.paintedSize = -1
        el.paintedBrush = nil
    end,
    radius = 0,
    get = function(el, name)
        if name == "Glyph" then return el.props.Glyph or "" end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local fs = U.toNumber(p.FontSize, 20) or 20
        local glyph = tostring(p.Glyph or "")
        local key = Icons.normalizeGlyph(glyph)
        if Icons.FALLBACK_TEXT and Icons.FALLBACK_TEXT[tostring(key):lower()] then
            local s = Icons.FALLBACK_TEXT[tostring(key):lower()]
            local w = U.measureText(s, fs, "Regular", false, nil)
            return w + 1, math.ceil(fs * 1.15)
        end
        return fs, math.ceil(fs * 1.15)
    end,
    arrange = function(el, w, h)
        el.arrangeW, el.arrangeH = w, h
        el:_paint()
    end,
    apply = function(el)
        Core.applyBox(el)
        el.paintedSize = -1
        el:_paint()
    end,
    methods = {
        _paint = function(el)
            if not el.glyphHost then return end
            local p = el.props
            local fs = U.toNumber(p.FontSize, 20) or 20
            local w = el.w or 0
            local h = el.h or 0
            if w <= 0 or h <= 0 then return end
            local s = math.max(4, math.floor(math.min(w, h, fs)))
            local cx = (w - s) / 2
            local cy = (h - s) / 2
            local c, a = Core.brush(el, p.Foreground, "@TextFillColorPrimaryBrush")
            c = c or Color3.new(1, 1, 1)
            local glyph = tostring(p.Glyph or "")
            local brush = { color = c, alpha = a or 1 }
            if el.paintedSize ~= s or el.paintedBrush ~= glyph or el.paintedColor ~= c or el.paintedAlpha ~= brush.alpha then
                el.paintedSize = s
                el.paintedBrush = glyph
                el.paintedColor = c
                el.paintedAlpha = brush.alpha
                el.glyphHost.Position = UDim2.fromOffset(U.round(cx), U.round(cy))
                el.glyphHost.Size = UDim2.fromOffset(s, s)
                local ok = Icons.paint(el.glyphHost, glyph, s, brush)
                if ok then
                    el.fallback.Visible = false
                else
                    -- fallback to a text glyph
                    local name = Icons.normalizeGlyph(glyph)
                    local ch = (Icons.FALLBACK_TEXT and Icons.FALLBACK_TEXT[tostring(name):lower()]) or name
                    if ch == "" then ch = "?" end
                    el.fallback.Position = UDim2.fromOffset(0, 0)
                    el.fallback.Size = UDim2.fromOffset(w, h)
                    Core.setLabel(el, el.fallback, ch, math.max(8, math.floor(s * 0.92)), "Regular", p.Foreground, "@TextFillColorPrimaryBrush")
                    el.fallback.TextSize = math.max(8, math.floor(s * 0.9))
                    el.fallback.TextXAlignment = Enum.TextXAlignment.Center
                    el.fallback.TextYAlignment = Enum.TextYAlignment.Center
                    el.fallback.Visible = true
                end
            end
        end,
    },
}

Types.KINDS = Types.KINDS or {}
Types.KINDS.SymbolIcon = "FontIcon"

-- ---- Image ---------------------------------------------------------------

Types.Image = {
    build = function(el)
        Core.buildFrame(el, false)
        local img = Instance.new("ImageLabel")
        img.Name = "Image"
        img.BackgroundTransparency = 1
        img.BorderSizePixel = 0
        img.Active = false
        img.Size = UDim2.fromScale(1, 1)
        img.Position = UDim2.fromOffset(0, 0)
        img.ZIndex = 3
        img.ScaleType = Enum.ScaleType.Fit
        img.Parent = el.root
        el.img = img
    end,
    radius = 0,
    measure = function(el, availW, availH)
        local w = U.toNumber(el.props.Width, nil)
        local h = U.toNumber(el.props.Height, nil)
        return w or 100, h or 100
    end,
    arrange = function(el, w, h)
        if el.img then
            el.img.Position = UDim2.fromOffset(0, 0)
            el.img.Size = UDim2.fromOffset(w, h)
        end
    end,
    apply = function(el)
        Core.applyBox(el)
        local src = el.props.Source
        if type(src) == "number" then src = "rbxassetid://" .. tostring(math.floor(src)) end
        if type(src) == "string" then
            local s = U.trim(src)
            if s:match("^%d+$") then s = "rbxassetid://" .. s end
            if s == "" then s = nil end
            el.img.Image = s or ""
        else
            el.img.Image = ""
        end
        el.img.ImageTransparency = (el.img.Image ~= "") and 0 or 1
        local stretch = tostring(el.props.Stretch or "Uniform"):lower()
        if stretch == "fill" then
            el.img.ScaleType = Enum.ScaleType.Stretch
        elseif stretch == "uniformtofill" then
            el.img.ScaleType = Enum.ScaleType.Crop
        else
            el.img.ScaleType = Enum.ScaleType.Fit
        end
    end,
}

-- ---- ScrollViewer --------------------------------------------------------

Types.ScrollViewer = {
    build = function(el)
        Core.buildFrame(el, false)
        el.root.ClipsDescendants = true
        el.root.Active = true
        el.scrollY = 0
        el.scrollX = 0
        el.maxScroll = 0
        el.maxScrollX = 0
        el.dragState = nil

        local thumbHit = Instance.new("Frame")
        thumbHit.Name = "ThumbHit"
        thumbHit.BackgroundTransparency = 1
        thumbHit.BorderSizePixel = 0
        thumbHit.Active = true
        thumbHit.Visible = false
        thumbHit.Size = UDim2.fromOffset(12, 32)
        thumbHit.Position = UDim2.fromOffset(0, 0)
        thumbHit.ZIndex = 25
        thumbHit.Parent = el.root
        el.thumbHit = thumbHit

        local thumbVis = Instance.new("Frame")
        thumbVis.Name = "Thumb"
        thumbVis.BackgroundColor3 = Color3.fromRGB(160, 160, 160)
        thumbVis.BorderSizePixel = 0
        thumbVis.Active = false
        thumbVis.Size = UDim2.fromOffset(3, 32)
        thumbVis.Position = UDim2.fromOffset(9, 0)
        thumbVis.ZIndex = 1
        thumbVis.Parent = thumbHit
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = thumbVis
        el.thumbVis = thumbVis

        el.conns = {}
        local ok1 = pcall(function()
            el.conns[#el.conns + 1] = el.root.MouseWheelForward:Connect(function()
                if el.destroyed or el.disabled then return end
                el:ScrollBy(-(U.toNumber(el.props.ScrollStep, 48) or 48))
            end)
            el.conns[#el.conns + 1] = el.root.MouseWheelBackward:Connect(function()
                if el.destroyed or el.disabled then return end
                el:ScrollBy(U.toNumber(el.props.ScrollStep, 48) or 48)
            end)
        end)

        el.conns[#el.conns + 1] = thumbHit.InputBegan:Connect(function(input)
            if el.destroyed or el.disabled then return end
            local ut = input.UserInputType
            if ut ~= Enum.UserInputType.MouseButton1 and ut ~= Enum.UserInputType.Touch then return end
            if el.dragState then return end
            local ds = { startY = input.Position.Y, startX = input.Position.X, startScroll = el.scrollY, startScrollX = el.scrollX, conns = {} }
            el.dragState = ds
            ds.conns[#ds.conns + 1] = UserInputService.InputChanged:Connect(function(inp)
                local t = inp.UserInputType
                if t ~= Enum.UserInputType.MouseMovement and t ~= Enum.UserInputType.Touch then return end
                if not el.dragState then return end
                local dy = inp.Position.Y - ds.startY
                local dx = inp.Position.X - ds.startX
                local travel = (el.trackH or 0) - (el.thumbH or 0)
                if travel > 0 and el.maxScroll > 0 then
                    el.pendingScroll = ds.startScroll + dy * el.maxScroll / travel
                end
                if el.maxScrollX > 0 and (el.trackW or 0) > 0 then
                    el.pendingScrollX = ds.startScrollX + dx * el.maxScrollX / (el.trackW or 1)
                end
                el:_relayout()
            end)
            ds.conns[#ds.conns + 1] = UserInputService.InputEnded:Connect(function(inp)
                local t = inp.UserInputType
                if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
                    for _, c2 in ipairs(ds.conns) do c2:Disconnect() end
                    el.dragState = nil
                end
            end)
        end)
    end,
    radius = 0,
    methods = {
        ScrollTo = function(el, y)
            el.pendingScroll = U.toNumber(y, 0) or 0
            el:_relayout()
        end,
        ScrollBy = function(el, dy)
            el.pendingScroll = (el.pendingScroll or el.scrollY or 0) + (U.toNumber(dy, 0) or 0)
            el:_relayout()
        end,
        _relayout = function(el)
            if el.app then el.app:RequestLayout() end
        end,
    },
    onContentChanged = function(el, childEl)
        el.scrollY = 0
        el.scrollX = 0
        el.pendingScroll = 0
        el.pendingScrollX = 0
        el.root.ClipsDescendants = true
    end,
    set = function(el, name, value)
        if name == "VerticalOffset" then
            el.pendingScroll = U.toNumber(value, 0) or 0
        elseif name == "HorizontalOffset" then
            el.pendingScrollX = U.toNumber(value, 0) or 0
        end
    end,
    get = function(el, name)
        if name == "VerticalOffset" then return el.scrollY or 0 end
        if name == "HorizontalOffset" then return el.scrollX or 0 end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local c = el.contentEl
        if not c then return 0, 0 end
        local vMode = tostring(p.VerticalScrollBarVisibility or "Auto"):lower()
        local scrollV = vMode ~= "disabled"
        local aw = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r) or INF
        local ah = scrollV and INF or (U.isFinite(availH) and math.max(0, availH - pad.t - pad.b) or INF)
        local cw, ch = Core.measure(c, aw, ah)
        return cw + pad.l + pad.r, ch + pad.t + pad.b
    end,
    arrange = function(el, w, h)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local c = el.contentEl
        local innerW = math.max(0, w - pad.l - pad.r)
        local innerH = math.max(0, h - pad.t - pad.b)
        local vMode = tostring(p.VerticalScrollBarVisibility or "Auto"):lower()
        local hMode = tostring(p.HorizontalScrollBarVisibility or "Disabled"):lower()
        local scrollV = vMode ~= "disabled"
        local scrollH = hMode == "auto" or hMode == "visible"
        el.scrollV, el.scrollH = scrollV, scrollH

        if el.pendingScroll ~= nil then
            el.scrollY = el.pendingScroll
            el.pendingScroll = nil
        end
        if el.pendingScrollX ~= nil then
            el.scrollX = el.pendingScrollX
            el.pendingScrollX = nil
        end

        if c then
            local mW = scrollH and INF or innerW
            local mH = scrollV and INF or innerH
            Core.measure(c, mW, mH)
            local contentW = scrollH and math.max(c.outerW, innerW) or innerW
            local contentH = c.outerH
            local maxY = scrollV and math.max(0, contentH - innerH) or 0
            local maxX = scrollH and math.max(0, contentW - innerW) or 0
            el.scrollY = U.clamp(el.scrollY or 0, 0, maxY)
            el.scrollX = U.clamp(el.scrollX or 0, 0, maxX)
            el.maxScroll, el.maxScrollX = maxY, maxX
            el.contentH, el.contentW = contentH, contentW
            el.viewH, el.viewW = innerH, innerW
            local slotW = scrollH and contentW or innerW
            Core.arrange(c, pad.l - el.scrollX, pad.t - el.scrollY, slotW, contentH)
        else
            el.maxScroll, el.maxScrollX = 0, 0
            el.contentH, el.viewH = 0, innerH
        end

        -- vertical scrollbar
        local showBar = vMode ~= "hidden" and vMode ~= "disabled" and el.maxScroll > 0.5
        el.thumbHit.Visible = showBar
        if showBar then
            local trackY = pad.t
            local trackH = innerH
            local thumbH = math.max(24, trackH * innerH / math.max(1, el.contentH or innerH))
            thumbH = math.min(thumbH, trackH)
            local thumbY = trackY + ((el.maxScroll > 0) and (el.scrollY / el.maxScroll) * (trackH - thumbH) or 0)
            el.trackY, el.trackH, el.thumbH, el.thumbY = trackY, trackH, thumbH, thumbY
            el.thumbHit.Position = UDim2.fromOffset(w - 12, U.round(thumbY))
            el.thumbHit.Size = UDim2.fromOffset(12, math.max(8, U.round(thumbH)))
            el.thumbVis.Size = UDim2.fromOffset(3, math.max(8, U.round(thumbH)))
            local col, alpha = Core.brush(el, nil, "@ControlStrongFillColorDefaultBrush")
            if col then
                el.thumbVis.BackgroundColor3 = col
                el.thumbVis.BackgroundTransparency = 1 - U.clamp((alpha or 1) * (el.hovered and 1 or 0.85), 0, 1)
            end
        end
    end,
    apply = function(el) Core.applyBox(el) end,
    destroy = function(el)
        if el.conns then
            for _, c in ipairs(el.conns) do pcall(function() c:Disconnect() end) end
            el.conns = nil
        end
        if el.dragState then
            for _, c in ipairs(el.dragState.conns) do pcall(function() c:Disconnect() end) end
            el.dragState = nil
        end
    end,
}


--==========================================================================
-- Types p5a : buttons and input controls
--==========================================================================

Types._h = Types._h or {}

function Types._h.isDisabled(el)
    local v = el.props.IsEnabled
    if v == nil then return false end
    return not U.toBool(v, true)
end

function Types._h.token(el, name, default)
    local app = el.app
    local v = app and app.TokenRaw and app:TokenRaw(name) or nil
    if v == nil then return default end
    return v
end

function Types._h.pick(el, names, fallback)
    local app = el.app
    if app and app.TokenRaw then
        for _, n in ipairs(names) do
            if app:TokenRaw(n) ~= nil then return "@" .. n end
        end
    end
    return fallback
end

function Types._h.stateSuffix(el)
    if el.disabled then return "Disabled" end
    if el.pressed then return "Pressed" end
    if el.hovered then return "PointerOver" end
    return ""
end

function Types._h.commonVsmCandidates(el)
    if el.disabled then return { "Disabled", "Normal" } end
    if el.pressed then return { "Pressed", "PointerOver", "Normal" } end
    if el.hovered then return { "PointerOver", "Normal" } end
    return { "Normal" }
end

-- Candidates for prefixed state groups (CheckBox / RadioButton / ToggleButton):
-- "<Prefix><Suffix>", "<Prefix>", then the current common-state candidates.
function Types._h.prefixedVsmCandidates(el, prefix)
    local out = {}
    local suffix = Types._h.stateSuffix(el)
    if suffix ~= "" then out[#out + 1] = prefix .. suffix end
    out[#out + 1] = prefix
    for _, c in ipairs(Types._h.commonVsmCandidates(el)) do out[#out + 1] = c end
    return out
end

function Types._h.withCommon(el, list)
    local out = {}
    for _, c in ipairs(list) do out[#out + 1] = c end
    for _, c in ipairs(Types._h.commonVsmCandidates(el)) do out[#out + 1] = c end
    return out
end

function Types._h.syncVsm(el, candidates)
    if el.destroyed or el._vsmBusy or not el._vsm then return end
    Core.vsmSyncControl(el, candidates)
end

function Types._h.pad(el, tokenName, defaultSpec)
    local spec = el.props.Padding
    if spec == nil then
        spec = Types._h.token(el, tokenName or "ButtonPadding", defaultSpec or "11,5,11,6")
    end
    return U.parseThickness(spec, 0)
end

function Types._h.newHit(el, parent, zIndex)
    local hit = Instance.new("TextButton")
    hit.Name = "Hit"
    hit.Text = ""
    hit.AutoButtonColor = false
    hit.BackgroundTransparency = 1
    hit.BorderSizePixel = 0
    hit.TextTransparency = 1
    hit.Size = UDim2.fromScale(1, 1)
    hit.Position = UDim2.fromOffset(0, 0)
    hit.Active = true
    hit.ZIndex = zIndex or 8
    hit.Parent = parent or el.root
    return hit
end

function Types._h.wireClick(el, hit, onClick)
    hit.MouseEnter:Connect(function()
        if el.destroyed or el.disabled then return end
        el.hovered = true
        if el.def.apply then el.def.apply(el) end
    end)
    hit.MouseLeave:Connect(function()
        if el.destroyed then return end
        el.hovered = false
        el.pressed = false
        if el.def.apply then el.def.apply(el) end
    end)
    hit.InputBegan:Connect(function(input)
        if el.destroyed or el.disabled then return end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
            el.pressed = true
            if el.def.apply then el.def.apply(el) end
        end
    end)
    hit.InputEnded:Connect(function(input)
        if el.destroyed then return end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
            if el.pressed then
                el.pressed = false
                if el.def.apply then el.def.apply(el) end
            end
        end
    end)
    hit.MouseButton1Click:Connect(function()
        if el.destroyed or el.disabled then return end
        el.pressed = false
        if onClick then
            local ok, err = xpcall(function() onClick(el) end, debug.traceback)
            if not ok then
                Core.warn(el, "click:" .. tostring(err):sub(1, 80), "Click handler error: " .. tostring(err))
            end
        end
        if not el.destroyed and el.def.apply then el.def.apply(el) end
        if not el.destroyed then Core.fire(el, "Click") end
    end)
end

function Types._h.buttonApply(el, bgSpec, fgSpec, brSpec, defRadius, defThick, defaultWeight)
    local disabled = Types._h.isDisabled(el)
    el.disabled = disabled
    if el.hit then el.hit.Active = not disabled end
    Core.applyBox(el, bgSpec, brSpec, defRadius or 4, defThick == nil and 1 or defThick)
    local p = el.props
    local fg = p.Foreground
    if fg == nil then fg = fgSpec end
    if el.contentEl then
        if el.label then el.label.Visible = false end
    elseif el.label then
        el.label.Visible = true
        local text = p.Content
        if text == nil then text = "" end
        if type(text) ~= "string" then text = tostring(text) end
        local fs = U.toNumber(p.FontSize, 14) or 14
        local weight = p.FontWeight or defaultWeight or "Normal"
        Core.setLabel(el, el.label, text, fs, weight, fg, "@ButtonForeground")
        el.label.TextWrapped = false
        local hc = tostring(p.HorizontalContentAlignment or "Center"):lower()
        el.label.TextXAlignment = (hc == "left" and Enum.TextXAlignment.Left)
            or (hc == "right" and Enum.TextXAlignment.Right) or Enum.TextXAlignment.Center
        local vc = tostring(p.VerticalContentAlignment or "Center"):lower()
        el.label.TextYAlignment = (vc == "top" and Enum.TextYAlignment.Top)
            or (vc == "bottom" and Enum.TextYAlignment.Bottom) or Enum.TextYAlignment.Center
    end
end

function Types._h.buttonMeasure(el, availW, availH, tokenName, defaultSpec)
    local pad = Types._h.pad(el, tokenName or "ButtonPadding", defaultSpec or "11,5,11,6")
    local innerAW = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r) or INF
    local innerAH = U.isFinite(availH) and math.max(0, availH - pad.t - pad.b) or INF
    if el.contentEl then
        local cw, ch = Core.measure(el.contentEl, innerAW, innerAH)
        return cw + pad.l + pad.r, math.max(32, ch + pad.t + pad.b)
    end
    local p = el.props
    local text = tostring(p.Content or "")
    local fs = U.toNumber(p.FontSize, 14) or 14
    local tw, th = U.measureText(text, fs, p.FontWeight or "Normal", false, nil)
    return tw + pad.l + pad.r, math.max(32, th + pad.t + pad.b)
end

function Types._h.buttonArrange(el, w, h, tokenName, defaultSpec)
    local pad = Types._h.pad(el, tokenName or "ButtonPadding", defaultSpec or "11,5,11,6")
    local ix, iy = pad.l, pad.t
    local iw = math.max(0, w - pad.l - pad.r)
    local ih = math.max(0, h - pad.t - pad.b)
    if el.contentEl then
        if el.label then el.label.Visible = false end
        local cw, ch = Core.measure(el.contentEl, iw, ih)
        cw = math.min(iw, cw)
        ch = math.min(ih, ch)
        local hc = tostring(el.props.HorizontalContentAlignment or "Center"):lower()
        local vc = tostring(el.props.VerticalContentAlignment or "Center"):lower()
        local cx = ix + (hc == "left" and 0 or (hc == "right" and (iw - cw) or (iw - cw) / 2))
        local cy = iy + (vc == "top" and 0 or (vc == "bottom" and (ih - ch) or (ih - ch) / 2))
        Core.arrange(el.contentEl, U.round(cx), U.round(cy), cw, ch)
    elseif el.label then
        el.label.Position = UDim2.fromOffset(U.round(ix), U.round(iy))
        el.label.Size = UDim2.fromOffset(math.floor(iw), math.floor(ih))
    end
end

local function buttonBuild(el)
    Core.buildFrame(el, false)
    el.label = Core.newLabel("Content", el.root)
    el.label.ZIndex = 5
    el.hit = Types._h.newHit(el)
    Types._h.wireClick(el, el.hit, nil)
end

-- ---- Button --------------------------------------------------------------

Types.Button = {
    build = buttonBuild,
    radius = 4,
    borderThickness = 1,
    measure = function(el, aw, ah) return Types._h.buttonMeasure(el, aw, ah) end,
    arrange = function(el, w, h) Types._h.buttonArrange(el, w, h) end,
    apply = function(el)
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
        local prefix = el._accentStyle and "AccentButton" or "Button"
        local bgSpec = Types._h.pick(el, { prefix .. "Background" .. suffix }, "@" .. prefix .. "Background")
        local fgSpec = Types._h.pick(el, { prefix .. "Foreground" .. suffix }, "@" .. prefix .. "Foreground")
        local brSpec = Types._h.pick(el, { prefix .. "BorderBrush" .. suffix }, "@" .. prefix .. "BorderBrush")
        Types._h.buttonApply(el, bgSpec, fgSpec, brSpec, 4, 1, "Normal")
        Types._h.syncVsm(el, Types._h.commonVsmCandidates(el))
    end,
}

-- ---- ToggleButton --------------------------------------------------------

Types.ToggleButton = {
    build = function(el)
        buttonBuild(el)
        el._checked = false
        Types._h.wireClick(el, el.hit, function(e)
            local newVal = not (e._checked == true)
            e._checked = newVal
            Core.commit(e, "IsChecked", newVal)
            Core.fire(e, newVal and "Checked" or "Unchecked")
        end)
    end,
    radius = 4,
    borderThickness = 1,
    get = function(el, name)
        if name == "IsChecked" then return el._checked == true end
    end,
    measure = function(el, aw, ah) return Types._h.buttonMeasure(el, aw, ah) end,
    arrange = function(el, w, h) Types._h.buttonArrange(el, w, h) end,
    apply = function(el)
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if el.props.IsChecked ~= nil then
            el._checked = U.toBool(el.props.IsChecked, el._checked == true)
        end
        local checked = el._checked == true
        local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
        local function nm(base, statePrefix)
            if statePrefix then
                if suffix == "Disabled" then return base .. statePrefix .. "Disabled" end
                if suffix == "Pressed" then return base .. statePrefix .. "Pressed" end
                if suffix == "PointerOver" then return base .. statePrefix .. "PointerOver" end
                return base .. statePrefix
            end
            return base .. suffix
        end
        local bgSpec, fgSpec, brSpec
        if checked then
            bgSpec = Types._h.pick(el, { nm("ToggleButtonBackground", "Checked") }, "@AccentFillColorDefaultBrush")
            fgSpec = Types._h.pick(el, { nm("ToggleButtonForeground", "Checked") }, "@TextOnAccentFillColorPrimaryBrush")
            brSpec = Types._h.pick(el, { nm("ToggleButtonBorderBrush", "Checked") }, "@AccentFillColorDefaultBrush")
        else
            bgSpec = Types._h.pick(el, { "ToggleButtonBackground" .. suffix }, "@ControlFillColorDefaultBrush")
            fgSpec = Types._h.pick(el, { "ToggleButtonForeground" .. suffix }, "@TextFillColorPrimaryBrush")
            brSpec = Types._h.pick(el, { "ToggleButtonBorderBrush" .. suffix }, "@ControlElevationBorderBrush")
        end
        Types._h.buttonApply(el, bgSpec, fgSpec, brSpec, 4, 1, "Normal")
        if checked then
            Types._h.syncVsm(el, Types._h.prefixedVsmCandidates(el, "Checked"))
        else
            Types._h.syncVsm(el, Types._h.commonVsmCandidates(el))
        end
    end,
}

-- ---- HyperlinkButton -----------------------------------------------------

Types.HyperlinkButton = {
    build = function(el)
        Core.buildFrame(el, false)
        el.label = Core.newLabel("Content", el.root)
        el.label.ZIndex = 5
        el.underline = Instance.new("Frame")
        el.underline.Name = "Underline"
        el.underline.BorderSizePixel = 0
        el.underline.BackgroundColor3 = Color3.fromRGB(153, 235, 255)
        el.underline.Size = UDim2.fromOffset(10, 1)
        el.underline.Position = UDim2.fromOffset(0, 0)
        el.underline.Visible = false
        el.underline.ZIndex = 6
        el.underline.Active = false
        el.underline.Parent = el.root
        el.hit = Types._h.newHit(el)
        Types._h.wireClick(el, el.hit, nil)
    end,
    radius = 4,
    borderThickness = 0,
    measure = function(el, aw, ah) return Types._h.buttonMeasure(el, aw, ah, "ButtonPadding", "11,5,11,6") end,
    arrange = function(el, w, h)
        Types._h.buttonArrange(el, w, h, "ButtonPadding", "11,5,11,6")
        local pad = Types._h.pad(el, "ButtonPadding", "11,5,11,6")
        local fs = U.toNumber(el.props.FontSize, 14) or 14
        local text = tostring(el.props.Content or "")
        local tw = U.measureText(text, fs, el.props.FontWeight or "Normal", false, nil)
        local lh = U.measureHeight and U.measureHeight(fs) or U.lineHeight(fs)
        local iy = pad.t + math.max(0, (h - pad.t - pad.b - lh) / 2)
        el.underline.Position = UDim2.fromOffset(U.round(pad.l), U.round(iy + lh - 1))
        el.underline.Size = UDim2.fromOffset(math.max(0, U.round(tw)), 1)
        el.underline.Visible = el.hovered and not el.disabled and (el.contentEl == nil)
    end,
    apply = function(el)
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
        local bgSpec = Types._h.pick(el, { "HyperlinkButtonBackground" .. suffix }, "@SubtleFillColorTransparentBrush")
        local fgSpec = Types._h.pick(el, { "HyperlinkButtonForeground" .. suffix }, "@AccentTextFillColorPrimaryBrush")
        Types._h.buttonApply(el, bgSpec, fgSpec, nil, 4, 0, "Normal")
        if el.underline then
            local c, a = Core.brush(el, "@AccentFillColorDefaultBrush", nil)
            if c then
                el.underline.BackgroundColor3 = c
                el.underline.BackgroundTransparency = 1 - (a or 1)
            end
            el.underline.Visible = el.hovered and not disabled and (el.contentEl == nil)
        end
        Types._h.syncVsm(el, Types._h.commonVsmCandidates(el))
    end,
}

-- ---- TextBox -------------------------------------------------------------

Types.TextBox = {
    build = function(el)
        Core.buildFrame(el, false)
        el.headerLabel = Core.newLabel("Header", el.root)
        el.headerLabel.ZIndex = 5
        el.descLabel = Core.newLabel("Description", el.root)
        el.descLabel.ZIndex = 5

        local field = Instance.new("Frame")
        field.Name = "Field"
        field.BackgroundTransparency = 1
        field.BorderSizePixel = 0
        field.Active = false
        field.ZIndex = 2
        field.Parent = el.root
        el.field = field

        local fb = Instance.new("Frame")
        fb.Name = "FieldBox"
        fb.BackgroundTransparency = 1
        fb.BorderSizePixel = 0
        fb.Size = UDim2.fromScale(1, 1)
        fb.Position = UDim2.fromOffset(0, 0)
        fb.Active = false
        fb.ZIndex = 1
        fb.Parent = field
        el.fieldBox = fb
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 4)
        corner.Parent = fb
        el.fieldCorner = corner
        local stroke = Instance.new("UIStroke")
        stroke.Name = "Stroke"
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Thickness = 1
        stroke.Parent = fb
        el.fieldStroke = stroke

        local underline = Instance.new("Frame")
        underline.Name = "FocusLine"
        underline.BorderSizePixel = 0
        underline.Active = false
        underline.ZIndex = 4
        underline.Visible = false
        underline.Size = UDim2.fromOffset(10, 2)
        underline.Position = UDim2.fromOffset(0, 0)
        underline.Parent = field
        el.underline = underline

        local input = Instance.new("TextBox")
        input.Name = "Input"
        input.BackgroundTransparency = 1
        input.BorderSizePixel = 0
        input.Text = ""
        input.PlaceholderText = ""
        input.ClearTextOnFocus = false
        input.TextXAlignment = Enum.TextXAlignment.Left
        input.TextYAlignment = Enum.TextYAlignment.Center
        input.TextWrapped = false
        input.MultiLine = false
        input.RichText = false
        input.ZIndex = 5
        input.Active = true
        input.Parent = field
        el.input = input

        el._syncing = false
        input:GetPropertyChangedSignal("Text"):Connect(function()
            if el.destroyed or el._syncing then return end
            local t = input.Text
            if el.props.Text ~= t then
                Core.commit(el, "Text", t)
                Core.fire(el, "TextChanged", t)
            end
        end)
        input.Focused:Connect(function()
            if el.destroyed then return end
            el.focused = true
            if el.def.apply then el.def.apply(el) end
            Core.fire(el, "GotFocus")
        end)
        input.FocusLost:Connect(function(enterPressed)
            if el.destroyed then return end
            el.focused = false
            if el.def.apply then el.def.apply(el) end
            Core.fire(el, "LostFocus")
        end)
        input.MouseEnter:Connect(function()
            if el.destroyed or el.disabled then return end
            el.hovered = true
            if el.def.apply then el.def.apply(el) end
        end)
        input.MouseLeave:Connect(function()
            if el.destroyed then return end
            el.hovered = false
            if el.def.apply then el.def.apply(el) end
        end)
    end,
    radius = 4,
    methods = {
        Focus = function(el) if el.input then el.input:CaptureFocus() end end,
        Blur = function(el) if el.input then el.input:ReleaseFocus() end end,
    },
    get = function(el, name)
        if name == "Text" then return el.props.Text or "" end
    end,
    set = function(el, name, value)
        if name == "Text" and el.input then
            local t = (value == nil) and "" or tostring(value)
            if el.input.Text ~= t then
                el._syncing = true
                el.input.Text = t
                el._syncing = false
            end
        end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local header = tostring(p.Header or "")
        local desc = tostring(p.Description or "")
        local hH = (header ~= "") and (19 + 8) or 0
        local dH = (desc ~= "") and (16 + 4) or 0
        local innerW = U.isFinite(availW) and math.max(0, availW) or INF
        local w = 120
        if U.isFinite(innerW) then
            w = math.max(120, math.min(innerW, 360))
        end
        -- natural width from content / placeholder when unconstrained
        local contentText = tostring(p.Text or "")
        local ph = tostring(p.PlaceholderText or "")
        local tw = math.max(U.measureText(contentText, 14, "Regular", false, nil), U.measureText(ph, 14, "Regular", false, nil))
        local maxW = U.isFinite(innerW) and math.max(120, innerW) or (tw + 32)
        if header ~= "" then maxW = math.max(maxW, U.measureText(header, 14, "Regular", false, nil)) end
        if desc ~= "" then maxW = math.max(maxW, U.measureText(desc, 12, "Regular", false, nil)) end
        local fieldH = 32
        return maxW, hH + fieldH + dH
    end,
    arrange = function(el, w, h)
        local p = el.props
        local header = tostring(p.Header or "")
        local desc = tostring(p.Description or "")
        local hH = (header ~= "") and (19 + 8) or 0
        local dH = (desc ~= "") and (16 + 4) or 0
        local fieldH = math.max(32, h - hH - dH)
        el.field.Position = UDim2.fromOffset(0, math.floor(hH))
        el.field.Size = UDim2.fromOffset(math.floor(w), math.floor(fieldH))
        el.fieldBox.Position = UDim2.fromOffset(0, 0)
        el.fieldBox.Size = UDim2.fromOffset(math.floor(w), math.floor(fieldH))
        el.underline.Position = UDim2.fromOffset(0, math.max(0, math.floor(fieldH) - 2))
        el.underline.Size = UDim2.fromOffset(math.floor(w), 2)
        el.input.Position = UDim2.fromOffset(10, 1)
        el.input.Size = UDim2.fromOffset(math.max(0, math.floor(w) - 20), math.max(0, math.floor(fieldH) - 2))
        el.headerLabel.Position = UDim2.fromOffset(0, 0)
        el.headerLabel.Size = UDim2.fromOffset(math.floor(w), 19)
        el.descLabel.Position = UDim2.fromOffset(0, math.floor(hH + fieldH + 4))
        el.descLabel.Size = UDim2.fromOffset(math.floor(w), math.max(0, 16))
        el.fieldH_arranged = fieldH
    end,
    apply = function(el)
        Core.applyBox(el)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        local header = tostring(p.Header or "")
        local desc = tostring(p.Description or "")
        local focused = el.focused and not disabled
        local suffix = disabled and "Disabled" or (focused and "Focused" or (el.hovered and "PointerOver" or ""))
        local bgSpec = Types._h.pick(el, { "TextControlBackground" .. suffix }, "@TextControlBackground")
        local brSpec = Types._h.pick(el, { "TextControlBorderBrush" .. suffix }, "@TextControlBorderBrush")
        local fgSpec = Types._h.pick(el, { "TextControlForeground" .. suffix }, "@TextControlForeground")
        local phSpec = Types._h.pick(el, { "TextControlPlaceholderForeground" .. suffix }, "@TextControlPlaceholderForeground")

        local bgC, bgA = Core.brush(el, bgSpec, nil)
        if bgC and (bgA or 1) > 0 then
            el.fieldBox.BackgroundColor3 = bgC
            el.fieldBox.BackgroundTransparency = 1 - U.clamp(bgA, 0, 1)
        else
            el.fieldBox.BackgroundTransparency = 1
        end
        local rad = 4
        if p.CornerRadius ~= nil then rad = U.parseCorner(p.CornerRadius, 4).tl or 4 end
        el.fieldCorner.CornerRadius = UDim.new(0, rad)
        local bc, ba = Core.brush(el, brSpec, nil)
        if bc then
            el.fieldStroke.Enabled = true
            el.fieldStroke.Color = bc
            el.fieldStroke.Transparency = 1 - U.clamp(ba or 1, 0, 1)
            el.fieldStroke.Thickness = 1
        else
            el.fieldStroke.Enabled = false
        end
        local accC, accA = Core.brush(el, "@AccentFillColorDefaultBrush", nil)
        local underlineBrush = Core.brush(el, "@TextControlBorderBrushFocused", nil) or accC
        if underlineBrush then
            el.underline.BackgroundColor3 = underlineBrush
            el.underline.BackgroundTransparency = 1 - U.clamp((Core.brush(el, "@TextControlBorderBrushFocused", nil) and select(2, Core.brush(el, "@TextControlBorderBrushFocused", nil))) or 1, 0, 1)
        end
        el.underline.Visible = focused

        local fgC, fgA = Core.brush(el, fgSpec, nil)
        local fgOv = Anim.getColorOverride and Anim.getColorOverride(el, "foreground") or nil
        local phC, phA = Core.brush(el, phSpec, nil)
        local text = tostring(p.Text or "")
        el._syncing = true
        if el.input.Text ~= text then el.input.Text = text end
        el._syncing = false
        el.input.PlaceholderText = tostring(p.PlaceholderText or "")
        el.input.FontFace = U.uiFont("Regular", false)
        el.input.TextSize = U.effectiveFontSize(text ~= "" and text or tostring(p.PlaceholderText or "Ag"), 14)
        el.input.TextColor3 = fgOv or fgC or Color3.new(1, 1, 1)
        el.input.TextTransparency = 1 - U.clamp(fgA or 1, 0, 1)
        el.input.PlaceholderColor3 = phC or Color3.fromRGB(150, 150, 150)
        el.input.TextEditable = not disabled and not U.toBool(p.IsReadOnly, false)
        local acceptsReturn = U.toBool(p.AcceptsReturn, false)
        local wrap = tostring(p.TextWrapping or "NoWrap"):lower() ~= "nowrap"
        el.input.MultiLine = acceptsReturn
        el.input.TextWrapped = acceptsReturn or wrap
        el.input.Active = not disabled
        el.input.TextYAlignment = acceptsReturn and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center

        el.headerLabel.Visible = header ~= ""
        if header ~= "" then
            Core.setLabel(el, el.headerLabel, header, 14, "Regular", disabled and "@TextFillColorDisabledBrush" or "@TextFillColorPrimaryBrush")
        end
        el.descLabel.Visible = desc ~= ""
        if desc ~= "" then
            Core.setLabel(el, el.descLabel, desc, 12, "Regular", "@TextFillColorSecondaryBrush")
        end
        if disabled then
            Types._h.syncVsm(el, { "Disabled", "Normal" })
        elseif focused then
            Types._h.syncVsm(el, { "Focused", "Normal" })
        elseif el.hovered then
            Types._h.syncVsm(el, { "PointerOver", "Normal" })
        else
            Types._h.syncVsm(el, { "Normal" })
        end
    end,
}

-- ---- ToggleSwitch --------------------------------------------------------

Types.ToggleSwitch = {
    build = function(el)
        Core.buildFrame(el, false)
        el._on = false
        el.headerLabel = Core.newLabel("Header", el.root)
        el.headerLabel.ZIndex = 5
        el.contentLabel = Core.newLabel("OnOffContent", el.root)
        el.contentLabel.ZIndex = 5

        local track = Instance.new("Frame")
        track.Name = "Track"
        track.BackgroundTransparency = 1
        track.BorderSizePixel = 0
        track.Active = false
        track.Size = UDim2.fromOffset(40, 20)
        track.Position = UDim2.fromOffset(0, 0)
        track.ZIndex = 3
        track.Parent = el.root
        local tc = Instance.new("UICorner")
        tc.CornerRadius = UDim.new(1, 0)
        tc.Parent = track
        local ts = Instance.new("UIStroke")
        ts.Name = "Stroke"
        ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        ts.Thickness = 1
        ts.Parent = track
        el.track = track
        el.trackStroke = ts

        local knob = Instance.new("Frame")
        knob.Name = "Knob"
        knob.BackgroundTransparency = 1
        knob.BorderSizePixel = 0
        knob.Active = false
        knob.Size = UDim2.fromOffset(12, 12)
        knob.Position = UDim2.fromOffset(4, 0)
        knob.ZIndex = 4
        knob.Parent = el.root
        local kc = Instance.new("UICorner")
        kc.CornerRadius = UDim.new(1, 0)
        kc.Parent = knob
        el.knob = knob

        el.hit = Types._h.newHit(el)
        Types._h.wireClick(el, el.hit, function(e)
            local newVal = not (e._on == true)
            e._on = newVal
            Core.commit(e, "IsOn", newVal)
            Core.fire(e, "Toggled")
        end)
    end,
    radius = 0,
    get = function(el, name)
        if name == "IsOn" then return el._on == true end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local header = tostring(p.Header or "")
        local onContent = tostring(p.OnContent or "On")
        local offContent = tostring(p.OffContent or "Off")
        local content = el._on and onContent or offContent
        local hH = (header ~= "") and (19 + 8) or 0
        local hw = header ~= "" and U.measureText(header, 14, "Regular", false, nil) or 0
        local cw = U.measureText(content, 14, "Regular", false, nil)
        return math.max(hw, 48 + cw), hH + 32
    end,
    arrange = function(el, w, h)
        local p = el.props
        local header = tostring(p.Header or "")
        local hH = (header ~= "") and (19 + 8) or 0
        el.headerLabel.Position = UDim2.fromOffset(0, 0)
        el.headerLabel.Size = UDim2.fromOffset(math.floor(w), 19)
        local rowY = hH
        el.track.Position = UDim2.fromOffset(0, rowY + 6)
        el.track.Size = UDim2.fromOffset(40, 20)
        local knobX = el._on and 24 or 4
        el.knob.Position = UDim2.fromOffset(knobX, rowY + 10)
        el.knob.Size = UDim2.fromOffset(12, 12)
        el.knobX = knobX
        el.contentLabel.Position = UDim2.fromOffset(48, rowY)
        el.contentLabel.Size = UDim2.fromOffset(math.max(0, math.floor(w) - 48), 32)
        el.contentLabel.TextXAlignment = Enum.TextXAlignment.Left
        el.contentLabel.TextYAlignment = Enum.TextYAlignment.Center
    end,
    apply = function(el)
        Core.applyBox(el, nil, nil, 0, 0)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if p.IsOn ~= nil then el._on = U.toBool(p.IsOn, el._on == true) end
        local on = el._on == true
        local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
        local fillToken = (on and "ToggleSwitchFillOn" or "ToggleSwitchFillOff") .. suffix
        local fillSpec = Types._h.pick(el, { fillToken }, on and "@AccentFillColorDefaultBrush" or "@ControlAltFillColorSecondaryBrush")
        local fc, fa = Core.brush(el, fillSpec, nil)
        if fc and (fa or 1) > 0 then
            el.track.BackgroundColor3 = fc
            el.track.BackgroundTransparency = 1 - U.clamp(fa, 0, 1)
        else
            el.track.BackgroundTransparency = 1
        end
        local strokeToken = (on and "ToggleSwitchStrokeOn" or "ToggleSwitchStrokeOff") .. suffix
        local strokeSpec = Types._h.pick(el, { strokeToken }, on and "@AccentFillColorDefaultBrush" or "@ControlStrongStrokeColorDefaultBrush")
        local sc, sa = Core.brush(el, strokeSpec, nil)
        local showStroke = not on or (el.app:TokenRaw("ToggleSwitchOnStrokeThickness") or "0") ~= "0"
        if sc and not disabled or (sc and disabled and not on) then
            el.trackStroke.Enabled = (not on) or showStroke
            el.trackStroke.Color = sc
            el.trackStroke.Transparency = 1 - U.clamp(sa or 1, 0, 1)
        else
            el.trackStroke.Enabled = false
        end
        local knobToken = (on and "ToggleSwitchKnobFillOn" or "ToggleSwitchKnobFillOff") .. suffix
        local knobSpec = Types._h.pick(el, { knobToken }, on and "@TextOnAccentFillColorPrimaryBrush" or "@TextFillColorSecondaryBrush")
        local kc, ka = Core.brush(el, knobSpec, nil)
        el.knob.BackgroundColor3 = kc or Color3.new(1, 1, 1)
        el.knob.BackgroundTransparency = kc and (1 - U.clamp(ka or 1, 0, 1)) or 1

        local header = tostring(p.Header or "")
        el.headerLabel.Visible = header ~= ""
        if header ~= "" then
            Core.setLabel(el, el.headerLabel, header, 14, "Regular", disabled and "@TextFillColorDisabledBrush" or "@TextFillColorPrimaryBrush")
        end
        local content = on and tostring(p.OnContent or "On") or tostring(p.OffContent or "Off")
        local contentFg = Types._h.pick(el, { "ToggleSwitchContentForeground" .. (disabled and "Disabled" or "") }, "@TextFillColorPrimaryBrush")
        Core.setLabel(el, el.contentLabel, content, 14, "Regular", contentFg, "@TextFillColorPrimaryBrush")
        el.contentLabel.TextXAlignment = Enum.TextXAlignment.Left
        el.contentLabel.TextYAlignment = Enum.TextYAlignment.Center
        -- keep knob/track position in sync even before next arrange
        local hH = (header ~= "") and (19 + 8) or 0
        local knobX = on and 24 or 4
        el.knobX = knobX
        if el.h > 0 then
            el.track.Position = UDim2.fromOffset(0, math.floor(hH) + 6)
            el.knob.Position = UDim2.fromOffset(knobX, math.floor(hH) + 10)
        end
        Types._h.syncVsm(el, Types._h.prefixedVsmCandidates(el, on and "On" or "Off"))
    end,
}

-- ---- CheckBox ------------------------------------------------------------

Types.CheckBox = {
    build = function(el)
        Core.buildFrame(el, false)
        el._checked = false
        local cb = Instance.new("Frame")
        cb.Name = "CheckBox"
        cb.BackgroundTransparency = 1
        cb.BorderSizePixel = 0
        cb.Active = false
        cb.Size = UDim2.fromOffset(20, 20)
        cb.Position = UDim2.fromOffset(0, 0)
        cb.ZIndex = 3
        cb.Parent = el.root
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 4)
        c.Parent = cb
        local st = Instance.new("UIStroke")
        st.Name = "Stroke"
        st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        st.Thickness = 1
        st.Parent = cb
        el.cb = cb
        el.cbStroke = st

        local glyph = Instance.new("Frame")
        glyph.Name = "Glyph"
        glyph.BackgroundTransparency = 1
        glyph.BorderSizePixel = 0
        glyph.Active = false
        glyph.Size = UDim2.fromOffset(12, 12)
        glyph.Position = UDim2.fromOffset(4, 4)
        glyph.ZIndex = 5
        glyph.Visible = false
        glyph.Parent = cb
        el.glyph = glyph

        el.label = Core.newLabel("Content", el.root)
        el.label.ZIndex = 5
        el.hit = Types._h.newHit(el)
        Types._h.wireClick(el, el.hit, function(e)
            local cur = e._checked
            local nextVal
            if U.toBool(e.props.IsThreeState, false) then
                if cur == true then nextVal = nil
                elseif cur == nil then nextVal = false
                else nextVal = true end
            else
                nextVal = not (cur == true)
            end
            e._checked = nextVal
            if nextVal == nil then
                e.props.IsChecked = nil
                e.def.apply(e)
                Core.pushBinding(e, "IsChecked")
                Core.invalidate(e)
                Core.fire(e, "Indeterminate")
            else
                Core.commit(e, "IsChecked", nextVal)
                Core.fire(e, nextVal and "Checked" or "Unchecked")
            end
        end)
    end,
    radius = 0,
    get = function(el, name)
        if name == "IsChecked" then return el._checked end
    end,
    measure = function(el, availW, availH)
        local innerAW = U.isFinite(availW) and math.max(0, availW - 28) or INF
        if el.contentEl then
            local cw, ch = Core.measure(el.contentEl, innerAW, INF)
            return 28 + cw, math.max(32, ch)
        end
        local text = tostring(el.props.Content or "")
        local tw, th = U.measureText(text, U.toNumber(el.props.FontSize, 14) or 14, "Regular", false, nil)
        return 28 + tw, math.max(32, th)
    end,
    arrange = function(el, w, h)
        local by = math.floor((h - 20) / 2)
        el.cb.Position = UDim2.fromOffset(0, by)
        el.cb.Size = UDim2.fromOffset(20, 20)
        el.glyph.Position = UDim2.fromOffset(4, 4)
        el.glyph.Size = UDim2.fromOffset(12, 12)
        if el.contentEl then
            el.label.Visible = false
            local cw, ch = Core.measure(el.contentEl, math.max(0, w - 28), INF)
            cw = math.min(cw, math.max(0, w - 28))
            ch = math.min(ch, h)
            Core.arrange(el.contentEl, 28, math.floor((h - ch) / 2), cw, ch)
        else
            el.label.Visible = true
            el.label.Position = UDim2.fromOffset(28, 0)
            el.label.Size = UDim2.fromOffset(math.max(0, math.floor(w) - 28), math.floor(h))
            el.label.TextYAlignment = Enum.TextYAlignment.Center
            el.label.TextXAlignment = Enum.TextXAlignment.Left
        end
    end,
    apply = function(el)
        Core.applyBox(el, nil, nil, 0, 0)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if p.IsChecked ~= nil then
            if type(p.IsChecked) == "string" and p.IsChecked:lower() == "indeterminate" then
                el._checked = nil
            else
                el._checked = U.toBool(p.IsChecked, el._checked == true)
            end
        end
        local state = (el._checked == nil) and "Indeterminate" or (el._checked and "Checked" or "Unchecked")
        local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
        local fillC, fillA = Core.brush(el, Types._h.pick(el, { "CheckBoxCheckBackgroundFill" .. state .. suffix }, "@ControlAltFillColorSecondaryBrush"), nil)
        if fillC and (fillA or 1) > 0 then
            el.cb.BackgroundColor3 = fillC
            el.cb.BackgroundTransparency = 1 - U.clamp(fillA, 0, 1)
        else
            el.cb.BackgroundTransparency = 1
        end
        local stC, stA = Core.brush(el, Types._h.pick(el, { "CheckBoxCheckBackgroundStroke" .. state .. suffix }, "@ControlStrongStrokeColorDefaultBrush"), nil)
        if stC then
            el.cbStroke.Enabled = true
            el.cbStroke.Color = stC
            el.cbStroke.Transparency = 1 - U.clamp(stA or 1, 0, 1)
            el.cbStroke.Thickness = 1
        else
            el.cbStroke.Enabled = false
        end
        local showGlyph = el._checked ~= false
        el.glyph.Visible = showGlyph
        if showGlyph then
            local gs = Types._h.pick(el, { "CheckBoxCheckGlyphForeground" .. state .. suffix }, "@TextOnAccentFillColorPrimaryBrush")
            local gc, ga = Core.brush(el, gs, nil)
            Icons.paint(el.glyph, state == "Indeterminate" and "indeterminate" or "checkmark", 12, { color = gc or Color3.new(1, 1, 1), alpha = ga or 1 })
        end
        local fg = Types._h.pick(el, { "CheckBoxForeground" .. state .. suffix, "CheckBoxForeground" .. state }, "@TextFillColorPrimaryBrush")
        if el.contentEl then
            el.label.Visible = false
        else
            local text = tostring(p.Content or "")
            Core.setLabel(el, el.label, text, U.toNumber(p.FontSize, 14) or 14, p.FontWeight or "Regular", fg, "@TextFillColorPrimaryBrush")
            el.label.TextYAlignment = Enum.TextYAlignment.Center
        end
        Types._h.syncVsm(el, Types._h.prefixedVsmCandidates(el, state))
    end,
}

-- ---- RadioButton ---------------------------------------------------------

Types._h.uncheckOtherRadios = function(el)
    local app = el.app
    local myGroup = el.props.GroupName
    if app and app.EachRoot then
        app:EachRoot(function(r)
            Core.walk(r, function(o)
                if o ~= el and o.kind == "RadioButton" and not o.destroyed then
                    local og = o.props.GroupName
                    local same
                    if myGroup ~= nil or og ~= nil then
                        same = myGroup ~= nil and og ~= nil and tostring(myGroup):lower() == tostring(og):lower()
                    else
                        same = (o.parent == el.parent)
                    end
                    if same and o._checked then
                        o._checked = false
                        o.props.IsChecked = false
                        o.def.apply(o)
                        Core.pushBinding(o, "IsChecked")
                        Core.fire(o, "Unchecked")
                        Core.invalidate(o)
                    end
                end
            end)
        end)
    end
end

Types.RadioButton = {
    build = function(el)
        Core.buildFrame(el, false)
        el._checked = false
        local ring = Instance.new("Frame")
        ring.Name = "Ring"
        ring.BackgroundTransparency = 1
        ring.BorderSizePixel = 0
        ring.Active = false
        ring.Size = UDim2.fromOffset(20, 20)
        ring.Position = UDim2.fromOffset(0, 0)
        ring.ZIndex = 3
        ring.Parent = el.root
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = ring
        local st = Instance.new("UIStroke")
        st.Name = "Stroke"
        st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        st.Thickness = 1
        st.Parent = ring
        el.ring = ring
        el.ringStroke = st

        local dot = Instance.new("Frame")
        dot.Name = "Dot"
        dot.BackgroundTransparency = 1
        dot.BorderSizePixel = 0
        dot.Active = false
        dot.Size = UDim2.fromOffset(10, 10)
        dot.Position = UDim2.fromOffset(5, 5)
        dot.ZIndex = 5
        dot.Visible = false
        dot.Parent = ring
        local dc = Instance.new("UICorner")
        dc.CornerRadius = UDim.new(1, 0)
        dc.Parent = dot
        el.dot = dot

        el.label = Core.newLabel("Content", el.root)
        el.label.ZIndex = 5
        el.hit = Types._h.newHit(el)
        Types._h.wireClick(el, el.hit, function(e)
            if e._checked then return end
            Types._h.uncheckOtherRadios(e)
            e._checked = true
            Core.commit(e, "IsChecked", true)
            Core.fire(e, "Checked")
        end)
    end,
    radius = 0,
    get = function(el, name)
        if name == "IsChecked" then return el._checked == true end
    end,
    measure = function(el, availW, availH)
        local innerAW = U.isFinite(availW) and math.max(0, availW - 28) or INF
        if el.contentEl then
            local cw, ch = Core.measure(el.contentEl, innerAW, INF)
            return 28 + cw, math.max(32, ch)
        end
        local text = tostring(el.props.Content or "")
        local tw, th = U.measureText(text, U.toNumber(el.props.FontSize, 14) or 14, "Regular", false, nil)
        return 28 + tw, math.max(32, th)
    end,
    arrange = function(el, w, h)
        local by = math.floor((h - 20) / 2)
        el.ring.Position = UDim2.fromOffset(0, by)
        el.ring.Size = UDim2.fromOffset(20, 20)
        el.dot.Position = UDim2.fromOffset(5, 5)
        el.dot.Size = UDim2.fromOffset(10, 10)
        if el.contentEl then
            el.label.Visible = false
            local cw, ch = Core.measure(el.contentEl, math.max(0, w - 28), INF)
            cw = math.min(cw, math.max(0, w - 28))
            ch = math.min(ch, h)
            Core.arrange(el.contentEl, 28, math.floor((h - ch) / 2), cw, ch)
        else
            el.label.Visible = true
            el.label.Position = UDim2.fromOffset(28, 0)
            el.label.Size = UDim2.fromOffset(math.max(0, math.floor(w) - 28), math.floor(h))
            el.label.TextYAlignment = Enum.TextYAlignment.Center
            el.label.TextXAlignment = Enum.TextXAlignment.Left
        end
    end,
    apply = function(el)
        Core.applyBox(el, nil, nil, 0, 0)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if p.IsChecked ~= nil then el._checked = U.toBool(p.IsChecked, el._checked == true) end
        local checked = el._checked == true
        local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
        local fillTok, strokeTok
        if checked then
            fillTok = "RadioButtonOuterEllipseCheckedFill" .. suffix
            strokeTok = "RadioButtonOuterEllipseCheckedStroke" .. suffix
        else
            fillTok = "RadioButtonOuterEllipseFill" .. suffix
            strokeTok = "RadioButtonOuterEllipseStroke" .. suffix
        end
        local fc, fa = Core.brush(el, Types._h.pick(el, { fillTok }, "@ControlAltFillColorSecondaryBrush"), nil)
        if fc and (fa or 1) > 0 then
            el.ring.BackgroundColor3 = fc
            el.ring.BackgroundTransparency = 1 - U.clamp(fa, 0, 1)
        else
            el.ring.BackgroundTransparency = 1
        end
        local sc, sa = Core.brush(el, Types._h.pick(el, { strokeTok }, checked and "@AccentFillColorDefaultBrush" or "@ControlStrongStrokeColorDefaultBrush"), nil)
        if sc then
            el.ringStroke.Enabled = true
            el.ringStroke.Color = sc
            el.ringStroke.Transparency = 1 - U.clamp(sa or 1, 0, 1)
            el.ringStroke.Thickness = 1
        else
            el.ringStroke.Enabled = false
        end
        el.dot.Visible = checked
        if checked then
            local gs = Types._h.pick(el, { "RadioButtonCheckGlyphFill" .. suffix }, "@TextOnAccentFillColorPrimaryBrush")
            local gc, ga = Core.brush(el, gs, nil)
            el.dot.BackgroundColor3 = gc or Color3.new(1, 1, 1)
            el.dot.BackgroundTransparency = 1 - U.clamp(ga or 1, 0, 1)
        end
        local fg = Types._h.pick(el, { "RadioButtonForeground" .. (disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))) }, "@TextFillColorPrimaryBrush")
        if el.contentEl then
            el.label.Visible = false
        else
            local text = tostring(p.Content or "")
            Core.setLabel(el, el.label, text, U.toNumber(p.FontSize, 14) or 14, p.FontWeight or "Regular", fg, "@TextFillColorPrimaryBrush")
            el.label.TextYAlignment = Enum.TextYAlignment.Center
        end
        Types._h.syncVsm(el, Types._h.prefixedVsmCandidates(el, checked and "Checked" or "Unchecked"))
    end,
}

-- ---- Slider --------------------------------------------------------------

Types.Slider = {
    build = function(el)
        Core.buildFrame(el, false)
        el.headerLabel = Core.newLabel("Header", el.root)
        el.headerLabel.ZIndex = 5

        local track = Instance.new("Frame")
        track.Name = "Track"
        track.BorderSizePixel = 0
        track.BackgroundColor3 = Color3.fromRGB(120, 120, 120)
        track.Active = false
        track.Size = UDim2.fromOffset(100, 4)
        track.Position = UDim2.fromOffset(0, 0)
        track.ZIndex = 3
        track.Parent = el.root
        local tc = Instance.new("UICorner")
        tc.CornerRadius = UDim.new(0, 2)
        tc.Parent = track
        el.track = track

        local fill = Instance.new("Frame")
        fill.Name = "Fill"
        fill.BorderSizePixel = 0
        fill.BackgroundColor3 = Color3.fromRGB(96, 205, 255)
        fill.Active = false
        fill.Size = UDim2.fromOffset(0, 4)
        fill.Position = UDim2.fromOffset(0, 0)
        fill.ZIndex = 4
        fill.Parent = el.root
        local fc = Instance.new("UICorner")
        fc.CornerRadius = UDim.new(0, 2)
        fc.Parent = fill
        el.fill = fill

        local thumb = Instance.new("Frame")
        thumb.Name = "Thumb"
        thumb.BorderSizePixel = 0
        thumb.BackgroundColor3 = Color3.fromRGB(96, 205, 255)
        thumb.Active = false
        thumb.Size = UDim2.fromOffset(18, 18)
        thumb.Position = UDim2.fromOffset(0, 0)
        thumb.ZIndex = 6
        thumb.Parent = el.root
        local thc = Instance.new("UICorner")
        thc.CornerRadius = UDim.new(1, 0)
        thc.Parent = thumb
        el.thumb = thumb

        el.hit = Types._h.newHit(el)
        el.trackX = 9
        el.trackW = 100
        el.areaY = 0
        el.dragging = false
        el.dragConns = {}
        local function stopDrag()
            el.dragging = false
            el.pressed = false
            for _, c in ipairs(el.dragConns) do pcall(function() c:Disconnect() end) end
            el.dragConns = {}
            if el.def.apply then el.def.apply(el) end
        end
        local function setFromScreenX(screenX)
            local rootAbs
            local ok = pcall(function() rootAbs = el.root.AbsolutePosition.X end)
            if not ok or not rootAbs then return end
            local tw = el.trackW or 1
            if tw <= 0 then return end
            local frac = U.clamp((screenX - (rootAbs + (el.trackX or 0))) / tw, 0, 1)
            local p = el.props
            local minV = U.toNumber(p.Minimum, 0) or 0
            local maxV = U.toNumber(p.Maximum, 100) or 100
            if maxV <= minV then return end
            local raw = minV + frac * (maxV - minV)
            local step = U.toNumber(p.StepFrequency, 1) or 0
            if step and step > 0 then
                raw = minV + math.floor((raw - minV) / step + 0.5) * step
            end
            raw = U.clamp(raw, minV, maxV)
            raw = math.floor(raw * 1000000 + 0.5) / 1000000
            local cur = U.toNumber(p.Value, minV) or minV
            if math.abs(raw - cur) > 1e-9 then
                Core.commit(el, "Value", raw)
                Core.fire(el, "ValueChanged", raw)
            end
        end
        el._setFromScreenX = setFromScreenX
        el:hitEvents(setFromScreenX, stopDrag)
    end,
    radius = 0,
    methods = {
        hitEvents = function(el, setFromScreenX, stopDrag)
            local hit = el.hit
            hit.MouseEnter:Connect(function()
                if el.destroyed or el.disabled then return end
                el.hovered = true
                if el.def.apply then el.def.apply(el) end
            end)
            hit.MouseLeave:Connect(function()
                if el.destroyed then return end
                el.hovered = false
                if not el.dragging then el.pressed = false end
                if el.def.apply then el.def.apply(el) end
            end)
            hit.InputBegan:Connect(function(input)
                if el.destroyed or el.disabled then return end
                local ut = input.UserInputType
                if ut ~= Enum.UserInputType.MouseButton1 and ut ~= Enum.UserInputType.Touch then return end
                el.dragging = true
                el.pressed = true
                if el.def.apply then el.def.apply(el) end
                setFromScreenX(input.Position.X)
                el.dragConns[#el.dragConns + 1] = UserInputService.InputChanged:Connect(function(inp)
                    local t = inp.UserInputType
                    if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
                        if el.dragging then setFromScreenX(inp.Position.X) end
                    end
                end)
                el.dragConns[#el.dragConns + 1] = UserInputService.InputEnded:Connect(function(inp)
                    local t = inp.UserInputType
                    if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
                        stopDrag()
                    end
                end)
            end)
        end,
        _refreshGeometry = function(el)
            local p = el.props
            local disabled = Types._h.isDisabled(el)
            local suffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
            local trackC, trackA = Core.brush(el, Types._h.pick(el, { "SliderTrackFill" .. suffix }, "@ControlStrongFillColorDefaultBrush"), nil)
            local fillC, fillA = Core.brush(el, Types._h.pick(el, { "SliderTrackValueFill" .. suffix }, "@AccentFillColorDefaultBrush"), nil)
            local thumbC, thumbA = Core.brush(el, Types._h.pick(el, { "SliderThumbBackground" .. suffix }, "@AccentFillColorDefaultBrush"), nil)
            if trackC then
                el.track.BackgroundColor3 = trackC
                el.track.BackgroundTransparency = 1 - U.clamp(trackA or 1, 0, 1)
            end
            if fillC then
                el.fill.BackgroundColor3 = fillC
                el.fill.BackgroundTransparency = 1 - U.clamp(fillA or 1, 0, 1)
            end
            if thumbC then
                el.thumb.BackgroundColor3 = thumbC
                el.thumb.BackgroundTransparency = 1 - U.clamp(thumbA or 1, 0, 1)
            end
            local minV = U.toNumber(p.Minimum, 0) or 0
            local maxV = U.toNumber(p.Maximum, 100) or 100
            local val = U.toNumber(p.Value, minV) or minV
            local frac = (maxV > minV) and U.clamp((val - minV) / (maxV - minV), 0, 1) or 0
            el.fraction = frac
            local trackX = el.trackX or 9
            local trackW = el.trackW or 0
            local baseY = el.areaY or 0
            local cy = baseY + 16
            el.track.Position = UDim2.fromOffset(trackX, cy - 2)
            el.track.Size = UDim2.fromOffset(math.max(0, trackW), 4)
            local fillW = math.floor(trackW * frac + 0.5)
            el.fill.Position = UDim2.fromOffset(trackX, cy - 2)
            el.fill.Size = UDim2.fromOffset(fillW, 4)
            local thumbX = trackX + trackW * frac - 9
            el.thumb.Position = UDim2.fromOffset(math.floor(thumbX + 0.5), cy - 9)
            el.thumb.Size = UDim2.fromOffset(18, 18)
            el.thumbX = math.floor(thumbX + 0.5)
        end,
    },
    destroy = function(el)
        for _, c in ipairs(el.dragConns or {}) do pcall(function() c:Disconnect() end) end
        el.dragConns = {}
    end,
    get = function(el, name)
        if name == "Value" then return U.toNumber(el.props.Value, U.toNumber(el.props.Minimum, 0) or 0) or 0 end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local header = tostring(p.Header or "")
        local hH = (header ~= "") and (19 + 8) or 0
        local w = 180
        if U.isFinite(availW) and availW > 0 then w = math.max(80, math.min(availW, 1000000)) end
        if header ~= "" then w = math.max(w, U.measureText(header, 14, "Regular", false, nil)) end
        return w, hH + 32
    end,
    arrange = function(el, w, h)
        local p = el.props
        local header = tostring(p.Header or "")
        local hH = (header ~= "") and (19 + 8) or 0
        el.headerLabel.Position = UDim2.fromOffset(0, 0)
        el.headerLabel.Size = UDim2.fromOffset(math.floor(w), 19)
        el.areaY = hH
        el.trackX = 9
        el.trackW = math.max(0, w - 18)
        el:_refreshGeometry()
    end,
    apply = function(el)
        Core.applyBox(el, nil, nil, 0, 0)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if el.hit then el.hit.Active = not disabled end
        local header = tostring(p.Header or "")
        el.headerLabel.Visible = header ~= ""
        if header ~= "" then
            Core.setLabel(el, el.headerLabel, header, 14, "Regular", disabled and "@TextFillColorDisabledBrush" or "@TextFillColorPrimaryBrush")
        end
        el:_refreshGeometry()
        Types._h.syncVsm(el, Types._h.commonVsmCandidates(el))
    end,
}


--==========================================================================
-- ToolTip : hover tooltip rendered in the app overlay layer
--==========================================================================

function Core.tooltipSpec(el)
    local t = el.props.ToolTip
    if t == nil then return nil end
    if type(t) == "string" then return { content = t } end
    if type(t) == "number" then return { content = tostring(t) } end
    if type(t) == "table" then
        if t[Core.ELF] then
            local content = t.props.Content
            if content == nil then content = "" end
            if type(content) ~= "string" then content = tostring(content) end
            return { content = tostring(content), placement = t.props.Placement }
        end
        return {
            content = tostring(t.Content or t.content or t.text or ""),
            placement = t.Placement or t.placement,
        }
    end
    return { content = tostring(t) }
end

function Core.hideTooltip(el)
    local app = el and el.app
    if not app then return end
    local tip = app._tooltip
    if not tip then return end
    if el and tip.owner ~= el then return end
    if tip.handler then
        -- cancel pending delayed show
        tip.handler._tipSeq = (tip.handler._tipSeq or 0) + 1
        tip.handler._tipHover = false
    end
    if tip.anim then
        local a = tip.anim
        tip.anim = nil
        if type(a) == "table" and a.Cancel then pcall(a.Cancel) end
    end
    if tip.snap then Anim.applyOpacitySnapshot(tip.snap, 1) end
    if tip.hookKey and app.RemoveLayoutHook then app:RemoveLayoutHook(tip.hookKey) end
    local frame = tip.frame
    -- Logical state flips synchronously; the visible frame is replaced by an
    -- inert ghost on the overlay layer that fades out and slides 2 px.
    app._tooltip = nil
    if not frame then return end
    local pos = frame.Position
    local ownerDead = (el ~= nil and el.destroyed == true) or app.destroyed
    local ghost = nil
    if not ownerDead and Anim.exitEnabled(app) and frame.Parent then
        ghost = Anim.makeGhost(app, frame, app.overlayLayer, 901)
    end
    pcall(function() frame:Destroy() end)
    if ghost then
        ghost.Visible = true
        ghost.Position = pos
        local snap = Anim.snapshotTree(ghost)
        local x, y = pos.X.Offset, pos.Y.Offset
        local function kill()
            if ghost and ghost.Parent then pcall(function() ghost:Destroy() end) end
        end
        Anim.fadeTree(app, snap, 1, 0, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, kill, kill)
        Anim.tweenInstance(app, ghost, { Position = UDim2.fromOffset(x, y + 2) },
            0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    end
end

function Core.positionTooltip(el)
    local app = el and el.app
    local tip = app and app._tooltip
    if not tip or tip.owner ~= el or not tip.frame then return end
    local W, H = app.width or 900, app.height or 600
    local ax, ay = el.absX or 0, el.absY or 0
    local aw, ah = el.absW or el.w or 0, el.absH or el.h or 0
    local tw, th = tip.w, tip.h
    local placement = tostring(tip.placement or "Bottom")
    local x, y
    if placement == "Top" then
        x = ax + (aw - tw) / 2
        y = ay - th - 4
        if y < 4 then y = ay + ah + 4 end
    elseif placement == "Left" then
        x = ax - tw - 4
        y = ay + (ah - th) / 2
        if x < 4 then x = ax + aw + 4 end
    elseif placement == "Right" then
        x = ax + aw + 4
        y = ay + (ah - th) / 2
        if x + tw > W - 4 then x = ax - tw - 4 end
    else
        x = ax + (aw - tw) / 2
        y = ay + ah + 4
        if y + th > H - 4 and ay - th - 4 >= 4 then y = ay - th - 4 end
    end
    x = U.clamp(x, 4, math.max(4, W - tw - 4))
    y = U.clamp(y, 4, math.max(4, H - th - 4))
    tip.frame.Position = UDim2.fromOffset(U.round(x), U.round(y))
    tip.frame.Size = UDim2.fromOffset(tw, th)
end

function Core.showTooltip(el)
    local spec = Core.tooltipSpec(el)
    if not spec or spec.content == "" then return end
    local app = el.app
    if not app or app.destroyed or not app.overlayLayer then return end
    Core.hideTooltip(nil)

    local content = spec.content
    local fs = 12
    local maxW = 320
    local padL, padT, padR, padB = 8, 5, 8, 6
    local tw, th = U.measureText(content, fs, "Regular", true, maxW)
    local w = math.ceil(math.max(tw, 8) + padL + padR)
    local h = math.ceil(math.max(th, 14) + padT + padB)

    local frame = Instance.new("Frame")
    frame.Name = "WinUI_ToolTip"
    frame.BorderSizePixel = 0
    frame.Active = false
    frame.Size = UDim2.fromOffset(w, h)
    frame.Position = UDim2.fromOffset(0, 0)
    frame.ZIndex = 900
    frame.Parent = app.overlayLayer
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 4)
    corner.Parent = frame
    local stroke = Instance.new("UIStroke")
    stroke.Name = "Stroke"
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Thickness = 1
    stroke.Parent = frame

    local bgC, bgA = Core.brush(el,
        Types._h.pick(el, { "ToolTipBackgroundBrush", "ToolTipBackground" }, "@AcrylicInAppFillColorDefaultBrush"),
        "@AcrylicInAppFillColorDefaultBrush")
    if bgC then
        frame.BackgroundColor3 = bgC
        frame.BackgroundTransparency = 1 - U.clamp(bgA or 1, 0, 1)
    else
        frame.BackgroundColor3 = Color3.fromRGB(44, 44, 44)
        frame.BackgroundTransparency = 0
    end
    local brC, brA = Core.brush(el,
        Types._h.pick(el, { "ToolTipBorderBrush" }, "@SurfaceStrokeColorFlyoutBrush"),
        "@SurfaceStrokeColorFlyoutBrush")
    if brC then
        stroke.Enabled = true
        stroke.Color = brC
        stroke.Transparency = 1 - U.clamp(brA or 1, 0, 1)
    else
        stroke.Enabled = false
    end

    local label = Core.newLabel("TipText", frame)
    label.Position = UDim2.fromOffset(padL, padT)
    label.Size = UDim2.fromOffset(w - padL - padR, h - padT - padB)
    label.ZIndex = 2
    local fgSpec = Types._h.pick(el, { "ToolTipForegroundBrush", "ToolTipForeground" }, "@TextFillColorPrimaryBrush")
    Core.setLabel(el, label, content, fs, "Regular", fgSpec, "@TextFillColorPrimaryBrush")
    label.TextWrapped = true
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextYAlignment = Enum.TextYAlignment.Top

    local key = "tooltip_" .. tostring(el)
    local tip = { frame = frame, label = label, owner = el, placement = spec.placement, w = w, h = h, hookKey = key }
    tip.snap = Anim.snapshotTree(frame)
    app._tooltip = tip
    app:AddLayoutHook(key, function() Core.positionTooltip(el) end)
    Core.positionTooltip(el)
    if Anim.enabled(app) then
        tip.anim = Anim.fadeTree(app, tip.snap, 0, 1, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, function()
            if app._tooltip == tip then tip.anim = nil end
        end, nil)
    end
end

function Core.installTooltip(el)
    if el._tipWired then return end
    el._tipWired = true
    el._tipSeq = 0
    local function enter()
        if el.destroyed or el.disabled then return end
        local spec = Core.tooltipSpec(el)
        if not spec or spec.content == "" then return end
        el._tipSeq = (el._tipSeq or 0) + 1
        el._tipHover = true
        local seq = el._tipSeq
        local delay = U.toNumber(el.props.ToolTipDelay, 0.35) or 0.35
        task.delay(delay, function()
            if el.destroyed or not el._tipHover or el._tipSeq ~= seq then return end
            Core.showTooltip(el)
        end)
    end
    local function leave()
        el._tipHover = false
        el._tipSeq = (el._tipSeq or 0) + 1
        Core.hideTooltip(el)
    end
    el._tipEnter, el._tipLeave = enter, leave
    local function wire(surface)
        if not surface then return end
        surface.MouseEnter:Connect(enter)
        surface.MouseLeave:Connect(leave)
    end
    wire(el.root)
    wire(el.hit)
    wire(el.input)
    if el.def and el.def.methods and el.def.methods._wireTooltipSurfaces then
        el.def.methods._wireTooltipSurfaces(el, wire)
    end
end

--==========================================================================
-- ComboBox
--==========================================================================

local ComboNorm

function ComboNorm(item)
    if type(item) == "string" or type(item) == "number" then
        local s = tostring(item)
        return { text = s, value = s }
    end
    if type(item) == "table" then
        if item[Core.ELF] then
            local content = item.props.Content
            local text
            if type(content) == "string" or type(content) == "number" then
                text = tostring(content)
            elseif content == nil then
                text = tostring(item.name or "")
            else
                text = tostring(item.name or "")
            end
            local tag = item.props.Tag
            local val = (tag ~= nil) and tostring(tag) or text
            Core.destroy(item)
            return { text = text, value = val }
        end
        local text = item.Text
        if text == nil then text = item.text end
        if text == nil then text = item.Content end
        if text == nil then text = item.content end
        if text == nil then text = item.Label end
        local value = item.Value
        if value == nil then value = item.value end
        if value == nil then value = item.Tag end
        if value == nil then value = item.tag end
        return { text = tostring(text or ""), value = value ~= nil and value or tostring(text or "") }
    end
    return nil
end

Types.ComboBox = {
    build = function(el)
        Core.buildFrame(el, false)
        el.headerLabel = Core.newLabel("Header", el.root)
        el.headerLabel.ZIndex = 5

        local field = Instance.new("Frame")
        field.Name = "Field"
        field.BackgroundTransparency = 1
        field.BorderSizePixel = 0
        field.Active = false
        field.ZIndex = 2
        field.Parent = el.root
        el.field = field

        local fb = Instance.new("Frame")
        fb.Name = "FieldBox"
        fb.BackgroundTransparency = 1
        fb.BorderSizePixel = 0
        fb.Size = UDim2.fromScale(1, 1)
        fb.Position = UDim2.fromOffset(0, 0)
        fb.Active = false
        fb.ZIndex = 1
        fb.Parent = field
        el.fieldBox = fb
        local fc = Instance.new("UICorner")
        fc.CornerRadius = UDim.new(0, 4)
        fc.Parent = fb
        el.fieldCorner = fc
        local fs = Instance.new("UIStroke")
        fs.Name = "Stroke"
        fs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        fs.Thickness = 1
        fs.Parent = fb
        el.fieldStroke = fs

        el.label = Core.newLabel("Content", field)
        el.label.ZIndex = 5

        local chev = Instance.new("Frame")
        chev.Name = "Chevron"
        chev.BackgroundTransparency = 1
        chev.BorderSizePixel = 0
        chev.Active = false
        chev.Size = UDim2.fromOffset(12, 12)
        chev.Position = UDim2.fromOffset(0, 0)
        chev.ZIndex = 4
        chev.Parent = field
        el.chevron = chev
        el.chevronPainted = nil

        el.hit = Types._h.newHit(el, field, 9)
        el.items = {}
        el.selectedIndex = -1
        el.open = false
        el.scrollTop = 0
        el.popupRows = {}
        el._popupAnimDX = 0
        el._popupAnimDY = 0
        el._exitGhost = nil
        el._exitGhostTokens = nil
        Types._h.wireClick(el, el.hit, function(e)
            e:_toggle()
        end)
    end,
    radius = 4,
    methods = {
        _wireTooltipSurfaces = function(el, wire)
            wire(el.field)
        end,
        _toggle = function(el)
            if el.open then el:Close() else el:Open() end
        end,
        AddItem = function(el, item)
            local norm = ComboNorm(item)
            if not norm then return nil end
            el.items[#el.items + 1] = norm
            if el.props.SelectedIndex == nil and #el.items == 1 and el.props.PlaceholderText == nil and el.autoSelectFirst then
                -- optional convenience: only when explicitly requested
            end
            Core.invalidate(el)
            return #el.items - 1
        end,
        SetItems = function(el, list)
            if el.open then el:Close() end
            el.items = {}
            el.selectedIndex = -1
            for _, v in ipairs(list or {}) do el:AddItem(v) end
            el.props.SelectedIndex = nil
            el.props.SelectedItem = nil
            el.props.SelectedValue = nil
            if el.def.apply then el.def.apply(el) end
            Core.invalidate(el)
        end,
        SelectIndex = function(el, idx, silent)
            idx = math.floor(U.toNumber(idx, -1) or -1)
            if idx < -1 then idx = -1 end
            if idx >= #el.items then idx = #el.items - 1 end
            if #el.items == 0 then idx = -1 end
            if el.selectedIndex == idx and el.props.SelectedIndex == idx then return end
            el.selectedIndex = idx
            el.props.SelectedIndex = idx
            local it = el.items[idx + 1]
            el.props.SelectedItem = it and it.text or nil
            el.props.SelectedValue = it and it.value or nil
            if el.def.apply then el.def.apply(el) end
            Core.pushBinding(el, "SelectedIndex")
            Core.pushBinding(el, "SelectedItem")
            Core.pushBinding(el, "SelectedValue")
            Core.invalidate(el)
            if not silent then
                Core.fire(el, "SelectionChanged", idx, it)
            end
        end,
        SelectItem = function(el, item, silent)
            if type(item) == "number" then return el:SelectIndex(item, silent) end
            local target = tostring(item)
            for i, it in ipairs(el.items) do
                if it.text == target or tostring(it.value) == target then
                    return el:SelectIndex(i - 1, silent)
                end
            end
            return el:SelectIndex(-1, silent)
        end,
        _scrollPopup = function(el, delta)
            if not el.open then return end
            local maxTop = math.max(0, #el.items - (el.popupVisible or 1))
            local top = U.clamp((el.scrollTop or 0) + delta, 0, maxTop)
            if top ~= el.scrollTop then
                el.scrollTop = top
                el:_refreshPopup()
            end
        end,
        _buildPopup = function(el)
            local app = el.app
            if not app or not app.overlayLayer then return end
            local p = el.props
            local itemH = 32
            local padY = 4
            local maxH = math.max(64, U.toNumber(p.MaxDropDownHeight, 320) or 320)
            local maxVisible = math.max(1, math.floor((maxH - padY * 2) / itemH))
            local visibleCount = math.min(#el.items, maxVisible)
            if visibleCount < 1 then visibleCount = 1 end
            el.popupItemH, el.popupPadY, el.popupVisible = itemH, padY, visibleCount
            el.popupH = visibleCount * itemH + padY * 2

            local catcher = Instance.new("TextButton")
            catcher.Name = "WinUI_ComboCatcher"
            catcher.Text = ""
            catcher.AutoButtonColor = false
            catcher.BackgroundTransparency = 1
            catcher.BorderSizePixel = 0
            catcher.Size = UDim2.fromScale(1, 1)
            catcher.Position = UDim2.fromOffset(0, 0)
            catcher.Active = true
            catcher.ZIndex = 1
            catcher.Parent = app.overlayLayer
            catcher.MouseButton1Click:Connect(function()
                if el.destroyed or not el.open then return end
                el:Close()
            end)
            catcher.MouseButton2Click:Connect(function()
                if el.destroyed or not el.open then return end
                el:Close()
            end)
            el.catcher = catcher

            local popup = Instance.new("Frame")
            popup.Name = "WinUI_ComboBoxPopup"
            popup.BorderSizePixel = 0
            popup.Active = true
            popup.Position = UDim2.fromOffset(0, 0)
            popup.Size = UDim2.fromOffset(120, el.popupH)
            popup.ZIndex = 2
            popup.Parent = app.overlayLayer
            el.popup = popup
            local pc = Instance.new("UICorner")
            pc.CornerRadius = UDim.new(0, 8)
            pc.Parent = popup
            local ps = Instance.new("UIStroke")
            ps.Name = "Stroke"
            ps.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
            ps.Thickness = 1
            ps.Parent = popup

            local bgC, bgA = Core.brush(el,
                Types._h.pick(el, { "ComboBoxDropDownBackground" }, "@AcrylicInAppFillColorDefaultBrush"),
                "@AcrylicInAppFillColorDefaultBrush")
            if bgC then
                popup.BackgroundColor3 = bgC
                popup.BackgroundTransparency = 1 - U.clamp(bgA or 1, 0, 1)
            else
                popup.BackgroundColor3 = Color3.fromRGB(44, 44, 44)
                popup.BackgroundTransparency = 0
            end
            local brC, brA = Core.brush(el,
                Types._h.pick(el, { "ComboBoxDropDownBorderBrush" }, "@SurfaceStrokeColorFlyoutBrush"),
                "@SurfaceStrokeColorFlyoutBrush")
            if brC then
                ps.Enabled = true
                ps.Color = brC
                ps.Transparency = 1 - U.clamp(brA or 1, 0, 1)
            else
                ps.Enabled = false
            end
            popup.MouseWheelForward:Connect(function()
                if el.destroyed then return end
                el:_scrollPopup(-1)
            end)
            popup.MouseWheelBackward:Connect(function()
                if el.destroyed then return end
                el:_scrollPopup(1)
            end)

            el.popupRows = {}
            for i, item in ipairs(el.items) do
                local idx = i - 1
                local row = Instance.new("Frame")
                row.Name = "Item" .. tostring(idx)
                row.BorderSizePixel = 0
                row.BackgroundTransparency = 1
                row.Active = false
                row.Size = UDim2.new(1, -2, 0, itemH)
                row.Position = UDim2.fromOffset(1, padY + idx * itemH)
                row.ZIndex = 3
                row.Parent = popup
                local rc = Instance.new("UICorner")
                rc.CornerRadius = UDim.new(0, 4)
                rc.Parent = row

                local pill = Instance.new("Frame")
                pill.Name = "Pill"
                pill.BorderSizePixel = 0
                pill.Active = false
                pill.Size = UDim2.fromOffset(3, 16)
                pill.Position = UDim2.fromOffset(3, 8)
                pill.ZIndex = 5
                pill.Visible = false
                pill.Parent = row
                local plc = Instance.new("UICorner")
                plc.CornerRadius = UDim.new(0, 1.5)
                plc.Parent = pill

                local label = Core.newLabel("Text", row)
                label.ZIndex = 5
                label.Position = UDim2.fromOffset(11, 0)
                label.Size = UDim2.new(1, -19, 1, 0)
                label.TextYAlignment = Enum.TextYAlignment.Center
                label.TextXAlignment = Enum.TextXAlignment.Left

                local hit = Types._h.newHit(el, row, 8)
                local rec = { idx = idx, row = row, label = label, pill = pill, hit = hit, hover = false, pressed = false }
                hit.MouseEnter:Connect(function()
                    if el.destroyed then return end
                    rec.hover = true
                    el:_refreshPopup()
                end)
                hit.MouseLeave:Connect(function()
                    if el.destroyed then return end
                    rec.hover = false
                    rec.pressed = false
                    el:_refreshPopup()
                end)
                hit.InputBegan:Connect(function(input)
                    if el.destroyed then return end
                    local ut = input.UserInputType
                    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                        rec.pressed = true
                        el:_refreshPopup()
                    end
                end)
                hit.InputEnded:Connect(function(input)
                    if el.destroyed then return end
                    local ut = input.UserInputType
                    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                        rec.pressed = false
                        el:_refreshPopup()
                    end
                end)
                hit.MouseButton1Click:Connect(function()
                    if el.destroyed then return end
                    rec.pressed = false
                    el:SelectIndex(idx)
                    if el.open then el:Close() end
                end)
                hit.MouseWheelForward:Connect(function()
                    if el.destroyed then return end
                    el:_scrollPopup(-1)
                end)
                hit.MouseWheelBackward:Connect(function()
                    if el.destroyed then return end
                    el:_scrollPopup(1)
                end)
                el.popupRows[#el.popupRows + 1] = rec
            end
        end,
        _refreshPopup = function(el)
            if not el.open or not el.popup then return end
            local sel = el.selectedIndex
            local top = el.scrollTop or 0
            local visible = el.popupVisible or #el.items
            local itemH = el.popupItemH or 32
            local padY = el.popupPadY or 4
            for _, rec in ipairs(el.popupRows or {}) do
                local vpos = rec.idx - top
                local show = vpos >= 0 and vpos < visible
                rec.row.Visible = show
                if show then
                    rec.row.Position = UDim2.fromOffset(1, padY + vpos * itemH)
                    local selected = (rec.idx == sel)
                    local suffix
                    if selected then
                        if rec.pressed then suffix = "SelectedPressed"
                        elseif rec.hover then suffix = "SelectedPointerOver"
                        else suffix = "Selected" end
                    else
                        if rec.pressed then suffix = "Pressed"
                        elseif rec.hover then suffix = "PointerOver"
                        else suffix = "" end
                    end
                    local bgSpec = Types._h.pick(el, { "ComboBoxItemBackground" .. suffix },
                        selected and "@SubtleFillColorSecondaryBrush" or nil)
                    local bgC, bgA = Core.brush(el, bgSpec, nil)
                    if bgC and (bgA or 1) > 0 then
                        rec.row.BackgroundColor3 = bgC
                        rec.row.BackgroundTransparency = 1 - U.clamp(bgA, 0, 1)
                    else
                        rec.row.BackgroundTransparency = 1
                    end
                    rec.pill.Visible = selected
                    if selected then
                        local pc, pa = Core.brush(el,
                            Types._h.pick(el, { "ComboBoxItemPillFillBrush" }, "@AccentFillColorDefaultBrush"),
                            "@AccentFillColorDefaultBrush")
                        if pc then
                            rec.pill.BackgroundColor3 = pc
                            rec.pill.BackgroundTransparency = 1 - U.clamp(pa or 1, 0, 1)
                        end
                    end
                    local fgSpec = Types._h.pick(el,
                        { "ComboBoxItemForeground" .. suffix, "ComboBoxItemForeground" },
                        "@TextFillColorPrimaryBrush")
                    local item = el.items[rec.idx + 1]
                    Core.setLabel(el, rec.label, item and item.text or "", 14, "Regular", fgSpec, "@TextFillColorPrimaryBrush")
                    rec.label.TextYAlignment = Enum.TextYAlignment.Center
                    rec.label.TextXAlignment = Enum.TextXAlignment.Left
                    rec.label.TextTruncate = Enum.TextTruncate.AtEnd
                end
            end
        end,
        _positionPopup = function(el)
            local app = el.app
            if not app or not el.popup then return end
            local W, H = app.width or 900, app.height or 600
            local pw = math.max(64, math.floor(el.w or el.absW or 64))
            local ph = el.popupH or 0
            local ax = math.floor(el.absX or 0)
            local ay = math.floor(el.absY or 0)
            local ah = math.floor(el.absH or el.h or 32)
            local x = ax
            local y = ay + ah + 2
            if y + ph > H - 4 and ay - ph - 2 >= 4 then
                y = ay - ph - 2
            end
            x = U.clamp(x, 4, math.max(4, W - pw - 4))
            y = U.clamp(y, 4, math.max(4, H - ph - 4))
            local slideX = el._popupAnimDX or 0
            local slideY = el._popupAnimDY or 0
            el.popup.Position = UDim2.fromOffset(x + slideX, y + slideY)
            el.popup.Size = UDim2.fromOffset(pw, ph)
            el.popupX, el.popupY, el.popupW, el.popupHv = x, y, pw, ph
        end,
        -- Entrance slide: the dropdown starts at the PopupThemeTransition
        -- offsets when declared and nonzero, otherwise 6 px lower, and eases
        -- into its anchored position.  Rows exist immediately, only Position
        -- animates.
        _playPopupAnimation = function(el)
            el:_cancelPopupAnimation()
            local app = el.app
            if not app or app.destroyed or not el.popup or not Anim.enabled(app) then return end
            local x, y = el.popupX or 0, el.popupY or 0
            local pdx, pdy = Core.transitionOffsets(el, "popup")
            if pdx == nil or (pdx == 0 and pdy == 0) then pdx, pdy = 0, 6 end
            el._popupAnimDX = pdx
            el._popupAnimDY = pdy
            el.popup.Position = UDim2.fromOffset(x + pdx, y + pdy)
            local tok = Anim.tweenInstance(app, el.popup, { Position = UDim2.fromOffset(x, y) },
                0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, function()
                    el._popupAnimDX = 0
                    el._popupAnimDY = 0
                    el._popupAnim = nil
                    if el.open and not el.destroyed and el.popup then el:_positionPopup() end
                end)
            if tok then
                el._popupAnim = tok
            else
                el._popupAnimDX = 0
                el._popupAnimDY = 0
                if el.popup then el.popup.Position = UDim2.fromOffset(x, y) end
            end
        end,
        _cancelPopupAnimation = function(el)
            local tok = el._popupAnim
            el._popupAnim = nil
            if type(tok) == "table" and tok.Cancel then pcall(tok.Cancel) end
            el._popupAnimDX = 0
            el._popupAnimDY = 0
        end,
        _cancelExitGhost = function(el)
            if el._exitGhostTokens then
                Core.cancelTokenList(el._exitGhostTokens)
                el._exitGhostTokens = nil
            end
            if el._exitGhost then
                local g = el._exitGhost
                el._exitGhost = nil
                if g and g.Parent then pcall(function() g:Destroy() end) end
            end
        end,
        -- Exit transition: ghost of the dropdown fades 1 -> 0 while sliding
        -- 6 px down (0.12 s).  The popup must already be snapped to its
        -- anchored position.
        _startExitGhost = function(el, popup)
            local app = el.app
            if not Anim.exitEnabled(app) or el.destroyed or not popup then return end
            local x, y = el.popupX or 0, el.popupY or 0
            local w = el.popupW or math.max(64, math.floor(el.w or 64))
            local h = el.popupHv or el.popupH or 0
            local ghost = Anim.makeGhost(app, popup, app.overlayLayer, 2)
            if not ghost then return end
            ghost.Visible = true
            ghost.Position = UDim2.fromOffset(x, y)
            ghost.Size = UDim2.fromOffset(w, h)
            el._exitGhost = ghost
            local tokens = {}
            el._exitGhostTokens = tokens
            local snap = Anim.snapshotTree(ghost)
            local function killGhost()
                if el._exitGhost == ghost then el._exitGhost = nil end
                if el._exitGhostTokens == tokens then el._exitGhostTokens = nil end
                if ghost and ghost.Parent then pcall(function() ghost:Destroy() end) end
            end
            local fade = Anim.fadeTree(app, snap, 1, 0, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, killGhost, killGhost)
            if fade then tokens[#tokens + 1] = fade end
            local mv = Anim.tweenInstance(app, ghost, { Position = UDim2.fromOffset(x, y + 6) },
                0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            if mv then tokens[#tokens + 1] = mv end
        end,
        Open = function(el)
            if el.open or el.destroyed or el.disabled then return end
            local app = el.app
            if not app or not app.overlayLayer or app.destroyed then return end
            if #el.items == 0 then return end
            Core.hideTooltip(nil)
            el:_cancelExitGhost()
            el.open = true
            el.focused = true
            local visible = el.popupVisible or 1
            local maxTop = math.max(0, #el.items - visible)
            -- reset scrollTop after build decides visible count
            el.scrollTop = 0
            el.popupVisible = nil
            el:_buildPopup()
            visible = el.popupVisible or 1
            maxTop = math.max(0, #el.items - visible)
            if el.selectedIndex >= 0 then
                el.scrollTop = U.clamp(el.selectedIndex - math.floor((visible - 1) / 2), 0, maxTop)
            end
            app:AddLayoutHook("combo_" .. tostring(el), function()
                if el.open and not el.destroyed then el:_positionPopup() end
            end)
            el:_positionPopup()
            el:_refreshPopup()
            if el.def.apply then el.def.apply(el) end
            el:_playPopupAnimation()
            Core.fire(el, "DropDownOpened")
        end,
        Close = function(el)
            if not el.open then return end
            local app = el.app
            local useGhost = Anim.exitEnabled(app) and el.popup ~= nil and not el.destroyed
            el.open = false
            el.focused = false
            el:_cancelPopupAnimation()
            el:_cancelExitGhost()
            if el.popup then
                -- snap the popup to its anchored rect before cloning the ghost
                local x, y = el.popupX or 0, el.popupY or 0
                el.popup.Position = UDim2.fromOffset(x, y)
                if useGhost then el:_startExitGhost(el.popup) end
            end
            if el.popup then pcall(function() el.popup:Destroy() end); el.popup = nil end
            if el.catcher then pcall(function() el.catcher:Destroy() end); el.catcher = nil end
            el.popupRows = {}
            if app and app.RemoveLayoutHook then app:RemoveLayoutHook("combo_" .. tostring(el)) end
            if not el.destroyed then
                if el.def.apply then el.def.apply(el) end
                Core.fire(el, "DropDownClosed")
            end
        end,
    },
    destroy = function(el)
        pcall(function() el:_cancelExitGhost() end)
        pcall(function() el:Close() end)
        Core.hideTooltip(el)
    end,
    get = function(el, name)
        if name == "SelectedIndex" then return el.selectedIndex end
        if name == "SelectedItem" then
            local it = el.items[el.selectedIndex + 1]
            if not it then return nil end
            return it.el or it.text
        end
        if name == "SelectedValue" then
            local it = el.items[el.selectedIndex + 1]
            return it and it.value or nil
        end
        if name == "IsDropDownOpen" then return el.open == true end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local header = tostring(p.Header or "")
        local hH = (header ~= "") and 27 or 0
        local idx = el.selectedIndex or -1
        local it = el.items[idx + 1]
        local display = it and it.text or ""
        local tw = 0
        if display ~= "" then tw = U.measureText(display, 14, "Regular", false, nil) end
        if it == nil then
            local ph = tostring(p.PlaceholderText or "")
            if ph ~= "" then tw = math.max(tw, U.measureText(ph, 14, "Regular", false, nil)) end
        end
        if header ~= "" then tw = math.max(tw, U.measureText(header, 14, "Regular", false, nil)) end
        local w = math.max(64, math.ceil(tw) + 11 + 32 + 11)
        if U.isFinite(availW) then w = math.min(w, math.max(0, availW)) end
        return w, hH + 32
    end,
    arrange = function(el, w, h)
        local p = el.props
        local header = tostring(p.Header or "")
        local hH = (header ~= "") and 27 or 0
        local fieldH = 32
        el.headerLabel.Position = UDim2.fromOffset(0, 0)
        el.headerLabel.Size = UDim2.fromOffset(math.floor(w), 19)
        el.field.Position = UDim2.fromOffset(0, math.floor(hH))
        el.field.Size = UDim2.fromOffset(math.floor(w), fieldH)
        el.fieldBox.Position = UDim2.fromOffset(0, 0)
        el.fieldBox.Size = UDim2.fromOffset(math.floor(w), fieldH)
        el.label.Position = UDim2.fromOffset(11, 0)
        el.label.Size = UDim2.fromOffset(math.max(0, math.floor(w) - 11 - 32 - 4), fieldH)
        el.label.TextYAlignment = Enum.TextYAlignment.Center
        el.label.TextXAlignment = Enum.TextXAlignment.Left
        el.chevron.Position = UDim2.fromOffset(math.max(0, math.floor(w) - 22), math.floor((fieldH - 12) / 2))
        el.chevron.Size = UDim2.fromOffset(12, 12)
        el.chevronPainted = nil
        if el.def.apply then el.def.apply(el) end
    end,
    apply = function(el)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if el.hit then el.hit.Active = not disabled end
        if p.SelectedIndex ~= nil and type(p.SelectedIndex) ~= "table" then
            local idx = math.floor(U.toNumber(p.SelectedIndex, -1) or -1)
            if idx < -1 then idx = -1 end
            if idx >= #el.items then idx = #el.items - 1 end
            if #el.items == 0 then idx = -1 end
            el.selectedIndex = idx
        end
        if el.selectedIndex >= #el.items then el.selectedIndex = #el.items - 1 end
        if el.selectedIndex < -1 then el.selectedIndex = -1 end
        Core.applyBox(el, nil, nil, 0, 0)

        local header = tostring(p.Header or "")
        el.headerLabel.Visible = header ~= ""
        if header ~= "" then
            Core.setLabel(el, el.headerLabel, header, 14, "Regular",
                disabled and "@TextFillColorDisabledBrush" or "@TextFillColorPrimaryBrush")
        end

        local focused = (el.open or el.focused) and not disabled
        local suffix
        if disabled then suffix = "Disabled"
        elseif el.open then suffix = "Focused"
        elseif el.pressed then suffix = "Pressed"
        elseif el.hovered then suffix = "PointerOver"
        else suffix = "" end

        local bgSpec = Types._h.pick(el, { "ComboBoxBackground" .. suffix, "ComboBoxBackground" }, "@ControlFillColorDefaultBrush")
        local bgC, bgA = Core.brush(el, bgSpec, "@ControlFillColorDefaultBrush")
        if bgC and (bgA or 1) > 0 then
            el.fieldBox.BackgroundColor3 = bgC
            el.fieldBox.BackgroundTransparency = 1 - U.clamp(bgA, 0, 1)
        else
            el.fieldBox.BackgroundTransparency = 1
        end
        el.fieldCorner.CornerRadius = UDim.new(0, 4)

        local brSpec, thick
        if focused then
            brSpec = Types._h.pick(el, { "ComboBoxBackgroundBorderBrushFocused" }, "@ControlStrokeColorDefaultBrush")
            thick = U.toNumber(Types._h.token(el, "ComboBoxBackgroundBorderThicknessFocused", nil), 2) or 2
        else
            local bsuffix = disabled and "Disabled" or (el.pressed and "Pressed" or (el.hovered and "PointerOver" or ""))
            brSpec = Types._h.pick(el, { "ComboBoxBorderBrush" .. bsuffix, "ComboBoxBorderBrush" }, "@ControlElevationBorderBrush")
            thick = 1
        end
        local brC, brA = Core.brush(el, brSpec, "@ControlElevationBorderBrush")
        if brC then
            el.fieldStroke.Enabled = true
            el.fieldStroke.Color = brC
            el.fieldStroke.Transparency = 1 - U.clamp(brA or 1, 0, 1)
            el.fieldStroke.Thickness = math.max(1, thick)
        else
            el.fieldStroke.Enabled = false
        end

        local it = el.items[el.selectedIndex + 1]
        local text, isPlaceholder
        if it then
            text = it.text or ""
            isPlaceholder = false
        else
            text = tostring(p.PlaceholderText or "")
            isPlaceholder = true
        end
        local fgSpec
        if isPlaceholder then
            fgSpec = Types._h.pick(el, { "ComboBoxPlaceHolderForeground" .. suffix, "ComboBoxPlaceHolderForeground" }, "@TextFillColorSecondaryBrush")
        else
            fgSpec = Types._h.pick(el, { "ComboBoxForeground" .. suffix, "ComboBoxForeground" }, "@TextFillColorPrimaryBrush")
        end
        Core.setLabel(el, el.label, text, 14, "Regular", fgSpec, "@TextFillColorPrimaryBrush")
        el.label.TextWrapped = false
        el.label.TextYAlignment = Enum.TextYAlignment.Center
        el.label.TextXAlignment = Enum.TextXAlignment.Left
        el.label.TextTruncate = Enum.TextTruncate.AtEnd

        local chevSuffix = disabled and "Disabled" or (focused and "Focused" or "")
        local chevSpec = Types._h.pick(el,
            { "ComboBoxDropDownGlyphForeground" .. chevSuffix, "ComboBoxDropDownGlyphForeground" },
            "@TextFillColorSecondaryBrush")
        local gc, ga = Core.brush(el, chevSpec, "@TextFillColorSecondaryBrush")
        gc = gc or Color3.new(1, 1, 1)
        ga = ga or 1
        local key = tostring(gc) .. "|" .. tostring(ga)
        if el.chevronPainted ~= key then
            el.chevronPainted = key
            Icons.paint(el.chevron, "ChevronDown", 12, { color = gc, alpha = ga })
        end
        if el.open then el:_refreshPopup() end
        local cands
        if el.open then
            cands = { "DropDownOpened", "Open" }
        else
            cands = { "DropDownClosed", "Closed" }
        end
        for _, c in ipairs(Types._h.commonVsmCandidates(el)) do cands[#cands + 1] = c end
        Types._h.syncVsm(el, cands)
    end,
}


--==========================================================================
-- ProgressBar
--==========================================================================

Types.ProgressBar = {
    build = function(el)
        Core.buildFrame(el, false)
        el.root.ClipsDescendants = true
        local function mkFill(name, z)
            local f = Instance.new("Frame")
            f.Name = name
            f.BorderSizePixel = 0
            f.BackgroundColor3 = Color3.fromRGB(96, 205, 255)
            f.Active = false
            f.Size = UDim2.fromOffset(0, 4)
            f.Position = UDim2.fromOffset(0, 0)
            f.ZIndex = z
            f.Parent = el.root
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(0, 2)
            c.Parent = f
            return f, c
        end
        el.fillA, el.cornerA = mkFill("BarA", 5)
        el.fillB, el.cornerB = mkFill("BarB", 6)
        el.fillB.Visible = false
        el._indet = false
        el._indetT = 0
        el.fraction = 0
        el.hb = RunService.Heartbeat:Connect(function(dt)
            if el.destroyed then return end
            if el._indet then
                el._indetT = (el._indetT or 0) + dt
                el:_updateBar()
            end
        end)
    end,
    radius = 2,
    methods = {
        _updateBar = function(el)
            local w, h = math.floor(el.w or 0), math.floor(el.h or 0)
            if w <= 0 or h <= 0 then return end
            local col = el.fillColor or Color3.fromRGB(96, 205, 255)
            local alpha = el.fillAlpha or 1
            for _, f in ipairs({ el.fillA, el.fillB }) do
                f.BackgroundColor3 = col
                f.BackgroundTransparency = 1 - U.clamp(alpha, 0, 1)
            end
            local rad = math.max(0, math.floor(math.min(h, 8) / 2 + 0.5))
            el.cornerA.CornerRadius = UDim.new(0, rad)
            el.cornerB.CornerRadius = UDim.new(0, rad)
            if el._indet then
                local period = 1.9
                local function ease(x)
                    if x < 0.5 then return 2 * x * x end
                    return 1 - ((-2 * x + 2) ^ 2) / 2
                end
                local function seg(offset, widthFrac)
                    local t = (((el._indetT or 0) + offset) % period) / period
                    local p = ease(t)
                    local bw = math.max(6, math.floor(w * widthFrac))
                    local x = U.round(-bw + (w + bw) * p)
                    return x, bw
                end
                local x1, w1 = seg(0, 0.42)
                local x2, w2 = seg(period * 0.42, 0.22)
                el.fillA.Visible = true
                el.fillA.Position = UDim2.fromOffset(x1, 0)
                el.fillA.Size = UDim2.fromOffset(w1, h)
                el.fillB.Visible = true
                el.fillB.Position = UDim2.fromOffset(x2, 0)
                el.fillB.Size = UDim2.fromOffset(w2, h)
            else
                local p = el.props
                local minV = U.toNumber(p.Minimum, 0) or 0
                local maxV = U.toNumber(p.Maximum, 100) or 100
                local val = U.toNumber(p.Value, 0) or 0
                local frac = (maxV > minV) and U.clamp((val - minV) / (maxV - minV), 0, 1) or 0
                el.fraction = frac
                el.fillB.Visible = false
                el.fillA.Visible = true
                el.fillA.Position = UDim2.fromOffset(0, 0)
                el.fillA.Size = UDim2.fromOffset(math.floor(w * frac + 0.5), h)
            end
        end,
    },
    destroy = function(el)
        if el.hb then pcall(function() el.hb:Disconnect() end); el.hb = nil end
    end,
    get = function(el, name)
        if name == "Value" then
            local p = el.props
            return U.toNumber(p.Value, 0) or 0
        end
    end,
    measure = function(el, availW, availH)
        local w = 200
        if U.isFinite(availW) and availW > 0 then w = availW end
        return w, 4
    end,
    arrange = function(el, w, h)
        el.w, el.h = w, h
        el:_updateBar()
    end,
    apply = function(el)
        local p = el.props
        local bgSpec = Types._h.pick(el, { "ProgressBarBackground" }, "@ControlStrongStrokeColorDefault")
        Core.applyBox(el, bgSpec, nil, 2, 0)
        el._indet = U.toBool(p.IsIndeterminate, false)
        local fillSpec
        if U.toBool(p.ShowError, false) then
            fillSpec = Types._h.pick(el, { "ProgressBarErrorForegroundColor" }, "@SystemFillColorCritical")
        elseif U.toBool(p.ShowPaused, false) then
            fillSpec = Types._h.pick(el, { "ProgressBarPausedForegroundColor" }, "@SystemFillColorCaution")
        else
            fillSpec = Types._h.pick(el, { "ProgressBarForeground" }, "@AccentFillColorDefaultBrush")
        end
        local c, a = Core.brush(el, fillSpec, "@AccentFillColorDefaultBrush")
        el.fillColor, el.fillAlpha = c, a
        el:_updateBar()
        Core.invalidate(el)
    end,
}

--==========================================================================
-- ProgressRing (WinUI 2 six dot ring)
--==========================================================================

Types.ProgressRing = {
    build = function(el)
        Core.buildFrame(el, false)
        local host = Instance.new("Frame")
        host.Name = "Ring"
        host.BackgroundTransparency = 1
        host.BorderSizePixel = 0
        host.Active = false
        host.Size = UDim2.fromOffset(32, 32)
        host.Position = UDim2.fromOffset(0, 0)
        host.ZIndex = 4
        host.Parent = el.root
        el.ringHost = host
        el.dots = {}
        for k = 0, 5 do
            local d = Instance.new("Frame")
            d.Name = "Dot" .. tostring(k)
            d.BorderSizePixel = 0
            d.Active = false
            d.AnchorPoint = Vector2.new(0.5, 0.5)
            d.Size = UDim2.fromOffset(4, 4)
            d.Position = UDim2.fromOffset(0, 0)
            d.ZIndex = 5
            d.Parent = host
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(1, 0)
            c.Parent = d
            el.dots[k + 1] = d
        end
        el._ringT = 0
        el._active = true
        el.ringSize = 32
        el.ringColor = Color3.fromRGB(96, 205, 255)
        el.ringAlpha = 1
        el.hb = RunService.Heartbeat:Connect(function(dt)
            if el.destroyed then return end
            if el._active and el.ringHost and el.ringHost.Visible then
                el._ringT = (el._ringT or 0) + dt
                el:_updateRing()
            end
        end)
        el:_updateRing()
    end,
    radius = 0,
    methods = {
        _updateRing = function(el)
            if not el.ringHost or not el.dots then return end
            local s = math.max(8, math.floor(el.ringSize or 32))
            local dot = math.max(2, math.floor(s * 0.13 + 0.5))
            local orbit = (s - dot) / 2
            local cx, cy = s / 2, s / 2
            local col = el.ringColor or Color3.fromRGB(96, 205, 255)
            local baseA = el.ringAlpha or 1
            local rot = (el._ringT or 0) * 240
            for k = 0, 5 do
                local d = el.dots[k + 1]
                local ang = math.rad(rot + k * 60 - 90)
                d.Size = UDim2.fromOffset(dot, dot)
                d.Position = UDim2.fromOffset(U.round(cx + math.cos(ang) * orbit), U.round(cy + math.sin(ang) * orbit))
                d.BackgroundColor3 = col
                local fade = 1 - (k / 6) * 0.82
                d.BackgroundTransparency = 1 - U.clamp(baseA * fade, 0, 1)
            end
        end,
    },
    destroy = function(el)
        if el.hb then pcall(function() el.hb:Disconnect() end); el.hb = nil end
    end,
    measure = function(el, availW, availH)
        local w, h = 32, 32
        if U.isFinite(availW) and availW > 0 then w = math.min(32, availW) end
        if U.isFinite(availH) and availH > 0 then h = math.min(32, availH) end
        return w, h
    end,
    arrange = function(el, w, h)
        local cap = math.max(32, el.wantW or 32, el.wantH or 32)
        local s = math.max(8, math.floor(math.min(w, h, cap)))
        el.ringSize = s
        local host = el.ringHost
        host.Size = UDim2.fromOffset(s, s)
        host.Position = UDim2.fromOffset(math.floor((w - s) / 2), math.floor((h - s) / 2))
        el:_updateRing()
    end,
    apply = function(el)
        Core.applyBox(el, nil, nil, 0, 0)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        local active = U.toBool(p.IsActive, true) and not disabled
        el._active = active
        if el.ringHost then el.ringHost.Visible = active end
        local spec = Types._h.pick(el, { "ProgressRingForeground", "ProgressBarForeground" }, "@AccentFillColorDefaultBrush")
        local c, a = Core.brush(el, spec, "@AccentFillColorDefaultBrush")
        el.ringColor = c or Color3.fromRGB(96, 205, 255)
        el.ringAlpha = a or 1
        el:_updateRing()
    end,
}

--==========================================================================
-- InfoBar
--==========================================================================

local function infoBarSeverity(el)
    local s = tostring(el.props.Severity or "Informational"):lower()
    if s == "success" then return "Success" end
    if s == "warning" then return "Warning" end
    if s == "error" then return "Error" end
    return "Informational"
end

local function infoBarPaintClose(el)
    if not el.closeBtn then return end
    local bgC, bgA
    if el.closePressed then
        bgC, bgA = Core.brush(el, "@SubtleFillColorTertiaryBrush", nil)
    elseif el.closeHover then
        bgC, bgA = Core.brush(el, "@SubtleFillColorSecondaryBrush", nil)
    end
    if bgC and (bgA or 1) > 0 then
        el.closeBtn.BackgroundColor3 = bgC
        el.closeBtn.BackgroundTransparency = 1 - U.clamp(bgA, 0, 1)
    else
        el.closeBtn.BackgroundTransparency = 1
    end
    local fc, fa = Core.brush(el, "@TextFillColorPrimaryBrush", nil)
    fc = fc or Color3.new(1, 1, 1)
    fa = fa or 1
    local key = tostring(fc) .. "|" .. tostring(fa)
    if el.closePainted ~= key then
        el.closePainted = key
        Icons.paint(el.closeGlyph, "Close", 12, { color = fc, alpha = fa })
    end
end

Types.InfoBar = {
    build = function(el)
        Core.buildFrame(el, false)
        el.open = true
        el.actionEl = nil

        local iconFrame = Instance.new("Frame")
        iconFrame.Name = "Icon"
        iconFrame.BackgroundTransparency = 1
        iconFrame.BorderSizePixel = 0
        iconFrame.Active = false
        iconFrame.Size = UDim2.fromOffset(20, 20)
        iconFrame.Position = UDim2.fromOffset(16, 14)
        iconFrame.ZIndex = 5
        iconFrame.Parent = el.root
        el.iconFrame = iconFrame

        el.titleLabel = Core.newLabel("Title", el.root)
        el.titleLabel.ZIndex = 5
        el.msgLabel = Core.newLabel("Message", el.root)
        el.msgLabel.ZIndex = 5

        local closeBtn = Instance.new("TextButton")
        closeBtn.Name = "CloseButton"
        closeBtn.Text = ""
        closeBtn.AutoButtonColor = false
        closeBtn.BackgroundTransparency = 1
        closeBtn.BorderSizePixel = 0
        closeBtn.Active = true
        closeBtn.Size = UDim2.fromOffset(32, 32)
        closeBtn.Position = UDim2.fromOffset(0, 8)
        closeBtn.ZIndex = 8
        closeBtn.Parent = el.root
        local cc = Instance.new("UICorner")
        cc.CornerRadius = UDim.new(0, 4)
        cc.Parent = closeBtn
        el.closeBtn = closeBtn

        local glyph = Instance.new("Frame")
        glyph.Name = "CloseGlyph"
        glyph.BackgroundTransparency = 1
        glyph.BorderSizePixel = 0
        glyph.Active = false
        glyph.Size = UDim2.fromOffset(12, 12)
        glyph.Position = UDim2.fromOffset(10, 10)
        glyph.ZIndex = 5
        glyph.Parent = closeBtn
        el.closeGlyph = glyph
        el.closeHover, el.closePressed = false, false

        closeBtn.MouseEnter:Connect(function()
            if el.destroyed then return end
            el.closeHover = true
            infoBarPaintClose(el)
        end)
        closeBtn.MouseLeave:Connect(function()
            if el.destroyed then return end
            el.closeHover = false
            el.closePressed = false
            infoBarPaintClose(el)
        end)
        closeBtn.InputBegan:Connect(function(input)
            if el.destroyed or el.disabled then return end
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                el.closePressed = true
                infoBarPaintClose(el)
            end
        end)
        closeBtn.InputEnded:Connect(function(input)
            if el.destroyed then return end
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                el.closePressed = false
                infoBarPaintClose(el)
            end
        end)
        closeBtn.MouseButton1Click:Connect(function()
            if el.destroyed or el.disabled then return end
            if U.toBool(el.props.IsClosable, true) == false then return end
            el.closePressed = false
            el.open = false
            el.props.IsOpen = false
            if el.def.apply then el.def.apply(el) end
            Core.pushBinding(el, "IsOpen")
            Core.invalidate(el)
            Core.fire(el, "CloseButtonClick")
        end)
    end,
    radius = 4,
    borderThickness = 1,
    methods = {
        _setAction = function(el, childEl)
            if el.actionEl == childEl then return end
            if el.actionEl then Core.destroy(el.actionEl) end
            el.actionEl = childEl
            if childEl then
                childEl.parent = el
                childEl.root.Parent = el.host
                childEl.root.ZIndex = 12
            end
            Core.invalidate(el)
        end,
        _cancelOpenAnim = function(el)
            if el._infoOpenTokens then
                Core.cancelTokenList(el._infoOpenTokens)
                el._infoOpenTokens = nil
            end
        end,
        _cancelInfoAnim = function(el)
            el:_cancelOpenAnim()
            if el._infoAnimTokens then
                Core.cancelTokenList(el._infoAnimTokens)
                el._infoAnimTokens = nil
            end
            if el._infoGhost then
                local g = el._infoGhost
                el._infoGhost = nil
                if g and g.Parent then pcall(function() g:Destroy() end) end
            end
        end,
        _startCloseGhost = function(el)
            local app = el.app
            if not Anim.exitEnabled(app) or el.destroyed or not el.root then return end
            local x, y = el.absX or 0, el.absY or 0
            local w, h = el.w or 0, el.h or 0
            if w <= 0 or h <= 0 then return end
            local ghost = Anim.makeGhost(app, el.root, app.overlayLayer, 10)
            if not ghost then return end
            ghost.AnchorPoint = Vector2.new(0, 0)
            ghost.Position = UDim2.fromOffset(x, y)
            ghost.Size = UDim2.fromOffset(w, h)
            ghost.Visible = true
            el._infoGhost = ghost
            local tokens = {}
            el._infoAnimTokens = tokens
            local snap = Anim.snapshotTree(ghost)
            local function killGhost()
                if el._infoGhost == ghost then el._infoGhost = nil end
                if el._infoAnimTokens == tokens then el._infoAnimTokens = nil end
                if ghost and ghost.Parent then pcall(function() ghost:Destroy() end) end
            end
            local fade = Anim.fadeTree(app, snap, 1, 0, 0.15, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out, 0, killGhost, killGhost)
            if fade then tokens[#tokens + 1] = fade end
            local mv = Anim.tweenInstance(app, ghost, { Position = UDim2.fromOffset(x, y - 4) }, 0.15, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
            if mv then tokens[#tokens + 1] = mv end
        end,
        _playOpenAnimation = function(el)
            local app = el.app
            if not Anim.enabled(app) or el.destroyed or not el.root then return end
            el:_cancelOpenAnim()
            local tokens = {}
            local opts = { duration = 0.18, style = Enum.EasingStyle.Cubic, dir = Enum.EasingDirection.Out }
            local t1 = Anim.runChannel(app, el, "translationy", -6, 0, opts)
            if t1 then tokens[#tokens + 1] = t1 end
            local t2 = Anim.runChannel(app, el, "opacity", 0, 1, opts)
            if t2 then tokens[#tokens + 1] = t2 end
            if #tokens > 0 then el._infoOpenTokens = tokens end
        end,
    },
    destroy = function(el)
        if el._cancelInfoAnim then el:_cancelInfoAnim() end
    end,
    eachExtra = function(el, fn)
        if el.actionEl then fn(el.actionEl) end
    end,
    set = function(el, name, value)
        if name == "IsOpen" then el.open = U.toBool(value, true) end
    end,
    get = function(el, name)
        if name == "IsOpen" then return el.open == true end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        if not el.open then return 0, 0 end
        local closable = U.toBool(p.IsClosable, true)
        local iconVisible = U.toBool(p.IsIconVisible, true)
        local textX = iconVisible and 52 or 16
        local rightReserve = closable and 44 or 16
        local actionEl = el.actionEl
        local actionW = 0
        if actionEl then
            local probeW = U.isFinite(availW) and math.max(0, availW - textX - rightReserve) or 400
            local aw = Core.measure(actionEl, probeW, 36)
            actionW = aw + 12
        end
        local availTextW
        if U.isFinite(availW) then
            availTextW = math.max(40, availW - textX - rightReserve - actionW)
        else
            availTextW = 420
        end
        local title = tostring(p.Title or "")
        local msg = tostring(p.Message or "")
        local titleW, titleH = 0, 0
        if title ~= "" then titleW, titleH = U.measureText(title, 14, "SemiBold", true, availTextW) end
        local msgW, msgH = 0, 0
        if msg ~= "" then msgW, msgH = U.measureText(msg, 14, "Regular", true, availTextW) end
        local contentW, contentH = 0, 0
        if el.contentEl and not el.contentEl.collapsed then
            contentW, contentH = Core.measure(el.contentEl, availTextW, INF)
        end
        local textH = 0
        if title ~= "" then textH = textH + titleH end
        if msg ~= "" then
            if textH > 0 then textH = textH + 2 end
            textH = textH + msgH
        end
        if contentH > 0 then
            if textH > 0 then textH = textH + 8 end
            textH = textH + contentH
        end
        local totalH = math.max(48, textH + 24)
        local totalW
        if U.isFinite(availW) then
            totalW = math.max(0, availW)
        else
            local inner = math.max(titleW, msgW, contentW, actionW)
            totalW = textX + inner + rightReserve + actionW
        end
        return totalW, totalH
    end,
    arrange = function(el, w, h)
        local p = el.props
        if not el.open then
            el.root.Visible = false
            return
        end
        local closable = U.toBool(p.IsClosable, true)
        local iconVisible = U.toBool(p.IsIconVisible, true)
        local textX = iconVisible and 52 or 16
        local rightReserve = closable and 44 or 16
        local actionEl = el.actionEl
        local actionW = 0
        if actionEl then
            local aw, ah = Core.measure(actionEl, math.max(0, w - textX - rightReserve), 36)
            actionW = aw + 12
            local ax = math.floor(w - rightReserve - actionW + 6)
            local ay = math.floor((h - ah) / 2)
            Core.arrange(actionEl, ax, math.max(0, ay), aw, ah)
        end
        local textW = math.max(0, math.floor(w) - textX - rightReserve - actionW)
        local title = tostring(p.Title or "")
        local msg = tostring(p.Message or "")
        local y = 12
        if title ~= "" then
            local _, th = U.measureText(title, 14, "SemiBold", true, textW)
            el.titleLabel.Visible = true
            el.titleLabel.Position = UDim2.fromOffset(textX, y)
            el.titleLabel.Size = UDim2.fromOffset(textW, th)
            y = y + th + 2
        else
            el.titleLabel.Visible = false
        end
        if msg ~= "" then
            local _, mh = U.measureText(msg, 14, "Regular", true, textW)
            el.msgLabel.Visible = true
            el.msgLabel.Position = UDim2.fromOffset(textX, y)
            el.msgLabel.Size = UDim2.fromOffset(textW, mh)
            y = y + mh + 8
        else
            el.msgLabel.Visible = false
        end
        if el.contentEl then
            local _, ch = Core.measure(el.contentEl, textW, INF)
            Core.arrange(el.contentEl, textX, y, textW, ch)
        end
        if iconVisible then
            el.iconFrame.Visible = true
            el.iconFrame.Position = UDim2.fromOffset(16, math.max(8, math.floor((h - 20) / 2)))
            el.iconFrame.Size = UDim2.fromOffset(20, 20)
        else
            el.iconFrame.Visible = false
        end
        el.closeBtn.Visible = closable
        el.closeBtn.Position = UDim2.fromOffset(math.max(0, math.floor(w) - 40), 8)
        el.closeBtn.Size = UDim2.fromOffset(32, 32)
    end,
    apply = function(el)
        local p = el.props
        local wasOpen = el._lastAppliedOpen
        if p.IsOpen ~= nil then el.open = U.toBool(p.IsOpen, true) end
        local newOpen = el.open == true
        local app = el.app
        local canAnim = wasOpen ~= nil and wasOpen ~= newOpen and not el.batch
            and app ~= nil and not app.suspended and not app.destroyed and not el.destroyed
        if canAnim then
            el:_cancelInfoAnim()
            if not newOpen and Anim.exitEnabled(app) then
                el:_startCloseGhost()
            end
        end
        el._lastAppliedOpen = newOpen
        local sev = infoBarSeverity(el)
        local bgSpec = Types._h.pick(el, { "InfoBar" .. sev .. "SeverityBackgroundBrush" }, "@SystemFillColorAttentionBackgroundBrush")
        local brSpec = Types._h.pick(el, { "InfoBarBorderBrush" }, "@CardStrokeColorDefaultBrush")
        Core.applyBox(el, bgSpec, brSpec, 4, 1)

        local glyphs = { Informational = "info", Success = "success_glyph", Warning = "warning_glyph", Error = "error_glyph" }
        local bgC, bgA = Core.brush(el,
            Types._h.pick(el, { "InfoBar" .. sev .. "SeverityIconBackground" }, "@SystemFillColorAttentionBrush"),
            "@SystemFillColorAttentionBrush")
        local fgC, fgA = Core.brush(el,
            Types._h.pick(el, { "InfoBar" .. sev .. "SeverityIconForeground" }, "@TextFillColorInverseBrush"),
            "@TextFillColorInverseBrush")
        bgC, bgA = bgC or Color3.fromRGB(0, 120, 212), bgA or 1
        fgC, fgA = fgC or Color3.new(1, 1, 1), fgA or 1
        Icons.paintStatus(el.iconFrame, glyphs[sev], 20, { color = bgC, alpha = bgA }, { color = fgC, alpha = fgA })

        local title = tostring(p.Title or "")
        local msg = tostring(p.Message or "")
        local tSpec = Types._h.pick(el, { "InfoBarTitleForeground" }, "@TextFillColorPrimaryBrush")
        local mSpec = Types._h.pick(el, { "InfoBarMessageForeground" }, "@TextFillColorPrimaryBrush")
        el.titleLabel.Visible = title ~= ""
        if title ~= "" then
            Core.setLabel(el, el.titleLabel, title, 14, "SemiBold", tSpec, "@TextFillColorPrimaryBrush")
            el.titleLabel.TextWrapped = true
            el.titleLabel.TextXAlignment = Enum.TextXAlignment.Left
            el.titleLabel.TextYAlignment = Enum.TextYAlignment.Top
        end
        el.msgLabel.Visible = msg ~= ""
        if msg ~= "" then
            Core.setLabel(el, el.msgLabel, msg, 14, "Regular", mSpec, "@TextFillColorPrimaryBrush")
            el.msgLabel.TextWrapped = true
            el.msgLabel.TextXAlignment = Enum.TextXAlignment.Left
            el.msgLabel.TextYAlignment = Enum.TextYAlignment.Top
        end

        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        local closable = U.toBool(p.IsClosable, true)
        el.closeBtn.Visible = closable
        el.closeBtn.Active = closable and not disabled
        el.closePainted = nil
        infoBarPaintClose(el)

        el.root.Visible = el.open
        if canAnim and newOpen and Anim.enabled(app) then
            el:_playOpenAnimation()
        end
    end,
}


--==========================================================================
-- ListViewItem / ListView
--==========================================================================

Types.ListViewItem = {
    build = function(el)
        Core.buildFrame(el, false)
        el._selected = false
        el._owner = nil

        local pill = Instance.new("Frame")
        pill.Name = "SelectionPill"
        pill.BorderSizePixel = 0
        pill.BackgroundColor3 = Color3.fromRGB(96, 205, 255)
        pill.Active = false
        pill.Size = UDim2.fromOffset(3, 16)
        pill.Position = UDim2.fromOffset(0, 12)
        pill.ZIndex = 4
        pill.Visible = false
        pill.Parent = el.root
        local plc = Instance.new("UICorner")
        plc.CornerRadius = UDim.new(0, 1.5)
        plc.Parent = pill
        el.pill = pill

        el.label = Core.newLabel("Content", el.root)
        el.label.ZIndex = 5

        el.hit = Types._h.newHit(el)
        Types._h.wireClick(el, el.hit, function(e)
            local owner = e._owner
            if owner and not owner.destroyed and owner._onItemClick then
                owner:_onItemClick(e)
            end
        end)
    end,
    radius = 4,
    get = function(el, name)
        if name == "IsSelected" then return el._selected == true end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        local minH = U.toNumber(p.MinHeight, nil) or 40
        local pad = U.parseThickness(p.Padding or "12,0,12,0")
        local innerAW = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r) or INF
        if el.contentEl then
            local cw, ch = Core.measure(el.contentEl, innerAW, INF)
            return cw + pad.l + pad.r, math.max(minH, ch + pad.t + pad.b)
        end
        local text = tostring(p.Content or "")
        local fs = U.toNumber(p.FontSize, 14) or 14
        local tw, th = U.measureText(text, fs, p.FontWeight or "Regular", false, nil)
        local w = (tw > 0) and (tw + pad.l + pad.r) or 0
        return w, math.max(minH, th + pad.t + pad.b)
    end,
    arrange = function(el, w, h)
        el.pill.Position = UDim2.fromOffset(0, math.floor((h - 16) / 2))
        el.pill.Size = UDim2.fromOffset(3, 16)
        local p = el.props
        local pad = U.parseThickness(p.Padding or "12,0,12,0")
        if el.contentEl then
            el.label.Visible = false
            local innerW = math.max(0, w - pad.l - pad.r)
            local innerH = math.max(0, h - pad.t - pad.b)
            local _, ch = Core.measure(el.contentEl, innerW, innerH)
            ch = math.min(ch, innerH)
            local cy = pad.t + math.max(0, math.floor((innerH - ch) / 2))
            Core.arrange(el.contentEl, math.floor(pad.l), cy, innerW, ch)
        else
            el.label.Visible = true
            el.label.Position = UDim2.fromOffset(pad.l, pad.t)
            el.label.Size = UDim2.fromOffset(math.max(0, math.floor(w) - pad.l - pad.r), math.max(0, math.floor(h) - pad.t - pad.b))
            el.label.TextYAlignment = Enum.TextYAlignment.Center
            el.label.TextXAlignment = Enum.TextXAlignment.Left
        end
    end,
    apply = function(el)
        local p = el.props
        if p.IsSelected ~= nil then
            el._selected = U.toBool(p.IsSelected, false)
        end
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if el.hit then el.hit.Active = not disabled end
        local selected = el._selected == true
        local suffix, fallback
        if selected then
            if disabled then suffix, fallback = "SelectedDisabled", "@SubtleFillColorSecondaryBrush"
            elseif el.pressed then suffix, fallback = "SelectedPressed", "@SubtleFillColorSecondaryBrush"
            elseif el.hovered then suffix, fallback = "SelectedPointerOver", "@SubtleFillColorTertiaryBrush"
            else suffix, fallback = "Selected", "@SubtleFillColorSecondaryBrush" end
        else
            if el.pressed then suffix, fallback = "Pressed", "@SubtleFillColorTertiaryBrush"
            elseif el.hovered then suffix, fallback = "PointerOver", "@SubtleFillColorSecondaryBrush"
            else suffix, fallback = "", "@SubtleFillColorTransparentBrush" end
        end
        local bgSpec = Types._h.pick(el, { "ListViewItemBackground" .. suffix }, fallback)
        Core.applyBox(el, bgSpec, nil, 4, 0)

        el.pill.Visible = selected
        if selected then
            local pillSpec
            if disabled then
                pillSpec = Types._h.pick(el, { "ListViewItemSelectionIndicatorDisabledBrush" }, "@AccentFillColorDisabledBrush")
            else
                pillSpec = Types._h.pick(el, { "ListViewItemSelectionIndicatorBrush" }, "@AccentFillColorDefaultBrush")
            end
            local pc, pa = Core.brush(el, pillSpec, "@AccentFillColorDefaultBrush")
            if pc then
                el.pill.BackgroundColor3 = pc
                el.pill.BackgroundTransparency = 1 - U.clamp(pa or 1, 0, 1)
            end
        end

        local fgSpec
        if disabled then
            fgSpec = "@TextFillColorDisabledBrush"
        elseif selected then
            fgSpec = Types._h.pick(el, { "ListViewItemForegroundSelected" }, "@TextFillColorPrimaryBrush")
        else
            fgSpec = Types._h.pick(el, { "ListViewItemForeground" }, "@TextFillColorPrimaryBrush")
        end
        if el.contentEl then
            el.label.Visible = false
        else
            local text = tostring(p.Content or "")
            Core.setLabel(el, el.label, text, U.toNumber(p.FontSize, 14) or 14, p.FontWeight or "Regular", fgSpec, "@TextFillColorPrimaryBrush")
            el.label.TextWrapped = false
            el.label.TextYAlignment = Enum.TextYAlignment.Center
            el.label.TextXAlignment = Enum.TextXAlignment.Left
            el.label.TextTruncate = Enum.TextTruncate.AtEnd
        end
        local cands
        if selected then
            if disabled then
                cands = { "SelectedDisabled", "Selected" }
            elseif el.pressed then
                cands = { "PressedSelected", "SelectedPressed", "PointerOverSelected", "SelectedPointerOver", "Selected" }
            elseif el.hovered then
                cands = { "PointerOverSelected", "SelectedPointerOver", "Selected" }
            else
                cands = { "Selected" }
            end
        else
            cands = Types._h.commonVsmCandidates(el)
            cands[#cands + 1] = "Unselected"
        end
        Types._h.syncVsm(el, cands)
    end,
}

Types.ListView = {
    build = function(el)
        Core.buildFrame(el, false)
        el.root.ClipsDescendants = true
        el.root.Active = true
        el.scrollY = 0
        el.maxScroll = 0
        el.selectedIndex = -1
        el.contentH = 0
        el.viewH = 0
        el.root.MouseWheelForward:Connect(function()
            if el.destroyed or el.disabled then return end
            el:ScrollBy(-(U.toNumber(el.props.ScrollStep, 48) or 48))
        end)
        el.root.MouseWheelBackward:Connect(function()
            if el.destroyed or el.disabled then return end
            el:ScrollBy(U.toNumber(el.props.ScrollStep, 48) or 48)
        end)
    end,
    radius = 0,
    onChildrenChanged = function(el)
        for _, c in ipairs(el.children) do
            if c.kind == "ListViewItem" then
                c._owner = el
                if c.hit and not c._lvWheelWired then
                    c._lvWheelWired = true
                    c.hit.MouseWheelForward:Connect(function()
                        if el.destroyed or el.disabled then return end
                        el:ScrollBy(-(U.toNumber(el.props.ScrollStep, 48) or 48))
                    end)
                    c.hit.MouseWheelBackward:Connect(function()
                        if el.destroyed or el.disabled then return end
                        el:ScrollBy(U.toNumber(el.props.ScrollStep, 48) or 48)
                    end)
                end
            end
        end
    end,
    methods = {
        _applySelectionFlags = function(el, idx)
            local items = el.children
            idx = math.floor(U.toNumber(idx, -1) or -1)
            if idx < -1 then idx = -1 end
            if idx >= #items then idx = #items - 1 end
            if #items == 0 then idx = -1 end
            for i, it in ipairs(items) do
                local sel = (i - 1 == idx)
                it._selected = sel
                it.props.IsSelected = sel
                if it.kind == "ListViewItem" then
                    if it.def.apply then it.def.apply(it) end
                    Core.pushBinding(it, "IsSelected")
                end
            end
            el.selectedIndex = idx
            return idx
        end,
        SelectIndex = function(el, idx, silent)
            idx = math.floor(U.toNumber(idx, -1) or -1)
            local items = el.children
            if idx < -1 then idx = -1 end
            if idx >= #items then idx = #items - 1 end
            if #items == 0 then idx = -1 end
            if el.selectedIndex == idx and el.props.SelectedIndex == idx then return end
            el:_applySelectionFlags(idx)
            el.props.SelectedIndex = idx
            local it = items[idx + 1]
            el.props.SelectedItem = it
            Core.pushBinding(el, "SelectedIndex")
            Core.pushBinding(el, "SelectedItem")
            Core.invalidate(el)
            if not silent then
                Core.fire(el, "SelectionChanged", idx, it)
            end
        end,
        SelectItem = function(el, item, silent)
            if type(item) == "number" then return el:SelectIndex(item, silent) end
            for i, it in ipairs(el.children) do
                if it == item then return el:SelectIndex(i - 1, silent) end
                if type(item) == "string" and it.kind == "ListViewItem" and tostring(it.props.Content or "") == item then
                    return el:SelectIndex(i - 1, silent)
                end
            end
            return el:SelectIndex(-1, silent)
        end,
        _onItemClick = function(el, item)
            local idx = nil
            for i, it in ipairs(el.children) do
                if it == item then idx = i - 1; break end
            end
            if idx == nil then return end
            local mode = tostring(el.props.SelectionMode or "Single"):lower()
            if mode == "none" then
                -- selection disabled
            elseif mode == "multiple" then
                local sel = not (item._selected == true)
                item._selected = sel
                item.props.IsSelected = sel
                if item.def.apply then item.def.apply(item) end
                Core.pushBinding(item, "IsSelected")
                local first, any = -1, false
                for i, it in ipairs(el.children) do
                    if it._selected then
                        if not any then first = i - 1 end
                        any = true
                    end
                end
                el.selectedIndex = first
                el.props.SelectedIndex = first
                Core.invalidate(el)
                Core.fire(el, "SelectionChanged", first, item)
            else
                el:SelectIndex(idx)
            end
            Core.fire(el, "ItemClick", item)
        end,
        ScrollTo = function(el, y)
            y = U.toNumber(y, 0) or 0
            el.scrollY = U.clamp(y, 0, el.maxScroll or 0)
            Core.invalidate(el)
        end,
        ScrollBy = function(el, dy)
            dy = U.toNumber(dy, 0) or 0
            el.scrollY = U.clamp((el.scrollY or 0) + dy, 0, el.maxScroll or 0)
            Core.invalidate(el)
        end,
        AddItem = function(el, item)
            local child
            if type(item) == "table" and item[Core.ELF] then
                child = item
            elseif type(item) == "string" or type(item) == "number" then
                child = Core.new(el.app, "ListViewItem", { Content = tostring(item) })
            elseif type(item) == "table" then
                child = Core.new(el.app, "ListViewItem", item)
            end
            if child then
                Core.addChild(el, child)
            end
            return child
        end,
    },
    get = function(el, name)
        if name == "SelectedIndex" then return el.selectedIndex end
        if name == "SelectedItem" then return el.children[el.selectedIndex + 1] end
    end,
    measure = function(el, availW, availH)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local spacing = U.toNumber(p.ItemSpacing, 0) or 0
        local innerAW = U.isFinite(availW) and math.max(0, availW - pad.l - pad.r) or INF
        local maxW, totalH = 0, 0
        for i, c in ipairs(el.children) do
            local ow, oh = Core.measure(c, innerAW, INF)
            if ow > maxW then maxW = ow end
            totalH = totalH + oh + (i > 1 and spacing or 0)
        end
        el._contentH = totalH
        local w
        if U.isFinite(availW) then
            w = math.max(0, availW)
        else
            w = maxW + pad.l + pad.r
        end
        return w, totalH + pad.t + pad.b
    end,
    arrange = function(el, w, h)
        local p = el.props
        local pad = U.parseThickness(p.Padding or 0)
        local spacing = U.toNumber(p.ItemSpacing, 0) or 0
        local innerW = math.max(0, w - pad.l - pad.r)
        local innerH = math.max(0, h - pad.t - pad.b)
        local contentH = 0
        for i, c in ipairs(el.children) do
            contentH = contentH + c.outerH + (i > 1 and spacing or 0)
        end
        el.contentH, el.viewH = contentH, innerH
        el.maxScroll = math.max(0, contentH - innerH)
        el.scrollY = U.clamp(el.scrollY or 0, 0, el.maxScroll)
        local y = pad.t - el.scrollY
        for i, c in ipairs(el.children) do
            Core.arrange(c, math.floor(pad.l), math.floor(y), innerW, c.outerH)
            y = y + c.outerH + spacing
        end
    end,
    apply = function(el)
        Core.applyBox(el)
        local p = el.props
        if p.SelectedIndex ~= nil and type(p.SelectedIndex) ~= "table" then
            local idx = math.floor(U.toNumber(p.SelectedIndex, -1) or -1)
            local items = el.children
            if idx < -1 then idx = -1 end
            if idx >= #items then idx = #items - 1 end
            if #items == 0 then idx = -1 end
            if idx ~= el.selectedIndex then
                el:_applySelectionFlags(idx)
            end
        end
    end,
}


--==========================================================================
-- NavigationViewItem
--==========================================================================

Types.NavigationViewItem = {
    build = function(el)
        Core.buildFrame(el, false)
        el._selected = false
        el._compact = false
        el._owner = nil
        el._isSettings = false

        local pill = Instance.new("Frame")
        pill.Name = "SelectionPill"
        pill.BorderSizePixel = 0
        pill.BackgroundColor3 = Color3.fromRGB(96, 205, 255)
        pill.Active = false
        pill.Size = UDim2.fromOffset(3, 16)
        pill.Position = UDim2.fromOffset(0, 10)
        pill.ZIndex = 4
        pill.Visible = false
        pill.Parent = el.root
        local plc = Instance.new("UICorner")
        plc.CornerRadius = UDim.new(0, 1.5)
        plc.Parent = pill
        el.pill = pill

        local iconHost = Instance.new("Frame")
        iconHost.Name = "Icon"
        iconHost.BackgroundTransparency = 1
        iconHost.BorderSizePixel = 0
        iconHost.Active = false
        iconHost.Size = UDim2.fromOffset(16, 16)
        iconHost.Position = UDim2.fromOffset(8, 10)
        iconHost.ZIndex = 5
        iconHost.Parent = el.root
        el.iconHost = iconHost
        el.iconPainted = nil

        el.label = Core.newLabel("Content", el.root)
        el.label.ZIndex = 5

        el.hit = Types._h.newHit(el)
        Types._h.wireClick(el, el.hit, function(e)
            local owner = e._owner
            if owner and not owner.destroyed and owner._onItemClick then
                owner:_onItemClick(e)
            end
        end)
    end,
    radius = 4,
    get = function(el, name)
        if name == "IsSelected" then return el._selected == true end
    end,
    set = function(el, name, value)
        if name == "IsSelected" then el._selected = U.toBool(value, false) end
    end,
    methods = {
        _iconGlyph = function(el)
            local ic = el.props.Icon
            if type(ic) == "table" then
                if ic[Core.ELF] then
                    return tostring(ic.props.Glyph or ic.props.Symbol or ic.props.Content or ic.props.Text or "")
                end
                return tostring(ic.Glyph or ic.Symbol or ic.Content or ic.Text or "")
            end
            if ic ~= nil then return tostring(ic) end
            return nil
        end,
        _setCompact = function(el, compact)
            compact = compact == true
            if el._compact == compact then return end
            el._compact = compact
            if el.def.apply then el.def.apply(el) end
        end,
    },
    measure = function(el, availW, availH)
        local w = U.isFinite(availW) and availW or 120
        return w, 36
    end,
    arrange = function(el, w, h)
        local compact = el._compact == true
        local iw = 16
        local iconX = compact and math.floor((w - iw) / 2) or 8
        local iconY = math.floor((h - iw) / 2)
        el.iconHost.Position = UDim2.fromOffset(iconX, iconY)
        el.iconHost.Size = UDim2.fromOffset(iw, iw)
        el.pill.Position = UDim2.fromOffset(0, math.floor((h - 16) / 2))
        el.pill.Size = UDim2.fromOffset(3, 16)
        el.label.Position = UDim2.fromOffset(40, 0)
        el.label.Size = UDim2.fromOffset(math.max(0, math.floor(w) - 40 - 8), math.floor(h))
        el.label.TextYAlignment = Enum.TextYAlignment.Center
        el.label.TextXAlignment = Enum.TextXAlignment.Left
        el.label.Visible = not compact
        el.iconX, el.iconY = iconX, iconY
    end,
    apply = function(el)
        local p = el.props
        local disabled = Types._h.isDisabled(el)
        el.disabled = disabled
        if el.hit then el.hit.Active = not disabled end
        local selected = el._selected == true
        local suffix
        if selected then
            if disabled then suffix = "SelectedDisabled"
            elseif el.pressed then suffix = "SelectedPressed"
            elseif el.hovered then suffix = "SelectedPointerOver"
            else suffix = "Selected" end
        else
            if disabled then suffix = "Disabled"
            elseif el.pressed then suffix = "Pressed"
            elseif el.hovered then suffix = "PointerOver"
            else suffix = "" end
        end
        local bgSpec, fallback
        if suffix == "" then
            bgSpec = Types._h.pick(el, { "NavigationViewItemBackground" }, "@SubtleFillColorTransparentBrush")
            fallback = "@SubtleFillColorTransparentBrush"
        elseif suffix == "PointerOver" or suffix == "Selected" then
            bgSpec = Types._h.pick(el, { "NavigationViewItemBackground" .. suffix }, "@SubtleFillColorSecondaryBrush")
            fallback = "@SubtleFillColorSecondaryBrush"
        else
            bgSpec = Types._h.pick(el, { "NavigationViewItemBackground" .. suffix }, "@SubtleFillColorTertiaryBrush")
            fallback = "@SubtleFillColorTertiaryBrush"
        end
        Core.applyBox(el, bgSpec, nil, 4, 0)

        el.pill.Visible = selected
        if selected then
            local pc, pa = Core.brush(el,
                Types._h.pick(el, { "NavigationViewSelectionIndicatorForeground" }, "@AccentFillColorDefaultBrush"),
                "@AccentFillColorDefaultBrush")
            if pc then
                el.pill.BackgroundColor3 = pc
                el.pill.BackgroundTransparency = 1 - U.clamp(pa or 1, 0, 1)
            end
        end

        local fgSpec = Types._h.pick(el, { "NavigationViewItemForeground" .. suffix, "NavigationViewItemForeground" }, "@TextFillColorPrimaryBrush")
        local fc, fa = Core.brush(el, fgSpec, "@TextFillColorPrimaryBrush")
        fc, fa = fc or Color3.new(1, 1, 1), fa or 1

        local glyph = el:_iconGlyph()
        if glyph and glyph ~= "" then
            el.iconHost.Visible = true
            local key = glyph .. "|" .. tostring(fc) .. "|" .. tostring(fa)
            if el.iconPainted ~= key then
                el.iconPainted = key
                local ok = Icons.paint(el.iconHost, glyph, 16, { color = fc, alpha = fa })
                if not ok then
                    for _, ch in ipairs(el.iconHost:GetChildren()) do
                        if ch:IsA("GuiObject") then ch:Destroy() end
                    end
                end
            end
        else
            el.iconHost.Visible = false
        end

        if el._compact then
            el.label.Visible = false
        else
            el.label.Visible = true
            Core.setLabel(el, el.label, tostring(p.Content or ""), 14, "Regular", fgSpec, "@TextFillColorPrimaryBrush")
            el.label.TextWrapped = false
            el.label.TextYAlignment = Enum.TextYAlignment.Center
            el.label.TextXAlignment = Enum.TextXAlignment.Left
            el.label.TextTruncate = Enum.TextTruncate.AtEnd
        end
        local cands
        if selected then
            if disabled then
                cands = { "SelectedDisabled", "Selected" }
            elseif el.pressed then
                cands = { "PressedSelected", "SelectedPressed", "PointerOverSelected", "SelectedPointerOver", "Selected" }
            elseif el.hovered then
                cands = { "PointerOverSelected", "SelectedPointerOver", "Selected" }
            else
                cands = { "Selected" }
            end
        else
            cands = Types._h.commonVsmCandidates(el)
            cands[#cands + 1] = "Unselected"
        end
        Types._h.syncVsm(el, cands)
    end,
}

--==========================================================================
-- NavigationView
--==========================================================================

Types.NavigationView = {
    build = function(el)
        Core.buildFrame(el, false)
        el.root.ClipsDescendants = true
        el.navItems = {}
        el.selectedItem = nil
        el.headerEl, el.paneHeaderEl, el.paneFooterEl = nil, nil, nil
        el.paneOpen = true
        el.paneInitialized = false
        el._showSettings = true

        el._paneHost = { absX = 0, absY = 0, parent = el }
        el._contentHost = { absX = 0, absY = 0, parent = el }

        local pane = Instance.new("Frame")
        pane.Name = "Pane"
        pane.BackgroundColor3 = Color3.fromRGB(44, 44, 44)
        pane.BorderSizePixel = 0
        pane.Active = false
        pane.Position = UDim2.fromOffset(0, 0)
        pane.Size = UDim2.fromOffset(320, 600)
        pane.ZIndex = 2
        pane.Parent = el.root
        el.pane = pane

        local content = Instance.new("Frame")
        content.Name = "ContentSurface"
        content.BackgroundColor3 = Color3.fromRGB(32, 32, 32)
        content.BorderSizePixel = 0
        content.Active = false
        content.Position = UDim2.fromOffset(320, 0)
        content.Size = UDim2.fromOffset(100, 100)
        content.ClipsDescendants = true
        content.ZIndex = 3
        content.Parent = el.root
        el.contentSurface = content
        local cc = Instance.new("UICorner")
        cc.CornerRadius = UDim.new(0, 8)
        cc.Parent = content
        local cs = Instance.new("UIStroke")
        cs.Name = "Stroke"
        cs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        cs.Thickness = 1
        cs.Parent = content
        el.contentStroke = cs

        local toggle = Instance.new("TextButton")
        toggle.Name = "PaneToggle"
        toggle.Text = ""
        toggle.AutoButtonColor = false
        toggle.BackgroundTransparency = 1
        toggle.BorderSizePixel = 0
        toggle.Active = true
        toggle.Size = UDim2.fromOffset(40, 36)
        toggle.Position = UDim2.fromOffset(4, 6)
        toggle.ZIndex = 4
        toggle.Parent = pane
        local tc = Instance.new("UICorner")
        tc.CornerRadius = UDim.new(0, 4)
        tc.Parent = toggle
        el.toggleBtn = toggle
        el.toggleHover, el.togglePressed = false, false

        local toggleIcon = Instance.new("Frame")
        toggleIcon.Name = "Glyph"
        toggleIcon.BackgroundTransparency = 1
        toggleIcon.BorderSizePixel = 0
        toggleIcon.Active = false
        toggleIcon.Size = UDim2.fromOffset(16, 16)
        toggleIcon.Position = UDim2.fromOffset(12, 10)
        toggleIcon.ZIndex = 5
        toggleIcon.Parent = toggle
        el.toggleIcon = toggleIcon
        el.togglePainted = nil

        el.paneTitle = Core.newLabel("PaneTitle", pane)
        el.paneTitle.ZIndex = 5

        local function paintToggle()
            local bgSpec
            if el.togglePressed then
                bgSpec = Types._h.pick(el, { "NavigationViewButtonBackgroundPressed" }, "@SubtleFillColorTertiaryBrush")
            elseif el.toggleHover then
                bgSpec = Types._h.pick(el, { "NavigationViewButtonBackgroundPointerOver" }, "@SubtleFillColorSecondaryBrush")
            end
            local bc, ba = Core.brush(el, bgSpec, nil)
            if bc and (ba or 1) > 0 then
                el.toggleBtn.BackgroundColor3 = bc
                el.toggleBtn.BackgroundTransparency = 1 - U.clamp(ba, 0, 1)
            else
                el.toggleBtn.BackgroundTransparency = 1
            end
            local fSpec
            if el.togglePressed then
                fSpec = Types._h.pick(el, { "NavigationViewButtonForegroundPressed" }, "@TextFillColorSecondaryBrush")
            elseif el.toggleHover then
                fSpec = Types._h.pick(el, { "NavigationViewButtonForegroundPointerOver" }, "@TextFillColorPrimaryBrush")
            else
                fSpec = "@TextFillColorPrimaryBrush"
            end
            local fc, fa = Core.brush(el, fSpec, "@TextFillColorPrimaryBrush")
            fc, fa = fc or Color3.new(1, 1, 1), fa or 1
            local key = tostring(fc) .. "|" .. tostring(fa)
            if el.togglePainted ~= key then
                el.togglePainted = key
                Icons.paint(el.toggleIcon, "GlobalNavButton", 16, { color = fc, alpha = fa })
            end
        end
        el._paintToggle = paintToggle
        toggle.MouseEnter:Connect(function()
            if el.destroyed then return end
            el.toggleHover = true
            paintToggle()
        end)
        toggle.MouseLeave:Connect(function()
            if el.destroyed then return end
            el.toggleHover = false
            el.togglePressed = false
            paintToggle()
        end)
        toggle.InputBegan:Connect(function(input)
            if el.destroyed then return end
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                el.togglePressed = true
                paintToggle()
            end
        end)
        toggle.InputEnded:Connect(function(input)
            if el.destroyed then return end
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                el.togglePressed = false
                paintToggle()
            end
        end)
        toggle.MouseButton1Click:Connect(function()
            if el.destroyed then return end
            el.togglePressed = false
            paintToggle()
            el:TogglePane()
        end)

        el.settingsItem = Core.new(el.app, "NavigationViewItem", {
            Content = tostring(el.props.SettingsLabel or "Settings"),
            Icon = "settings",
        })
        if el.settingsItem then
            el.settingsItem._isSettings = true
            el.settingsItem._owner = el
            el.settingsItem.parent = el._paneHost
            el.settingsItem.root.Parent = pane
            el.settingsItem.root.ZIndex = 30
        end
    end,
    radius = 0,
    onContentChanged = function(el, childEl)
        if childEl and el.contentSurface then
            childEl.parent = el._contentHost
            childEl.root.Parent = el.contentSurface
            childEl.root.ZIndex = 5
        end
    end,
    eachExtra = function(el, fn)
        for _, item in ipairs(el.navItems or {}) do fn(item) end
        if el.settingsItem then fn(el.settingsItem) end
        if el.headerEl then fn(el.headerEl) end
        if el.paneHeaderEl then fn(el.paneHeaderEl) end
        if el.paneFooterEl then fn(el.paneFooterEl) end
    end,
    methods = {
        _addNavItem = function(el, item)
            local child
            if type(item) == "table" and item[Core.ELF] then
                child = item
            elseif type(item) == "table" then
                child = Core.new(el.app, "NavigationViewItem", item)
            elseif type(item) == "string" then
                child = Core.new(el.app, "NavigationViewItem", { Content = item })
            end
            if not child then return nil end
            child._owner = el
            child._compact = not el.paneOpen
            child.parent = el._paneHost
            child.root.Parent = el.pane
            child.root.ZIndex = 6 + #el.navItems
            el.navItems[#el.navItems + 1] = child
            if child.def.apply then child.def.apply(child) end
            Core.invalidate(el)
            return child
        end,
        AddItem = function(el, item)
            return el:_addNavItem(item)
        end,
        _setExtraEl = function(el, slot, childEl)
            local old = el[slot]
            if old == childEl then return end
            if old then Core.destroy(old) end
            el[slot] = childEl
            if childEl then
                if slot == "headerEl" then
                    childEl.parent = el._contentHost
                    childEl.root.Parent = el.contentSurface
                else
                    childEl.parent = el._paneHost
                    childEl.root.Parent = el.pane
                end
                childEl.root.ZIndex = 20
            end
            Core.invalidate(el)
        end,
        _setHeader = function(el, childEl) el:_setExtraEl("headerEl", childEl) end,
        _setPaneHeader = function(el, childEl) el:_setExtraEl("paneHeaderEl", childEl) end,
        _setPaneFooter = function(el, childEl) el:_setExtraEl("paneFooterEl", childEl) end,
        _selectItem = function(el, item, silent)
            if not item or item.destroyed then return end
            if el.selectedItem == item then return end
            local prev = el.selectedItem
            if prev and not prev.destroyed then
                prev._selected = false
                prev.props.IsSelected = false
                if prev.def.apply then prev.def.apply(prev) end
                Core.pushBinding(prev, "IsSelected")
            end
            el.selectedItem = item
            item._selected = true
            item.props.IsSelected = true
            if item.def.apply then item.def.apply(item) end
            Core.pushBinding(item, "IsSelected")
            Core.invalidate(el)
            if not silent then
                Core.fire(el, "SelectionChanged", item)
            end
        end,
        SelectIndex = function(el, idx, silent)
            idx = math.floor(U.toNumber(idx, 0) or 0)
            local item = el.navItems[idx + 1]
            if item then el:_selectItem(item, silent) end
        end,
        SelectItem = function(el, item, silent)
            if type(item) == "number" then return el:SelectIndex(item, silent) end
            if type(item) == "table" and item[Core.ELF] then
                return el:_selectItem(item, silent)
            end
            local target = tostring(item)
            for _, it in ipairs(el.navItems) do
                if tostring(it.props.Content or "") == target then
                    return el:_selectItem(it, silent)
                end
            end
            if el.settingsItem and tostring(el.settingsItem.props.Content or "") == target then
                return el:_selectItem(el.settingsItem, silent)
            end
        end,
        _onItemClick = function(el, item)
            if el.destroyed then return end
            local selects = item.props.SelectsOnInvoked
            if selects == nil or U.toBool(selects, true) then
                el:_selectItem(item)
            end
            Core.fire(el, "ItemInvoked", item)
        end,
        TogglePane = function(el)
            if el.destroyed then return end
            local opening = not el.paneOpen
            Core.fire(el, opening and "PaneOpening" or "PaneClosing")
            el.paneOpen = opening
            el.props.IsPaneOpen = opening
            if el.def.apply then el.def.apply(el) end
            Core.pushBinding(el, "IsPaneOpen")
            Core.invalidate(el)
            Core.fire(el, opening and "PaneOpened" or "PaneClosed")
        end,
        OpenPane = function(el)
            if el.paneOpen then return end
            el:TogglePane()
        end,
        ClosePane = function(el)
            if not el.paneOpen then return end
            el:TogglePane()
        end,
        _cancelPaneAnim = function(el)
            el._paneOpening = false
            if el._paneAnimTokens then
                Core.cancelTokenList(el._paneAnimTokens)
                el._paneAnimTokens = nil
            end
            if el._paneGhost then
                local g = el._paneGhost
                el._paneGhost = nil
                if g and g.Parent then pcall(function() g:Destroy() end) end
            end
            if el.pane then el.pane.Position = UDim2.fromOffset(0, 0) end
            if el.contentSurface then el.contentSurface.Position = UDim2.fromOffset(el.paneW or 0, 0) end
        end,
        _startPaneClose = function(el, oldPaneW)
            local app = el.app
            if not Anim.exitEnabled(app) or el.destroyed then return end
            if not el.pane or not el.pane.Parent then return end
            local compact = math.floor(U.toNumber(el.props.CompactPaneLength, 48) or 48)
            local x, y = el.absX or 0, el.absY or 0
            local w = oldPaneW or el.paneW or 320
            local h = el.h or 0
            local ghost = Anim.makeGhost(app, el.pane, app.overlayLayer, 5)
            if not ghost then return end
            ghost.AnchorPoint = Vector2.new(0, 0)
            ghost.Position = UDim2.fromOffset(x, y)
            ghost.Size = UDim2.fromOffset(w, h)
            ghost.Visible = true
            el._paneGhost = ghost
            local tokens = {}
            el._paneAnimTokens = tokens
            local snap = Anim.snapshotTree(ghost)
            local delta = math.max(0, w - compact)
            local function killGhost()
                if el._paneGhost == ghost then el._paneGhost = nil end
                if el._paneAnimTokens == tokens then el._paneAnimTokens = nil end
                if ghost and ghost.Parent then pcall(function() ghost:Destroy() end) end
            end
            local fade = Anim.fadeTree(app, snap, 1, 0, 0.18, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out, 0, killGhost, killGhost)
            if fade then tokens[#tokens + 1] = fade end
            if delta > 0 then
                local mv = Anim.tweenInstance(app, ghost, { Position = UDim2.fromOffset(x - delta, y) }, 0.18, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
                if mv then tokens[#tokens + 1] = mv end
            end
        end,
        _startPaneOpen = function(el)
            local app = el.app
            if not Anim.enabled(app) or app.suspended or el.destroyed then return end
            if not el.pane or not el.contentSurface then return end
            local openLen = math.floor(U.toNumber(el.props.OpenPaneLength, 320) or 320)
            local compact = math.floor(U.toNumber(el.props.CompactPaneLength, 48) or 48)
            local delta = math.max(0, openLen - compact)
            local tokens = {}
            local slide = math.min(24, delta)
            if delta <= 0 then return end
            -- While _paneOpening is set, arrange() leaves pane / content
            -- positions alone so the tweens keep their starting offsets.
            el._paneAnimTokens = tokens
            el._paneOpening = true
            el.pane.Position = UDim2.fromOffset(-delta, 0)
            local t = Anim.tweenInstance(app, el.pane, { Position = UDim2.fromOffset(0, 0) },
                0.18, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out, 0, function()
                    if el._paneAnimTokens == tokens then el._paneOpening = false end
                    Core.invalidate(el)
                end)
            if t then tokens[#tokens + 1] = t end
            if slide > 0 then
                el.contentSurface.Position = UDim2.fromOffset(openLen - slide, 0)
                local t2 = Anim.tweenInstance(app, el.contentSurface, { Position = UDim2.fromOffset(openLen, 0) }, 0.18, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
                if t2 then tokens[#tokens + 1] = t2 end
            end
            if #tokens == 0 then
                el._paneAnimTokens = nil
                el._paneOpening = false
            end
        end,
    },
    destroy = function(el)
        if el._cancelPaneAnim then el:_cancelPaneAnim() end
    end,
    get = function(el, name)
        if name == "IsPaneOpen" then return el.paneOpen == true end
        if name == "SelectedItem" then return el.selectedItem end
        return nil
    end,
    measure = function(el, availW, availH)
        local w = U.isFinite(availW) and math.max(0, availW) or 800
        local h = U.isFinite(availH) and math.max(0, availH) or 600
        return w, h
    end,
    arrange = function(el, w, h)
        local p = el.props
        local openLen = U.toNumber(p.OpenPaneLength, 320) or 320
        local compactLen = U.toNumber(p.CompactPaneLength, 48) or 48
        local paneW = el.paneOpen and openLen or compactLen
        paneW = math.max(0, math.floor(paneW))
        el.paneW = paneW
        if not el._paneOpening then el.pane.Position = UDim2.fromOffset(0, 0) end
        el.pane.Size = UDim2.fromOffset(paneW, math.floor(h))
        el._paneHost.absX, el._paneHost.absY = el.absX, el.absY

        local contentX = paneW
        local contentW = math.max(0, math.floor(w) - contentX)
        local contentH = math.floor(h)
        if not el._paneOpening then el.contentSurface.Position = UDim2.fromOffset(contentX, 0) end
        el.contentSurface.Size = UDim2.fromOffset(contentW, contentH)
        el._contentHost.absX, el._contentHost.absY = el.absX + contentX, el.absY
        el.contentW, el.contentH = contentW, contentH

        el.toggleBtn.Position = UDim2.fromOffset(4, 6)
        el.toggleBtn.Size = UDim2.fromOffset(40, 36)

        local title = tostring(p.PaneTitle or "")
        if (not el.paneOpen) or title == "" then
            el.paneTitle.Visible = false
        else
            el.paneTitle.Visible = true
            el.paneTitle.Position = UDim2.fromOffset(48, 6)
            el.paneTitle.Size = UDim2.fromOffset(math.max(0, paneW - 52), 36)
            el.paneTitle.TextYAlignment = Enum.TextYAlignment.Center
        end

        local itemW = el.paneOpen and math.max(0, paneW - 10) or 40
        local y = 52

        if el.paneHeaderEl and not el.paneHeaderEl.destroyed then
            if el.paneOpen then
                local hw = math.max(0, paneW - 8)
                local _, hh = Core.measure(el.paneHeaderEl, hw, INF)
                Core.arrange(el.paneHeaderEl, 4, math.floor(y), hw, hh)
                y = y + hh + 4
            else
                el.paneHeaderEl.root.Visible = false
            end
        end

        for _, item in ipairs(el.navItems) do
            if not item.destroyed then
                local wasCompact = item._compact
                item._compact = not el.paneOpen
                Core.measure(item, itemW, 36)
                Core.arrange(item, 4, math.floor(y), itemW, 36)
                if wasCompact ~= item._compact then item.def.apply(item) end
                y = y + 40
            end
        end

        local settingsY = math.floor(h) - 44
        if el.settingsItem and not el.settingsItem.destroyed then
            local si = el.settingsItem
            local label = tostring(p.SettingsLabel or "Settings")
            if si.props.Content ~= label then si.props.Content = label end
            si._compact = not el.paneOpen
            si.root.Visible = el._showSettings ~= false
            if el._showSettings ~= false then
                Core.measure(si, itemW, 36)
                Core.arrange(si, 4, settingsY, itemW, 36)
                si.def.apply(si)
            end
        end

        if el.paneFooterEl and not el.paneFooterEl.destroyed then
            if el.paneOpen then
                local fw = math.max(0, paneW - 8)
                local _, fh = Core.measure(el.paneFooterEl, fw, INF)
                local fy = settingsY - 4 - fh
                Core.arrange(el.paneFooterEl, 4, math.floor(fy), fw, fh)
            else
                el.paneFooterEl.root.Visible = false
            end
        end

        local cy = 0
        if el.headerEl and not el.headerEl.destroyed then
            local hx, hy = 24, 16
            local hw = math.max(0, contentW - 48)
            local _, hh = Core.measure(el.headerEl, hw, INF)
            Core.arrange(el.headerEl, hx, hy, hw, hh)
            cy = hy + hh + 12
        end
        if el.contentEl and not el.contentEl.destroyed then
            local availH = math.max(0, contentH - cy)
            Core.measure(el.contentEl, contentW, availH)
            Core.arrange(el.contentEl, 0, cy, contentW, availH)
        end
    end,
    apply = function(el)
        local p = el.props
        local wasOpen = el._paneAppliedOpen
        if p.IsPaneOpen ~= nil then
            el.paneOpen = U.toBool(p.IsPaneOpen, el.paneOpen)
        end
        if not el.paneInitialized then
            el.paneInitialized = true
            if p.IsPaneOpen == nil then
                local mode = tostring(p.PaneDisplayMode or "Left"):lower()
                el.paneOpen = not (mode == "leftcompact" or mode == "leftminimal")
            end
        end
        Core.applyBox(el, nil, nil, 0, 0)

        local paneC, paneA = Core.brush(el,
            Types._h.pick(el, { "NavigationViewDefaultPaneBackground" }, "@AcrylicInAppFillColorDefaultBrush"),
            "@AcrylicInAppFillColorDefaultBrush")
        if paneC and (paneA or 1) > 0 then
            el.pane.BackgroundColor3 = paneC
            el.pane.BackgroundTransparency = 1 - U.clamp(paneA, 0, 1)
        else
            el.pane.BackgroundTransparency = 1
        end

        local cc, ca = Core.brush(el,
            Types._h.pick(el, { "NavigationViewContentBackground" }, "@LayerFillColorDefaultBrush"),
            "@LayerFillColorDefaultBrush")
        if cc and (ca or 1) > 0 then
            el.contentSurface.BackgroundColor3 = cc
            el.contentSurface.BackgroundTransparency = 1 - U.clamp(ca, 0, 1)
        else
            el.contentSurface.BackgroundTransparency = 1
        end
        local sc, sa = Core.brush(el,
            Types._h.pick(el, { "NavigationViewContentGridBorderBrush" }, "@CardStrokeColorDefaultBrush"),
            "@CardStrokeColorDefaultBrush")
        if sc then
            el.contentStroke.Enabled = true
            el.contentStroke.Color = sc
            el.contentStroke.Transparency = 1 - U.clamp(sa or 1, 0, 1)
            el.contentStroke.Thickness = 1
        else
            el.contentStroke.Enabled = false
        end

        local title = tostring(p.PaneTitle or "")
        if title ~= "" and el.paneOpen then
            Core.setLabel(el, el.paneTitle, title, 14, "SemiBold", "@TextFillColorPrimaryBrush")
            el.paneTitle.TextWrapped = false
            el.paneTitle.TextTruncate = Enum.TextTruncate.AtEnd
        end

        el._showSettings = U.toBool(p.IsSettingsVisible, true) and el.settingsItem ~= nil
        if el.settingsItem then
            local si = el.settingsItem
            si._compact = not el.paneOpen
            si.root.Visible = el._showSettings
            if el._showSettings then
                si.def.apply(si)
            end
        end

        if type(p.SelectedItem) == "table" and p.SelectedItem[Core.ELF] and p.SelectedItem ~= el.selectedItem then
            el:_selectItem(p.SelectedItem, true)
        end

        el._paintToggle()

        local newOpen = el.paneOpen == true
        local app = el.app
        local canAnim = wasOpen ~= nil and wasOpen ~= newOpen and not el.batch
            and app ~= nil and not app.suspended and not app.destroyed and not el.destroyed
        if canAnim then
            local oldPaneW = el.paneW or math.floor(U.toNumber(p.OpenPaneLength, 320) or 320)
            el:_cancelPaneAnim()
            if newOpen then
                el:_startPaneOpen()
            else
                el:_startPaneClose(oldPaneW)
            end
        end
        el._paneAppliedOpen = newOpen
    end,
}


--==========================================================================
-- ContentDialog
--==========================================================================

Types.ContentDialog = {
    build = function(el)
        Core.buildFrame(el, false)
        el.isOpen = false
        el.result = nil
        el._buttons = {}
        el._accentTarget = nil
        el.titleLabel = Core.newLabel("Title", el.root)
        el.titleLabel.ZIndex = 5
        el.contentLabel = Core.newLabel("Body", el.root)
        el.contentLabel.ZIndex = 5

        local app = el.app
        local overlay = app and app.overlayLayer

        local backdrop = Instance.new("TextButton")
        backdrop.Name = "WinUI_ContentDialogBackdrop"
        backdrop.Text = ""
        backdrop.AutoButtonColor = false
        backdrop.BorderSizePixel = 0
        backdrop.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        backdrop.BackgroundTransparency = 1
        backdrop.Active = true
        backdrop.Size = UDim2.fromScale(1, 1)
        backdrop.Position = UDim2.fromOffset(0, 0)
        backdrop.ZIndex = 1
        backdrop.Visible = false
        backdrop.Parent = overlay or el.root
        el.backdrop = backdrop

        el.root.Name = "WinUI_ContentDialog"
        el.root.Parent = overlay or el.root
        el.root.ZIndex = 2
        el.root.Visible = false
        -- Center anchor so the entrance scale animation grows from the center;
        -- layoutDialog still records the top-left rect in el.x / el.y and
        -- positions the root through Core.applyAnimOffset.
        el.root.AnchorPoint = Vector2.new(0.5, 0.5)
        Anim.ensureUIScale(el)
        el._openAnim = nil
        el._smokeTarget = nil
        el._exitGhost = nil
        el._exitGhostTokens = nil
        el._exitBackdrop = nil
    end,
    radius = 8,
    borderThickness = 1,
    methods = {
        _ensureButtons = function(el)
            local p = el.props
            local defs = {
                { kind = "Primary", text = p.PrimaryButtonText },
                { kind = "Secondary", text = p.SecondaryButtonText },
                { kind = "Close", text = p.CloseButtonText },
            }
            local have = {}
            for _, d in ipairs(defs) do
                have[d.kind] = (d.text ~= nil and tostring(d.text) ~= "")
            end
            local accent = tostring(p.DefaultButton or "Primary"):lower()
            local target = nil
            if accent == "secondary" then target = "Secondary"
            elseif accent == "close" then target = "Close"
            elseif accent == "none" then target = nil
            else target = "Primary" end
            if target and not have[target] then
                target = nil
                if accent ~= "none" then
                    for _, k in ipairs({ "Primary", "Secondary", "Close" }) do
                        if have[k] then target = k; break end
                    end
                end
            end
            el._accentTarget = target
            for _, d in ipairs(defs) do
                local text = (d.text ~= nil) and tostring(d.text) or ""
                local btn = el._buttons[d.kind]
                if text ~= "" then
                    if not btn then
                        btn = Core.new(el.app, "Button", { Content = text, MinWidth = 96 })
                        if btn then
                            btn.parent = el
                            btn.root.Parent = el.host
                            btn.root.ZIndex = 12
                            btn._accentStyle = false
                            local kind = d.kind
                            Core.on(btn, "Click", function()
                                el:_onDialogButton(kind)
                            end)
                            el._buttons[d.kind] = btn
                        end
                    elseif btn.props.Content ~= text then
                        Core.setProp(btn, "Content", text, true)
                    end
                    if btn then
                        btn._accentStyle = (target == d.kind)
                        btn.def.apply(btn)
                        btn.root.Visible = true
                    end
                elseif btn then
                    btn.root.Visible = false
                end
            end
        end,
        _onDialogButton = function(el, kind)
            if not el.isOpen or el.destroyed then return end
            local args = { Cancel = false, Result = kind }
            Core.fire(el, kind .. "ButtonClick", args)
            if args.Cancel then return end
            if el.destroyed or not el.isOpen then return end
            local res = nil
            if kind == "Primary" then res = "Primary"
            elseif kind == "Secondary" then res = "Secondary" end
            el:Hide(res)
        end,
        -- Entrance transition: smoke layer fades in, dialog slides up 10 px
        -- (PopupThemeTransition offsets when declared and nonzero) and scales
        -- 0.94 -> 1.  Logical state flips immediately; the exit motion is a
        -- detached fade-out ghost started by Hide (see _startExitGhost).
        _playOpenAnimation = function(el)
            el:_cancelOpenAnimation()
            local app = el.app
            if not el.root or not Anim.enabled(app) then return end
            local dur = 0.2
            local style = Enum.EasingStyle.Cubic
            local dir = Enum.EasingDirection.Out
            local tokens = {}
            el._openAnim = tokens
            local function add(t) if t then tokens[#tokens + 1] = t end end
            local pdx, pdy = Core.transitionOffsets(el, "popup")
            if pdx == nil or (pdx == 0 and pdy == 0) then pdx, pdy = 0, 10 end
            if pdx ~= 0 then
                add(Anim.runChannel(app, el, "translationx", pdx, 0, { duration = dur, style = style, dir = dir }))
            end
            if pdy ~= 0 then
                add(Anim.runChannel(app, el, "translationy", pdy, 0, { duration = dur, style = style, dir = dir }))
            end
            add(Anim.runChannel(app, el, "scale", 0.94, 1, { duration = dur, style = style, dir = dir }))
            if el.backdrop then
                local target = el.backdrop.BackgroundTransparency
                el._smokeTarget = target
                if target < 0.999 then
                    el.backdrop.BackgroundTransparency = 1
                    add(Anim.tweenInstance(app, el.backdrop, { BackgroundTransparency = target },
                        dur, Enum.EasingStyle.Linear, dir, 0, function()
                            if el.backdrop then el.backdrop.BackgroundTransparency = target end
                        end))
                end
            end
            if #tokens == 0 then el._openAnim = nil end
        end,
        _cancelOpenAnimation = function(el)
            local tokens = el._openAnim
            el._openAnim = nil
            if tokens then
                for _, t in ipairs(tokens) do
                    if type(t) == "table" and t.Cancel then pcall(t.Cancel) end
                end
            end
            if not el.destroyed and el.root then
                el._animDX = 0
                el._animDY = 0
                Core.applyAnimOffset(el)
                if el._uiScale then el._uiScale.Scale = 1 end
            end
            if el.backdrop and el._smokeTarget ~= nil then
                pcall(function() el.backdrop.BackgroundTransparency = el._smokeTarget end)
            end
            el._smokeTarget = nil
        end,
        _cancelExitGhost = function(el)
            if el._exitGhostTokens then
                Core.cancelTokenList(el._exitGhostTokens)
                el._exitGhostTokens = nil
            end
            for _, key in ipairs({ "_exitGhost", "_exitBackdrop" }) do
                local g = el[key]
                el[key] = nil
                if g and g.Parent then pcall(function() g:Destroy() end) end
            end
        end,
        -- Exit transition: detached ghost of the dialog fades 1 -> 0, slides
        -- down 8 px and scales 1 -> 0.96; the smoke backdrop ghost fades out.
        _startExitGhost = function(el)
            local app = el.app
            if not Anim.exitEnabled(app) or el.destroyed or not el.root then return end
            local root = el.root
            local dur = 0.16
            local style = Enum.EasingStyle.Cubic
            local dir = Enum.EasingDirection.Out
            local tokens = {}
            el._exitGhostTokens = tokens
            local ghost = Anim.makeGhost(app, root, app.overlayLayer, 3)
            local bgGhost = nil
            if el.backdrop and el.backdrop.Visible then
                bgGhost = Anim.makeGhost(app, el.backdrop, app.overlayLayer, 1)
            end
            el._exitGhost = ghost
            el._exitBackdrop = bgGhost
            local function killGhosts()
                for _, key in ipairs({ "_exitGhost", "_exitBackdrop" }) do
                    local g = el[key]
                    if g and (g == ghost or g == bgGhost) then el[key] = nil end
                    if g and g.Parent then pcall(function() g:Destroy() end) end
                end
                if el._exitGhostTokens == tokens then el._exitGhostTokens = nil end
            end
            if ghost then
                local pos = ghost.Position
                local x, y = pos.X.Offset, pos.Y.Offset
                ghost.Visible = true
                local snap = Anim.snapshotTree(ghost)
                local fade = Anim.fadeTree(app, snap, 1, 0, dur, style, dir, 0, killGhosts, killGhosts)
                if fade then tokens[#tokens + 1] = fade end
                local mv = Anim.tweenInstance(app, ghost, { Position = UDim2.fromOffset(x, y + 8) }, dur, style, dir)
                if mv then tokens[#tokens + 1] = mv end
                local gs = ghost:FindFirstChild("AnimScale")
                if not gs then
                    gs = Instance.new("UIScale")
                    gs.Name = "AnimScale"
                    gs.Scale = 1
                    gs.Parent = ghost
                end
                local baseScale = gs.Scale or 1
                local sc = Anim.tweenInstance(app, gs, { Scale = baseScale * 0.96 }, dur, style, dir)
                if sc then tokens[#tokens + 1] = sc end
            else
                killGhosts()
                return
            end
            if bgGhost then
                local bgSnap = Anim.snapshotTree(bgGhost)
                local bgFade = Anim.fadeTree(app, bgSnap, 1, 0, dur, style, dir, 0, killGhosts, killGhosts)
                if bgFade then tokens[#tokens + 1] = bgFade end
            end
        end,
        Show = function(el)
            if el.destroyed or el.isOpen then return end
            local app = el.app
            if not app or app.destroyed then return end
            el:_cancelExitGhost()
            local opening = { Cancel = false }
            Core.fire(el, "Opening", opening)
            if opening.Cancel then return end
            Core.hideTooltip(nil)
            el.isOpen = true
            el.result = nil
            if app.RegisterDialog then app:RegisterDialog(el) end
            if el.backdrop then el.backdrop.Visible = true end
            el.root.Visible = true
            if el.def.apply then el.def.apply(el) end
            app:Relayout()
            el:_playOpenAnimation()
            Core.fire(el, "Opened")
        end,
        Hide = function(el, result)
            if not el.isOpen then return end
            local args = { Cancel = false, Result = result }
            Core.fire(el, "Closing", args)
            if args.Cancel then return end
            local app = el.app
            local useGhost = Anim.exitEnabled(app) and el.root ~= nil and el.root.Visible
            el:_cancelOpenAnimation()
            el:_cancelExitGhost()
            if useGhost then el:_startExitGhost() end
            el.isOpen = false
            el.result = result
            if el.backdrop then el.backdrop.Visible = false end
            if el.root then el.root.Visible = false end
            Core.fire(el, "Closed", result)
            if app and not app.destroyed and app.Relayout then app:Relayout() end
        end,
        layoutDialog = function(el, W, H)
            if not el.isOpen or not el.root then return end
            el:_ensureButtons()
            local p = el.props
            local pad = U.parseThickness(Types._h.token(el, "ContentDialogPadding", "24"), 24)
            local maxW = U.toNumber(Types._h.token(el, "ContentDialogMaxWidth", "548"), 548) or 548
            local minW = U.toNumber(Types._h.token(el, "ContentDialogMinWidth", "320"), 320) or 320
            local minH = U.toNumber(Types._h.token(el, "ContentDialogMinHeight", "184"), 184) or 184
            local maxH = U.toNumber(Types._h.token(el, "ContentDialogMaxHeight", "756"), 756) or 756
            local fullSize = U.toBool(p.FullSizeDesired, false)
            local padL, padT, padR, padB = pad.l, pad.t, pad.r, pad.b

            local title = tostring(p.Title or "")
            local contentEl = el.contentEl
            local bodyText = (contentEl == nil) and tostring(p.Content or "") or ""

            local btnList = {}
            local totalBtnsW = 0
            for _, kind in ipairs({ "Primary", "Secondary", "Close" }) do
                local btn = el._buttons[kind]
                if btn and not btn.destroyed and btn.root.Visible ~= false and tostring(btn.props.Content or "") ~= "" then
                    local ow = Core.measure(btn, 1000, 32)
                    local bw = math.max(96, math.ceil(ow))
                    btnList[#btnList + 1] = { btn = btn, w = bw }
                    totalBtnsW = totalBtnsW + bw
                end
            end
            if #btnList > 1 then totalBtnsW = totalBtnsW + 8 * (#btnList - 1) end

            local maxOuterW = math.min(maxW, math.max(0, W - 48))
            if maxOuterW < minW then maxOuterW = math.min(W, minW) end
            local minInnerW = math.max(0, minW - padL - padR)
            local maxInnerW = math.max(40, maxOuterW - padL - padR)

            local naturalInner = 0
            if title ~= "" then
                naturalInner = math.max(naturalInner, U.measureText(title, 20, "SemiBold", false, nil))
            end
            if bodyText ~= "" then
                local bw = U.measureText(bodyText, 14, "Regular", false, nil)
                naturalInner = math.max(naturalInner, math.min(bw, maxInnerW))
            elseif contentEl then
                local cw = Core.measure(contentEl, maxInnerW, INF)
                naturalInner = math.max(naturalInner, math.min(cw, maxInnerW))
            end
            if totalBtnsW > 0 then naturalInner = math.max(naturalInner, totalBtnsW) end
            local innerW = U.clamp(math.ceil(naturalInner), minInnerW, math.max(minInnerW, maxInnerW))
            if fullSize then innerW = math.max(0, W - padL - padR) end
            local dw = fullSize and W or math.min(W, innerW + padL + padR)
            dw = math.floor(dw)

            local titleH = 0
            if title ~= "" then
                local _, th = U.measureText(title, 20, "SemiBold", true, innerW)
                titleH = th
            end
            local bodyH = 0
            if bodyText ~= "" then
                local _, bh = U.measureText(bodyText, 14, "Regular", true, innerW)
                bodyH = bh
            elseif contentEl then
                local _, ch = Core.measure(contentEl, innerW, INF)
                bodyH = ch
            end
            local btnAreaH = (#btnList > 0) and (24 + 32) or 0
            local naturalH = padT + titleH + ((title ~= "") and 12 or 0) + bodyH + btnAreaH + padB
            local capH = math.min(maxH, math.max(0, H - 48))
            if capH < minH then capH = math.max(0, H) end
            local dh = U.clamp(naturalH, math.min(minH, capH), math.max(capH, 0))
            if fullSize then dh = H end
            dh = math.floor(dh)
            if dh > H then dh = math.floor(H) end

            local dx = math.floor((W - dw) / 2)
            local dy = math.floor((H - dh) / 2)
            el.absX, el.absY, el.w, el.h = dx, dy, dw, dh
            el.x, el.y = dx, dy
            Core.applyAnimOffset(el)
            el.root.Size = UDim2.fromOffset(dw, dh)

            local y = padT
            if title ~= "" then
                el.titleLabel.Visible = true
                el.titleLabel.Position = UDim2.fromOffset(math.floor(padL), math.floor(y))
                el.titleLabel.Size = UDim2.fromOffset(innerW, titleH)
                y = y + titleH + 12
            else
                el.titleLabel.Visible = false
            end
            if bodyText ~= "" then
                el.contentLabel.Visible = true
                el.contentLabel.Position = UDim2.fromOffset(math.floor(padL), math.floor(y))
                el.contentLabel.Size = UDim2.fromOffset(innerW, bodyH)
            else
                el.contentLabel.Visible = false
            end
            if contentEl and not contentEl.destroyed then
                local _, ch = Core.measure(contentEl, innerW, INF)
                Core.arrange(contentEl, math.floor(padL), math.floor(y), innerW, ch)
            end

            local btnY = math.floor(dh - padB - 32)
            local bx = math.floor(dw - padR - totalBtnsW)
            if bx < padL then bx = math.floor(padL) end
            for _, e in ipairs(btnList) do
                Core.arrange(e.btn, bx, btnY, e.w, 32)
                bx = bx + e.w + 8
            end
            el._layoutW, el._layoutH = dw, dh
        end,
    },
    destroy = function(el)
        pcall(function() el:_cancelExitGhost() end)
        pcall(function() el:_cancelOpenAnimation() end)
        if el.backdrop then pcall(function() el.backdrop:Destroy() end); el.backdrop = nil end
        local app = el.app
        if app and app.dialogs then
            for i = #app.dialogs, 1, -1 do
                if app.dialogs[i] == el then table.remove(app.dialogs, i) end
            end
        end
    end,
    get = function(el, name)
        if name == "IsOpen" then return el.isOpen == true end
        if name == "Result" then return el.result end
        return nil
    end,
    measure = function(el, availW, availH) return 0, 0 end,
    arrange = function(el, w, h) end,
    apply = function(el)
        local p = el.props
        local bgSpec = Types._h.pick(el, { "ContentDialogBackground" }, "@SolidBackgroundFillColorBaseBrush")
        local brSpec = Types._h.pick(el, { "ContentDialogBorderBrush" }, "@SurfaceStrokeColorDefaultBrush")
        Core.applyBox(el, bgSpec, brSpec, 8, 1)

        local fgSpec = Types._h.pick(el, { "ContentDialogForeground" }, "@TextFillColorPrimaryBrush")
        local title = tostring(p.Title or "")
        el.titleLabel.Visible = title ~= ""
        if title ~= "" then
            Core.setLabel(el, el.titleLabel, title, 20, "SemiBold", fgSpec, "@TextFillColorPrimaryBrush")
            el.titleLabel.TextWrapped = true
            el.titleLabel.TextXAlignment = Enum.TextXAlignment.Left
            el.titleLabel.TextYAlignment = Enum.TextYAlignment.Top
        end
        local contentEl = el.contentEl
        local bodyText = (contentEl == nil) and tostring(p.Content or "") or ""
        el.contentLabel.Visible = bodyText ~= ""
        if bodyText ~= "" then
            Core.setLabel(el, el.contentLabel, bodyText, 14, "Regular", fgSpec, "@TextFillColorPrimaryBrush")
            el.contentLabel.TextWrapped = true
            el.contentLabel.TextXAlignment = Enum.TextXAlignment.Left
            el.contentLabel.TextYAlignment = Enum.TextYAlignment.Top
        end

        el:_ensureButtons()

        local smokeC, smokeA = Core.brush(el,
            Types._h.pick(el, { "ContentDialogSmokeFill" }, "@SmokeFillColorDefaultBrush"),
            "@SmokeFillColorDefaultBrush")
        if el.backdrop then
            if smokeC and (smokeA or 1) > 0 then
                el.backdrop.BackgroundColor3 = smokeC
                el.backdrop.BackgroundTransparency = 1 - U.clamp(smokeA, 0, 1)
            else
                el.backdrop.BackgroundTransparency = 1
            end
        end
    end,
}


--==========================================================================
-- Loader : XAML -> WinUI element tree
--==========================================================================

Loader.NOSET = { __winuiNoset = true }

Loader.EVENTS = {}
Loader._eventLower = {}
do
    local names = {
        "Click", "DoubleTapped", "Tapped", "PointerPressed", "PointerReleased",
        "PointerEntered", "PointerExited", "PointerMoved", "PointerWheelChanged",
        "GotFocus", "LostFocus", "KeyDown", "KeyUp", "CharacterReceived",
        "TextChanged", "SelectionChanged", "SelectionChanging",
        "TextCompositionStarted", "TextCompositionEnded", "Paste", "Copy", "Cut",
        "ContextRequested", "ContextCanceled", "BeforeTextChanging", "AfterTextChanging",
        "Checked", "Unchecked", "Indeterminate", "Toggled",
        "ValueChanged", "ThumbToolTipValueChanged",
        "Loaded", "Unloaded", "SizeChanged", "ActualThemeChanged", "LayoutUpdated",
        "DataContextChanged", "ItemClick", "ItemInvoked", "ContainerContentChanging",
        "DragItemsStarting", "DragItemsCompleted", "DropDownOpened", "DropDownClosed",
        "CloseButtonClick", "PrimaryButtonClick", "SecondaryButtonClick",
        "Opening", "Opened", "Closing", "Closed",
        "PaneOpening", "PaneOpened", "PaneClosing", "PaneClosed",
        "BackRequested", "DisplayModeChanged", "Expanding", "Collapsed",
        "Scroll", "ViewChanged", "AnchorRequested", "NavigationStarting", "NavigationCompleted",
        "ImageOpened", "ImageFailed", "MediaOpened", "MediaEnded", "MediaFailed",
        "ManipulationStarted", "ManipulationDelta", "ManipulationCompleted",
        "DragStarting", "DropCompleted", "GettingFocus", "LosingFocus",
        "NoFocusCandidateFound", "ProcessKeyboardAccelerators", "BackInvoked",
        "TabCloseRequested", "AddTabButtonClick", "TextCompositionChanged",
        "PasswordChanged", "PasswordChanging", "DateChanged", "TimeChanged",
    }
    for _, n in ipairs(names) do
        Loader.EVENTS[n] = n
        Loader._eventLower[n:lower()] = n
    end
end

Loader.INLINE = {
    Run = true, Span = true, Bold = true, Italic = true, Underline = true,
    Hyperlink = true, LineBreak = true,
}

Loader.IGNORE_PROPS = {
    VisualStateGroups = true, Triggers = true, Interactions = true,
    RenderTransform = true, CompositeTransform = true, Projection = true,
    ContextFlyout = true, Flyout = true, KeyboardAccelerators = true,
    ChildrenTransitions = true, ContentTransitions = true,
    ItemContainerTransitions = true, XamlTransitions = true,
    HeaderTemplate = true, ContentTemplate = true, ItemTemplate = true,
    ContextMenu = true, DataContext = true, CompositeTransform3D = true,
    ThemeTransitions = true, Resources = true,
}

Loader.TYPO = {
    CaptionTextBlockStyle = { FontSize = 12, FontWeight = "Regular" },
    BodyTextBlockStyle = { FontSize = 14, FontWeight = "Regular" },
    BaseTextBlockStyle = { FontSize = 14, FontWeight = "Regular" },
    BodyStrongTextBlockStyle = { FontSize = 14, FontWeight = "SemiBold" },
    SubtitleTextBlockStyle = { FontSize = 20, FontWeight = "SemiBold" },
    TitleTextBlockStyle = { FontSize = 28, FontWeight = "SemiBold" },
    TitleLargeTextBlockStyle = { FontSize = 40, FontWeight = "SemiBold" },
    DisplayTextBlockStyle = { FontSize = 68, FontWeight = "Bold" },
    HeaderTextBlockStyle = { FontSize = 46, FontWeight = "Light" },
    SubheaderTextBlockStyle = { FontSize = 34, FontWeight = "Light" },
    DefaultTextBlockStyle = { FontSize = 14, FontWeight = "Regular" },
}

function Loader.attrOf(node, name)
    if not node or not node.attrs then return nil end
    local lower = name:lower()
    for _, a in ipairs(node.attrs) do
        if a.name:lower() == lower then return a.value, a.name end
    end
    return nil
end

function Loader.xKeyOf(node)
    local v = Loader.attrOf(node, "x:key")
    if v == nil then v = Loader.attrOf(node, "Key") end
    return v
end

function Loader.defaultScope()
    return { resources = {}, parentScope = nil }
end

function Loader.findResource(scope, app, key)
    if key == nil then return nil end
    local cur = scope
    while cur do
        local r = cur.resources
        if r and r[key] ~= nil then return r[key] end
        cur = cur.parentScope
    end
    if app and app.resources and app.resources[key] ~= nil then
        return app.resources[key]
    end
    return nil
end

function Loader.resolveTokenRef(app, key)
    if key == nil then return nil end
    if Theme.ACCENT_ROLE_KEYS[key] then return "@" .. key end
    if app and app.TokenRaw and app:TokenRaw(key) ~= nil then return "@" .. key end
    return nil
end

-- Resolve a literal attribute inside a resource / style setter.  Markup
-- extensions StaticResource/ThemeResource are followed; other markup is left
-- untouched (returns raw).
function Loader.resolveLiteral(app, raw, scope)
    if type(raw) ~= "string" then return raw end
    local s = U.trim(raw)
    if s:sub(1, 1) ~= "{" then return raw end
    local me = Xaml.parseMarkup(raw)
    if type(me) == "string" then return me end
    if type(me) ~= "table" or not me.__me then return raw end
    local n = tostring(me.name or ""):lower()
    if n == "staticresource" or n == "themeresource" then
        local key = (me.pos and me.pos[1]) or (me.named and (me.named.Key or me.named.key))
        if type(key) == "table" or key == nil then return raw end
        key = tostring(key)
        local v = Loader.findResource(scope, app, key)
        if v ~= nil then return v end
        local ref = Loader.resolveTokenRef(app, key)
        if ref then return ref end
        app:Warn("resource:" .. key, "Unknown resource: " .. key)
        return raw
    elseif n == "null" or n == "x:null" then
        return nil
    end
    return raw
end

-- Resolve a markup extension used as an attribute value on an element.
-- Returns the value to assign, or Loader.NOSET when the markup was consumed
-- without a property assignment (bindings, x:Null, unsupported).
function Loader.resolveMarkup(app, el, propName, me, scope)
    local n = tostring(me.name or ""):lower()
    local pos = me.pos or {}
    local named = me.named or {}
    if n == "staticresource" or n == "themeresource" then
        local key = pos[1]
        if key == nil then key = named.Key or named.key or named.ResourceKey end
        if type(key) == "table" or key == nil then
            app:Warn("markup:" .. n, "Malformed " .. tostring(me.name) .. " markup extension")
            return Loader.NOSET
        end
        key = tostring(key)
        local v = Loader.findResource(scope, app, key)
        if v ~= nil then return v end
        local ref = Loader.resolveTokenRef(app, key)
        if ref then return ref end
        app:Warn("resource:" .. key, "Unknown resource: " .. key)
        return Loader.NOSET
    elseif n == "binding" or n == "bind" then
        if el then Core.setBinding(el, propName, me) end
        return Loader.NOSET
    elseif n == "null" or n == "x:null" then
        return Loader.NOSET
    elseif n == "templatebinding" or n == "templates" or n == "relativesource" or n == "custom" then
        app:Warn("markup:" .. n, "Unsupported markup extension: " .. tostring(me.name))
        return Loader.NOSET
    end
    app:Warn("markup:" .. n, "Unsupported markup extension: " .. tostring(me.name))
    return Loader.NOSET
end

-- ---- animation / visual state / transition parsing ------------------------

Loader.EASE_STYLES = {
    quadratic = Enum.EasingStyle.Quad,
    cubic = Enum.EasingStyle.Cubic,
    quartic = Enum.EasingStyle.Quart,
    quintic = Enum.EasingStyle.Quint,
    sine = Enum.EasingStyle.Sine,
    circle = Enum.EasingStyle.Circular,
    circular = Enum.EasingStyle.Circular,
    back = Enum.EasingStyle.Back,
    bounce = Enum.EasingStyle.Bounce,
    elastic = Enum.EasingStyle.Elastic,
    exponential = Enum.EasingStyle.Exponential,
    power = Enum.EasingStyle.Quad,
    linear = Enum.EasingStyle.Linear,
}

function Loader.easingModeDir(mode)
    local s = tostring(mode or "EaseOut"):lower()
    if s == "easein" or s == "in" then return Enum.EasingDirection.In end
    if s == "easeinout" or s == "inout" then return Enum.EasingDirection.InOut end
    return Enum.EasingDirection.Out
end

function Loader.styleFromEaseTag(tag, modeAttr)
    local base = tostring(tag or ""):gsub("Ease$", ""):lower()
    local style = Loader.EASE_STYLES[base] or Enum.EasingStyle.Quad
    return style, Loader.easingModeDir(modeAttr)
end

-- Read a child <Something.EasingFunction><CubicEase EasingMode="EaseOut"/></...>
function Loader.parseEasingFunction(node)
    if not node or not node.children then return nil, nil end
    for _, ch in ipairs(node.children or {}) do
        if ch.tag then
            if ch.tag:find("EasingFunction$") or ch.tag == "EasingFunction" then
                local easeNode = nil
                for _, sub in ipairs(ch.children or {}) do
                    if sub.tag then easeNode = sub; break end
                end
                if easeNode then
                    return Loader.styleFromEaseTag(easeNode.tag, easeNode.attrMap and easeNode.attrMap["EasingMode"])
                end
            elseif ch.tag:match("Ease$") then
                return Loader.styleFromEaseTag(ch.tag, ch.attrMap and ch.attrMap["EasingMode"])
            end
        end
    end
    return nil, nil
end

-- Approximate a XAML KeySpline (cubic bezier x1,y1,x2,y2) with a Roblox
-- EasingStyle / EasingDirection pair.
function Loader.parseKeySpline(node, attrVal)
    local pts = attrVal
    if not pts then
        for _, ch in ipairs(node.children or {}) do
            if ch.tag and ch.tag:find("KeySpline", 1, true) then
                local ksn = ch
                for _, sub in ipairs(ch.children or {}) do
                    if sub.tag == "KeySpline" then ksn = sub; break end
                end
                local cp1 = ksn.attrMap and (ksn.attrMap["ControlPoint1"] or ksn.attrMap["ControlPoint"])
                local cp2 = ksn.attrMap and ksn.attrMap["ControlPoint2"]
                if cp1 and cp2 then pts = tostring(cp1) .. "," .. tostring(cp2) end
                break
            end
        end
    end
    if not pts then return Enum.EasingStyle.Sine, Enum.EasingDirection.InOut end
    local nums = {}
    for n in tostring(pts):gmatch("%-?[%d%.]+") do
        nums[#nums + 1] = tonumber(n)
    end
    if #nums < 4 then return Enum.EasingStyle.Sine, Enum.EasingDirection.InOut end
    local y1, y2 = nums[2], nums[4]
    if y1 <= 0.3 and y2 >= 0.7 then return Enum.EasingStyle.Cubic, Enum.EasingDirection.Out end
    if y1 >= 0.7 and y2 <= 0.3 then return Enum.EasingStyle.Cubic, Enum.EasingDirection.In end
    if y1 > 0.55 and y2 > 0.55 then return Enum.EasingStyle.Sine, Enum.EasingDirection.In end
    if y1 < 0.45 and y2 < 0.45 then return Enum.EasingStyle.Sine, Enum.EasingDirection.Out end
    return Enum.EasingStyle.Sine, Enum.EasingDirection.InOut
end

-- Parse a XAML KeySpline into its four cubic-bezier control point values
-- { x1, y1, x2, y2 } for the exact per-frame spline driver.
function Loader.parseKeySplinePoints(node, attrVal)
    local pts = attrVal
    if not pts then
        for _, ch in ipairs(node and node.children or {}) do
            if ch.tag and ch.tag:find("KeySpline", 1, true) then
                local ksn = ch
                for _, sub in ipairs(ch.children or {}) do
                    if sub.tag == "KeySpline" then ksn = sub; break end
                end
                local cp1 = ksn.attrMap and (ksn.attrMap["ControlPoint1"] or ksn.attrMap["ControlPoint"])
                local cp2 = ksn.attrMap and ksn.attrMap["ControlPoint2"]
                if cp1 and cp2 then pts = tostring(cp1) .. "," .. tostring(cp2) end
                break
            end
        end
    end
    if not pts then return nil end
    local nums = {}
    for n in tostring(pts):gmatch("%-?[%d%.]+") do
        nums[#nums + 1] = tonumber(n)
    end
    if #nums < 4 then return nil end
    return { x1 = nums[1], y1 = nums[2], x2 = nums[3], y2 = nums[4] }
end

-- Parse a <RadialGradientBrush> node into a radial brush spec:
--   Center / GradientOrigin (Points, default 0.5,0.5), RadiusX / RadiusY
--   (default 0.5), MappingMode (RelativeToBoundingBox | Absolute),
--   SpreadMethod (Pad | Reflect | Repeat), and GradientStop children (direct
--   or wrapped in <RadialGradientBrush.GradientStops>).  Stop colors go
--   through Loader.resolveLiteral so {ThemeResource ...} becomes a live
--   "@Token" string while hex / named colors stay as written.
function Loader.parseRadialBrushNode(app, node, scope)
    if not node then return nil end
    local function num(name, default)
        local raw = Loader.attrOf(node, name)
        if raw == nil then return default end
        local v = U.toNumber(raw, nil)
        if v == nil then return default end
        return v
    end
    local function point(name, default)
        local raw = Loader.attrOf(node, name)
        if raw == nil then return { x = default, y = default } end
        local pt = Anim.parsePoint(raw)
        if not pt then return { x = default, y = default } end
        return pt
    end
    local mapping = tostring(Loader.attrOf(node, "MappingMode") or "RelativeToBoundingBox"):lower()
    if mapping ~= "absolute" then mapping = "relativetoboundingbox" end
    local spread = tostring(Loader.attrOf(node, "SpreadMethod") or "Pad"):lower()
    local stops = {}
    local function addStop(stop)
        if not stop or not stop.tag or stop.tag ~= "GradientStop" then return end
        local offset = U.toNumber(Loader.attrOf(stop, "Offset"), 0) or 0
        if offset < 0 then offset = 0 elseif offset > 1 then offset = 1 end
        local rawColor = Loader.attrOf(stop, "Color")
        local color = nil
        if rawColor ~= nil then color = Loader.resolveLiteral(app, rawColor, scope) end
        stops[#stops + 1] = { offset = offset, color = color, order = #stops + 1 }
    end
    for _, ch in ipairs(node.children or {}) do
        local tag = ch.tag
        if tag == "GradientStop" then
            addStop(ch)
        elseif tag == "RadialGradientBrush.GradientStops" or tag == "GradientStops" then
            for _, sub in ipairs(ch.children or {}) do addStop(sub) end
        end
    end
    table.sort(stops, function(a, b)
        if a.offset == b.offset then return a.order < b.order end
        return a.offset < b.offset
    end)
    for _, s in ipairs(stops) do s.order = nil end
    return {
        __brush = "radial",
        kind = "radial",
        center = point("Center", 0.5),
        origin = point("GradientOrigin", 0.5),
        radiusX = num("RadiusX", 0.5),
        radiusY = num("RadiusY", 0.5),
        mappingMode = mapping,
        spreadMethod = spread,
        stops = stops,
    }
end

-- Parse an <EllipseGeometry> node (Center, RadiusX, RadiusY, x:Name / Name)
-- into a shared geometry object.  Center may also be given as an
-- <EllipseGeometry.Center> text property element.
function Loader.parseGeometryNode(app, node, scope)
    if not node or node.tag ~= "EllipseGeometry" then return nil end
    local rawCenter = Loader.attrOf(node, "Center")
    if rawCenter == nil then
        for _, ch in ipairs(node.children or {}) do
            if ch.tag == "EllipseGeometry.Center" then
                rawCenter = Xaml.textOf(ch)
                if rawCenter ~= nil then break end
            end
        end
    end
    local center = nil
    if rawCenter ~= nil then center = Anim.parsePoint(rawCenter) end
    if not center then center = { x = 0, y = 0 } end
    local rx = U.toNumber(Loader.attrOf(node, "RadiusX"), 0) or 0
    local ry = U.toNumber(Loader.attrOf(node, "RadiusY"), 0) or 0
    local name = Loader.attrOf(node, "x:Name") or Loader.attrOf(node, "Name")
    if name ~= nil and name == "" then name = nil end
    return Core.newGeometry(app, "EllipseGeometry", center, rx, ry, name and tostring(name) or nil)
end

-- Resolve the object value carried by an ObjectAnimationUsingKeyFrames
-- keyframe: a Value attribute, a <...Value> property element containing a
-- typed element (Visibility / x:String / x:Boolean / x:Double / brush /
-- geometry), or plain text inside the property element.
function Loader.parseObjectValue(app, node, scope)
    local raw = Loader.attrOf(node, "Value")
    if raw ~= nil then
        return Loader.resolveLiteral(app, raw, scope)
    end
    for _, ch in ipairs(node.children or {}) do
        local tag = ch.tag
        if tag and (tag == "DiscreteObjectKeyFrame.Value" or tag:match("ObjectKeyFrame%.Value$")) then
            local valNode, textVal = nil, nil
            for _, sub in ipairs(ch.children or {}) do
                if sub.tag then valNode = sub; break end
                if sub.text and sub.text:match("%S") and not textVal then textVal = sub.text end
            end
            if valNode then
                local vtag = valNode.tag
                if vtag == "SolidColorBrush" or vtag == "Color" then
                    local c = Loader.attrOf(valNode, "Color") or Xaml.textOf(valNode) or Loader.attrOf(valNode, "Value")
                    if c ~= nil then return Loader.resolveLiteral(app, c, scope) end
                    return nil
                end
                if vtag == "RadialGradientBrush" then
                    return Loader.parseRadialBrushNode(app, valNode, scope)
                end
                if vtag == "EllipseGeometry" then
                    return Loader.parseGeometryNode(app, valNode, scope)
                end
                local rawV = Xaml.textOf(valNode) or Loader.attrOf(valNode, "Value") or Loader.attrOf(valNode, "Color")
                if rawV == nil then return nil end
                if vtag == "Boolean" then return U.toBool(rawV, false) end
                if vtag == "Double" or vtag == "Single" or vtag == "Int32" then
                    return U.toNumber(rawV, nil)
                end
                return Loader.resolveLiteral(app, rawV, scope)
            end
            if textVal ~= nil then return Loader.resolveLiteral(app, textVal, scope) end
            local tv = Xaml.textOf(ch)
            if tv ~= nil then return Loader.resolveLiteral(app, tv, scope) end
        end
    end
    return nil
end

-- Parse keyframes inside a *UsingKeyFrames animation.  KeyTime may be a
-- time string, "Uniform" or "Paced"; missing / Uniform times are distributed
-- evenly.  When every keyframe is Paced its time stays nil and the runtime
-- driver weights each segment by value distance.  isObject parses discrete
-- object values and isPoint parses x,y Point values instead of numbers/colors.
function Loader.parseKeyFrames(app, node, scope, isColor, totalDuration, isObject, isPoint)
    local list = {}
    local duration = Anim.parseDuration(Loader.attrOf(node, "Duration"), totalDuration or 0.3)
    for _, ch in ipairs(node.children or {}) do
        local tag = ch.tag
        if tag and tag:match("KeyFrame$") then
            local kindWord = tag:gsub("KeyFrame$", ""):lower()
            local discrete = kindWord:find("^discrete", 1) ~= nil
            local easing = kindWord:find("^easing", 1) ~= nil
            local spline = kindWord:find("^spline", 1) ~= nil
            local rawVal = Loader.attrOf(ch, "Value")
            local val
            if isObject then
                val = Loader.parseObjectValue(app, ch, scope)
            elseif isPoint then
                local raw = rawVal
                if raw ~= nil then raw = Loader.resolveLiteral(app, raw, scope) end
                val = Anim.parsePoint(raw)
            elseif isColor then
                val = (rawVal ~= nil) and Loader.resolveLiteral(app, rawVal, scope) or nil
            else
                val = U.toNumber(rawVal, nil)
            end
            local style, dir, splinePts
            if easing then
                style, dir = Loader.parseEasingFunction(ch)
                if not style then style = Enum.EasingStyle.Quad end
            elseif spline then
                style, dir = Loader.parseKeySpline(ch, Loader.attrOf(ch, "KeySpline"))
                splinePts = Loader.parseKeySplinePoints(ch, Loader.attrOf(ch, "KeySpline"))
            end
            local kt = Loader.attrOf(ch, "KeyTime")
            if kt == nil then
                for _, sub in ipairs(ch.children or {}) do
                    if sub.tag and sub.tag:match("KeyTime$") then
                        kt = Xaml.textOf(sub)
                        if kt ~= nil then break end
                    end
                end
            end
            local time = nil
            local paced = false
            if kt ~= nil then
                local kl = tostring(kt):lower()
                if kl == "paced" then paced = true
                elseif kl ~= "uniform" then
                    time = Anim.parseDuration(kt, nil)
                end
            end
            if val ~= nil then
                list[#list + 1] = { value = val, time = time, paced = paced, discrete = discrete, style = style, dir = dir, spline = splinePts }
            end
        end
    end
    local allPaced = (not isObject) and #list > 0
    for _, kf in ipairs(list) do
        if not kf.paced then allPaced = false; break end
    end
    if allPaced then
        for _, kf in ipairs(list) do
            kf.paced = nil
            kf.pacing = "paced"
        end
    else
        for _, kf in ipairs(list) do kf.paced = nil end
        local prevT = 0
        local i = 1
        while i <= #list do
            if list[i].time ~= nil then
                prevT = list[i].time
                i = i + 1
            else
                local k = i
                while k <= #list and list[k].time == nil do k = k + 1 end
                local count = k - i
                local hasNextExplicit = (k <= #list and list[k].time ~= nil)
                local nextT = hasNextExplicit and list[k].time or duration
                for j = 0, count - 1 do
                    local f
                    if hasNextExplicit then
                        f = (j + 1) / (count + 1)
                    else
                        f = (j + 1) / count
                    end
                    list[i + j].time = prevT + (nextT - prevT) * f
                end
                if hasNextExplicit then prevT = nextT end
                i = k
            end
        end
    end
    return list, duration
end

-- Parse the animation children of a Storyboard element into plain specs.
function Loader.parseStoryboardAnimations(app, sbNode, scope, key)
    local anims = {}
    if not sbNode or not sbNode.children then return anims end
    for _, sub in ipairs(sbNode.children or {}) do
        local st = sub.tag
        if st then
            local function attr(name)
                local v = Loader.attrOf(sub, name)
                if v == nil and sub.attrMap then v = sub.attrMap[name] end
                return v
            end
            local function pointAttr(name)
                local raw = attr(name)
                if raw == nil then return nil end
                return Anim.parsePoint(Loader.resolveLiteral(app, raw, scope))
            end
            local targetName = attr("Storyboard.TargetName") or attr("TargetName")
            local targetProp = attr("Storyboard.TargetProperty") or attr("TargetProperty")
            local rep = Anim.parseRepeatSpec(attr("RepeatBehavior"))
            if st == "DoubleAnimation" or st == "SingleAnimation" then
                anims[#anims + 1] = {
                    kind = "double",
                    targetName = targetName,
                    targetProperty = targetProp or "Opacity",
                    from = U.toNumber(attr("From"), nil),
                    to = U.toNumber(attr("To"), nil),
                    by = U.toNumber(attr("By"), nil),
                    duration = Anim.parseDuration(attr("Duration"), 0.3),
                    beginTime = Anim.parseDuration(attr("BeginTime"), 0),
                    autoReverse = U.toBool(attr("AutoReverse"), false),
                    repeatCount = rep.count,
                    repeatDuration = rep.duration,
                }
            elseif st == "ColorAnimation" then
                local fromRaw, toRaw = attr("From"), attr("To")
                anims[#anims + 1] = {
                    kind = "color",
                    targetName = targetName,
                    targetProperty = targetProp or "Background",
                    from = (fromRaw ~= nil) and Loader.resolveLiteral(app, fromRaw, scope) or nil,
                    to = (toRaw ~= nil) and Loader.resolveLiteral(app, toRaw, scope) or nil,
                    duration = Anim.parseDuration(attr("Duration"), 0.3),
                    beginTime = Anim.parseDuration(attr("BeginTime"), 0),
                    autoReverse = U.toBool(attr("AutoReverse"), false),
                    repeatCount = rep.count,
                    repeatDuration = rep.duration,
                }
            elseif st == "DoubleAnimationUsingKeyFrames" or st == "SingleAnimationUsingKeyFrames"
                or st == "ColorAnimationUsingKeyFrames" then
                local isColor = (st == "ColorAnimationUsingKeyFrames")
                local dur = Anim.parseDuration(attr("Duration"), 0.3)
                local kfs, kdur = Loader.parseKeyFrames(app, sub, scope, isColor, dur)
                anims[#anims + 1] = {
                    kind = isColor and "colorKeyframes" or "doubleKeyframes",
                    targetName = targetName,
                    targetProperty = targetProp or (isColor and "Background" or "Opacity"),
                    keyframes = kfs,
                    duration = kdur,
                    beginTime = Anim.parseDuration(attr("BeginTime"), 0),
                    autoReverse = U.toBool(attr("AutoReverse"), false),
                    repeatCount = rep.count,
                    repeatDuration = rep.duration,
                }
            elseif st == "ObjectAnimationUsingKeyFrames" then
                local dur = Anim.parseDuration(attr("Duration"), 0.3)
                local kfs, kdur = Loader.parseKeyFrames(app, sub, scope, false, dur, true)
                if #kfs > 0 then
                    anims[#anims + 1] = {
                        kind = "objectKeyframes",
                        targetName = targetName,
                        targetProperty = targetProp,
                        keyframes = kfs,
                        duration = kdur,
                        beginTime = Anim.parseDuration(attr("BeginTime"), 0),
                        autoReverse = U.toBool(attr("AutoReverse"), false),
                        repeatCount = rep.count,
                    repeatDuration = rep.duration,
                    }
                end
            elseif st == "PointAnimation" then
                anims[#anims + 1] = {
                    kind = "point",
                    targetName = targetName,
                    targetProperty = targetProp or "Translation",
                    from = pointAttr("From"),
                    to = pointAttr("To"),
                    by = pointAttr("By"),
                    duration = Anim.parseDuration(attr("Duration"), 0.3),
                    beginTime = Anim.parseDuration(attr("BeginTime"), 0),
                    autoReverse = U.toBool(attr("AutoReverse"), false),
                    repeatCount = rep.count,
                    repeatDuration = rep.duration,
                }
            elseif st == "PointAnimationUsingKeyFrames" then
                local dur = Anim.parseDuration(attr("Duration"), 0.3)
                local kfs, kdur = Loader.parseKeyFrames(app, sub, scope, false, dur, false, true)
                anims[#anims + 1] = {
                    kind = "pointKeyframes",
                    targetName = targetName,
                    targetProperty = targetProp or "Translation",
                    keyframes = kfs,
                    duration = kdur,
                    beginTime = Anim.parseDuration(attr("BeginTime"), 0),
                    autoReverse = U.toBool(attr("AutoReverse"), false),
                    repeatCount = rep.count,
                    repeatDuration = rep.duration,
                }
            end
        end
    end
    return anims
end

-- Parse <VisualStateManager.VisualStateGroups> into el._vsm.
function Loader.parseVisualStateManager(app, el, ch, scope)
    local vsm = el._vsm or { groups = {} }
    el._vsm = vsm
    local function addGroupNode(gNode)
        if not gNode or not gNode.tag then return end
        local gname = Loader.attrOf(gNode, "x:Name") or Loader.attrOf(gNode, "Name") or ("Group" .. tostring(#vsm.groups + 1))
        local group = { name = gname, states = {}, order = {}, transitions = {} }
        local function parseSettersNode(setNode)
            local state = setNode._state
            for _, setter in ipairs(setNode.children or {}) do
                if setter.tag == "Setter" then
                    local target = Loader.attrOf(setter, "Target")
                    local prop = Loader.attrOf(setter, "Property")
                    local valueRaw = Loader.attrOf(setter, "Value")
                    if valueRaw == nil then valueRaw = Xaml.textOf(setter) end
                    local tname, pname = nil, prop
                    if target then
                        local ts = tostring(target)
                        -- Accept Name.Property, Name.(Owner.Property) and
                        -- Name.(Owner.Property).(Owner2.Property2) paths.
                        local tn, pn = ts:match("^([^%(]+)%.%([^%.%(]+%.([^%)%(]+)%)$")
                        if not tn then
                            tn, pn = ts:match("^([^%(]+)%.([^%.%(%)]+)$")
                        end
                        if not tn then
                            local head, last = ts:match("^(.-)%([^%(]+%.([^%)%(]+)%)$")
                            if head and head ~= "" then
                                tn = head:match("^([^%.%(]+)") or (head:gsub("%.$", ""))
                                pn = last
                            end
                        end
                        if tn then tname = tn; pname = pn else tname = ts end
                    end
                    if pname then
                        local value = Loader.resolveLiteral(app, valueRaw, scope)
                        state.setters[#state.setters + 1] = { target = tname, prop = pname, value = value }
                    end
                end
            end
        end
        local function parseState(sNode)
            local sname = Loader.attrOf(sNode, "x:Name") or Loader.attrOf(sNode, "Name")
            if not sname then return end
            local state = { name = tonumber(sname) and ("State" .. tostring(sname)) or sname, setters = {}, storyboard = nil }
            local skey = "vsm:" .. sname
            for _, sub in ipairs(sNode.children or {}) do
                local tag = sub.tag
                if tag == "VisualState.Setters" or tag == "SetterCollection" or tag == "Setters" then
                    sub._state = state
                    parseSettersNode(sub)
                    sub._state = nil
                elseif tag == "VisualState.Storyboard" then
                    for _, s2 in ipairs(sub.children or {}) do
                        if s2.tag == "Storyboard" then
                            state.storyboard = { __storyboard = true, key = skey, animations = Loader.parseStoryboardAnimations(app, s2, scope, skey) }
                            break
                        end
                    end
                elseif tag == "Storyboard" then
                    state.storyboard = { __storyboard = true, key = skey, animations = Loader.parseStoryboardAnimations(app, sub, scope, skey) }
                elseif tag == "Setter" then
                    parseSettersNode({ _state = state, children = { sub } })
                end
            end
            if group.states[state.name] == nil then group.order[#group.order + 1] = state.name end
            group.states[state.name] = state
        end
        local function parseTransition(tv)
            if not tv or tv.tag ~= "VisualTransition" then return end
            local from = Loader.attrOf(tv, "From")
            local to = Loader.attrOf(tv, "To")
            local genDur = Anim.parseDuration(Loader.attrOf(tv, "GeneratedDuration"), 0)
            local style, dir = Loader.parseEasingFunction(tv)
            local sb = nil
            for _, tc in ipairs(tv.children or {}) do
                if tc.tag == "Storyboard" then
                    local tkey = "transition:" .. tostring(from) .. "->" .. tostring(to)
                    sb = { __storyboard = true, key = tkey, animations = Loader.parseStoryboardAnimations(app, tc, scope, tkey) }
                elseif tc.tag == "VisualTransition.Storyboard" then
                    for _, tc2 in ipairs(tc.children or {}) do
                        if tc2.tag == "Storyboard" then
                            local tkey = "transition:" .. tostring(from) .. "->" .. tostring(to)
                            sb = { __storyboard = true, key = tkey, animations = Loader.parseStoryboardAnimations(app, tc2, scope, tkey) }
                        end
                    end
                end
            end
            group.transitions[#group.transitions + 1] = {
                from = (from ~= nil and from ~= "") and tostring(from) or nil,
                to = (to ~= nil and to ~= "") and tostring(to) or nil,
                duration = genDur, style = style, dir = dir, storyboard = sb,
            }
        end
        for _, sub in ipairs(gNode.children or {}) do
            local tag = sub.tag
            if tag == "VisualStateGroup.Transitions" or tag == "Transitions" then
                for _, tv in ipairs(sub.children or {}) do parseTransition(tv) end
            elseif tag == "VisualTransition" then
                parseTransition(sub)
            elseif tag == "VisualState" then
                parseState(sub)
            end
        end
        vsm.groups[#vsm.groups + 1] = group
    end
    for _, sub in ipairs(ch.children or {}) do
        if sub.tag == "VisualStateGroup" then
            addGroupNode(sub)
        elseif sub.tag and sub.tag:match("Collection$") then
            for _, g in ipairs(sub.children or {}) do
                if g.tag == "VisualStateGroup" then addGroupNode(g) end
            end
        end
    end
    return vsm
end

-- Parse <X.ChildrenTransitions> / <X.ContentTransitions> / <X.ItemContainerTransitions>.
function Loader.parseTransitionCollection(app, el, prop, ch)
    local key = "children"
    if prop == "ContentTransitions" then key = "content"
    elseif prop == "ItemContainerTransitions" then key = "itemContainer" end
    local list = {}
    local function addNode(t)
        if not t or not t.tag then return end
        local k = t.tag
        local function num(name, default)
            local v = Loader.attrOf(t, name)
            return U.toNumber(v, default) or default
        end
        if k == "EntranceThemeTransition" then
            list[#list + 1] = {
                kind = "entrance",
                dx = num("FromHorizontalOffset", 40),
                dy = num("FromVerticalOffset", 0),
                stagger = U.toBool(Loader.attrOf(t, "IsStaggeringEnabled"), true),
            }
        elseif k == "ContentThemeTransition" then
            list[#list + 1] = { kind = "content", dx = num("HorizontalOffset", 0), dy = num("VerticalOffset", 0) }
        elseif k == "PopupThemeTransition" then
            list[#list + 1] = { kind = "popup", dx = num("FromHorizontalOffset", 0), dy = num("FromVerticalOffset", 0) }
        elseif k == "RepositionThemeTransition" then
            list[#list + 1] = { kind = "reposition", duration = Anim.parseDuration(Loader.attrOf(t, "Duration"), 0.18) }
        elseif k == "AddDeleteThemeTransition" then
            list[#list + 1] = { kind = "adddelete" }
        elseif k == "ReorderThemeTransition" then
            list[#list + 1] = { kind = "reorder" }
        elseif k == "PaneThemeTransition" then
            list[#list + 1] = { kind = "pane", edge = Loader.attrOf(t, "Edge") }
        elseif k == "TransitionCollection" or k == "ThemeTransition" or k == "Transition" then
            for _, sub in ipairs(t.children or {}) do addNode(sub) end
        else
            if app and app.Warn then
                app:Warn("transition:" .. tostring(k), "Unsupported theme transition <" .. tostring(k) .. ">")
            end
        end
    end
    for _, sub in ipairs(ch.children or {}) do addNode(sub) end
    el._transitions = el._transitions or {}
    local existing = el._transitions[key]
    if existing then
        for _, t in ipairs(list) do existing[#existing + 1] = t end
    else
        el._transitions[key] = list
    end
    return list
end

-- ---- resources -----------------------------------------------------------

function Loader.buildResources(app, node, scope, target)
    scope = scope or Loader.defaultScope()
    target = target or scope.resources
    local rscope = { resources = target, parentScope = scope }

    local function addEntry(ch)
        if not ch or not ch.tag then return end
        local tag = ch.tag
        if tag == "ResourceDictionary" or tag:match("%.Resources$") or tag:match("%.MergedDictionaries$") then
            for _, sub in ipairs(ch.children or {}) do addEntry(sub) end
            return
        end
        local key = Loader.xKeyOf(ch)
        if key == nil or key == "" then return end
        if tag == "SolidColorBrush" then
            local c = ch.attrMap["Color"] or "#00000000"
            local v = Loader.resolveLiteral(app, c, rscope)
            if v ~= nil then target[key] = v end
        elseif tag == "RadialGradientBrush" then
            target[key] = Loader.parseRadialBrushNode(app, ch, rscope)
        elseif tag == "EllipseGeometry" then
            local g = Loader.parseGeometryNode(app, ch, rscope)
            if g then target[key] = g end
        elseif tag == "Style" then
            local setters = {}
            for _, sub in ipairs(ch.children or {}) do
                if sub.tag == "Setter" then
                    local prop = sub.attrMap["Property"]
                    local val = sub.attrMap["Value"]
                    if val == nil then val = Xaml.textOf(sub) end
                    if prop and val ~= nil then
                        setters[#setters + 1] = { prop = prop, value = val }
                    end
                end
            end
            target[key] = {
                __style = true,
                targetType = ch.attrMap["TargetType"],
                setters = setters,
                basedOn = ch.attrMap["BasedOn"],
            }
        elseif tag == "DataTemplate" then
            local tn = nil
            for _, sub in ipairs(ch.children or {}) do
                if sub.tag and not tn then tn = sub end
            end
            target[key] = { __template = true, node = tn }
        elseif tag == "Storyboard" then
            -- XAML Storyboard: DoubleAnimation / SingleAnimation / ColorAnimation
            -- and the *UsingKeyFrames variants (see Loader.parseStoryboardAnimations).
            local anims = Loader.parseStoryboardAnimations(app, ch, rscope, key)
            local sb = { __storyboard = true, key = key, animations = anims }
            target[key] = sb
            -- Also index by key so app:BeginStoryboard finds storyboards
            -- declared in scoped <Grid.Resources> as well as app resources.
            if app then
                app._storyboards = app._storyboards or {}
                app._storyboards[key] = sb
            end
        elseif tag == "String" then
            local v = Xaml.textOf(ch) or ch.attrMap["Text"] or ""
            local r = Loader.resolveLiteral(app, v, rscope)
            if r ~= nil then target[key] = r end
        elseif tag == "Double" or tag == "Single" or tag == "Int32" then
            local txt = Xaml.textOf(ch) or ch.attrMap["Value"] or ch.attrMap["Text"] or "0"
            target[key] = U.toNumber(txt, 0)
        elseif tag == "Boolean" then
            local txt = Xaml.textOf(ch) or ch.attrMap["Value"] or "false"
            target[key] = U.toBool(txt, false)
        elseif tag == "Thickness" or tag == "CornerRadius" or tag == "GridLength"
            or tag == "FontFamily" or tag == "Color" or tag == "Point" then
            local txt = Xaml.textOf(ch) or ch.attrMap["Value"] or ch.attrMap["Color"] or ""
            local r = Loader.resolveLiteral(app, txt, rscope)
            if r ~= nil then target[key] = r end
        else
            -- Generic keyed entry: keyed element markup is not supported as a
            -- live resource, but text/Value payloads are stored as strings.
            local txt = Xaml.textOf(ch) or ch.attrMap["Value"]
            if txt ~= nil then
                local r = Loader.resolveLiteral(app, txt, rscope)
                if r ~= nil then target[key] = r end
            elseif ch.attrMap["Content"] ~= nil then
                target[key] = Loader.resolveLiteral(app, ch.attrMap["Content"], rscope)
            else
                app:Warn("resource:" .. key, "Unsupported resource type <" .. tostring(tag) .. "> for key " .. key)
            end
        end
    end

    for _, ch in ipairs(node.children or {}) do addEntry(ch) end
end

-- ---- styles --------------------------------------------------------------

function Loader.applyStyle(app, el, style, scope)
    if style == nil then return end
    if type(style) == "table" then
        if style.__style then
            if style.basedOn ~= nil and style.basedOn ~= "" then
                local b = style.basedOn
                local me = (type(b) == "string" and b:sub(1, 1) == "{") and Xaml.parseMarkup(b) or nil
                local key = nil
                if type(me) == "table" and me.__me then key = me.pos and me.pos[1] end
                if type(key) == "string" then
                    local res = Loader.findResource(scope, app, key)
                    if res ~= nil then Loader.applyStyle(app, el, res, scope)
                    else Loader.applyStyle(app, el, key, scope) end
                elseif type(b) == "string" then
                    Loader.applyStyle(app, el, b, scope)
                end
            end
            for _, s in ipairs(style.setters or {}) do
                local propName = Core.canonName(s.prop)
                local val = Loader.resolveLiteral(app, s.value, scope)
                if val ~= nil and type(val) ~= "table" then
                    Core.setProp(el, propName, val, true)
                end
            end
            if el.def.apply then el.def.apply(el) end
        end
        return
    end
    if type(style) ~= "string" then return end
    local name = style
    if name == "AccentButtonStyle" then
        el._accentStyle = true
        if el.def.apply then el.def.apply(el) end
        return
    end
    if name == "DefaultButtonStyle" or name == "BaseButtonStyle" then
        el._accentStyle = false
        if el.def.apply then el.def.apply(el) end
        return
    end
    local typo = Loader.TYPO[name]
    if typo then
        for k, v in pairs(typo) do Core.setProp(el, k, v, true) end
        if el.def.apply then el.def.apply(el) end
        return
    end
    app:Warn("style:" .. name, "Unknown style resource: " .. name)
end

-- ---- attributes ----------------------------------------------------------

function Loader.applyAttr(app, el, rawName, rawValue, scope)
    if rawName == nil then return end
    local lower = tostring(rawName):lower()
    if lower:match("^xmlns") or lower:match("^xml:") or lower:match("^mc:")
        or lower:match("^d:") or lower:match("^design:") or lower:match("^local:") then
        return
    end
    if lower == "x:class" or lower == "x:uid" or lower == "x:fieldmodifier"
        or lower == "x:key" or lower == "name" or lower == "x:name" then
        return
    end

    -- event handler?
    local ev = Loader.EVENTS[rawName] or Loader._eventLower[lower]
    if ev then
        local fn = app:FindHandler(rawValue)
        if type(fn) == "function" then
            Core.on(el, ev, function(sender, ...)
                return fn(sender, ...)
            end)
        else
            app:Warn("handler:" .. tostring(rawValue), "Handler not found in Handlers: " .. tostring(rawValue))
        end
        return
    end

    local name = Core.canonName(rawName)
    if type(name) == "string" and name:find("%.") then
        -- unsupported attached property (AutomationProperties.*, RelativePanel.* ...)
        return
    end

    local s = U.trim(rawValue or "")

    if name == "Style" then
        local me = (s:sub(1, 1) == "{") and Xaml.parseMarkup(rawValue) or nil
        if type(me) == "table" and me.__me then
            local n = tostring(me.name or ""):lower()
            if n == "staticresource" or n == "themeresource" then
                local key = (me.pos and me.pos[1]) or (me.named and (me.named.Key or me.named.key))
                if key ~= nil and type(key) ~= "table" then
                    key = tostring(key)
                    local res = Loader.findResource(scope, app, key)
                    if res ~= nil then Loader.applyStyle(app, el, res, scope)
                    else Loader.applyStyle(app, el, key, scope) end
                end
                return
            end
            local v = Loader.resolveMarkup(app, el, "Style", me, scope)
            if v ~= Loader.NOSET and v ~= nil then Loader.applyStyle(app, el, v, scope) end
            return
        end
        if s ~= "" then Loader.applyStyle(app, el, s, scope) end
        return
    end

    if s:sub(1, 1) == "{" then
        local me = Xaml.parseMarkup(rawValue)
        if type(me) == "string" then
            Core.setProp(el, name, me, true)
            return
        elseif type(me) == "table" and me.__me then
            local v = Loader.resolveMarkup(app, el, name, me, scope)
            if v ~= Loader.NOSET and v ~= nil then
                Core.setProp(el, name, v, true)
            end
            return
        end
    end

    Core.setProp(el, name, rawValue, true)
end

-- ---- tree helpers --------------------------------------------------------

function Loader.inlineText(node)
    if not node then return nil end
    if node.text then return node.text end
    local tag = node.tag
    if tag == "LineBreak" then return "\n" end
    if tag == "Run" then
        local t = node.attrMap and node.attrMap["Text"]
        if t ~= nil then return t end
        return Xaml.textOf(node) or ""
    end
    local parts = {}
    local raw = {}
    for _, ch in ipairs(node.children or {}) do
        if ch.text then
            raw[#raw + 1] = ch.text
        elseif ch.tag then
            local t = Loader.inlineText(ch)
            if t and t ~= "" then parts[#parts + 1] = t end
        end
    end
    local inline = table.concat(parts)
    if #raw > 0 then
        local r = U.trim(table.concat(raw, " "):gsub("%s+", " "))
        if inline ~= "" then
            if r ~= "" then return r .. " " .. inline end
            return inline
        end
        return r
    end
    if inline ~= "" then return inline end
    return nil
end

function Loader.plainTextNode(node)
    if not node or not node.tag then return nil end
    local t = node.attrMap and (node.attrMap["Text"] or node.attrMap["Content"]
        or node.attrMap["Glyph"] or node.attrMap["Symbol"])
    if t ~= nil and t ~= "" then return t end
    if Loader.INLINE[node.tag] then
        local it = Loader.inlineText(node)
        if it and it ~= "" then return it end
    end
    local txt = Xaml.textOf(node)
    if txt then return txt end
    for _, ch in ipairs(node.children or {}) do
        if ch.tag then
            local sub = Loader.plainTextNode(ch)
            if sub then return sub end
        end
    end
    return nil
end

function Loader.applyText(app, el, text)
    if text == nil or text == "" then return end
    local k = el.kind
    if k == "TextBlock" then
        Core.setProp(el, "Text", text, true)
    elseif k == "FontIcon" then
        Core.setProp(el, "Glyph", text, true)
    elseif k == "TextBox" or k == "PasswordBox" then
        Core.setProp(el, "Text", text, true)
    else
        Core.setProp(el, "Content", text, true)
    end
end

function Loader.setSingleContent(app, parentEl, childEl)
    if parentEl.contentEl and not parentEl.contentEl.destroyed then
        app:Warn("content:" .. tostring(parentEl.kind),
            "<" .. tostring(parentEl.kind) .. "> accepts a single content child; extra child ignored")
        return false
    end
    Core.setContentEl(parentEl, childEl)
    return true
end

function Loader.placeChild(app, parentEl, childEl)
    if not parentEl or not childEl then return end
    local kind = parentEl.kind
    if childEl.kind == "ContentDialog" then
        app:RegisterDialog(childEl)
        return
    end
    if kind == "NavigationView" then
        if childEl.kind == "NavigationViewItem" then
            parentEl:_addNavItem(childEl)
            return
        end
        Loader.setSingleContent(app, parentEl, childEl)
        return
    end
    if kind == "Grid" or kind == "StackPanel" or kind == "Canvas" or kind == "ListView" then
        Core.addChild(parentEl, childEl)
        return
    end
    Loader.setSingleContent(app, parentEl, childEl)
end

function Loader.attachComboItem(app, el, ch, scope)
    local tag = ch.tag
    if tag == "ComboBoxItem" then
        local text = ch.attrMap["Content"] or ch.attrMap["Text"] or Xaml.textOf(ch) or ""
        local val = ch.attrMap["Tag"]
        local item = { Text = tostring(text) }
        if val ~= nil then item.Tag = val end
        el:AddItem(item)
    elseif tag == "String" then
        el:AddItem(tostring(Xaml.textOf(ch) or ""))
    else
        local text = Loader.plainTextNode(ch)
        if text ~= nil then el:AddItem(tostring(text)) end
    end
end

function Loader.attachElementNode(app, parentEl, ch, scope)
    if parentEl.kind == "ComboBox" then
        Loader.attachComboItem(app, parentEl, ch, scope)
        return nil
    end
    local childEl = Loader.buildNode(app, ch, parentEl, scope)
    if not childEl then return nil end
    Loader.placeChild(app, parentEl, childEl)
    return childEl
end

function Loader.applyPropertyElement(app, el, ch, scope)
    local app = el.app
    local tag = ch.tag
    local prop = tag:match("%.([^%.]+)$") or tag

    if prop == "Resources" or prop == "MergedDictionaries" then return end
    if prop == "VisualStateGroups" then
        Loader.parseVisualStateManager(app, el, ch, scope)
        return
    end
    if prop == "ChildrenTransitions" or prop == "ContentTransitions" or prop == "ItemContainerTransitions" then
        Loader.parseTransitionCollection(app, el, prop, ch)
        return
    end
    if Loader.IGNORE_PROPS[prop] then return end

    local text = Xaml.textOf(ch)
    local elems = {}
    for _, sub in ipairs(ch.children or {}) do
        if sub.tag then elems[#elems + 1] = sub end
    end

    if prop == "RowDefinitions" or prop == "ColumnDefinitions" then
        local defs = {}
        local attrName = (prop == "RowDefinitions") and "Height" or "Width"
        local altName = (prop == "RowDefinitions") and "Width" or "Height"
        for _, sub in ipairs(elems) do
            local v = sub.attrMap[attrName] or sub.attrMap[altName] or Xaml.textOf(sub)
            if v ~= nil and tostring(v) ~= "" then defs[#defs + 1] = tostring(v) end
        end
        if #defs == 0 and text then
            for tok in text:gmatch("[^,%s]+") do defs[#defs + 1] = tok end
        end
        if #defs > 0 then Core.setProp(el, prop, defs, true) end
        return
    end

    if prop == "Content" or prop == "Child" then
        if #elems > 0 then
            local childEl = Loader.buildNode(app, elems[1], el, scope)
            if childEl then Loader.placeChild(app, el, childEl) end
        elseif text then
            Core.setProp(el, "Content", text, true)
        end
        return
    end

    if prop == "Items" then
        if el.kind == "ComboBox" then
            for _, sub in ipairs(elems) do Loader.attachComboItem(app, el, sub, scope) end
        else
            for _, sub in ipairs(elems) do Loader.attachElementNode(app, el, sub, scope) end
        end
        return
    end

    if prop == "MenuItems" or prop == "FooterMenuItems" then
        for _, sub in ipairs(elems) do Loader.attachElementNode(app, el, sub, scope) end
        return
    end

    if prop == "Icon" then
        local glyph = nil
        if #elems > 0 then
            local sub = elems[1]
            glyph = sub.attrMap["Glyph"] or sub.attrMap["Symbol"] or sub.attrMap["Content"]
                or sub.attrMap["Text"] or Xaml.textOf(sub)
        elseif text then
            glyph = text
        end
        if glyph ~= nil then Core.setProp(el, "Icon", tostring(glyph), true) end
        return
    end

    if prop == "ToolTip" then
        if #elems > 0 then
            local sub = elems[1]
            if sub.tag == "ToolTip" then
                local t = sub.attrMap["Content"] or Xaml.textOf(sub)
                if t == nil then t = Loader.plainTextNode(sub) end
                if t ~= nil then Core.setProp(el, "ToolTip", tostring(t), true) end
            else
                local txt = Loader.plainTextNode(sub)
                if txt ~= nil then
                    Core.setProp(el, "ToolTip", tostring(txt), true)
                else
                    local ce = Loader.buildNode(app, sub, el, scope)
                    if ce then
                        local body = tostring(ce.props.Text or ce.props.Content or "")
                        Core.setProp(el, "ToolTip", { Content = body }, true)
                        Core.destroy(ce)
                    end
                end
            end
        elseif text then
            Core.setProp(el, "ToolTip", text, true)
        end
        return
    end

    if prop == "Header" then
        if el._setHeader and #elems > 0 then
            local ce = Loader.buildNode(app, elems[1], el, scope)
            if ce then el:_setHeader(ce) end
        elseif text then
            Core.setProp(el, "Header", text, true)
        elseif #elems > 0 then
            local txt = Loader.plainTextNode(elems[1])
            if txt ~= nil then Core.setProp(el, "Header", tostring(txt), true) end
        end
        return
    end

    if prop == "PaneHeader" or prop == "PaneFooter" then
        local setter = el["_set" .. prop]
        if type(setter) == "function" and #elems > 0 then
            local ce = Loader.buildNode(app, elems[1], el, scope)
            if ce then setter(el, ce) end
        end
        return
    end

    if prop == "ActionButton" then
        if #elems > 0 then
            local ce = Loader.buildNode(app, elems[1], el, scope)
            if ce then
                if type(el._setAction) == "function" then el:_setAction(ce)
                else Core.setProp(el, "ActionButton", ce, true) end
            end
        end
        return
    end

    -- <Border.Background><SolidColorBrush Color="..."/></Border.Background>
    if #elems == 1 and elems[1].tag == "SolidColorBrush" then
        local c = elems[1].attrMap["Color"]
        if c ~= nil then
            local v = Loader.resolveLiteral(app, c, scope)
            if v ~= nil then Core.setProp(el, Core.canonName(prop), v, true) end
        end
        return
    end

    -- <X.Background><RadialGradientBrush .../></X.Background> (any brush prop)
    if #elems == 1 and elems[1].tag == "RadialGradientBrush" then
        local spec = Loader.parseRadialBrushNode(app, elems[1], scope)
        if spec ~= nil then Core.setProp(el, Core.canonName(prop), spec, true) end
        return
    end

    -- <Path.Data><EllipseGeometry .../></Path.Data> or <X.Clip><EllipseGeometry .../></X.Clip>
    if #elems == 1 and elems[1].tag == "EllipseGeometry" and (prop == "Data" or prop == "Clip") then
        local g = Loader.parseGeometryNode(app, elems[1], scope)
        if g ~= nil then Core.setProp(el, Core.canonName(prop), g, true) end
        return
    end

    -- generic text property element
    if #elems == 0 and text then
        Core.setProp(el, Core.canonName(prop), text, true)
        return
    end
    if #elems == 1 and (elems[1].tag == "TextBlock" or elems[1].tag == "Run" or elems[1].tag == "String") then
        local txt = Loader.plainTextNode(elems[1])
        if txt ~= nil then
            Core.setProp(el, Core.canonName(prop), tostring(txt), true)
            return
        end
    end
    app:Warn("xamlprop:" .. tag, "Unsupported property element <" .. tag .. ">")
end

-- ---- buildNode -----------------------------------------------------------

function Loader.buildNode(app, node, parent, scope)
    if not node or not node.tag then return nil end
    scope = scope or Loader.defaultScope()
    local tag = node.tag
    local el, err = Core.new(app, tag, nil)
    if not el then
        app:Warn("xaml:" .. tostring(tag),
            (err or ("Unknown XAML element <" .. tostring(tag) .. ">"))
            .. (node.line and (" near line " .. tostring(node.line)) or ""))
        return nil
    end

    -- x:Name / Name first so ElementName bindings can find this element
    local xname = nil
    for _, a in ipairs(node.attrs) do
        local l = a.name:lower()
        if l == "x:name" or a.name == "Name" then xname = a.value; break end
    end
    if xname ~= nil and xname ~= "" then Core.setProp(el, "Name", xname, true) end

    -- child scope with <X.Resources>
    local childScope = scope
    for _, ch in ipairs(node.children or {}) do
        if ch.tag and (ch.tag:match("%.Resources$") or ch.tag == "ResourceDictionary") then
            if childScope == scope then
                childScope = { resources = {}, parentScope = scope }
            end
            Loader.buildResources(app, ch, childScope, childScope.resources)
        end
    end

    -- Style attribute before local values so local values win
    for _, a in ipairs(node.attrs) do
        if a.name == "Style" then Loader.applyAttr(app, el, a.name, a.value, childScope) end
    end
    for _, a in ipairs(node.attrs) do
        local l = a.name:lower()
        if a.name ~= "Style" and l ~= "x:name" and a.name ~= "Name" then
            Loader.applyAttr(app, el, a.name, a.value, childScope)
        end
    end

    -- children
    local rawParts, inlineParts, elemChildren = {}, {}, {}
    for _, ch in ipairs(node.children or {}) do
        if ch.text then
            local t = U.trim(ch.text:gsub("%s+", " "))
            if t ~= "" then rawParts[#rawParts + 1] = t end
        elseif ch.tag then
            if ch.tag:match("%.Resources$") or ch.tag == "ResourceDictionary" then
                -- handled in the pre-scan above
            elseif ch.tag:find("%.") then
                Loader.applyPropertyElement(app, el, ch, childScope)
            elseif Loader.INLINE[ch.tag] then
                local t = Loader.inlineText(ch)
                if t and t ~= "" then inlineParts[#inlineParts + 1] = t end
            elseif el.kind == "ComboBox" then
                Loader.attachComboItem(app, el, ch, childScope)
            else
                elemChildren[#elemChildren + 1] = ch
            end
        end
    end
    for _, ch in ipairs(elemChildren) do
        Loader.attachElementNode(app, el, ch, childScope)
    end

    local rawText = (#rawParts > 0) and table.concat(rawParts, " ") or ""
    local inlineText = (#inlineParts > 0) and table.concat(inlineParts, "") or ""
    local finalText = rawText
    if inlineText ~= "" then
        if finalText ~= "" then finalText = finalText .. " " .. inlineText else finalText = inlineText end
    end
    if finalText ~= "" then Loader.applyText(app, el, finalText) end

    if el.def.apply then el.def.apply(el) end
    Core.invalidate(el)
    return el
end

-- ---- root / application --------------------------------------------------

function Loader.unwrapRoot(app, node, scope)
    local guard = 0
    while node and node.tag and guard < 8 do
        guard = guard + 1
        local tag = node.tag
        if tag ~= "Application" and tag ~= "Page" and tag ~= "UserControl" and tag ~= "Window" then
            break
        end
        local target = (tag == "Application") and app.resources or scope.resources
        local contentNode = nil
        for _, ch in ipairs(node.children or {}) do
            if ch.tag then
                if ch.tag:match("%.Resources$") or ch.tag == "ResourceDictionary" then
                    Loader.buildResources(app, ch, scope, target)
                elseif ch.tag:find("%.") then
                    -- property elements on the wrapper (e.g. NavigationView content) are ignored
                elseif not contentNode then
                    contentNode = ch
                end
            end
        end
        node = contentNode
    end
    return node
end

function Loader.buildApp(app, opts)
    opts = opts or {}
    app.resources = app.resources or {}
    for k, v in pairs(opts.Resources or {}) do app.resources[k] = v end
    local xaml = opts.Xaml
    if xaml == nil then xaml = opts.XAML end
    if xaml == nil then xaml = opts.xaml end
    if type(xaml) ~= "string" then return nil end
    local doc, err = Xaml.parse(xaml)
    if not doc then
        app:Warn("xaml", "XAML parse error: " .. tostring(err))
        return nil
    end
    local scope = Loader.defaultScope()
    local rootNode = Loader.unwrapRoot(app, doc.root, scope)
    if not rootNode then
        app:Warn("xaml", "No content element found in XAML root")
        return nil
    end
    local rootEl = Loader.buildNode(app, rootNode, nil, scope)
    if not rootEl then return nil end
    if rootEl.kind == "ContentDialog" then
        app:RegisterDialog(rootEl)
        app.xamlRoot = nil
        if opts.ShowDialog == true then rootEl:Show() end
    else
        app.xamlRoot = rootEl
        if app.contentLayer and rootEl.root then
            rootEl.root.Parent = app.contentLayer
            rootEl.root.ZIndex = 2
        end
    end
    if app.RefreshBindings then
        local ok, e = pcall(function() app:RefreshBindings() end)
        if not ok then app:Warn("bindings", "Binding refresh error: " .. tostring(e)) end
    end
    return rootEl
end

--==========================================================================
-- Public API
--==========================================================================

WinUI.App = function(opts) return App.new(opts or {}) end
WinUI.Create = WinUI.App
WinUI.Destroy = function(app) if app and app.Destroy then app:Destroy() end end
WinUI.Types = Types
WinUI.Core = Core
WinUI.Theme = Theme
WinUI.Xaml = Xaml
WinUI.Icons = Icons
WinUI.Loader = Loader
WinUI.Anim = Anim
WinUI.GoToState = function(el, name, opts) return Core.goToState(el, name, opts) end
WinUI.GoToElementState = function(el, name, useTransitions) return Core.goToElementState(el, name, useTransitions) end

getgenv().WinUI = WinUI

--[[
    ==========================================================================
    WinUI.lua reference (XAML subset, controls, runtime API)
    ==========================================================================

    Entry points
      local WinUI = loadstring(readfile("WinUI.lua"))()
      local app = WinUI.App({
          Width = 900, Height = 600,           -- logical size (DIPs)
          Theme = "Dark",                      -- "Dark" | "Light"
          Accent = "#0078D4",                  -- any hex / named color
          Parent = gethui(),                   -- optional ScreenGui parent
          Container = guiFrame,                -- optional GuiObject host
          DisplayOrder = 100, CornerRadius = 0,
          Animations = true,                   -- false disables all motion (instant states)
          ExitAnimations = true,               -- false disables exit ghosts (fade-out clones)
          Background = "@SolidBackgroundFillColorBaseBrush",
          Data = { ... },                      -- root DataContext for bindings
          Resources = { MyBrush = "#FF112233" },
          Handlers = {
              OnSave = function(sender) ... end,
              OnNav  = function(sender, item) ... end,
          },
          Xaml = [=[ ... XAML ... ]=],
          OnLoaded = function(app) ... end,
      })
      app:Destroy()

    App methods
      app:Find(name)               element by x:Name (or nil)
      app:SetTheme("Light")        live ThemeResource re-resolution + relayout
      app:SetAccent("#FFB900")     live accent change
      app:SetData(tbl) / app:RefreshBindings() / app:RefreshAll()
      app:Resize(w, h)             change logical size
      app:On("Click", fn)          global event hook for every element
      app:RegisterDialog(dlg)      register a ContentDialog in the overlay layer
      app:ShowDialog(spec)         spec = ContentDialog table | element | XAML string
      app:CloseDialogs(result)     hide every open dialog
      app:BeginStoryboard(spec, opts)  play a Storyboard resource (key or table)
                                   opts = { target = el, speed = 1, style = ..., dir = ... }
                                   returns handle { :Stop(), :IsRunning() }
      app:SetAnimations(bool)      enable/disable the tween layer (false = instant)
      app:SetExitAnimations(bool)  enable/disable exit-animation ghosts (dialog,
                                   combo dropdown, tooltip, InfoBar, nav pane)
      app:CancelAnimations()       stop every running tween/storyboard (incl. ghosts)
      app:Destroy()                tear down GUI + all elements

    Element model (returned by app:Find and events)
      el:Get("Text") / el:Set("Text", "x")   -- property access
      el:On("Click", fn) / el:Off("Click", fn)
      el:Find(name) / el:GetChildren() / el:Refresh() / el:Destroy()
      el:GoToState("PointerOver")            -- VisualStateManager.GoToState
      el:GoToElementState("PointerOver", false) -- GoToElementState (skip transitions)
      el.props / el.w / el.h / el.absX / el.absY   layout facts (read-only)

    Controls (XAML tags)
      Layout : Grid, StackPanel, Canvas, Border, ScrollViewer
      Content: TextBlock, FontIcon, SymbolIcon (alias of FontIcon), Image
      Shapes : Path (EllipseGeometry Data, Fill / Stroke / StrokeThickness)
      Input  : Button, ToggleButton, HyperlinkButton, TextBox, ToggleSwitch,
               CheckBox, RadioButton, Slider, ComboBox, ComboBoxItem
      Status : ProgressBar, ProgressRing, InfoBar
      Lists  : ListView, ListViewItem
      Nav    : NavigationView, NavigationViewItem
      Dialog : ContentDialog (rendered on the overlay layer, not in flow)

    Attached properties
      Grid.Row, Grid.Column, Grid.RowSpan, Grid.ColumnSpan,
      Canvas.Left, Canvas.Top, Canvas.ZIndex,
      ToolTipService.ToolTip, x:Name, x:Key

    Property elements
      <Grid.RowDefinitions> / <Grid.ColumnDefinitions> (RowDefinition/ColumnDefinition)
      <X.Resources> (ResourceDictionary entries)
      <X.Content>, <X.Child>, <X.Items>, <X.MenuItems>
      <NavigationView.Header>, <NavigationView.PaneHeader>, <NavigationView.PaneFooter>
      <NavigationViewItem.Icon> (FontIcon/SymbolIcon or string)
      <InfoBar.ActionButton>, <InfoBar.Content>
      <ToolTipService.ToolTip>
      <ContentDialog.Content>, <ContentDialog.PrimaryButtonText> ... (text properties)
      <Border.Background><SolidColorBrush Color="..."/></Border.Background>
      <X.Background><RadialGradientBrush .../></X.Background> (any brush
        property: Background / BorderBrush / Fill / Stroke / Foreground;
        Center, GradientOrigin, RadiusX, RadiusY, MappingMode, SpreadMethod,
        GradientStop children or <RadialGradientBrush.GradientStops>)
      <Path.Data><EllipseGeometry Center="x,y" RadiusX="..." RadiusY="..."/></Path.Data>
      <X.Clip><EllipseGeometry .../></X.Clip> (stored on props.Clip; no clip visual)
      <VisualStateManager.VisualStateGroups> (VisualStateGroup / VisualState /
        VisualState.Setters / VisualState.Storyboard / VisualStateGroup.Transitions)
      <X.ChildrenTransitions>, <X.ContentTransitions>,
      <X.ItemContainerTransitions> (EntranceThemeTransition,
        ContentThemeTransition, PopupThemeTransition, RepositionThemeTransition,
        AddDeleteThemeTransition, ReorderThemeTransition, PaneThemeTransition)
      Inline text: <Run>, <Span>, <Bold>, <Italic>, <Underline>, <Hyperlink>, <LineBreak>

    Markup extensions
      {StaticResource Key}       resource or built-in style (AccentButtonStyle, typography)
      {ThemeResource Token}      theme token (live with SetTheme), accent role or resource
      {Binding Path=Name, Mode=TwoWay, ElementName=Target}
      {x:Bind Path=..., Mode=TwoWay}
      {x:Null}                   ignore value
      "{}literal"               escaped literal string
      Style="{StaticResource AccentButtonStyle}" / typography styles:
        CaptionTextBlockStyle, BodyTextBlockStyle, BodyStrongTextBlockStyle,
        SubtitleTextBlockStyle, TitleTextBlockStyle, TitleLargeTextBlockStyle,
        DisplayTextBlockStyle

    Theme tokens (examples)
      SolidBackgroundFillColorBaseBrush, LayerFillColorDefaultBrush,
      AcrylicInAppFillColorDefaultBrush, CardBackgroundFillColorDefaultBrush,
      TextFillColorPrimaryBrush, TextFillColorSecondaryBrush,
      AccentFillColorDefaultBrush, ControlFillColorDefaultBrush,
      SubtleFillColorSecondaryBrush, CardStrokeColorDefaultBrush, ...
      Any token from the microsoft-ui-XAML Dark/Light dictionaries may be used
      as {ThemeResource Name}; values are resolved live from the active theme.

    Events (attributes; handler names looked up in Handlers)
      Click, Checked, Unchecked, Indeterminate, Toggled, ValueChanged, TextChanged,
      GotFocus, LostFocus, SelectionChanged, ItemClick, ItemInvoked, DropDownOpened,
      DropDownClosed, CloseButtonClick, PrimaryButtonClick, SecondaryButtonClick,
      Opening, Opened, Closing, Closed, PaneOpening, PaneOpened, PaneClosing,
      PaneClosed, Loaded, Unloaded, SizeChanged, ...
      Handlers receive (sender, ...eventArgs).

    Resources
      <Grid.Resources>
        <SolidColorBrush x:Key="Brand" Color="#FF0067C0"/>
        <SolidColorBrush x:Key="AccentSoft" Color="{ThemeResource AccentFillColorDefaultBrush}"/>
        <RadialGradientBrush x:Key="GlowBrush" Center="0.5,0.5" GradientOrigin="0.5,0.5"
            RadiusX="0.5" RadiusY="0.5" MappingMode="RelativeToBoundingBox" SpreadMethod="Pad">
          <GradientStop Color="#FF0067C0" Offset="0"/>
          <GradientStop Color="#000067C0" Offset="1"/>
        </RadialGradientBrush>
        <EllipseGeometry x:Key="DotGeo" Center="24,24" RadiusX="20" RadiusY="20"/>
        <Style x:Key="CardStyle" TargetType="Border">
          <Setter Property="CornerRadius" Value="8"/>
          <Setter Property="Background" Value="{ThemeResource CardBackgroundFillColorDefaultBrush}"/>
        </Style>
        <x:Double x:Key="Gap">12</x:Double>
        <x:String x:Key="Title">Hello</x:String>
        <Storyboard x:Key="PageIntro">
          <DoubleAnimation Storyboard.TargetName="PageTitle"
              Storyboard.TargetProperty="TranslationY"
              From="8" To="0" Duration="0:0:0.22"/>
          <DoubleAnimation Storyboard.TargetName="PageTitle"
              Storyboard.TargetProperty="Opacity"
              From="0" To="1" Duration="0:0:0.22"/>
        </Storyboard>
      </Grid.Resources>
      Resources are scoped to the declaring element's subtree.

    Animations / transitions (TweenService-backed)
      All motion is skipped when Animations = false or app:SetAnimations(false).
      Exit animations (detached fade-out ghosts) additionally require
      ExitAnimations ~= false (app:SetExitAnimations(false)).
      Storyboard resources: DoubleAnimation / SingleAnimation / ColorAnimation,
      DoubleAnimationUsingKeyFrames / SingleAnimationUsingKeyFrames /
      ColorAnimationUsingKeyFrames, ObjectAnimationUsingKeyFrames and
      PointAnimation / PointAnimationUsingKeyFrames children
      with Storyboard.TargetName, Storyboard.TargetProperty, From, To, By,
      Duration, BeginTime, AutoReverse, RepeatBehavior ("Forever", "3x" or a
      time span such as "0:0:2").  A RepeatBehavior time span keeps the
      timeline active for that many seconds (BeginTime excluded), clips the
      final cycle at the active end and holds the value reached there.
      ColorAnimation From/To accept hex strings, named colors, theme tokens and
      {ThemeResource ...}/{StaticResource ...} markup (resolved at load).
      Key frames support KeyTime (time string, "Uniform" or "Paced").
      Paced key times are weighted by value distance from the previous value
      (RGB distance for colors) over the animation Duration.
      Discrete*/Linear*/Easing*/Spline* key frames, EasingFunction child
      elements (Quadratic/Cubic/Quartic/Quintic/Sine/Circle/Back/Bounce/
      Elastic/Exponential/Power Ease, EasingMode).  Spline* key frames with a
      KeySpline (attribute or KeySpline child) run a per-frame driver using
      the exact cubic-bezier curve (Y control points may overshoot).
      ObjectAnimationUsingKeyFrames drives DiscreteObjectKeyFrame values
      instantly at each KeyTime; values may target Background/Foreground
      colors, transform channels or UI properties such as Visibility / Text.
      Object timelines honor AutoReverse (a reversed leg steps back through
      the key times) and RepeatBehavior ("Forever", "3x" or a time span).
      PointAnimation / PointAnimationUsingKeyFrames animate a Point ("x,y",
      Point resource or Vector2) mapped onto the visual Translation pair
      (x -> translationx, y -> translationy); PointAnimationUsingKeyFrames
      accepts Discrete/Linear/Easing/Spline PointKeyFrames with KeyTime
      (time, Uniform, Paced by Euclidean point distance), EasingFunction and
      KeySpline.  PointAnimation defaults its TargetProperty to Translation.
      Targeting RenderTransformOrigin or Center (also in property-path form
      such as (UIElement.RenderTransformOrigin)) animates a normalized 0..1
      pivot instead: it drives root AnchorPoint so Frame.Rotation and UIScale
      pivot around that point while the laid-out rect stays in place.  The
      same pivot point can be set statically with RenderTransformOrigin="0.5,0.5"
      (or Center="0.5,0.5").  Scalar Double animations targeting CenterX /
      CenterY on CompositeTransform, RotateTransform, ScaleTransform or
      SkewTransform (also in property-path form such as
      (UIElement.RenderTransform).(CompositeTransform.CenterX)) request a pixel
      pivot in element-local pixels: it is stored on _centerPx, re-normalized
      against the current element size on every layout so it keeps its pixel
      offset across resizes, and writes to the normalized renderorigin
      channels materialize it back into _origin.  A PointAnimation aimed at a
      transform-qualified CenterX / CenterY (such as
      (CompositeTransform.CenterX) or (UIElement.RenderTransform).(RotateTransform.CenterY))
      also drives this pixel pivot pair; bare CenterX / CenterY stay scalar
      Double channels.  GradientOrigin (also (RadialGradientBrush.GradientOrigin))
      drives the focal point of the element's radial brush, and
      RadialGradientBrush.Center (also property-path prefixed forms) drives its
      ellipse center; both update the live rings immediately and restore on
      Stop.  (EllipseGeometry.Center) (also (Path.Data).(EllipseGeometry.Center))
      moves the center of an EllipseGeometry, updating every Path attached to
      that geometry.  Other Point targets (e.g. Point, (PathGeometry.StartPoint))
      remain unsupported and warn.
      Supported TargetProperty channels:
        Opacity       -> subtree visual transparency incl. UIStroke and
                         ImageLabel children (restored at the end)
        TranslationX / TranslationY / Translation -> _animDX / _animDY offsets
        Scale / ScaleX / ScaleY -> UIScale on the element root
        Rotation / RotationAngle -> Frame.Rotation
        RenderTransformOrigin / Center (Point animations) -> pivot (AnchorPoint)
        CenterX / CenterY (Double animations on RenderTransform objects) ->
                         element-local pixel pivot (transformcenterx/y)
        GradientOrigin (Point animations) -> gradientoriginx / gradientoriginy
                         (radial brush focal point, _radial.origin)
        RadialGradientBrush.Center (Point animations) -> gradientcenterx /
                         gradientcentery (radial brush center, _radial.center)
        (EllipseGeometry.Center) (Point animations) -> geometrycenterx /
                         geometrycentery (EllipseGeometry center; repaints
                         every Path whose Data references the geometry)
        Background (or Color / Fill / SolidColorBrush.Color)
          -> Color3 tween on the element frame
        Foreground (or TextColor / TextFill / TextBrush)
          -> Color3 tween on the element's text label
        RenderTransform paths such as (UIElement.RenderTransform).(CompositeTransform.TranslateY)
      app:BeginStoryboard("PageIntro") or app:BeginStoryboard("RowIn", { target = row }),
      optional second argument { target = el, speed = 1, style = Enum.EasingStyle.Quad,
      dir = Enum.EasingDirection.Out }.  Without Storyboard.TargetName the animation
      uses opts.target.  :Stop() cancels and restores the channel's previous value.
      Storyboard.TargetName resolves via app:Find (x:Name).  Storyboards may be
      declared in <Application.Resources> or any <X.Resources>; both are reachable
      from app:BeginStoryboard("Key").
      VisualStateManager: <VisualStateManager.VisualStateGroups> parses into
      el._vsm; VisualState setters (Target="Name.Property" or "Property",
      Value) and storyboards, VisualTransition From/To wildcards with
      GeneratedDuration.  Storyboard transitions play their storyboard;
      GeneratedDuration-only transitions implicitly tween the channel setters
      (Opacity, TranslationX/Y, Scale, Rotation, and RenderTransformOrigin /
      Center pivot) that changed from the previous state using the
      transition's GeneratedDuration / GeneratedEasingFunction.
      Element methods el:GoToState(name, opts) and
      el:GoToElementState(name, useTransitions) (or WinUI.GoToState /
      WinUI.GoToElementState / app:GoToState / app:GoToElementState) apply the
      state, play its storyboard and restore/change the previous state's setter
      values; setters channel properties go through the animation channel layer.
      useTransitions = false skips transitions.  Running color animations hold
      an override that survives control apply / theme / accent refreshes.
      Built-in input controls (Button, ToggleButton, HyperlinkButton, TextBox,
      Slider, ToggleSwitch, CheckBox, RadioButton, ComboBox, ListViewItem,
      NavigationViewItem) sync CommonStates / CheckStates / FocusStates /
      SelectionStates automatically when a matching group exists.
      ThemeTransitions: EntranceThemeTransition (slide + stagger fade-in when
      children are added), ContentThemeTransition (entrance for replaced
      content), PopupThemeTransition (offsets used by ComboBox dropdown),
      RepositionThemeTransition and ReorderThemeTransition (slide when an
      already laid-out element moves), AddDelete/Pane accepted silently.
      Exit animations: ContentDialog and ComboBox fades/slides, ToolTip fade-in
      and fade-out, InfoBar expand/collapse and NavigationView pane open/close
      slide via transient ghost clones on the overlay layer; logical state
      flips immediately.

    XAML root wrappers
      <Application>, <Page>, <UserControl> and <Window> wrappers are unwrapped;
      their <X.Resources> feed application/scope resources and the first content
      child becomes the visual root.

    Notes / limitations
      * Theme dictionaries cover the common WinUI 2 controls implemented here;
        ControlTemplate markup, data templates, x:Bind functions, RelativePanel,
        VariableSizedWrapGrid, ItemsRepeater, etc. are not interpreted.
      * Animations are TweenService tweens (numeric/color/keyframe segments),
        per-frame Heartbeat drivers (KeySpline segments, discrete object
        timelines) and built-in control transitions driven by
        app:BeginStoryboard, the VisualStateManager engine or theme
        transitions.  Paced key times are weighted by value distance and
        KeySpline segments evaluate the exact cubic-bezier curve.
        ObjectAnimationUsingKeyFrames runs its discrete timeline with
        AutoReverse and RepeatBehavior support, stepping back through the
        key times on each reversed leg.  RepeatBehavior time spans ("0:0:2")
        work for every animation type: full cycles play normally and the
        final cycle is clipped at the span, holding the value at that point.
        PointAnimation maps points onto the visual Translation pair, onto the
        rotation/scale pivot when targeting RenderTransformOrigin or Center,
        onto radial brush state when targeting GradientOrigin or
        RadialGradientBrush.Center, onto EllipseGeometry.Center for geometry
        targets, or onto the pixel pivot pair for transform-qualified
        CenterX / CenterY targets.  RadialGradientBrush renders as 16
        concentric ring frames plus a spread-padded base inside the element
        box (relative or absolute mapping); non-square radii render as
        pill-shaped frames and Reflect/Repeat spread methods are stored but
        outside-radius continuation is not painted.  EllipseGeometry.Path
        shapes are single UICorner(0.5) frames.  ConnectedAnimation remains
        unsupported.
      * Code-behind is replaced by Handlers + element methods; all visuals are
        ASCII-safe Roblox GuiObjects.  CJK text relies on Roblox font fallback.
      * Theme tokens are resolved at apply time; use app:SetTheme("Light") or
        app:SetAccent(...) to switch everything live.
]]

return WinUI
