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
            excludeRoles = { "hostile", "trader", "colonist", "companion" },
            modes = { "in_person" },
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
                label = "You can have a place with us if you want it.",
                utterance = "You can have a place with us if you want it.",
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
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_SettlementAdmission", ctx, "You can have a place with us if you want it."),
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
            excludeRoles = { "hostile", "trader", "colonist", "companion" },
            modes = { "in_person" },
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
                label = "You can stay with us for a while if you need a safe place.",
                utterance = "You can stay with us for a while if you need a safe place.",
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
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_AmbientVisit", ctx, "You can stay with us for a while if you need a safe place."),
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
            excludeRoles = { "hostile", "trader", "colonist", "companion" },
            modes = { "in_person" },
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
                label = "Would you like to join us?",
                utterance = "Would you like to join us?",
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
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_Recruit", ctx, "Would you like to join us?"),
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
            id = "ph.root.disband",
            owner = owner,
            intent = "DISMISS",
            speechAct = "DISMISS",
            topic = "disband",
            excludeRoles = { "hostile" },
            modes = { "in_person" },
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or not isRecruitedContext(ctx) then
                    return false
                end
                return type(opts) == "table" and opts.liveComposer == true
            end,
            choice = {
                id = "disband",
                kind = "action",
                label = "I think it's time we went our separate ways.",
                utterance = "I think it's time we went our separate ways.",
                aliases = {
                    "I think it's time we went our separate ways",
                    "go our separate ways",
                    "leave the group",
                    "banish",
                },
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
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_Disband", ctx, "I think it's time we went our separate ways."),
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
            excludeRoles = { "hostile" },
            modes = { "in_person", "radio" },
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or not isRecruitedContext(ctx) then return false end
                return not (type(opts) == "table" and opts.liveComposer == true)
            end,
            choice = {
                id = "cmd_follow",
                kind = "utterance",
                label = "Follow me.",
                utterance = "Follow me.",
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
            excludeRoles = { "hostile" },
            modes = { "in_person", "radio" },
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or not isRecruitedContext(ctx) then return false end
                return not (type(opts) == "table" and opts.liveComposer == true)
            end,
            choice = {
                id = "cmd_stay",
                kind = "utterance",
                label = "Wait here.",
                utterance = "Wait here.",
                order = 79,
                noDefaultResponse = true,
            },
        },
    }
end

return CompanionSpecs
