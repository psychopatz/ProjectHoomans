-- Build 42.20 engine-facing conversation safety checks.
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Safety = PNC.Conversation.Safety or {}
PNC.Conversation.Safety = Safety

local function settingsValue(key, fallback)
    local settings = PsychopatzCore
        and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Settings
        or nil
    return settings and settings.Get and settings.Get(key, fallback)
        or fallback
end

local function distanceSq(first, second)
    if not first or not second
        or not first.getX or not second.getX
    then
        return math.huge
    end
    if first.getZ and second.getZ
        and math.abs(first:getZ() - second:getZ()) >= 1
    then
        return math.huge
    end
    local dx = first:getX() - second:getX()
    local dy = first:getY() - second:getY()
    return dx * dx + dy * dy
end

local function alive(value)
    return value ~= nil
        and (not value.isDead or value:isDead() ~= true)
end

local function isNetworkClient()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if not role then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
        if ok and type(mod) == "table" then role = mod end
    end
    return role and type(role.IsClient) == "function"
        and role.IsClient() == true or false
end

local function isAbstractConversation(spec, record)
    local context = spec and spec.context or {}
    local entry = context.entry or {}
    record = record or entry.record
    if type(spec) == "table" and (tostring(spec.mode or "") == "radio"
        or tostring(spec.surfaceProfile or "") == "radio"
        or tostring(spec.surface or "") == "inline_radio"
        or (type(spec.channel) == "table" and spec.channel.isRemote == true))
    then
        return true
    end
    if tostring(context.channel or "") == "radio"
        or tostring(context.channelMedium or "") == "radio"
        or context.channelRemote == true
    then
        return true
    end
    return context.abstractConversation == true
        or entry.abstractOnly == true
        or type(record) == "table"
            and (record.abstractOnly == true
                or record.runtimeView == true
                    and tostring(record.presenceState or "") == "abstract")
end

local function isTravelConversation(spec)
    local context = spec and spec.context or {}
    local state = context.conversationLifecycleState
    local entry = context.entry or {}
    local record = entry.record
    local order = record and record.orderSpec or nil
    local journey = record and record.travel or nil
    local travelState = journey and tostring(journey.state or "") or ""
    local activeStates = {
        planned = true,
        en_route = true,
        waiting = true,
        paused = true,
    }
    if state and state.travelHold == true then return true end
    return tostring(order and order.kind or "")
            == tostring(PNC.Const and PNC.Const.ORDER_TRAVEL or "travel")
        and activeStates[travelState] == true
end

local function enforceConversationDistance(spec)
    local context = spec and spec.context or {}
    local state = context.conversationLifecycleState
    local entry = context.entry or {}
    local record = entry.record
    -- Compact/headless conversations already selected a target through the
    -- interaction resolver. Their active lease must not be cancelled when
    -- FollowOwner carries the NPC away from the player.
    if context.nameplateConversation == true then return false end
    if isAbstractConversation(spec, record) then return false end
    if record and record.runtime and record.runtime.conversationLease then
        return false
    end
    return not (type(state) == "table" and state.started == true)
end

-- Threat interruption belongs to the visible conversation surface.  The
-- compact V input is a headless channel attached to already-resolved NPCs;
-- nearby danger must not destroy that input while the full conversation
-- window remains guarded.
function Safety.GuardsThreats(spec)
    local context = spec and spec.context or {}
    if context.nameplateConversation == true then return false end
    if isAbstractConversation(spec) then return false end
    return context.guardThreats ~= false
end

local function snapshotFor(spec)
    local context = spec and spec.context or {}
    local entry = context.entry or {}
    local snapshots = PNC.Network
        and PNC.Network.ClientState
        and PNC.Network.ClientState.snapshots
        or nil
    local npcID = tostring(spec and spec.npcID or entry.id or "")
    local current = snapshots and snapshots[npcID] or nil
    if type(current) == "table" then return current end
    return entry.snapshot
        or entry.source and entry.source.snapshot
end

local function resolvePresenceBody(npcID, snapshot)
    local sync = PNC.ClientPresenceSync
    return sync and sync.ResolveBodyForNPC
        and sync.ResolveBodyForNPC(npcID, snapshot) or nil
end

local function snapshotHasPosition(snapshot)
    return type(snapshot) == "table"
        and snapshot.alive ~= false
        and tonumber(snapshot.x) ~= nil
        and tonumber(snapshot.y) ~= nil
        and tonumber(snapshot.z) ~= nil
end

local function allowsSnapshotConversation(spec, zombie)
    local context = spec and spec.context or {}
    return isNetworkClient()
        and context.nameplateConversation == true
        and not alive(zombie)
        and snapshotHasPosition(snapshotFor(spec))
