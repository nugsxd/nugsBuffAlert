--------------------------------------------------------------------------------
-- nugsSpec
-- Copyright (c) 2026 nugs. All Rights Reserved.
--
-- Which spec somebody is on WoW Forever, done once for every nugs addon.
--
-- CANONICAL COPY: shared/nugsSpec.lua in the workspace.
-- Do not edit the copy inside an addon. Edit this file and run:
--     node sync-shared.js
--
--------------------------------------------------------------------------------
-- WHY
--
-- Forever has talent points in three trees and no chosen specialization. Asked for one,
-- the client answers with a single id per CLASS (every priest is 1487), whatever the
-- points are in. So the tree with the most points is the spec. A tie goes to the tree
-- further left; no points at all is no spec.
--
-- Retail is left alone: IS_FOREVER is false there and callers keep asking the game.
--
-- USING IT
--
--   if ns.IS_FOREVER then
--       local id, name, index = ns.ForeverSpec()     -- nil with no points spent
--   end
--   ns.ForeverSpecs("PRIEST")      { { id, name }, ... } left to right, any class
--   ns.ForeverSpecClass(id)        class token, and whether id is the class-wide one
--   ns.WatchForeverSpec(fn)        fn() after the answer changes; never on retail
--
-- The ids are retail's for the matching spec (Combat is Outlaw's), so a setting or a
-- profile string pinned to a spec means the same thing on both games.
--
-- HOW THE POINTS ARE READ (Forever 1.60.1, checked 2026-12-21)
--
-- The way Blizzard's own talent window fills in the number over each tree, in
-- Blizzard_PlayerSpells/Camelot/ClassTalents, RefreshTreeHeaders. The three trees are
-- groups inside one trait tree, handed over left to right.
--------------------------------------------------------------------------------
local _, ns = ...

local toc = GetBuildInfo and select(4, GetBuildInfo())
ns.IS_FOREVER = type(toc) == "number" and toc < 100000

local SPECS = {
    WARRIOR = { { id = 71,  name = "Arms" },          { id = 72,  name = "Fury" },         { id = 73,  name = "Protection" } },
    PALADIN = { { id = 65,  name = "Holy" },          { id = 66,  name = "Protection" },   { id = 70,  name = "Retribution" } },
    HUNTER  = { { id = 253, name = "Beast Mastery" }, { id = 254, name = "Marksmanship" }, { id = 255, name = "Survival" } },
    ROGUE   = { { id = 259, name = "Assassination" }, { id = 260, name = "Combat" },       { id = 261, name = "Subtlety" } },
    PRIEST  = { { id = 256, name = "Discipline" },    { id = 257, name = "Holy" },         { id = 258, name = "Shadow" } },
    SHAMAN  = { { id = 262, name = "Elemental" },     { id = 263, name = "Enhancement" },  { id = 264, name = "Restoration" } },
    MAGE    = { { id = 62,  name = "Arcane" },        { id = 63,  name = "Fire" },         { id = 64,  name = "Frost" } },
    WARLOCK = { { id = 265, name = "Affliction" },    { id = 266, name = "Demonology" },   { id = 267, name = "Destruction" } },
    DRUID   = { { id = 102, name = "Balance" },       { id = 103, name = "Feral" },        { id = 105, name = "Restoration" } },
}

-- The one id per class the client itself answers with. Settings saved before this file
-- existed can hold these, and they mean the class rather than any spec of it.
local CLASS_WIDE = {
    [1482] = "MAGE",  [1484] = "DRUID",  [1485] = "HUNTER",  [1486] = "PALADIN", [1487] = "PRIEST",
    [1488] = "ROGUE", [1489] = "SHAMAN", [1490] = "WARLOCK", [1491] = "WARRIOR",
}

local classOf = {}
for class, list in pairs(SPECS) do
    for _, spec in ipairs(list) do classOf[spec.id] = class end
end

function ns.ForeverSpecs(class)
    return class and SPECS[class] or {}
end

function ns.ForeverSpecClass(id)
    if not id then return nil end
    if CLASS_WIDE[id] then return CLASS_WIDE[id], true end
    return classOf[id], false
end

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- The place of the tree with the most points, 0 with none spent, nil when the client
-- cannot say yet.
local function BiggestTree()
    local S, T = C_SpecializationInfo, C_Traits
    local configID = S.GetCombatConfigIDForSpecGroup(Plain(S.GetActiveSpecGroup()) or 1)
    local config = configID and T.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return nil end

    local ids, place = {}, {}
    for i, tree in ipairs(T.GetGroupDisplayInfoByTreeID(treeID) or {}) do
        ids[i] = tree.groupID
        place[tree.groupID] = i
    end
    if #ids == 0 then return nil end

    local best, most = 0, 0
    for _, group in ipairs(T.GetGroupCurrencyInfo(configID, ids) or {}) do
        local at = place[group.traitNodeGroupID]
        local currency = group.currencyInfos and group.currencyInfos[1]
        local spent = currency and Plain(currency.spent) or 0
        if at and spent > 0 and (spent > most or (spent == most and at < best)) then
            best, most = at, spent
        end
    end
    return best
end

-- Kept between talent changes: alerts ask on every aura event.
local known

function ns.ForeverSpec()
    if not ns.IS_FOREVER then return nil end
    if not known then
        local ok, place = pcall(BiggestTree)
        known = ok and place or nil
    end
    local _, class = UnitClass("player")
    local spec = known and ns.ForeverSpecs(class)[known]
    if not spec then return nil end
    return spec.id, spec.name, known
end

local watchers = {}
function ns.WatchForeverSpec(fn)
    if ns.IS_FOREVER then watchers[#watchers + 1] = fn end
end

if ns.IS_FOREVER then
    -- Nobody is told anything before the world is there: an addon may still be setting up.
    local last, ready
    local function Check()
        known = nil
        if not ready then return end
        local id = ns.ForeverSpec()
        if id == last then return end
        last = id
        for _, fn in ipairs(watchers) do fn() end
    end

    local queued = false
    local events = CreateFrame("Frame")
    for _, event in ipairs({
        "PLAYER_ENTERING_WORLD", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE",
        "TRAIT_CONFIG_UPDATED", "TRAIT_CONFIG_LIST_UPDATED", "ACTIVE_COMBAT_CONFIG_CHANGED",
    }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_ENTERING_WORLD" then ready = true end
        Check()
        -- And once more when things have settled: the point counts can arrive after
        -- the event that announces them.
        if queued or not C_Timer then return end
        queued = true
        C_Timer.After(0.5, function() queued = false; Check() end)
    end)
end
