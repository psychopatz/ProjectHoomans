-- Promotion candidate selection and periodic demotion pump for Core-backed actors.

local Adapter = PNC.Persistence.CoreProvider
local Internal = Adapter.Internal
local PC_Util = Internal.PC_Util
local OptionalPolicy = Internal.OptionalPolicy
local CoreActorExtension = Internal.CoreActorExtension
local survivorWorldAffiliation = Internal.survivorWorldAffiliation
local coreRegistry = Internal.coreRegistry
local worldAgeHours = Internal.worldAgeHours

local function _sortCmp2(left, right)
    if left.distSq == right.distSq then
        return left.actorId < right.actorId
    end
    return left.distSq < right.distSq
end

function Adapter.QueryPromotionCandidates(players, radius, now, core)
    core = core or PsychopatzCore
    local reg = coreRegistry(core)
    if not reg or type(players) ~= "table" or #players == 0 then
        return {}
    end
    radius = math.max(0, tonumber(radius) or 0)
    local radiusSq = radius * radius
    local promotedData = PNC.Registry and PNC.Registry.Data or {}
    local byID = {}

    local function considerActor(actor, distSq)
        if type(actor) ~= "table" or not actor.actorId then return end
        local id = tostring(actor.actorId)
        if promotedData[id] then return end
        if OptionalPolicy and not OptionalPolicy.ShouldProject(actor) then
            return
        end
        local exts = type(actor.extensions) == "table" and actor.extensions or {}
        local lease = type(actor.providerLease) == "table"
            and actor.providerLease or {}
        if not survivorWorldAffiliation(actor)
            and exts[CoreActorExtension.EXTENSION_ID] == nil
            and lease.state ~= "abstract"
            and lease.state ~= "materialized"
        then
            return
        end
        local existing = byID[id]
        if not existing or distSq < existing.distSq then
            byID[id] = { actorId = id, distSq = distSq }
        end
    end

    local auditDiag = PNC.PerformanceScalingDiagnostics
    local auditEnabled = auditDiag
        and type(auditDiag.IsPresenceTraversalAuditEnabled) == "function"
        and auditDiag.IsPresenceTraversalAuditEnabled() == true
        and type(auditDiag.LogPresenceTraversal) == "function"
    local spatialHitsCount = 0
    local worldGroupsCount = 0
    local journeyGroupsCount = 0
    local skippedDetails = nil
    if auditEnabled then skippedDetails = {} end

    if type(reg.QueryNearPosition) == "function" then
        for _, player in ipairs(players) do
            if player and type(player.getX) == "function" then
                local hits = reg:QueryNearPosition(
                    player:getX(), player:getY(), radius
                )
                spatialHitsCount = spatialHitsCount + #hits
                for i = 1, #hits do
                    local hit = hits[i]
                    if not promotedData[hit.actorId] then
                        local actor = reg.records and reg.records[hit.actorId]
                            or (type(reg.Get) == "function" and reg:Get(hit.actorId))
                        considerActor(actor, hit.distSq)
                    end
                end
            end
        end
    end

    local worldAuthority = PNC.CoreSurvivorWorldAuthority
    local worldRegistry = (worldAuthority and worldAuthority.Registry)
        or (PsychopatzCore and PsychopatzCore.SurvivorWorld
            and type(PsychopatzCore.SurvivorWorld.GetRuntimeRegistry) == "function"
            and PsychopatzCore.SurvivorWorld.GetRuntimeRegistry())
        or nil
    local auditWorldHour = nil
    -- ProjectGroupMemberPosition expects worldAgeHours, NOT real-time ms!
    local worldHour = nil
    if getGameTime and getGameTime() and getGameTime().getWorldAgeHours then
        worldHour = tonumber(getGameTime():getWorldAgeHours())
    end
    if worldHour == nil and PNC.Travel and PNC.Travel.Service
        and type(PNC.Travel.Service.WorldHour) == "function"
    then
        worldHour = tonumber(PNC.Travel.Service.WorldHour())
    end
    if worldHour == nil then
        local n = tonumber(now) or 0
        worldHour = n < 100000000 and n or 0
    end
    auditWorldHour = worldHour

    local combinedGroups = {}
    local seenGroupIDs = {}
    if worldRegistry and type(worldRegistry.ListGroups) == "function" then
        for _, g in ipairs(worldRegistry:ListGroups() or {}) do
            if type(g) == "table" and g.id and not seenGroupIDs[g.id] then
                seenGroupIDs[g.id] = true
                combinedGroups[#combinedGroups + 1] = g
            end
        end
    end
    if PNC.AbstractGroups and type(PNC.AbstractGroups.List) == "function" then
        for _, g in ipairs(PNC.AbstractGroups.List() or {}) do
            if type(g) == "table" and g.id and not seenGroupIDs[g.id] then
                seenGroupIDs[g.id] = true
                combinedGroups[#combinedGroups + 1] = g
            end
        end
    end

    if #combinedGroups > 0 then
        local groupRadiusSq = (radius + 24) * (radius + 24)
        local coarseCullSq = (radius + 48) * (radius + 48)
        local playerCoords = {}
        for pi = 1, #players do
            local pl = players[pi]
            if pl and type(pl.getX) == "function" and type(pl.getY) == "function" then
                playerCoords[#playerCoords + 1] = { x = pl:getX(), y = pl:getY() }
            end
        end
        worldGroupsCount = #combinedGroups
        local groupJourneyMod = PsychopatzCore and PsychopatzCore.Travel
            and PsychopatzCore.Travel.GroupJourney or nil
        for _, group in ipairs(combinedGroups) do
            local hasJourney = type(group.journey) == "table"
            local hasLocation = type(group.location) == "table"
            local skipStationaryFar = false
            if not hasJourney and hasLocation
                and tonumber(group.location.x) and tonumber(group.location.y)
                and #playerCoords > 0
            then
                local gx = tonumber(group.location.x)
                local gy = tonumber(group.location.y)
                skipStationaryFar = true
                for pi = 1, #playerCoords do
                    local dx = gx - playerCoords[pi].x
                    local dy = gy - playerCoords[pi].y
                    if (dx * dx + dy * dy) <= coarseCullSq then
                        skipStationaryFar = false
                        break
                    end
                end
            end
            if (hasJourney or hasLocation) and not skipStationaryFar then
                if type(group.journey) == "table" then
                    journeyGroupsCount = journeyGroupsCount + 1
                end
                local members = (type(group.memberActorIDs) == "table" and #group.memberActorIDs > 0)
                    and group.memberActorIDs
                    or (type(group.memberIds) == "table" and group.memberIds)
                    or {}
                if #members == 0 and skippedDetails and #skippedDetails < 6 then
                    skippedDetails[#skippedDetails + 1] = tostring(group.id) .. ":no_members"
                elseif #members > 0 then
                    local nearAnyPlayer = false
                    local liveState = PNC.Const and PNC.Const.PRESENCE_LIVE or "live"
                    for _, memberID in ipairs(members) do
                        local id = tostring(memberID)
                        local promotedRec = promotedData[id]
                        local actor = reg.records and reg.records[id]
                            or (type(reg.Get) == "function" and reg:Get(id))
                        if actor or promotedRec then
                            local fallbackWorld = actor and actor.world
                                or (promotedRec and { x = promotedRec.x, y = promotedRec.y, z = promotedRec.z or 0 })
                            local projectedPos = nil
                            if worldRegistry and type(worldRegistry.ProjectGroupMemberPosition) == "function" then
                                projectedPos = worldRegistry:ProjectGroupMemberPosition(
                                    group.id, id, fallbackWorld, worldHour
                                )
                            end
                            if (type(projectedPos) ~= "table" or not tonumber(projectedPos.x))
                                and type(group.journey) == "table"
                                and groupJourneyMod and type(groupJourneyMod.ProjectPosition) == "function"
                            then
                                projectedPos = groupJourneyMod.ProjectPosition(group.journey, worldHour)
                            end
                            if (type(projectedPos) ~= "table" or not tonumber(projectedPos.x))
                                and type(group.location) == "table"
                                and tonumber(group.location.x) and tonumber(group.location.y)
                            then
                                projectedPos = {
                                    x = tonumber(group.location.x),
                                    y = tonumber(group.location.y),
                                    z = tonumber(group.location.z) or 0,
                                }
                            end
                            if type(projectedPos) == "table"
                                and tonumber(projectedPos.x)
                                and tonumber(projectedPos.y)
                            then
                                local minD2 = math.huge
                                local withinRadius = false
                                for pi = 1, #playerCoords do
                                    local dx = tonumber(projectedPos.x) - playerCoords[pi].x
                                    local dy = tonumber(projectedPos.y) - playerCoords[pi].y
                                    local d2 = dx * dx + dy * dy
                                    if d2 < minD2 then minD2 = d2 end
                                    if d2 <= groupRadiusSq then
                                        nearAnyPlayer = true
                                    end
                                    if d2 <= radiusSq then
                                        withinRadius = true
                                    end
                                end
                                if withinRadius then
                                    if not promotedRec and actor then
                                        considerActor(actor, minD2)
                                        if byID[id] then
                                            byID[id].projectedX = tonumber(projectedPos.x)
                                            byID[id].projectedY = tonumber(projectedPos.y)
                                            byID[id].projectedZ = tonumber(projectedPos.z) or 0
                                        end
                                    elseif promotedRec
                                        and promotedRec.alive ~= false
                                        and promotedRec.presenceState ~= liveState
                                    then
                                        local jState = hasJourney and group.journey.state or nil
                                        local groupJourneyActive = hasJourney
                                            and (jState == "en_route"
                                                or jState == "waiting"
                                                or jState == "planned")
                                        local recTravel = type(promotedRec.travel) == "table"
                                            and promotedRec.travel or nil
                                        local travelModel = PNC.Travel and PNC.Travel.Model or nil
                                        local hasActiveIndividualTravel = recTravel ~= nil
                                            and ((travelModel and type(travelModel.IsActive) == "function"
                                                and travelModel.IsActive(recTravel) == true)
                                                or recTravel.state == "en_route"
                                                or recTravel.state == "waiting")
                                        local reenterAt = type(promotedRec.runtime) == "table"
                                            and tonumber(promotedRec.runtime.rangeExitReenterAt) or nil
                                        local curMs = tonumber(now)
                                            or (PNC.Core and PNC.Core.Now and tonumber(PNC.Core.Now()))
                                            or 0
                                        local inRangeExitCooldown = reenterAt ~= nil and curMs < reenterAt
                                        if groupJourneyActive
                                            and not hasActiveIndividualTravel
                                            and not inRangeExitCooldown
                                        then
                                            promotedRec.x = tonumber(projectedPos.x)
                                            promotedRec.y = tonumber(projectedPos.y)
                                            promotedRec.z = tonumber(projectedPos.z) or 0
                                            if PNC.SpatialIndex
                                                and type(PNC.SpatialIndex.UpdateNPC) == "function"
                                            then
                                                PNC.SpatialIndex.UpdateNPC(promotedRec)
                                            end
                                            promotedRec.runtime = promotedRec.runtime or {}
                                            promotedRec.runtime.forcePresenceCheck = true
                                            -- Schedule on the budgeted server scheduler instead of calling
                                            -- synchronous Presence.Reconcile (which triggers heavy Materialize
                                            -- directly inside server_prepare.presence_candidates).
                                            if PNC.Scheduler
                                                and type(PNC.Scheduler.Schedule) == "function"
                                            then
                                                PNC.Scheduler.Schedule(promotedRec, curMs, true)
                                            elseif PNC.Presence
                                                and type(PNC.Presence.Reconcile) == "function"
                                            then
                                                pcall(PNC.Presence.Reconcile, promotedRec)
                                            end
                                        end
                                    end
                                end
                                if not nearAnyPlayer then
                                    if skippedDetails and #skippedDetails < 6 and minD2 <= (radius * 3) * (radius * 3) then
                                        skippedDetails[#skippedDetails + 1] = tostring(group.id)
                                            .. ":dist=" .. tostring(math.floor(math.sqrt(minD2)))
                                            .. "@(" .. tostring(math.floor(projectedPos.x)) .. "," .. tostring(math.floor(projectedPos.y)) .. ")"
                                    end
                                    break
                                end
                            elseif skippedDetails and #skippedDetails < 6 then
                                skippedDetails[#skippedDetails + 1] = tostring(group.id) .. ":no_proj"
                            end
                        elseif skippedDetails and #skippedDetails < 6 then
                            skippedDetails[#skippedDetails + 1] = tostring(group.id) .. ":actor_missing(" .. id .. ")"
                        end
                    end
                end
            end
        end
    end

    local ordered = {}
    for _, entry in pairs(byID) do
        ordered[#ordered + 1] = entry
    end
    PC_Util.sort(ordered, _sortCmp2)
    if auditEnabled then
        local nowMs = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
        if (nowMs - (tonumber(Adapter._lastPromoAuditAt) or 0)) >= 2000 or #ordered > 0 then
            Adapter._lastPromoAuditAt = nowMs
            auditDiag.LogPresenceTraversal("core_promotion_scan", {
                "players=" .. tostring(#players),
                "radius=" .. tostring(radius),
                "worldHour=" .. tostring(auditWorldHour or "nil"),
                "spatialHits=" .. tostring(spatialHitsCount),
                "worldGroups=" .. tostring(worldGroupsCount),
                "journeyGroups=" .. tostring(journeyGroupsCount),
                "matched=" .. tostring(#ordered),
                "skipped=" .. (skippedDetails and #skippedDetails > 0 and table.concat(skippedDetails, ",") or "none"),
            })
        end
    end
    return ordered
end

local function _sortCmp3(a, b) return tostring(a) < tostring(b) end

function Adapter.PumpDemotions(now, core, options)
    options = type(options) == "table" and options or {}
    core = core or PsychopatzCore
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    if not PNC.Registry or type(PNC.Registry.Data) ~= "table" then
        return 0
    end
    local intervalMs = tonumber(
        PNC.Const and PNC.Const.CORE_DEMOTE_PUMP_MS
    ) or 1000
    if options.force ~= true
        and now - (tonumber(Adapter.LastDemotePumpAt) or 0) < intervalMs
    then
        return 0
    end
    Adapter.LastDemotePumpAt = now
    Adapter.Metrics.demotePumps = (tonumber(Adapter.Metrics.demotePumps) or 0) + 1

    local maxPerPump = math.max(1, math.floor(tonumber(
        options.max or (PNC.Const and PNC.Const.CORE_DEMOTE_MAX_PER_PUMP) or 2
    )))
    local budgetMs = options.force == true and 0
        or math.max(1, tonumber(options.budgetMs) or 5)
    local pumpStartedAt = (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or now
    local ids = {}
    for id, record in pairs(PNC.Registry.Data) do
        if type(record) == "table" and record.coreBacked == true then
            ids[#ids + 1] = tostring(id)
        end
    end
    if #ids == 0 then return 0 end
    PC_Util.sort(ids, _sortCmp3)

    local demoted = 0
    for i = 1, #ids do
        if demoted >= maxPerPump then break end
        if demoted > 0 and budgetMs > 0 and PNC.Core and PNC.Core.Now then
            local elapsed = (tonumber(PNC.Core.Now()) or pumpStartedAt) - pumpStartedAt
            if elapsed >= budgetMs then break end
        end
        local record = PNC.Registry.Data[ids[i]]
        if record and not Adapter.HasActiveHoomansResponsibility(record, now, options) then
            local ok = Adapter.DemoteCoreActor(record, core, {
                now = now,
                ignoreProximity = options.ignoreProximity,
                ignoreGrace = options.ignoreGrace,
            })
            if ok then
                demoted = demoted + 1
            end
        end
    end
    return demoted
end

