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

local Helpers = require "PNC/ConvoEngine/Topics/RootChoices_Helpers"
local CompanionSpecs = require "PNC/ConvoEngine/Topics/RootChoices_CompanionSpecs"
local RadioSpecs = require "PNC/ConvoEngine/Topics/RootChoices_RadioSpecs"

local isHostileContext = Helpers.isHostileContext
local isTraderContext = Helpers.isTraderContext
local isRecruitedContext = Helpers.isRecruitedContext
local composerHandle = Helpers.composerHandle
local dialoguePayload = Helpers.dialoguePayload
local buildStoryOpener = Helpers.buildStoryOpener
local resolveFarewellRow = Helpers.resolveFarewellRow

local function topicRegistry()
    local eng = PsychopatzCore and PsychopatzCore.ConvoEngine
    if eng and type(eng.TopicRegistry) == "table" then return eng.TopicRegistry end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
    return (ok and type(mod) == "table") and mod or nil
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
    pcall(require, "PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
    pcall(require, "PNC/ConvoEngine/Topics/PH_ShortcutProviders")

    local specs = {
        -- 1. Hostile ceasefire & de-escalation
        {
            id = "ph.root.ceasefire",
            owner = RootChoices.OWNER,
            intent = "REQUEST",
            speechAct = "REQUEST",
            topic = "greeting",
            roles = { "hostile" },
            modes = { "in_person", "radio" },
            suggest = false,
            when = function(ctx) return isHostileContext(ctx) end,
            choice = {
                id = "ceasefire",
                kind = "ceasefire",
                variant = "warning",
                label = "[Calm] Hold fire, let's talk.",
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
                            text = dialoguePayload(gb.textSource, ch.textKey, ctx, "[Calm] Hold fire, let's talk."),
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
                    -- Live gameplay uses zero legacy greeting blocks: route hostile
                    -- ceasefire cleanly through the canonical semantic utterance.
                    return {
                        kind = "utterance",
                        text = { fallback = "[Calm] Hold fire, let's talk.", text = "[Calm] Hold fire, let's talk." },
                        utterance = "Hold fire, let's talk.",
                        semantic = {
                            route = "conversation_root_choice",
                            actionID = "ceasefire",
                            topic = "deescalate",
                            groupID = "conversation_social",
                        },
                    }
                end,
            },
        },
        {
            id = "ph.root.deescalate",
            owner = RootChoices.OWNER,
            intent = "APOLOGIZE",
            speechAct = "APOLOGIZE",
            topic = "deescalate",
            roles = { "hostile" },
            modes = { "in_person", "radio" },
            suggest = false,
            when = function(ctx, opts)
                if not isHostileContext(ctx) then return false end
                return not (type(opts) == "table" and opts.liveComposer == true)
            end,
            choice = {
                id = "deescalate",
                kind = "utterance",
                label = "[Apologize] Easy - I'm sorry, backing off.",
                utterance = "Easy - I'm sorry, backing off.",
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
            knowledgeFacet = "identity",
            band = "identity",
            excludeRoles = { "hostile", "trader" },
            modes = { "in_person", "radio" },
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
                utterance = "Who are you?",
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
            excludeRoles = { "hostile", "trader" },
            modes = { "in_person", "radio" },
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
                utterance = "Where are you from?",
                order = 25,
                noDefaultResponse = true,
            },
        },
        {
            id = "ph.root.who_else",
            owner = RootChoices.OWNER,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "companion",
            excludeRoles = { "hostile", "trader", "colonist", "companion" },
            modes = { "in_person", "radio" },
            suggest = false,
            choiceRepeat = { scope = "pair", maxUses = 1, subjectID = "ph:who_else" },
            when = function(ctx)
                return not isHostileContext(ctx)
                    and not isTraderContext(ctx)
                    and not isRecruitedContext(ctx)
                    and ctx.soloKnown ~= true
            end,
            choice = {
                id = "who_else",
                kind = "utterance",
                label = "Who else is with you?",
                utterance = "Who else is with you?",
                order = 32,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "who_else",
                    groupID = "conversation_social",
                },
                resolve = function(ctx, opts)
                    if type(opts) == "table" and opts.liveComposer == true then
                        local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
                            and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
                        if coreInq and type(coreInq.HandleRoster) == "function" then
                            return {
                                suppressNextPrompt = true,
                                response = function()
                                    local rh = PsychopatzCore and PsychopatzCore.Conversation
                                        and PsychopatzCore.Conversation.RepeatHistory or nil
                                    if rh and type(rh.Commit) == "function" then
                                        rh.Commit("ph:who_else", { scope = "pair", maxUses = 1 }, ctx, "asked")
                                    end
                                    local r = coreInq.HandleRoster(ctx, { rawText = "Who else is with you?" })
                                    if type(r) == "table" then
                                        if r.async == true or r.suppressReply == true then
                                            return nil
                                        end
                                        if type(r.peers) == "table" and #r.peers == 0 then
                                            ctx.soloKnown = true
                                        end
                                        return (type(r.text) == "string" and r.text ~= "") and r.text or nil
                                    end
                                    return (type(r) == "string" and r ~= "") and r or nil
                                end,
                            }
                        end
                    end
                    return {}
                end,
            },
        },
        {
            id = "ph.root.colonist_group_checkin",
            owner = RootChoices.OWNER,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "group_checkin",
            excludeRoles = { "hostile", "trader" },
            modes = { "in_person", "radio" },
            suggest = false,
            choiceRepeat = { scope = "pair", oncePerDay = true, subjectID = "ph:colonist_group_checkin" },
            when = function(ctx)
                return not isHostileContext(ctx)
                    and not isTraderContext(ctx)
                    and isRecruitedContext(ctx)
            end,
            choice = {
                id = "colonist_group_checkin",
                kind = "utterance",
                label = "How are you getting along with the others?",
                utterance = "How are you getting along with the others?",
                order = 32,
                noDefaultResponse = true,
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "colonist_group_checkin",
                    groupID = "conversation_social",
                },
                resolve = function(ctx, opts)
                    if type(opts) == "table" and opts.liveComposer == true then
                        local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
                            and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
                        if coreInq and type(coreInq.HandleGroupCheckIn) == "function" then
                            return {
                                suppressNextPrompt = true,
                                response = function()
                                    local rh = PsychopatzCore and PsychopatzCore.Conversation
                                        and PsychopatzCore.Conversation.RepeatHistory or nil
                                    if rh and type(rh.Commit) == "function" then
                                        rh.Commit("ph:colonist_group_checkin", { scope = "pair", oncePerDay = true }, ctx, "asked")
                                    end
                                    local r = coreInq.HandleGroupCheckIn(ctx, { rawText = "How are you getting along with the others?" })
                                    if type(r) == "table" then
                                        if r.async == true or r.suppressReply == true then return nil end
                                        return (type(r.text) == "string" and r.text ~= "") and r.text or nil
                                    end
                                    return (type(r) == "string" and r ~= "") and r or nil
                                end,
                            }
                        end
                    end
                    return {}
                end,
            },
        },

        -- 2b. Dossier viewer (live Composer utility when dossierChoice is supplied)
        {
            id = "ph.root.view_dossier",
            owner = RootChoices.OWNER,
            intent = "NAVIGATE",
            speechAct = "NAVIGATE",
            topic = "dossier",
            excludeRoles = { "hostile" },
            modes = { "in_person", "radio" },
            suggest = false,
            when = function(ctx, opts)
                return not isHostileContext(ctx)
                    and type(opts) == "table"
                    and type(opts.dossierChoice) == "table"
            end,
            choice = {
                id = "view_dossier",
                kind = "ui_utility",
                label = "Dossier",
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

        -- 3. Interactive Core DialogueStories (gated by role & relationship so fresh
        --    bandit truces or cold strangers don't surface warm buddy check-ins)
        {
            id = "ph.root.story_bond_checkin",
            owner = RootChoices.OWNER,
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "bond_checkin",
            storyID = "core.social.bond_checkin",
            excludeRoles = { "hostile", "trader" },
            modes = { "in_person", "radio" },
            suggest = false,
            choiceRepeat = { scope = "pair", cooldownDays = 3, subjectID = "story:core.social.bond_checkin" },
            when = function(ctx)
                if isHostileContext(ctx) or isTraderContext(ctx) then return false end
                local rel = type(ctx.relationship) == "table" and ctx.relationship or nil
                local app = tonumber(ctx.approval) or (rel and tonumber(rel.approval)) or 0
                local fam = tonumber(ctx.familiarity) or (rel and tonumber(rel.familiarity)) or 0
                local role = string.lower(tostring(ctx.role or ctx.npcType or ""))
                if role == "bandit" and app < 15 then return false end
                if app < 10 and fam < 15 then return false end
                local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
                    and PsychopatzCore.ConvoEngine.DialogueStories or nil
                return Stories ~= nil and type(Stories._stories) == "table"
                    and Stories._stories["core.social.bond_checkin"] ~= nil
            end,
            choice = {
                id = "story_bond_checkin",
                kind = "story_open",
                variant = "primary",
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
                        action = buildStoryOpener("core.social.bond_checkin", ctx, {
                            scope = "pair", cooldownDays = 3, subjectID = "story:core.social.bond_checkin",
                        }),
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
            excludeRoles = { "hostile", "trader" },
            modes = { "in_person", "radio" },
            suggest = false,
            choiceRepeat = {
                scope = "pair",
                oncePerDay = true,
                subjectID = "story:core.social.road_news_exchange",
                invalidateKey = Helpers.latestGossipKey,
            },
            when = function(ctx)
                if isHostileContext(ctx) or isTraderContext(ctx) then return false end
                local rel = type(ctx.relationship) == "table" and ctx.relationship or nil
                local app = tonumber(ctx.approval) or (rel and tonumber(rel.approval)) or 0
                local role = string.lower(tostring(ctx.role or ctx.npcType or ""))
                if role == "bandit" and app < 10 then return false end
                if app < -5 then return false end
                local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
                    and PsychopatzCore.ConvoEngine.DialogueStories or nil
                return Stories ~= nil and type(Stories._stories) == "table"
                    and Stories._stories["core.social.road_news_exchange"] ~= nil
            end,
            choice = {
                id = "story_road_news",
                kind = "story_open",
                variant = "primary",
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
                        action = buildStoryOpener("core.social.road_news_exchange", ctx, {
                            scope = "pair",
                            oncePerDay = true,
                            subjectID = "story:core.social.road_news_exchange",
                            invalidateKey = Helpers.latestGossipKey,
                        }),
                    }
                end,
            },
        },
    }

    local companionSpecs = CompanionSpecs.Build(RootChoices.OWNER, Helpers)
    for i = 1, #companionSpecs do
        specs[#specs + 1] = companionSpecs[i]
    end

    local radioSpecs = RadioSpecs.Build(RootChoices.OWNER, Helpers)
    for i = 1, #radioSpecs do
        specs[#specs + 1] = radioSpecs[i]
    end

    -- 6. Universal Dynamic Farewell
    specs[#specs + 1] = {
        id = "ph.root.goodbye",
        owner = RootChoices.OWNER,
        intent = "FAREWELL",
        speechAct = "FAREWELL",
        topic = "farewell",
        band = "farewell",
        modes = { "in_person", "radio" },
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
    }

    -- 7. Debug inspector choice (only when conversation debug mode is enabled)
    specs[#specs + 1] = {
        id = "ph.root.show_debug_text",
        owner = RootChoices.OWNER,
        intent = "NAVIGATE",
        speechAct = "NAVIGATE",
        topic = "debug",
        band = "utility",
        modes = { "in_person", "radio" },
        suggest = false,
        when = function(_ctx, opts)
            local comp = composerHandle()
            local fn = comp and comp.Internal and comp.Internal.MenuConversationDebugEnabled
            return type(opts) == "table" and opts.liveComposer == true
                and type(fn) == "function" and fn() == true
        end,
        choice = {
            id = "show_debug_text",
            kind = "ui_utility",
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
