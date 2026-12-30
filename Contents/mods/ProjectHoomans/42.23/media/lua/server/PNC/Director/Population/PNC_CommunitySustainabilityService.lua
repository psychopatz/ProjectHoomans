-- Round-robin, O(1)-per-tick settlement supply sustainability, organic EntityWealth
-- growth/contraction, and emergent collapse.
-- Delegates all 6-resource drain, fortification decay, soft caps, and upkeep clock
-- to PsychopatzCore.SurvivorWorld.ResourceUpkeep (zero duplicate drain or .supplies).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CommunitySustainabilityService = PNC.CommunitySustainabilityService or {}

local Service = PNC.CommunitySustainabilityService
local ResourceUpkeep = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldResourceUpkeep"
local SettlementOps = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"
local RosterPool = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzRosterPool"
local EntityWealth = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth"
local ScopedWorldEvents = require
    "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
local EventTriggerIndex = require
    "PsychopatzCore/WorldEvents/PsychopatzEventTriggerIndex"

Service.MIN_TICK_DELTA_HOURS = ResourceUpkeep.MIN_DELTA_HOURS or 6.0
Service.STARVATION_COLLAPSE_HOURS = 48.0
Service.DEFAULT_BATCH_BUDGET = 2
Service.MAX_COMMUNITY_MEMBERS = 16
Service.MAX_GROUP_MEMBERS = 8
Service._cursor = Service._cursor or 0
Service._groupCursor = Service._groupCursor or 0
Service._registeredPlayerBases = Service._registeredPlayerBases or {}
Service._baseSyncCounter = Service._baseSyncCounter or 0

local function finite(v, fb)
    v = tonumber(v)
    if v == nil or v ~= v or v == math.huge or v == -math.huge then return tonumber(fb) or 0 end
    return v
end

local function residentCount(entity)
    if type(entity) ~= "table" then return 0 end
    if type(entity.memberIds) == "table" and #entity.memberIds > 0 then return #entity.memberIds end
    if type(entity.memberActorIDs) == "table" and #entity.memberActorIDs > 0 then return #entity.memberActorIDs end
    if type(entity.roster) == "table" and #entity.roster > 0 then return #entity.roster end
    return math.max(1, math.floor(finite(entity.population or entity.residentCount, 3)))
end

local function isPlayerOwned(entity)
    if type(entity) ~= "table" then return false end
    return SettlementOps.IsPlayerOwned(entity)
        or entity.isPlayerBase == true or entity.playerOwned == true or entity.claimantKey ~= nil
end

local function activeEffectsFor(entity, at)
    if not ScopedWorldEvents or type(ScopedWorldEvents.AggregateEffects) ~= "function" then return nil end
    local agg = ScopedWorldEvents.AggregateEffects({
        settlementID = entity and entity.id or nil,
        factionID = entity and (entity.factionId or entity.factionID) or nil,
    }, at)
    return agg and agg.effects or nil
end

