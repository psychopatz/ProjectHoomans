-- Gift-specific semantic action boundary.
-- Delegates item lookup to PNC_SemanticGiftSelection -> Core ItemMatcher and
-- handles radio deflection, rotten/tainted/poison backfire, partial stock,
-- ambiguous chips preserving requestedQty/isPeaceOffering, and authoritative transfer.
-- Kahlua2-safe Lua 5.1; <= 335 LOC.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticGiftSelection"
require "PNC/ConvoEngine/PNC_SemanticGiftLifecycle"
local GiftCapability = require "PNC/ConvoEngine/Dialogue/Input_Gifts_Capability"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local GiftOffer = require "PsychopatzCore/Actors/PsychopatzGiftOffer"

local Input = PNC.ConvoEngine.DialogueInput or {}
PNC.ConvoEngine.DialogueInput = Input
local Internal = Input.Internal or {}
Input.Internal = Internal
local GiftSelection = PNC.ConvoEngine.GiftSelection
local GiftLifecycle = PNC.ConvoEngine.GiftLifecycle
local audit = Internal.Audit or function() return false end
local actionContext = Internal.ActionContext
local giftResponse = Internal.GiftResponse
local openGiftSelector = Internal.OpenGiftSelector

local function targetInventoryRevision(npcID)
    local state = PNC.Network and PNC.Network.ClientState or nil
    local payload = state and state.characterPayloads and state.characterPayloads[tostring(npcID or "")] or nil
    local inventory = payload and payload.inventory or nil
    return tonumber(inventory and (inventory.revision or inventory.summary and inventory.summary.revision)) or 0
end

local function findGiftSelection(view, offer, context, options)
    if not GiftSelection or type(GiftSelection.Find) ~= "function" then
        return nil, {
            status = "gift_selector_unavailable", accepted = false, reason = "gift_matcher_unavailable",
            response = giftResponse("semantic.gift.not_found", "I couldn't find that in your hands."),
        }
    end
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer and getPlayer() or nil
    local selection, reason, details = GiftSelection.Find(player, offer, options)
    if selection then return selection end
    if reason == "gift_item_ambiguous" then
        local enrichedOffer = {}
        for k, v in pairs(offer) do enrichedOffer[k] = v end
        if type(details) == "table" then
            enrichedOffer.requestedQuantity = details.requestedQuantity or offer.quantity
            enrichedOffer.isPeaceOffering = details.isPeaceOffering == true or offer.isPeaceOffering == true
            enrichedOffer.apologyTopic = details.apologyTopic or offer.apologyTopic
            enrichedOffer.chips = details.chips
        end
        local selectorRes = openGiftSelector(view, enrichedOffer, context, reason)
        if type(selectorRes) == "table" and type(details) == "table" then
            selectorRes.chips = details.chips
            selectorRes.requestedQuantity = enrichedOffer.requestedQuantity
            selectorRes.isPeaceOffering = enrichedOffer.isPeaceOffering
        end
        return nil, selectorRes
    end
    audit("semantic.gift.match_failed", {
        npcID = context.npcID, conversationID = context.conversationID,
        requestID = context.requestID, query = offer.query, reason = reason, details = details,
    }, { requestID = context.requestID })
    return nil, {
        status = reason or "gift_item_not_found", accepted = false, reason = reason,
        response = giftResponse("semantic.gift.not_found", "I couldn't find that in your hands.", { query = offer.query }),
    }
end

local function beginGiftRequest(session, value, context, selection, requestID)
    if not session then return true end
    local active = GiftLifecycle and GiftLifecycle.Active and GiftLifecycle.Active(session, context.npcID) or nil
    if active then
        audit("semantic.gift.request_rejected", {
            npcID = context.npcID, conversationID = context.conversationID,
            requestID = requestID, reason = "gift_request_active", activeRequestID = active.requestID,
        }, { requestID = requestID })
        return false, {
            status = "gift_request_busy", accepted = false, reason = "gift_request_active",
            response = giftResponse("semantic.gift.busy", "I'm still processing the last gift."),
        }
    end
    local begun, beginReason = false, "gift_lifecycle_unavailable"
    if GiftLifecycle and type(GiftLifecycle.Begin) == "function" then
        begun, beginReason = GiftLifecycle.Begin(session, requestID, {
            mode = "auto", rawText = value, query = selection.query,
            itemIDs = selection.itemIDs, selection = selection,
            npcID = context.npcID, conversationID = context.conversationID,
            generatedFlow = context.generatedFlow,
        })
    end
    if not begun then
        audit("semantic.gift.request_rejected", {
            npcID = context.npcID, conversationID = context.conversationID,
            requestID = requestID, reason = beginReason,
        }, { requestID = requestID })
        return false, {
            status = "gift_request_busy", accepted = false, reason = beginReason,
            response = giftResponse("semantic.gift.busy", "I'm still processing the last gift."),
        }
    end
    return true
