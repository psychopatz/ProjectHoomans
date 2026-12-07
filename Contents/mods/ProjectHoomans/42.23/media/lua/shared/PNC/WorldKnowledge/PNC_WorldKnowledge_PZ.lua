-- Bounded Hoomans adapter for authoritative world-state transitions.
--
-- The exact Build 42.20 Lua binding for each global utility is not frozen in
-- this repository. Readers are therefore injected by the verified authority
-- owner. An absent or failing reader is explicitly unknown; this module never
-- turns a guessed default into a world fact.

PNC = PNC or {}
local Adapter = PNC.WorldKnowledge
if not Adapter then return nil end

Adapter.WorldState = Adapter.WorldState or { last = nil, sequence = {} }
Adapter.PropagationTrace = Adapter.PropagationTrace or {}

local DOMAINS = { "helicopter", "power", "water", "season" }

local function now()
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return tonumber(gameTime:getWorldAgeHours()) or 0
    end
    return 0
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function normalize(domain, value, source)
    if type(value) == "table" then
        source = value.source or source
        if value.known == false or value.status == "unknown" then
            return { known = false, status = "unknown",
                reason = tostring(value.reason or "authority_unknown"),
                source = source }
        end
        value = value.value ~= nil and value.value or value.status
    end
    if value == nil then
        return { known = false, status = "unknown",
            reason = "authority_unknown", source = source }
    end
    if domain == "season" then
        local text = tostring(value)
        if text == "" or text == "unknown" then
            return { known = false, status = "unknown",
                reason = "season_authority_unknown", source = source }
        end
        return { known = true, value = text, status = text, source = source }
    end
    if type(value) ~= "boolean" then
        return { known = false, status = "unknown",
            reason = "boolean_authority_invalid", source = source }
    end
    return { known = true, value = value,
        status = value and "on" or "off", source = source }
end

local function read(reader, domain)
    if type(reader) ~= "function" then
        return normalize(domain, nil, "reader_unavailable")
    end
    local ok, value, source = pcall(reader)
    if not ok then
        return { known = false, status = "unknown",
            reason = "authority_reader_error", source = domain }
    end
    return normalize(domain, value, source or domain)
end

function Adapter.ResetWorldStateRuntime()
    Adapter.WorldState = { last = nil, sequence = {} }
    Adapter.PropagationTrace = {}
end

function Adapter.ReadAuthoritativeWorldState(readers)
    readers = type(readers) == "table" and readers or {}
    local result = {}
    for index = 1, #DOMAINS do
        local domain = DOMAINS[index]
        result[domain] = read(readers[domain], domain)
    end
    return result
end

local function defaultWorld()
    if type(getWorld) ~= "function" then return nil end
    local ok, world = pcall(getWorld)
    return ok and world or nil
end

function Adapter.DefaultAuthorityReaders()
    return {
        helicopter = function()
            local world = defaultWorld()
            local helicopter = world and world.helicopter or nil
            if helicopter and type(helicopter.isActive) == "function" then
                return helicopter:isActive(), "IsoWorld.helicopter:isActive"
            end
            if world and type(world.getHelicopter) == "function" then
                local ok, value = pcall(world.getHelicopter, world)
                helicopter = ok and value or nil
                if helicopter and type(helicopter.isActive) == "function" then
                    return helicopter:isActive(), "IsoWorld:getHelicopter:isActive"
                end
            end
            return nil, "helicopter_api_unavailable"
        end,
        power = function()
            local world = defaultWorld()
            if world and type(world.isHydroPowerOn) == "function" then
                return world:isHydroPowerOn(), "IsoWorld:isHydroPowerOn"
            end
            return nil, "power_api_unavailable"
        end,
        water = function()
            local coreAdapter = PsychopatzCore and PsychopatzCore.WorldEventAdapter or nil
            if coreAdapter and type(coreAdapter.ReadUtilityAuthority) == "function" then
                local auth = coreAdapter.ReadUtilityAuthority()
                if type(auth) == "table" and type(auth.water) == "table" and auth.water.known == true then
                    return auth.water.on, auth.water.source
                end
            end
            return nil, "water_global_authority_unverified"
        end,
        season = function()
            if type(getClimateManager) == "function" then
                local ok, climate = pcall(getClimateManager)
                if ok and climate and type(climate.getSeasonName) == "function" then
                    return climate:getSeasonName(), "ClimateManager:getSeasonName"
                end
            end
            return nil, "season_api_unavailable"
        end,
    }
end

function Adapter.ObserveDefaultAuthority(options)
    return Adapter.ObserveAuthoritativeWorldState(
        Adapter.DefaultAuthorityReaders(), options)
