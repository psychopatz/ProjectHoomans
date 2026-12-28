-- Client-side group conversation fanout coordinator.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
local Group = PNC.Conversation.Group
local Internal = Group.Internal or {}
local audit = Internal.Audit
local dispatch = Internal.FanoutMemberDispatch

if not audit or not dispatch then return Group end

function Group:Fanout(value, primaryResult)
    local input = self.dialogueInput
    local internal = input and input.Internal or nil
    local primary = self.primaryHost
    if not internal or not primary or not primaryResult
        or type(primaryResult.ir) ~= "table"
    then
        return 0, "group_fanout_unavailable"
    end

    local decision = primaryResult.decision or {}
    if decision.giftOffer then
        -- A spoken gift has one explicit recipient in the current slice. Do
        -- not duplicate the same item transfer for every nearby participant;
        -- multi-recipient gifting gets its own negotiation round later.
        audit(self, "semantic.group.gift_primary_only", {
            groupID = self.id,
            turnID = self.activeTurn and self.activeTurn.id,
            reason = "gift_recipient_selection_not_implemented",
        })
        return 0, "gift_primary_only"
    end
    if decision.giftConsent then
        audit(self, "semantic.group.gift_consent_primary_only", {
            groupID = self.id,
            turnID = self.activeTurn and self.activeTurn.id,
            recipientID = decision.giftConsent.recipientID,
            status = decision.giftConsent.status,
        })
        return 0, "gift_consent_primary_only"
    end
    if decision.route == "llm_fallback" then
        audit(self, "semantic.group.fallback", {
            groupID = self.id,
            turnID = self.activeTurn and self.activeTurn.id,
            reason = "llm_fallback",
        })
        return 1, "llm_fallback"
    end
    -- Do not fan out an unrecognized/clarification prompt to every NPC in the
    -- group (prevents 3+ overlapping "I'm not sure what you mean" bubbles).
    if decision.route == "clarification"
        or decision.branch == "CLARIFY"
        or (tonumber(primaryResult.ir.confidence) or 0) <= 0
    then
        if self.activeTurn then self.activeTurn.responseCount = 1 end
        return 1, "clarification_primary_only"
    end

    local primaryMember = self:MemberForHost(primary)
    local floor = PNC.ConvoEngine and PNC.ConvoEngine.GroupFloor
        or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConversationFloor)
    local ir = primaryResult.ir
    local ext = type(ir.extensions) == "table" and ir.extensions or {}
    local addressing = ext.audienceScope or ext.addressing or nil
    local membersByID = {}
    local floorParticipants = {}
    for index = 1, #self.members do
        local member = self.members[index]
        if member and member.id ~= nil then
            local mid = tostring(member.id)
            membersByID[mid] = member
            local host = member.host
            local ctx = host and host.spec and host.spec.context or {}
            local rec = host and (host.record or (host.spec and host.spec.record)) or nil
            local rels = (type(rec) == "table" and type(rec.social) == "table" and type(rec.social.relationships) == "table" and rec.social.relationships)
                or (type(ctx.relationships) == "table" and ctx.relationships)
                or (type(rec) == "table" and type(rec.relationships) == "table" and rec.relationships)
                or nil
            floorParticipants[#floorParticipants + 1] = {
                id = member.id,
                name = member.name,
                firstName = member.firstName,
                alive = member.alive ~= false,
                orderKind = ctx.orderKind,
                socialStyle = ctx.socialStyle,
                isInjured = ctx.isInjured == true or ctx.injured == true,
                moodPrimary = ctx.moodPrimary,
                personality = ctx.personality or (type(rec) == "table" and rec.personality) or nil,
                relationships = rels,
                npcAnnoyed = ctx.npcAnnoyed == true,
                npcFedUp = ctx.npcFedUp == true,
            }
        end
    end

    if floor and type(floor.ResolveTurn) == "function" then
        local resolved = floor.ResolveTurn(self.id, floorParticipants, {
            intent = ir.intent or ir.speechAct,
            action = decision.action or ir.action,
            subject = ir.subject,
            outcome = decision.outcome,
        }, addressing)
        local primaryID = primaryMember and tostring(primaryMember.id) or ""
        local resolvedPrimaryID = tostring(resolved and resolved.primaryID or "")
        local interjector = resolved and resolved.interjector or nil
        local interjectorID = interjector and tostring(interjector.id or "") or ""
        local cmdTargets = {}
        local rawTargets = resolved and (resolved.commandTargetIDs or resolved.executors) or {}
        for i = 1, #rawTargets do
            cmdTargets[tostring(rawTargets[i])] = true
        end

        local queued = (primaryMember and (primaryID == resolvedPrimaryID)) and 1 or 0
        for index = 1, #self.members do
            local member = self.members[index]
            local host = member and member.host or nil
            if member and member.id ~= nil and host ~= primary then
                local mid = tostring(member.id)
                local needsCommand = cmdTargets[mid] == true
                local isInterjector = (interjectorID ~= "" and mid == interjectorID)
                local isResolvedPrimary = (resolvedPrimaryID ~= "" and mid == resolvedPrimaryID)
                if needsCommand or isInterjector or isResolvedPrimary then
                    queued = queued + dispatch.Process(self, value, primaryResult, member, {
                        suppressDialogue = (not isInterjector) and (not isResolvedPrimary),
                        interjection = isInterjector and interjector or nil,
                    })
                end
            end
        end
        if primaryMember and type(floor.RecordTurn) == "function" then
            floor.RecordTurn(self.id, {
                speakerID = primaryMember.id,
                speakerName = primaryMember.name,
                intent = ir.intent or ir.speechAct,
                action = decision.action or ir.action,
                subject = ir.subject,
                outcome = decision.outcome,
            })
        end
        if self.activeTurn then self.activeTurn.responseCount = queued end
        return queued
    end

    local queued = primaryMember
        and self:ShouldRespond(primaryMember, primaryResult, value) and 1
        or 0
    for index = 1, #self.members do
        local member = self.members[index]
        local host = member.host
        if host ~= primary and self:ShouldRespond(member, primaryResult, value) then
            queued = queued + dispatch.Process(
                self, value, primaryResult, member)
        end
    end
    if self.activeTurn then self.activeTurn.responseCount = queued end
    return queued
end

return Group
