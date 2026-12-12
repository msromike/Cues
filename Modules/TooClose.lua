-------------------------------------------------------------------------------
--  Cues/Modules/TooClose.lua
--  "Too close sound": plays a cue when the game refuses an action because the
--  target is too close (the red "Target too close" error, UI_ERROR_MESSAGE).
--  It fires only on a press the game refuses, never while you simply stand in
--  melee: a hunter's Auto Shot pauses inside its minimum range without any
--  error, so the cue rides on the next refused press (a sting, a shot). A
--  short cooldown keeps one press refused twice (a macro's two lines) to one
--  sound.
-------------------------------------------------------------------------------
local ADDON, ns = ...
local Cues = ns.addon
local TooClose = Cues:NewModule("TooClose", "AceEvent-3.0")
local L = LibStub("AceLocale-3.0"):GetLocale(ADDON)

local MODULE = "TooClose"
Cues:RegisterModuleDefaults(MODULE, {
    enabled    = true,
    tooEnabled = true,
    tooSound   = ns.OWN_PREFIX .. "Dink",
    cooldown   = 1,
})

-- the game's own wording, so the match follows the client's language
local TOO_CLOSE = _G.SPELL_FAILED_TOO_CLOSE or "Target too close"

local lastPlay = 0

local function db() return Cues:ModuleDB(MODULE) end

function TooClose:OnInitialize()
    self:SetEnabledState(db().enabled)
end

function TooClose:OnEnable()
    self:RegisterEvent("UI_ERROR_MESSAGE", "OnError")
end

function TooClose:OnDisable()
    self:UnregisterAllEvents()
end

function TooClose:OnProfileRefresh()
    if db().enabled then
        if self:IsEnabled() then self:Disable() end
        self:Enable()
    else
        self:Disable()
    end
end

function TooClose:OnError(_, _, message)
    if message == nil or issecretvalue(message) or message ~= TOO_CLOSE then return end
    local d = db()
    if not d.tooEnabled then return end
    local now = GetTime()
    if now - lastPlay < (d.cooldown or 0) then return end
    lastPlay = now
    Cues:Play(d.tooSound)
end

function TooClose:GetOptions()
    local args = {
        enabled = {
            type = "toggle", name = L["Enable too close sound"], order = 1, width = "full",
            desc = L["Play a cue when the game refuses an action because your target is too close (the red \"Target too close\" error). It sounds only on a refused press, never just for standing in melee."],
            get = function() return db().enabled end,
            set = function(_, v)
                db().enabled = v
                if v then self:Enable() else self:Disable() end
            end,
        },
        cooldown = {
            type = "range", name = L["Cooldown (seconds)"], order = 2, width = "double",
            desc = L["Minimum time between cues, so one press refused twice plays once."],
            min = 0, max = 5, step = 0.1,
            get = function() return db().cooldown end,
            set = function(_, v) db().cooldown = v end,
        },
    }
    for k, v in pairs(Cues:SoundRow(db, "too", L["Too close"], 10)) do args[k] = v end
    return {
        type = "group",
        name = L["Too close sound"],
        args = args,
    }
end
