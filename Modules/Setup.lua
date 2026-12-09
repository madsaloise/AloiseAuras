-- AloiseAuras - Setup module
-- Combines the CVar presets, keybinds, and macros
-- creation/placement into a single one-shot action. Nothing here runs on login;
-- it only fires on "/aa setup". Config lives in Modules/configSetup.lua.

local ADDON_NAME, wt = ...

local HA = AloiseAuras
local M = {}

local cfg = wt.SetupConfig or {}

--------------------------------------------------------------------------------
-- CVars
--------------------------------------------------------------------------------
local function ToCVarValue(v)
    if type(v) == "boolean" then return v and "1" or "0" end
    return tostring(v)
end

local function ApplyCVars()
    if type(cfg.cvars) ~= "table" then return end
    if type(SetCVar) ~= "function" then return end

    local applied = 0
    for name, value in pairs(cfg.cvars) do
        local target = ToCVarValue(value)
        if GetCVar(name) ~= target then
            local ok = pcall(SetCVar, name, target)
            if ok then
                applied = applied + 1
                print(("|cff33ff99AloiseAuras|r: set CVar %s = %s"):format(name, target))
            end
        end
    end

    if applied > 0 then
        print(("|cff33ff99AloiseAuras|r: applied %d CVar preset(s)."):format(applied))
    end
end

--------------------------------------------------------------------------------
-- Keybinds
--------------------------------------------------------------------------------
-- Binds a keybind entry's key as the PRIMARY key for a binding action (a button
-- name like "MULTIACTIONBAR1BUTTON1"). Because SetBinding only appends (making a
-- new key secondary when the action already has one), we clear the action's
-- current keys, bind ours first so it becomes key1, then restore the previous
-- keys behind it as secondaries. Returns true if a binding was set.
local function BindActionKey(entry)
    if type(entry.key) ~= "string" or entry.key == "" then return false end
    local action = entry.action
    if type(action) ~= "string" or action == "" then
        print(("|cff33ff99AloiseAuras|r: keybind for '%s' is missing an action name; skipping."):format(tostring(entry.key)))
        return false
    end

    local oldPrimary, oldSecondary = GetBindingKey(action)
    if oldPrimary == entry.key then return true end -- already primary

    if oldPrimary then pcall(SetBinding, oldPrimary, nil) end
    if oldSecondary then pcall(SetBinding, oldSecondary, nil) end

    local ok, bound = pcall(SetBinding, entry.key, action)
    if not (ok and bound) then
        -- Restore the previous bindings if ours failed to apply.
        if oldPrimary then pcall(SetBinding, oldPrimary, action) end
        if oldSecondary then pcall(SetBinding, oldSecondary, action) end
        return false
    end

    -- Keep the old keys as secondaries, dropping any that equal our new key.
    if oldPrimary and oldPrimary ~= entry.key then pcall(SetBinding, oldPrimary, action) end
    if oldSecondary and oldSecondary ~= entry.key then pcall(SetBinding, oldSecondary, action) end

    return true
end

local function UnbindKey(key)
    if type(key) ~= "string" or key == "" then return false end
    if not SetBinding then return false end

    local ok = pcall(SetBinding, key, nil)
    return ok and true or false
end

--------------------------------------------------------------------------------
-- Macros
--------------------------------------------------------------------------------
local function MacroMatchesClass(entry)
    if entry.class == nil then return true end

    if type(entry.class) == "string" then
        return entry.class:upper() == wt.currentClass
    end

    if type(entry.class) == "table" then
        for _, class in ipairs(entry.class) do
            if type(class) == "string" and class:upper() == wt.currentClass then
                return true
            end
        end
    end

    return false
end

-- Character-specific macros use indices above MAX_ACCOUNT_MACROS.
local function IsCharacterMacroIndex(index)
    return index > (MAX_ACCOUNT_MACROS or 120)
end

-- Creates the macro if it does not exist, otherwise updates it in place. If an
-- existing macro sits on the wrong tab (account vs character), it is deleted and
-- recreated on the desired tab, since EditMacro cannot move it. Returns the
-- macro index (or nil on failure).
local function EnsureMacro(entry)
    if type(entry.name) ~= "string" or entry.name == "" then return nil end
    local body = entry.body or ("#showtooltip\n/cast " .. entry.name)
    if type(body) ~= "string" then return nil end

    -- Always use the generic placeholder icon so the macro remains visible as a
    -- reminder until the ability is learned and the user swaps it manually.
    local icon = "INV_Misc_QuestionMark"
    local wantChar = entry.perCharacter
    if wantChar == nil then wantChar = cfg.perCharacter end
    wantChar = wantChar and true or false

    local index = GetMacroIndexByName(entry.name)

    if index and index > 0 then
        if IsCharacterMacroIndex(index) == wantChar then
            local ok = pcall(EditMacro, index, entry.name, icon, body)
            return ok and index or nil
        end
        -- Wrong tab: remove it so we can recreate on the desired one.
        pcall(DeleteMacro, index)
    end

    local ok, created = pcall(CreateMacro, entry.name, icon, body, wantChar or nil)
    if ok and created then
        return created
    end
    return nil
