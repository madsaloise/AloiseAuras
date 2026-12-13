-- AloiseAuras - Target debuff trackers
-- Shows an icon while a debuff (from any caster) is missing from the current
-- hostile target. The icon is desaturated out of combat and in full colour with
-- a pulsing glow in combat.
--
-- On WoW Forever, aura data is secret during combat, so this module never reads
-- aura data in Lua (no UNIT_AURA scanning, no C_UnitAuras lookups). It uses the
-- client's native AuraContainer widget, the same mechanism ForeverAuras uses:
-- an invisible one-button aura group whose container is 1px wide while no
-- matching debuff is on the target and widens when one is. A clipping frame
-- anchored to the container's right edge holds the icon and collapses to zero
-- width when the container widens, so the client hides the icon by itself.
-- Lua decides only public things: tracker enabled, target exists, hostile, alive.

local HA = AloiseAuras
local wt = HA.private
local M = {}

--------------------------------------------------------------------------------
-- Tracker list: add a target debuff tracker by adding one entry.
--   key      = unique id (used for saved settings and /aa debuff <key>)
--   label    = display name in options and the drag hint
--   spellIDs = debuff spell IDs to look for (any rank, any caster)
--   icon     = optional icon override: a file ID number or a texture path;
--              defaults to the first spell's icon
--   class    = optional class token or list of tokens to restrict to
--   sound    = optional sound file ID (number) or path played when the debuff
--              falls off the target in combat; defaults to the raid warning
--   size/x/y/point/relPoint = default icon size and position
--------------------------------------------------------------------------------
local trackers = {
    {
        key = "jow", label = "Judgement of Wisdom",
        spellIDs = { 20355 },
        class = "DRUID",
        size = 41, x = 245, y = -50,
    },
}

local UNIT = "target"
local FILTER = "HARMFUL"
local PRESENCE_GROUP = "AAPresence"
local DEFAULT_POINT, DEFAULT_REL = "CENTER", "CENTER"
local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"
local DEFAULT_SOUND = 567397 -- Sound\Interface\RaidWarning.ogg

M.defaults = { targetDebuffs = {} }
for _, t in ipairs(trackers) do
    M.defaults.targetDebuffs[t.key] = {
        enabled = true,
        sound = false,
        point = t.point or DEFAULT_POINT,
        relPoint = t.relPoint or DEFAULT_REL,
        x = t.x or 0,
        y = t.y or 0,
        size = t.size or 41,
    }
end

local db
local active = {}
local optionRows
local unlockButton
local unlocked = false
local inCombat = false
local nativeWarned = false

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------
local function Print(msg)
    print("|cff33ff99AloiseAuras|r: " .. msg)
end

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

-- Calls a widget method under pcall. Frames tied to native aura containers can
-- refuse writes under the client's aura restrictions.
local function Try(obj, method, ...)
    if not obj or not obj[method] then return false end
    return (pcall(obj[method], obj, ...))
end

local function MatchesClass(t)
    if t.class == nil then return true end
    if type(t.class) == "string" then return t.class == wt.currentClass end
    for _, c in ipairs(t.class) do
        if c == wt.currentClass then return true end
    end
    return false
end

-- An empty map would match every debuff, so a tracker without IDs matches nothing.
local function CandidateFilters(t)
    local map = {}
    for _, id in ipairs(t.spellIDs or {}) do map[id] = true end
    if next(map) == nil then map[1] = true end
    return { includeSpellIDs = map }
end

local function ResolveIcon(t)
    if t.icon ~= nil then return t.icon end
    local first = t.spellIDs and t.spellIDs[1]
    local tex = first and HA.Spell.Texture(first)
    if tex and not IsSecret(tex) then return tex end
    return QUESTION_MARK
end

-- A secret answer counts as the default rather than guessing.
local function Check(fn, default, ...)
    if not fn then return default end
    local ok, v = pcall(fn, ...)
    if not ok or IsSecret(v) then return default end
    return v and true or false
end

