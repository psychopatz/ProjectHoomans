-- Public capability metadata for ProjectHoomans semantic gift route.
-- Split from Input_Gifts.lua to keep runtime slices cleanly <= 350 LOC.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local GiftCapability = {
    capabilityID = "pnc:gift.offer",
    owner = "PNC.ConvoEngine.GiftLifecycle",
    route = "existing_inventory_transfer",
    workflowKind = "multi_stage_gift",
    templateVersion = 1,
    contractVersion = 1,
    targetScope = "single_recipient",
    handlerID = "PNC.Client.SendInventoryTransfer",
    arguments = {
        npcID = "recipient_target",
        itemIDs = "resolved_inventory_selection",
        quantity = "bounded",
        inventoryRevision = "target_revision",
        conversationToken = "authority_lease",
    },
    requires = {
        "conversation_or_gift_authority",
        "resolved_inventory_selection",
        "target_inventory_revision",
    },
    result = { "requested", "pending", "rejected", "applied", "completed" },
    triggerFrames = {
        { intent = "OFFER", speechAct = "OFFER", action = "GIFT" },
        { intent = "OFFER", action = "GIFT" },
    },
    requiredSlots = {
        npcID = { type = "entity", source = "npcID", owner = "dialogue_context" },
        object = { type = "item", source = "object", owner = "semantic_ir" },
    },
    permissionGate = {
        type = "pnc:semantic_context",
        capabilityID = "pnc:gift.offer",
        requiresAuthority = true,
    },
    outcomeMapping = {
        requested = "pending",
        pending = "pending",
        gift_transfer_pending = "pending",
        gift_selector_open = "selection_required",
        gift_selector_unavailable = "selection_required",
        selection_required = "selection_required",
        gift_item_not_found = "rejected",
        gift_radio_blocked = "rejected",
        gift_rotten_backfire = "rejected",
        gift_transfer_unavailable = "failed",
        rejected = "rejected",
        applied = "completed",
        completed = "completed",
        gift_transferred = "completed",
        failed = "failed",
    },
    responsePools = {
        selection_required = { templateID = "gift.selection_required" },
        pending = { templateID = "gift.pending" },
        completed = { templateID = "gift.completed" },
        rejected = { templateID = "gift.rejected" },
        failed = { templateID = "gift.failed" },
    },
}

PNC.ConvoEngine.GiftCapability = GiftCapability
return GiftCapability
