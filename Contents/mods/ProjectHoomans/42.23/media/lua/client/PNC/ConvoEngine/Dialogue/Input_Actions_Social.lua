-- Directed social, recruitment, and relationship-proposal dispatchers.

return function(Input, Internal, Support)
    local ActionContext = Support.actionContext
    local function dispatchSocialIntent(view, result, value)
        local decision = result and result.decision or {}
        local ir = result and result.ir or nil
        local socialContext = ir and ir.socialContext or nil
        local speechAct = string.upper(tostring(
            ir and (ir.speechAct or ir.intent) or ""
        ))
        local context
        local submit
        local accepted
        local reason
        local details
        if not result or result.accepted ~= true then
            return nil
        end
        if decision.route == "llm_fallback"
            or not Support.DIRECTED_HOSTILITY_BRANCHES[decision.branch]
            or type(socialContext) ~= "table"
            or socialContext.directed ~= true
            or socialContext.selfDirected == true
            or not Support.DIRECTED_HOSTILITY_ACTS[speechAct]
        then
            return nil
        end
        context = ActionContext(view, result, value)
        context.speechAct = speechAct
        submit = PNC.Client
            and PNC.Client.RequestSemanticSocialInteraction or nil
        if type(submit) ~= "function" then
            return {
                status = "semantic_social_dispatch_unavailable",
                accepted = false,
                reason = "semantic_social_transport_unavailable",
            }
        end
        local viewCtx = view and view.spec and view.spec.context or nil
        local offerEventRef = context.offerEventRef
            or (type(viewCtx) == "table" and viewCtx.offerEventRef or nil)
        local rawSev = ir and ir.slots and ir.slots.insultSeverity or nil
        local insultSeverity = type(rawSev) == "table" and rawSev.value or rawSev
        accepted, reason, details = submit({
            npcID = context.npcID,
            requestID = context.requestID,
            conversationID = context.conversationID,
            conversationToken = context.conversationToken,
            speechAct = speechAct,
            offerEventRef = offerEventRef,
            insultSeverity = (type(insultSeverity) == "string" and insultSeverity ~= "") and insultSeverity or nil,
        }, context)
        -- Mirror cadence locally ONLY on pure remote MP clients; in SP the server
        -- shares SocialCadence._buckets and already records once in ApplyAffectionSocialEvent.
        if accepted == true
            and (speechAct == "EXPRESS_LOVE" or speechAct == "MISS_YOU")
            and PNC.Core and type(PNC.Core.IsClientOnly) == "function"
            and PNC.Core.IsClientOnly() == true
        then
            local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
                and PsychopatzCore.ConvoEngine.SocialCadence or nil
            if cadence and type(cadence.Record) == "function" then
                local defs = PNC and PNC.Definitions and PNC.Definitions.SocialAffection or nil
                local pKey = (defs and type(defs.ResolveCanonicalPlayerKey) == "function")
                    and defs.ResolveCanonicalPlayerKey(viewCtx)
                    or tostring(
                        (type(viewCtx) == "table" and (viewCtx.playerKey or viewCtx.characterUUID))
                        or "player:local"
                    )
                local wh = (type(viewCtx) == "table" and tonumber(viewCtx.worldAgeHours))
                    or (PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
                        and tonumber(PNC.Core.NowWorldAgeHours()))
                    or 0
                local cat = speechAct == "EXPRESS_LOVE" and "love" or "reunion"
                cadence.Record(pKey, tostring(context.npcID or ""), cat, wh, 2.0)
            end
        end
        details = type(details) == "table" and details or {
            accepted = accepted == true,
            status = accepted == true and "dispatched" or "rejected",
            reason = accepted == true and nil or reason,
            requestID = context.requestID,
            npcID = context.npcID,
            speechAct = speechAct,
        }
        Support.audit("semantic.social.dispatch", {
            npcID = context.npcID,
            conversationID = context.conversationID,
            requestID = details.requestID or context.requestID,
            speechAct = speechAct,
            status = details.status,
            accepted = accepted == true,
            reason = details.reason or reason,
        }, { requestID = context.requestID })
        return details
    end

    local function dispatchRecruitment(view, result, value)
        local context = ActionContext(view, result, value)
        -- Resolve these at dispatch time. Native load order can assemble the
        -- conversation composer after the semantic input module has been
        -- loaded; the harness and the game must therefore observe the same
        -- live seam.
        local conversation = PNC.Conversation or {}
        local composer = conversation.Composer
        local relationship = conversation.Relationship
        local setPreviewRequirement = relationship
            and relationship.SetPreviewRequirement
        if type(setPreviewRequirement) == "function" then
            -- Match the native recruit-row hover/preflight state. The server
            -- still rechecks the target, audience, lease, relationship, and
            -- ownership.
            setPreviewRequirement(context.npcID, "recruit")
        end
        if not composer
            or type(composer.RequestRecruit) ~= "function"
        then
            return {
                status = "conversation_recruitment_unavailable",
                accepted = false,
                reason = "conversation_recruitment_unavailable",
            }
        end
        local sent, reason = composer.RequestRecruit(context.npcID)
        local requestID = view and view.spec and view.spec.context
            and view.spec.context.pendingConversationRequest or nil
        local output = {
            status = sent == true
                and "conversation_recruitment_pending"
                or "conversation_recruitment_rejected",
            accepted = sent == true,
            pending = sent == true,
            reason = sent == true and nil or reason,
            action = "RECRUIT",
            requestID = requestID,
            npcID = context.npcID,
        }
        Support.audit("semantic.conversation.recruitment.dispatch", {
            npcID = context.npcID,
            conversationID = context.conversationID,
            requestID = requestID,
            action = "RECRUIT",
            status = output.status,
            accepted = output.accepted,
            reason = output.reason,
        }, { requestID = requestID or context.requestID })
        return output
    end

    local function dispatchRelationshipProposal(view, result, value)
        local context = ActionContext(view, result, value)
        local relationships = PNC.Relationships or {}
        if type(relationships.Propose) ~= "function" then
            return {
                status = "relationship_proposal_unavailable",
                accepted = false,
                reason = "relationship_proposal_unavailable",
                action = "RELATIONSHIP_PROPOSAL",
                npcID = context.npcID,
            }
        end
        local applied, reason, details = relationships.Propose(context.npcID)
        details = type(details) == "table" and details or {}
        local output = {
            status = applied == true
                and "relationship_proposal_applied"
                or "relationship_proposal_rejected",
            accepted = applied == true,
            pending = false,
            reason = reason,
            action = "RELATIONSHIP_PROPOSAL",
            npcID = context.npcID,
            serverAuthoritative = true,
            proposal = details,
        }
        Support.audit("semantic.relationship.proposal.dispatch", {
            npcID = context.npcID,
            conversationID = context.conversationID,
            requestID = context.requestID,
            action = output.action,
            status = output.status,
            accepted = output.accepted,
            reason = output.reason,
            route = "production_relationship_service",
        }, { requestID = context.requestID })
        return output
    end

    local function dispatchSocialChoreography(view, result, value, eventName)
        local context = ActionContext(view, result, value)
        local bridge = PNC and PNC.Choreography
            and PNC.Choreography.ConversationBridge or nil
        if not bridge then
            local okReq, loaded = pcall(
                require,
                "PNC/Choreography/PNC_Choreography_ConversationBridge"
            )
            if okReq and type(loaded) == "table" then bridge = loaded end
        end
        local actionName = eventName == "social_kiss" and "SOCIAL_KISS"
            or (eventName == "social_kiss_forehead" and "SOCIAL_KISS_FOREHEAD" or "SOCIAL_HUG")
        if not bridge or type(bridge.Perform) ~= "function" then
            return {
                status = "social_choreography_unavailable",
                accepted = false,
                reason = "conversation_bridge_unavailable",
                action = actionName,
                npcID = context.npcID,
            }
        end
        local reg = PNC and PNC.Registry or nil
        local body = reg and type(reg.GetLiveZombie) == "function"
            and reg.GetLiveZombie(context.npcID) or nil
        if not body and PNC and PNC.ClientPresenceSync then
            local sync = PNC.ClientPresenceSync
            local cached = sync.BodyByID and sync.BodyByID[tostring(context.npcID)] or nil
            if cached and cached ~= false then
                body = cached
            elseif type(sync.ResolveBodyForNPC) == "function" then
                local snaps = PNC.Network and PNC.Network.ClientState
                    and PNC.Network.ClientState.snapshots or nil
                body = sync.ResolveBodyForNPC(context.npcID, snaps and snaps[tostring(context.npcID)] or nil)
            end
        end
        local viewCtx = view and view.spec and view.spec.context or nil
        local actorCtx = viewCtx and viewCtx.actorConversationContext or nil
        local rel = (actorCtx and actorCtx.relationship)
            or (viewCtx and viewCtx.relationship) or nil
        local bond = (actorCtx and actorCtx.bond)
            or (type(rel) == "table" and rel.bond) or nil
        local affinity = type(rel) == "table"
            and (tonumber(rel.approval) or tonumber(rel.affinity))
            or nil
        local accepted, detail = bridge.Perform(
            context.npcID,
            body,
            {
                choreographyEvent = eventName,
                choreographyContext = {
                    hasPlayer = true,
                    affinity = affinity,
                    relationship = rel,
                    bond = bond,
                    bondClass = bond and bond.class or nil,
                    bondKind = bond and bond.kind or nil,
                    isEstranged = bond and bond.estranged == true or false,
                },
            },
            {
                view = view,
                affinity = affinity,
                relationship = rel,
                bond = bond,
                channel = view and view.spec and view.spec.channel or nil,
                channelMedium = viewCtx and viewCtx.conversationMode or "in_person",
            }
        )
        local output = {
            status = accepted == true
                and "social_choreography_started"
                or "social_choreography_rejected",
            accepted = accepted == true,
            pending = accepted == true,
            reason = accepted == true and nil or detail,
            blueprintId = accepted == true and detail or nil,
            action = actionName,
            eventName = eventName,
            npcID = context.npcID,
        }
        Support.audit("semantic.social.choreography.dispatch", {
            npcID = context.npcID,
            conversationID = context.conversationID,
            requestID = context.requestID,
            action = actionName,
            eventName = eventName,
            status = output.status,
            accepted = output.accepted,
            reason = output.reason,
            blueprintId = output.blueprintId,
        }, { requestID = context.requestID })
        return output
    end

    Internal.DispatchSocialIntent = dispatchSocialIntent
    Internal.DispatchRecruitment = dispatchRecruitment
    Internal.DispatchRelationshipProposal = dispatchRelationshipProposal
    Internal.DispatchSocialChoreography = dispatchSocialChoreography
end
