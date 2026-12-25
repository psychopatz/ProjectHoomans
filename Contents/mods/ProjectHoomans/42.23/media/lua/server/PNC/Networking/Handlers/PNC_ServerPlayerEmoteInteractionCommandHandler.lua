-- Authority adapter for vanilla player emotes that address nearby managed NPCs.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
pcall(require, "PNC/ConvoEngine/Interaction/Lifecycle")
PNC.PlayerEmoteInteractionAuthority =
    PNC.PlayerEmoteInteractionAuthority or {}

local Router = PNC.ServerCommandRouter
local Const = PNC.Const
local Core = PNC.Core
local Registry = PNC.Registry
local PlayerCharacters = PNC.PlayerCharacters
local Interactions = PNC.VanillaEmoteInteractions
local Relationships = PNC.Relationships
local RelationshipPresentation = PNC.RelationshipPresentation
local Network = PNC.Network
local Authority = PNC.PlayerEmoteInteractionAuthority
local InteractionLifecycle = PNC.ConvoEngine and PNC.ConvoEngine.InteractionLifecycle or nil
local InteractionPersistence = PNC.Conversation
    and PNC.Conversation.InteractionLifecyclePersistence or nil
local RealizationAuthority = PNC.ConvoEngine and PNC.ConvoEngine.RealizationAuthority or nil
if not RealizationAuthority then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/Dialogue/RealizationAuthority"
    )
    RealizationAuthority = ok and loaded or nil
end
local CompanionSpeech = PNC.ConvoEngine and PNC.ConvoEngine.CompanionSpeech or nil
if type(CompanionSpeech) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/ConvoEngine/CompanionSpeech"
    )
    CompanionSpeech = ok and loaded or nil
end
local ContextProviders = PNC.ConvoEngine
    and PNC.ConvoEngine.SocialContext or nil
if type(ContextProviders) ~= "table" then
    local ok, loaded = pcall(
        require,
        "PNC/Core/Social/PNC_SemanticSocialContext"
    )
    ContextProviders = ok and loaded or nil
end

local MAX_REQUEST_ID = 64
local MAX_TARGETS = 8

local function text(value, maximum)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    if string.find(value, "%c") then return "" end
    return string.sub(value, 1, maximum or MAX_REQUEST_ID)
end

local function worldAgeHours()
    local time = getGameTime and getGameTime() or nil
    return time and time.getWorldAgeHours
        and math.max(0, tonumber(time:getWorldAgeHours()) or 0) or 0
end

local function sendResult(player, result)
    if Network and Network.SendPlayerEmoteInteractionResult then
        return Network.SendPlayerEmoteInteractionResult(player, result)
    end
    return false
end

local function rejected(player, requestID, emote, reason)
    local result = {
        requestID = requestID,
        emote = emote,
        accepted = false,
        reason = tostring(reason or "rejected"),
        targets = {},
    }
    sendResult(player, result)
    return result
end

local function compareSortEntry1(left, right)
    if left.distSq ~= right.distSq then
        return left.distSq < right.distSq
    end
    return left.id < right.id
end

local function liveTargets(player, definition)
    local output = {}
    local px = player:getX()
    local py = player:getY()
    local pz = player:getZ()
    local radius = tonumber(definition.radius) or 12
    local radiusSq = radius * radius
    local maxTargets = math.min(
        MAX_TARGETS,
        math.max(1, tonumber(definition.maxTargets) or MAX_TARGETS)
    )
    if not Registry or not Registry.ForEachLive then return output end
    Registry.ForEachLive(function(record, body, id)
        local x
        local y
        local z
        local dx
        local dy
        if not record or not body
            or record.alive == false
            or body.isDead and body:isDead()
        then
            return
        end
        x = body.getX and tonumber(body:getX()) or nil
        y = body.getY and tonumber(body:getY()) or nil
        z = body.getZ and tonumber(body:getZ()) or nil
        if x == nil or y == nil or z == nil then return end
        if math.floor(z) ~= math.floor(tonumber(pz) or 0) then return end
        dx = x - px
        dy = y - py
        if (dx * dx) + (dy * dy) <= radiusSq then
            output[#output + 1] = {
                id = tostring(id or record.id),
                record = record,
                body = body,
                distSq = (dx * dx) + (dy * dy),
            }
        end
    end)
    PC_Util.sort(output, compareSortEntry1)
    while #output > maxTargets do
        table.remove(output)
    end
    return output
