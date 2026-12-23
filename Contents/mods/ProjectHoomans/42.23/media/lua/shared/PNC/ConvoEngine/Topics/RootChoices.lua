-- Single-source-of-truth ProjectHoomans conversation root choices registered
-- into PsychopatzCore.ConvoEngine.TopicRegistry (owner = "ProjectHoomans").
-- Consumed identically by the in-game PsychopatzConversation UI and headless
-- convo_sandbox so changes propagate downstream with zero duplication.
-- Kahlua2-safe Lua 5.1.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local RootChoices = PNC.ConvoEngine.RootChoices or {}
PNC.ConvoEngine.RootChoices = RootChoices
RootChoices.OWNER = "ProjectHoomans"

local function topicRegistry()
    local eng = PsychopatzCore and PsychopatzCore.ConvoEngine
    if eng and type(eng.TopicRegistry) == "table" then return eng.TopicRegistry end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
    return (ok and type(mod) == "table") and mod or nil
end

local function isHostileContext(ctx)
    if type(ctx) ~= "table" then return false end
    if type(ctx.audiences) == "table" and ctx.audiences.hostile == true then return true end
    return ctx.hostile == true
end

local function isTraderContext(ctx)
    if type(ctx) ~= "table" then return false end
    return ctx.isTrader == true or string.lower(tostring(ctx.role or ctx.npcType or "")) == "trader"
end

local function isRecruitedContext(ctx)
    if type(ctx) ~= "table" then return false end
    local verifier = PNC.Identity and PNC.Identity.Verifier or nil
    if verifier and type(verifier.BuildOwnershipSummary) == "function" and ctx.entry then
        local own = verifier.BuildOwnershipSummary(ctx.entry)
        if type(own) == "table" and (own.recruited == true or own.colonyOwned == true) then
            return true
        end
    end
    local rec = type(ctx.npcRecord) == "table" and ctx.npcRecord or nil
    if rec and (rec.recruited == true or rec.colonist == true or rec.isCompanion == true) then
        return true
    end
    return ctx.isCompanion == true or ctx.isColonist == true or ctx.recruited == true
end

local function composerHandle()
    return PNC.Conversation and PNC.Conversation.Composer or nil
end

local function dialoguePayload(source, key, ctx, fallback)
    local comp = composerHandle()
    local internal = comp and comp.Internal or nil
    if internal and type(internal.MenuDialoguePayload) == "function" then
        return internal.MenuDialoguePayload(source, key, ctx)
    end
    return { key = key, fallback = fallback or key, text = fallback or key }
end

local function setPreviewRequirement(ctx, highlighted, requirement)
    local rel = PNC.Conversation and PNC.Conversation.Relationship or nil
    if rel and type(rel.SetPreviewRequirement) == "function" then
        local ok, reason = rel.SetPreviewRequirement(ctx.npcID, highlighted and requirement or "inspect")
        if not ok and PNC.Core and PNC.Core.LogWarn then
            PNC.Core.LogWarn(
                "Conversation relationship preview unavailable npc="
                    .. tostring(ctx.npcID or "")
                    .. " reason=" .. tostring(reason or "unknown")
            )
        end
    end
end

local function buildStoryOpener(storyID, ctx)
    return function()
        local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.DialogueStories or nil
        if not Stories or type(Stories.OpenInSession) ~= "function" then return false end
        local comp = composerHandle()
        local internal = comp and comp.Internal or nil
        local view = internal and type(internal.ActiveView) == "function"
            and internal.ActiveView(ctx.npcID) or nil
        local sess = view and view.session or nil
        if not sess then return false end
        local dCtx, tokens
        if internal and type(internal.BuildComposerDialogueContext) == "function" then
            dCtx, tokens = internal.BuildComposerDialogueContext(ctx, { channel = "in_person" })
            dCtx.tokens = tokens
        else
            dCtx = ctx
        end
        return Stories.OpenInSession(sess, storyID, dCtx, {
            actorID = ctx.npcID,
            targetKey = "player:" .. tostring(ctx.characterUUID or "local"),
            returnNode = "menu",
            allowBackout = true,
            onComplete = function(step)
                local diary = PNC.Conversation and PNC.Conversation.Diary or nil
                if diary and type(diary.Append) == "function" and type(step) == "table" then
                    diary.Append(ctx.npcID, {
                        kind = "story",
                        choiceID = step.choiceID,
                        playerText = step.playerSay,
                        npcText = step.reply,
                        delta = step.effects or {},
                    })
                end
                if PNC.Client and type(PNC.Client.RequestConversationRelationship) == "function" then
                    pcall(PNC.Client.RequestConversationRelationship, ctx.npcID)
                end
            end,
        })
    end
