local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function stubEngineTimedActions()
    package.loaded["TimedActions/WalkToTimedAction"] = package.loaded["TimedActions/WalkToTimedAction"] or {}
    package.loaded["TimedActions/ISTimedActionQueue"] = package.loaded["TimedActions/ISTimedActionQueue"] or {}
    package.loaded["TimedActions/ISBaseTimedAction"] = package.loaded["TimedActions/ISBaseTimedAction"] or {}
    _G.ISBaseTimedAction = _G.ISBaseTimedAction or { derive = function(_, n) return { Type = n } end }
    _G.ISWalkToTimedAction = _G.ISWalkToTimedAction or {
        new = function(_, character, sq)
            return { Type = "ISWalkToTimedAction", character = character, location = sq, stop = function() end }
        end,
    }
    _G.ISTimedActionQueue = _G.ISTimedActionQueue or {
        getTimedActionQueue = function() return { queue = {} } end,
        clear = function() end,
        add = function() end,
    }
end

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
        T.equal(shortPick.blueprintId, "social.kiss_short", "46 -> short kiss")

        local normPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = 55 })
        T.truthy(normPick, "affinity 55 matches normal kiss")
        T.equal(normPick.blueprintId, "social.kiss", "55 -> normal kiss")

        local longPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = true, affinity = 75 })
        T.truthy(longPick, "affinity 75 matches long kiss")
        T.equal(longPick.blueprintId, "social.kiss_long", "75 -> long kiss")

        local npcPick = TriggerRegistry.PickBest("social_kiss", { hasPlayer = false, affinity = 55 })
        T.truthy(npcPick, "hasPlayer=false matches same actor-agnostic kiss")
        T.equal(npcPick.blueprintId, "social.kiss", "hasPlayer=false -> social.kiss")

        local hugPick = TriggerRegistry.PickBest("social_hug", { hasPlayer = true, affinity = 40 })
        T.truthy(hugPick, "affinity 40 matches hug")
        T.equal(hugPick.blueprintId, "social.hug", "40 -> social.hug")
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

        -- 1. SocialProvider gates hug & kiss on physicalContact (lover bond for kiss)
        local inPersonChoices = SocialProvider.collect({
            channelMedium = "in_person",
            activeHubID = "whats_up",
            actorConversationContext = {
                roles = { companion = true, owned = true, authorityEligible = true },
                relationship = { state = "friend", approval = 60, familiarity = 40 },
                bond = { class = "lover" },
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
            social = {
                relationships = {
                    ["player:tester:1"] = { approval = 72 },
                },
            },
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

        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Social/PNC_RelationshipService")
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
                        bond = { class = "lover", kind = "spouse" },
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

        -- In-person resolves approval=72 from view.spec.context -> social.kiss_long
        -- and passes through REAL Authority.HandleRequest("start", ...) with explicit actorBindings!
        local okStart, bpId = Bridge.Perform("npc-e2e-1", fakeBody, {
            choreographyEvent = "social_kiss",
        }, { channelMedium = "in_person", player = fakePlayer, view = fakeView })
        T.equal(okStart, true, "real Authority admitted conversation-triggered Puppet Opera: " .. tostring(bpId))
        T.equal(bpId, "social.kiss_long", "view.spec.context approval=72 selected long kiss")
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

    T.test("no_portrait_hijacking_core_and_social_reactions", function()
        T.addPackagePaths()
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
        require("PsychopatzCore/Definitions/Animations/CoreGestures")
        require("PsychopatzCore/Definitions/Animations/CoreEmotions")
        require("PNC/Definitions/Animations/SocialReactions")

        -- Every distinct Core portrait state must remain un-hijacked
        local expectedPortraits = {
            wavehi = "wavehi",
            wavebye = "wavebye",
            thumbsup = "thumbsup",
            thumbsdown = "thumbsdown",
            shrug = "shrug",
            yes = "yes",
            no = "no",
            yawn = "yawn",
            walk = "walk",
            salute = "salute",
            clap = "clap",
            insult = "insult",
            surrender = "surrender",
            stop = "stop",
            freeze = "freeze",
            thankyou = "thankyou",
            followme = "followme",
            comehere = "comehere",
            cry = "cry_quiet",
            cry_quiet = "cry_quiet",
            cry_sob = "cry_sob",
            cry_crouch = "cry_crouch",
            cry_kneel = "cry_kneel",
        }
        for alias, expectedState in pairs(expectedPortraits) do
            local p = Animations.ResolvePortrait(alias)
            T.truthy(p, "portrait resolves for " .. alias)
            T.equal(p.state, expectedState, "portrait state preserved for " .. alias)
        end

        -- And each enriched social reaction still resolves its verified PH live bump
        local expectedLiveBumps = {
            wavehi = "WaveHi",
            wavebye = "WaveHi",
            comehere = "WaveHi",
            followme = "WaveHi",
            yes = "Yes",
            thumbsup = "Yes",
            clap = "Yes",
            thankyou = "Yes",
            no = "No",
            thumbsdown = "No",
            stop = "No",
            insult = "No",
            shrug = "Shrug",
            salute = "SaluteCasual",
            surrender = "Surrender",
            freeze = "Spooked1",
            cry_quiet = "CryStandingQuiet",
            cry_sob = "CryStandingSob",
            cry_crouch = "CryCrouchHuddle",
            cry_kneel = "CryKneelCollapse",
        }
        for alias, expectedBump in pairs(expectedLiveBumps) do
            local live = Animations.ResolveLive(alias)
            T.truthy(live, "live resolves for " .. alias)
            T.equal(live.bump, expectedBump, "live bump resolved for " .. alias)
        end
    end)

    T.test("voluntary_escape_frame_zero_and_carry_preserved", function()
        T.addPackagePaths()
        stubEngineTimedActions()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local PlayerAnim = require("PNC/Choreography/PNC_Choreography_PlayerAnimationAdapter")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")
        local PlayerCtrl = PsychopatzCore.Animation.Player

        local clockMs = 10000
        local origTs = _G.getTimestampMs
        local origMillis = _G.getTimeInMillis
        _G.getTimestampMs = function() return clockMs end
        _G.getTimeInMillis = function() return clockMs end

        local pVars = {}
        local pMoving = false
        local pAiming = false
        local pBlock = false
        local fakePlayer = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isSeatedInVehicle = function() return false end,
            isHitReaction = function() return false end,
            isAiming = function() return pAiming end,
            isAttackStarted = function() return false end,
            isDoingAttack = function() return false end,
            isSprinting = function() return false end,
            isPlayerMoving = function() return pMoving end,
            isMoving = function() return pMoving end,
            getActionStateName = function() return pMoving and "movement" or "idle" end,
            isBlockMovement = function() return pBlock end,
            setBlockMovement = function(_, v) pBlock = v == true end,
            isIgnoreAutoVault = function() return false end,
            setIgnoreAutoVault = function() end,
            setMoving = function() end,
            setPath2 = function() end,
            setSprinting = function() end,
            setRunning = function() end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getVariableString = function(_, k) return tostring(pVars[k] or "") end,
            setVariable = function(_, k, v) pVars[k] = v end,
            clearVariable = function(_, k) pVars[k] = nil end,
        }
        local origResolve = PlayerCtrl.ResolveLocalPlayer
        PlayerCtrl.ResolveLocalPlayer = function() return fakePlayer end

        -- 1. Social kiss beat: movement BEFORE 250ms grace does NOT cancel
        local kissBeat = { id = "kiss", mode = "timed", durationMs = 2600 }
        local kissTrack = { route = "anim_vars", style = "social_kiss", role = "Initiator", phase = "kiss" }
        local okStart = PlayerAnim.Start("sess-vol-1", kissBeat, kissTrack)
        T.equal(okStart, true, "kiss player animation started")
        T.equal(pVars.PNC_AnimActive, true, "PNC_AnimActive set on start")

        pMoving = true
        clockMs = 10150 -- 150ms < 250ms grace
        local okGrace, stGrace = PlayerAnim.Observe("sess-vol-1")
        T.equal(okGrace, true, "movement during 250ms grace does not cancel")
        T.equal(stGrace, "playing", "still playing during grace")

        -- 2. Movement AFTER 250ms grace immediately clears AnimVars on frame 0
        clockMs = 10300 -- 300ms >= 250ms grace
        local okEsc, stEsc = PlayerAnim.Observe("sess-vol-1")
        T.equal(okEsc, false, "movement after 250ms cancels kiss")
        T.equal(stEsc, "player_voluntary_cancel", "returns player_voluntary_cancel")
        T.equal(pVars.PNC_AnimActive, nil, "frame-0 local AnimVars cleared immediately")

        -- Safe voluntary cancel restores hidden conversation view
        local visible = false
        Bridge.ActiveHandoff = {
            view = {
                setVisible = function(_, v) visible = v == true end,
            },
            actorID = "npc-1",
            startedAt = clockMs,
        }
        Bridge.OnSessionFinished({ phase = "aborted", stopReason = "player_voluntary_cancel" })
        T.equal(visible, true, "voluntary cancel restores hidden conversation view")

        -- 3. Aim at 0ms immediately breaks kiss on frame 0
        pMoving = false
        pAiming = true
        clockMs = 12000
        T.equal(PlayerAnim.Start("sess-vol-2", kissBeat, kissTrack), true, "kiss 2 started")
        local okAim, stAim = PlayerAnim.Observe("sess-vol-2")
        T.equal(okAim, false, "aiming at 0ms breaks kiss immediately")
        T.equal(stAim, "player_aiming", "returns player_aiming")
        T.equal(pVars.PNC_AnimActive, nil, "frame-0 AnimVars cleared on aim")

        -- 4. Carry beat (carry_*) is NOT cancelled by WASD movement even after 500ms
        pAiming = false
        pMoving = true
        clockMs = 14000
        local carryBeat = { id = "carry", mode = "locomotive", durationMs = 2000 }
        local carryTrack = { route = "anim_vars", style = "carry_fireman", role = "Carrier", phase = "carry" }
        T.equal(PlayerAnim.Start("sess-carry-1", carryBeat, carryTrack), true, "carry started")
        clockMs = 14600 -- 600ms > 250ms
        local okCarry, stCarry = PlayerAnim.Observe("sess-carry-1")
        T.equal(okCarry, true, "WASD movement must NOT cancel carry_*")
        T.equal(stCarry, "playing", "carry_* keeps playing while walking")
        PlayerAnim.Clear("sess-carry-1")

        PlayerCtrl.ResolveLocalPlayer = origResolve
        _G.getTimestampMs = origTs
        _G.getTimeInMillis = origMillis
        Bridge.Reset()
    end)

    T.test("enemy_proximity_and_danger_guard_teardown", function()
        T.addPackagePaths()
        stubEngineTimedActions()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local Registry = require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Social/PNC_RelationshipService")
        local PerceptionCache = require("PsychopatzCore/World/PsychopatzPerceptionCache")
        local DangerGuard = require("PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard")
        require("PNC/Core/Pathing/PNC_PathService")
        require("PNC/Core/Choreography/PNC_Choreography")
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Opera = PNC.Choreography
        local Authority = require("PNC/Choreography/PNC_Choreography_Authority")
        local Client = require("PNC/Choreography/PNC_Choreography_Client")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")

        PerceptionCache.Reset()
        DangerGuard.ResetForTests()
        Client.RegisterDangerGuardSurface()

        local wallBlocked = true
        local playerRoom = { name = "bedroom" }
        local pSq = {
            getRoom = function() return playerRoom end,
            isSomethingTo = function() return wallBlocked end,
        }
        local zSq = { getRoom = function() return nil end }

        local pVars = {}
        local fakePlayer = {
            getUsername = function() return "tester" end,
            getOnlineID = function() return 1 end,
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isAttacking = function() return false end,
            getX = function() return 20.0 end,
            getY = function() return 20.0 end,
            getZ = function() return 0 end,
            getSquare = function() return pSq end,
            getForwardDirection = function() return { getX = function() return 1 end, getY = function() return 0 end } end,
            getVariableString = function(_, k) return tostring(pVars[k] or "") end,
            setVariable = function(_, k, v) pVars[k] = v end,
            clearVariable = function(_, k) pVars[k] = nil end,
        }

        local npcVars = {}
        local npcUseless = true
        local npcCollidable = false
        local npcRecord = {
            id = "npc-dg-1",
            alive = true,
            presenceState = "live",
            social = { relationships = { ["player:tester:1"] = { approval = 70 } } },
            runtime = {},
        }
        local fakeNPC = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isSeatedInVehicle = function() return false end,
            getActionStateName = function() return "idle" end,
            getX = function() return 20.8 end,
            getY = function() return 20.0 end,
            getZ = function() return 0 end,
            getModData = function() return { PNC_Owner = "ProjectHoomans" } end,
            getVariableString = function(_, k) return tostring(npcVars[k] or "") end,
            setVariable = function(_, k, v) npcVars[k] = v end,
            clearVariable = function(_, k) npcVars[k] = nil end,
            setUseless = function(_, v) npcUseless = v == true end,
            setCollidable = function(_, v) npcCollidable = v == true end,
            setSolid = function() end,
            setAvoidDamage = function() end,
        }
        Registry.Data = Registry.Data or {}
        Registry.LiveByID = Registry.LiveByID or {}
        Registry.Loaded = true
        Registry.Data["npc-dg-1"] = npcRecord
        Registry.LiveByID["npc-dg-1"] = fakeNPC

        local zDist = 3.0
        local fakeZombie = {
            isDead = function() return false end,
            getX = function() return 20.0 + zDist end,
            getY = function() return 20.0 end,
            getZ = function() return 0 end,
            getSquare = function() return zSq end,
            getTarget = function() return fakePlayer end,
            getModData = function() return {} end,
        }
        PerceptionCache.RegisterCandidateProvider("test_dg_zombies", function(_, _, _, out)
            out[1] = fakeZombie
            return out
        end, 999)

        local origGetPlayer = _G.getSpecificPlayer
        local origGetCell = _G.getCell
        local origMoveGetPlayer = Opera.PlayerMovement and Opera.PlayerMovement.GetPlayer
        _G.getSpecificPlayer = function() return fakePlayer end
        _G.getCell = function()
            return { getGridSquare = function() return pSq end }
        end
        if Opera.PlayerMovement then
            Opera.PlayerMovement.GetPlayer = function() return fakePlayer end
        end

        local visible = true
        local closedOnDanger = false
        local closeSuppressResume = false
        local fakeView = {
            spec = { npcID = "npc-dg-1", context = { conversationMode = "in_person", actorConversationContext = { relationship = { approval = 70 }, bond = { class = "lover", kind = "spouse" } } } },
            isVisible = function() return visible end,
            setVisible = function(_, v) visible = v == true end,
            closeImmediate = function(_, _, opts)
                visible = false
                closedOnDanger = true
                closeSuppressResume = type(opts) == "table" and opts.suppressResume == true
            end,
        }

        -- Start active kiss session from open conversation view
        local okStart = Bridge.Perform("npc-dg-1", fakeNPC, { choreographyEvent = "social_kiss" }, {
            channelMedium = "in_person", player = fakePlayer, view = fakeView,
        })
        T.equal(okStart, true, "kiss session started for DangerGuard test")
        T.equal(visible, false, "view hidden during kiss")
        pVars.PNC_AnimActive = true
        npcVars.PNC_AnimActive = true

        -- 1. Indoor wall-blocked zombie at 3.0 tiles must NOT false-trigger
        wallBlocked = true
        DangerGuard.Update(50000, true)
        T.truthy(Client.GetSnapshot() and Client.GetSnapshot().phase ~= "aborted", "wall-blocked indoor zombie does not abort kiss")
        T.equal(closedOnDanger, false, "view not closed on wall-blocked threat")

        -- 2. Open-room zombie within 4.5 tiles triggers immediate teardown & closes view
        wallBlocked = false
        DangerGuard.Update(50500, true)
        T.equal(Client.GetSnapshot().phase, "aborted", "approaching zombie within 4.5t aborts kiss")
        T.equal(pVars.PNC_AnimActive, nil, "player AnimVars cleared on DangerGuard teardown")
        T.equal(npcVars.PNC_AnimActive, nil, "NPC AnimVars cleared on DangerGuard teardown")
        T.equal(npcUseless, false, "NPC setUseless(false) restored")
        T.equal(npcCollidable, true, "NPC setCollidable(true) restored")
        T.equal(closedOnDanger, true, "hidden conversation view closed on danger")
        T.equal(closeSuppressResume, true, "suppressResume=true passed on danger close")
        T.equal(visible, false, "conversation view NOT re-opened during danger")

        -- 3. OnPlayerDamaged triggers immediate teardown too
        visible = true
        closedOnDanger = false
        T.equal(Bridge.Perform("npc-dg-1", fakeNPC, { choreographyEvent = "social_kiss" }, {
            channelMedium = "in_person", player = fakePlayer, view = fakeView,
        }), true, "kiss 2 started for OnPlayerDamaged test")
        DangerGuard.OnPlayerDamaged(fakePlayer)
        T.equal(Client.GetSnapshot().phase, "aborted", "OnPlayerDamaged aborts kiss")
        T.equal(closedOnDanger, true, "OnPlayerDamaged closes hidden conversation view")

        -- 4. Carry session is NOT guarded by choreography_session surface
        Client.State.snapshot = {
            sessionId = "sess-carry-dg",
            blueprintId = "rescue.carry_incapacitated_npc",
            phase = "playing",
        }
        T.equal(DangerGuard.HasOpenGuardedSurface(), false, "carry_* session not auto-dropped on proximity alone")

        -- Cleanup
        PerceptionCache.UnregisterCandidateProvider("test_dg_zombies")
        PerceptionCache.Reset()
        DangerGuard.ResetForTests()
        Bridge.Reset()
        Client.Reset()
        if Authority.Reset then Authority.Reset() end
        Registry.Data["npc-dg-1"] = nil
        Registry.LiveByID["npc-dg-1"] = nil
        _G.getSpecificPlayer = origGetPlayer
        _G.getCell = origGetCell
        if Opera.PlayerMovement and origMoveGetPlayer then
            Opera.PlayerMovement.GetPlayer = origMoveGetPlayer
        end
    end)

    T.test("npc_damage_bite_incapacitation_and_unsafe_state_abort", function()
        T.addPackagePaths()
        stubEngineTimedActions()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local Registry = require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Social/PNC_RelationshipService")
        require("PNC/Core/Pathing/PNC_PathService")
        require("PNC/Core/Choreography/PNC_Choreography")
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Opera = PNC.Choreography
        local Authority = require("PNC/Choreography/PNC_Choreography_Authority")

        -- O(1) miss when NPC is not in any session
        T.equal(Authority.InterruptActor("npc-missing-999", "npc_damaged"), false, "O(1) miss returns false")

        local npcState = "idle"
        local npcVars = {}
        local npcUseless = true
        local npcCollidable = false
        local npcRecord = {
            id = "npc-safe-1",
            alive = true,
            presenceState = "live",
            social = { relationships = { ["player:tester-d:2"] = { approval = 60, bond = { class = "lover", kind = "spouse" } } } },
            health = { state = "normal", recentDamageUntil = 0 },
            runtime = {},
        }
        local fakeNPC = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isSeatedInVehicle = function() return false end,
            getActionStateName = function() return npcState end,
            getX = function() return 30.8 end,
            getY = function() return 30.0 end,
            getZ = function() return 0 end,
            getModData = function() return {} end,
            getVariableString = function(_, k) return tostring(npcVars[k] or "") end,
            setVariable = function(_, k, v) npcVars[k] = v end,
            clearVariable = function(_, k) npcVars[k] = nil end,
            setUseless = function(_, v) npcUseless = v == true end,
            setCollidable = function(_, v) npcCollidable = v == true end,
            setSolid = function() end,
            setAvoidDamage = function() end,
        }
        local fakePlayer = {
            getUsername = function() return "tester-d" end,
            getOnlineID = function() return 2 end,
            isDead = function() return false end,
            getVehicle = function() return nil end,
            getX = function() return 30.0 end,
            getY = function() return 30.0 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return { getX = function() return 1 end, getY = function() return 0 end } end,
        }
        Registry.Data = Registry.Data or {}
        Registry.LiveByID = Registry.LiveByID or {}
        Registry.Loaded = true
        Registry.Data["npc-safe-1"] = npcRecord
        Registry.LiveByID["npc-safe-1"] = fakeNPC

        local okStart, session = Authority.HandleRequest(fakePlayer, {
            action = "start",
            blueprintId = "social.kiss",
            npcID = "npc-safe-1",
            gameplayOwned = true,
            bondClass = "lover",
        })
        T.equal(okStart, true, "kiss started for safety checks")
        local npcActor = session.actors.actor_2
        Opera.NPCMovement.Release(session, npcActor)
        npcRecord.runtime.moveIntent = nil
        session.phase = Opera.Phases.PLAYING
        npcActor.movementOwned = false
        npcActor.arrived = true
        npcActor.animationOwned = true
        -- Simulate npcAnimation.IsOwned == true while NPC enters staggerback
        local origIsOwned = Opera.NPCAnimation.IsOwned
        Opera.NPCAnimation.IsOwned = function() return true end

        npcState = "staggerback"
        local okStag, stagReason = Authority.Internal.activeSafety(session, 5000)
        T.equal(okStag, false, "staggerback aborts even when npcAnimation.IsOwned == true")
        T.truthy(string.find(tostring(stagReason), "npc_action_state_interrupted", 1, true), "staggerback reason reported: " .. tostring(stagReason))

        -- Reset state, test health.state = incapacitated
        npcState = "idle"
        npcRecord.health.state = "incapacitated"
        local okIncap, incapReason = Authority.Internal.activeSafety(session, 5000)
        T.equal(okIncap, false, "incapacitated health state aborts social session")
        T.truthy(string.find(tostring(incapReason), "npc_incapacitated", 1, true), "incapacitated reason reported")

        -- Reset health, test recentDamageUntil
        npcRecord.health.state = "normal"
        npcRecord.health.recentDamageUntil = 9000
        local okDmg, dmgReason = Authority.Internal.activeSafety(session, 5000)
        T.equal(okDmg, false, "recentDamageUntil aborts social session")
        T.truthy(string.find(tostring(dmgReason), "npc_recent_damage", 1, true), "recent damage reason reported")

        -- Immediate O(1) Authority.InterruptActor("npc-safe-1", "npc_bitten") aborts & cleans up
        npcVars.PNC_AnimActive = true
        Opera.NPCAnimation.IsOwned = origIsOwned
        local interrupted = Authority.InterruptActor("npc-safe-1", "npc_bitten")
        T.equal(interrupted, true, "Authority.InterruptActor aborts active session")
        T.equal(session.closed, true, "session marked closed")
        T.equal(session.phase, Opera.Phases.ABORTED, "session phase is aborted")
        T.equal(npcRecord.runtime.choreographyLease, nil, "NPC choreographyLease cleared")
        T.equal(npcVars.PNC_AnimActive, nil, "NPC AnimVars cleared on abort")
        T.equal(npcUseless, false, "NPC setUseless(false) restored on abort")
        T.equal(npcCollidable, true, "NPC setCollidable(true) restored on abort")

        if Authority.Reset then Authority.Reset() end
        Registry.Data["npc-safe-1"] = nil
        Registry.LiveByID["npc-safe-1"] = nil
    end)

    T.test("server_admission_mp_trust_gate_and_handoff_timeout", function()
        T.addPackagePaths()
        stubEngineTimedActions()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        local Registry = require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Social/PNC_RelationshipService")
        require("PNC/Core/Pathing/PNC_PathService")
        require("PNC/Core/Choreography/PNC_Choreography")
        require("PNC/Core/Choreography/PNC_Choreography_Blueprints")
        local Authority = require("PNC/Choreography/PNC_Choreography_Authority")
        local Client = require("PNC/Choreography/PNC_Choreography_Client")
        local Bridge = require("PNC/Choreography/PNC_Choreography_ConversationBridge")

        local npcRecord = {
            id = "npc-gate-1",
            alive = true,
            presenceState = "live",
            social = { relationships = { ["player:non_debug_client:3"] = { approval = 40 } } },
            runtime = {},
        }
        local fakeNPC = {
            isDead = function() return false end,
            getVehicle = function() return nil end,
            isSeatedInVehicle = function() return false end,
            getActionStateName = function() return "idle" end,
            getX = function() return 40.8 end,
            getY = function() return 40.0 end,
            getZ = function() return 0 end,
            getModData = function() return {} end,
            setUseless = function() end,
            setCollidable = function() end,
            setSolid = function() end,
            setAvoidDamage = function() end,
        }
        local fakePlayer = {
            getUsername = function() return "non_debug_client" end,
            getOnlineID = function() return 3 end,
            isDead = function() return false end,
            getVehicle = function() return nil end,
            getX = function() return 40.0 end,
            getY = function() return 40.0 end,
            getZ = function() return 0 end,
            getForwardDirection = function() return { getX = function() return 1 end, getY = function() return 0 end } end,
        }
        Registry.Data = Registry.Data or {}
        Registry.LiveByID = Registry.LiveByID or {}
        Registry.Loaded = true
        Registry.Data["npc-gate-1"] = npcRecord
        Registry.LiveByID["npc-gate-1"] = fakeNPC

        -- Ensure non-debug client
        local origDebugAllowed = Authority.Internal.debugAllowed
        Authority.Internal.debugAllowed = function() return false end

        -- 1. Reject NPC-only rescue.carry_incapacitated_npc from non-debug client
        local okCarry, carryReason = Authority.HandleRequest(fakePlayer, {
            action = "start",
            blueprintId = "rescue.carry_incapacitated_npc",
            npcID = "npc-gate-1",
            gameplayOwned = true,
        })
        T.equal(okCarry, false, "non-debug client cannot launch NPC-only carry blueprint")
        T.equal(carryReason, "debug_not_authorized", "rejected with debug_not_authorized")

        -- 2. Reject social.kiss_long when server approval (40) < minAffinity (65)
        local okLow, lowReason = Authority.HandleRequest(fakePlayer, {
            action = "start",
            blueprintId = "social.kiss_long",
            npcID = "npc-gate-1",
            gameplayOwned = true,
        })
        T.equal(okLow, false, "approval 40 rejected for social.kiss_long (minAffinity=65)")
        T.equal(lowReason, "debug_not_authorized", "low approval rejected server-side")

        -- 3. Admit when server approval (70) >= 65 AND verify single-NPC npcID fallback without args.actors!
        npcRecord.social.relationships["player:non_debug_client:3"].approval = 70
        local okHigh, session = Authority.HandleRequest(fakePlayer, {
            action = "start",
            blueprintId = "social.kiss_long",
            npcID = "npc-gate-1",
            gameplayOwned = true,
        })
        T.equal(okHigh, true, "approval 70 admitted with single-NPC npcID fallback")
        T.truthy(session and session.sessionId, "session created via single-NPC fallback")
        Authority.AbortSession(session, "user_stop")

        -- 4. CheckHandoffTimeout via Client.Pump() restores stranded hidden conversation view
        local visible = false
        local clockMs = 1000
        local origTs = _G.getTimestampMs
        local origMillis = _G.getTimeInMillis
        _G.getTimestampMs = function() return clockMs end
        _G.getTimeInMillis = function() return clockMs end
        Bridge.ActiveHandoff = {
            view = { setVisible = function(_, v) visible = v == true end },
            actorID = "npc-gate-1",
            startedAt = 1000,
        }
        clockMs = 1000 + Bridge.HANDOFF_MAX_MS + 100
        Client.Pump()
        T.equal(visible, true, "CheckHandoffTimeout via Client.Pump restored stranded view")
        T.equal(Bridge.ActiveHandoff, nil, "ActiveHandoff cleared on timeout")

        -- Cleanup
        _G.getTimestampMs = origTs
        _G.getTimeInMillis = origMillis
        Authority.Internal.debugAllowed = origDebugAllowed
        Bridge.Reset()
        Client.Reset()
        if Authority.Reset then Authority.Reset() end
        Registry.Data["npc-gate-1"] = nil
        Registry.LiveByID["npc-gate-1"] = nil
    end)
end)

T.finish()