-- Public target state only; no aura data.
local function TargetEligible()
    if not Check(UnitExists, false, UNIT) then return false end
    if Check(UnitIsDeadOrGhost, false, UNIT) then return false end
    if not Check(UnitCanAttack, false, "player", UNIT) then return false end
    return Check(UnitIsEnemy, true, "player", UNIT)
end

local function LoadNative()
    if C_AddOns and C_AddOns.IsAddOnLoaded and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
    end
    return CustomAuraContainerAuraProcessingPolicy ~= nil
end

-- How far the clip reaches past the icon, so the glow is not cut off.
local function Margin(size)
    return math.ceil(size * 0.5) + 8
end

--------------------------------------------------------------------------------
-- Look
--------------------------------------------------------------------------------
local function AddGlow(owner)
    local glow = owner:CreateTexture(nil, "OVERLAY")
    glow:SetTexture("Interface\\SpellActivationOverlay\\IconAlert")
    glow:SetTexCoord(0.00781250, 0.50781250, 0.27734375, 0.52734375)
    glow:SetBlendMode("ADD")

    local ag = glow:CreateAnimationGroup()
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
    glow:Hide()
    return glow, ag
end

local function PlaceGlow(glow, anchor, size)
    local g = size * 0.4
    glow:ClearAllPoints()
    glow:SetPoint("TOPLEFT", anchor, "TOPLEFT", -g, g)
    glow:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", g, -g)
end

local function SetGlow(glow, anim, on)
    if on then
        glow:Show()
        if not anim:IsPlaying() then anim:Play() end
    else
        anim:Stop()
        glow:Hide()
    end
end

local function BuildIconParts(owner, icon)
    local tex = owner:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(owner)
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tex:SetTexture(icon)
    tex:SetDesaturated(true)

    local border = owner:CreateTexture(nil, "BACKGROUND")
    border:SetPoint("TOPLEFT", owner, "TOPLEFT", -2, 2)
    border:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 2, -2)
    border:SetColorTexture(0, 0, 0, 1)

    local glow, anim = AddGlow(owner)
    return tex, glow, anim
end

--------------------------------------------------------------------------------
-- Native presence container + clip
--------------------------------------------------------------------------------
local function BuildNative(t)
    local f = t.frame
    local ok, presence = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate")
    if not ok or not presence then return false, presence end
    presence:SetEnabled(false)
    presence:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    Try(presence, "EnableMouse", false)
    presence:SetPoint("TOPLEFT", f, "TOPLEFT")

    local size = t.cfg.size
    local added, why = pcall(presence.AddAuraGroup, presence, PRESENCE_GROUP, FILTER, {
        candidateFilters = CandidateFilters(t),
        maxFrameCount = 1,
        layout = { elementWidth = size + 1 + 2 * Margin(size), elementHeight = size },
        initializeFrame = function(button)
            -- Draws nothing; only the container's width matters.
            local s = t.cfg.size
            button:SetSize(s + 1 + 2 * Margin(s), s)
            button:SetAlpha(0)
            button:EnableMouse(false)
        end,
    })
    if not added then
        presence:Hide()
        return false, why
    end
    Try(presence, "SetUnit", UNIT)
    presence:Hide()

    -- Frames anchored to a container that owns an aura group must opt out of
    -- untrusted layout scripts.
    local clip = CreateFrame("Frame", nil, f, "DisableUntrustedLayoutScriptsTemplate")
    clip:SetClipsChildren(true)
    if clip.SetRoundLayoutToNearestPixel then clip:SetRoundLayoutToNearestPixel(true) end
    clip:EnableMouse(false)
    clip:SetFrameLevel(f:GetFrameLevel() + 2)
    clip:Hide()

    local content = CreateFrame("Frame", nil, clip)
    content:SetAllPoints(f)
    content:EnableMouse(false)
    content.icon, content.glow, content.glowAnim = BuildIconParts(content, t._icon)

    t.presence, t.clip, t.content = presence, clip, content
    return true
end