end

local function snapshotDistanceSq(player, snapshot)
    if not player or not snapshot or not player.getX or not player.getY
        or not player.getZ
    then
        return math.huge
    end
    if math.floor(tonumber(snapshot.z) or 0)
        ~= math.floor(tonumber(player:getZ()) or 0)
    then
        return math.huge
    end
    local dx = tonumber(snapshot.x) - player:getX()
    local dy = tonumber(snapshot.y) - player:getY()
    return dx * dx + dy * dy
end

local function targetMatches(target, player, zombie, npcID)
    if not target then return false end
    if target == player or target == zombie then return true end
    if type(target) ~= "table" then return false end
    return tostring(target.id or "") == tostring(npcID or "")
        or target.player == player
        or target.worldObject == player
        or target.worldObject == zombie
end

local function targetTargetsPlayer(target, player)
    if not target or not player then return false end
    if target == player then return true end
    if type(target) ~= "table" then return false end
    return target.player == player or target.worldObject == player
end

local function engineTargetsConversation(candidate, player, zombie)
    if not candidate or not candidate.getTarget then return false end
    local target = candidate:getTarget()
    return targetMatches(target, player, zombie, nil)
end

function Safety.ResolveActors(spec)
    local context = spec and spec.context or {}
    local entry = context.entry or {}
    local npcID = tostring(spec and spec.npcID or entry.id or "")
    local registry = PNC.Registry
    local record = registry and registry.Get and registry.Get(npcID)
        or entry.record
    local snapshot = snapshotFor(spec)
    local zombie = registry and registry.GetLiveZombie
        and registry.GetLiveZombie(npcID)
        or resolvePresenceBody(npcID, snapshot)
        or entry.zombie
        or spec and spec.character
    local player = context.player
        or getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer()
    return player, zombie, record, npcID
end

-- Keep the availability decision inspectable without exposing engine objects
-- to the log.  This is intentionally presentation-oriented: a logical NPC
-- may still have a valid network snapshot while its local body is streaming
-- or being rebound.
function Safety.DescribeAvailability(spec)
    local player, zombie, record, npcID = Safety.ResolveActors(spec)
    local snapshot = snapshotFor(spec)
    local context = spec and spec.context or {}
    local entry = context.entry or {}
    local registry = PNC.Registry
    local registryBody = registry and registry.GetLiveZombie
        and registry.GetLiveZombie(npcID) or nil
    local presenceBody = resolvePresenceBody(npcID, snapshot)
    local cachedBody = entry.zombie or spec and spec.character or nil
    local snapshotPresent = type(snapshot) == "table"
    local snapshotPosition = snapshotHasPosition(snapshot)
    local liveBody = alive(zombie)
    local runtime = record and record.runtime or {}
    return {
        npcID = npcID,
        liveBodyPresent = zombie ~= nil,
        liveBodyAlive = liveBody,
        registryBodyPresent = registryBody ~= nil,
        presenceBodyPresent = presenceBody ~= nil,
        presenceBodyAlive = alive(presenceBody),
        cachedBodyPresent = cachedBody ~= nil,
        snapshotPresent = snapshotPresent,
        snapshotAlive = snapshotPresent and snapshot.alive ~= false or false,
        snapshotPosition = snapshotPosition,
        snapshotConversation = allowsSnapshotConversation(spec, zombie),
        networkClient = isNetworkClient(),
        nameplateConversation = context.nameplateConversation == true,
        presenceState = record and record.presenceState or nil,
        recordAlive = record and record.alive ~= false or false,
        bodyLease = runtime.bodyLease,
        presenceRevision = record and record.presenceRevision or nil,
        playerPresent = player ~= nil,
    }
end

function Safety.GetMaximumDistance()
    return math.max(
        1,
        tonumber(settingsValue("maximumConversationDistance", 5.5)) or 5.5
    )
end

function Safety.GetDangerRadius()
    return math.max(
        1,
        tonumber(settingsValue("conversationDangerRadius", 8.0)) or 8.0
    )
end

local function managedCandidateIsEnemy(candidate, currentRecord, npcID)
    local registry = PNC.Registry
    local candidateRecord = registry
        and registry.FindRecordByZombie
        and registry.FindRecordByZombie(candidate)
        or nil
    if candidateRecord then
        if tostring(candidateRecord.id or "") == tostring(npcID) then
            return false, candidateRecord
        end
        local relationships = PNC.Relationships
        return relationships
            and relationships.AreNPCsEnemies
            and currentRecord
            and relationships.AreNPCsEnemies(
                currentRecord,
                candidateRecord
            )
            or false,
            candidateRecord
    end
    local modData = candidate.getModData
        and candidate:getModData() or nil
    local managedID = modData and modData.PNC_UUID or nil
    if not managedID then return true, nil end
    if tostring(managedID) == tostring(npcID) then return false, nil end
    local snapshots = PNC.Network
        and PNC.Network.ClientState
        and PNC.Network.ClientState.snapshots
        or {}
    local snapshot = snapshots[tostring(managedID)]
    return snapshot and type(snapshot.hostility) == "table"
        and snapshot.hostility.attackPlayers == true or false, nil