end

local function relationshipSummary(value, exists, npcID)
    local summary
    if RelationshipPresentation
        and RelationshipPresentation.Summarize
    then
        summary = RelationshipPresentation.Summarize(value, exists == true)
    else
        value = type(value) == "table" and value or {}
        summary = {
            exists = exists == true,
            approval = tonumber(value.approval) or 0,
            respect = tonumber(value.respect) or 0,
            familiarity = tonumber(value.familiarity) or 0,
            state = value.state,
            previousState = value.previousState,
            revision = tonumber(value.revision) or 0,
        }
    end
    summary.npcID = tostring(npcID or "")
    return summary
end

local function relationshipDelta(before, after)
    return {
        approval = (tonumber(after and after.approval) or 0)
            - (tonumber(before and before.approval) or 0),
        respect = (tonumber(after and after.respect) or 0)
            - (tonumber(before and before.respect) or 0),
        familiarity = (tonumber(after and after.familiarity) or 0)
            - (tonumber(before and before.familiarity) or 0),
    }
end

local function effectFor(socialDefinition)
    local memory = socialDefinition and socialDefinition.targetMemory or {}
    local tags = {}
    for key, value in pairs(memory.tags or {}) do
        tags[key] = value
    end
    return {
        memoryType = memory.type,
        interactionType = socialDefinition.id,
        approval = memory.approvalEffect,
        respect = memory.respectEffect,
        familiarity = memory.familiarityGain,
        morale = memory.moraleEffect,
        decayPerDay = memory.decayPerDay,
        permanent = memory.permanent == true,
        shareable = memory.shareable == true,
        tags = tags,
    }
end

local function cooldownFor(relationship, definition, at)
    local hours = tonumber(definition and definition.cooldownHours)
    local untilAt = relationship and relationship.cooldowns
        and tonumber(relationship.cooldowns[definition.id]) or nil
    if not hours or hours <= 0 or not untilAt or at >= untilAt then
        return false, nil
    end
    return true, untilAt
end

local function summaryFor(player, npcID, relationship, exists)
    local summary
    if RelationshipPresentation
        and RelationshipPresentation.BuildForConversation
    then
        summary = RelationshipPresentation.BuildForConversation(player, npcID)
    end
    return summary or relationshipSummary(relationship, exists, npcID)
end


local I = Authority.Internal or {}
Authority.Internal = I
I.Core = Core
I.Registry = Registry
I.Interactions = Interactions
I.Relationships = Relationships
I.RelationshipPresentation = RelationshipPresentation
I.InteractionLifecycle = InteractionLifecycle
I.InteractionPersistence = InteractionPersistence
I.RealizationAuthority = RealizationAuthority
I.CompanionSpeech = CompanionSpeech
I.ContextProviders = ContextProviders
I.text = text
I.worldAgeHours = worldAgeHours
I.relationshipSummary = relationshipSummary
I.relationshipDelta = relationshipDelta
I.effectFor = effectFor
I.cooldownFor = cooldownFor
I.summaryFor = summaryFor

require "PNC/Networking/Handlers/PNC_ServerPlayerEmoteInteraction_Process"

local buildReplyInteraction, persistInteraction = I.buildReplyInteraction, I.persistInteraction