end

local function sendGiftTransfer(session, context, selection, requestID, medicalSupplyRequest)
    local client = PNC.Client
    local transferRequest = {
        id = context.npcID, direction = "player_to_npc",
        itemIDs = selection.itemIDs, quantity = selection.quantity,
        requestedQuantity = selection.requestedQuantity,
        stockStatus = selection.stockStatus,
        isPeaceOffering = selection.isPeaceOffering == true,
        apologyTopic = selection.apologyTopic,
        inventoryRevision = targetInventoryRevision(context.npcID),
        npcContainer = "root", gift = true,
        conversationToken = context.conversationToken, requestId = requestID,
        medicalSupplyTaskID = medicalSupplyRequest and medicalSupplyRequest.taskID or nil,
        medicalSupplyRequestID = medicalSupplyRequest and medicalSupplyRequest.requestID or nil,
    }
    local sent = client and type(client.SendInventoryTransfer) == "function"
        and client.SendInventoryTransfer(transferRequest) == true
    if not sent then
        if session and GiftLifecycle and GiftLifecycle.Clear then GiftLifecycle.Clear(session, requestID) end
        return {
            status = "gift_transfer_unavailable", accepted = false, reason = "inventory_transfer_unavailable",
            response = giftResponse("semantic.gift.not_found", "I couldn't get that gift through right now."),
        }
    end
    audit("semantic.gift.transfer_requested", {
        npcID = context.npcID, conversationID = context.conversationID, requestID = requestID,
        query = selection.query, fullType = selection.fullType, quantity = selection.quantity,
        requestedQuantity = selection.requestedQuantity, stockStatus = selection.stockStatus,
        score = selection.score,
    }, { requestID = requestID })
    return {
        status = "gift_transfer_pending", accepted = true, pending = true,
        requestID = requestID, action = "GIFT", binding = GiftCapability,
        capabilityID = GiftCapability.capabilityID, handlerID = GiftCapability.handlerID,
        request = transferRequest, selection = selection,
    }
end

