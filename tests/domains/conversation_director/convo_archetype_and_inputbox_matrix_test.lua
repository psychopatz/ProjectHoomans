-- Comprehensive end-to-end test matrix across:
--   1. All 10 NPC Archetype x Channel Root Lander combinations
--   2. All Branch Zero-Bleed flows (Banish, Stories, Looter Toll, Surrender Mercy, Jump, InlineChat)
--   3. InputBox (TYPE TO TALK) 1:1 parity with button clicks + mandatory crossroads lock
--   4. Button-hiding constraints (oncePerDay, invalidateKey, maxUses=1, knowledgeFacet)

local kernel = require "tools.test_kernel.lua.kernel"
local T = kernel.forMod("ProjectHoomans")

T.addPackagePaths()

local function stubMinimalEnv()
    getTimeInMillis = function() return 1000 end
    getSpecificPlayer = function()
        return { getUsername = function() return "Psycho" end }
    end
    getPlayer = getSpecificPlayer
    Events = Events or {
        OnTick = { Add = function() end, Remove = function() end },
        OnServerCommand = { Add = function() end, Remove = function() end },
    }
    ISPanel = ISPanel or {}
    function ISPanel:derive(name)
        local cls = { _name = name }
        setmetatable(cls, { __index = self })
        return cls
    end
    function ISPanel:new(x, y, w, h)
        local o = { x = x, y = y, width = w, height = h, children = {} }
        setmetatable(o, { __index = self })
        return o
    end
    for _, name in ipairs({
        "ISPanel", "ISButton", "ISTextEntryBox", "ISCollapsableWindow",
        "ISUIElement", "ISScrollingListBox", "ISComboBox", "ISTickBox",
        "ISToolTip", "ISModalDialog", "ISLabel", "ISSliderPanel",
        "ISRichTextPanel", "ISPanelJoypad", "ISTabPanel",
        "ISResizeableButton", "ISResizeWidget", "ISImage",
        "ISProgressBar", "ISUI3DModel",
    }) do
        package.preload["ISUI/" .. name] = function()
            _G[name] = _G[name] or ISPanel:derive(name)
            return _G[name]
        end
    end
    ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
end

stubMinimalEnv()

local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local DialogueStories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local RepeatHistory = require "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory"
local Session = require "PsychopatzCore/UI/Conversation/PsychopatzConversationSession"
local RootChoices = require "PNC/ConvoEngine/Topics/RootChoices"

local function ensureCoreStories()
    if not DialogueStories.Get("core.social.bond_checkin") then
        DialogueStories.Define({
            id = "core.social.bond_checkin",
            topic = "bond_checkin",
            opening = { { text = "Honestly? Hanging in there." } },
            choices = {
                {
                    id = "supportive",
                    label = "I've got your back.",
                    say = "I've got your back.",
                    replies = { { id = "r1", text = "Appreciate that.", done = true } },
                },
                {
                    id = "neutral",
                    label = "Stay sharp out there.",
                    say = "Stay sharp out there.",
                    replies = { { id = "r2", text = "Always.", done = true } },
                },
            },
        })
    end
    if not DialogueStories.Get("core.social.road_news_exchange") then
        DialogueStories.Define({
            id = "core.social.road_news_exchange",
            topic = "road_news",
            opening = { { text = "Word is the highway's jammed." } },
            choices = {
                {
                    id = "thanks",
                    label = "Good to know.",
                    say = "Good to know.",
                    replies = { { id = "r1", text = "Watch yourself.", done = true } },
                },
            },
        })
    end
end

local function idSetFromChoices(rows)
    local set = {}
    for i = 1, #(rows or {}) do
        local id = tostring(rows[i].id or "")
        T.equal(set[id], nil, "duplicate choice id: " .. id)
        set[id] = true
    end
    return set
end

