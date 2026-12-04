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
    if type(attacker) == "table" then
        local obsAt = tonumber(attacker.observedAt) or 0
        local ttlMs = tonumber(PNC.Const and PNC.Const.ZOMBIE_ATTACKER_OBSERVATION_MS) or 1500
        if obsAt > 0 and now >= obsAt and (now - obsAt) <= ttlMs then
            return true
        end
        -- Expire stale pursuit observations so ThreatGuard, Roaming, and
        -- FollowOwner stop bypassing scan cooldowns on every tick.
        runtime.zombieAttacker = nil
    end
    local alert = runtime.zombieAlert
    if type(alert) == "table" and now < (tonumber(alert.expiresAt) or 0) then
        return true
    end
    local recentThreat = runtime.recentThreat
    if type(recentThreat) == "table" and now < (tonumber(recentThreat.expiresAt) or 0) then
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
        -- When nearby zombies exist in the frame but are wall-occluded (0 visible),
        -- back off idle scans slightly so indoor followers do not hammer LOS sweeps.
        local pFrame = runtime.perceptionFrame
        if pFrame and type(pFrame.entries) == "table" and #pFrame.entries > 0
            and (pFrame.visibleEntries == nil or #pFrame.visibleEntries == 0)
            and not urgent
        then
            baseNext = math.max(baseNext, now + 500)
        end
        runtime.threatGuardNextScanAt = baseNext + scanJitterMs(record)
        runtime.threatGuardLastEmptyScanAt = now
        runtime.threatGuardLastEmptyScanRadius = tonumber(threatContext.radius) or 0
        return false
    end
    runtime.threatGuardNextScanAt = nil
    runtime.threatGuardLastEmptyScanAt = nil
    runtime.threatGuardLastEmptyScanRadius = nil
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
