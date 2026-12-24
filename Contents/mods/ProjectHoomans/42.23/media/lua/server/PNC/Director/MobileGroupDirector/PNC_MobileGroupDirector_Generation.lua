if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.MobileGroupDirector = PNC.MobileGroupDirector or {}
PNC.MobileGroupDirectorInternal = PNC.MobileGroupDirectorInternal or {}

local Director = PNC.MobileGroupDirector
local H = PNC.MobileGroupDirectorInternal
local Constants = PNC.FactionConstants
local CommunityConstants = PNC.CommunityConstants
local Factions = PNC.Factions
local Archetypes = PNC.FactionArchetypes
local Resolver = PNC.CommunitySiteResolver
local Core = PNC.Core
local Const = PNC.Const

local function applyMemberSpec(spawnDefinition, memberSpec)
    if type(memberSpec) ~= "table" then return spawnDefinition end
    local fields = {
        "displayName", "name", "identitySeed", "identity", "isFemale",
        "archetypeID", "appearance", "appearanceAuthored",
        "appearanceProvenance", "startingItems",
        "inventoryAuthority", "personalInventory", "coreActorID",
        "inventoryTemplateRef", "equipment", "weaponMode",
    }
    for _, key in ipairs(fields) do
        if memberSpec[key] ~= nil then
            spawnDefinition[key] = Core.DeepCopy(memberSpec[key])
        end
    end
    if memberSpec.actorID ~= nil then
        spawnDefinition.id = tostring(memberSpec.actorID)
    end
    if memberSpec.inventoryAuthority == "canonical" then
        spawnDefinition.equipmentSpawnMode = nil
    end
    return spawnDefinition
end

-- Materialize a group that Core has already planned and committed. This is
-- deliberately separate from GenerateForFaction: Hoomans owns the physical
-- record/body/mobile projection, while Core remains the only creator of the
-- canonical group and actor roster.
function Director.MaterializeCoreGroup(factionID, spec)
    spec = type(spec) == "table" and spec or {}
    if type(spec.actorIDs) ~= "table" or #spec.actorIDs < 1 then
        return false, "canonical_actor_ids_required"
    end
    if type(spec.memberSpecs) ~= "table"
        or #spec.memberSpecs ~= #spec.actorIDs
    then
        return false, "canonical_member_specs_required"
    end

    local request = {}
    for key, value in pairs(spec) do request[key] = value end
    request.canonicalGroup = true
    request.uniqueNPC = false
    return Director.GenerateForFaction(factionID, request)
end