--------------------------------------------------------------------------------
-- Layout and visibility
--------------------------------------------------------------------------------
local function ApplyLayout(t)
    local f, size = t.frame, t.cfg.size
    f:ClearAllPoints()
    f:SetPoint(t.cfg.point, UIParent, t.cfg.relPoint, t.cfg.x, t.cfg.y)
    f:SetSize(size, size)
    PlaceGlow(f.previewGlow, f, size)

    if t.presence then
        local margin = Margin(size)
        local ok = pcall(function()
            t.presence:SetAuraGroupLayout(PRESENCE_GROUP, { elementWidth = size + 1 + 2 * margin, elementHeight = size })
            local clip = t.clip
            clip:ClearAllPoints()
            -- Empty: the container is 1px wide and the clip spans icon + margin.
            -- Matched: the container's right edge meets the clip's right edge.
            clip:SetPoint("TOPLEFT", t.presence, "TOPRIGHT", -1 - margin, margin)
            clip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", margin, -margin)
            PlaceGlow(t.content.glow, t.content, size)
        end)
        if not ok then t.pending = true end
    end
end

-- Grey out of combat; colour and glow in combat.
local function ApplyCombatLook(t)
    local c = t.content
    if not c then return end
    local ok = Try(c.icon, "SetDesaturated", not inCombat)
    ok = pcall(SetGlow, c.glow, c.glowAnim, inCombat) and ok
    if not ok then t.pending = true end
end

-- reread asks the client to scan the unit again: after a target change the
-- "target" token points at another unit, and the client otherwise only
-- re-reads the container on UNIT_AURA.
local function Update(t, reread)
    if not t.frame then return end
    local shown = t.cfg.enabled and not unlocked and t.native and TargetEligible() or false
    local presence = t.presence
    if presence then
        if presence:IsShown() ~= shown then Try(presence, "SetShown", shown) end
        if t.presenceOn ~= shown then
            Try(presence, "SetEnabled", shown)
            t.presenceOn = shown
            if shown then Try(presence, "UpdateAllAuras") end
        elseif shown and reread then
            Try(presence, "UpdateAllAuras")
        end
        -- A disabled container keeps its last width, so the clip hides with it.
        Try(t.clip, "SetShown", shown)
    end
    t.frame:SetShown(t.cfg.enabled or unlocked)
end

local function UpdateAll(reread)
    for _, t in ipairs(active) do Update(t, reread) end
end

local function SetUnlocked(on)
    unlocked = on and true or false
    for _, t in ipairs(active) do
        local f = t.frame
        f:EnableMouse(unlocked)
        f.label:SetShown(unlocked)
        f.previewHolder:SetShown(unlocked)
        SetGlow(f.previewGlow, f.previewGlowAnim, unlocked)
        Update(t, true)
    end
    if unlockButton then unlockButton:SetText(unlocked and "Lock icons" or "Unlock icons") end
end

--------------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------------
local function BuildFrame(t)
    local f = CreateFrame("Frame", "AloiseAurasTargetDebuff_" .. t.key, UIParent)
    t.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(false)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        t.cfg.point, t.cfg.relPoint, t.cfg.x, t.cfg.y = point, relPoint, x, y
        ApplyLayout(t)
    end)

    t._icon = ResolveIcon(t)

    -- Drag preview, shown only while unlocked.
    local holder = CreateFrame("Frame", nil, f)
    holder:SetAllPoints(f)
    holder:EnableMouse(false)
    f.preview, f.previewGlow, f.previewGlowAnim = BuildIconParts(holder, t._icon)
    holder:Hide()
    f.previewHolder = holder

    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
    f.label:SetText(t.label .. " (drag to move)")
    f.label:Hide()

    if LoadNative() then
        local ok, err = BuildNative(t)
        t.native = ok
        if not ok and not nativeWarned then
            nativeWarned = true
            Print("target debuff tracking unavailable, the client refused a native aura container: " .. tostring(err))
        end
    elseif not nativeWarned then
        nativeWarned = true
        Print("target debuff tracking unavailable: this client has no native aura containers.")
    end
    ApplyLayout(t)
    ApplyCombatLook(t)
end

