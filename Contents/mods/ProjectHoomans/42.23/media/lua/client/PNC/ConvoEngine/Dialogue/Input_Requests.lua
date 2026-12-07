-- Narrow semantic request contracts for client-owned dialogue integrations.
PNC = PNC or {}

local Requests = {}
local DEFERRED_FACT_SUBJECTS = {
    COMMUNITY_ROLE_WHEREABOUTS = true,
}

function Requests.IsDeferredFactSubject(subject)
    return DEFERRED_FACT_SUBJECTS[string.upper(tostring(subject or ""))]
        == true
end

function Requests.RequestCognitionForIR(view, ir)
    local subject
    local fact
    local target
    local targetID
    local lifecycle
    local context
    local request
    local accepted
    local reason
    local requestID
    local pending
    local waiting = false
    local isGossip = false
    local isDeferredFact = false
    local npcID = tostring(view and view.spec and view.spec.npcID or "")
    local session = view and view.session or nil
    if session then
        session.semanticMemoryTargetID = nil
    end
    if type(ir) ~= "table" then
        return false, "not_a_fact_question"
    end
    if ir.intent == "GOSSIP" then
        isGossip = true
        subject = "GOSSIP"
        target = ir.target
        if target ~= nil then
            if type(target) ~= "table" or target.unresolved == true then
                return false, "target_unresolved"
            end
            targetID = target.id or target.entityID or target.npcID
            if tostring(targetID or "") == "" then
                return false, "target_id_unavailable"
            end
        else
            -- The server resolves this sentinel to the authenticated speaker
            -- identity. It never trusts a client-supplied identity for a
            -- targetless gossip request.
            targetID = "self"
        end
    elseif ir.intent == "QUESTION" then
        subject = tostring(ir.subject or "")
        isDeferredFact = Requests.IsDeferredFactSubject(subject)
        if subject == ""
            or subject == "TIME"
            or subject == "DATE"
            or subject == "WEATHER"
            or subject == "IDENTITY"
            or subject == "IDENTITY_NICKNAME"
            or subject == "IDENTITY_SURNAME"
            or subject == "IDENTITY_FACTION"
            or subject == "GIFT_PREFERENCE"
            or subject == "NPC_BACKSTORY"
        then
            return false, "local_world_fact"
        end
        fact = ir.extensions and ir.extensions.facts
            and ir.extensions.facts[subject] or nil
        if not isDeferredFact
            and type(fact) == "table" and fact.status == "known"
        then
            return false, "fact_already_known"
        end
        target = ir.target
        if type(target) ~= "table" or target.unresolved == true then
            return false, "target_unresolved"
        end
        targetID = target.id or target.entityID or target.npcID
        if tostring(targetID or "") == "" then
            return false, "target_id_unavailable"
        end
    else
        return false, "not_a_fact_question"
    end
    if session then
        session.semanticMemoryTargetID = tostring(targetID)
    end
    context = view and view.spec and view.spec.context or {}
    lifecycle = context and context.conversationLifecycleState or nil
    request = PNC.Client and PNC.Client.RequestSemanticCognition
    if type(request) ~= "function" then
        if session then session.semanticMemoryTargetID = nil end
        return false, "cognition_request_unavailable"
    end
    accepted, reason, requestID = request(
        npcID,
        {
            subject = subject,
            targetID = targetID,
            conversationToken = lifecycle and lifecycle.token,
        }
    )
    if accepted ~= true then
        if session then session.semanticMemoryTargetID = nil end
        return accepted, reason, requestID, false
    end
    if isGossip or isDeferredFact then
        local clientState = PNC.Network and PNC.Network.ClientState or nil
        local pendingRequests = clientState
            and clientState.pendingSemanticCognition or nil
        pending = pendingRequests and pendingRequests[npcID] or nil
        waiting = type(pending) == "table"
            and tostring(pending.requestID or "")
                == tostring(requestID or "")
        if waiting and session and not view.groupConversation then
            clientState.semanticCognitionDialogueRequests =
                clientState.semanticCognitionDialogueRequests or {}
            clientState.semanticCognitionDialogueRequests[
                tostring(requestID)
            ] = {
                view = view,
                session = session,
                npcID = npcID,
                requestID = tostring(requestID),
                kind = isGossip and "gossip" or "fact",
                subject = subject,
            }
            if isGossip then
                session.semanticGossipRequestID = tostring(requestID)
            else
                session.semanticFactRequestID = tostring(requestID)
            end
        end
    end
    return accepted, reason, requestID, waiting
