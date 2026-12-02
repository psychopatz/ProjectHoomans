-- Threat-guard tick provider.

PNC = PNC or {}
PNC.BehaviorThreatGuard = PNC.BehaviorThreatGuard or {}
PNC.BehaviorThreatGuard.Internal = PNC.BehaviorThreatGuard.Internal or {}

local ThreatGuard = PNC.BehaviorThreatGuard
local Internal = ThreatGuard.Internal
local H = Internal.Lifecycle
if type(H) ~= "table" then
    return ThreatGuard
end

local SCAN_MS = H.SCAN_MS
local nowValue = H.nowValue
local ActiveTick = Internal.ActiveTick

local function scanJitterMs(record)
    local id = tostring(record and record.id or "")
    local sum = 0
    for i = 1, math.min(#id, 8) do
        sum = sum + (string.byte(id, i) or 0)
    end
    return sum % 120
end

local function hasUrgentThreatSignal(record, runtime, now)
    if runtime.target ~= nil then return true end
    local attacker = runtime.zombieAttacker
    if type(attacker) == "table" and (tonumber(attacker.observedAt) or 0) > 0 then
        return true
    end
    local alert = runtime.zombieAlert
    if type(alert) == "table" and now < (tonumber(alert.expiresAt) or 0) then
        return true
    end
    local recent = runtime.recentAttacker
    if type(recent) == "table" and now < (tonumber(recent.expiresAt) or 0) then
        return true
    end
    local baseId = (record and record.orderSpec and record.orderSpec.baseId)
        or runtime.homeBaseId
    if baseId and baseId ~= "" and type(Internal.GetBaseThreat) == "function"
        and Internal.GetBaseThreat(baseId, now) ~= nil
    then
        return true
    end
    return false
end

function ThreatGuard.Tick(record, zombie, now)
    local runtime = record and record.runtime or nil
    local state = runtime and runtime.threatGuard or nil
    local probe
    local threatContext
    local target
    now = nowValue(now)
    if not record or not runtime or not zombie then
        return false
    end
    if state and state.active == true then
        return ActiveTick.Run(record, zombie, state, now)
    end
    -- Zero-allocation O(1) idle gate: skip context & probe allocations while
    -- inside the per-NPC scan throttle unless an urgent threat signal is active.
    local nextScanAt = tonumber(runtime.threatGuardNextScanAt) or 0
    local urgent = hasUrgentThreatSignal(record, runtime, now)
    if now < nextScanAt and not urgent then
        return false
    end
    threatContext = Internal.ResolveContext(record)
    if not threatContext then return false end
    probe = runtime._threatProbe
    if type(probe) ~= "table" then
        probe = {}
        runtime._threatProbe = probe
    end
    probe.target = nil
    probe.nextScanAt = urgent and 0 or nextScanAt
    target = Internal.RefreshTarget(record, probe, threatContext, now)
    if not target then
        local baseNext = tonumber(probe.nextScanAt) or (now + SCAN_MS)
        runtime.threatGuardNextScanAt = baseNext + scanJitterMs(record)
        return false
    end
    runtime.threatGuardNextScanAt = nil
    state = {
        active = true,
        source = threatContext.source,
        ownerKind = threatContext.ownerKind,
        token = threatContext.token,
        context = threatContext,
        enteredAt = now,
        lastThreatAt = now,
        phase = "acquiring",
        target = target,
    }
    runtime.threatGuard = state
    if Internal.Engage(record, zombie, state, target, threatContext) then
        return true
    end
    runtime.threatGuard = nil
    return false
end

return ThreatGuard