function Internal.DispatchGiftOffer(view, result, value)
    local decision = result and result.decision or {}
    local offer = decision.giftOffer
    local contextualSupplyRequest
    if type(offer) ~= "table" or type(actionContext) ~= "function" then return nil end
    local context = actionContext(view, result, value)
    context.generatedFlow = result and result.flow or nil

    -- Enforce radio deflection before touching player inventory.
    local channel = Channel.Resolve(context.channel or context.channelMedium or (view and view.spec and view.spec.mode) or "in_person")
    if not Channel.HasCapability(channel, "physicalGift") then
        return {
            status = "gift_radio_blocked", accepted = false, reason = "gift_radio_blocked",
            response = giftResponse("semantic.gift.radio_blocked",
                Channel.WrapDelivery("Can't hand things through a radio - hold onto it until we meet up.", channel, tostring(context.npcID or "npc"))),
        }
    end

    if offer.marker and offer.marker.requiresActiveMedicalSupply == true then
        contextualSupplyRequest = context.activeMedicalSupplyRequest
        if not contextualSupplyRequest or not contextualSupplyRequest.taskID or not contextualSupplyRequest.requestID then
            return {
                status = "medical_supply_request_inactive", accepted = false, reason = "medical_supply_request_inactive",
                response = giftResponse("semantic.gift.not_found", "I couldn't find that in your hands."),
            }
        end
        local contextualOffer = {}
        for k, v in pairs(offer) do contextualOffer[k] = v end
        contextualOffer.query = contextualSupplyRequest.itemQuery or "bandage"
        contextualOffer.quantity = 1
        contextualOffer.object = { category = "medical_supply", concept = "BANDAGE", text = contextualOffer.query, value = contextualOffer.query, unresolved = true, quantity = 1 }
        offer = contextualOffer
    else
        local cls = GiftOffer and result and result.ir and GiftOffer.Classify(result.ir) or nil
        if cls and cls.kind == "explicit" then
            local merged = {}
            for k, v in pairs(offer) do merged[k] = v end
            if not merged.query or merged.query == "" then merged.query = cls.query end
            if merged.quantity == nil then merged.quantity = cls.quantity end
            if cls.isPeaceOffering then merged.isPeaceOffering = true end
            if cls.apologyTopic and not merged.apologyTopic then merged.apologyTopic = cls.apologyTopic end
            offer = merged
        end
    end

    if offer.mode == "selection" then
        return openGiftSelector(view, offer, context, "gift_item_selection_required")
    end
    local selection, selectionResult = findGiftSelection(view, offer, context, contextualSupplyRequest and { margin = -1 } or nil)
    if not selection then return selectionResult end

    if selection.isBackfire == true then
        local kindWord = selection.isPoison and "poisoned" or (selection.isTainted and "tainted" or "rotten")
        return {
            status = "gift_rotten_backfire", accepted = false, reason = "gift_rotten_backfire",
            feeling = "disgust", feelingFamily = "aversive", selection = selection,
            response = giftResponse("semantic.gift.backfire",
                "Ugh - that " .. tostring(selection.displayName or offer.query) .. " is " .. kindWord .. ". Keep that away from me."),
        }
    end

    if contextualSupplyRequest then
        local firstItemID = selection.itemIDs and selection.itemIDs[1] or nil
        if not firstItemID then
            return {
                status = "gift_item_not_found", accepted = false, reason = "gift_item_not_found",
                response = giftResponse("semantic.gift.not_found", "I couldn't find that in your hands."),
            }
        end
        selection.query = contextualSupplyRequest.itemQuery or "bandage"
        selection.itemIDs, selection.quantity, selection.requestedQuantity = { firstItemID }, 1, 1
    end

    local session = view and view.session
    local requestID = "semantic-gift:" .. tostring(context.npcID or "npc") .. ":" .. tostring(context.requestID or "request")
    local begun, beginResult = beginGiftRequest(session, value, context, selection, requestID)
    if not begun then return beginResult end
    return sendGiftTransfer(session, context, selection, requestID, contextualSupplyRequest)
end

function Internal.DispatchGiftConsent(view, result, value)
    local decision = result and result.decision or {}
    local consent = decision.giftConsent
    if type(consent) ~= "table" or consent.status ~= "granted" or type(consent.offer) ~= "table" then return nil end
    local group = view and view.groupConversation or nil
    if consent.groupID ~= nil and (not group or group.closed == true or tostring(group.id or "") ~= tostring(consent.groupID)) then
        return {
            status = "gift_consent_expired", accepted = false, reason = "gift_consent_group_changed",
            response = giftResponse("semantic.gift.consent.expired", "That offer has gone stale. Ask me again if you still want it."),
        }
    end
    local recipientID = tostring(consent.recipientID or "")
    if recipientID == "" then return nil end
    local targetView = view
    if group and type(group.ViewFor) == "function" then
        targetView = group:ViewFor(recipientID)
    elseif tostring(view and view.spec and view.spec.npcID or "") ~= recipientID then
        targetView = nil
    end
    if not targetView or not targetView.session or targetView.closed == true
        or tostring(targetView.spec and targetView.spec.npcID or "") ~= recipientID
    then
        return {
            status = "gift_consent_target_unavailable", accepted = false, reason = "gift_consent_recipient_unavailable",
            response = giftResponse("semantic.gift.consent.target_missing", "I can't reach the person who asked for it right now."),
        }
    end
    return Internal.DispatchGiftOffer(targetView, {
        sequence = result.sequence, ir = result.ir,
        decision = {
            route = "deterministic", branch = "GIFT_CONSENT_GRANTED",
            giftOffer = { mode = "explicit", query = consent.offer.query, quantity = consent.offer.quantity },
        },
    }, value)
end

return Input
