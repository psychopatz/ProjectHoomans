-- Stable client settlement layout overlay entry point.
PNC = PNC or {}
PNC.SettlementLayoutOverlay = PNC.SettlementLayoutOverlay or {}

require "PNC/UI/SettlementManagement/PNC_SettlementLayoutOverlay_Core"
require "PNC/UI/SettlementManagement/PNC_SettlementLayoutOverlay_Model"
require "PNC/UI/SettlementManagement/PNC_SettlementLayoutOverlay_Render"

local Overlay = PNC.SettlementLayoutOverlay
if Overlay.eventsInstalled ~= true then
    local _renderBus = PsychopatzCore and PsychopatzCore.RenderBus or nil
    if _renderBus and type(_renderBus.Subscribe) == "function" then
        _renderBus.Subscribe("pnc.settlement_layout_overlay", Overlay.Render, {
            priority = 55,
            isActive = function() return Overlay.enabled == true end,
        })
    elseif Events and Events.OnPreUIDraw then
        Events.OnPreUIDraw.Add(Overlay.Render)
    end
    local _tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if _tickBus and type(_tickBus.Subscribe) == "function" then
        _tickBus.Subscribe("pnc.settlement_layout_overlay_sync", Overlay.SyncFromClientState, { priority = 80 })
    elseif Events and Events.OnTick then
        Events.OnTick.Add(Overlay.SyncFromClientState)
    end
    if Events and Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(Overlay.Reset) end
    Overlay.eventsInstalled = true
end

return Overlay
