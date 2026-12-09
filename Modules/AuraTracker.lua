-- AloiseAuras - Aura trackers (class-neutral)
-- Data-driven buff tracker icons. Each entry below becomes an always-visible
-- icon: normal while the buff is up, desaturated with a pulsing glow while it is
-- missing, plus a reversed cooldown swipe and centered countdown when it has a
-- duration. Under 12.1 the aura state is secret in combat, so each tracker holds
-- its last out-of-combat reading during a fight.

local HA = AloiseAuras
local wt = HA.private
local M = {}

--------------------------------------------------------------------------------
-- Tracker list: add a buff by adding one entry.
--   key     = unique id (used for saved settings and /aa aura <key>)
--   label   = display name in options and the drag hint
--   spellID = detect by aura spell id (most reliable); OR
--   name    = detect by buff name; a number resolves that spell's localized name
--   icon      = optional icon override: a file ID number or a texture path string
--   iconSpell = optional spell id to borrow the icon from
--   class   = optional class token to restrict to (e.g. "DRUID")
--   size/x/y/point/relPoint = default icon size and position
--------------------------------------------------------------------------------
local trackers = {
    {
        key = "wellfed", label = "Well Fed",
        name = 19705,
        size = 41, x = 245, y = 0,
    }
}

local DEFAULT_POINT, DEFAULT_REL = "CENTER", "CENTER"

M.defaults = { auraTrackers = {} }
for _, t in ipairs(trackers) do
    M.defaults.auraTrackers[t.key] = {
        enabled = true,
        point = t.point or DEFAULT_POINT,
        relPoint = t.relPoint or DEFAULT_REL,
        x = t.x or 0,
        y = t.y or 0,
        size = t.size or 64,
    }
end

local db
local active = {}
local optionRows
local inCombat = false

--------------------------------------------------------------------------------
-- Detection
--------------------------------------------------------------------------------
local function ResolveName(n)
    if type(n) == "number" then return HA.Spell.Name(n) end
    if type(n) == "string" then return n end
    return nil
end

local function ResolveIcon(t)
    if t.icon ~= nil then return t.icon end -- file ID number or texture path
    if t.iconSpell then return HA.Spell.Texture(t.iconSpell) end
    if t.spellID then return HA.Spell.Texture(t.spellID) end
    if type(t.name) == "number" then return HA.Spell.Texture(t.name) end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- A spell-specific result overrides the broad aura secrecy predicate.
local function AurasSecret(t)
    local secrets = C_Secrets
    local spellID = t and (t.spellID or (type(t.name) == "number" and t.name))
    if spellID and secrets and secrets.ShouldSpellAuraBeSecret then
        local ok, secret = pcall(secrets.ShouldSpellAuraBeSecret, spellID)
        if ok then return secret and true or false end
    end
    if secrets and secrets.ShouldAurasBeSecret then
        local ok, secret = pcall(secrets.ShouldAurasBeSecret)
        if ok and secret then return true end
    end
    return InCombatLockdown() and true or false
end

-- Returns expirationTime and duration (both 0 if no duration), or nil if absent.
local function GetAura(t)
    if t.spellID then
        if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
            local ok, data = pcall(C_UnitAuras.GetPlayerAuraBySpellID, t.spellID)
            if ok and data then return data.expirationTime or 0, data.duration or 0 end
        end
        return nil
    end

    local wanted = t._name
    if not wanted or wanted == "" then return nil end
    if AuraUtil and AuraUtil.FindAuraByName then
        local ok, name, _, _, _, duration, expirationTime = pcall(AuraUtil.FindAuraByName, wanted, "player", "HELPFUL")
        if ok and name ~= nil then return expirationTime or 0, duration or 0 end
    end
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or not data then break end
            if data.name == wanted then return data.expirationTime or 0, data.duration or 0 end
        end
    end
    return nil
end

local function RefreshState(t)
    local exp, dur = GetAura(t)
    t.up = exp ~= nil
    t.expiration = exp or 0
    t.duration = dur or 0