end

local function resolveFarewellRow(ctx)
    local okFw, fwCtrl = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
    local farewellCtrl = (okFw and type(fwCtrl) == "table" and fwCtrl)
        or (PNC.ConvoEngine and PNC.ConvoEngine.ConversationSwitchAndFarewell)
    local dynamicFw = nil
    if type(farewellCtrl) == "table" and type(farewellCtrl.ResolveFarewell) == "function" then
        local entry = ctx and ctx.entry or nil
        local actor = type(entry) == "table" and entry or {
            id = ctx and ctx.npcID,
            name = ctx and ctx.npcName,
            npcType = ctx and (ctx.role or ctx.npcType),
            isTrader = isTraderContext(ctx),
            isHostile = isHostileContext(ctx),
            isCompanion = ctx and ctx.isCompanion == true,
            colonist = ctx and ctx.isColonist == true,
        }
        local fwCtx, fwTokens = ctx, ctx and ctx.tokens or {}
        local comp = composerHandle()
        local internal = comp and comp.Internal or nil
        if internal and type(internal.BuildComposerDialogueContext) == "function" and ctx.entry then
            fwCtx, fwTokens = internal.BuildComposerDialogueContext(ctx, { channel = "in_person" })
            fwCtx.tokens = fwTokens
        end
        local partner = {
            id = ctx and ctx.characterUUID,
            name = ctx and (ctx.playerAddressName or ctx.playerFirstName or ctx.playerName),
            firstName = ctx and ctx.playerFirstName,
            isFemale = ctx and ctx.playerIsFemale,
        }
        local fwSalt = tostring(ctx and (ctx.phraseSalt or ctx.npcID) or "bye")
        local okRes, res = pcall(farewellCtrl.ResolveFarewell, actor, partner, fwCtx, fwSalt)
        if okRes and type(res) == "table" and tostring(res.playerLine or "") ~= "" then
            dynamicFw = res
        end
    end
    local playerLine = (dynamicFw and dynamicFw.playerLine) or "Stay safe."
    local npcReply = (dynamicFw and tostring(dynamicFw.npcReply or "") ~= "" and dynamicFw.npcReply) or "Stay safe."
    return {
        label = playerLine,
        utterance = playerLine,
        text = { fallback = playerLine, text = playerLine },
        response = { fallback = npcReply, text = npcReply },
    }
end

