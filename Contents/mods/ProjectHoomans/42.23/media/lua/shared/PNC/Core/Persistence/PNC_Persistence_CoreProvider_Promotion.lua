-- Core actor promotion, default AI shelter/order assignment, and active responsibility checks.

local Adapter = PNC.Persistence.CoreProvider
local Internal = Adapter.Internal
local Types = Internal.Types
local OptionalPolicy = Internal.OptionalPolicy
local ActorInventoryBridge = Internal.ActorInventoryBridge
local CoreActorExtension = Internal.CoreActorExtension
local AFFILIATION_EXTENSION = Internal.AFFILIATION_EXTENSION
local actors = Internal.actors
local cloneTable = Internal.cloneTable
local survivorWorldAffiliation = Internal.survivorWorldAffiliation
local coreActorDefinition = Internal.coreActorDefinition
local applyCoreActorProjection = Internal.applyCoreActorProjection
local resolveCanonicalActor = Internal.resolveCanonicalActor
local hasInventoryBridgeDeps = Internal.hasInventoryBridgeDeps

local AI_BUILDING_CACHE_TTL_MS = 300000
local AI_BUILDING_CACHE_MAX = 32

local function isPlayerOwnedRecord(record)
    if type(record) ~= "table" then return false end
    return record.recruited == true
        or record.colonyOwned == true
        or record.ownerUsername ~= nil
        or record.ownerOnlineID ~= nil
        or record.ownerCharacterUUID ~= nil
end

local function aiBuildingCacheKey(record, actor, x, y, z)
    local sw = type(actor) == "table"
        and type(actor.extensions) == "table"
        and actor.extensions[AFFILIATION_EXTENSION] or nil
    local communityID = (type(sw) == "table" and sw.communityID)
        or record.communityID
    if communityID ~= nil and tostring(communityID) ~= "" then
        return "community:" .. tostring(communityID)
    end
    local groupID = (type(sw) == "table" and sw.groupID) or record.groupID
    if groupID ~= nil and tostring(groupID) ~= "" then
        return "group:" .. tostring(groupID)
    end
    return "cell:"
        .. tostring(math.floor((tonumber(x) or 0) / 32)) .. ":"
        .. tostring(math.floor((tonumber(y) or 0) / 32)) .. ":"
        .. tostring(math.floor(tonumber(z) or 0))
end

local function resolveCachedAIShelterSite(cacheKey, x, y, z, nowMs)
    local resolver = PNC.CommunitySiteResolver
    if not resolver or type(resolver.FindAvailableNear) ~= "function" then
        return nil
    end
    Adapter._aiBuildingOrderCache = Adapter._aiBuildingOrderCache or {}
    local cache = Adapter._aiBuildingOrderCache
    local cached = cache[cacheKey]
    if cached and (nowMs - (tonumber(cached.at) or 0)) < AI_BUILDING_CACHE_TTL_MS then
        return cached.site
    end
    local count = 0
    for _ in pairs(cache) do count = count + 1 end
    if count >= AI_BUILDING_CACHE_MAX then
        Adapter._aiBuildingOrderCache = {}
        cache = Adapter._aiBuildingOrderCache
    end
    local siteFilter = nil
    local mobileInternal = PNC.MobileGroupDirectorInternal
    if mobileInternal
        and type(mobileInternal.PlayerOwnershipSnapshot) == "function"
        and type(mobileInternal.ShelterFilter) == "function"
    then
        local okSnap, snap = pcall(mobileInternal.PlayerOwnershipSnapshot)
        if okSnap and snap then
            local okFilter, filter = pcall(mobileInternal.ShelterFilter, snap)
            if okFilter and type(filter) == "function" then
                siteFilter = filter
            end
        end
    end
    local ok, site = pcall(resolver.FindAvailableNear, x, y, z, {
        searchRadius = 64,
        searchStep = 8,
        siteFilter = siteFilter,
    })
    local chosen = (ok and type(site) == "table" and site.kind == "building"
        and type(site.home) == "table") and site or nil
    cache[cacheKey] = {
        site = chosen,
        at = nowMs,
    }
    return chosen
end

