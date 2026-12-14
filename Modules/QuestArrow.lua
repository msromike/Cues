-------------------------------------------------------------------------------
--  Cues/Modules/QuestArrow.lua
--  "Quest arrow": Alt+right-click a quest in EllesmereUI's quest tracker and
--  TomTom's arrow points at where that quest goes next. Complete, or with no
--  objectives to do: whoever takes it in. Otherwise the nearest place to do an
--  objective still open: a mob to kill, an object to use, a mob or object that
--  drops an item, or an area to reach. Where things are comes from QuestieDB,
--  read through its public API; Questie itself can stay switched off. Each new
--  arrow replaces the last one Cues set.
--
--  Reads: the frame under the mouse at GLOBAL_MOUSE_UP. Ellesmere's quest row
--  carries kind ("quest") and id (the quest ID); out of combat the mouse is on
--  its click overlay, whose line field is that row. These are not a public
--  interface: an Ellesmere update that renames them stops the arrow, and the
--  chat line below says nothing was clicked.
--  Ellesmere: every right click on a quest opens its menu, so the menu is
--  closed the next frame through its public EllesmereUI.CloseContextMenu.
--  Optional: QuestieDB (GetLibQuestieDB, contract 6) and TomTom (AddWaypoint,
--  RemoveWaypoint). Without either, the click says which is missing in chat.
--  Saves: nothing but the module's on/off.
--  Touches nothing else.
-------------------------------------------------------------------------------
local ADDON, ns = ...
local Cues = ns.addon
local QuestArrow = Cues:NewModule("QuestArrow", "AceEvent-3.0")
local L = LibStub("AceLocale-3.0"):GetLocale(ADDON)

local MODULE = "QuestArrow"
local CONTRACT = 6 -- the QuestieDB contract this file is written against (QuestieDB_Forever.toc)
local FAR = 1e12   -- a spawn on another continent: only taken when nothing is on hers

Cues:RegisterModuleDefaults(MODULE, {
    enabled = true,
})

local function db() return Cues:ModuleDB(MODULE) end

-------------------------------------------------------------------------------
--  QuestieDB
-------------------------------------------------------------------------------
local lib, libWhy

local function Lib()
    if lib or libWhy then return lib, libWhy end
    if type(GetLibQuestieDB) ~= "function" then
        libWhy = L["QuestieDB is not loaded. Enable QuestieDB (Questie itself can stay off)."]
        return nil, libWhy
    end
    local got, message = GetLibQuestieDB(CONTRACT, ADDON)
    lib, libWhy = got, not got and (message or L["QuestieDB refused Cues' contract."]) or nil
    return lib, libWhy
end

local function Get(entity, id, field)
    local e = lib and lib[entity]
    return e and e.Get(id, field)
end

-- QuestieDB keeps places by area ID; TomTom and the map take UI map IDs. Its support file holds the
-- table as Lua source text ([[return {...}]]), with an override list in the same form (Questie's
-- display choices; 0 = no map), and is compiled once here: indexed as text it answered nothing,
-- and every quest read "no place" (2026-12-14).
local areaToMap

local function Compiled(source)
    if type(source) == "table" then return source end
    if type(source) ~= "string" then return {} end
    local chunk = loadstring(source)
    local ok, t = pcall(chunk or error)
    return ok and type(t) == "table" and t or {}
end

local function UiMap(areaId)
    if not areaToMap then
        local zone = lib and lib.Support and lib.Support.Get("ZoneDB")
        local private = zone and zone.private or {}
        areaToMap = Compiled(private.areaIdToUiMapId)
        for area, map in pairs(Compiled(private.areaIdToUiMapIdOverride)) do areaToMap[area] = map end
    end
    local map = areaToMap[areaId]
    return map and map ~= 0 and map or nil
end

-------------------------------------------------------------------------------
--  The nearest spawn
-------------------------------------------------------------------------------
-- Where she stands, as (continent, world position), or nil (an instance).
local function Here()
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    return C_Map.GetWorldPosFromMapPos(map, pos)
end