end

local function identityClaimName(ir)
    local claim = ir and ir.slots and ir.slots.identityClaim or nil
    return type(claim) == "table" and claim.name or nil
end

local function identityClaimMode(ir)
    local extensions = ir and ir.extensions or nil
    return type(extensions) == "table"
        and tostring(extensions.identityClaimMode or "") or ""
end

local function identityResponseStyle(ir)
    local extensions = ir and ir.extensions or nil
    return type(extensions) == "table"
        and tostring(extensions.identityResponseStyle or "") or ""
end

local function giftPreferenceFullType(value)
    if type(value) == "table" then
        value = value.fullType or value.itemType or value.value
    end
    value = tostring(value or "")
    if value ~= "" and #value <= 128
        and string.match(value, "^[A-Za-z0-9_.:%-]+$")
        and string.find(value, ".", 1, true)
    then
        return value
    end
    return nil
end

local function giftPreferenceText(value)
    if type(value) == "table" then
        value = value.text or value.name or value.displayName or value.value
    end
    if type(value) == "string" or type(value) == "number" then
        value = tostring(value)
        if value ~= "" and #value <= 128 then return value end
    end
    return nil
end

local function giftPreferenceItemType(ir)
    local object = ir and (ir.object
        or ir.slots and (ir.slots.object or ir.slots.gift)) or nil
    if type(object) == "string" then
        object = { value = object }
    end
    if type(object) ~= "table" then return nil end
    local reference = object.reference
    local fullType
    if type(reference) == "table" then
        fullType = giftPreferenceFullType(reference.fullType)
            or giftPreferenceFullType(reference.itemType)
            or giftPreferenceFullType(reference.value)
            or giftPreferenceFullType(reference.id)
    elseif type(reference) == "string" then
        fullType = giftPreferenceFullType(reference)
    end
    fullType = fullType or giftPreferenceFullType(object.fullType)
        or giftPreferenceFullType(object.itemType)
        or giftPreferenceFullType(object.value)
        or giftPreferenceFullType(object.id)
    if fullType then return fullType end

    local query = giftPreferenceText(object.text)
        or giftPreferenceText(object.value)
        or giftPreferenceText(object.name)
        or giftPreferenceText(object.concept)
        or giftPreferenceText(object.category)
    if not query and type(reference) == "table" then
        query = giftPreferenceText(reference.text)
            or giftPreferenceText(reference.name)
            or giftPreferenceText(reference.concept)
    elseif not query and type(reference) == "string"
    then
        local normalizedReference = string.upper(reference)
        if normalizedReference ~= "THIS" and normalizedReference ~= "IT"
            and normalizedReference ~= "THAT"
        then
            query = giftPreferenceText(reference)
        end
    end
    if not query then return nil end

    local giftSelection = PNC.ConvoEngine
        and PNC.ConvoEngine.GiftSelection or nil
    if type(giftSelection) ~= "table"
        or type(giftSelection.Find) ~= "function"
    then
        local loadedOK
        local loaded
        loadedOK, loaded = pcall(require,
            "PNC/ConvoEngine/PNC_SemanticGiftSelection")
        giftSelection = loadedOK and type(loaded) == "table"
            and loaded or nil
    end
    if not giftSelection or type(giftSelection.Find) ~= "function" then
        return nil
    end
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
    local ok, selection = pcall(giftSelection.Find, player, {
        object = { text = query },
    })
    return ok and selection
        and giftPreferenceFullType(selection.fullType) or nil