end

-- Drops the macro onto an action bar slot via the cursor. Skips occupied slots
-- unless entry.replace is set. Returns true if the macro was placed.
local function ActionForKey(key)
    if type(key) ~= "string" or key == "" then
        return nil
    end

    local action = GetBindingAction(key)

    if type(action) == "string" and action ~= "" then
        return action
    end

    return nil
end

local function ActionNameToSlot(action)
    if type(action) ~= "string" then return nil end

    local button = tonumber(action:match("^ACTIONBUTTON(%d+)$"))
    if button and button >= 1 and button <= 12 then
        return button
    end

    local bar, multiButton = action:match("^MULTIACTIONBAR([1-4])BUTTON(%d+)$")
    bar, multiButton = tonumber(bar), tonumber(multiButton)
    if not bar or not multiButton or multiButton < 1 or multiButton > 12 then
        return nil
    end

    local barStarts = {
        [1] = 61, -- bottom-left
        [2] = 49, -- bottom-right
        [3] = 25, -- right
        [4] = 37, -- left
    }
    return barStarts[bar] + multiButton - 1
end

local function PlaceMacroOnBar(entry, index)
    local action = entry.action or ActionForKey(entry.key)
    local slot = ActionNameToSlot(action) or tonumber(entry.slot)

    if not slot or slot < 1 or slot > 120 then
        return false
    end

    -- If replacement isn't requested, don't touch occupied slots.
    if not entry.replace and HasAction(slot) then
        return false
    end

    local ok = pcall(function()
        ClearCursor()

        -- Remove the existing action from the slot.
        if HasAction(slot) then
            PickupAction(slot)
            ClearCursor()
        end

        -- Put the generated macro into the slot.
        PickupMacro(index)
        PlaceAction(slot)
        ClearCursor()
    end)

    return ok and true or false
end

--------------------------------------------------------------------------------
-- Run
--------------------------------------------------------------------------------
local function RunSetup()
    if InCombatLockdown() then
        print("|cff33ff99AloiseAuras|r: can't run setup in combat.")
        return
    end

    ApplyCVars()

    if type(cfg.unbinds) == "table" then
        for _, key in ipairs(cfg.unbinds) do
            UnbindKey(key)
        end
    end

    
    -- Keybinds first, so macros land on slots whose keys already exist.
    
    local bound = 0
    for _, entry in ipairs(cfg.keybinds or {}) do
        if BindActionKey(entry) then
            bound = bound + 1
        end
    end
    if (bound > 0 or (type(cfg.unbinds) == "table" and #cfg.unbinds > 0)) and SaveBindings then
        pcall(SaveBindings, GetCurrentBindingSet and GetCurrentBindingSet() or 2)
    end

    local made, placed = 0, 0
    for _, entry in ipairs(cfg.macros or {}) do
        if MacroMatchesClass(entry) then
            local index = EnsureMacro(entry)
            if index then
                made = made + 1
                if PlaceMacroOnBar(entry, index) then
                    placed = placed + 1
                end
            else
                print(("|cff33ff99AloiseAuras|r: failed to create macro '%s'."):format(tostring(entry.name)))
            end
        end
    end

    print(("|cff33ff99AloiseAuras|r: setup done - bound %d key(s), created %d macro(s), placed %d on bars."):format(bound, made, placed))
    
end

--------------------------------------------------------------------------------
-- Module interface
--------------------------------------------------------------------------------

function M.BuildOptions(panel, anchor)
    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
    header:SetText("Setup")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    sub:SetWidth(420)
    sub:SetJustifyH("LEFT")
    sub:SetText("Applies CVars, keybinds, and macros in one pass. Action bar visibility stays under Blizzard settings to avoid tainting Edit Mode. Runs on demand via /aa setup.")

    local btn = CreateFrame("Button", "AloiseAurasSetupButton", panel, "UIPanelButtonTemplate")
    btn:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -8)
    btn:SetSize(120, 22)
    btn:SetText("Run setup")
    btn:SetScript("OnClick", RunSetup)

    return btn
end

function M.HandleSlash(cmd, rest)
    if cmd == "setup" then
        RunSetup()
        return true
    end
    return false
end

HA:RegisterModule("Setup", M)
