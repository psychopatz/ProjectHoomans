-- Audit flag toggles and bounded native-handoff logging for PerformanceScalingDiagnostics.

PNC = PNC or {}
PNC.PerformanceScalingDiagnostics = PNC.PerformanceScalingDiagnostics or {}
local Diagnostics = PNC.PerformanceScalingDiagnostics

function Diagnostics.SetRuntimeLoggingEnabled(enabled)
    Diagnostics.RuntimeLogEnabled = Diagnostics.Enabled == true
        and enabled == true
end

function Diagnostics.IsEnabled()
    return Diagnostics.Enabled == true
end

function Diagnostics.IsNativeHandoffAuditEnabled()
    return Diagnostics.NativeHandoffAuditEnabled == true
end

function Diagnostics.IsPresenceTraversalAuditEnabled()
    return Diagnostics.PresenceTraversalAuditEnabled == true
end

function Diagnostics.IsBodyIdentityAuditEnabled()
    return Diagnostics.BodyIdentityAuditEnabled == true
end

function Diagnostics.SetPresenceTraversalAuditEnabled(enabled)
    Diagnostics.PresenceTraversalAuditEnabled = enabled == true
    if Diagnostics.PresenceTraversalAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("presence_traversal event=enabled")
        else
            print("[PNC][INFO] presence_traversal event=enabled")
        end
    end
    return Diagnostics.PresenceTraversalAuditEnabled
end

