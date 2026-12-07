if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.AbstractGroups = PNC.AbstractGroups or {}
PNC.AbstractGroupManagerInternal =
    PNC.AbstractGroupManagerInternal or {}

local Groups = PNC.AbstractGroups
local H = PNC.AbstractGroupManagerInternal
local Store = PNC.HoomansWorldView
local Types = PNC.AbstractWorldTypes
local Config = PNC.DirectorConfig
local Locations = PNC.AbstractLocations
local Core = PNC.Core
local Const = PNC.Const

function Groups.SetMission(groupOrID, mission, at, force)
    if not H.Authority() then return false, "not_authority" end
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    mission = tostring(mission or "")
    at = tonumber(at) or Store.WorldAgeHours()
    if not group or not Config.MISSIONS[mission] then return false, "invalid_mission" end
    if force ~= true and mission ~= group.mission
        and at - (tonumber(group.missionStartedAt) or 0)
            < Config.MIN_MISSION_DURATION_HOURS
    then return false, "mission_committed" end
    if mission == group.mission then return true, "unchanged" end
    group.mission, group.missionStartedAt = mission, at
    H.Touch(group, "group_mission_changed")
    return true, "changed"
end

function Groups.SetState(groupOrID, state, at, endsAt)
    if not H.Authority() then return false, "not_authority" end
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    state = tostring(state or "")
    if not group or not Config.STATES[state] then return false, "invalid_state" end
    group.state = state
    group.stateStartedAt = tonumber(at) or Store.WorldAgeHours()
    group.stateEndsAt = math.max(group.stateStartedAt, tonumber(endsAt)
        or group.stateStartedAt)
    H.Touch(group, "group_state_changed")
    return true, "changed"
end

function Groups.SynchronizeMembersAtLocation(group)
    local location = group and group.location
    if not location then return 0 end
    local updated = 0
    local travelModel = PNC.Travel and PNC.Travel.Model or nil
    local nowMs = Core and Core.Now and tonumber(Core.Now()) or nil
    for index, npcID in ipairs(group.memberIds or {}) do
        local record = PNC.Registry and PNC.Registry.Get(npcID) or nil
        local live = record and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(npcID) or nil
        if record and record.alive ~= false and not live
            and record.presenceState ~= Const.PRESENCE_LIVE
        then
            local isFollowing = record.orderSpec
                and tostring(record.orderSpec.kind or "")
                    == tostring(Const.ORDER_FOLLOW or "follow")
            local recTravel = type(record.travel) == "table" and record.travel or nil
            local hasActiveTravel = recTravel ~= nil
                and ((travelModel and type(travelModel.IsActive) == "function"
                    and travelModel.IsActive(recTravel) == true)
                    or recTravel.state == "en_route"
                    or recTravel.state == "waiting")
            local reenterAt = type(record.runtime) == "table"
                and tonumber(record.runtime.rangeExitReenterAt) or nil
            local inCooldown = nowMs ~= nil and reenterAt ~= nil and nowMs < reenterAt
            -- A strategic group arrival must not reset a follower, active
            -- traveler, or recently range-abstracted member back to group.location.
            if not isFollowing and not hasActiveTravel and not inCooldown then
                local offsetX = ((index - 1) % 3) - 1
                local offsetY = math.floor((index - 1) / 3)
                record.x, record.y, record.z = location.x + offsetX,
                    location.y + offsetY, location.z
                record.anchorX, record.anchorY, record.anchorZ =
                    location.x, location.y, location.z
                if type(record.orderSpec) == "table" then
                    record.orderSpec.x, record.orderSpec.y, record.orderSpec.z =
                        location.x, location.y, location.z
                end
                if PNC.SpatialIndex and PNC.SpatialIndex.UpdateNPC then
                    PNC.SpatialIndex.UpdateNPC(record)
                end
                if PNC.Registry.MarkDirty then
                    PNC.Registry.MarkDirty(record, "abstract_group_arrival")
                end
                updated = updated + 1
            end
        end
    end
    return updated
end

local function isPlayerOwnedMember(record)
    if type(record) ~= "table" then return true end
    if record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "" then return true end
    if record.ownerID ~= nil and tostring(record.ownerID) ~= "" then return true end
    if record.isCompanion == true then return true end
    return false
end

local function hasActiveMemberWounds(record)
    if type(record) ~= "table" or type(record.wounds) ~= "table" then return false end
    local parts = record.wounds.parts
    if type(parts) ~= "table" then return false end
    for _, part in pairs(parts) do
        if type(part) == "table" then
            if (tonumber(part.damage) or 0) > 0.5
                or (tonumber(part.bleedTime) or 0) > 0
                or part.scratched == true
                or part.cut == true
                or part.deepWounded == true
                or part.bitten == true
                or part.bruised == true
            then
                return true
            end
        end
    end
    return false
end

