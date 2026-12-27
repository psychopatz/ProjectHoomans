local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("animation_choreography.conversation_performance_bridge", function()
    T.test("trigger_registry_variants_and_affinity_selection", function()
        T.addPackagePaths()
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local TriggerRegistry = require("PNC/Core/Choreography/PNC_Choreography_TriggerRegistry")

        local known = TriggerRegistry.KnownEvents()
        local hasEvent = {}
        for i = 1, #known do hasEvent[known[i]] = true end
        T.equal(hasEvent.social_kiss, true, "social_kiss registered")
        T.equal(hasEvent.social_kiss_short, true, "social_kiss_short registered")
        T.equal(hasEvent.social_kiss_long, true, "social_kiss_long registered")
        T.equal(hasEvent.social_kiss_forehead, true, "social_kiss_forehead registered")
        T.equal(hasEvent.social_hug, true, "social_hug registered")

        local shortPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = 46 })
        T.truthy(shortPick, "affinity 46 matches short kiss")
        T.equal(shortPick.blueprintId, "social.kiss_short_player_npc", "46 -> short player kiss")

        local normPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = 55 })
        T.truthy(normPick, "affinity 55 matches normal kiss")
        T.equal(normPick.blueprintId, "social.kiss_player_npc", "55 -> normal player kiss")

        local longPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = 75 })
        T.truthy(longPick, "affinity 75 matches long kiss")
        T.equal(longPick.blueprintId, "social.kiss_long_player_npc", "75 -> long player kiss")

        local npcPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = false, affinity = 55 })
        T.truthy(npcPick, "hasPlayer=false matches npc-npc kiss")
        T.equal(npcPick.blueprintId, "social.kiss_npc_npc", "hasPlayer=false -> npc-npc kiss")

        local hugPick = TriggerRegistry.PickBest("social_hug", { hasPlayer = true, affinity = 40 })
        T.truthy(hugPick, "affinity 40 matches player hug")
        T.equal(hugPick.blueprintId, "social.hug_player_npc", "40 -> player hug")
    end)

    T.test("presentation_animations_cover_verified_bumps_and_crying", function()
        T.addPackagePaths()
        local Scenes = require("PNC/Core/Visuals/PNC_AnimationScenes")
        require("PNC/Core/Visuals/PNC_AnimationSceneDefinitions_Base")
        local Pres = require("PNC/Core/Visuals/PNC_PresentationAnimations")

        local keys = {
            "greeting.wavehi", "wavehi", "yes", "no", "shrug",
            "salute", "surrender", "freeze", "exhausted", "wipebrow",
            "cry", "cry_quiet", "cry_sob", "cry_crouch", "cry_kneel",
            "thumbsup", "clap", "thankyou", "wavebye",
        }
        for i = 1, #keys do
            local def = Pres.Get(keys[i])
            T.truthy(def, "Presentation.Get resolves " .. keys[i])
            T.truthy(Scenes.Get(def.sceneId), "AnimationScene exists for " .. keys[i] .. " -> " .. tostring(def.sceneId))
        end
    end)

    T.test("conversation_bridge_channel_gating_and_ui_handoff", function()
        T.addPackagePaths()
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")
        local SocialProvider = require("PNC/ConvoEngine/Suggestions/SocialProvider")

        -- 1. SocialProvider gates hug & kiss on physicalContact
        local inPersonChoices = SocialProvider.collect({
            channelMedium = "in_person",
            activeHubID = "whats_up",
            actorConversationContext = {
                roles = { companion = true, owned = true, authorityEligible = true },
                relationship = { state = "friend", approval = 60, familiarity = 40 },
                bond = { class = "friend" },
                situation = { healthState = "normal", activeBehavior = "idle" },
            },
        })
        local foundHug, foundKiss = false, false
        for i = 1, #inPersonChoices do
            if inPersonChoices[i].id == "social.choreography.hug" then foundHug = true end
            if inPersonChoices[i].id == "social.choreography.kiss" then foundKiss = true end
        end
        T.equal(foundHug, true, "in_person exposes hug choice at approval 60")
        T.equal(foundKiss, true, "in_person exposes kiss choice at approval 60")

        local radioChoices = SocialProvider.collect({
            channelMedium = "radio",
            activeHubID = "whats_up",
            actorConversationContext = {
                roles = { companion = true, owned = true, authorityEligible = true },
                relationship = { state = "friend", approval = 80, familiarity = 60 },
                bond = { class = "lover" },
                situation = { healthState = "normal", activeBehavior = "idle" },
            },
        })
        local radioHug, radioKiss = false, false
        for i = 1, #radioChoices do
            if radioChoices[i].id == "social.choreography.hug" then radioHug = true end
            if radioChoices[i].id == "social.choreography.kiss" then radioKiss = true end
        end
        T.equal(radioHug, false, "radio never exposes hug")
        T.equal(radioKiss, false, "radio never exposes kiss")

        -- 2. Bridge.Perform hides UI on start, rejects radio, and restores UI on session finish
        local startedCalls = {}
        local function startSpy(bpId, npcId, loop)
            startedCalls[#startedCalls + 1] = { bpId = bpId, npcId = npcId, loop = loop }
            return true, "started"
        end

        local fakePlayer = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isAttacking = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
        }
        local fakeBody = {
            isDead = function() return false end,
            getX = function() return 11 end,
            getY = function() return 10 end,
        }
        local visible = true
        local fakeView = {
            isVisible = function() return visible end,
            setVisible = function(_, v) visible = v == true end,
        }

        -- Radio rejected cleanly
        local okRadio, radioReason = Bridge.Perform("npc-1", fakeBody, {
            choreographyEvent = "social_kiss",
            choreographyContext = { affinity = 70 },
        }, { channelMedium = "radio", player = fakePlayer, view = fakeView, startChoreography = startSpy })
        T.equal(okRadio, false, "radio rejected by ConversationBridge")
        T.equal(radioReason, "no_physical_contact", "radio reason is no_physical_contact")
        T.equal(visible, true, "radio rejection keeps view visible")
        T.equal(#startedCalls, 0, "no Puppet Opera started on radio")

        -- In-person starts long kiss at affinity 70, hides view, and restores on finish
        local okInPerson, bpId = Bridge.Perform("npc-1", fakeBody, {
            choreographyEvent = "social_kiss",
            choreographyContext = { affinity = 70 },
        }, { channelMedium = "in_person", player = fakePlayer, view = fakeView, startChoreography = startSpy })
        T.equal(okInPerson, true, "in_person starts Puppet Opera")
        T.equal(bpId, "social.kiss_long_player_npc", "affinity 70 selects long kiss")
        T.equal(visible, false, "conversation view hidden during 2-actor kiss")
        T.equal(#startedCalls, 1, "startChoreography called once")

        Bridge.OnSessionFinished({ phase = "COMPLETED" })
        T.equal(visible, true, "conversation view restored when Puppet Opera completes")

        Bridge.Reset()
    end)
end)

T.finish()