end

local function candidateTargetsConversation(
    candidate,
    candidateRecord,
    player,
    zombie,
    npcID
)
    local runtime = candidateRecord and candidateRecord.runtime or nil
    if runtime and targetMatches(
        runtime.target,
        player,
        zombie,
        npcID
    ) then
        return true
    end
    return engineTargetsConversation(candidate, player, zombie)
end

function Safety.HasDanger(
    player,
    zombie,
    record,
    npcID,
    radius,
    allowTalkingHostile
)
    local current = PNC.Core and PNC.Core.Now and PNC.Core.Now()
        or getTimeInMillis and getTimeInMillis()
        or 0
    local runtime = record and record.runtime or {}
    local health = record and record.health or {}
    local talkingTarget = targetTargetsPlayer(runtime.target, player)
    local hostileTalkingTarget = allowTalkingHostile == true
        and talkingTarget
    local passiveTalkingTarget = talkingTarget
        and runtime.attackAction == nil
        and current >= (tonumber(runtime.inCombatUntil) or 0)
    local ignoredTalkingTarget = hostileTalkingTarget or passiveTalkingTarget
    if (runtime.target ~= nil and not ignoredTalkingTarget)
        or (runtime.attackAction ~= nil and not hostileTalkingTarget)
        -- Presentation/injury holds are not proof of a live threat.  A
        -- drawn weapon, recent wound, or bleeding state must not keep dialogue
        -- unsafe after target/attack authority has cleared.
    then
        return true
    end
    local cell = getCell and getCell() or nil
    radius = tonumber(radius) or Safety.GetDangerRadius()
    local radiusSq = radius * radius
    local spatial = PNC.SpatialIndex
    local indexed = spatial and spatial.QueryZombies
        and player and player.getX and player.getY
        and spatial.QueryZombies(player:getX(), player:getY(), radius)
        or nil
    local function candidateIsDanger(candidate)
        local hostile
        local candidateRecord
        hostile, candidateRecord = managedCandidateIsEnemy(
            candidate,
            record,
            npcID
        )
        if candidate ~= zombie
            and alive(candidate)
            and (
                distanceSq(candidate, player) <= radiusSq
                or distanceSq(candidate, zombie) <= radiusSq
            )
            and hostile == true
            and candidateTargetsConversation(
                candidate,
                candidateRecord,
                player,
                zombie,
                npcID
            )
        then
            return true
        end
        return false
    end
    if type(indexed) == "table" then
        for _, candidate in ipairs(indexed) do
            if candidateIsDanger(candidate) then return true end
        end
        return false
    end
    local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
    if envSvc and type(envSvc.GetNearbyThreat) == "function" then
        local hasThreat = envSvc.GetNearbyThreat(player, {
            radius = radius,
            maxScan = 128,
            filter = candidateIsDanger,
            stopOnFirst = true,
        })
        return hasThreat == true
    end
    local list = cell and cell.getZombieList
        and cell:getZombieList() or nil
    if not list then return false end
    local count = math.min(list:size(), 128)
    for index = 0, count - 1 do
        if candidateIsDanger(list:get(index)) then return true end
    end
    return false
end

function Safety.Check(spec)
    local player, zombie, record, npcID = Safety.ResolveActors(spec)
    local snapshot = snapshotFor(spec)
    local snapshotConversation = allowsSnapshotConversation(spec, zombie)
    local abstract = isAbstractConversation(spec, record)
    if not abstract and not alive(zombie) and not snapshotConversation then
        return "npc_unavailable"
    end
    if enforceConversationDistance(spec) then
        local maximumDistance = Safety.GetMaximumDistance()
        local targetDistance = alive(zombie)
            and distanceSq(player, zombie)
            or snapshotDistanceSq(player, snapshot)
        if targetDistance > maximumDistance * maximumDistance then
            return "distance"
        end
    end
    if Safety.GuardsThreats(spec)
        and settingsValue("closeConversationOnDanger", true) == true
        and not isTravelConversation(spec)
        and Safety.HasDanger(
            player,
            zombie,
            record,
            npcID,
            Safety.GetDangerRadius(),
            spec and spec.context
                and spec.context.allowHostileParley == true
        )
    then
        return "danger"
    end
    return nil
end

return Safety
