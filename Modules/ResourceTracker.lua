-- AloiseAuras - Player resource and combo-point tracker

local HA = AloiseAuras
local wt = HA.private
local M = {}

-- Retain the original settings key to preserve saved layouts.
M.defaults = {
    druidResources = {
        enabled = true,
        point = "CENTER",
        relPoint = "CENTER",
        x = 0,
        y = -105,
        width = 250,
        matchWidth = false,
    },
}

-- Frame whose width the bars follow when "match width" is on: EllesmereUI's
-- main Cooldown Manager bar.
local MATCH_FRAME = "ECME_CDMBar_cooldowns"

local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
local ENERGY = Enum and Enum.PowerType and Enum.PowerType.Energy or 3
local RAGE = Enum and Enum.PowerType and Enum.PowerType.Rage or 1
local COMBO_POINTS = Enum and Enum.PowerType and Enum.PowerType.ComboPoints or 4
local COMBO_POINT_COUNT = 5
local COMBO_HEIGHT = 10
local POWER_INTERPOLATION = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local BAR_HEIGHT = 18
local BAR_GAP = 5

local db
local frame
local enableCB
local widthSlider
local widthBox
local matchCB
local matchHooked = false
local powerUnavailableReported = false
local unlocked = false

local MANA_CLASSES = {
    DRUID = true, PALADIN = true, PRIEST = true, SHAMAN = true,
    MAGE = true, WARLOCK = true, EVOKER = true,
}

local function HasMana(primaryPower)
    local maximum = UnitPowerMax("player", MANA)
    if issecretvalue and issecretvalue(maximum) then
        return primaryPower == MANA or MANA_CLASSES[wt.currentClass] == true
    end
    return maximum > 0
end

local function UpdatePower(bar, powerType)
    local current = UnitPower("player", powerType)
    local maximum = UnitPowerMax("player", powerType)
    bar:SetMinMaxValues(0, maximum)
    if POWER_INTERPOLATION then
        bar:SetValue(current, POWER_INTERPOLATION)
    else
        bar:SetValue(current)
    end
    bar.valueText:SetFormattedText("%d / %d", current, maximum)
end

local function Update()
    if not frame or not db.druidResources.enabled then return end
    -- ADDON_LOADED can run before player power data is available.
    if not IsLoggedIn() then
        frame:Hide()
        return
    end
    local primaryPower, powerToken, r, g, b = UnitPowerType("player")
    if primaryPower == nil then
        frame:Hide()
        if not powerUnavailableReported then
            print("|cff33ff99AloiseAuras|r: player resource data is unavailable; the tracker will retry on the next power or world event.")
            powerUnavailableReported = true
        end
        return
    end
    powerUnavailableReported = false
    local hasMana = HasMana(primaryPower)
    if hasMana then
        UpdatePower(frame.mana, MANA)
        frame.mana:Show()
    else
        frame.mana:Hide()
    end

    frame.power:ClearAllPoints()
    if hasMana then
        frame.power:SetPoint("BOTTOMLEFT", frame.mana, "TOPLEFT", 0, BAR_GAP)
    else
        frame.power:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT")
    end
    if primaryPower ~= MANA then
        local color = PowerBarColor and (PowerBarColor[powerToken] or PowerBarColor[primaryPower])
        if primaryPower == ENERGY then
            frame.power:SetStatusBarColor(1, 0.82, 0.1)
        elseif primaryPower == RAGE then
            frame.power:SetStatusBarColor(1, 0.15, 0.15)
        elseif color then
            frame.power:SetStatusBarColor(color.r, color.g, color.b)
        else
            frame.power:SetStatusBarColor(r, g, b)
        end
        UpdatePower(frame.power, primaryPower)
        frame.power:Show()
    else
        frame.power:Hide()
    end

    if primaryPower == ENERGY and (wt.currentClass == "DRUID" or wt.currentClass == "ROGUE") then
        local points
        if GetComboPoints then
            points = GetComboPoints("player", "target")
        else
            points = UnitPower("player", COMBO_POINTS)
        end
        for _, segment in ipairs(frame.combo.segments) do
            segment:SetValue(points)
        end
        frame.combo:Show()
    else
        frame.combo:Hide()
    end
    frame:Show()
end

-- The matched frame's width, or the configured width when matching is off or
-- the frame is missing, hidden or unreadable.
local function CurrentWidth()
    local cfg = db.druidResources
    if cfg.matchWidth then
        local target = _G[MATCH_FRAME]
        if target and target.GetWidth and target:IsShown() then
            local ok, w = pcall(target.GetWidth, target)
            if ok and not (issecretvalue and issecretvalue(w)) and type(w) == "number" and w >= 20 then
                return w
            end
        end
    end
    return cfg.width
end