end

local function pendingIdentity(context)
    local state = context and context.semanticContextState
    return context and context.pendingIdentityExchange
        or state and state.pendingIdentityExchange
        or context and context.semanticDialogueContext
        and context.semanticDialogueContext.pendingIdentityExchange
end

local function isIdentityEvasion(ir)
    return ir and (ir.intent == "REFUSE" or ir.intent == "DISAGREE")
end

local function backstoryKind(ir)
    local slots = ir and ir.slots or nil
    local value = slots and (
        slots.backstoryKind or slots.backstory_kind or slots.kind
            or slots.topic
    ) or nil
    if value == nil and ir then
        value = ir.backstoryKind or ir.backstory_kind
    end
    if type(value) == "table" then
        value = value.kind or value.id or value.key or value.value
    end
    value = string.lower(tostring(value or ""))
    value = string.gsub(value, "[^%w]+", "_")
    value = string.gsub(value, "^_+", "")
    value = string.gsub(value, "_+$", "")
    local aliases = {
        job = "former_job", jobs = "former_job", occupation = "former_job",
        profession = "former_job", home_town = "hometown",
        hobbies = "hobby", family = "family_background",
        values = "value", fears = "fear", event = "tragedy",
        personal_event = "tragedy", survival = "survival_origin",
        birthday = "date_of_birth",
    }
    return value ~= "" and (aliases[value] or value) or nil
end

-- Identity questions are answered locally and leave a conversation-local
-- obligation for the player to state their name. Interruptions remain
-- harmless; only the server-validated claim below may disclose identity.
function Requests.PrepareIdentityRequest(view, ir, context)
    local npcID = view and view.spec and view.spec.npcID
    local lifecycle = context and context.conversationLifecycleState or nil
    if type(ir) ~= "table" or not npcID then
        return nil
    end

    if ir.intent == "QUESTION" and ir.subject == "IDENTITY_FACTION" then
        local knownFaction = type(context) == "table"
            and type(context.factionName) == "string"
            and context.factionName ~= ""
        if not knownFaction then
            return {
                kind = "faction_disclosure",
                npcID = npcID,
                topicID = "faction",
                conversationToken = lifecycle and lifecycle.token,
            }
        end
        return nil
    end

    if ir.intent == "QUESTION"
        and (ir.subject == "IDENTITY_NICKNAME" or ir.subject == "IDENTITY_SURNAME")
        and type(context) == "table"
        and context.identityState == "known"
    then
        local nk = type(context.npcKnowledge) == "table" and context.npcKnowledge or {}
        local nkId = type(nk.identity) == "table" and nk.identity or {}
        if ir.subject == "IDENTITY_NICKNAME" then
            local hasNick = nk.nicknameKnown == true
                or (type(nkId.nickname) == "string" and nkId.nickname ~= "")
            if not hasNick then
                return {
                    kind = "identity_facet_disclosure",
                    npcID = npcID,
                    topicID = "identity_nickname",
                    conversationToken = lifecycle and lifecycle.token,
                }
            end
        elseif ir.subject == "IDENTITY_SURNAME" then
            local hasSurname = nk.surnameKnown == true
                or (type(nkId.surname) == "string" and nkId.surname ~= "")
            if not hasSurname then
                return {
                    kind = "identity_facet_disclosure",
                    npcID = npcID,
                    topicID = "identity_full_name",
                    conversationToken = lifecycle and lifecycle.token,
                }
            end
        end
        return nil
    end

    if ir.intent == "QUESTION" and ir.subject == "NPC_BACKSTORY" then
        local kind = backstoryKind(ir)
        if not kind then return nil end
        local extensions = type(ir.extensions) == "table" and ir.extensions or {}
        return {
            kind = "backstory_disclosure",
            npcID = npcID,
            backstoryKind = kind,
            topicID = "backstory." .. kind,
            conversationToken = lifecycle and lifecycle.token,
            responsePoolID = type(extensions.responsePoolID) == "string"
                and extensions.responsePoolID or nil,
        }
    end

    if ir.intent == "QUESTION" and ir.subject == "GIFT_PREFERENCE" then
        local itemType = giftPreferenceItemType(ir)
        return {
            kind = "gift_preference_disclosure",
            npcID = npcID,
            preferenceItemType = itemType,
            conversationToken = lifecycle and lifecycle.token,
        }
    end

    if ir.socialContext and ir.socialContext.identityClaim == true then
        return {
            kind = "identity_claim",
            npcID = npcID,
            claimedName = identityClaimName(ir),
            claimMode = identityClaimMode(ir),
            conversationToken = lifecycle and lifecycle.token,
        }
    end

    if pendingIdentity(context) and isIdentityEvasion(ir) then
        return {
            kind = "identity_evasion",
            npcID = npcID,
            responseStyle = identityResponseStyle(ir),
            conversationToken = lifecycle and lifecycle.token,
        }
    end
    return nil