-- Best so far: {score, uiMap, x, y, title}. spawns: {[areaId] = {{x, y}, ...}}.
local function Consider(best, spawns, title, continent, here)
    if type(spawns) ~= "table" then return end
    for areaId, points in pairs(spawns) do
        local uiMap = UiMap(areaId)
        if uiMap and type(points) == "table" then
            for _, p in ipairs(points) do
                local x, y = p[1], p[2]
                if x and y and x >= 0 and y >= 0 then -- -1, -1 marks a spawn inside an instance
                    local score = FAR
                    if here then
                        local c, w = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(x / 100, y / 100))
                        if c == continent and w then
                            local dx, dy = w.x - here.x, w.y - here.y
                            score = dx * dx + dy * dy
                        end
                    end
                    if not best.score or score < best.score then
                        best.score, best.uiMap, best.x, best.y, best.title = score, uiMap, x, y, title
                    end
                end
            end
        end
    end
end

local function ConsiderNpc(best, id, title, continent, here)
    Consider(best, Get("Npc", id, "spawns"), title or Get("Npc", id, "name"), continent, here)
end

local function ConsiderObject(best, id, title, continent, here)
    Consider(best, Get("Object", id, "spawns"), title or Get("Object", id, "name"), continent, here)
end

-- An item: every mob and object that drops it, titled "<item>: <dropper>".
local function ConsiderItem(best, id, continent, here)
    local item = Get("Item", id, "name")
    for _, npc in ipairs(Get("Item", id, "npcDrops") or {}) do
        local name = Get("Npc", npc, "name")
        ConsiderNpc(best, npc, item and name and (item .. ": " .. name) or nil, continent, here)
    end
    for _, obj in ipairs(Get("Item", id, "objectDrops") or {}) do
        local name = Get("Object", obj, "name")
        ConsiderObject(best, obj, item and name and (item .. ": " .. name) or nil, continent, here)
    end
end

-- whoever takes the quest in: finishedBy = {npcIds?, objectIds?}
local function ConsiderFinisher(best, questID, continent, here)
    local by = Get("Quest", questID, "finishedBy") or {}
    for _, npc in ipairs(by[1] or {}) do ConsiderNpc(best, npc, nil, continent, here) end
    for _, obj in ipairs(by[2] or {}) do ConsiderObject(best, obj, nil, continent, here) end
end

-- The DB's objective groups (creature, object, item, reputation, kill credit, spell), each entry's
-- first field an ID (kill credit: a list of NPC IDs). kind: the game's objective type.
local GROUP = { monster = 1, object = 2, item = 3 }

local function ConsiderEntry(best, kind, entry, continent, here)
    local id = type(entry) == "table" and entry[1]
    if kind == "monster" then
        if type(id) == "table" then -- kill credit: any of these NPCs
            for _, npc in ipairs(id) do ConsiderNpc(best, npc, nil, continent, here) end
        elseif id then
            ConsiderNpc(best, id, nil, continent, here)
        end
    elseif kind == "object" and id then
        ConsiderObject(best, id, nil, continent, here)
    elseif kind == "item" and id then
        ConsiderItem(best, id, continent, here)
    end
end