-- Core-bootstrapped AI community/group actors arrive without a Hoomans
-- orderSpec. Without one, JobSystem defaults to GuardAnchor on a single
-- outdoor tile. Assign a standard roam/shelter order so they path into
-- nearby buildings (both abstracted via MetaGrid and materialized) and
-- participate in AmbientVisitService + RoamAmbient + RoamingSeat.
local function assignDefaultAIOrder(record, actor, nowMs)
    if type(record) ~= "table" or record.orderSpec ~= nil
        or isPlayerOwnedRecord(record)
    then
        return false
    end
    local x = tonumber(record.x) or tonumber(record.anchorX)
    local y = tonumber(record.y) or tonumber(record.anchorY)
    local z = tonumber(record.z) or tonumber(record.anchorZ) or 0
    if not x or not y then return false end
    local Const = PNC.Const or {}
    local cacheKey = aiBuildingCacheKey(record, actor, x, y, z)
    local site = resolveCachedAIShelterSite(cacheKey, x, y, z, nowMs)
    if site and site.home then
        record.orderSpec = {
            kind = Const.ORDER_ROAM or "roam",
            roamMode = Const.ROAM_MODE_SHELTER or "shelter",
            ambientMobile = true,
            ambientObjective = "shelter",
            ambientSourceID = cacheKey,
            shelterSiteID = site.id,
            shelterBounds = site.bounds and cloneTable(site.bounds) or nil,
            x = tonumber(site.home.x) or x,
            y = tonumber(site.home.y) or y,
            z = tonumber(site.home.z) or z,
            radius = math.max(4, tonumber(site.home.radius) or 10),
            reachedDistance = 3,
            moveMode = "walk",
            ephemeralDefault = true,
        }
        return true
    end
    record.orderSpec = {
        kind = Const.ORDER_ROAM or "roam",
        roamMode = Const.ROAM_MODE_AREA or "area",
        x = x,
        y = y,
        z = z,
        radius = tonumber(Const.ROAM_DEFAULT_RADIUS) or 16,
        moveMode = "walk",
        ephemeralDefault = true,
    }
    return true
end

function Adapter.PromoteCoreActor(actorOrID, core, options)
    core = core or PsychopatzCore
    options = type(options) == "table" and options or {}
    if type(core) ~= "table" then
        return nil, "actor_and_core_required"
    end
    local actor, actorID = resolveCanonicalActor(actorOrID, core)
    if not actor then return nil, actorID end

    if OptionalPolicy and not OptionalPolicy.ShouldProject(actor) then
        local unavailable = PNC.Registry
            and type(PNC.Registry.Get) == "function"
            and PNC.Registry.Get(actorID) or nil
        if unavailable then
            OptionalPolicy.MarkUnavailable(
                unavailable, "optional_provider_unavailable")
        end
        return nil, "optional_provider_unavailable"
    end

    local exts = type(actor.extensions) == "table" and actor.extensions or {}
    local lease = type(actor.providerLease) == "table" and actor.providerLease or {}
    if not survivorWorldAffiliation(actor)
        and exts[CoreActorExtension.EXTENSION_ID] == nil
        and lease.state ~= "abstract"
        and lease.state ~= "materialized"
        and options.allowUnscoped ~= true
    then
        return nil, "not_survivor_world_actor"
    end

    if not PNC.Registry or type(PNC.Registry.Get) ~= "function"
        or type(PNC.Registry.AddRecord) ~= "function"
    then
        return nil, "pnc_registry_unavailable"
    end

    local projected, reason = Adapter.Project(actor, core)
    if not projected then return nil, reason end

    local existing = PNC.Registry.Data and PNC.Registry.Data[actorID] or nil
    if existing then
        applyCoreActorProjection(existing, actor, projected, {
            markDirty = options.markDirty == true,
        })
        return existing, "existing"
    end

    if PNC.Registry.RemoveRuntimeView then
        PNC.Registry.RemoveRuntimeView(actorID)
    end

    if not Types or type(Types.NewRecord) ~= "function" then
        return nil, "pnc_record_types_unavailable"
    end
    local record
    record, reason = Types.NewRecord(
        coreActorDefinition(actor, projected)
    )
    if not record then return nil, reason end
    record.coreBacked = true
    record.coreActorID = actorID
    record.persistenceAuthority = "core_extension"

    applyCoreActorProjection(record, actor, projected, { markDirty = false })

    if PNC.Persistence and PNC.Persistence.CoreSocial
        and type(PNC.Persistence.CoreSocial.FromCoreSocial) == "function"
        and type(actor.social) == "table"
    then
        local coreSocial = PNC.Persistence.CoreSocial.FromCoreSocial(
            actor.social,
            record.social
        )
        if type(coreSocial) == "table" then
            record.social = coreSocial
        end
    end
    if type(actor.persona) == "table" then
        record.persona = cloneTable(actor.persona)
    end
    if type(actor.knowledge) == "table" then
        record.knowledge = cloneTable(actor.knowledge)
    end

    if hasInventoryBridgeDeps() and type(actor.personalInventory) == "table" then
        local inv, invErr = ActorInventoryBridge.HydrateRecord(record, projected)
        if not inv then
            return nil, invErr or "core_inventory_hydration_failed"
        end
    end

    local hoomansExt = exts[CoreActorExtension.EXTENSION_ID]
    if type(hoomansExt) == "table" then
        CoreActorExtension.Apply(record, hoomansExt)
    end

    record.runtime = record.runtime or {}
    local nowMs = PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    record.runtime.promotedAt = nowMs
    record.runtime.promotionReason = tostring(options.reason or "demand")

    assignDefaultAIOrder(record, actor, nowMs)

    if not PNC.Registry.AddRecord(record) then
        return nil, "pnc_core_actor_record_add_failed"
    end
    if PNC.AutonomyScorer
        and type(PNC.AutonomyScorer.HydrateOnPromotion) == "function"
    then
        local elapsedHours = math.max(0,
            tonumber(actor.elapsedOfflineHours or actor.offlineHours) or 0)
        if elapsedHours == 0 and actor.lastSimulatedAt
            and actor.worldAgeHours
        then
            elapsedHours = math.max(0,
                (tonumber(actor.worldAgeHours) or 0)
                - (tonumber(actor.lastSimulatedAt) or 0))
        end
        PNC.AutonomyScorer.HydrateOnPromotion(record, elapsedHours, nowMs)
    end
    Adapter.Metrics.promotions = (tonumber(Adapter.Metrics.promotions) or 0) + 1
    return record, "created"