--------------------------------------------------------------------------------
-- Combat sound
--------------------------------------------------------------------------------
-- The client plays the sound itself when a tracked debuff is removed from the
-- target (C_UnitAuras.AddAuraSound, as ForeverAuras uses), so nothing secret
-- is read. It is registered only while in combat.
local function SoundAvailable()
    return C_UnitAuras and C_UnitAuras.AddAuraSound and C_UnitAuras.RemoveAuraSound
        and Enum and Enum.UnitAuraSoundTrigger and Enum.UnitAuraSoundTrigger.Removed ~= nil
end

local function ClearSound(t)
    for _, id in ipairs(t.soundIDs or {}) do pcall(C_UnitAuras.RemoveAuraSound, id) end
    t.soundIDs = nil
end

local function ApplySound(t)
    local want = inCombat and t.cfg.enabled and t.cfg.sound and t.native and SoundAvailable()
    if not want then
        if t.soundIDs then ClearSound(t) end
        t.soundError = nil
        return
    end
    if t.soundIDs then return end
    t.soundIDs, t.soundError = {}, nil
    local file = t.sound or DEFAULT_SOUND
    for _, spellID in ipairs(t.spellIDs or {}) do
        local ok, id = pcall(C_UnitAuras.AddAuraSound, Enum.UnitAuraSoundTrigger.Removed, {
            unitToken = UNIT, spellID = spellID,
            soundFileName = type(file) == "string" and file or nil,
            soundFileID = type(file) == "number" and file or nil,
            outputChannel = "Master",
        })
        if ok and id then
            t.soundIDs[#t.soundIDs + 1] = id
        else
            t.soundError = tostring(id)
        end
    end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
-- Aura changes need no handling: the native container follows UNIT_AURA by
-- itself. These events only cover combat state and public target state.
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterUnitEvent("UNIT_FLAGS", UNIT)
ev:RegisterUnitEvent("UNIT_HEALTH", UNIT)
ev:RegisterUnitEvent("UNIT_FACTION", UNIT)
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        inCombat = event == "PLAYER_REGEN_DISABLED"
        for _, t in ipairs(active) do
            if not inCombat and t.pending then
                -- Retry writes the client refused under restrictions.
                t.pending = nil
                ApplyLayout(t)
            end
            ApplyCombatLook(t)
            ApplySound(t)
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        inCombat = InCombatLockdown() and true or false
        for _, t in ipairs(active) do ApplyCombatLook(t); ApplySound(t) end
    end
    UpdateAll(event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD")
end)

--------------------------------------------------------------------------------
-- Module interface
--------------------------------------------------------------------------------
function M.OnInit(dbref)
    db = dbref
    db.targetDebuffs = db.targetDebuffs or {}
    inCombat = InCombatLockdown() and true or false
    for _, t in ipairs(trackers) do
        if MatchesClass(t) and db.targetDebuffs[t.key] then
            t.cfg = db.targetDebuffs[t.key]
            BuildFrame(t)
            active[#active + 1] = t
            Update(t, true)
        end
    end
end

local function SetEnabled(t, on)
    t.cfg.enabled = on and true or false
    Update(t, true)
    ApplySound(t)
    if optionRows and optionRows[t.key] then optionRows[t.key].cb:SetChecked(t.cfg.enabled) end
end

local function SetSound(t, on)
    t.cfg.sound = on and true or false
    ApplySound(t)
    if optionRows and optionRows[t.key] then optionRows[t.key].sound:SetChecked(t.cfg.sound) end
end

function M.BuildOptions(panel, anchor)
    if #active == 0 then return anchor end
    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
    header:SetText("Target debuff trackers")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    sub:SetWidth(420)
    sub:SetJustifyH("LEFT")
    sub:SetText("Shows an icon while the debuff is missing from your hostile target. Grey out of combat, coloured in combat.")

    unlockButton = CreateFrame("Button", "AloiseAurasTargetDebuffUnlock", panel, "UIPanelButtonTemplate")
    unlockButton:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -8)
    unlockButton:SetSize(120, 22)
    unlockButton:SetText(unlocked and "Lock icons" or "Unlock icons")
    unlockButton:SetScript("OnClick", function() SetUnlocked(not unlocked) end)

    local last = unlockButton
    optionRows = {}
    for _, t in ipairs(active) do
        local cb = CreateFrame("CheckButton", "AloiseAurasTargetDebuffCB_" .. t.key, panel, "InterfaceOptionsCheckButtonTemplate")
        cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -8)
        cb.Text:SetText("Enable " .. t.label)
        cb:SetScript("OnClick", function(self) SetEnabled(t, self:GetChecked()) end)

        local sound = CreateFrame("CheckButton", "AloiseAurasTargetDebuffSound_" .. t.key, panel, "InterfaceOptionsCheckButtonTemplate")
        sound:SetPoint("LEFT", cb, "RIGHT", 200, 0)
        sound:SetEnabled(SoundAvailable() and true or false)
        sound.Text:SetText(SoundAvailable() and "Sound when it falls off in combat" or "Sound (not supported by this client)")
        sound:SetScript("OnClick", function(self) SetSound(t, self:GetChecked()) end)

        local slider = CreateFrame("Slider", "AloiseAurasTargetDebuffSize_" .. t.key, panel, "OptionsSliderTemplate")
        slider:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 4, -24)
        slider:SetMinMaxValues(16, 128)
        slider:SetValueStep(1)
        slider:SetObeyStepOnDrag(true)
        slider:SetWidth(240)
        _G[slider:GetName() .. "Low"]:SetText("16")
        _G[slider:GetName() .. "High"]:SetText("128")
        slider:SetScript("OnValueChanged", function(self, value)
            value = math.floor(value + 0.5)
            t.cfg.size = value
            ApplyLayout(t)
            _G[self:GetName() .. "Text"]:SetText(t.label .. " size: " .. value)
        end)

        optionRows[t.key] = { cb = cb, sound = sound, slider = slider }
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
            row.sound:SetChecked(t.cfg.sound)
            row.slider:SetValue(t.cfg.size)
            _G[row.slider:GetName() .. "Text"]:SetText(t.label .. " size: " .. t.cfg.size)
        end
    end