-- This is deliberately a bounded event log. Callers should invoke it only at
-- ownership boundaries or when WalkToward/path2 is already suspicious; the
-- function itself still rechecks the setting for isolated callers/tests.
function Diagnostics.LogNativeHandoff(
    record,
    body,
    eventName,
    source,
    navigation,
    extra
)
    local engineState
    local actionState
    local hasPath
    local moving
    local fields
    local message
    if Diagnostics.NativeHandoffAuditEnabled ~= true then return false end
    navigation = navigation or record and record.runtime
        and record.runtime.localNavigation or nil
    engineState = body and body.getCurrentStateName
        and string.lower(tostring(body:getCurrentStateName() or "")) or ""
    actionState = body and body.getActionStateName
        and string.lower(tostring(body:getActionStateName() or "")) or ""
    hasPath = body and body.getPath2 and body:getPath2() ~= nil or false
    moving = body and body.isMoving and body:isMoving() == true or false
    fields = {
        "native_handoff",
        "event=" .. tostring(eventName or "unknown"),
        "source=" .. tostring(source or "unknown"),
        "npc=" .. tostring(record and record.id or "nil"),
        "state=" .. tostring(engineState ~= "" and engineState or "unknown"),
        "action=" .. tostring(actionState ~= "" and actionState or "idle"),
        "path2=" .. tostring(hasPath),
        "moving=" .. tostring(moving),
        "nativeActive=" .. tostring(navigation
            and navigation.nativeActive == true),
        "controller=" .. tostring(navigation
            and navigation.controllerMode or ""),
        "revision=" .. tostring(navigation
            and navigation.requestRevision or ""),
        "requestPending=" .. tostring(navigation
            and navigation.requestPending == true),
        "at=" .. tostring(PNC.Core and PNC.Core.Now
            and PNC.Core.Now() or 0),
    }
    if extra and extra ~= "" then fields[#fields + 1] = tostring(extra) end
    message = table.concat(fields, " ")
    if PNC.Core and PNC.Core.LogInfo then
        PNC.Core.LogInfo(message)
    else
        print("[PNC][INFO] " .. message)
    end
    return true
end

function Diagnostics.SetSeatingAuditEnabled(enabled)
    Diagnostics.SeatingAuditEnabled = enabled == true
    if Diagnostics.SeatingAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("seating_audit event=enabled")
        else
            print("[PNC][INFO] seating_audit event=enabled")
        end
    end
    return Diagnostics.SeatingAuditEnabled
end

function Diagnostics.IsSeatingAuditEnabled()
    return Diagnostics.SeatingAuditEnabled == true
end

function Diagnostics.SetSleepAuditEnabled(enabled)
    Diagnostics.SleepAuditEnabled = enabled == true
    if Diagnostics.SleepAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("sleep_audit event=enabled")
        else
            print("[PNC][INFO] sleep_audit event=enabled")
        end
    end
    return Diagnostics.SleepAuditEnabled
end

function Diagnostics.IsSleepAuditEnabled()
    return Diagnostics.SleepAuditEnabled == true
end

function Diagnostics.SetBeatsAuditEnabled(enabled)
    Diagnostics.BeatsAuditEnabled = enabled == true
    if Diagnostics.BeatsAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("beats_audit event=enabled")
        else
            print("[PNC][INFO] beats_audit event=enabled")
        end
        local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
        if beats and type(beats.LogAuditSnapshot) == "function" then
            beats.LogAuditSnapshot("enabled")
        end
    end
    return Diagnostics.BeatsAuditEnabled
end

function Diagnostics.IsBeatsAuditEnabled()
    return Diagnostics.BeatsAuditEnabled == true
end

function Diagnostics.SetSuicideAuditEnabled(enabled)
    Diagnostics.SuicideAuditEnabled = enabled == true
    return Diagnostics.SuicideAuditEnabled
end

function Diagnostics.IsSuicideAuditEnabled()
    return Diagnostics.SuicideAuditEnabled == true
end

function Diagnostics.SetWorldLootAuditEnabled(enabled)
    Diagnostics.WorldLootAuditEnabled = enabled == true
    return Diagnostics.WorldLootAuditEnabled
end

function Diagnostics.IsWorldLootAuditEnabled()
    return Diagnostics.WorldLootAuditEnabled == true
end

function Diagnostics.SetInventoryAuditEnabled(enabled)
    Diagnostics.InventoryAuditEnabled = enabled == true
    if Diagnostics.InventoryAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("inventory_audit event=enabled")
        else
            print("[PNC][INFO] inventory_audit event=enabled")
        end
    end
    return Diagnostics.InventoryAuditEnabled
end

function Diagnostics.IsInventoryAuditEnabled()
    return Diagnostics.InventoryAuditEnabled == true
end

function Diagnostics.SetNeedsAuditEnabled(enabled)
    Diagnostics.NeedsAuditEnabled = enabled == true
    if Diagnostics.NeedsAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("needs_audit event=enabled")
        else
            print("[PNC][INFO] needs_audit event=enabled")
        end
    end
    return Diagnostics.NeedsAuditEnabled
end

function Diagnostics.IsNeedsAuditEnabled()
    return Diagnostics.NeedsAuditEnabled == true
end

function Diagnostics.SetZombieAggroAuditEnabled(enabled)
    Diagnostics.ZombieAggroAuditEnabled = enabled == true
    if Diagnostics.ZombieAggroAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("ZombieAggro.audit event=enabled")
        else
            print("[PNC][INFO] ZombieAggro.audit event=enabled")
        end
    end
    return Diagnostics.ZombieAggroAuditEnabled
end

function Diagnostics.IsZombieAggroAuditEnabled()
    return Diagnostics.ZombieAggroAuditEnabled == true
end

function Diagnostics.SetNPCThreatAuditEnabled(enabled)
    Diagnostics.NPCThreatAuditEnabled = enabled == true
    if Diagnostics.NPCThreatAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("npc_threat_audit event=enabled")
        else
            print("[PNC][INFO] npc_threat_audit event=enabled")
        end
    end
    return Diagnostics.NPCThreatAuditEnabled
end

function Diagnostics.IsNPCThreatAuditEnabled()
    return Diagnostics.NPCThreatAuditEnabled == true
end

function Diagnostics.SetFirearmAuditEnabled(enabled)
    Diagnostics.FirearmAuditEnabled = enabled == true
    if Diagnostics.FirearmAuditEnabled == true then
        if PNC.Core and PNC.Core.LogInfo then
            PNC.Core.LogInfo("firearm_audit event=enabled")
        else
            print("[PNC][INFO] firearm_audit event=enabled")
        end
    end
    return Diagnostics.FirearmAuditEnabled
end

function Diagnostics.IsFirearmAuditEnabled()
    return Diagnostics.FirearmAuditEnabled == true
end
