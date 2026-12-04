-- Ordered behavior tick provider. The surrounding file remains the
-- composition root for helper ownership and module load order.

PNC = PNC or {}
PNC.BehaviorSystem = PNC.BehaviorSystem or {}

local Behavior = PNC.BehaviorSystem
local H = Behavior.Internal and Behavior.Internal.Tick
if type(H) ~= "table" then return Behavior end

local ScalingDiagnostics = H.ScalingDiagnostics
local ActionPlanOwnership = H.ActionPlanOwnership
local Preflight = H.Preflight
local Ownership = H.Ownership
local Dispatch = H.Dispatch

local function behWallMs()
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

function Behavior.Tick(record, zombie, now)
    local previousJob = record and record.activeJob or nil

    -- Behavior state, movement leases, and combat targets are authoritative
    -- writes. The server tick owns them in MP; the same authority path is
    -- used by singleplayer/listen-server. Keep a shared-load client from
    -- mutating the decision state if a future hook calls this entry point.
    if PNC.Core and type(PNC.Core.IsAuthority) == "function"
        and PNC.Core.IsAuthority() ~= true
    then
        return false
    end

    if ScalingDiagnostics then
        ScalingDiagnostics.Increment("NPCDecisions.BehaviorTicks")
    end

    local rt = record and record.runtime or nil
    if rt then
        rt._behSub = nil
        rt._ownSub = nil
    end
    local prof = ScalingDiagnostics and ScalingDiagnostics.Enabled == true
    local t0 = prof and behWallMs() or 0
    if Preflight and Preflight.Run
        and Preflight.Run(record, zombie, now)
    then
        if prof and rt then
            local dt = behWallMs() - t0
            if dt >= 40 then rt._behSub = "pre=" .. tostring(dt) .. "ms" end
        end
        return
    end
    local t1 = prof and behWallMs() or 0
    if Ownership and Ownership.Run
        and Ownership.Run(record, zombie, now)
    then
        if prof and rt then
            local t2 = behWallMs()
            if (t2 - t0) >= 40 then
                local ownDetail = rt._ownSub and ("(" .. tostring(rt._ownSub) .. ")") or ""
                rt._behSub = "pre=" .. tostring(t1 - t0) .. "ms,own=" .. tostring(t2 - t1) .. "ms" .. ownDetail
            end
        end
        return
    end
    local t2 = prof and behWallMs() or 0
    local planOwner = ActionPlanOwnership
        and ActionPlanOwnership.Get
        and ActionPlanOwnership.Get(record) or nil
    if planOwner then
        record.activeJob = "SemanticActionPlan"
        record.activeBehavior = "SemanticActionPlan:"
            .. tostring(planOwner.action or "unknown")
        return
    end

    local res = Dispatch.Run(record, zombie, now, previousJob)
    if prof and rt then
        local t3 = behWallMs()
        if (t3 - t0) >= 40 then
            local ownDetail = rt._ownSub and ("(" .. tostring(rt._ownSub) .. ")") or ""
            rt._behSub = "pre=" .. tostring(t1 - t0)
                .. "ms,own=" .. tostring(t2 - t1) .. "ms" .. ownDetail
                .. ",disp=" .. tostring(t3 - t2) .. "ms"
        end
    end
    return res
end

return Behavior
