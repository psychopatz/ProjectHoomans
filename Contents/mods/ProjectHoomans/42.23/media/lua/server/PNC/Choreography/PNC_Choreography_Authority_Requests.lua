-- Server-authoritative Puppet Opera request boundary.
--
-- This spoke owns transport-facing action routing and server-side acknowledgements.
-- It deliberately delegates admission, lifecycle, and runtime work through the
-- authority's bounded Internal handoff table.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority
local Internal = Authority.Internal or {}
Authority.Internal = Internal
local Const = Internal.Const or PNC.Const or {}

Authority.RequestActions = Authority.RequestActions or {
    START = "start",
    REPLAY = "replay",
    STOP = "stop",
    SNAPSHOT = "snapshot",
    DUMP_TRACE = "dump_trace",
    PREFLIGHT = "preflight",
    PREVIEW_START = "preview_start",
    PREVIEW_STOP = "preview_stop",
    PREVIEW_REFRESH = "preview_refresh",
    PLAYER_MOVING = "player_moving",
    PLAYER_ARRIVED = "player_arrived",
    PLAYER_FACING = "player_facing",
    PLAYER_BEAT_STARTED = "player_beat_started",
    PLAYER_BEAT_FINISHED = "player_beat_finished",
    PLAYER_CANCELLED = "player_cancelled",
}

local function ownsRequest(session, player, args)
    if not session or session.ownerPlayer ~= player then
        return false, "session_owner_mismatch"
    end
    if args.sessionId and tostring(args.sessionId) ~= session.sessionId then
        return false, "session_id_mismatch"
    end
    return true
end

Internal.ownsRequest = ownsRequest

require "PNC/Choreography/PNC_Choreography_Authority_Requests_Session"
require "PNC/Choreography/PNC_Choreography_Authority_Requests_Readonly"
require "PNC/Definitions/Social/SocialAffectionInteractions"
require "PNC/Choreography/PNC_Choreography_SocialFeedback"
require "PNC/Choreography/PNC_Choreography_SocialAutonomous"

local function blueprintHasLocalPlayerSlot(bp)
    if type(bp) ~= "table" or type(bp.actors) ~= "table" then
        return false
    end
    for _, def in pairs(bp.actors) do
        if type(def) == "table" then
            if def.kind == "local_player" then
                return true
            end
            if type(def.allowedKinds) == "table" then
                for i = 1, #def.allowedKinds do
                    if def.allowedKinds[i] == "local_player" then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function resolveRequestedTargetNPC(args, bp)
    if type(args) ~= "table" then return nil end
    if type(args.actors) == "table" then
        for _, binding in pairs(args.actors) do
            local val = tostring(binding or "")
            if val ~= "" and val ~= "__local_player__" then
                return val
            end
        end
    end
    if args.npcID ~= nil and tostring(args.npcID) ~= "" then
        return tostring(args.npcID)
    end
    if Internal.requestedBinding and type(bp) == "table"
        and type(bp.actors) == "table"
    then
        for actorID, def in pairs(bp.actors) do
            local binding = Internal.requestedBinding(args, actorID, def, bp)
            if binding and binding ~= "__local_player__" then
                return tostring(binding)
            end
        end
    end
    return nil
end

local function resolveServerPlayerKey(player)
    if PNC and PNC.PlayerCharacters
        and type(PNC.PlayerCharacters.GetEntityKey) == "function"
    then
        local key = PNC.PlayerCharacters.GetEntityKey(player)
        if type(key) == "string" and key ~= "" then
            return key
        end
    end
    local entityRef = PNC and PNC.EntityRef or nil
    if entityRef and type(entityRef.ForPlayerIdentity) == "function" and player then
        local account = (player.getUsername and player:getUsername()) or "local"
        local uuid = (player.getOnlineID and tostring(player:getOnlineID())) or "0"
        local key = entityRef.ForPlayerIdentity(account, uuid)
        if type(key) == "string" and key ~= "" then
            return key
        end
    end
    return "player"
end

local function resolveServerRelationship(npcID, player)
    if not npcID or tostring(npcID) == "" then return nil, "player" end
    local playerKey = resolveServerPlayerKey(player)
    local out = {}
    local rel = PNC and PNC.Relationships or nil
    if rel then
        if type(rel.GetRecord) == "function" then
            local recRel = rel.GetRecord(npcID, playerKey)
                or (playerKey ~= "player" and rel.GetRecord(npcID, "player") or nil)
            if type(recRel) == "table" then
                out.approval = tonumber(recRel.approval)
                out.state = recRel.state
                out.bond = recRel.bond
            end
        end
        if out.approval == nil and type(rel.GetApproval) == "function" then
            local rawApproval = rel.GetApproval(npcID, playerKey)
            if tonumber(rawApproval) == nil and playerKey ~= "player" then
                rawApproval = rel.GetApproval(npcID, "player")
            end
            out.approval = tonumber(rawApproval)
        end
        local getBondFn = (PNC.RelationshipTypes ~= nil and type(rel.GetDurableBond) == "function" and rel.GetDurableBond)
            or (type(rel.GetBond) == "function" and rel.GetBond) or nil
        if out.bond == nil and getBondFn then
            local b = getBondFn(npcID, playerKey)
            if type(b) ~= "table" and playerKey ~= "player" then
                b = getBondFn(npcID, "player")
            end
            if type(b) == "table" then out.bond = b end
        end
    end
    local reg = PNC and PNC.Registry or nil
    local rec = reg and type(reg.Get) == "function" and reg.Get(npcID) or nil
    local rels = rec and (rec.relationships or (rec.social and rec.social.relationships)) or nil
    local stored = type(rels) == "table" and (rels[playerKey] or rels.player) or nil
    if type(stored) == "table" then
        if out.approval == nil and tonumber(stored.approval) ~= nil then
            out.approval = tonumber(stored.approval)
        end
        out.state = out.state or stored.state
        out.bond = out.bond or stored.bond
    end
    return out, playerKey