end

--------------------------------------------------------------------------------
-- Icon frame
--------------------------------------------------------------------------------
local function ApplyLayout(t)
    local f, cfg = t.frame, t.cfg
    f:ClearAllPoints()
    f:SetPoint(cfg.point, UIParent, cfg.relPoint, cfg.x, cfg.y)
    f:SetSize(cfg.size, cfg.size)
    f.timer:SetFont("Fonts\\FRIZQT__.TTF", math.max(10, cfg.size * 0.28), "OUTLINE")

    local g = cfg.size * 0.4
    f.glow:ClearAllPoints()
    f.glow:SetPoint("TOPLEFT", f, "TOPLEFT", -g, g)
    f.glow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", g, -g)
end

local function SetGlow(t, on)
    local f = t.frame
    if on then
        f.glow:Show()
        if not f.glowAnim:IsPlaying() then f.glowAnim:Play() end
    else
        f.glowAnim:Stop()
        f.glow:Hide()
    end
end

local function FormatTime(remaining)
    if remaining >= 3600 then
        return string.format("%dh", math.floor(remaining / 3600))
    elseif remaining >= 60 then
        return string.format("%dm", math.floor(remaining / 60))
    end
    return string.format("%ds", math.ceil(remaining))
end

local UpdateIcon

-- Keep the last-known state while secret; cached expiration cannot establish
-- that the aura ended because it may have been refreshed while unreadable.
local function UpdateTimerText(t)
    local f = t.frame
    if not t.up or t.expiration <= 0 then
        f.timer:SetText("")
        return
    end
    if AurasSecret(t) then return end
    local remaining = t.expiration - GetTime()
    if remaining <= 0 then
        t.up = false
        t.expiration = 0
        UpdateIcon(t)
        return
    end
    f.timer:SetText(FormatTime(remaining))
end

function UpdateIcon(t)
    if t.configMode then return end
    local f, cfg = t.frame, t.cfg

    if not cfg.enabled then
        SetGlow(t, false)
        f.cd:Clear()
        f.timer:SetText("")
        f:Hide()
        return
    end

    f.tex:Show()
    f:Show()
    if t.up then
        f.tex:SetDesaturated(false)
        SetGlow(t, false)
        if t.duration > 0 and t.expiration > 0 then
            f.cd:SetCooldown(t.expiration - t.duration, t.duration)
        else
            f.cd:Clear()
        end
        UpdateTimerText(t)
    else
        f.tex:SetDesaturated(true)
        SetGlow(t, true)
        f.cd:Clear()
        f.timer:SetText("")
    end
end

local function SetConfigMode(t, on)
    local f = t.frame
    t.configMode = on
    if on then
        f:EnableMouse(true)
        f.drag:EnableMouse(true)
        f.label:Show()
        f.timer:SetText("")
        f.cd:Clear()
        f.tex:Show()
        f.tex:SetDesaturated(true)
        SetGlow(t, true)
        f:Show()
    else
        f:EnableMouse(false)
        f.drag:EnableMouse(false)
        f.label:Hide()
        f.tex:SetDesaturated(false)
        UpdateIcon(t)
    end
end