local function ApplyLayout()
    local cfg = db.druidResources
    local width = CurrentWidth()
    frame:ClearAllPoints()
    frame:SetPoint(cfg.point, UIParent, cfg.relPoint, cfg.x, cfg.y)
    frame:SetSize(width, BAR_HEIGHT * 2 + BAR_GAP * 2 + COMBO_HEIGHT)
    frame.mana:SetSize(width, BAR_HEIGHT)
    frame.power:SetSize(width, BAR_HEIGHT)
    frame.combo:SetSize(width, COMBO_HEIGHT)
    frame.combo:SetPoint("BOTTOMLEFT", frame.power, "TOPLEFT", 0, BAR_GAP)
    local segmentWidth = (width - BAR_GAP * (COMBO_POINT_COUNT - 1)) / COMBO_POINT_COUNT
    for i, segment in ipairs(frame.combo.segments) do
        segment:SetSize(segmentWidth, COMBO_HEIGHT)
        segment:SetPoint("TOPLEFT", frame.combo, "TOPLEFT", (i - 1) * (segmentWidth + BAR_GAP), 0)
    end
end

-- The cooldown bar is created by EllesmereUI after this addon loads, so keep
-- looking for it for a while. Changes to its size and visibility are followed.
local function HookMatchFrame(attempt)
    if matchHooked or not db.druidResources.matchWidth then return end
    local target = _G[MATCH_FRAME]
    if target and target.HookScript then
        matchHooked = true
        local function Follow() if db.druidResources.matchWidth then ApplyLayout() end end
        target:HookScript("OnSizeChanged", Follow)
        target:HookScript("OnShow", Follow)
        target:HookScript("OnHide", Follow)
        ApplyLayout()
    elseif (attempt or 0) < 60 and C_Timer then
        C_Timer.After(1, function() HookMatchFrame((attempt or 0) + 1) end)
    end
end

local function SetMatchWidth(on)
    db.druidResources.matchWidth = on and true or false
    HookMatchFrame()
    ApplyLayout()
    if matchCB then matchCB:SetChecked(db.druidResources.matchWidth) end
    if widthSlider then
        widthSlider:SetEnabled(not db.druidResources.matchWidth)
        widthBox:SetEnabled(not db.druidResources.matchWidth)
    end
end

local function SetEnabled(enabled)
    db.druidResources.enabled = enabled and true or false
    if db.druidResources.enabled then
        Update()
    elseif not unlocked then
        frame:Hide()
    end
    if enableCB then enableCB:SetChecked(db.druidResources.enabled) end
end

local function CreatePowerBar(parent, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar:SetMinMaxValues(0, 1)

    local background = bar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0, 0, 0, 0.75)

    bar.valueText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.valueText:SetPoint("CENTER", bar, "CENTER", 0, 0)

    return bar
end

local function BuildFrame()
    frame = CreateFrame("Frame", "AloiseAurasResources", UIParent, "BackdropTemplate")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)

    frame.mana = CreatePowerBar(frame, { 0.15, 0.45, 1 })
    frame.mana:SetPoint("BOTTOMLEFT")
    frame.power = CreatePowerBar(frame, { 1, 0.82, 0.1 })
    frame.combo = CreateFrame("Frame", nil, frame)
    frame.combo.segments = {}
    for i = 1, COMBO_POINT_COUNT do
        local segment = CreatePowerBar(frame.combo, { 1, 0.35, 0.1 })
        -- Each range fills one point without inspecting potentially secret power.
        segment:SetMinMaxValues(i - 1, i)
        frame.combo.segments[i] = segment
    end

    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:RegisterEvent("PLAYER_TARGET_CHANGED")
    frame:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
    frame:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
    frame:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    frame:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    frame:SetScript("OnEvent", Update)

    frame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        db.druidResources.point = point
        db.druidResources.relPoint = relPoint
        db.druidResources.x = x
        db.druidResources.y = y
    end)
    frame:RegisterForDrag("LeftButton")

    -- Highlight and hint shown only while unlocked; drawn above the bars.
    frame.mover = CreateFrame("Frame", nil, frame)
    frame.mover:SetAllPoints(frame)
    frame.mover:SetFrameLevel(frame:GetFrameLevel() + 10)
    frame.mover:EnableMouse(false)
    local highlight = frame.mover:CreateTexture(nil, "OVERLAY")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.2, 0.6, 1, 0.35)
    local label = frame.mover:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    label:SetPoint("BOTTOM", frame, "TOP", 0, 4)
    label:SetText("Resource bars (drag to move)")
    frame.mover:Hide()
end

function M.OnInit(dbref)
    db = dbref
    BuildFrame()
    ApplyLayout()
    HookMatchFrame()
    if db.druidResources.enabled then
        Update()
    else
        frame:Hide()
    end
end