function RootChoices.Register(options)
    options = type(options) == "table" and options or {}
    local registry = topicRegistry()
    if not registry then return false, "topic_registry_unavailable" end
    if RootChoices._registered == true and options.force ~= true then
        return true, RootChoices.OWNER
    end
    if options.force == true and type(registry.UnregisterByOwner) == "function" then
        registry.UnregisterByOwner(RootChoices.OWNER)
    end

    pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")

    local specs = {
        -- 1. Hostile ceasefire & de-escalation
        {
            id = "ph.root.ceasefire",
            owner = RootChoices.OWNER,
            intent = "REQUEST",
            speechAct = "REQUEST",
            topic = "greeting",
            suggest = false,
            when = function(ctx) return isHostileContext(ctx) end,
            choice = {
                id = "ceasefire",
                kind = "ceasefire",
                variant = "warn",
                label = "Hold fire - let's talk (Ceasefire)",
                utterance = "Hold fire, let's talk.",
                order = 10,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_category",
                    categoryID = "projecthoomans:greetings",
                    topic = "greeting",
                    groupID = "topic:greeting",
                },
                resolve = function(ctx, opts)
                    local gb = type(opts) == "table" and opts.greetingBlock or nil
                    local opening = gb and gb.nodes and gb.nodes.opening or nil
                    local ch = opening and opening.choices and opening.choices[1] or nil
                    if ch then
                        local comp = composerHandle()
                        return {
                            text = dialoguePayload(gb.textSource, ch.textKey, ctx, "Hold fire - let's talk (Ceasefire)"),
                            semantic = {
                                route = "conversation_category",
                                categoryID = "projecthoomans:greetings",
                                topic = "greeting",
                                choiceID = ch.id,
                                groupID = "topic:greeting",
                            },
                            action = comp and function()
                                comp.RequestCategory(ctx.npcID, "projecthoomans:greetings", ch.id)
                            end or nil,
                        }
                    end
                    if type(opts) == "table" and opts.liveComposer == true then
                        return false
                    end
                    return {}
                end,
            },
        },
        {
            id = "ph.root.deescalate",
            owner = RootChoices.OWNER,
            intent = "APOLOGIZE",
            speechAct = "APOLOGIZE",
            topic = "deescalate",
            suggest = false,
            when = function(ctx, opts)
                if not isHostileContext(ctx) then return false end
                return not (type(opts) == "table" and opts.liveComposer == true)
            end,
            choice = {
                id = "deescalate",
                kind = "utterance",
                label = "Easy - I'm sorry, back off",
                utterance = "sorry, easy there",
                order = 15,
                noDefaultResponse = true,
            },
        },

        -- 2. Identity & Backstory root prompts (headless/sandbox or when identity unknown)
        {
            id = "ph.root.ask_name",
            owner = RootChoices.OWNER,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "identity",
            subject = "IDENTITY",
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or isTraderContext(ctx) then return false end
                if type(opts) == "table" and opts.askNameChoice ~= nil then return true end
                if type(opts) == "table" and opts.liveComposer == true then return false end
                return ctx.identityNameKnown ~= true
            end,
            choice = {
                id = "ask_name",
                kind = "utterance",
                label = "Who are you?",
                utterance = "who are you?",
                order = 5,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "ask_name",
                    groupID = "conversation_utilities",
                },
                resolve = function(_ctx, opts)
                    if type(opts) == "table" and type(opts.askNameChoice) == "table" then
                        return opts.askNameChoice
                    end
                    return {}
                end,
            },
        },
        {
            id = "ph.root.ask_backstory",
            owner = RootChoices.OWNER,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "backstory",
            suggest = false,
            when = function(ctx, opts)
                if isHostileContext(ctx) or isTraderContext(ctx) then return false end
                if type(opts) == "table" and opts.liveComposer == true then return false end
                return ctx.identityNameKnown == true
            end,
            choice = {
                id = "ask_backstory",
                kind = "utterance",
                label = "Where are you from?",
                utterance = "where are you from?",
                order = 25,
                noDefaultResponse = true,
            },
        },

        -- 2b. Dossier viewer (live Composer utility when dossierChoice is supplied)
        {
            id = "ph.root.view_dossier",
            owner = RootChoices.OWNER,
            intent = "NAVIGATE",
            speechAct = "NAVIGATE",
            topic = "dossier",
            suggest = false,
            when = function(ctx, opts)
                return not isHostileContext(ctx)
                    and type(opts) == "table"
                    and type(opts.dossierChoice) == "table"
            end,
            choice = {
                id = "view_dossier",
                kind = "action",
                label = "View Dossier",
                order = 55,
                log = false,
                next = "greeting",
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "view_dossier",
                    groupID = "conversation_utilities",
                },
                resolve = function(_ctx, opts)
                    return opts.dossierChoice
                end,
            },
        },

        -- 3. Interactive Core DialogueStories
        {
            id = "ph.root.story_bond_checkin",
            owner = RootChoices.OWNER,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "bond_checkin",
            storyID = "core.social.bond_checkin",
            suggest = false,
            when = function(ctx)
                if isHostileContext(ctx) or isTraderContext(ctx) then return false end
                local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
                    and PsychopatzCore.ConvoEngine.DialogueStories or nil
                return Stories ~= nil and type(Stories._stories) == "table"
                    and Stories._stories["core.social.bond_checkin"] ~= nil
            end,
            choice = {
                id = "story_bond_checkin",
                kind = "story_open",
                variant = "story",
                label = "How are you holding up, really?",
                utterance = "How are you holding up, really?",
                order = 60,
                log = false,
                suppressNextPrompt = true,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "story_bond_checkin",
                    groupID = "conversation_social",
                },
                resolve = function(ctx)
                    return {
                        text = { fallback = "How are you holding up, really?", text = "How are you holding up, really?" },
                        action = buildStoryOpener("core.social.bond_checkin", ctx),
                    }
                end,
            },
        },
        {
            id = "ph.root.story_road_news",
            owner = RootChoices.OWNER,
            intent = "GOSSIP",
            speechAct = "GOSSIP",
            topic = "road_news",
            storyID = "core.social.road_news_exchange",
            suggest = false,
            when = function(ctx)
                if isHostileContext(ctx) or isTraderContext(ctx) then return false end
                local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
                    and PsychopatzCore.ConvoEngine.DialogueStories or nil
                return Stories ~= nil and type(Stories._stories) == "table"
                    and Stories._stories["core.social.road_news_exchange"] ~= nil
            end,
            choice = {
                id = "story_road_news",
                kind = "story_open",
                variant = "story",
                label = "Heard any word from the roads lately?",
                utterance = "Heard any word from the roads lately?",
                order = 65,
                log = false,
                suppressNextPrompt = true,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "story_road_news",
                    groupID = "conversation_social",
                },
                resolve = function(ctx)
                    return {
                        text = { fallback = "Heard any word from the roads lately?", text = "Heard any word from the roads lately?" },
                        action = buildStoryOpener("core.social.road_news_exchange", ctx),
                    }
                end,
            },
        },

        -- 4. Recruitment, Settlement Admission, Ambient Visit & Departure (replaces Menu_Root_Choices_Companion)
        {
            id = "ph.root.settlement_admission",
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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
            owner = RootChoices.OWNER,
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

        -- 6. Universal Dynamic Farewell
        {
            id = "ph.root.goodbye",
            owner = RootChoices.OWNER,
            intent = "FAREWELL",
            speechAct = "FAREWELL",
            topic = "farewell",
            suggest = false,
            choice = {
                id = "goodbye",
                kind = "farewell",
                semanticRole = "farewell",
                isFarewell = true,
                variant = "danger",
                label = "Stay safe.",
                utterance = "Stay safe.",
                order = 999,
                close = true,
                closeReason = "goodbye",
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "goodbye",
                    groupID = "conversation_utilities",
                },
                resolve = resolveFarewellRow,
            },
        },

        -- 7. Debug inspector choice (only when conversation debug mode is enabled)
        {
            id = "ph.root.show_debug_text",
            owner = RootChoices.OWNER,
            intent = "NAVIGATE",
            speechAct = "NAVIGATE",
            topic = "debug",
            suggest = false,
            when = function(_ctx, opts)
                local comp = composerHandle()
                local fn = comp and comp.Internal and comp.Internal.MenuConversationDebugEnabled
                return type(opts) == "table" and opts.liveComposer == true
                    and type(fn) == "function" and fn() == true
            end,
            choice = {
                id = "show_debug_text",
                kind = "action",
                label = "Show Debug Text",
                order = 1000,
                log = false,
                next = "menu",
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "show_debug_text",
                    groupID = "conversation_utilities",
                },
                resolve = function(ctx)
                    return {
                        text = dialoguePayload(nil, "UI_PsychopatzConversation_Choice_ShowDebugText", ctx, "Show Debug Text"),
                        action = function()
                            local debugUI = PNC.ConversationDebugUI
                            if debugUI and type(debugUI.Open) == "function" then
                                debugUI.Open(ctx)
                            end
                        end,
                    }
                end,
            },
        },
    }

    local registered = 0
    for i = 1, #specs do
        local ok = registry.Register(specs[i])
        if ok then registered = registered + 1 end
    end
    RootChoices._registered = registered > 0
    return RootChoices._registered, registered
end

RootChoices.Register()

return RootChoices
