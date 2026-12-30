-- Regression & diagnostic suite for ProjectHoomans ConvoEngine:
--   1. PNC_SocialInquiryAdapter runtime bootstrap & live PNC.Registry.Data wiring
--   2. Colonist/companion gating (hides who_else & identity_faction; exposes group check-in)
--   3. Farewell strictly pinned last in buildCoreChoices across all surfaces
--   4. What's up? ConvoHooks follow-up surfacing, RepeatHistory suppression & empty-hub auto-exit
--   5. Hostile ceasefire works with zero legacy greeting blocks & zero "Talk again about" meta-button
--   6. Zero circular require() on PNC_ContextSurfaces <-> PNC_ContextHub & zero alerted=false XML writes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.convo_branches_and_social_inquiry", function()
    T.test("social_inquiry_adapter_bootstrap_and_live_registry_data", function()
        T.addPackagePaths()
        local SharedComp = require("PNC/Conversation/Composition/PNC_ConversationSharedComposition")
        T.truthy(SharedComp ~= nil, "shared composition root loads cleanly")
        T.truthy(PNC.ConvoEngine and PNC.ConvoEngine.SocialInquiryAdapter ~= nil,
            "PNC_SocialInquiryAdapter is loaded at shared runtime bootstrap")

        local Adapter = PNC.ConvoEngine.SocialInquiryAdapter
        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        local CoreSocialInquiry = require("PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
        CoreSocialInquiry.Register()

        require("PNC/Core/Registry/PNC_Registry")
        local data = PNC.Registry.Data
        local prevA, prevB, prevDead = data["npc_a"], data["npc_b"], data["npc_dead"]
        data["npc_a"] = {
            id = "npc_a",
            displayName = "Flora Leighton",
            factionID = "fac_amber",
            settlementName = "Rosewood Camp",
            alive = true,
        }
        data["npc_b"] = {
            id = "npc_b",
            displayName = "Owen Brooks",
            factionID = "fac_amber",
            role = "guard",
            settlementName = "Rosewood Camp",
            alive = true,
        }
        data["npc_dead"] = {
            id = "npc_dead",
            displayName = "Ghost Bob",
            factionID = "fac_amber",
            alive = false,
        }

        local resolved = Adapter.ResolveContext({ id = "npc_a" })
        T.truthy(type(resolved) == "table" and #resolved.peers == 1,
            "Adapter reads live PNC.Registry.Data and excludes dead NPCs")
        T.equal(resolved.peers[1].id, "npc_b", "matched living faction peer from PNC.Registry.Data")
        T.equal(resolved.locationByActorID["npc_b"], "Rosewood Camp",
            "location label extracted from live registry record")

        local inqRes = Inquiry.Evaluate(data["npc_a"], {
            aspect = "roster",
            relationship = { familiarity = 40, approval = 20, stance = "neutral" },
        })
        T.truthy(type(inqRes.responseText) == "string" and #inqRes.responseText > 5,
            "SocialInquiry evaluates live PH roster cleanly")
        T.contains(inqRes.responseText, "Owen", "roster names live peer Owen")
        T.falsy(string.find(inqRes.responseText, "(", 1, true),
            "roster prose has zero robotic parentheticals")

        data["npc_a"] = prevA
        data["npc_b"] = prevB
        data["npc_dead"] = prevDead
    end)

    T.test("colonist_gating_about_you_and_hostile_ceasefire", function()
        T.addPackagePaths()
        local RootChoices = require("PNC/ConvoEngine/Topics/RootChoices")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local AboutYou = require("PNC/ConvoEngine/Suggestions/AboutYouCatalog")
        local RepeatHistory = require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        if type(RepeatHistory.Reset) == "function" then RepeatHistory.Reset() end

        RootChoices.Register({ force = true })

        local colonistCtx = {
            npcID = "npc_col_1",
            characterUUID = "player_1",
            recruited = true,
            isColonist = true,
            isCompanion = true,
            role = "colonist",
            approval = 40,
            familiarity = 60,
            mode = "in_person",
        }
        local colChoices = TopicRegistry.BuildChoices("ProjectHoomans", colonistCtx, { liveComposer = true })
        local colByID = {}
        for i = 1, #colChoices do colByID[colChoices[i].id] = colChoices[i] end
        T.equal(colByID.who_else, nil, "colonist NEVER sees 'Who else is with you?'")
        T.truthy(colByID.colonist_group_checkin ~= nil,
            "colonist sees 'How are you getting along with the others?'")

        local facFacet = AboutYou.FindByID("question.identity_faction")
        T.equal(AboutYou.IsVisibleInMenu(colonistCtx, facFacet), false,
            "colonist NEVER sees 'Who are you with?' in AboutYou")

        local strangerCtx = {
            npcID = "npc_str_1",
            characterUUID = "player_1",
            recruited = false,
            role = "settler",
            familiarity = 10,
            mode = "in_person",
        }
        T.equal(AboutYou.IsVisibleInMenu(strangerCtx, facFacet), true,
            "non-recruited stranger with unknown faction still sees 'Who are you with?'")

        local hostileCtx = {
            npcID = "npc_bandit_1",
            characterUUID = "player_1",
            hostile = true,
            role = "bandit",
            mode = "in_person",
        }
        local hostileChoices = TopicRegistry.BuildChoices("ProjectHoomans", hostileCtx, { liveComposer = true })
        local foundCeasefire = false
        for i = 1, #hostileChoices do
            if hostileChoices[i].id == "ceasefire" then foundCeasefire = true end
        end
        T.equal(foundCeasefire, true,
            "hostile ceasefire surfaces on liveComposer even with 0 legacy greeting blocks")
    end)

    T.test("farewell_strictly_pinned_last_whats_up_hooks_and_empty_hub_auto_exit", function()
        T.addPackagePaths()
        local Suggestions = require("PNC/ConvoEngine/Dialogue/Suggestions")
        local HubPres = require("PNC/ConvoEngine/Dialogue/Suggestions_HubPresentation")
        local RepeatHistory = require("PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
        if type(RepeatHistory.Reset) == "function" then RepeatHistory.Reset() end

        -- 1. BuildCoreChoices pins goodbye strictly LAST (after What's up? and owned_actions!)
        PNC.ConvoEngine.DialogueInput = PNC.ConvoEngine.DialogueInput or { Internal = {} }
        local I = PNC.ConvoEngine.DialogueInput.Internal
        I.Suggestions = Suggestions
        I.suggestionText = function(row)
            return row and row.display and (row.display.label or row.display.labelFallback) or tostring(row and row.id or "")
        end
        I.suggestionTooltip = function() return nil end
        I.restoreSemanticChoices = function() end
        I.recordSemanticChoiceClick = function() end
        I.authoredRootChoice = function() return nil end
        I.preserveAuthoredValue = function(v) return v end
        require("PNC/ConvoEngine/Dialogue/Input_Lifecycle_Presentation_Choices")

        local proj = {
            revision = 1,
            rootGroupID = "conversation_landing",
            currentGroupID = "conversation_landing",
            groups = {
                {
                    id = "conversation_landing",
                    candidates = {
                        {
                            id = "conversation.root:menu:goodbye",
                            isFarewell = true,
                            semanticRole = "farewell",
                            close = true,
                            enabled = true,
                            display = { label = "Catch you later." },
                            frame = { candidateID = "conversation.root:menu:goodbye" },
                        },
                        {
                            id = "conversation.landing:whats_up",
                            enabled = true,
                            display = { label = "What's up?" },
                            frame = { candidateID = "conversation.landing:whats_up" },
                        },
                    },
                },
                {
                    id = "owned_actions",
                    capabilities = {
                        {
                            id = "companion.orders",
                            status = "eligible",
                            enabled = true,
                            display = { label = "I need you to do something..." },
                            frame = { candidateID = "companion.orders" },
                        },
                    },
                },
            },
        }
        local rows = I.buildCoreChoices({}, proj, nil)
        T.equal(#rows, 3, "all 3 landing rows built")
        T.equal(rows[1].id, "conversation.landing:whats_up", "What's up? appears before farewell")
        T.equal(rows[2].id, "companion.orders", "companion orders appear before farewell")
        T.equal(rows[3].id, "conversation.root:menu:goodbye", "farewell is STRICTLY pinned last")

        -- 2. Suggestions_HubPresentation filters daily What's Up rows via Core RepeatHistory
        local hubCtx = {
            npcID = "npc_hub_1",
            actorID = "npc_hub_1",
            characterUUID = "player_1",
            worldAgeHours = 48,
            activeSuggestionGroupID = "semantic_hub.whats_up",
        }
        local sampleCands = {
            { id = "question.weather", groupID = "semantic_hub.whats_up" },
            { id = "question.recent_activity", groupID = "semantic_hub.whats_up" },
        }
        local beforeList, beforeRemoved = HubPres.FilterCandidates(sampleCands, hubCtx, "whats_up")
        T.equal(#beforeList, 2, "unasked daily hub rows stay visible")
        T.equal(beforeRemoved, 0, "0 rows suppressed before ask")

        RepeatHistory.Commit("ph:static:weather", { scope = "pair", oncePerDay = true }, hubCtx, "weather")
        local afterList, afterRemoved = HubPres.FilterCandidates(sampleCands, hubCtx, "whats_up")
        T.equal(#afterList, 1, "RepeatHistory oncePerDay hides asked weather row")
        T.equal(afterRemoved, 1, "1 daily row filtered via Core RepeatHistory")

        -- 3. Auto-exit empty semantic_hub.whats_up back to ROOT_GROUP_ID
        local groups, curGroup, rootGroup = Suggestions.Internal.buildGroups(
            {
                { id = "conversation.landing:whats_up", groupID = Suggestions.ROOT_GROUP_ID, frame = {} },
            },
            {},
            "whats_up",
            2,
            { activeSuggestionGroupID = "semantic_hub.whats_up" }
        )
        T.truthy(type(groups) == "table", "groups built cleanly")
        T.equal(curGroup, rootGroup, "empty semantic_hub.whats_up auto-exits back to rootGroupID")

        -- 4. Dead legacy "Talk again about" is no longer emitted
        T.equal(Suggestions.Internal.appendTalkAgainAbout, nil,
            "legacy meta-labeled appendTalkAgainAbout removed")
    end)

    T.test("zero_circular_require_and_zero_readonly_alerted_xml_writes", function()
        T.addPackagePaths()
        local surfacesSrc = T.read("ProjectHoomans", "client", "PNC/UI/Context/PNC_ContextSurfaces.lua")
        T.falsy(string.find(surfacesSrc, 'require%s*%(?%s*["\']PNC/UI/Context/PNC_ContextHub'),
            "PNC_ContextSurfaces.lua must NOT require PNC_ContextHub (breaks recursive require cycle)")

        local clientCompSrc = T.read("ProjectHoomans", "client", "PNC/Composition/PNC_ClientComposition.lua")
        local idxSurf = string.find(clientCompSrc, "PNC/UI/Context/PNC_ContextSurfaces", 1, true)
        local idxHub = string.find(clientCompSrc, "PNC/UI/Context/PNC_ContextHub", 1, true)
        T.truthy(idxSurf and idxHub and idxSurf < idxHub,
            "PNC_ClientComposition loads PNC_ContextSurfaces strictly before PNC_ContextHub")

        local xmlNames = {
            "PNC_Anim_TurnAlerted.xml",
            "PNC_Anim_TurnAlerted2Handed.xml",
            "PNC_Anim_TurnAlertedAimHandgun.xml",
            "PNC_Anim_TurnAlertedAimRifle.xml",
            "PNC_Anim_TurnAlertedHandgun.xml",
            "PNC_Anim_TurnAlertedRifle.xml",
        }
        for _, fn in ipairs(xmlNames) do
            local path = "Contents/mods/ProjectHoomans/common/media/AnimSets/zombie/turnalerted/" .. fn
            local f = io.open(path, "r")
            T.truthy(f ~= nil, "exists: " .. fn)
            local content = f:read("*a")
            f:close()
            T.falsy(string.find(content, "alerted=false", 1, true),
                fn .. " must not write read-only B42 animation variable 'alerted'")
        end
    end)
end)

T.finish("semantics_convo_engine.convo_branches_and_social_inquiry")