function M.BuildOptions(panel, anchor)
    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
    header:SetText("Resource tracker")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    sub:SetWidth(420)
    sub:SetJustifyH("LEFT")
    sub:SetText("Show your active resource and mana when you have a mana pool, with combo points for Rogues and Cat Druids. Use /aa unlock to move all addon displays, then /aa lock when done.")

    enableCB = CreateFrame("CheckButton", "AloiseAurasDruidResourcesCB", panel, "InterfaceOptionsCheckButtonTemplate")
    enableCB:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -8)
    enableCB.Text:SetText("Enable resource bars and combo points")
    enableCB:SetScript("OnClick", function(self)
        SetEnabled(self:GetChecked())
    end)

    widthSlider = CreateFrame("Slider", "AloiseAurasResourcesWidth", panel, "OptionsSliderTemplate")
    widthSlider:SetPoint("TOPLEFT", enableCB, "BOTTOMLEFT", 4, -24)
    widthSlider:SetMinMaxValues(100, 600)
    widthSlider:SetValueStep(1)
    widthSlider:SetObeyStepOnDrag(true)
    widthSlider:SetWidth(240)
    _G[widthSlider:GetName() .. "Low"]:SetText("100")
    _G[widthSlider:GetName() .. "High"]:SetText("600")
    widthSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value + 0.5)
        db.druidResources.width = value
        ApplyLayout()
        _G[self:GetName() .. "Text"]:SetText("Resource bar width: " .. value)
        if widthBox and not widthBox:HasFocus() then widthBox:SetText(tostring(value)) end
    end)

    widthBox = CreateFrame("EditBox", "AloiseAurasResourcesWidthBox", panel, "InputBoxTemplate")
    widthBox:SetSize(50, 20)
    widthBox:SetPoint("LEFT", widthSlider, "RIGHT", 16, 0)
    widthBox:SetAutoFocus(false)
    widthBox:SetNumeric(true)
    widthBox:SetMaxLetters(3)
    local function CommitWidth(self)
        local value = tonumber(self:GetText())
        if value then
            -- The slider clamps to its range and applies the width.
            widthSlider:SetValue(math.max(100, math.min(600, value)))
        end
        self:SetText(tostring(db.druidResources.width))
        self:ClearFocus()
    end
    widthBox:SetScript("OnEnterPressed", CommitWidth)
    widthBox:SetScript("OnEditFocusLost", function(self) self:SetText(tostring(db.druidResources.width)) end)
    widthBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    matchCB = CreateFrame("CheckButton", "AloiseAurasResourcesMatchCB", panel, "InterfaceOptionsCheckButtonTemplate")
    matchCB:SetPoint("TOPLEFT", widthSlider, "BOTTOMLEFT", -4, -16)
    matchCB.Text:SetText("Match width of EllesmereUI cooldown bar")
    matchCB:SetScript("OnClick", function(self) SetMatchWidth(self:GetChecked()) end)

    return matchCB
end

function M.RefreshOptions()
    if enableCB and db then
        enableCB:SetChecked(db.druidResources.enabled)
    end
    if widthSlider and db then
        widthSlider:SetValue(db.druidResources.width)
        _G[widthSlider:GetName() .. "Text"]:SetText("Resource bar width: " .. db.druidResources.width)
        widthBox:SetText(tostring(db.druidResources.width))
        matchCB:SetChecked(db.druidResources.matchWidth)
        widthSlider:SetEnabled(not db.druidResources.matchWidth)
        widthBox:SetEnabled(not db.druidResources.matchWidth)
    end
end

function M.SetUnlocked(on)
    if not frame then return end
    unlocked = on and true or false
    frame:EnableMouse(unlocked)
    frame.mover:SetShown(unlocked)
    if unlocked then
        -- Shown even when disabled or before power data exists, so it can be grabbed.
        frame:Show()
    elseif db.druidResources.enabled then
        Update()
    else
        frame:Hide()
    end
end

function M.HandleSlash(cmd, rest)
    if cmd ~= "resources" or not frame then return false end

    local action = (rest or ""):lower()
    if action == "unlock" then
        M.SetUnlocked(true)
        print("|cff33ff99AloiseAuras|r: resource bars unlocked. Drag to move; use /aa resources lock when done.")
    elseif action == "lock" then
        M.SetUnlocked(false)
        print("|cff33ff99AloiseAuras|r: resource bars locked.")
    elseif action == "on" then
        SetEnabled(true)
        print("|cff33ff99AloiseAuras|r: resource bars enabled.")
    elseif action == "off" then
        SetEnabled(false)
        print("|cff33ff99AloiseAuras|r: resource bars disabled.")
    else
        print("|cff33ff99AloiseAuras|r: usage: /aa resources unlock|lock|on|off")
    end
    return true
end

HA:RegisterModule("Resources", M)