local function BuildIcon(t)
    local f = CreateFrame("Frame", "AloiseAurasTracker_" .. t.key, UIParent, "BackdropTemplate")
    t.frame = f
    f:SetFrameStrata("MEDIUM")
    f:EnableMouse(false)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:Hide()

    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints()
    f.tex:SetTexture(t._icon)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    f.border = f:CreateTexture(nil, "OVERLAY")
    f.border:SetPoint("TOPLEFT", -2, 2)
    f.border:SetPoint("BOTTOMRIGHT", 2, -2)
    f.border:SetColorTexture(0, 0, 0, 1)
    f.border:SetDrawLayer("BACKGROUND")

    f.glow = f:CreateTexture(nil, "OVERLAY")
    f.glow:SetTexture("Interface\\SpellActivationOverlay\\IconAlert")
    f.glow:SetTexCoord(0.00781250, 0.50781250, 0.27734375, 0.52734375)
    f.glow:SetBlendMode("ADD")
    f.glow:Hide()

    local ag = f.glow:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    local pulseOut = ag:CreateAnimation("Alpha")
    pulseOut:SetFromAlpha(1.0)
    pulseOut:SetToAlpha(0.35)
    pulseOut:SetDuration(0.6)
    pulseOut:SetOrder(1)
    local pulseIn = ag:CreateAnimation("Alpha")
    pulseIn:SetFromAlpha(0.35)
    pulseIn:SetToAlpha(1.0)
    pulseIn:SetDuration(0.6)
    pulseIn:SetOrder(2)
    f.glowAnim = ag

    f.cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
    f.cd:SetAllPoints(f)
    f.cd:SetHideCountdownNumbers(true)
    f.cd:SetDrawBling(false)
    f.cd:SetReverse(true)

    -- Parented to the swipe so the centered text stays above it.
    f.timer = f.cd:CreateFontString(nil, "OVERLAY")
    f.timer:SetFont("Fonts\\FRIZQT__.TTF", 18, "OUTLINE")
    f.timer:SetPoint("CENTER", f, "CENTER", 0, 0)

    f:SetScript("OnUpdate", function(self, elapsed)
        self.acc = (self.acc or 0) + elapsed
        if self.acc < 0.1 then return end
        self.acc = 0
        if not t.configMode then UpdateTimerText(t) end
    end)

    f.drag = CreateFrame("Frame", nil, f)
    f.drag:SetAllPoints()
    f.drag:EnableMouse(false)
    f.drag:RegisterForDrag("LeftButton")
    f.drag:SetScript("OnDragStart", function() f:StartMoving() end)
    f.drag:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, relPoint, x, y = f:GetPoint(1)
        t.cfg.point = point
        t.cfg.relPoint = relPoint
        t.cfg.x = x
        t.cfg.y = y
        ApplyLayout(t)
    end)

    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
    f.label:SetText(t.label .. " (drag to move)")
    f.label:Hide()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterUnitEvent("UNIT_AURA", "player")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    end

    for _, t in ipairs(active) do
        -- Aura reads are forbidden while secret (combat/encounter/M+/PvP), so only
        -- refresh when allowed and hold the cached state otherwise.
        if not AurasSecret(t) then RefreshState(t) end
        UpdateIcon(t)
    end
end)

--------------------------------------------------------------------------------
-- Module interface
--------------------------------------------------------------------------------
function M.OnInit(dbref)
    db = dbref
    db.auraTrackers = db.auraTrackers or {}

    -- One-time migration from the standalone Well Fed module's settings.
    if type(db.wellFed) == "table" and db.auraTrackers.wellfed then
        local old, new = db.wellFed, db.auraTrackers.wellfed
        new.point = old.point or new.point
        new.relPoint = old.relPoint or new.relPoint
        new.x = old.x or new.x
        new.y = old.y or new.y
        new.size = old.size or new.size
        if old.enabled ~= nil then new.enabled = old.enabled end
        db.wellFed = nil
    end

    for _, t in ipairs(trackers) do
        if (not t.class or t.class == wt.currentClass) and db.auraTrackers[t.key] then
            t.cfg = db.auraTrackers[t.key]
            t._name = (not t.spellID) and ResolveName(t.name) or nil
            t._icon = ResolveIcon(t)
            BuildIcon(t)
            ApplyLayout(t)
            if not AurasSecret(t) then RefreshState(t) end
            UpdateIcon(t)
            active[#active + 1] = t
        end
    end
end

function M.BuildOptions(panel, anchor)
    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
    header:SetText("Aura trackers")

    local last = header
    optionRows = {}
    for _, t in ipairs(active) do
        local cb = CreateFrame("CheckButton", "AloiseAurasTrackerCB_" .. t.key, panel, "InterfaceOptionsCheckButtonTemplate")
        cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -8)
        cb.Text:SetText("Enable " .. t.label)
        cb:SetScript("OnClick", function(self)
            t.cfg.enabled = self:GetChecked() and true or false
            UpdateIcon(t)
        end)

        local slider = CreateFrame("Slider", "AloiseAurasTrackerSize_" .. t.key, panel, "OptionsSliderTemplate")
        slider:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 4, -24)
        slider:SetMinMaxValues(32, 256)
        slider:SetValueStep(1)
        slider:SetObeyStepOnDrag(true)
        slider:SetWidth(240)
        _G[slider:GetName() .. "Low"]:SetText("32")
        _G[slider:GetName() .. "High"]:SetText("256")
        _G[slider:GetName() .. "Text"]:SetText(t.label .. " size")
        slider:SetScript("OnValueChanged", function(self, value)
            value = math.floor(value + 0.5)
            t.cfg.size = value
            ApplyLayout(t)
            _G[self:GetName() .. "Text"]:SetText(t.label .. " size: " .. value)
        end)

        optionRows[t.key] = { cb = cb, slider = slider }
        last = slider
    end

    return last
