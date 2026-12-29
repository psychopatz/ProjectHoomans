-- Support helpers sliced from PNC_BehaviorSystem_Tick_Ownership.lua (<= 200 LOC).
-- Pure Kahlua2-safe Lua 5.1.

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"

local Support = {}

function Support.HoldForIncomingMedicalCare(record, now)
    local runtime = record and record.runtime or nil
    local medicId = runtime and runtime.receivingMedicalCareBy or nil
    if medicId == nil then return false end
    local untilAt = tonumber(runtime.receivingMedicalCareUntil) or 0
    local active = false
    if untilAt == 0 or now <= untilAt then
        local registry = PNC.Registry
        local medic = registry and registry.Get and registry.Get(medicId) or nil
        local mState = medic and medic.alive ~= false
            and medic.runtime and medic.runtime.medicalCare or nil
        if mState and mState.phase == "treating"
            and tostring(mState.patientId or "") == tostring(record.id or "")
        then
            local selfMed = runtime.medicalCare
            if type(selfMed) == "table" and selfMed.phase == "treating"
                and tostring(selfMed.patientId or "") == tostring(medicId)
                and tostring(record.id or "") < tostring(medicId)
            then
                active = false
            else
                active = true
            end
        end
    end
    if not active then
        runtime.receivingMedicalCareBy = nil
        runtime.receivingMedicalCareTaskId = nil
        runtime.receivingMedicalCareUntil = nil
        return false
    end
    return true
end

function Support.NotifyGroupPreemption(record, priority, reason, now)
    local groupNav = PNC.GroupNavigationService
    if groupNav and groupNav.NotifyPreemption then
        groupNav.NotifyPreemption(record, priority, reason, now)
    end
end

function Support.OwnClockMs()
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

function Support.StampOwnSub(record, prof, tStart, tFire, tCbt, tTg, tTrt, tLoot, tRest)
    if not prof or not record or not record.runtime then return end
    local total = Support.OwnClockMs() - tStart
    if total >= 40 then
        local cbtDetail = record.runtime._cbtSub
            and ("[" .. tostring(record.runtime._cbtSub) .. "]") or ""
        record.runtime._cbtSub = nil
        local tgDetail = record.runtime._tgSub
            and ("[" .. tostring(record.runtime._tgSub) .. "]") or ""
        record.runtime._ownSub = "fire=" .. tostring(tFire)
            .. ",cbt=" .. tostring(tCbt or 0) .. cbtDetail
            .. ",tg=" .. tostring(tTg) .. tgDetail
            .. ",trt=" .. tostring(tTrt)
            .. ",loot=" .. tostring(tLoot)
            .. ",rest=" .. tostring(tRest)
    end
end

function Support.TickBehaviorLoot(record, zombie, now, prof, stopIdleRoamLeases)
    local behaviorLoot = PNC.BehaviorLoot
    if not behaviorLoot or type(behaviorLoot.Tick) ~= "function" then return false, 0 end
    local runtime = record and record.runtime or nil
    local prox = PsychopatzCore and PsychopatzCore.PlayerProximity or nil
    local hasExplicitLootOrder = type(runtime) == "table" and type(runtime.lootContainerOrder) == "table"
    local hasActiveLootTarget = type(runtime) == "table" and type(runtime.lootTarget) == "table"
    local lootDue = hasExplicitLootOrder
        or hasActiveLootTarget
        or not runtime
        or now >= (tonumber(runtime._nextIdleLootTickAt) or 0)
        or now < ((tonumber(runtime._nextIdleLootTickAt) or 0) - 60000)
    if not lootDue then return false, 0 end

    local s0 = prof and Support.OwnClockMs() or 0
    local isFollowing = type(record.orderSpec) == "table"
        and tostring(record.orderSpec.kind or "") == "follow"
    local allowLootTick = true

    if not hasExplicitLootOrder and prox and type(prox.IsWithinPlayerBubble) == "function" then
        if hasActiveLootTarget then
            local insideHyst = prox.IsWithinPlayerBubble(record, prox.DEFAULT_HYSTERESIS_RADIUS or 28, { allowUnknown = true })
            if not insideHyst then
                if type(behaviorLoot.Cancel) == "function" then behaviorLoot.Cancel(record) end
                allowLootTick = false
            end
        else
            local insideBubble = prox.IsWithinPlayerBubble(record, prox.DEFAULT_BUBBLE_RADIUS or 22, { allowUnknown = true })
            if not insideBubble then allowLootTick = false end
        end
    end

    if not allowLootTick then
        local elapsed = prof and (Support.OwnClockMs() - s0) or 0
        if runtime then runtime._nextIdleLootTickAt = now + 2000 end
        return false, elapsed
    end

    local leader, ownerPlayer = nil, nil
    if (isFollowing or record.recruited == true) and prox and type(prox.ResolveOwnerPlayer) == "function" then
        ownerPlayer = prox.ResolveOwnerPlayer(record)
        if isFollowing and ownerPlayer and type(ownerPlayer.getX) == "function" and type(ownerPlayer.getY) == "function" then
            leader = { x = ownerPlayer:getX(), y = ownerPlayer:getY() }
        end
    elseif (isFollowing or record.recruited == true)
        and not PC_RuntimeRole.IsServer()
        and type(getSpecificPlayer) == "function"
    then
        local okP, p = pcall(getSpecificPlayer, 0)
        if okP and p then
            ownerPlayer = p
            if isFollowing and type(p.getX) == "function" and type(p.getY) == "function" then
                leader = { x = p:getX(), y = p:getY() }
            end
        end
    end

    local lootRadius = isFollowing and 6 or 5
    if record.recruited ~= true and PNC.AbstractGroups
        and type(PNC.AbstractGroups.FindByMember) == "function"
    then
        local grp = PNC.AbstractGroups.FindByMember(record.id)
        if type(grp) == "table" and (grp.mission == "SCAVENGE"
            or grp.groupType == "SCAVENGER" or grp.groupType == "LOOTER")
        then
            lootRadius = 10
        end
    end

    local activeLoot = behaviorLoot.Tick(record, now, {
        leader = leader, ownerPlayer = ownerPlayer, maxLeashDist = 8, radius = lootRadius,
    })
    local elapsed = prof and (Support.OwnClockMs() - s0) or 0
    if activeLoot then
        if type(stopIdleRoamLeases) == "function" then
            stopIdleRoamLeases(record, zombie, hasExplicitLootOrder and "explicit_loot_order" or "opportunistic_loot")
        end
        return true, elapsed
    end
    if runtime and not hasExplicitLootOrder and not runtime.lootTarget then
        runtime._nextIdleLootTickAt = now + 2000
    end
    return false, elapsed
end

return Support