-- The DB entries of one kind, kill credit with the creatures.
local function EntriesOf(objectives, kind)
    local out = {}
    for _, e in ipairs(objectives[GROUP[kind]] or {}) do out[#out + 1] = e end
    if kind == "monster" then
        for _, e in ipairs(objectives[5] or {}) do out[#out + 1] = e end
    end
    return out
end

-- {uiMap, x, y, title} for the quest's next place, or nil.
local function Target(questID)
    local continent, here = Here()
    local best = {}
    local dbObjectives = Get("Quest", questID, "objectives") or {}
    local game = C_QuestLog.GetQuestObjectives(questID) or {}
    if C_QuestLog.IsComplete(questID) or #game == 0 then
        ConsiderFinisher(best, questID, continent, here)
        return best.uiMap and best
    end
    -- Each open objective, matched to the DB entry of its kind at the same rank; when the counts of
    -- a kind differ, every DB entry of that kind is taken.
    local seen = {}
    for _, o in ipairs(game) do
        local kind = o.type
        seen[kind] = (seen[kind] or 0) + 1
        if not o.finished then
            if kind == "event" then
                local trigger = Get("Quest", questID, "triggerEnd")
                if type(trigger) == "table" then Consider(best, trigger[2], trigger[1], continent, here) end
            elseif GROUP[kind] then
                local entries = EntriesOf(dbObjectives, kind)
                local count = 0
                for _, g in ipairs(game) do if g.type == kind then count = count + 1 end end
                if #entries == count and entries[seen[kind]] then
                    ConsiderEntry(best, kind, entries[seen[kind]], continent, here)
                else
                    for _, e in ipairs(entries) do ConsiderEntry(best, kind, e, continent, here) end
                end
            end
        end
    end
    if not best.uiMap then ConsiderFinisher(best, questID, continent, here) end -- nothing open to place
    return best.uiMap and best
end

-------------------------------------------------------------------------------
--  The click
-------------------------------------------------------------------------------
local function QuestUnderMouse()
    local f = (GetMouseFoci and GetMouseFoci()[1]) or (GetMouseFocus and GetMouseFocus())
    local row = f and (f.line or f)
    if row and row.kind == "quest" and type(row.id) == "number" then return row.id end
end

function QuestArrow:OnMouseUp(_, button)
    if button ~= "RightButton" or not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() then return end
    local questID = QuestUnderMouse()
    if not questID then return end
    -- Ellesmere opened its menu for this right click: shut it once it is up
    if EllesmereUI and EllesmereUI.CloseContextMenu then C_Timer.After(0, EllesmereUI.CloseContextMenu) end
    if not (TomTom and TomTom.AddWaypoint) then
        Cues:Print(L["TomTom is not loaded: no arrow."])
        return
    end
    local _, why = Lib()
    if why then
        Cues:Print(why)
        return
    end
    local name = C_QuestLog.GetTitleForQuestID(questID) or tostring(questID)
    local t = Target(questID)
    if not t then
        Cues:Print(L["QuestieDB has no place for %s."]:format(name))
        return
    end
    if self.waypoint and TomTom.RemoveWaypoint then TomTom:RemoveWaypoint(self.waypoint) end
    self.waypoint = TomTom:AddWaypoint(t.uiMap, t.x / 100, t.y / 100,
        { title = (t.title or name) .. " (" .. name .. ")", crazy = true, from = ADDON })
end

-------------------------------------------------------------------------------
--  Module
-------------------------------------------------------------------------------
function QuestArrow:OnInitialize()
    self:SetEnabledState(db().enabled)
end

function QuestArrow:OnEnable()
    self:RegisterEvent("GLOBAL_MOUSE_UP", "OnMouseUp")
end

function QuestArrow:OnDisable()
    self:UnregisterEvent("GLOBAL_MOUSE_UP")
end

function QuestArrow:OnProfileRefresh()
    if db().enabled then
        if not self:IsEnabled() then self:Enable() end
    else
        self:Disable()
    end
end

function QuestArrow:GetOptions()
    return {
        type = "group",
        name = L["Quest arrow"],
        args = {
            enabled = {
                type = "toggle", name = L["Enable quest arrow"], order = 1, width = "full",
                desc = L["Alt+right-click a quest in EllesmereUI's quest tracker: TomTom's arrow points at where it goes next. Needs TomTom and QuestieDB (Questie itself can stay off)."],
                get = function() return db().enabled end,
                set = function(_, v)
                    db().enabled = v
                    if v then self:Enable() else self:Disable() end
                end,
            },
        },
    }
end
