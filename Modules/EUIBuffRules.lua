-- AloiseAuras - EllesmereUI buff rules
-- Hides EllesmereUI Cooldown Manager "Always Show" placeholders for buffs a
-- talent makes irrelevant. It flips EllesmereUI's own per-icon "Always Show
-- Buff" setting (spellSettingsBuff[key].alwaysShow) to "off" while the talent
-- is taken, and puts the previous value back when it is not.
--
-- Uses EllesmereUI internals (not a public API), so every access is guarded
-- and the module does nothing if EllesmereUI changes them. Only buffs that
-- already have a per-icon EllesmereUI entry are touched: set "Always Show Buff"
-- on the icon in EllesmereUI once, and this module manages it from then on.

local HA = AloiseAuras
local wt = HA.private
local M = {}

--------------------------------------------------------------------------------
-- Rules: add a rule by adding one entry.
--   class  = class token the rule applies to (e.g. "ROGUE", "DRUID"); rules
--            for other classes are ignored
--   label  = display name for status output
--   buffs  = buff spell IDs (any rank); EllesmereUI entries are also matched
--            by the spell name of these IDs, so other ranks are found too
--   talent = the talent's spell ID (any rank); the buff is hidden while that
--            talent is taken in your committed build
--------------------------------------------------------------------------------
local rules = {
    { class = "ROGUE", label = "Slice and Dice", buffs = { 5171, 6774 }, talent = 16511 }, -- Hemorrhage
    { class = "ROGUE", label = "Rupture", buffs = { 1943, 8639, 8640, 11273, 11274, 11275 }, talent = 13877 }, -- Blade Flurry
    { class = "ROGUE", label = "Garrote", buffs = { 703, 8631, 8632, 8633, 11289, 11290 }, talent = 13877 }, -- Blade Flurry
}