end

M.SetUnlocked = SetUnlocked

local function FindTracker(key)
    for _, t in ipairs(active) do
        if t.key == key then return t end
    end
end

function M.HandleSlash(cmd, rest)
    if cmd ~= "debuff" then return false end

    local key, action = (rest or ""):match("^(%S*)%s*(%S*)")
    key = key and key:lower() or ""

    if key == "unlock" or key == "lock" then
        SetUnlocked(key == "unlock")
        Print("target debuff trackers " .. (key == "unlock" and "unlocked. Drag to move." or "locked."))
        return true
    end

    if key == "" or key == "list" then
        local names = {}
        for _, t in ipairs(active) do names[#names + 1] = t.key end
        Print(#names == 0 and "no target debuff trackers active." or ("target debuff trackers: " .. table.concat(names, ", ")))
        return true
    end

    local t = FindTracker(key)
    if not t then
        Print(("no target debuff tracker '%s'."):format(key))
        return true
    end

    action = action and action:lower() or ""
    if action == "on" or action == "off" then
        SetEnabled(t, action == "on")
        Print(("%s %s."):format(t.label, action == "on" and "enabled" or "disabled"))
    elseif action == "sound" then
        SetSound(t, not t.cfg.sound)
        Print(("%s combat sound %s."):format(t.label, t.cfg.sound and "on" or "off"))
    elseif action == "status" then
        Print(("%s: %s, native %s, target eligible %s, in combat %s, sound %s (%d registered%s)%s"):format(
            t.label, t.cfg.enabled and "enabled" or "disabled", tostring(t.native),
            tostring(TargetEligible()), tostring(inCombat),
            t.cfg.sound and "on" or "off", #(t.soundIDs or {}),
            t.soundError and (", error: " .. t.soundError) or "",
            t.pending and ", writes pending until combat ends" or ""))
    else
        Print("usage: /aa debuff unlock|lock, /aa debuff <key> on|off|sound|status")
    end
    return true
end

HA:RegisterModule("TargetDebuffTracker", M)