function Director.GenerateForFaction(factionID, spec)
    if not H.Authority() then return false, "not_authority" end
    spec = type(spec) == "table" and spec or {}
    local faction = Factions.Get(factionID)
    local UniqueRegistry = PNC.UniqueNPCRegistry
    if not faction then return false, "faction_not_found" end
    if faction.status ~= "active" then
        return false, "faction_not_active"
    end
    if not Archetypes.SupportsMobile
        or not Archetypes.SupportsMobile(faction.archetypeID)
    then
        return false, "mobile_archetype_not_allowed"
    end
    local at = H.WorldAge(spec.worldAgeHours)
    local mode = H.PathMode(
        spec.mobilePathMode,
        faction.mobile and faction.mobile.pathMode
    )
    local controlMode = spec.mobileControlMode
        or spec.mobilePathMode and (
            mode == Constants.MOBILE_PATH_PLAYER
                and Constants.MOBILE_CONTROL_STRATEGIC
                or Constants.MOBILE_CONTROL_AMBIENT
        )
        or faction.mobile and faction.mobile.controlMode
        or mode == Constants.MOBILE_PATH_PLAYER
            and Constants.MOBILE_CONTROL_STRATEGIC
        or Constants.MOBILE_CONTROL_AMBIENT
    local site, siteReason = H.ResolveSite(
        faction,
        spec,
        at,
        false
    )
    if not site then return false, siteReason end
    local count = H.GroupSize(spec.groupSize)
    local plannedActorIDs = type(spec.actorIDs) == "table"
        and spec.actorIDs or nil
    if spec.canonicalGroup == true
        and (not plannedActorIDs
            or type(spec.memberSpecs) ~= "table"
            or #spec.memberSpecs ~= #plannedActorIDs)
    then
        return false, "canonical_group_contract_invalid"
    end
    if plannedActorIDs and #plannedActorIDs ~= count then
        return false, "actor_plan_size_mismatch"
    end
    -- An optional per-group role sequence (validated against the archetype) so a
    -- caller can generate a group that is not the archetype's default roster,
    -- for example a trading caravan that roams without its faction leader.
    local roleOrder
    if spec.roleOrder ~= nil then
        local roleReason
        roleOrder, roleReason = H.ValidRoleOrder(faction, spec.roleOrder)
        if not roleOrder then return false, roleReason end
    end
    local requestedPresence = H.PresenceMode(spec.presenceMode)
    local siteLoaded = Resolver.IsSiteLoaded(site)
    local requestLive = requestedPresence == "live"
        or requestedPresence == "auto" and siteLoaded
            and spec.allowLive ~= false
    local points = Resolver.FindSpawnPoints(site, count)
    local created = {}
    local liveCount = 0
    local abstractCount = 0
    local uniqueClaim
    local uniqueDefinition
    local rosterSeed = spec.generation and spec.generation.seed or faction.id or at
    local defaultArchetypeID = H.NPCArchetype(faction, 1, rosterSeed)
    local function rollbackCreated(reason)
        local prior
        for _, priorRecord in ipairs(created) do
            prior = priorRecord
            if PNC.Factions and PNC.Factions.RemoveNPC then
                PNC.Factions.RemoveNPC(
                    faction.id,
                    prior.id,
                    "group_generation_rollback",
                    at
                )
            end
            if PNC.API and PNC.API.Despawn then
                PNC.API.Despawn(prior.id)
            end
        end
        if uniqueClaim and UniqueRegistry
            and UniqueRegistry.RollbackSpawn
        then
            UniqueRegistry.RollbackSpawn(uniqueClaim, reason)
        end
    end
    if spec.uniqueNPC ~= false and UniqueRegistry
        and UniqueRegistry.PrepareForGeneration
    then
        uniqueClaim, uniqueDefinition = UniqueRegistry.PrepareForGeneration({
            generationId = spec.generation and spec.generation.generationId,
            seed = spec.generation and spec.generation.seed or at,
            worldAgeHours = at,
            archetypeID = defaultArchetypeID,
            generation = spec.generation,
            poolChance = spec.uniquePoolChance,
            force = spec.forceUniqueNPC == true,
        })
    end
    local index
    for index = 1, count do
        local point = points[index]
        local spawnDefinition = {
            id = plannedActorIDs and plannedActorIDs[index] or nil,
            tacticalClass = "neutral",
            archetypeID = H.NPCArchetype(faction, index, rosterSeed),
            x = point.x,
            y = point.y,
            z = point.z,
            anchorX = site.home.x,
            anchorY = site.home.y,
            anchorZ = site.home.z,
            orderSpec = H.MobileOrder(faction, {
                pathMode = mode,
            }, site),
            forceLive = requestLive and siteLoaded,
            equipmentSpawnMode = nil,
            factionID = faction.id,
            factionArchetypeID = faction.archetypeID,
            membershipStatus = "member",
            factionRole = H.FactionRole(faction, index, roleOrder),
            factionJoinedAt = at,
            debug = spec.debug == true,
            generation = spec.generation,
        }
        if index == 1 and uniqueDefinition then
            local resolved = Core.DeepCopy(uniqueDefinition)
            resolved.id = spawnDefinition.id
            resolved.tacticalClass = spawnDefinition.tacticalClass
            resolved.x = spawnDefinition.x
            resolved.y = spawnDefinition.y
            resolved.z = spawnDefinition.z
            resolved.anchorX = spawnDefinition.anchorX
            resolved.anchorY = spawnDefinition.anchorY
            resolved.anchorZ = spawnDefinition.anchorZ
            resolved.orderSpec = spawnDefinition.orderSpec
            resolved.forceLive = spawnDefinition.forceLive
            resolved.equipmentSpawnMode = spawnDefinition.equipmentSpawnMode
            resolved.factionID = spawnDefinition.factionID
            resolved.membershipStatus = spawnDefinition.membershipStatus
            resolved.factionRole = spawnDefinition.factionRole
            resolved.factionJoinedAt = spawnDefinition.factionJoinedAt
            resolved.debug = spawnDefinition.debug
            resolved.generation = spawnDefinition.generation
            spawnDefinition = resolved
        end
        spawnDefinition = applyMemberSpec(
            spawnDefinition,
            spec.memberSpecs and spec.memberSpecs[index] or nil
        )
        local record = PNC.API.Spawn(spawnDefinition)
        if not record then
            rollbackCreated("npc_spawn_failed")
            return false, "npc_spawn_failed"
        end
        if uniqueClaim and index == 1 and UniqueRegistry
            and UniqueRegistry.CommitSpawn
        then
            local committed, commitReason = UniqueRegistry.CommitSpawn(
                uniqueClaim,
                record,
                at
            )
            if not committed then
                created[#created + 1] = record
                rollbackCreated(commitReason or "unique_commit_failed")
                return false, "unique_commit_failed"
            end
        end
        if requestedPresence == "abstract" then
            -- Abstract is an initial placement preference, not a permanent
            -- bodyless lock. Nearby players must still be able to materialize
            -- this NPC through the normal presence pipeline.
            record.runtime.abstractPreference = true
            record.runtime.forceAbstract = nil
            if record.presenceState == Const.PRESENCE_LIVE
                and PNC.Presence and PNC.Presence.Abstract
            then
                PNC.Presence.Abstract(
                    record,
                    "mobile_director_force_abstract"
                )
            end
        end
        if record.presenceState == Const.PRESENCE_LIVE then
            liveCount = liveCount + 1
        else
            abstractCount = abstractCount + 1
        end
        created[#created + 1] = record
    end
    local previous = faction.mobile
    local state = H.BuildMobileState(
        site,
        mode,
        at,
        previous,
        previous ~= nil,
        controlMode,
        spec.mobilityIntent
    )
    local ok, reason, mobile = Factions.SetMobileGroup(
        faction.id,
        state,
        "mobile_group_generated"
    )
    if not ok then
        rollbackCreated(reason or "mobile_group_commit_failed")
        return false, reason
    end
    -- `spec.assignLeader == false` keeps an explicitly leaderless group from
    -- silently becoming a faction leader. Base-less roaming groups do not
    -- imply a hidden home or an offscreen leader.
    if spec.assignLeader ~= false
        and not faction.leaderNPCID
        and created[1]
    then
        Factions.SetLeader(faction.id, created[1].id, at)
    end
    if PNC.AbstractGroups and PNC.AbstractGroups.ImportMobileFaction then
        local importedGroup = PNC.AbstractGroups.ImportMobileFaction(
            Factions.Get(faction.id),
            { groupID = spec.groupID }
        )
        -- Put debug-spawned ambient mobile groups onto the unified SurvivorWorld
        -- corridor travel pipeline, but never hijack strategic player-hunting
        -- raids away from their player-base hunt objective.
        if type(importedGroup) == "table"
            and spec.debug == true
            and controlMode ~= Constants.MOBILE_CONTROL_STRATEGIC
            and mode ~= Constants.MOBILE_PATH_PLAYER
            and importedGroup.state ~= "TRAVELING"
            and PNC.AbstractTraversal
            and type(PNC.AbstractTraversal.ChooseDestination) == "function"
            and type(PNC.AbstractTraversal.Begin) == "function"
        then
            local dest = PNC.AbstractTraversal.ChooseDestination(importedGroup)
            if dest then
                local started = PNC.AbstractTraversal.Begin(importedGroup, dest, at)
                if started and PNC.Travel and PNC.Travel.Service
                    and type(PNC.Travel.Service.OnMaterialized) == "function"
                then
                    for _, record in ipairs(created) do
                        if record and record.presenceState == Const.PRESENCE_LIVE then
                            PNC.Travel.Service.OnMaterialized(record)
                        end
                    end
                end
            end
        end
    end
    local ids = {}
    for _, record in ipairs(created) do
        ids[#ids + 1] = record.id
    end
    return true, "mobile_group_generated", {
        factionID = faction.id,
        mobile = mobile,
        siteID = site.id,
        siteKind = site.kind,
        siteLoaded = siteLoaded,
        siteSelectionReason = siteReason,
        presenceMode = requestedPresence,
        pathMode = mode,
        requestedCount = count,
        createdCount = #ids,
        liveCount = liveCount,
        abstractCount = abstractCount,
        npcIDs = ids,
        memberSpecs = type(spec.memberSpecs) == "table"
            and Core.DeepCopy(spec.memberSpecs) or nil,
    }
end