-- Simulates multi-day abstract recovery for injured non-player group members
-- using the canonical group.resources.medical and group.resources.food pools.
-- Recovery pauses whenever either pool is depleted until the group resupplies.
function Groups.TickAbstractRecovery(groupOrID, at)
    local group = type(groupOrID) == "table" and groupOrID or Groups.Get(groupOrID)
    if not group or type(group.memberIds) ~= "table" then return 0 end
    at = tonumber(at) or Store.WorldAgeHours()
    local resources = type(group.resources) == "table" and group.resources or nil
    local healedCount = 0

    for i = 1, #group.memberIds do
        local npcID = group.memberIds[i]
        local record = PNC.Registry and type(PNC.Registry.Get) == "function"
            and PNC.Registry.Get(npcID) or nil
        local live = record and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(npcID) or nil
        if record and record.alive ~= false
            and not live
            and record.presenceState ~= Const.PRESENCE_LIVE
            and not isPlayerOwnedMember(record)
        then
            local health = type(record.health) == "table" and record.health or nil
            if health then
                local maxHp = math.max(1, tonumber(health.max) or 100)
                local curHp = tonumber(health.current) or maxHp
                local incapacitated = health.state == "incapacitated"
                local injured = incapacitated or curHp < (maxHp - 0.5) or hasActiveMemberWounds(record)
                if not injured then
                    health.abstractRecoveryHours = nil
                    health.abstractRecoveryTargetHours = nil
                    health.lastAbstractRecoveryAt = nil
                    health.abstractRecoveryStalled = nil
                else
                    local lastAt = tonumber(health.lastAbstractRecoveryAt)
                    if not lastAt then
                        health.lastAbstractRecoveryAt = at
                        if not tonumber(health.abstractRecoveryTargetHours) then
                            local ratio = curHp / maxHp
                            health.abstractRecoveryTargetHours =
                                (incapacitated or ratio < 0.40) and 72
                                or (ratio < 0.75 and 48 or 24)
                        end
                    else
                        local elapsed = math.max(0, at - lastAt)
                        if elapsed >= 1.0 then
                            health.lastAbstractRecoveryAt = at
                            local med = resources and (tonumber(resources.medical) or 0) or 0
                            local food = resources and (tonumber(resources.food) or 0) or 0
                            if med <= 0 or food <= 0 then
                                health.abstractRecoveryStalled = (med <= 0) and "no_medical" or "no_food"
                            else
                                health.abstractRecoveryStalled = nil
                                local targetHours = math.max(24, tonumber(health.abstractRecoveryTargetHours)
                                    or ((incapacitated or (curHp / maxHp) < 0.40) and 72 or 48))
                                health.abstractRecoveryTargetHours = targetHours
                                local nextHours = (tonumber(health.abstractRecoveryHours) or 0) + elapsed
                                health.abstractRecoveryHours = nextHours

                                local dayFrac = elapsed / 24
                                resources.medical = math.max(0, med - (dayFrac * 1.5))
                                resources.food = math.max(0, food - (dayFrac * 2.0))

                                if nextHours >= targetHours then
                                    if PNC.NPCWounds and type(PNC.NPCWounds.Clear) == "function" then
                                        pcall(PNC.NPCWounds.Clear, record)
                                    end
                                    if PNC.Health and type(PNC.Health.Recover) == "function" then
                                        pcall(PNC.Health.Recover, record, nil)
                                    else
                                        health.current = maxHp
                                        health.state = "normal"
                                    end
                                    health.abstractRecoveryHours = nil
                                    health.abstractRecoveryTargetHours = nil
                                    health.lastAbstractRecoveryAt = nil
                                    health.abstractRecoveryStalled = nil
                                else
                                    local frac = math.min(1, elapsed / targetHours)
                                    local nextHp = math.min(maxHp, curHp + (maxHp - curHp) * frac)
                                    health.current = nextHp
                                    if PNC.NPCWounds and type(PNC.NPCWounds.SetOverallHealth) == "function" then
                                        pcall(PNC.NPCWounds.SetOverallHealth, record, nextHp)
                                    end
                                end
                                if PNC.Registry.MarkDirty then
                                    PNC.Registry.MarkDirty(record, "abstract_recovery")
                                end
                                healedCount = healedCount + 1
                            end
                        end
                    end
                end
            end
        end
    end
    return healedCount
end

function Groups.Remove(groupID, reason)
    if not H.Authority() then return false, "not_authority" end
    local group = Groups.Get(groupID)
    if not group then return false, "not_found" end
    Locations.Depart(group, Store.WorldAgeHours())
    local adapter = PNC.CoreSurvivorWorldAdapter
    if adapter and adapter.RemoveGroup then
        local removed, syncReason = adapter.RemoveGroup(
            group.id,
            reason or "pnc_group_removed"
        )
        if not removed then
            return false, syncReason or "core_group_remove_failed"
        end
    end
    Store.Registry.groupsByID[group.id] = nil
    Store.Touch(reason or "group_removed")
    Store.Emit("GROUP_DESTROYED", { groupId = group.id,
        factionId = group.factionId,
        homeCommunityId = group.homeCommunityId,
        sectorId = PNC.PopulationSectors and group.location
            and PNC.PopulationSectors.IDForPosition(
                group.location.x, group.location.y) or nil,
        reason = reason or "group_removed" })
    return true, "removed"
end

return Groups