end

local function isGameplaySocialStartPermitted(player, args, action)
    if action ~= "start" or args.gameplayOwned ~= true then
        return false
    end
    -- Never allow arbitrary client-supplied inline definitions outside debug mode.
    if type(args.definition) == "table" then
        return false
    end
    local bpID = tostring(args.blueprintId or "")
    if bpID == "" then return false end
    local blueprints = Opera.Blueprints
    local bp = blueprints and type(blueprints.Get) == "function" and blueprints.Get(bpID) or nil
    if type(bp) ~= "table" or type(bp.triggers) ~= "table" or #bp.triggers == 0 then
        return false
    end
    if not blueprintHasLocalPlayerSlot(bp) then
        return false
    end
    local targetNPCID = resolveRequestedTargetNPC(args, bp)
    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    local cachedRel = nil
    local relResolved = false
    local permitted = false
    for i = 1, #bp.triggers do
        local trig = bp.triggers[i]
        local filters = type(trig) == "table" and type(trig.filters) == "table"
            and trig.filters or nil
        if not filters or filters.allowPlayer ~= false then
            local evName = type(trig) == "table" and tostring(trig.event or "") or ""
            local socialDef = interactions and evName ~= ""
                and interactions.GetByChoreographyEvent(evName) or nil
            if socialDef then
                if not relResolved then
                    cachedRel = resolveServerRelationship(targetNPCID, player)
                    relResolved = true
                end
                local eval = interactions.Evaluate(socialDef, cachedRel or {}, {
                    medium = "in_person",
                })
                if eval.allowed == true then
                    permitted = true
                    break
                end
            else
                local minAffinity = filters and tonumber(filters.minAffinity) or nil
                if minAffinity == nil then
                    permitted = true
                    break
                else
                    if not relResolved then
                        cachedRel = resolveServerRelationship(targetNPCID, player)
                        relResolved = true
                    end
                    local app = cachedRel and tonumber(cachedRel.approval) or nil
                    if app ~= nil and app >= minAffinity then
                        permitted = true
                        break
                    end
                end
            end
        end
    end
    return permitted
end

local REQUEST_COOLDOWNS_MS = {
    start = 500,
    preflight = 300,
}
Authority._lastRequestAt = Authority._lastRequestAt or {}

local function isRateLimited(ownerID, action)
    local cooldown = REQUEST_COOLDOWNS_MS[action]
    if not cooldown then return false end
    local now = Internal.now and tonumber(Internal.now()) or 0
    if now <= 0 then return false end
    local key = tostring(ownerID) .. ":" .. tostring(action)
    local lastAt = tonumber(Authority._lastRequestAt[key]) or 0
    if lastAt > 0 and (now - lastAt) < cooldown then
        return true
    end
    Authority._lastRequestAt[key] = now
    return false
end

function Authority.HandleRequest(player, args)
    args = type(args) == "table" and args or {}
    local id = Internal.ownerID(player)
    local session = Authority.ByOwner[id]
    local action = tostring(args.action or "")
    local debugPermitted = Internal.debugAllowed(player)
    if not debugPermitted and isRateLimited(id, action) then
        return false, "choreography_rate_limited"
    end
    local gameplayStart = isGameplaySocialStartPermitted(player, args, action)
    local gameplayPermitted = gameplayStart
        or (session ~= nil
            and session.gameplayOwned == true
            and session.ownerPlayer == player
            and (Internal.isPlayerAcknowledgement(action) or action == "stop"))
    if not debugPermitted and not gameplayPermitted then
        Internal.sendError(player, "debug_not_authorized", session)
        return false, "debug_not_authorized"
    end
    local handled, accepted, result, reported
    handled, accepted, result, reported = Internal.handleSessionAction(
        player, session, args, action
    )
    if handled then
        if accepted and gameplayStart and type(result) == "table" then
            result.gameplayOwned = true
            if PNC.CoPresenceService and type(PNC.CoPresenceService.ClearPlayerAffectionOffer) == "function" then
                local bp = Opera.Blueprints and type(Opera.Blueprints.Get) == "function"
                    and Opera.Blueprints.Get(tostring(args.blueprintId or "")) or nil
                local targetNPC = resolveRequestedTargetNPC(args, bp) or args.npcID
                PNC.CoPresenceService.ClearPlayerAffectionOffer(targetNPC, "choreography_started")
            end
        end
        if not accepted and not reported then
            Internal.sendError(player, result, session)
        end
        return accepted, result
    end
    handled, accepted, result, reported = Internal.handleReadonlyAction(
        player, session, args, action, id
    )
    if handled then
        if not accepted and not reported then
            Internal.sendError(player, result, session)
        end
        return accepted, result
    end
    if not session then
        Internal.sendError(player, "session_missing")
        return false, "session_missing"
    end
    if Internal.isPlayerAcknowledgement(action) then
        return Internal.handlePlayerAcknowledgement(
            player,
            session,
            args,
            action
        )
    end
    accepted, result = Internal.ownsRequest(session, player, args)
    if not accepted then
        Internal.sendError(player, result)
        return false, result
    end
    return false, "choreography_action_unknown"
end

function Authority.GetSessionForOwner(player)
    return Authority.ByOwner[Internal.ownerID(player)]
end

return Authority