end

local function changed(previous, current)
    if not previous or previous.known ~= true then return true end
    return previous.status ~= current.status
end

function Adapter.PublishWorldStateTransition(previous, current, options)
    options = type(options) == "table" and options or {}
    current = type(current) == "table" and current or {}
    local facts = {}
    local at = tonumber(options.at) or now()
    for index = 1, #DOMAINS do
        local domain = DOMAINS[index]
        local state = current[domain]
        if state and state.known == true
            and changed(previous and previous[domain], state)
            and Adapter.Core
        then
            local sequence = (Adapter.WorldState.sequence[domain] or 0) + 1
            Adapter.WorldState.sequence[domain] = sequence
            local prior = previous and previous[domain] or nil
            local fact = Adapter.Publish({
                producer = "hoomans:pz_world",
                kind = "world.state",
                subject = { id = "world:" .. domain, kind = "world_state" },
                eventID = "world:" .. domain .. ":" .. tostring(sequence),
                occurredAt = at, observedAt = at,
                severity = domain == "helicopter" and 0.7 or 0.4,
                retention = prior and "historical" or "derived_current",
                payload = {
                    domain = domain, status = state.status, value = state.value,
                    previousStatus = prior and prior.status or nil,
                    source = tostring(state.source or options.source or "authority"),
                    transition = prior and "changed" or "initial",
                },
            })
            if fact then facts[#facts + 1] = fact end
        end
    end
    return facts
end

function Adapter.ObserveAuthoritativeWorldState(readers, options)
    options = type(options) == "table" and options or {}
    local current = Adapter.ReadAuthoritativeWorldState(readers)
    local previous = Adapter.WorldState.last
    local facts = Adapter.PublishWorldStateTransition(previous, current, options)
    Adapter.WorldState.last = copy(current)
    return current, facts
end

function Adapter.CheckEpistemicStatus(record, factID)
    local core = Adapter.Core
    local id = Adapter.ActorID(record)
    if not core or not id or not factID then return "unknown", nil, nil end
    local ref = core.ActorKnowledge.Get(core.KnowledgeState, id, factID)
    local fact = core.Ledger.Get(core.LedgerState, factID)
    if not ref or not fact then return "unknown", nil, nil end
    return core.ResolveEpistemicStatus(fact, ref), fact, ref
end

function Adapter.AcquirePublicFact(record, factID, options)
    options = type(options) == "table" and options or {}
    if options.authorized ~= true then return nil, "public_authorization_required" end
    local core = Adapter.Core
    local id = Adapter.ActorID(record)
    if not core or not id then return nil, "actor_invalid" end
    return core.Acquire(id, factID, {
        authorized = true,
        provenance = options.provenance or "public",
        confidence = options.confidence or 0.8,
        source = options.source or "public_authority",
        acquisitionPath = options.acquisitionPath or "public",
        learnedAt = options.learnedAt or now(),
    })
end

local function addTrace(entry)
    Adapter.PropagationTrace[#Adapter.PropagationTrace + 1] = entry
    while #Adapter.PropagationTrace > 64 do
        table.remove(Adapter.PropagationTrace, 1)
    end
end

function Adapter.PropagateConversation(fromRecord, toRecord, options)
    options = type(options) == "table" and options or {}
    local channel = tostring(options.channel or "conversation")
    if options.authorized ~= true then
        addTrace({ fromActorID = Adapter.ActorID(fromRecord),
            toActorID = Adapter.ActorID(toRecord), channel = channel,
            accepted = false, reason = "propagation_authorization_required" })
        return nil, "propagation_authorization_required"
    end
    if channel ~= "conversation" and channel ~= "radio"
        and channel ~= "faction"
    then
        addTrace({ fromActorID = Adapter.ActorID(fromRecord),
            toActorID = Adapter.ActorID(toRecord), channel = channel,
            accepted = false, reason = "propagation_channel_invalid" })
        return nil, "propagation_channel_invalid"
    end
    if not Adapter.Core then return nil, "core_world_knowledge_unavailable" end
    local transferred, reason = Adapter.Core.Share(
        Adapter.ActorID(fromRecord), Adapter.ActorID(toRecord), {
            authorized = true,
            max = options.max or 3,
            now = options.now or now(),
            cooldown = options.cooldown or 24,
            provenance = channel == "radio" and "radio" or "told",
            source = options.source or channel,
            acquisitionPath = options.acquisitionPath or channel,
            confidence = options.confidence or 0.85,
        })
    addTrace({ fromActorID = Adapter.ActorID(fromRecord),
        toActorID = Adapter.ActorID(toRecord), channel = channel,
        accepted = transferred ~= nil, reason = reason,
        transferred = transferred and copy(transferred) or {} })
    return transferred, reason
end

Adapter.HELICOPTER_HEARING_RADIUS = 450

function Adapter.IsRecordIndoors(record, opts)
    if type(opts) == "table" and type(opts.isIndoors) == "function" then
        return opts.isIndoors(record) == true
    end
    if type(record) ~= "table" then return false end
    if record.indoors == true then return true end
    if type(getCell) ~= "function" then return false end
    local cell = getCell()
    if not cell or type(cell.getGridSquare) ~= "function" then return false end
    local sq = cell:getGridSquare(
        math.floor(tonumber(record.x) or 0),
        math.floor(tonumber(record.y) or 0),
        math.floor(tonumber(record.z) or 0)
    )
    return sq ~= nil and sq.getRoom and sq:getRoom() ~= nil
end

function Adapter.SyncHelicopterPerception(hx, hy, factID, nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local core = Adapter.Core
    if not core or not factID or hx == nil or hy == nil then return 0 end
    local spatial = opts.spatial or PNC.SpatialIndex
    if type(spatial) ~= "table" then return 0 end

    local list = nil
    local radius = tonumber(opts.radius) or Adapter.HELICOPTER_HEARING_RADIUS
    if type(spatial.QueryNPCs) == "function" then
        list = spatial.QueryNPCs(hx, hy, radius)
    elseif type(spatial.QueryActors) == "function" then
        local area = spatial.QueryActors(hx, hy, radius)
        list = type(area) == "table" and area.npcs or nil
    end
    if type(list) ~= "table" then return 0 end

    local acquired = 0
    local maxBatch = math.min(#list, tonumber(opts.maxActors) or 24)
    for i = 1, maxBatch do
        local rec = list[i]
        local actorID = type(rec) == "table" and rec.alive ~= false and Adapter.ActorID(rec) or nil
        if actorID then
            local indoors = Adapter.IsRecordIndoors(rec, opts)
            local existing = core.ActorKnowledge.Get(core.KnowledgeState, actorID, factID)
            local shouldAcquire = existing == nil
                or (existing.provenance == "environmental" and not indoors)
                or (existing.provenance == "told" or existing.provenance == "radio")
            if shouldAcquire then
                local provenance = indoors and "environmental" or "witnessed"
                local confidence = indoors and 0.65 or 0.95
                local path = indoors and "helicopter_indoor_audio" or "helicopter_outdoor_visual"
                local ok = core.Acquire(actorID, factID, {
                    authorized = true,
                    provenance = provenance,
                    source = indoors and "helicopter_sound" or "helicopter_sight",
                    acquisitionPath = path,
                    confidence = confidence,
                    learnedAt = tonumber(nowHours) or now(),
                })
                if ok then acquired = acquired + 1 end
            end
        end
    end
    return acquired
end

function Adapter.ObserveHelicopterEpisode(nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local coreAdapter = PsychopatzCore and PsychopatzCore.WorldEventAdapter or nil
    if type(coreAdapter) ~= "table" or type(coreAdapter.ObserveHelicopter) ~= "function" then
        return nil, "core_world_event_adapter_unavailable"
    end
    local at = tonumber(nowHours) or now()
    local res, status = coreAdapter.ObserveHelicopter(at, opts)
    if type(res) == "table" and (res.action == "started" or res.action == "updated") and res.factID then
        local acquired = Adapter.SyncHelicopterPerception(res.x, res.y, res.factID, at, opts)
        res.actorsUpdated = acquired
    end
    return res, status
end

local LIVE_EVENT_PERCEPTION_RADII = {
    ambient_gunfire = 450,
    ambient_scream = 320,
    world_house_alarm = 400,
    world_fire_hazard = 120,
}

function Adapter.SyncLiveEventPerception(x, y, factID, radius, nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local core = Adapter.Core
    if not core or not factID or x == nil or y == nil then return 0 end
    local spatial = opts.spatial or PNC.SpatialIndex
    if type(spatial) ~= "table" then return 0 end

    local list = nil
    local rad = tonumber(radius) or 320
    if type(spatial.QueryNPCs) == "function" then
        list = spatial.QueryNPCs(x, y, rad)
    elseif type(spatial.QueryActors) == "function" then
        local area = spatial.QueryActors(x, y, rad)
        list = type(area) == "table" and area.npcs or nil
    end
    if type(list) ~= "table" then return 0 end

    local acquired = 0
    local maxBatch = math.min(#list, tonumber(opts.maxActors) or 24)
    for i = 1, maxBatch do
        local rec = list[i]
        local actorID = type(rec) == "table" and rec.alive ~= false and Adapter.ActorID(rec) or nil
        if actorID then
            local indoors = Adapter.IsRecordIndoors(rec, opts)
            local existing = core.ActorKnowledge.Get(core.KnowledgeState, actorID, factID)
            if not existing then
                local witnessed = opts.forceWitnessed == true or not indoors
                local provenance = witnessed and "witnessed" or "environmental"
                local ok = core.Acquire(actorID, factID, {
                    authorized = true,
                    provenance = provenance,
                    source = witnessed and "ambient_nearby" or "ambient_sound",
                    acquisitionPath = witnessed and "outdoor_nearby" or "indoor_audio",
                    confidence = witnessed and 0.90 or 0.70,
                    learnedAt = tonumber(nowHours) or now(),
                })
                if ok then acquired = acquired + 1 end
            end
        end
    end
    return acquired
end

function Adapter.OnCoreWorldEventRegistered(ev)
    if type(ev) ~= "table" then return 0 end
    local eventType = tostring(ev.eventType or "")
    local radius = LIVE_EVENT_PERCEPTION_RADII[eventType]
    local isDiscovery = false
    if not radius and string.sub(eventType, 1, 10) == "discovery_" then
        radius = 90
        isDiscovery = true
    end
    if not radius then return 0 end
    local meta = type(ev.metadata) == "table" and ev.metadata or {}
    local semType = tostring(meta.semanticType or "")
    local x, y = tonumber(meta.x), tonumber(meta.y)
    if x == nil or y == nil then return 0 end
    local factID = meta.factID
    if not factID and semType ~= "" then
        local core = Adapter.Core
        if core and core.Ledger then
            local matches = core.Ledger.Query(core.LedgerState, { kind = semType, max = 4 })
            local latestFact = matches and matches[1] or nil
            factID = latestFact and latestFact.factID or nil
        end
    end
    if not factID then return 0 end
    local acquired = Adapter.SyncLiveEventPerception(x, y, factID, radius, ev.startsAt, {
        forceWitnessed = isDiscovery,
    })
    local router = PNC.ConvoEngine and PNC.ConvoEngine.MetaEventRouter or nil
    if router and type(router.HandleCoreWorldEvent) == "function" then
        router.HandleCoreWorldEvent(ev)
    end
    return acquired
end

function Adapter.DiscoverNearbyStories(recordOrPoint, radius, nowHours, opts)
    opts = type(opts) == "table" and opts or {}
    local discovery = PsychopatzCore and PsychopatzCore.VanillaDiscoveryAdapter or nil
    if type(discovery) ~= "table" or type(discovery.DiscoverNearPoint) ~= "function" then
        return {}
    end
    local x = tonumber(type(recordOrPoint) == "table" and (recordOrPoint.x or (recordOrPoint.getX and recordOrPoint:getX())) or nil)
    local y = tonumber(type(recordOrPoint) == "table" and (recordOrPoint.y or (recordOrPoint.getY and recordOrPoint:getY())) or nil)
    if x == nil or y == nil then return {} end
    local promoted = discovery.DiscoverNearPoint(x, y, radius, {
        nowHours = nowHours,
        provenance = "witnessed",
        resolveLocation = opts.resolveLocation,
    })
    local core = Adapter.Core
    local actorID = type(recordOrPoint) == "table" and Adapter.ActorID(recordOrPoint) or nil
    if core and actorID then
        for i = 1, #promoted do
            local res = promoted[i]
            if res and res.factID then
                core.Acquire(actorID, res.factID, {
                    authorized = true,
                    provenance = "witnessed",
                    source = "world_story_discovery",
                    acquisitionPath = "direct_discovery",
                    confidence = 0.95,
                    learnedAt = tonumber(nowHours) or now(),
                })
            end
        end
    end
    return promoted
end

function Adapter.InstallCoreEventPerceptionHook()
    local _ = PsychopatzCore and PsychopatzCore.WorldEventAdapter
    local _disc = PsychopatzCore and PsychopatzCore.VanillaDiscoveryAdapter
    local scoped = PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
    if type(scoped) ~= "table" or type(scoped.OnEventRegistered) ~= "function" then
        return false
    end
    scoped.OnEventRegistered(function(ev)
        Adapter.OnCoreWorldEventRegistered(ev)
    end, { id = "hoomans_core_live_event_perception" })
    return true
end

Adapter.InstallCoreEventPerceptionHook()

return Adapter