end

function M.RefreshOptions()
    if not optionRows then return end
    for _, t in ipairs(active) do
        local row = optionRows[t.key]
        if row then
            row.cb:SetChecked(t.cfg.enabled)
            row.slider:SetValue(t.cfg.size)
            _G[row.slider:GetName() .. "Text"]:SetText(t.label .. " size: " .. t.cfg.size)
        end
    end
end

local function FindTracker(key)
    for _, t in ipairs(active) do
        if t.key == key then return t end
    end
end

function M.SetUnlocked(on)
    for _, t in ipairs(active) do SetConfigMode(t, on) end
end

function M.HandleSlash(cmd, rest)
    if cmd ~= "aura" then return false end

    local key, action = (rest or ""):match("^(%S*)%s*(%S*)")
    key = key and key:lower() or ""

    if key == "unlock" or key == "lock" then
        local on = key == "unlock"
        M.SetUnlocked(on)
        print("|cff33ff99AloiseAuras|r: aura trackers " .. (on and "unlocked. Drag to move." or "locked."))
        return true
    end

    if key == "" or key == "list" then
        local names = {}
        for _, t in ipairs(active) do names[#names + 1] = t.key end
        if #names == 0 then
            print("|cff33ff99AloiseAuras|r: no aura trackers active.")
        else
            print("|cff33ff99AloiseAuras|r: aura trackers: " .. table.concat(names, ", "))
        end
        return true
    end

    local t = FindTracker(key)
    if not t then
        print(("|cff33ff99AloiseAuras|r: no aura tracker '%s'."):format(key))
        return true
    end

    action = action and action:lower() or ""
    if action == "unlock" then
        SetConfigMode(t, true)
        print(("|cff33ff99AloiseAuras|r: %s unlocked. Drag to move."):format(t.label))
    elseif action == "lock" then
        SetConfigMode(t, false)
        print(("|cff33ff99AloiseAuras|r: %s locked."):format(t.label))
    elseif action == "on" then
        t.cfg.enabled = true
        UpdateIcon(t)
        if optionRows and optionRows[t.key] then optionRows[t.key].cb:SetChecked(true) end
        print(("|cff33ff99AloiseAuras|r: %s enabled."):format(t.label))
    elseif action == "off" then
        t.cfg.enabled = false
        UpdateIcon(t)
        if optionRows and optionRows[t.key] then optionRows[t.key].cb:SetChecked(false) end
        print(("|cff33ff99AloiseAuras|r: %s disabled."):format(t.label))
    else
        print("|cff33ff99AloiseAuras|r: usage: /aa aura <key> unlock|lock|on|off")
    end
    return true
end

HA:RegisterModule("AuraTracker", M)