end

function Requests.DispatchIdentityRequest(request)
    request = type(request) == "table" and request or nil
    local client = PNC.Client
    if not request or not client then return false, "identity_request_unavailable" end
    if request.kind == "identity_disclosure" then
        return false, "identity_claim_required"
    end
    if request.kind == "gift_preference_disclosure" then
        if type(client.RequestNPCKnowledgeTopic) ~= "function" then
            return false, "identity_disclosure_unavailable"
        end
        local pending = PNC.Network and PNC.Network.ClientState
            and PNC.Network.ClientState.pendingDisclosure
            and PNC.Network.ClientState.pendingDisclosure[
                tostring(request.npcID)
            ]
        if pending then return false, "identity_request_pending" end
        return client.RequestNPCKnowledgeTopic(
            request.npcID, "gift_preferences", {
                conversationToken = request.conversationToken,
                origin = "semantic_dialogue",
                preferenceItemType = request.preferenceItemType,
            }
        )
    end
    if request.kind == "faction_disclosure"
        or request.kind == "identity_facet_disclosure"
    then
        if type(client.RequestNPCKnowledgeTopic) ~= "function" then
            return false, tostring(request.kind) .. "_unavailable"
        end
        local pending = PNC.Network and PNC.Network.ClientState
            and PNC.Network.ClientState.pendingDisclosure
            and PNC.Network.ClientState.pendingDisclosure[
                tostring(request.npcID)
            ]
        if pending then return false, "identity_request_pending" end
        return client.RequestNPCKnowledgeTopic(
            request.npcID, request.topicID or "faction", {
                conversationToken = request.conversationToken,
                origin = "semantic_dialogue",
            }
        )
    end
    if request.kind == "backstory_disclosure" then
        if type(client.RequestNPCKnowledgeTopic) ~= "function" then
            return false, "backstory_disclosure_unavailable"
        end
        local pending = PNC.Network and PNC.Network.ClientState
            and PNC.Network.ClientState.pendingDisclosure
            and PNC.Network.ClientState.pendingDisclosure[
                tostring(request.npcID)
            ]
        if pending then return false, "identity_request_pending" end
        return client.RequestNPCKnowledgeTopic(
            request.npcID, request.topicID, {
                conversationToken = request.conversationToken,
                origin = "semantic_dialogue",
                responsePoolID = request.responsePoolID,
            }
        )
    end
    if type(client.SubmitSemanticIdentity) ~= "function" then
        return false, "identity_claim_transport_unavailable"
    end
    return client.SubmitSemanticIdentity(request.npcID, {
        kind = request.kind,
        claimedName = request.claimedName,
        claimMode = request.claimMode,
        responseStyle = request.responseStyle,
        conversationToken = request.conversationToken,
        origin = "semantic_dialogue",
    })
end

function Requests.RequestIdentityForIR(view, ir, context, internal)
    internal = internal or Requests
    return internal.DispatchIdentityRequest(
        internal.PrepareIdentityRequest(view, ir, context)
    )
end

return Requests
