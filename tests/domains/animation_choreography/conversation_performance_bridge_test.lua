local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("animation_choreography.conversation_performance_bridge", function()
    T.test("trigger_registry_fail_closed_and_affinity_selection", function()
        T.addPackagePaths()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Pathing/PNC_PathService")
        require("PNC/Core/Choreography/PNC_Choreography")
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

        -- Fail-closed: missing affinity must NEVER satisfy minAffinity
        local nilPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = nil })
        T.equal(nilPick, nil, "nil affinity fails closed on minAffinity filter")

        local lowPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = 20 })
        T.equal(lowPick, nil, "low affinity 20 rejected")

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

    T.test("self_registering_presentation_animations_and_scenes", function()
        T.addPackagePaths()
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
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
            T.truthy(Scenes.Get(def.sceneId), "AnimationScene auto-registered for " .. keys[i] .. " -> " .. tostring(def.sceneId))
        end

        -- Paired entries also self-registered in Core Performance.Animations
        local kissPair = Animations.ResolveChoreography("kiss")
        T.truthy(kissPair, "kiss paired entry registered in Core Animations")
        T.equal(kissPair.event, "social_kiss", "kiss -> social_kiss")
        local hugPair = Animations.ResolveChoreography("hug")
        T.truthy(hugPair, "hug paired entry registered in Core Animations")
        T.equal(hugPair.event, "social_hug", "hug -> social_hug")
    end)

    T.test("real_authority_e2e_conversation_bridge_and_lease_suspension", function()
        T.addPackagePaths()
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

        -- 2. REAL Authority + Client.Start + NPCOverride E2E (zero startSpy!)
        package.loaded["TimedActions/WalkToTimedAction"] = package.loaded["TimedActions/WalkToTimedAction"] or {}
        package.loaded["TimedActions/ISTimedActionQueue"] = package.loaded["TimedActions/ISTimedActionQueue"] or {}
        package.loaded["TimedActions/ISBaseTimedAction"] = package.loaded["TimedActions/ISBaseTimedAction"] or {}
        _G.ISBaseTimedAction = _G.ISBaseTimedAction or { derive = function(_, n) return { Type = n } end }
        _G.ISTimedActionQueue = _G.ISTimedActionQueue or {
            getTimedActionQueue = function() return { queue = {} } end,
            clear = function() end,
        }
        local npcRecord = {
            id = "npc-e2e-1",
            alive = true,
            presenceState = "live",
            runtime = {
                -- Active conversationLease simulates launching Kiss/Hug mid-conversation!
                conversationLease = { token = "conv-tok-1", active = true, expiresAt = 999999 },
            },
        }
        local npcVars = {}
        local fakeBody = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isSeatedInVehicle = function() return false end,
            getActionStateName = function() return "idle" end,
            getX = function() return 10.8 end,
            getY = function() return 10.0 end,
            getZ = function() return 0 end,
            getModData = function() return {} end,
            getVariableString = function(_, k) return tostring(npcVars[k] or "") end,
            setVariable = function(_, k, v) npcVars[k] = v end,
            clearVariable = function(_, k) npcVars[k] = nil end,
            setUseless = function() end,
            setAvoidDamage = function() end,
        }
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local Registry = require("PNC/Core/Registry/PNC_Registry")
        Registry.Data = Registry.Data or {}
        Registry.LiveByID = Registry.LiveByID or {}
        Registry.Loaded = true
        Registry.Data["npc-e2e-1"] = npcRecord
        Registry.LiveByID["npc-e2e-1"] = fakeBody
        require("PNC/Core/Pathing/PNC_PathService")
        require("PNC/Core/Choreography/PNC_Choreography")
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Opera = PNC.Choreography
        local Authority = require("PNC/Choreography/PNC_Choreography_Authority")
        local Client = require("PNC/Choreography/PNC_Choreography_Client")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")

        local fakePlayer = {
            getUsername = function() return "tester" end,
            getOnlineID = function() return 1 end,
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isAttacking = function() return false end,
            getX = function() return 10.0 end,
            getY = function() return 10.0 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return { getX = function() return 1 end, getY = function() return 0 end } end,
            getVariableString = function() return "" end,
            setVariable = function() end,
            clearVariable = function() end,
        }

        local origGetPlayer = _G.getSpecificPlayer
        local origMoveGetPlayer = Opera.PlayerMovement and Opera.PlayerMovement.GetPlayer
        _G.getSpecificPlayer = function() return fakePlayer end
        if Opera.PlayerMovement then
            Opera.PlayerMovement.GetPlayer = function() return fakePlayer end
        end

        local visible = true
        local fakeView = {
            spec = {
                npcID = "npc-e2e-1",
                context = {
                    conversationMode = "in_person",
                    actorConversationContext = {
                        relationship = { approval = 72 },
                    },
                },
            },
            isVisible = function() return visible end,
            setVisible = function(_, v) visible = v == true end,
        }

        -- Radio rejected cleanly
        local okRadio, radioReason = Bridge.Perform("npc-e2e-1", fakeBody, {
            choreographyEvent = "social_kiss",
        }, { channelMedium = "radio", player = fakePlayer, view = fakeView })
        T.equal(okRadio, false, "radio rejected by ConversationBridge")
        T.equal(radioReason, "no_physical_contact", "radio reason is no_physical_contact")
        T.equal(visible, true, "radio rejection keeps view visible")

        -- In-person resolves approval=72 from view.spec.context -> social.kiss_long_player_npc
        -- and passes through REAL Authority.HandleRequest("start", ...) with explicit actorBindings!
        local okStart, bpId = Bridge.Perform("npc-e2e-1", fakeBody, {
            choreographyEvent = "social_kiss",
        }, { channelMedium = "in_person", player = fakePlayer, view = fakeView })
        T.equal(okStart, true, "real Authority admitted conversation-triggered Puppet Opera: " .. tostring(bpId))
        T.equal(bpId, "social.kiss_long_player_npc", "view.spec.context approval=72 selected long kiss")
        T.equal(visible, false, "conversation view hidden during active 2-actor kiss")
        T.truthy(Client.GetSnapshot() and Client.GetSnapshot().sessionId, "real Authority created active session")

        -- Stopping session restores hidden conversation UI via Transport -> ConversationBridge.OnSessionFinished
        Client.Stop()
        T.equal(visible, true, "conversation view restored when Puppet Opera stopped/completed")

        -- Cleanup
        Bridge.Reset()
        Client.Reset()
        if Authority.Reset then Authority.Reset() end
        Registry.Data["npc-e2e-1"] = nil
        Registry.LiveByID["npc-e2e-1"] = nil
        _G.getSpecificPlayer = origGetPlayer
        if Opera.PlayerMovement and origMoveGetPlayer then
            Opera.PlayerMovement.GetPlayer = origMoveGetPlayer
        end
    end)
end)

T.finish()
