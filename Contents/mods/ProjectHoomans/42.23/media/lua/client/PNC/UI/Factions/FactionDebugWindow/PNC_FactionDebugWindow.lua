-- Ordered entry point for the faction debug window.

require "PsychopatzCore/UI/PsychopatzUI"
require "PNC/UI/Factions/FactionDebugModel/PNC_FactionDebugModel"
require "PNC/UI/Factions/FactionDebugOverlay/PNC_FactionDebugOverlay"
require "PNC/UI/Factions/PNC_FactionBannerEditor"
require "PNC/UI/Factions/PNC_FactionMemberWindow"

PNC = PNC or {}
PNC.FactionDebugUI = PNC.FactionDebugUI or {}

local FactionUI = PNC.FactionDebugUI
local Internal = FactionUI.Internal or {}
FactionUI.Internal = Internal

Internal.Model = PNC.FactionDebugModel
Internal.ClientState = PNC.Network.ClientState
Internal.UI = PsychopatzCore.UI
Internal.Theme = Internal.UI.Theme
Internal.Layout = Internal.UI.Layout
do -- [folded from PNC_FactionDebugWindow_Config]
-- Faction debug window translation helpers.


PNC = PNC or {}
PNC.FactionDebugUI = PNC.FactionDebugUI or {}

local FactionUI = PNC.FactionDebugUI
local Internal = FactionUI.Internal or {}
FactionUI.Internal = Internal
local function text(key)
    return getText and PNC.Translation.GetKey(key) or key
end

Internal.Text = text
end
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Controls"

ISPNCFactionDebugWindow =
    PsychopatzWindow:derive("ISPNCFactionDebugWindow")

require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Lists"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Setup"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Layout"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Snapshot"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_ActionsNavigation"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_ActionsModes"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_ActionPayload"
do -- [folded from PNC_FactionDebugWindow_Actions]
-- Faction debug window action dispatcher.


PNC = PNC or {}
PNC.FactionDebugUI = PNC.FactionDebugUI or {}

local FactionUI = PNC.FactionDebugUI
local Internal = FactionUI.Internal or {}
FactionUI.Internal = Internal
function ISPNCFactionDebugWindow:onAction(button)
    local internal = button.internal
    if Internal.HandleMobileFilterAction(self, internal) then return end
    local faction = self:getFaction()
    local npc = self:getNPC()
    local target = self:getTargetFaction()
    if Internal.HandleWindowAction(
        self, button, internal, faction, npc, target
    ) then
        return
    end
    if Internal.HandleModeAction(self, button, internal, faction) then
        return
    end
    Internal.SendAction(self, internal, faction, npc, target)
end
end
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_ControlState"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Rendering"
require "PNC/UI/Factions/FactionDebugWindow/PNC_FactionDebugWindow_Lifecycle"

return FactionUI
