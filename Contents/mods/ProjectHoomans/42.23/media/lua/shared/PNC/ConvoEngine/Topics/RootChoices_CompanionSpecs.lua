-- Recruitment, settlement admission, departure, and companion order root choices.
-- Kahlua2-safe Lua 5.1.

local CompanionSpecs = {}

function CompanionSpecs.Build(owner, H)
    local isHostileContext = H.isHostileContext
    local isTraderContext = H.isTraderContext
    local isRecruitedContext = H.isRecruitedContext
    local composerHandle = H.composerHandle
    local dialoguePayload = H.dialoguePayload
    local setPreviewRequirement = H.setPreviewRequirement

    return {
        -- 4. Recruitment, Settlement Admission, Ambient Visit & Departure
        {
            id = "ph.root.settlement_admission",
            owner = owner,
            intent = "REQUEST",
            speechAct = "REQUEST",
            topic = "settlement_admission",
            suggest = false,
            when = function(ctx)
                return not isHostileContext(ctx)
                    and not isRecruitedContext(ctx)
                    and type(ctx.settlementVisit) == "table"
                    and ctx.settlementVisit.active == true
            end,
            choice = {
                id = "settlement_admission",
                kind = "action",
                label = "Invite to settlement",
                order = 70,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "settlement_admission",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local comp = composerHandle()
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_SettlementAdmission", ctx, "Invite to settlement"),
                        action = comp and function() comp.RequestSettlementAdmission(ctx.npcID) end or nil,
                    }
                end,
            },
        },
        {
            id = "ph.root.ambient_visit",
            owner = owner,
            intent = "REQUEST",
            speechAct = "REQUEST",
            topic = "ambient_visit",
            suggest = false,
            when = function(ctx)
                return not isHostileContext(ctx)
                    and not isRecruitedContext(ctx)
                    and type(ctx.ambientVisitPreview) == "table"
                    and ctx.ambientVisitPreview.eligible == true
            end,
            choice = {
                id = "ambient_visit",
                kind = "action",
                label = "Invite to visit camp",
                order = 72,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "ambient_visit",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local comp = composerHandle()
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_AmbientVisit", ctx, "Invite to visit camp"),
                        action = comp and function() comp.RequestAmbientVisit(ctx.npcID) end or nil,
                    }
                end,
            },
        },
        {
            id = "ph.root.recruit",
            owner = owner,
            intent = "RECRUIT",
            speechAct = "RECRUIT",
            topic = "recruit",
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or isRecruitedContext(ctx) or isTraderContext(ctx) then
                    return false
                end
                return type(opts) == "table" and opts.liveComposer == true
            end,
            choice = {
                id = "recruit",
                kind = "action",
                label = "Ask to join you",
                utterance = "join me",
                order = 75,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "recruit",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local comp = composerHandle()
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_Recruit", ctx, "Ask to join you"),
                        onHighlightChanged = function(_, highlighted)
                            setPreviewRequirement(ctx, highlighted, "recruit")
                        end,
                        action = comp and function()
                            setPreviewRequirement(ctx, true, "recruit")
                            comp.RequestRecruit(ctx.npcID)
                        end or nil,
                    }
                end,
            },
        },
        {
            id = "ph.root.disband_confirm",
            owner = owner,
            intent = "DISMISS",
            speechAct = "DISMISS",
            topic = "disband_confirm",
            suggest = false,
            when = function(ctx)
                return not isHostileContext(ctx)
                    and isRecruitedContext(ctx)
                    and ctx.pendingDepartureWarning == true
            end,
            choice = {
                id = "disband_confirm",
                kind = "action",
                variant = "danger",
                label = "Confirm disband",
                order = 75,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "disband_confirm",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local comp = composerHandle()
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_DisbandConfirm", ctx, "Confirm disband"),
                        onHighlightChanged = function(_, highlighted)
                            setPreviewRequirement(ctx, highlighted, "departure")
                        end,
                        action = comp and function()
                            setPreviewRequirement(ctx, true, "departure")
                            comp.RequestDeparture(ctx.npcID, true)
                        end or nil,
                    }
                end,
            },
        },
        {
            id = "ph.root.disband_cancel",
            owner = owner,
            intent = "REFUSE",
            speechAct = "REFUSE",
            topic = "disband_cancel",
            suggest = false,
            when = function(ctx)
                return not isHostileContext(ctx)
                    and isRecruitedContext(ctx)
                    and ctx.pendingDepartureWarning == true
            end,
            choice = {
                id = "disband_cancel",
                kind = "action",
                label = "Cancel",
                order = 76,
                next = "menu",
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "disband_cancel",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local comp = composerHandle()
                    local internal = comp and comp.Internal or nil
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_DisbandCancel", ctx, "Cancel"),
                        action = function()
                            ctx.pendingDepartureWarning = nil
                            local view = internal and type(internal.ActiveView) == "function"
                                and internal.ActiveView(ctx.npcID) or nil
                            if view and view.spec and view.spec.context then
                                view.spec.context.pendingDepartureWarning = nil
                            end
                        end,
                    }
                end,
            },
        },
        {
            id = "ph.root.disband",
            owner = owner,
            intent = "DISMISS",
            speechAct = "DISMISS",
            topic = "disband",
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or not isRecruitedContext(ctx) or ctx.pendingDepartureWarning == true then
                    return false
                end
                return type(opts) == "table" and opts.liveComposer == true
            end,
            choice = {
                id = "disband",
                kind = "action",
                label = "Part ways",
                order = 75,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "disband",
                    groupID = "conversation_actions",
                },
                resolve = function(ctx)
                    local comp = composerHandle()
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_Disband", ctx, "Part ways"),
                        onHighlightChanged = function(_, highlighted)
                            setPreviewRequirement(ctx, highlighted, "departure")
                        end,
                        action = comp and function()
                            setPreviewRequirement(ctx, true, "departure")
                            comp.RequestDeparture(ctx.npcID, false)
                        end or nil,
                    }
                end,
            },
        },

        -- 5. Companion quick orders (for sandbox / non-block surfaces)
        {
            id = "ph.root.companion_follow",
            owner = owner,
            intent = "COMMAND",
            speechAct = "COMMAND",
            topic = "follow",
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or not isRecruitedContext(ctx) then return false end
                return not (type(opts) == "table" and opts.liveComposer == true)
            end,
            choice = {
                id = "cmd_follow",
                kind = "utterance",
                label = "Follow me",
                utterance = "follow me",
                order = 78,
                noDefaultResponse = true,
            },
        },
        {
            id = "ph.root.companion_stay",
            owner = owner,
            intent = "COMMAND",
            speechAct = "COMMAND",
            topic = "stay",
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or not isRecruitedContext(ctx) then return false end
                return not (type(opts) == "table" and opts.liveComposer == true)
            end,
            choice = {
                id = "cmd_stay",
                kind = "utterance",
                label = "Wait here",
                utterance = "stay here",
                order = 79,
                noDefaultResponse = true,
            },
        },
    }
end

return CompanionSpecs
