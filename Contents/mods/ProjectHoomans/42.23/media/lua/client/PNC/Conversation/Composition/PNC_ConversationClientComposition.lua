-- Deterministic client Conversation composition root.
require "PNC/Conversation/PNC_Conversation"

if PNC.Conversation
    and PNC.Conversation.Composer
    and not PNC.Conversation.Composer.LocalPumpRegistered
then
    local _convTickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if _convTickBus and type(_convTickBus.Subscribe) == "function" then
        _convTickBus.Subscribe("pnc.conversation_local_requests", PNC.Conversation.Composer.PumpLocalRequests, { priority = 65 })
        _convTickBus.Subscribe("pnc.conversation_visit_expiry", PNC.Conversation.Composer.PumpSettlementVisitExpiry, { priority = 66 })
        PNC.Conversation.Composer.LocalPumpRegistered = true
    elseif Events and Events.OnTick then
        Events.OnTick.Add(PNC.Conversation.Composer.PumpLocalRequests)
        Events.OnTick.Add(PNC.Conversation.Composer.PumpSettlementVisitExpiry)
        PNC.Conversation.Composer.LocalPumpRegistered = true
    end
end

return PNC and PNC.Conversation
