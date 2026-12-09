-- AloiseAuras - Trainer auto-buy module
-- When a class/profession trainer opens, automatically buy every available
-- service whose base name matches an entry in the user's whitelist.
--
-- WoW Forever = Classic content on the retail interface, so the Classic
-- trainer API (GetNumTrainerServices / GetTrainerServiceInfo /
-- BuyTrainerService) is what we target here.

local HA = AloiseAuras
local wt = HA.private
local M = {}

M.defaults = {
    trainer = {
        enabled = true,
        -- The class's default auto-buy spells are derived live from the loaded
        -- spell table, never stored. We only persist the user's deltas, keyed by
        -- lowercase name: defaults they switched off, and extras they added.
        optOut = {},
        extra = {},
    },
}

local db

--------------------------------------------------------------------------------
-- Whitelist helpers
--------------------------------------------------------------------------------
local function NormalizeName(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then return nil end
    return s:lower()
end

-- Accepts a spell name OR a numeric spell ID. Returns the resolved base name
-- (lowercased) or nil if it can't be resolved.
local function ResolveEntry(input)
    local id = tonumber(input)
    if id then
        local name = HA.Spell.Name(id)
        return NormalizeName(name)
    end
    return NormalizeName(input)
end

-- Set of lowercase default spell names for the currently loaded class, built
-- once from wt.SpellsByLevel (only the matching class's file populates it).
local classDefaults
local function ClassDefaults()
    if classDefaults then return classDefaults end
    classDefaults = {}
    if wt and wt.SpellsByLevel then
        for _, entries in pairs(wt.SpellsByLevel) do
            for _, entry in ipairs(entries) do
                if entry.train then
                    local norm = NormalizeName(HA.Spell.Name(entry.id))
                    if norm then classDefaults[norm] = true end
                end
            end
        end
    end
    return classDefaults
end

-- Effective whitelist = (class defaults minus opt-outs) plus user extras.
local function IsWhitelisted(name)
    if not name then return false end
    if db.trainer.extra[name] then return true end
    if db.trainer.optOut[name] then return false end
    return ClassDefaults()[name] == true
end

local function SetWhitelisted(name, want)
    if not name then return end
    if ClassDefaults()[name] then
        db.trainer.optOut[name] = (not want) and true or nil
        db.trainer.extra[name] = nil
    else
        db.trainer.extra[name] = want and true or nil
        db.trainer.optOut[name] = nil
    end
end

local function EffectiveList()
    local out = {}
    for name in pairs(ClassDefaults()) do
        if not db.trainer.optOut[name] then out[#out + 1] = name end
    end
    for name in pairs(db.trainer.extra) do out[#out + 1] = name end
    table.sort(out)
    return out
end

local function AddEntry(input)
    local name = ResolveEntry(input)
    if not name then return false, "could not resolve" end
    if IsWhitelisted(name) then return false, "already in list" end
    SetWhitelisted(name, true)
    return true, name
end

local function RemoveEntry(input)
    local name = ResolveEntry(input)
    if not name then return false, "could not resolve" end
    if not IsWhitelisted(name) then return false, "not in list" end
    SetWhitelisted(name, false)
    return true, name
end

--------------------------------------------------------------------------------
-- Trainer scan + buy
--------------------------------------------------------------------------------
-- Names already bought this trainer visit, cleared on TRAINER_SHOW.
local attemptedThisVisit = {}

local function EnsureAvailableFilter()
    -- Some clients hide "unavailable" / "used" by default; make sure available
    -- services are shown so GetNumTrainerServices returns them.
    if SetTrainerServiceTypeFilter then
        pcall(SetTrainerServiceTypeFilter, "available", 1)
    end
end

local function BuyMatchingServices()
    if not db.trainer.enabled then return end
    if not GetNumTrainerServices or not GetTrainerServiceInfo or not BuyTrainerService then return end

    EnsureAvailableFilter()

    -- Single forward pass. The service list only refreshes on TRAINER_UPDATE,
    -- not synchronously after a buy, so a restart loop would re-buy the same
    -- index forever (this crashed the client). attemptedThisVisit stops us from
    -- re-buying across the TRAINER_UPDATE events that each purchase triggers.
    local bought = 0
    local n = GetNumTrainerServices() or 0
    for i = 1, n do
        -- This build returns name, category, icon (category is the 2nd value).
        local name, category = GetTrainerServiceInfo(i)
        if name and category == "available" then
            local norm = NormalizeName(name)
            if norm and IsWhitelisted(norm) and not attemptedThisVisit[norm] then
                attemptedThisVisit[norm] = true
                if pcall(BuyTrainerService, i) then
                    bought = bought + 1
                    print(("|cff33ff99AloiseAuras|r: trained %s."):format(name))
                end
            end
        end
    end

    if bought > 0 then
        print(("|cff33ff99AloiseAuras|r: bought %d trainer service(s)."):format(bought))
    end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("TRAINER_SHOW")
ev:RegisterEvent("TRAINER_UPDATE")
ev:SetScript("OnEvent", function(_, event)
    if event == "TRAINER_SHOW" then
        wipe(attemptedThisVisit)
    end
    BuyMatchingServices()
end)

--------------------------------------------------------------------------------
-- Module interface
--------------------------------------------------------------------------------
function M.OnInit(dbref)
    db = dbref
    db.trainer.optOut = db.trainer.optOut or {}
    db.trainer.extra = db.trainer.extra or {}

    -- One-time migration off the old account-wide snapshot model. Defaults are
    -- now dynamic, so we keep only names that aren't a current-class default as
    -- user extras (e.g. professions) and drop the obsolete seed bookkeeping.
    if type(db.trainer.spells) == "table" then
        for _, name in ipairs(db.trainer.spells) do
            if type(name) == "string" and not ClassDefaults()[name] then
                db.trainer.extra[name] = true
            end
        end
        db.trainer.spells = nil
    end
    db.trainer.seeded = nil
    db.trainer.seededClasses = nil
end

local enableCB, spellCheckboxes

local function RefreshList()
    if spellCheckboxes then
        for _, cb in ipairs(spellCheckboxes) do
            cb:SetChecked(IsWhitelisted(cb.norm))
        end
    end
end

local spellListPopup

local function BuildSpellListPopup()
    if spellListPopup then return spellListPopup end
    if not (wt and wt.SpellsByLevel) then return nil end

    local f = CreateFrame("Frame", "AloiseAurasTrainerSpellPopup", UIParent, "BackdropTemplate")
    f:SetSize(460, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
    end
    f:Hide()

    local title = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Class spell list (check to auto-buy)")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    local scroll = CreateFrame("ScrollFrame", "AloiseAurasTrainerScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -40)
    scroll:SetPoint("BOTTOMRIGHT", -34, 16)

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(400, 1)
    scroll:SetScrollChild(child)

    spellCheckboxes = {}
    local y = 4

    local levels = {}
    for lvl in pairs(wt.SpellsByLevel) do levels[#levels + 1] = lvl end
    table.sort(levels)

    for _, lvl in ipairs(levels) do
        local lvlFS = child:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        lvlFS:SetPoint("TOPLEFT", 0, -y)
        lvlFS:SetText(("|cffffd100Level %d|r"):format(lvl))
        y = y + 20

        for _, entry in ipairs(wt.SpellsByLevel[lvl]) do
            local name = HA.Spell.Name(entry.id)
            local icon = HA.Spell.Texture(entry.id)
            if name then
                local cb = CreateFrame("CheckButton", nil, child, "InterfaceOptionsCheckButtonTemplate")
                cb:SetPoint("TOPLEFT", 12, -y)
                local iconStr = icon and ("|T" .. icon .. ":16:16:0:0|t ") or ""
                cb.Text:SetText(iconStr .. name .. ("  |cff888888(%d)|r"):format(entry.id))
                cb.norm = name:lower()
                cb:SetScript("OnClick", function(self)
                    SetWhitelisted(cb.norm, self:GetChecked() and true or false)
                    RefreshList()
                end)
                spellCheckboxes[#spellCheckboxes + 1] = cb
                y = y + 22
            end
        end
        y = y + 6
    end

    child:SetHeight(math.max(y, 1))
    RefreshList()

    spellListPopup = f
    return f
end

function M.BuildOptions(panel, anchor)
    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -20)
    header:SetText("Trainer auto-buy")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    sub:SetWidth(420)
    sub:SetJustifyH("LEFT")
    sub:SetText("When you open a trainer, automatically buy any available service whose name matches your whitelist. Check spells below, or add extras (e.g. professions) by name/ID.")

    enableCB = CreateFrame("CheckButton", "AloiseAurasTrainerCB", panel, "InterfaceOptionsCheckButtonTemplate")
    enableCB:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -8)
    enableCB.Text:SetText("Enable trainer auto-buy")
    enableCB:SetScript("OnClick", function(self)
        db.trainer.enabled = self:GetChecked() and true or false
    end)

    local listBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    listBtn:SetSize(200, 24)
    listBtn:SetPoint("TOPLEFT", enableCB, "BOTTOMLEFT", 0, -16)
    listBtn:SetText("Class spell list...")
    listBtn:SetScript("OnClick", function()
        local p = BuildSpellListPopup()
        if p then
            if p:IsShown() then p:Hide() else p:Show() end
        end
    end)

    return listBtn
end

function M.RefreshOptions()
    if not enableCB then return end
    enableCB:SetChecked(db.trainer.enabled)
    RefreshList()
end

--------------------------------------------------------------------------------
-- Slash: /aa train [add|remove|list|clear|on|off] [arg]
--------------------------------------------------------------------------------
function M.HandleSlash(cmd, rest)
    if cmd ~= "train" then return false end

    local sub, arg = rest:match("^(%S+)%s*(.-)$")
    sub = sub and sub:lower() or ""

    if sub == "add" and arg ~= "" then
        local ok, msg = AddEntry(arg)
        if ok then
            print(("|cff33ff99AloiseAuras|r: added \"%s\" to trainer whitelist."):format(msg))
            RefreshList()
        else
            print("|cff33ff99AloiseAuras|r: " .. msg)
        end
    elseif sub == "remove" and arg ~= "" then
        local ok, msg = RemoveEntry(arg)
        if ok then
            print(("|cff33ff99AloiseAuras|r: removed \"%s\" from trainer whitelist."):format(msg))
            RefreshList()
        else
            print("|cff33ff99AloiseAuras|r: " .. msg)
        end
    elseif sub == "list" or sub == "" then
        local list = EffectiveList()
        if #list == 0 then
            print("|cff33ff99AloiseAuras|r: trainer whitelist is empty.")
        else
            print("|cff33ff99AloiseAuras|r: trainer whitelist: " .. table.concat(list, ", "))
        end
    elseif sub == "clear" then
        wipe(db.trainer.extra)
        wipe(db.trainer.optOut)
        for name in pairs(ClassDefaults()) do db.trainer.optOut[name] = true end
        RefreshList()
        print("|cff33ff99AloiseAuras|r: trainer whitelist cleared.")
    elseif sub == "on" then
        db.trainer.enabled = true
        if enableCB then enableCB:SetChecked(true) end
        print("|cff33ff99AloiseAuras|r: trainer auto-buy enabled.")
    elseif sub == "off" then
        db.trainer.enabled = false
        if enableCB then enableCB:SetChecked(false) end
        print("|cff33ff99AloiseAuras|r: trainer auto-buy disabled.")
    else
        print("|cff33ff99AloiseAuras|r: usage: /aa train add|remove|list|clear|on|off [name-or-id]")
    end
    return true
end

HA:RegisterModule("Trainer", M)