function Authority.Handle(player, args)
    args = type(args) == "table" and args or {}
    local requestID = text(args and (args.requestID or args.requestId))
    local emote = text(args and (args.emote or args.emoteName), 64)
    local definition = Interactions and Interactions.Get(emote) or nil
    local at
    local actorKey
    local targets
    local result
    local entry
    local socialDefinition
    local after
    local effect
    local acceptedCount = 0
    if not Core or not Core.IsAuthority or not Core.IsAuthority() then
        return rejected(player, requestID, emote, "not_authority")
    end
    if requestID == "" then
        return rejected(player, requestID, emote, "request_id_required")
    end
    if emote == "" or not definition then
        return rejected(player, requestID, emote, "unsupported_emote")
    end
    if not player or player.isDead and player:isDead() then
        return rejected(player, requestID, emote, "player_unavailable")
    end
    if not PlayerCharacters or not PlayerCharacters.GetEntityKey then
        return rejected(player, requestID, emote, "player_identity_unavailable")
    end
    at = worldAgeHours()
    actorKey = PlayerCharacters.GetEntityKey(player, {
        callback = "player_emote_interaction",
        worldAgeHours = at,
    })
    if not actorKey then
        return rejected(player, requestID, emote, "player_identity_unavailable")
    end
    targets = liveTargets(player, definition)
    result = {
        requestID = requestID,
        emote = definition.id,
        accepted = false,
        reason = "no_npc_target",
        targets = {},
        at = at,
    }
    socialDefinition = PNC.SocialEventDefinitions
        and PNC.SocialEventDefinitions[definition.eventType] or nil
    if not socialDefinition or not Relationships
        or not Relationships.ApplyConversationEffect
    then
        result.reason = "relationship_service_unavailable"
        sendResult(player, result)
        return result
    end
    effect = effectFor(socialDefinition)
    for _, targetValue in ipairs(targets) do
        entry, after = I.processTarget(
            player,
            actorKey,
            at,
            targetValue,
            definition,
            socialDefinition,
            effect,
            requestID
        )
        result.targets[#result.targets + 1] = entry
        if entry.accepted == true then
            acceptedCount = acceptedCount + 1
            result.eventID = result.eventID or entry.eventID
            if entry.applied == true then
                persistInteraction(entry, at)
            elseif entry.interaction then
                -- A cooldown/no-op emote still receives the authored reply,
                -- but must not materialize a durable pair capsule. Carry the
                -- semantic reply beat only through the private result.
                entry.replyInteraction = buildReplyInteraction(entry, at)
            end
            if Network and Network.SendConversationRelationship then
                Network.SendConversationRelationship(
                    player,
                    after,
                    "player_emote",
                    {
                        source = "player_emote",
                        npcID = entry.npcID,
                        eventID = entry.eventID,
                        relationshipBefore = entry.relationshipBefore,
                        relationshipAfter = entry.relationshipAfter,
                        relationshipDelta = entry.relationshipDelta,
                    }
                )
            end
        end
    end
    result.accepted = acceptedCount > 0
    if definition.id == "surrender"
        and #targets > 0
        and PNC.CeasefireService
        and type(PNC.CeasefireService.AttemptSurrender) == "function"
    then
        local hostileOpponents = {}
        local hostileClass = Const and Const.TACTICAL_CLASS_HOSTILE or "hostile"
        for i = 1, #targets do
            local rec = targets[i] and targets[i].record or nil
            if type(rec) == "table" and rec.alive ~= false then
                local isHostileToPlayer = false
                if PNC.ConflictPolicy and type(PNC.ConflictPolicy.CanAttack) == "function" then
                    isHostileToPlayer = PNC.ConflictPolicy.CanAttack(rec, player) == true
                else
                    isHostileToPlayer = rec.isHostile == true or rec.tacticalClass == hostileClass
                end
                if isHostileToPlayer then
                    hostileOpponents[#hostileOpponents + 1] = rec
                end
            end
        end
        if #hostileOpponents > 0 then
            local uname = player and player.getUsername and tostring(player:getUsername() or "") or actorKey
            local playerRef = {
                isPlayer = true,
                key = actorKey,
                id = uname,
                x = player and player.getX and tonumber(player:getX()) or 0,
                y = player and player.getY and tonumber(player:getY()) or 0,
                actor = player,
            }
            local okSurr, surrReason = PNC.CeasefireService.AttemptSurrender(
                playerRef,
                hostileOpponents,
                { worldAgeHours = at }
            )
            result.surrenderOutcome = surrReason
            if okSurr == true then
                for i = 1, #hostileOpponents do
                    local opp = hostileOpponents[i]
                    if type(opp.runtime) == "table" then
                        opp.runtime.factionSelfDefenseUntil = 0
                        opp.runtime.target = nil
                        opp.runtime.combatTarget = nil
                        opp.runtime.attackAction = nil
                    end
                    if type(opp.hostility) == "table" then
                        opp.hostility.provokedByPlayer = false
                    end
                end
                result.accepted = true
                result.reason = nil
            end
        end
    end
    if result.accepted then
        result.reason = nil
    elseif #result.targets > 0 then
        result.reason = result.targets[1].reason
    end
    sendResult(player, result)
    return result
end

Router.Register(Const.CMD_PLAYER_EMOTE_INTERACTION, function(player, args)
    Authority.Handle(player, args)
end)

return Authority