end

function Adapter.HydrateCoreActor(actor, core)
    if type(actor) ~= "table" or type(core) ~= "table" then
        return nil, "actor_and_core_required"
    end
    return Adapter.PromoteCoreActor(actor, core, { reason = "explicit_hydrate" })
end

local ACTIVE_ORDER_KINDS = {
    follow = true,
    patrol = true,
    guard = true,
    work = true,
    facility = true,
    facility_activity = true,
    escort = true,
    travel = true,
}

function Adapter.HasActiveHoomansResponsibility(record, now, options)
    if type(record) ~= "table" then
        return false, "invalid_record"
    end
    options = type(options) == "table" and options or {}
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local lifecycle = type(runtime.lifecycle) == "table"
        and runtime.lifecycle or {}

    local liveState = PNC.Const and PNC.Const.PRESENCE_LIVE or "live"
    if record.presenceState == liveState
        or (PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(record.id) ~= nil)
    then
        return true, "live_body"
    end
    if lifecycle.phase == "materializing" or lifecycle.phase == "releasing"
        or runtime.bodyLease ~= nil
    then
        return true, "body_transition"
    end
    if runtime.forceLive == true
        or runtime.debugPresenceOverride == true
        or runtime.abstractFollowMaterializeRequested == true
        or runtime.presenceHandoffRequested == true
        or (type(runtime.vehiclePassenger) == "table"
            and runtime.vehiclePassenger.active == true)
        or (type(runtime.conversationScene) == "table"
            and runtime.conversationScene.active == true)
    then
        return true, "explicit_runtime_hold"
    end
    if record.recruited == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerCharacterUUID ~= nil
            and tostring(record.ownerCharacterUUID) ~= "")
        or (type(record.generation) == "table"
            and tostring(record.generation.source or "")
                == "starting_companion_trait")
    then
        return true, "companion_owner"
    end
    if runtime.target ~= nil
        or runtime.attackAction ~= nil
        or (tonumber(runtime.inCombatUntil) or 0) > now
    then
        return true, "active_combat"
    end
    if type(record.health) == "table"
        and (record.health.state == "incapacitated"
            or record.health.state == "downed")
    then
        return true, "incapacitated"
    end
    local activeJob = tostring(record.activeJob or "")
    if activeJob ~= ""
        and activeJob ~= "Idle"
        and activeJob ~= "None"
        and activeJob ~= "RoamArea"
        and activeJob ~= "Roam"
        and activeJob ~= "GuardAnchor"
        and activeJob ~= "HuntNearestPlayer"
    then
        return true, "active_job"
    end
    local orderKind = type(record.orderSpec) == "table"
        and tostring(record.orderSpec.kind or "") or ""
    if ACTIVE_ORDER_KINDS[orderKind] then
        return true, "active_order:" .. orderKind
    end
    if type(record.travel) == "table"
        and (record.travel.active == true
            or (PNC.Travel and PNC.Travel.Model
                and type(PNC.Travel.Model.IsActive) == "function"
                and PNC.Travel.Model.IsActive(record.travel) == true))
    then
        return true, "active_travel"
    end
    if record.alive == false then
        return true, "dead_pending_retirement"
    end

    if options.ignoreGrace ~= true then
        local graceMs = tonumber(
            PNC.Const and PNC.Const.CORE_DEMOTE_GRACE_MS
        ) or 2000
        local promotedAt = tonumber(runtime.promotedAt) or 0
        local abstractedAt = tonumber(runtime.abstractedAt) or 0
        local eligibleAt = tonumber(runtime.demoteEligibleAt) or 0
        if now < promotedAt + graceMs
            or (abstractedAt > 0 and now < abstractedAt + graceMs)
            or (eligibleAt > 0 and now < eligibleAt)
        then
            return true, "demote_grace_window"
        end
    end

    if options.ignoreProximity ~= true
        and PNC.Core and type(PNC.Core.ForEachPlayer) == "function"
    then
        local keepRadius = tonumber(
            PNC.Const and PNC.Const.ABSTRACT_DISTANCE
        ) or 40
        local keepRadiusSq = keepRadius * keepRadius
        local nearPlayer = false
        PNC.Core.ForEachPlayer(function(player)
            if nearPlayer or not player or type(player.getX) ~= "function" then
                return
            end
            local dx = (tonumber(record.x) or 0) - tonumber(player:getX())
            local dy = (tonumber(record.y) or 0) - tonumber(player:getY())
            if (dx * dx + dy * dy) <= keepRadiusSq then
                nearPlayer = true
            end
        end)
        if nearPlayer then
            return true, "near_player"
        end
    end

    return false, "eligible_for_demotion"
end

