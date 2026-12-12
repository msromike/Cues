-------------------------------------------------------------------------------
--  Cues/Modules/ErrorText.lua
--  "Error text size": scales the game's red error text (UIErrorsFrame: "Not
--  yet recovered", "Target too close", "Out of range") so it can be read at a
--  glance. The game has no setting for it; the scale is applied when Cues
--  loads and again whenever the slider moves. Switched off, the text goes back
--  to the game's own size (1).
-------------------------------------------------------------------------------
local ADDON, ns = ...
local Cues = ns.addon
local ErrorText = Cues:NewModule("ErrorText")
local L = LibStub("AceLocale-3.0"):GetLocale(ADDON)

local MODULE = "ErrorText"
local GAME_SCALE = 1 -- the game's own size for its error text
Cues:RegisterModuleDefaults(MODULE, {
    enabled = true,
    scale   = 1.6,
})

local function db() return Cues:ModuleDB(MODULE) end

local function Apply(scale)
    if UIErrorsFrame then UIErrorsFrame:SetScale(scale) end
end

function ErrorText:OnInitialize()
    self:SetEnabledState(db().enabled)
end

function ErrorText:OnEnable()
    Apply(db().scale or GAME_SCALE)
end

function ErrorText:OnDisable()
    Apply(GAME_SCALE)
end

function ErrorText:OnProfileRefresh()
    if db().enabled then
        if self:IsEnabled() then self:Disable() end
        self:Enable()
    else
        self:Disable()
    end
end

function ErrorText:GetOptions()
    return {
        type = "group",
        name = L["Error text size"],
        args = {
            enabled = {
                type = "toggle", name = L["Enable error text size"], order = 1, width = "full",
                desc = L["Make the game's red error text bigger (\"Not yet recovered\", \"Target too close\"). Off puts it back to the game's own size."],
                get = function() return db().enabled end,
                set = function(_, v)
                    db().enabled = v
                    if v then self:Enable() else self:Disable() end
                end,
            },
            scale = {
                type = "range", name = L["Size"], order = 2, width = "double",
                desc = L["1 is the game's own size."],
                min = 1, max = 2, step = 0.1,
                get = function() return db().scale end,
                set = function(_, v)
                    db().scale = v
                    if self:IsEnabled() then Apply(v) end
                end,
            },
        },
    }
end
