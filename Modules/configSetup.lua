-- AloiseAuras - Setup config
-- All user-editable lists for the Setup module live here. This file only
-- declares data; Modules/Setup.lua reads it and does the work. The tables are
-- shared through the addon's private table (the second vararg), which is the
-- same for every file in the addon.

local _, wt = ...

wt.SetupConfig = {
    -- CVars to force. Keys are CVar names, values are the value to set. Values
    -- are applied as strings (SetCVar expects strings); numbers/booleans are
    -- coerced automatically.
    cvars = {
        --QOL
        ["profanityFilter"] = 0,
        ["autoLootDefault"] = 1,
        ["SpellQueueWindow"] = 400,
        ["showSwingTimer"] = 1,
        ["damageMeterEnabled"] = 1,
        ["Sound_MasterVolume"] = 0.05,
        ["statusText"] = 1,
        ["cameraSmoothStyle"] = 0,
        ["AutoPushSpellToActionBar"] = 0,
        ["questPOI"] = 1,

        --Nameplates
        ["nameplateMaxDistance"] = 60,
        ["nameplateShowEnemies"] = 1,
        ["nameplateShowEnemyPets"] = 1,
        ["nameplateShowEnemyTotems"] = 1,
        ["nameplateShowEnemyMinions"] = 1,
        ["nameplateShowEnemyGuardians"] = 1,
        ["nameplateShowFriendlyNpcs"] = 0,
        ["nameplateShowFriendlyPlayers"] = 0,
        ["nameplateShowFriendlyPlayerPets"] = 0,
        ["nameplateShowFriendlyPlayerTotems"] = 0,
        ["nameplateShowFriendlyPlayerMinions"] = 0,
        ["nameplateShowFriendlyPlayerGuardians"] = 0,
	["UnitNameHostleNPC"] = 1,
	["UnitNameInteractiveNPC"] = 1,
	["WorldTextMinSize"] = 20,

        --Frames (rest in edit mode)
        ["raidFramesDisplayClassColor"] = 1,
        ["raidFramesDisplayPowerBars"] = 1,
        ["raidOptionDisplayPets"] = 1,

        --other stuff
        ["assistAttack"] = 1,
        ["showTutorials"] = 0,
        ["cameraDistanceMaxZoomFactor"] = 2.6,
        ["scriptErrors"] = 1,
        ["WorldTextScale_v2"] = 1
        
    },

    -- Desired visibility in SetActionBarToggles order: bottom-left, bottom-right,
    -- right, left, MultiBar5, MultiBar6, MultiBar7. true = shown, nil = unchanged.
    actionBars = {
        [1] = true,
        [2] = true,
        [3] = true,
        [4] = true,
        [5] = false,
        [6] = false,
        [7] = false,
    },

    -- Default macro tab for entries that don't set `perCharacter`.
    -- true = character-specific tab, false = general (account) tab.
    perCharacter = true,

    -- Keybinds: bind a key to a button by its binding action name.
    --   key    = the key combo, e.g. "SHIFT-F", "CTRL-1", "BUTTON4"
    --   action = the button binding name. Valid names:
    --            ACTIONBUTTON1..12          = main bar
    --            MULTIACTIONBAR1BUTTON1..12 = bottom-left bar
    --            MULTIACTIONBAR2BUTTON1..12 = bottom-right bar
    --            MULTIACTIONBAR3BUTTON1..12 = right bar
    --            MULTIACTIONBAR4BUTTON1..12 = left bar
    -- Unbinds: clear any default key first, e.g. "BUTTON4", "SHIFT-MOUSEWHEELUP"
    unbinds = {
            "SHIFT-MOUSEWHEELUP",
            "SHIFT-UP",
            "SHIFT-6",
            "MOUSEWHEELDOWN",
            "SHIFT-DOWN",   
            "SHIFT-1",
            "SHIFT-2",
            "SHIFT-3",
            "SHIFT-4",
            "SHIFT-5"
    },

    keybinds = {
        --Settings
        { key = "ALT-F", action = "TOGGLEAUTORUN" },
        { key = "ALT-G", action = "TOGGLEPINGLISTENER" },
        { key = "MOUSEWHEELUP", action = "BONUSACTIONBUTTON1" },
        { key = "MOUSEWHEELDOWN", action = "BONUSACTIONBUTTON2" },
        { key = "ALT-MOUSEWHEELUP", action = "CAMERAZOOMIN" },
        { key = "ALT-MOUSEWHEELDOWN", action = "CAMERAZOOMOUT" },
        { key = "ALT-V", action = "NAMEPLATES" },

        --bars
        -- main bar (bottom bar)
        { key = "1", action = "ACTIONBUTTON1" },
        { key = "2", action = "ACTIONBUTTON2" },
        { key = "3", action = "ACTIONBUTTON3" },
        { key = "4", action = "ACTIONBUTTON4" },
        { key = "5", action = "ACTIONBUTTON5" },
        { key = "SHIFT-1", action = "ACTIONBUTTON6" },
        { key = "SHIFT-2", action = "ACTIONBUTTON7" },
        { key = "SHIFT-3", action = "ACTIONBUTTON8" },
        { key = "SHIFT-4", action = "ACTIONBUTTON9" },
        { key = "SHIFT-5", action = "ACTIONBUTTON10" },

        -- multibar 1 (bottom-left bar)
        { key = "F1", action = "MULTIACTIONBAR1BUTTON1" },
        { key = "F2", action = "MULTIACTIONBAR1BUTTON2" },
        { key = "F3", action = "MULTIACTIONBAR1BUTTON3" },
        { key = "F4", action = "MULTIACTIONBAR1BUTTON4" },
        { key = "F5", action = "MULTIACTIONBAR1BUTTON5" },
        { key = "Q", action = "MULTIACTIONBAR1BUTTON6" },
        { key = "SHIFT-Q", action = "MULTIACTIONBAR1BUTTON7" },
        { key = "CTRL-Q", action = "MULTIACTIONBAR1BUTTON8" },
        { key = "ALT-Q", action = "MULTIACTIONBAR1BUTTON9" },
        { key = "E", action = "MULTIACTIONBAR1BUTTON10" },
        { key = "SHIFT-E", action = "MULTIACTIONBAR1BUTTON11" },
        { key = "CTRL-E", action = "MULTIACTIONBAR1BUTTON12" },
        -- multibar 2 (bottom-right bar)
        { key = "ALT-E", action = "MULTIACTIONBAR2BUTTON1" },
        { key = "F", action = "MULTIACTIONBAR2BUTTON2" },
        { key = "SHIFT-F", action = "MULTIACTIONBAR2BUTTON3" },
        { key = "G", action = "MULTIACTIONBAR2BUTTON4" },
        { key = "SHIFT-G", action = "MULTIACTIONBAR2BUTTON5" },
        { key = "R", action = "MULTIACTIONBAR2BUTTON6" },
        { key = "SHIFT-R", action = "MULTIACTIONBAR2BUTTON7" },
        { key = "CTRL-R", action = "MULTIACTIONBAR2BUTTON8" },
        { key = "ALT-R", action = "MULTIACTIONBAR2BUTTON9" },
        { key = "T", action = "MULTIACTIONBAR2BUTTON10" },
        { key = "SHIFT-T", action = "MULTIACTIONBAR2BUTTON11" },
        { key = "½", action = "MULTIACTIONBAR2BUTTON12" },
        -- bar 3 (right bar)
        { key = "ALT-1", action = "MULTIACTIONBAR3BUTTON1" },
        { key = "ALT-2", action = "MULTIACTIONBAR3BUTTON2" },
        { key = "ALT-3", action = "MULTIACTIONBAR3BUTTON3" },
        { key = "ALT-4", action = "MULTIACTIONBAR3BUTTON4" },
        { key = "ALT-5", action = "MULTIACTIONBAR3BUTTON5" },
        { key = "V", action = "MULTIACTIONBAR3BUTTON6" },
        { key = "SHIFT-V", action = "MULTIACTIONBAR3BUTTON7" },
        { key = "SHIFT-C", action = "MULTIACTIONBAR3BUTTON8" },
        { key = "SHIFT-MOUSEWHEELUP", action = "MULTIACTIONBAR3BUTTON9" },
        { key = "SHIFT-MOUSEWHEELDOWN", action = "MULTIACTIONBAR3BUTTON10" },

    },

    -- Macros: create a macro and place it on an action bar slot.
    --   name  = macro name (also used to look it up / update it)
    --   icon  = intentionally fixed to "INV_Misc_QuestionMark" so the macro stays
    --           obvious until the spell is learned and the icon is changed manually
    --   body  = optional macro text override; by default this is generated as
    --           "#showtooltip\n/cast <name>"
    --   key    = optional keybind to look up in the keybinds list, e.g. "ALT-1"
    --   action = optional direct action bar button name, e.g. "ACTIONBUTTON1"
    --   replace = true to overwrite whatever is already in that slot; nil/false
    --             to skip placement when the slot is already occupied
    --   perCharacter = per-entry override of the default tab above
    --   class = optional class token, e.g. "HUNTER"; a table of class tokens
    --           is also accepted. Omit it to create the macro for every class.

    macros = {
        --HUNTER
        { name = "Mongoose Bite", class = "HUNTER", key = "1", replace = true },
        { name = "Aimed Shot", class = "HUNTER", key = "SHIFT-1", replace = true },
        { name = "Raptor Strike", class = "HUNTER", key = "2", replace = true },
        { name = "Explosive Trap", class = "HUNTER", key = "SHIFT-2", replace = true },
        { name = "!Auto Shot", class = "HUNTER", key = "3", replace = true },
        { name = "Revive Pet", class = "HUNTER", key = "SHIFT-4", replace = true },
        { name = "Immolation Trap", class = "HUNTER", key = "5", replace = true },
        { name = "Aspect of the Hawk", class = "HUNTER", key = "ALT-1", replace = true },
        { name = "Aspect of the Cheetah", class = "HUNTER", key = "ALT-2", replace = true },
        { name = "Arcane Shot", class = "HUNTER", key = "E", replace = true },
        { name = "Multi Shot", class = "HUNTER", key = "SHIFT-E", replace = true },
        { name = "Mend Pet", class = "HUNTER", key = "CTRL-E", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Mend Pet" },
        { name = "Wing Clip", class = "HUNTER", key = "ALT-Q", replace = true },
        { name = "Beast Training", class = "HUNTER", key = "F2", replace = true },
        { name = "Tame Beast", class = "HUNTER", key = "G", replace = true },
        { name = "Dismiss Beast", class = "HUNTER", key = "SHIFT-G", replace = true },
        { name = "Q", class = "HUNTER", key = "Q", replace = true },
        { name = "Hunter's Mark", class = "HUNTER", key = "SHIFT-Q", replace = true },
        { name = "Concussive Shot", class = "HUNTER", key = "CTRL-Q", replace = true },
        { name = "Bestial Wrath", class = "HUNTER", key = "R", replace = true },
        { name = "Feign Death", class = "HUNTER", key = "V", replace = true },
        { name = "Freezing Trap", class = "HUNTER", key = "SHIFT-F", replace = true },
        { name = "Frost Trap", class = "HUNTER", key = "SHIFT-5", replace = true },


        -- DRUID
        { name = "Entangling Roots", class = "DRUID", key = "V", replace = true },
        { name = "Shadowmeld", class = "DRUID", key = "SHIFT-1", replace = true },
        { name = "Elune's Light", class = "DRUID", key = "R", replace = true },
        { name = "Faerie Fire", class = "DRUID", key = "F", replace = true },
        { name = "Nature's Grasp", class = "DRUID", key = "CTRL-Q", replace = true },
        { name = "Wrath", class = "DRUID", key = "1", replace = true },
        { name = "Moonfire", class = "DRUID", key = "Q", replace = true },
        { name = "Mark of the Wild", class = "DRUID", key = "ALT-1", replace = true },
        { name = "Thorns", class = "DRUID", key = "ALT-2", replace = true },
        { name = "Revive", class = "DRUID", key = "SHIFT-T", replace = true },
        { name = "Healing Touch", class = "DRUID", key = "CTRL-E", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Healing Touch" },
        { name = "Rejuvenation", class = "DRUID", key = "SHIFT-E", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Rejuvenation" },
        { name = "Regrowth", class = "DRUID", key = "E", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Regrowth" },
        { name = "Tranquility", class = "DRUID", key = "F4", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Tranquility" },

        { name = "Remove Curse", class = "DRUID", key = "F2", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Remove Curse" },
        { name = "Abolish Poison", class = "DRUID", key = "F3", replace = true, body = "#showtooltip\n/cast [@mouseover,help,nodead][] Abolish Poison" },
        { name = "Hibernate", class = "DRUID", key = "G", replace = true },
        { name = "Rebirth", class = "DRUID", key = "SHIFT-G", replace = true },
        { name = "Barkskin", class = "DRUID", key = "ALT-Q", replace = true },

        { name = "Cat Form", class = "DRUID", key = "SHIFT-V", replace = true },
        { name = "Dash", class = "DRUID", key = "ALT-3", replace = true },
        { name = "Travel Form", class = "DRUID", key = "F3", replace = true },
    },


}