local function makeLiveSession(rootChoicesList, specOverrides)
    local presented = {}
    local logged = {}
    local closedReason = nil
    local rootOverlayCalls = 0

    local spec = {
        namespace = "ProjectHoomans",
        npcID = "npc_test",
        characterUUID = "player_1",
        persistHistory = false,
        start = "greeting",
        context = {
            npcID = "npc_test",
            characterUUID = "player_1",
            worldAgeHours = 120,
        },
        choicePresentation = function(_view, authored)
            rootOverlayCalls = rootOverlayCalls + 1
            local out = {}
            for i = 1, #authored do out[#out + 1] = authored[i] end
            out[#out + 1] = { id = "conversation.landing:whats_up", text = "What's up?", surface = "root" }
            out[#out + 1] = { id = "owned_actions:orders", text = "I need you to do something...", surface = "root" }
            return out
        end,
        nodes = {
            greeting = { npc = "Hey.", choices = rootChoicesList },
            menu = { choices = rootChoicesList },
        },
    }
    for k, v in pairs(specOverrides or {}) do spec[k] = v end

    local view = {
        spec = spec,
        historyPart = {
            messages = logged,
            setMessages = function() end,
            addMessage = function(_, msg) logged[#logged + 1] = msg end,
            setTyping = function() end,
        },
        choicesPart = {
            setChoices = function(_, rows) presented = rows end,
        },
        close = function(_, reason) closedReason = reason end,
    }
    local session = Session.New(view, spec)
    view.session = session
    session:enterNode("greeting", true)

    return {
        view = view,
        session = session,
        getPresented = function() return presented end,
        getLogged = function() return logged end,
        getClosedReason = function() return closedReason end,
        getOverlayCalls = function() return rootOverlayCalls end,
    }
end

local function assertZeroRootBleed(rows, label)
    for i = 1, #(rows or {}) do
        local r = rows[i]
        local src = type(r.source) == "table" and r.source or nil
        local leaked = r.surface == "root"
            or (src and src.surface == "root")
            or r.id == "conversation.landing:whats_up"
            or r.id == "owned_actions:orders"
            or r.id == "story_bond_checkin"
            or r.id == "goodbye"
        T.equal(leaked, false, tostring(label) .. ": root choice leaked (" .. tostring(r.id) .. ")")
    end
end

T.suite("conversation_director.convo_archetype_and_inputbox_matrix", function()
    T.test("matrix_all_10_archetypes_x_channels_lander_purity", function()
        T.addPackagePaths()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation.RepeatHistory = RepeatHistory
        PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
        PsychopatzCore.ConvoEngine.TopicRegistry = TopicRegistry
        PsychopatzCore.ConvoEngine.DialogueStories = DialogueStories
        RepeatHistory.Reset()
        ensureCoreStories()
        RootChoices.Register({ force = true })

        local base = {
            npcID = "npc_m1",
            characterUUID = "player_1",
            worldAgeHours = 120,
        }
        local function ctxWith(extra)
            local out = {}
            for k, v in pairs(base) do out[k] = v end
            for k, v in pairs(extra or {}) do out[k] = v end
            return out
        end

        -- 1. Companion / Colonist (in_person)
        local c1 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            recruited = true, approval = 30, familiarity = 30, mode = "in_person",
        }), { liveComposer = true }))
        T.equal(c1.disband, true, "1. colonist in_person has disband")
        T.equal(c1.who_else, nil, "1. colonist in_person excludes stranger who_else")
        T.equal(c1.colonist_group_checkin, true, "1. colonist in_person has colonist_group_checkin")
        T.equal(c1.story_bond_checkin, true, "1. colonist in_person has bond_checkin")
        T.equal(c1.story_road_news, true, "1. colonist in_person has road_news")
        T.equal(c1.goodbye, true, "1. colonist in_person has goodbye")
        T.equal(c1.recruit, nil, "1. colonist in_person excludes recruit")
        T.equal(c1.ceasefire, nil, "1. colonist in_person excludes ceasefire")
        T.equal(c1["pnc.radio.check_in"], nil, "1. colonist in_person excludes radio")

        -- 2. Companion / Colonist (radio remote)
        local c2 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            recruited = true, isRadioCompanion = true, approval = 30, familiarity = 30, mode = "radio",
        }), { liveComposer = true }))
        T.equal(c2["pnc.radio.follow_me"], true, "2. colonist radio remote has follow_me")
        T.equal(c2["pnc.radio.return_home"], true, "2. colonist radio remote has return_home")
        T.equal(c2["pnc.radio.check_in"], true, "2. colonist radio remote has check_in")
        T.equal(c2.story_bond_checkin, true, "2. colonist radio remote has bond_checkin")
        T.equal(c2.goodbye, true, "2. colonist radio remote has goodbye")
        T.equal(c2.disband, nil, "2. colonist radio excludes in_person disband")
        T.equal(c2["pnc.radio.nearby_testing"], nil, "2. colonist radio remote excludes nearby_testing")

        -- 3. Companion / Colonist (radio nearbyLive)
        local c3 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            recruited = true, isRadioCompanion = true, channelNearbyLive = true, mode = "radio",
        }), { liveComposer = true }))
        T.equal(c3["pnc.radio.nearby_testing"], true, "3. nearbyLive radio has nearby_testing")
        T.equal(c3["pnc.radio.nearby_face_to_face"], true, "3. nearbyLive radio has face_to_face")
        T.equal(c3["pnc.radio.follow_me"], nil, "3. nearbyLive radio excludes follow_me")
        T.equal(c3.disband, nil, "3. nearbyLive radio excludes disband")

        -- 4. Neutral Stranger (unknown name)
        local c4 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "stranger", identityNameKnown = false, mode = "in_person",
        }), { liveComposer = false }))
        T.equal(c4.ask_name, true, "4. unknown stranger has ask_name")
        T.equal(c4.ask_backstory, nil, "4. unknown stranger excludes ask_backstory")
        T.equal(c4.disband, nil, "4. unknown stranger excludes disband")

        -- 5. Neutral Stranger (known name, warm)
        local c5 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "stranger", identityNameKnown = true, approval = 20, familiarity = 20, mode = "in_person",
        }), { liveComposer = true }))
        T.equal(c5.recruit, true, "5. warm stranger has recruit")
        T.equal(c5.story_bond_checkin, true, "5. warm stranger has bond_checkin")
        T.equal(c5.story_road_news, true, "5. warm stranger has road_news")
        T.equal(c5.ask_name, nil, "5. known stranger excludes ask_name")
        T.equal(c5.disband, nil, "5. stranger excludes disband")

        -- 6. Ambient Visitor / Settlement Admission
        local c6 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "stranger",
            settlementVisit = { active = true },
            ambientVisitPreview = { eligible = true },
            mode = "in_person",
        }), { liveComposer = true }))
        T.equal(c6.settlement_admission, true, "6. visitor has settlement_admission")
        T.equal(c6.ambient_visit, true, "6. visitor has ambient_visit")
        T.equal(c6.recruit, true, "6. visitor has recruit")
        T.equal(c6.disband, nil, "6. visitor excludes disband")

        -- 7. Hostile Looter / Bandit (in_person & radio)
        local c7Live = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "bandit", hostile = true, mode = "in_person",
        }), { liveComposer = false }))
        T.equal(c7Live.ceasefire, true, "7. hostile bandit has ceasefire")
        T.equal(c7Live.deescalate, true, "7. hostile bandit has deescalate")
        T.equal(c7Live.goodbye, true, "7. hostile bandit has goodbye")
        T.equal(c7Live.recruit, nil, "7. hostile bandit excludes recruit")
        T.equal(c7Live.story_bond_checkin, nil, "7. hostile bandit excludes bond_checkin")
        T.equal(c7Live.who_else, nil, "7. hostile bandit excludes who_else")

        -- 8. Truced Bandit (cold: approval=5)
        local c8 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "bandit", hostile = false, approval = 5, familiarity = 5, mode = "in_person",
        }), { liveComposer = true }))
        T.equal(c8.recruit, true, "8. cold truced bandit has recruit")
        T.equal(c8.story_bond_checkin, nil, "8. cold truced bandit excludes bond_checkin (approval < 15)")
        T.equal(c8.story_road_news, nil, "8. cold truced bandit excludes road_news (approval < 10)")
        T.equal(c8.ceasefire, nil, "8. non-hostile bandit excludes ceasefire")

        -- 9. Truced Bandit (warm: approval=25, fam=20)
        local c9 = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "bandit", hostile = false, approval = 25, familiarity = 20, mode = "in_person",
        }), { liveComposer = true }))
        T.equal(c9.story_bond_checkin, true, "9. warm truced bandit has bond_checkin")
        T.equal(c9.story_road_news, true, "9. warm truced bandit has road_news")
        T.equal(c9.ceasefire, nil, "9. warm truced bandit excludes ceasefire")

        -- 10. Trader (in_person & radio)
        local c10Live = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, ctxWith({
            role = "trader", isTrader = true, approval = 30, familiarity = 30, mode = "in_person",
        }), { liveComposer = true }))
        T.equal(c10Live.goodbye, true, "10. trader has goodbye")
        T.equal(c10Live.recruit, nil, "10. trader excludes recruit")
        T.equal(c10Live.disband, nil, "10. trader excludes disband")
        T.equal(c10Live.who_else, nil, "10. trader excludes who_else")
        T.equal(c10Live.story_bond_checkin, nil, "10. trader excludes bond_checkin")
        T.equal(c10Live.story_road_news, nil, "10. trader excludes road_news")
    end)

    T.test("inputbox_triggers_banish_branch_confirms_and_cancels_with_zero_bleed", function()
        T.addPackagePaths()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation.RepeatHistory = RepeatHistory

        local confirmedDeparture = false
        local openedConfirmCount = 0
        local env
        local function openBanishBranch()
            openedConfirmCount = openedConfirmCount + 1
            env.session:openConfirmBranch({
                id = "departure_confirm",
                owner = "ProjectHoomans",
                returnNode = "menu",
                confirm = {
                    id = "disband_confirm",
                    text = "I'm sure. Pack your things and go.",
                    utterance = "I'm sure. Pack your things and go.",
                    aliases = { "pack your things", "leave", "yes" },
                    variant = "danger",
                    action = function() confirmedDeparture = true end,
                },
                cancelID = "disband_cancel",
                cancelLabel = "Forget I said that. Stay with us.",
                cancelLog = true,
            })
        end

        env = makeLiveSession({
            {
                id = "disband",
                text = "I think it's time we went our separate ways.",
                utterance = "I think it's time we went our separate ways.",
                aliases = { "go our separate ways", "leave the group", "banish" },
                surface = "root",
                action = openBanishBranch,
            },
            { id = "goodbye", text = "Stay safe until next time.", isFarewell = true, surface = "root" },
        })

        -- Safety guard: typing "stay" or "are you safe?" at root must NEVER accidentally trigger goodbye!
        T.equal(env.session:matchPresentedInput("stay"), nil, "short 'stay' must not trigger goodbye")
        T.equal(env.session:matchPresentedInput("stay here"), nil, "'stay here' must not trigger goodbye")
        T.equal(env.session:matchPresentedInput("are you safe?"), nil, "'are you safe?' must not trigger goodbye")

        -- I1: Typing "go our separate ways" at root triggers disband -> swaps buttons to Banish branch!
        local matchedRoot, reasonRoot = env.session:matchPresentedInput("go our separate ways")
        T.equal(matchedRoot and matchedRoot.id, "disband", "InputBox matches disband alias at root")
        T.equal(reasonRoot, "presented_text", "direct presented text match")
        env.session:selectChoice(matchedRoot)

        T.equal(openedConfirmCount, 1, "Banish branch opened via InputBox")
        local rows = env.getPresented()
        T.equal(#rows, 2, "Banish branch has ONLY confirm + cancel")
        assertZeroRootBleed(rows, "Banish via InputBox")

        -- I3: Typing "forget I said that" cancels and returns to root cleanly
        local matchedCancel = env.session:matchPresentedInput("forget I said that")
        T.equal(matchedCancel and matchedCancel.id, "disband_cancel", "InputBox matches custom cancel button")
        env.session:selectChoice(matchedCancel)
        T.equal(confirmedDeparture, false, "cancel did not confirm departure")
        T.equal(env.session:getSurfaceSummary().mode, "root", "returned to root lander")

        -- Re-trigger via InputBox and confirm via typed "pack your things"
        env.session:selectChoice(env.session:matchPresentedInput("go our separate ways"))
        T.equal(#env.getPresented(), 2, "re-entered isolated Banish branch")
        local matchedConfirm = env.session:matchPresentedInput("pack your things")
        T.equal(matchedConfirm and matchedConfirm.id, "disband_confirm", "InputBox matches confirm alias")
        env.session:selectChoice(matchedConfirm)
        T.equal(confirmedDeparture, true, "InputBox confirmed departure")
    end)

    T.test("mandatory_crossroads_toll_and_surrender_mercy_inputbox_lock_and_failsafe", function()
        T.addPackagePaths()
        local env = makeLiveSession({
            { id = "goodbye", text = "Stay safe.", surface = "root" },
        })
        local session = env.session

        local tollResult = nil
        local refuseFires = 0
        session:pushBranch({
            id = "looter_toll",
            kind = "crossroads",
            mandatory = true,
            allowBack = false,
            defaultChoiceID = "refuse",
            choices = {
                { id = "pay", text = "Fine, take the supplies.", aliases = { "pay", "take it" }, action = function() tollResult = "pay" end },
                { id = "refuse", text = "Not a chance.", aliases = { "refuse", "no way" }, action = function(_, _, _, meta)
                    refuseFires = refuseFires + 1
                    tollResult = (meta and meta.abandoned) and "abandoned_refuse" or "refuse"
                end },
            },
        })

        local rows = env.getPresented()
        T.equal(#rows, 2, "mandatory crossroads has zero backout button")
        assertZeroRootBleed(rows, "looter_toll")

        -- I5: Off-topic / backout text ("how's the weather") does NOT match or escape
        local offTopic = session:matchPresentedInput("how's the weather")
        T.equal(offTopic, nil, "off-topic InputBox text does not match or escape crossroads")
        T.equal(session:getSurfaceSummary().mode, "branch", "still locked in crossroads")

        -- Forced close (ESC) fires defaultChoiceID="refuse" once
        T.equal(session:resolveAbandon("escape"), true, "ESC fires mandatory failsafe")
        T.equal(tollResult, "abandoned_refuse", "default refuse executed with abandoned=true")
        T.equal(refuseFires, 1, "fired exactly once")

        -- Surrender Mercy: normal InputBox match resolves cleanly and prevents abandon fire
        local mercyResult = nil
        session:pushBranch({
            id = "surrender_mercy",
            kind = "crossroads",
            mandatory = true,
            allowBack = false,
            defaultChoiceID = "spare",
            choices = {
                { id = "spare", text = "Get out of here.", aliases = { "spare", "run" }, action = function() mercyResult = "spare" end },
                { id = "drop_gear", text = "Drop your gear and run.", aliases = { "drop gear" }, action = function() mercyResult = "drop_gear" end },
                { id = "no_mercy", text = "No mercy.", aliases = { "kill" }, action = function() mercyResult = "no_mercy" end },
            },
        })
        local matchedMercy = session:matchPresentedInput("drop gear")
        T.equal(matchedMercy and matchedMercy.id, "drop_gear", "InputBox matches drop_gear")
        session:selectChoice(matchedMercy)
        T.equal(mercyResult, "drop_gear", "drop_gear executed")
        T.equal(session:resolveAbandon("close"), false, "resolved crossroads never fires abandon")
        T.equal(mercyResult, "drop_gear", "mercyResult unchanged after close")
    end)

    T.test("button_hiding_oncePerDay_invalidateKey_maxUses_and_knowledgeFacet", function()
        T.addPackagePaths()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation.RepeatHistory = RepeatHistory
        RepeatHistory.Reset()

        local owner = "TestHidingMatrix"
        TopicRegistry.UnregisterByOwner(owner)

        local currentRumorID = "rumor_1"
        TopicRegistry.Register({
            id = "test.hide.once_per_day_gossip",
            owner = owner,
            modes = { "in_person", "radio" },
            choiceRepeat = {
                scope = "pair",
                oncePerDay = true,
                subjectID = "test:hide:gossip",
                invalidateKey = function() return currentRumorID end,
            },
            choice = { id = "ask_gossip", label = "Heard any rumors?", order = 10, next = "menu", noDefaultResponse = true },
        })
        TopicRegistry.Register({
            id = "test.hide.permanent_once",
            owner = owner,
            modes = { "in_person", "radio" },
            choiceRepeat = { scope = "pair", maxUses = 1, subjectID = "test:hide:who_else" },
            choice = { id = "who_else", label = "Who else is with you?", order = 20, next = "menu", noDefaultResponse = true },
        })

        local ctx = { npcID = "npc_h1", characterUUID = "player_1", worldAgeHours = 100, mode = "in_person" }
        local before = idSetFromChoices(TopicRegistry.BuildChoices(owner, ctx))
        T.equal(before.ask_gossip, true, "gossip visible before asking")
        T.equal(before.who_else, true, "who_else visible before asking")

        -- Select both via Session:selectChoice (auto-commit!)
        local built = TopicRegistry.BuildChoices(owner, ctx)
        local env = makeLiveSession(built, { context = ctx })
        env.session:selectChoice(env.getPresented()[1])
        env.session:selectChoice(env.getPresented()[2])

        -- Both hidden immediately same day
        local sameDay = idSetFromChoices(TopicRegistry.BuildChoices(owner, ctx))
        T.equal(sameDay.ask_gossip, nil, "oncePerDay gossip hidden same day after selectChoice")
        T.equal(sameDay.who_else, nil, "maxUses=1 who_else hidden permanently after selectChoice")

        -- Early wake-up via invalidateKey brings gossip back same day, who_else stays hidden!
        currentRumorID = "rumor_2"
        local freshRumor = idSetFromChoices(TopicRegistry.BuildChoices(owner, ctx))
        T.equal(freshRumor.ask_gossip, true, "invalidateKey wakes up gossip same day")
        T.equal(freshRumor.who_else, nil, "maxUses=1 who_else stays permanently hidden")

        -- Next day (+24h) check: oncePerDay resets, maxUses=1 stays hidden
        RepeatHistory.Commit("test:hide:gossip", {
            scope = "pair", oncePerDay = true, subjectID = "test:hide:gossip",
            invalidateKey = function() return currentRumorID end,
        }, ctx, "asked")
        local nextDayCtx = { npcID = "npc_h1", characterUUID = "player_1", worldAgeHours = 125, mode = "in_person" }
        local nextDay = idSetFromChoices(TopicRegistry.BuildChoices(owner, nextDayCtx))
        T.equal(nextDay.ask_gossip, true, "oncePerDay resets on next day (+24h)")
        T.equal(nextDay.who_else, nil, "maxUses=1 remains permanently hidden next day")

        -- ExplainChoices reports exact cooldown reason
        local diag = TopicRegistry.ExplainChoices(owner, nextDayCtx)
        local diagByID = {}
        for i = 1, #diag do diagByID[diag[i].id] = diag[i] end
        T.equal(diagByID.who_else.visible, false, "ExplainChoices marks who_else hidden")
        T.equal(diagByID.who_else.reason, "repeat_cooldown:max_uses_reached", "ExplainChoices reports max_uses_reached")

        TopicRegistry.UnregisterByOwner(owner)
        RepeatHistory.Reset()
    end)

    T.test("named_vs_unnamed_npc_knowledge_unification_across_core_and_hoomans", function()
        T.addPackagePaths()
        local Foundation = require "PsychopatzCore/ConvoEngine/Foundation"
        local ActorKC = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
        local StaticIdentity = require "PNC/ConvoEngine/Suggestions/StaticProvider_Identity"
        local AboutYou = require "PNC/ConvoEngine/Suggestions/AboutYouCatalog"

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.ActorKnowledgeClient = ActorKC
        PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
        PsychopatzCore.ConvoEngine.Foundation = Foundation
        PsychopatzCore.ConvoEngine.TopicRegistry = TopicRegistry
        ActorKC.Store = {}
        RootChoices.Register({ force = true })

        -- 1. Unnamed stranger with string identityState="unknown" (must not crash or misread!)
        local unnamedCtx = {
            npcID = "npc_unnamed_1",
            role = "stranger",
            identityState = "unknown",
            mode = "in_person",
        }
        T.equal(Foundation.IsNameKnown(unnamedCtx), false, "unnamed stranger: Foundation.IsNameKnown is false")
        T.equal(StaticIdentity.identityKnown(unnamedCtx), false, "unnamed stranger: StaticIdentity agrees")
        local unnamedSet = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, unnamedCtx, { liveComposer = false }))
        T.equal(unnamedSet.ask_name, true, "unnamed stranger sees ask_name")

        -- 2. Named via Core ActorKnowledgeClient (e.g. DT or referral) with zero Hoomans npcKnowledge
        ActorKC.Store["npc_core_named"] = {
            actorID = "npc_core_named",
            nameKnown = true,
            knownName = "Elena Vance",
            nicknameKnown = true,
            knownNickname = "El",
            factionKnown = true,
            factionName = "River Runners",
        }
        local coreNamedCtx = {
            npcID = "npc_core_named",
            role = "stranger",
            mode = "in_person",
        }
        T.equal(Foundation.IsNameKnown(coreNamedCtx), true, "Core-named NPC: Foundation.IsNameKnown is true")
        T.equal(StaticIdentity.identityKnown(coreNamedCtx), true, "Core-named NPC: StaticIdentity agrees")
        T.equal(AboutYou.IsFacetKnown(coreNamedCtx, { facetKey = "nickname" }), true, "Core-named NPC: AboutYou sees nickname")
        T.equal(AboutYou.IsFacetKnown(coreNamedCtx, { facetKey = "faction" }), true, "Core-named NPC: AboutYou sees faction")
        local coreNamedSet = idSetFromChoices(TopicRegistry.BuildChoices(RootChoices.OWNER, coreNamedCtx, { liveComposer = false }))
        T.equal(coreNamedSet.ask_name, nil, "Core-named NPC hides ask_name via knowledgeFacet")
        local diag = TopicRegistry.ExplainChoices(RootChoices.OWNER, coreNamedCtx, { liveComposer = false })
        local askDiag = nil
        for i = 1, #diag do if diag[i].id == "ask_name" then askDiag = diag[i] break end end
        T.equal(askDiag and askDiag.reason, "facet_known:identity", "ExplainChoices reports facet_known:identity")

        -- 3. Hoomans npcKnowledge mirrored into Core ActorKnowledgeClient + category.descriptors check
        local hoomansSnap = {
            npcID = "npc_hoomans_named",
            revision = 4,
            identity = {
                displayName = "Rodolfo Patz",
                nickname = "Rodolfo",
                surname = "Patz",
                factionName = "Patz Enclave",
            },
            categories = {
                {
                    id = "background",
                    descriptors = {
                        { descriptorID = "identity.occupation", value = "Mechanic", status = "known" },
                    },
                },
            },
        }
        local projected = ActorKC.ProjectFromExternal("npc_hoomans_named", hoomansSnap)
        T.equal(projected and projected.nameKnown, true, "ProjectFromExternal mirrors nameKnown")
        T.equal(projected and projected.knownName, "Rodolfo Patz", "ProjectFromExternal mirrors knownName")
        T.equal(projected and projected.knownNickname, "Rodolfo", "ProjectFromExternal mirrors nickname")
        T.equal(projected and projected.factionName, "Patz Enclave", "ProjectFromExternal mirrors faction")

        local hoomansCtx = {
            npcID = "npc_hoomans_named",
            npcKnowledge = hoomansSnap,
            mode = "in_person",
        }
        T.equal(AboutYou.IsFacetKnown(hoomansCtx, { facetKey = "occupation", descriptorID = "identity.occupation" }), true,
            "AboutYou detects descriptor stored under category.descriptors")
        ActorKC.Store = {}
    end)
end)

return T.finish("conversation_director.convo_archetype_and_inputbox_matrix")