local function registerOrganicMember(ownerKind, owner, at)
    local nextIdx = residentCount(owner) + 1
    local seed = tostring(ownerKind) .. ":" .. tostring(owner.id) .. ":" .. tostring(math.floor(finite(at, 0))) .. ":" .. tostring(nextIdx)
    local archID = RosterPool.RollArchetype(seed) or "general"
    local actorID = "organic:" .. tostring(owner.id) .. ":" .. tostring(math.floor(finite(at, 0))) .. ":" .. tostring(nextIdx)

    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local reg, factory = actors and actors.DefaultRegistry or nil, actors and actors.Factory or nil
    if reg and type(reg.Register) == "function" and factory and type(factory.Generate) == "function" then
        local home = type(owner.home) == "table" and owner.home or (type(owner.location) == "table" and owner.location) or {}
        local generated = factory.Generate({
            actorId = actorID, ownerMod = "ProjectHoomans", archetypeID = archID, identitySeed = seed,
            source = {
                ownerMod = "ProjectHoomans", kind = "organic_growth", archetypeID = archID,
                factionID = owner.factionId or owner.factionID,
                factionRole = ownerKind == "community" and "civilian" or "guard",
            },
            world = { x = finite(home.x, 0), y = finite(home.y, 0), z = finite(home.z, 0) },
        })
        if generated then pcall(reg.Register, reg, generated) end
    end
    if type(owner.memberIds) == "table" then
        owner.memberIds[#owner.memberIds + 1] = actorID
    elseif type(owner.memberActorIDs) == "table" then
        owner.memberActorIDs[#owner.memberActorIDs + 1] = actorID
    end
    if ownerKind == "community" then
        owner.population = math.max(residentCount(owner), finite(owner.population, 0) + 1)
    end
    local adapter = PNC.CoreSurvivorWorldAdapter
    if adapter then
        if ownerKind == "community" and type(adapter.CommitCommunity) == "function" then
            pcall(adapter.CommitCommunity, owner, "organic_wealth_recruit")
        elseif ownerKind == "group" and type(adapter.CommitGroup) == "function" then
            pcall(adapter.CommitGroup, owner, "organic_wealth_recruit")
        end
    end
    return actorID, archID
end

local function departLowestSeniorityMember(ownerKind, owner)
    local list = type(owner.memberIds) == "table" and owner.memberIds
        or (type(owner.memberActorIDs) == "table" and owner.memberActorIDs) or nil
    local removedID = (list and #list > 1) and table.remove(list, #list) or nil
    if ownerKind == "community" then
        owner.population = math.max(1, list and #list or (finite(owner.population, 2) - 1))
    end
    if removedID then
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        local reg = actors and actors.DefaultRegistry or nil
        if reg and type(reg.Retire) == "function" then
            pcall(reg.Retire, reg, removedID, "economic_distress_departure")
        end
    end
    local adapter = PNC.CoreSurvivorWorldAdapter
    if adapter then
        if ownerKind == "community" and type(adapter.CommitCommunity) == "function" then
            pcall(adapter.CommitCommunity, owner, "organic_wealth_departure")
        elseif ownerKind == "group" and type(adapter.CommitGroup) == "function" then
            pcall(adapter.CommitGroup, owner, "organic_wealth_departure")
        end
    end
    return removedID
end

function Service.DepositScavengerSupplies(group, at, communityOverride)
    if type(group) ~= "table" or (not group.homeCommunityId and type(communityOverride) ~= "table") then
        return false, "no_home_community"
    end
    local community = type(communityOverride) == "table" and communityOverride
        or (PNC.Communities and type(PNC.Communities.Get) == "function"
            and PNC.Communities.Get(group.homeCommunityId)) or nil
    if not community or community.status == "COLLAPSED" then return false, "community_unavailable" end

    local yieldTable = type(group.carriedYield) == "table" and group.carriedYield or nil
    if not yieldTable then
        local carriedScalar = math.max(0, finite(group.carriedSupplies, 0))
        if carriedScalar <= 0 then return false, "no_carried_supplies" end
        yieldTable = RosterPool.ComputeRunYield(group.memberIds, carriedScalar, activeEffectsFor(community, at))
    end

    local ok, report = ResourceUpkeep.ApplyYield(community, yieldTable, true)
    if not ok or type(report) ~= "table" or finite(report.totalAdded, 0) <= 0 then
        return false, "no_carried_supplies"
    end
    local res = community.resources or {}
    res.supplies = nil
    community.lastSupplyDepositAt = finite(at, 0)
    group.carriedYield = nil
    group.carriedSupplies = 0
    if EventTriggerIndex and type(EventTriggerIndex.RecordDelivery) == "function"
        and type(report.deposited) == "table"
    then
        for bucket, amt in pairs(report.deposited) do
            if (tonumber(amt) or 0) > 0 then
                EventTriggerIndex.RecordDelivery(community.id, bucket, amt, {
                    kind = "scavenger", groupID = group.id,
                }, { nowHours = finite(at, 0), entity = community })
            end
        end
    end
    return true, {
        communityId = community.id,
        deposited = report.totalAdded,
        yield = report.deposited,
        food = res.food, water = res.water, medical = res.medical,
        ammo = res.ammo, materials = res.materials, weapons = res.weapons,
    }
end

local function collapseCommunity(community, at)
    community.status = "COLLAPSED"
    community.collapsedAt = finite(at, 0)
    community.collapseReason = "supply_exhaustion"
    local home = type(community.home) == "table" and community.home or {}
    local cx, cy, cz = finite(home.x, 0), finite(home.y, 0), finite(home.z, 0)

    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and sw.CorridorGraph and type(sw.CorridorGraph.UnregisterSettlementNode) == "function" then
        sw.CorridorGraph.UnregisterSettlementNode(community.id)
    end
    if sw and sw.Events and type(sw.Events.Publish) == "function" then
        sw.Events.Publish({
            id = "settlement_collapsed:" .. tostring(community.id),
            kind = "SETTLEMENT_COLLAPSED", ownerMod = "ProjectHoomans",
            x = cx, y = cy, z = cz, createdAt = finite(at, 0), ttlHours = 72,
            summary = tostring(community.name or community.id) .. " collapsed from supply exhaustion",
            metadata = { communityId = community.id, reason = "supply_exhaustion" },
        })
    end
    local binding = PsychopatzCore and PsychopatzCore.EventWorldBinding or nil
    if binding and type(binding.ResolveTargetScope) == "function"
        and EventTriggerIndex and type(EventTriggerIndex.EvaluateSignal) == "function"
    then
        local neighbor = binding.ResolveTargetScope("nearest_friendly_settlement", {
            scope = "settlement", scopeID = community.id, metadata = { x = cx, y = cy },
        })
        if neighbor and neighbor.scopeID then
            EventTriggerIndex.EvaluateSignal("outcome", "settlement_collapsed", {
                scope = "settlement", scopeID = neighbor.scopeID, entity = neighbor.entity,
                scopeLabel = neighbor.scopeLabel, x = neighbor.x, y = neighbor.y, nowHours = finite(at, 0),
            }, { nowHours = finite(at, 0), originKind = "collapse_ripple", rootEventID = "collapse:" .. tostring(community.id) })
        end
    end
    if PNC.AbstractAftermathService and type(PNC.AbstractAftermathService.BroadcastOutcome) == "function" then
        pcall(PNC.AbstractAftermathService.BroadcastOutcome, {
            kind = "SETTLEMENT_COLLAPSED", x = cx, y = cy,
            text = tostring(community.name or "A nearby settlement")
                .. " has run out of food and disbanded - refugees spotted heading out.",
        }, at)
    end
    local members = type(community.memberIds) == "table" and community.memberIds or nil
    if members and #members > 0 and PNC.AbstractGroups and type(PNC.AbstractGroups.Create) == "function" then
        local okCreate, refGroup = pcall(PNC.AbstractGroups.Create, {
            id = "displaced_refugees:" .. tostring(community.id),
            groupType = "REFUGEE", factionId = community.factionId, memberIds = members,
            location = { id = "collapsed:" .. tostring(community.id), x = cx, y = cy, z = cz },
            mission = "SCAVENGE",
            resources = { food = 4, water = 4, medical = 2, ammo = 2, materials = 2, weapons = 1 },
            displacedFromSettlement = true, formerSettlementId = community.id,
        }, finite(at, 0))
        if okCreate and type(refGroup) == "table" then community.displacedGroupId = refGroup.id end
    end
    return true
end

function Service.EvaluateOrganicGrowth(community, at, effects)
    if type(community) ~= "table" or community.status == "COLLAPSED" or isPlayerOwned(community) then
        return nil
    end
    local decision = EntityWealth.EvaluateGrowthDecision(community, residentCount(community), {
        mutateEntity = true, effects = effects, maxMembers = Service.MAX_COMMUNITY_MEMBERS,
    })
    if decision.action == "recruit" then
        local actorID, archID = registerOrganicMember("community", community, at)
        decision.recruitedActorID, decision.recruitedArchetypeID = actorID, archID
    elseif decision.action == "depart" then
        decision.departedActorID = departLowestSeniorityMember("community", community)
    end
    return decision
end

function Service.TickCommunity(community, at)
    if type(community) ~= "table" then return false, "invalid_community" end
    if community.status == "COLLAPSED" or isPlayerOwned(community) then return false, "skipped" end
    at = finite(at, 0)
    local effects = activeEffectsFor(community, at)
    local ticked, detail = ResourceUpkeep.TickCommunity(community, at, { effects = effects })
    if not ticked then
        if detail == "initialized" then
            if type(community.resources) == "table" then community.resources.supplies = nil end
            return true, "initialized"
        end
        return false, detail == "not_due" and "cadence_wait" or tostring(detail)
    end
    if type(community.resources) == "table" then community.resources.supplies = nil end

    local pressure = ResourceUpkeep.GetResourcePressure(community, true)
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and sw.CorridorGraph and type(sw.CorridorGraph.UpdateSettlementState) == "function" then
        sw.CorridorGraph.UpdateSettlementState(community.id, {
            foodRatio = pressure.foodRatio, waterRatio = pressure.waterRatio,
            medicalRatio = pressure.medicalRatio, ammoRatio = pressure.ammoRatio,
            materialsRatio = pressure.materialsRatio, weaponsRatio = pressure.weaponsRatio,
            demandLevel = pressure.demandLevel, population = residentCount(community),
        })
    end
    if pressure.demandLevel ~= "normal" and community._lastShortageNoticeLevel ~= pressure.demandLevel then
        community._lastShortageNoticeLevel = pressure.demandLevel
        if sw and sw.Events and type(sw.Events.Publish) == "function" then
            local home = type(community.home) == "table" and community.home or {}
            sw.Events.Publish({
                id = "supply_shortage:" .. tostring(community.id),
                kind = "SUPPLY_SHORTAGE", ownerMod = "ProjectHoomans",
                x = finite(home.x, 0), y = finite(home.y, 0), z = finite(home.z, 0),
                createdAt = at, ttlHours = 36,
                summary = tostring(community.name or community.id) .. " needs supplies (" .. pressure.demandLevel .. ")",
                tags = { trade_demand = true, supply_shortage = true },
            }, at)
        end
    elseif pressure.demandLevel == "normal" then
        community._lastShortageNoticeLevel = nil
    end

    if finite(community.starvationHours, 0) >= Service.STARVATION_COLLAPSE_HOURS then
        collapseCommunity(community, at)
        return true, "collapsed"
    end

    Service.EvaluateOrganicGrowth(community, at, effects)
    EntityWealth.EvaluateSnapshot("community", community, {
        isCommunity = true, livingCount = residentCount(community),
    })
    local res = community.resources or {}
    return true, (finite(res.food, 0) <= 0.01 or finite(res.water, 0) <= 0.01) and "starving" or "sustained"
end

function Service.TickGroupEconomy(group, at)
    if type(group) ~= "table" or isPlayerOwned(group) then return false, "skipped" end
    local gType = string.upper(tostring(group.groupType or ""))
    if gType == "TRADER" or gType == "CARAVAN" then return false, "dt_owned" end
    at = finite(at, 0)
    local effects = activeEffectsFor(group, at)
    local ticked, detail = ResourceUpkeep.TickGroup(group, at, { effects = effects })
    if not ticked then return detail == "initialized", tostring(detail) end
    local decision = EntityWealth.EvaluateGrowthDecision(group, residentCount(group), {
        mutateEntity = true, effects = effects, maxMembers = Service.MAX_GROUP_MEMBERS,
    })
    if decision.action == "recruit" then
        registerOrganicMember("group", group, at)
    elseif decision.action == "depart" then
        departLowestSeniorityMember("group", group)
    end
    EntityWealth.EvaluateSnapshot("group", group, { isCommunity = false, livingCount = residentCount(group) })
    return true, "sustained"
end

function Service.SyncPlayerBaseHubs()
    local BaseService, Candidates = PNC.BaseService, PNC.SettlementCandidates
    if not BaseService or not Candidates or type(Candidates.RegisterPlayerBaseHub) ~= "function" then return 0 end
    local bases = type(BaseService.GetAll) == "function" and BaseService.GetAll()
        or (type(BaseService.List) == "function" and BaseService.List()) or nil
    if type(bases) ~= "table" then return 0 end
    local registered = 0
    for _, base in pairs(bases) do
        if type(base) == "table" and base.id and not Service._registeredPlayerBases[base.id] then
            local snap = type(BaseService.BuildSnapshot) == "function" and BaseService.BuildSnapshot(base) or nil
            local b = snap and snap.geometry and snap.geometry.bounds or nil
            local bx = b and ((b.minX + b.maxX) * 0.5) or tonumber(base.x)
            local by = b and ((b.minY + b.maxY) * 0.5) or tonumber(base.y)
            local bz = b and tonumber(b.minZ) or tonumber(base.z) or 0
            if bx and by and Candidates.RegisterPlayerBaseHub("player_base:" .. tostring(base.id), bx, by, bz, tostring(base.name or "Player Base")) then
                Service._registeredPlayerBases[base.id] = true
                registered = registered + 1
            end
        end
    end
    return registered
end

function Service.TickBatch(at, budget)
    Service._baseSyncCounter = (Service._baseSyncCounter or 0) + 1
    if Service._baseSyncCounter == 1 or (Service._baseSyncCounter % 12) == 0 then
        Service.SyncPlayerBaseHubs()
    end
    budget = math.max(1, math.floor(tonumber(budget) or Service.DEFAULT_BATCH_BUDGET))
    local processed = 0
    if PNC.Communities and type(PNC.Communities.List) == "function" then
        local list = PNC.Communities.List() or {}
        local total, visited = #list, 0
        while processed < budget and visited < total do
            Service._cursor = (Service._cursor % total) + 1
            if Service.TickCommunity(list[Service._cursor], at) then processed = processed + 1 end
            visited = visited + 1
        end
    end
    if PNC.AbstractGroups and type(PNC.AbstractGroups.List) == "function" then
        local gList = PNC.AbstractGroups.List() or {}
        local gTotal, gVisited, gDone = #gList, 0, 0
        while gDone < budget and gVisited < gTotal do
            Service._groupCursor = (Service._groupCursor % gTotal) + 1
            if Service.TickGroupEconomy(gList[Service._groupCursor], at) then gDone = gDone + 1 end
            gVisited = gVisited + 1
        end
    end
    return processed
end

return Service