-- The rules for the current character's class.
local function ClassRules()
    local list = {}
    for _, rule in ipairs(rules) do
        if rule.class == wt.currentClass then list[#list + 1] = rule end
    end
    return list
end

local BAR_KEY = "buffs"
local NONE = "__none" -- saved marker for "no per-icon value" (nil can't be stored)

M.defaults = { euiBuffRules = { enabled = true, saved = {} } }

local db
local enableCB
local pending = false
local scheduled = false

local function Print(msg)
    print("|cff33ff99AloiseAuras|r: " .. msg)
end

local function EUI()
    local reg = EllesmereUI and EllesmereUI._ModuleNS
    local ns = reg and reg["EllesmereUICooldownManager"]
    if ns and ns.GetSpellSettingsStore and ns.GetActiveSpecKey and ns.QueueReanchor then
        return ns
    end
end

local function Known(id)
    if IsPlayerSpell then
        local ok, v = pcall(IsPlayerSpell, id)
        if ok and v then return true end
    end
    if IsSpellKnown then
        local ok, v = pcall(IsSpellKnown, id)
        if ok and v then return true end
    end
    return false
end

-- Committed state only, the same test EllesmereUI's talent conditions use: a
-- pick staged in the talent UI but not applied does not count. A granted rank
-- (activeRank above ranksPurchased) cannot be staged, so it counts.
local function NodeTaken(info)
    local committed = info.entryIDsWithCommittedRanks
    if committed and #committed > 0 then return true end
    return (info.activeRank or 0) > (info.ranksPurchased or 0)
end

-- Reads the active talent build: talent spell name -> { nodeID, taken }.
-- On WoW Forever the three vanilla trees are groups in the config's one trait
-- tree; other clients may list several trees, so every tree is read. Matching
-- by name covers every rank of a talent. Returns nil if the build is unreadable.
local function ReadTalentNodes()
    if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo) then return nil end
    local ok, result = pcall(function()
        local configID = C_ClassTalents.GetActiveConfigID()
        local config = configID and C_Traits.GetConfigInfo(configID)
        if not config or not config.treeIDs then return nil end
        local nodes = {}
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
                local info = C_Traits.GetNodeInfo(configID, nodeID)
                if info and info.isVisible then
                    for _, entryID in ipairs(info.entryIDs or {}) do
                        local entry = C_Traits.GetEntryInfo(configID, entryID)
                        local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                        local name = def and def.spellID and HA.Spell.Name(def.spellID)
                        if name then
                            local committed = info.entryIDsWithCommittedRanks
                            local taken
                            if #(info.entryIDs or {}) > 1 then
                                -- Choice node: only the picked side counts.
                                taken = committed and committed[1] == entryID or false
                            else
                                taken = NodeTaken(info)
                            end
                            local prev = nodes[name]
                            if not prev or (taken and not prev.taken) then
                                nodes[name] = { nodeID = nodeID, taken = taken }
                            end
                        end
                    end
                end
            end
        end
        return next(nodes) and nodes or nil
    end)
    return ok and result or nil
end

-- Returns taken (bool) and how it was decided: "node <id>" or "spell".
local function Talented(rule, nodes)
    local name = HA.Spell.Name(rule.talent)
    local node = nodes and name and nodes[name]
    if node then return node.taken, "node " .. node.nodeID end
    -- Fallback when the talent build cannot be read or has no such talent.
    return Known(rule.talent), "spell"
end

-- EllesmereUI keys per-icon entries by spell ID (or "c"..cooldownID for a few
-- collided buffs, which are not handled here). Match listed IDs, plus any key
-- whose spell name equals a listed buff's name, so unlisted ranks are covered.
local function MatchingKeys(rule, store)
    local ids, names = {}, {}
    for _, id in ipairs(rule.buffs) do
        ids[id] = true
        local n = HA.Spell.Name(id)
        if n then names[n] = true end
    end
    local keys = {}
    for key, entry in pairs(store) do
        if type(key) == "number" and key > 0 and type(entry) == "table" then
            if ids[key] or names[HA.Spell.Name(key) or false] then keys[#keys + 1] = key end
        end
    end
    table.sort(keys)
    return keys
end

-- Returns how many EllesmereUI entries were changed.
local function Apply()
    if not db or not db.euiBuffRules.enabled then return 0 end
    local ns = EUI()
    if not ns then return 0 end
    local specKey = ns.GetActiveSpecKey()
    local store = ns.GetSpellSettingsStore(BAR_KEY)
    if not specKey or specKey == "0" or not store then return 0 end

    local savedAll = db.euiBuffRules.saved
    savedAll[specKey] = savedAll[specKey] or {}
    local saved = savedAll[specKey]

    local changed = 0
    local nodes = ReadTalentNodes()
    for _, rule in ipairs(ClassRules()) do
        local hide = Talented(rule, nodes)
        for _, key in ipairs(MatchingKeys(rule, store)) do
            local entry = store[key]
            local current = rawget(entry, "alwaysShow")
            if hide then
                if current ~= "off" then
                    if saved[key] == nil then saved[key] = current == nil and NONE or current end
                    entry.alwaysShow = "off"
                    changed = changed + 1
                end
            elseif saved[key] ~= nil then
                local restore = saved[key]
                if restore == NONE then restore = nil end
                -- Only undo our own "off"; a value changed since is the user's.
                if current == "off" then
                    entry.alwaysShow = restore
                    changed = changed + 1
                end
                saved[key] = nil
            end
        end
    end
    if changed > 0 then pcall(ns.QueueReanchor) end
    return changed
end

-- Talent and spell events arrive in bursts; apply once, out of combat.
local function Schedule(delay)
    if InCombatLockdown() then
        pending = true
        return
    end
    if scheduled then return end
    scheduled = true
    C_Timer.After(delay or 0.3, function()
        scheduled = false
        if InCombatLockdown() then pending = true return end
        Apply()
    end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
    "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }) do
    -- Not every event exists on every client.
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
    if #ClassRules() == 0 then return end
    if event == "PLAYER_REGEN_ENABLED" then
        if pending then pending = false; Schedule() end
        return
    end
    -- EllesmereUI builds its bars after login; give it a moment the first time.
    Schedule(event == "PLAYER_ENTERING_WORLD" and 3 or 0.3)
end)

--------------------------------------------------------------------------------
-- Module interface
--------------------------------------------------------------------------------
function M.OnInit(dbref)
    db = dbref
    db.euiBuffRules.saved = db.euiBuffRules.saved or {}
end

local function SetEnabled(on)
    db.euiBuffRules.enabled = on and true or false
    if on then
        Schedule()
    else
        -- Hand every managed buff back to its previous setting.
        local ns = EUI()
        local specKey = ns and ns.GetActiveSpecKey()
        local store = ns and ns.GetSpellSettingsStore(BAR_KEY)
        local saved = specKey and db.euiBuffRules.saved[specKey]
        if store and saved and not InCombatLockdown() then
            for key, value in pairs(saved) do
                local entry = store[key]
                if type(entry) == "table" and rawget(entry, "alwaysShow") == "off" then
                    entry.alwaysShow = value ~= NONE and value or nil
                end
                saved[key] = nil
            end
            pcall(ns.QueueReanchor)
        end
    end
    if enableCB then enableCB:SetChecked(db.euiBuffRules.enabled) end
end

function M.BuildOptions(panel, anchor)
    if #ClassRules() == 0 then return anchor end
    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
    header:SetText("EllesmereUI buff rules")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    sub:SetWidth(420)
    sub:SetJustifyH("LEFT")
    sub:SetText("Turns off EllesmereUI's per-icon Always Show Buff for buffs your talents make irrelevant, and restores it otherwise. Set Always Show Buff on the icon in EllesmereUI first. /aa buffrules status")

    enableCB = CreateFrame("CheckButton", "AloiseAurasEUIBuffRulesCB", panel, "InterfaceOptionsCheckButtonTemplate")
    enableCB:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -8)
    enableCB.Text:SetText("Enable EllesmereUI buff rules")
    enableCB:SetScript("OnClick", function(self) SetEnabled(self:GetChecked()) end)
    return enableCB
end

function M.RefreshOptions()
    if enableCB and db then enableCB:SetChecked(db.euiBuffRules.enabled) end
end

local function Status()
    local classRules = ClassRules()
    if #classRules == 0 then
        Print(("buff rules: no rules for %s."):format(tostring(wt.currentClass)))
        return
    end
    local ns = EUI()
    if not ns then
        Print("buff rules: EllesmereUI Cooldown Manager not found (or its internals changed).")
        return
    end
    local specKey = ns.GetActiveSpecKey()
    local store = ns.GetSpellSettingsStore(BAR_KEY)
    local nodes = ReadTalentNodes()
    Print(("buff rules: %s, spec %s, EllesmereUI buff settings %s, talent tree %s"):format(
        db.euiBuffRules.enabled and "enabled" or "disabled", tostring(specKey), store and "found" or "missing",
        nodes and "read" or "unreadable (using spell check)"))
    for _, rule in ipairs(classRules) do
        local keys = store and MatchingKeys(rule, store) or {}
        local parts = {}
        for _, key in ipairs(keys) do
            parts[#parts + 1] = ("%d=%s"):format(key, tostring(rawget(store[key], "alwaysShow")))
        end
        local taken, how = Talented(rule, nodes)
        Print(("  %s: %s %s (%s) -> %s; entries: %s"):format(rule.label,
            HA.Spell.Name(rule.talent) or ("talent " .. rule.talent), taken and "taken" or "not taken", how,
            taken and "hide" or "show",
            #parts > 0 and table.concat(parts, ", ") or "none (set Always Show Buff on it in EllesmereUI)"))
    end
end

function M.HandleSlash(cmd, rest)
    if cmd ~= "buffrules" then return false end
    local action = (rest or ""):lower()
    if action == "apply" then
        if InCombatLockdown() then
            Print("buff rules: can't apply in combat.")
        else
            Print(("buff rules: %d EllesmereUI setting(s) changed."):format(Apply()))
        end
    elseif action == "on" or action == "off" then
        SetEnabled(action == "on")
        Print("buff rules " .. (action == "on" and "enabled." or "disabled; previous settings restored."))
    else
        Status()
    end
    return true
end

HA:RegisterModule("EUIBuffRules", M)
