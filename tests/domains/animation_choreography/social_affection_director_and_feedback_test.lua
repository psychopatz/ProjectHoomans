local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function installMinimalISUIStubs()
    local base = _G.ISPanel
    if type(base) ~= "table" then
        base = {}
        base.__index = base
        function base:derive(name)
            local cls = {}
            cls.__index = cls
            setmetatable(cls, { __index = self })
            cls.Type = name
            return cls
        end
        function base:new(x, y, w, h)
            local o = { x = x or 0, y = y or 0, width = w or 100, height = h or 40, children = {} }
            setmetatable(o, { __index = self })
            return o
        end
        _G.ISPanel = base
    end
    _G.ISResizableButton = _G.ISResizableButton or base:derive("ISResizableButton")
    table.insert(package.loaders, 1, function(modName)
        if type(modName) == "string" and modName:sub(1, 5) == "ISUI/" then
            local clsName = modName:match("ISUI/([^/]+)$") or "ISPanel"
            return function()
                _G[clsName] = _G[clsName] or base:derive(clsName)
                return _G[clsName]
            end
        end
    end)
end

T.suite("animation_choreography.social_affection_director_and_feedback", function()
    T.test("mom_dad_autonomous_kiss_feedback_memory_afterglow_and_sibling_witness", function()
        T.addPackagePaths()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Core/Relationships/PNC_RelationshipTypes")
        require("PNC/Core/Relationships/PNC_RelationshipStates")
        require("PNC/Core/Relationships/PNC_RelationshipMath")
        require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Social/PNC_RelationshipService")
        local Feedback = require("PNC/Choreography/PNC_Choreography_SocialFeedback")
        local Autonomous = require("PNC/Choreography/PNC_Choreography_SocialAutonomous")
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local ConvoHooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")

        Feedback.Reset()
        Cadence.Reset()
        Feeling.Reset()

        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.Loaded = true
        PNC.Registry.Data["sa3_mom"] = { id = "sa3_mom", alive = true, female = true, age = 48, x = 10, y = 10, z = 0, identity = { female = true, age = 48 }, social = { relationships = {}, memoryBank = {} } }
        PNC.Registry.Data["sa3_dad"] = { id = "sa3_dad", alive = true, female = false, age = 50, x = 11, y = 10, z = 0, identity = { female = false, age = 50 }, social = { relationships = {}, memoryBank = {} } }
        PNC.Registry.Data["sa3_sis"] = { id = "sa3_sis", alive = true, female = true, age = 22, x = 12, y = 11, z = 0, identity = { female = true, age = 22 }, social = { relationships = {}, memoryBank = {} } }

        -- Seed Mom <-> Dad as spouse, Sis <-> Mom as family
        PNC.Relationships.SeedReciprocalBond("sa3_mom", "sa3_dad", "spouse", { skipAgeCheck = true, worldAgeHours = 2.0 })
        PNC.Relationships.SeedReciprocalBond("sa3_mom", "sa3_sis", "daughter", { reciprocalKind = "mother", skipAgeCheck = true, worldAgeHours = 2.0 })

        -- 1. Autonomous Mom <-> Dad kiss starts via StartAutonomousSocialAct
        local startedArgs = nil
        local okStart, _, pickedBp = Feedback.StartAutonomousSocialAct("social_kiss", "sa3_mom", "sa3_dad", {
            now = 50000,
            worldAgeHours = 5.0,
            indoors = true,
            startAutonomous = function(args)
                startedArgs = args
                return true, "auton_session_1"
            end,
        })
        T.equal(okStart, true, "Mom <-> Dad autonomous kiss accepted")
        T.truthy(startedArgs ~= nil and startedArgs.actors.actor_1 == "sa3_mom" and startedArgs.actors.actor_2 == "sa3_dad",
            "Autonomous session binds Mom & Dad")
        T.truthy(pickedBp == "social.kiss_long" or pickedBp == "social.kiss", "Indoors high-bond spouse picks kiss/kiss_long")

        -- Mom <-> Sis romantic kiss redirects to forehead kiss (never romantic kiss)
        local okFam, _, famBp = Feedback.StartAutonomousSocialAct("social_kiss", "sa3_mom", "sa3_sis", {
            now = 51000,
            worldAgeHours = 5.0,
            startAutonomous = function() return true, "auton_session_2" end,
        })
        T.equal(okFam, true, "Mom <-> Sis kiss safely redirects to forehead kiss")
        T.equal(famBp, "social.kiss_forehead", "Family redirect blueprint is social.kiss_forehead")

        -- 2. COMPLETED session fires afterglow + Feeling + sibling witness banter
        local spoken = {}
        local fakeTransport = {
            Deliver = function(rec, _now, payload)
                spoken[#spoken + 1] = { actor = rec.id, eventType = payload.eventType, text = payload.text }
                return 1
            end,
        }
        local fakeSession = {
            sessionId = "auton_session_1",
            blueprintId = "social.kiss",
            actors = {
                actor_1 = { kind = "nearby_live_npc", npcID = "sa3_mom", record = PNC.Registry.Data["sa3_mom"] },
                actor_2 = { kind = "nearby_live_npc", npcID = "sa3_dad", record = PNC.Registry.Data["sa3_dad"] },
            },
        }
        local okFb, statusFb, details = Feedback.HandleSessionClosed(fakeSession, "completed", "completed", nil, {
            now = 55000,
            worldAgeHours = 5.1,
            transport = fakeTransport,
            witnessCandidates = { PNC.Registry.Data["sa3_sis"] },
            forceWitness = true,
        })
        T.equal(okFb, true, "Completed social feedback handled")
        T.equal(statusFb, "completed", "Feedback status is completed")
        T.equal(details.cadenceStage, "genuine", "First kiss is genuine")
        T.equal(details.memoryCommitted, true, "Real ApplyEventMutation committed canonical relationship memory")
        local momRelAfter = PNC.Relationships.Get("sa3_mom", "npc:sa3_dad")
        T.truthy(momRelAfter and type(momRelAfter.memories) == "table" and #momRelAfter.memories >= 1,
            "Real relationship.memories contains persisted affection_kiss memory")
        T.truthy(type(details.afterglowLine) == "string" and details.afterglowLine ~= "", "Afterglow line spoken")
        T.equal(details.witnessTriggered, true, "Sibling witness banter triggered")
        T.equal(details.witnessId, "sa3_sis", "Sister reacted as witness")
        T.truthy(#spoken >= 2, "Both afterglow and witness banter delivered via SpeechTransport")

        -- SP single story router handles autonomous npc:* target cleanly
        local routedAuton = false
        local okRouteAuton = Autonomous.RouteStorySocialAction("social_hug", "sa3_mom", "npc:sa3_dad", { worldAgeHours = 5.5 }, {
            autonomous = true,
            bypassCooldown = true,
            startAutonomous = function() routedAuton = true; return true, "auton_2" end,
        })
        T.equal(okRouteAuton, true, "SP single story router executes autonomous npc:* action")
        T.equal(routedAuton, true, "Autonomous action routed to StartAutonomousSocialAct")

        local momFeeling = Feeling.Resolve(PNC.Registry.Data["sa3_mom"], {
            actorID = "sa3_mom",
            targetKey = "npc:sa3_dad",
            worldAgeHours = 5.1,
        }, { worldAgeHours = 5.1 })
        T.equal(momFeeling and momFeeling.feeling, "flirty", "Completed kiss sets flirty feeling on Mom")

        -- 3. Player relief + ConvoHooks memory callback on Player <-> NPC comfort hug
        local stress, panic, unhappy = 0.50, 40, 30
        local fakePlayer = {
            getUsername = function() return "patz" end,
            getOnlineID = function() return 1 end,
            getStats = function()
                return {
                    getStress = function() return stress end,
                    setStress = function(_, v) stress = v end,
                    getPanic = function() return panic end,
                    setPanic = function(_, v) panic = v end,
                }
            end,
            getBodyDamage = function()
                return {
                    getUnhappynessLevel = function() return unhappy end,
                    setUnhappynessLevel = function(_, v) unhappy = v end,
                }
            end,
        }
        local pHugSession = {
            sessionId = "player_hug_1",
            blueprintId = "social.hug",
            ownerPlayer = fakePlayer,
            actors = {
                actor_1 = { kind = "local_player" },
                actor_2 = { kind = "nearby_live_npc", npcID = "sa3_mom", record = PNC.Registry.Data["sa3_mom"] },
            },
        }
        local okPHug = Feedback.HandleSessionClosed(pHugSession, "completed", "completed", nil, {
            now = 60000,
            worldAgeHours = 6.0,
            transport = fakeTransport,
            witnessCandidates = {},
        })
        T.equal(okPHug, true, "Player hug feedback handled")
        T.truthy(stress < 0.50 and panic < 40 and unhappy < 30, "Genuine player hug grants bounded survival relief")

        -- ConvoHooks recalls affection_comfort memory
        PNC.Registry.Data["sa3_mom"].social.memoryBank = PNC.Registry.Data["sa3_mom"].social.memoryBank or {}
        PNC.Registry.Data["sa3_mom"].social.memoryBank[#PNC.Registry.Data["sa3_mom"].social.memoryBank + 1] = {
            eventType = "affection_hug",
            targetKey = "player:patz",
            timeLabel = "earlier",
        }
        local hooks = ConvoHooks.Select(PNC.Registry.Data["sa3_mom"], { playerKey = "player:patz" }, { playerKey = "player:patz" })
        T.truthy(#hooks >= 1 and hooks[1].memoryKind == "affection_comfort", "ConvoHooks recalls affection_hug as affection_comfort")
    end)

    T.test("all_5_cancel_abort_buckets_emit_grounded_dialogue", function()
        T.addPackagePaths()
        local Feedback = require("PNC/Choreography/PNC_Choreography_SocialFeedback")
        Feedback.Reset()

        local npc = { id = "sa3_cancel_npc", alive = true, social = { relationships = {} } }
        local delivered = {}
        local fakeTransport = {
            Deliver = function(_rec, _now, payload)
                delivered[#delivered + 1] = payload
                return 1
            end,
        }
        local cases = {
            { raw = "player_voluntary_cancel", expected = "voluntary_cancel" },
            { raw = "player_aiming", expected = "weapon_drawn" },
            { raw = "npc_in_combat", expected = "danger_combat" },
            { raw = "blocked_space", expected = "cramped_blocked" },
            { raw = "npc_seated", expected = "distracted_busy" },
        }
        for i, c in ipairs(cases) do
            local ok, status, det = Feedback.HandleSessionClosed({
                sessionId = "cancel_" .. tostring(i),
                blueprintId = "social.hug",
                actors = { actor_2 = { kind = "nearby_live_npc", npcID = npc.id, record = npc } },
            }, "aborted", c.raw, c.raw, {
                now = 70000 + i * 1000,
                transport = fakeTransport,
            })
            T.equal(ok, true, "Abort handled for " .. c.raw)
            T.equal(status, "aborted", "Status is aborted for " .. c.raw)
            T.equal(det.cancelBucket, c.expected, c.raw .. " classifies to " .. c.expected)
            T.truthy(type(det.cancelLine) == "string" and det.cancelLine ~= "", "Cancel line spoken for " .. c.expected)
        end
        T.equal(#delivered, 5, "All 5 cancel buckets delivered via SpeechTransport")
    end)

    T.test("npc_to_player_overhead_offer_reunion_walkaway_and_prompt_kind_icons", function()
        T.addPackagePaths()
        installMinimalISUIStubs()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
        local CoPresence = PNC.CoPresenceService
        local Surface = require("PNC/ConvoEngine/CombatResponseSurface")
        local Indicator = require("PNC/UI/Nameplates/PNC_NameplateDialoguePromptIndicator")
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        require("PNC/Definitions/Social/SocialAffectionInteractions")

        Cadence.Reset()
        Surface.ResetRuntime()
        CoPresence._activePlayerAffectionOffer = nil
        CoPresence._playerAffectionOfferCooldownUntil = {}
        CoPresence._lastSeenNearPlayerHour = { sa3_spouse = 10.0 }

        local spouseRec = {
            id = "sa3_spouse",
            alive = true,
            x = 10,
            y = 10,
            z = 0,
            social = {
                relationships = {
                    ["player:local"] = { approval = 90, state = "friend", bond = { class = "lover", kind = "spouse" } },
                },
            },
        }
        local player = { x = 11, y = 10, z = 0 }
        local deliveredOffer = nil
        local okOffer, reasonOffer, offerState = CoPresence.TryTriggerPlayerAffectionOffer(player, { spouseRec }, 100000, {
            worldAgeHours = 24.0, -- 14h since lastSeenNearPlayerHour -> reunion_12h!
            playerKey = "player:local",
            transport = {
                Deliver = function(_rec, _now, payload)
                    deliveredOffer = payload
                    return 1
                end,
            },
        })
        T.equal(okOffer, true, "Spouse sends NPC->Player affection offer (" .. tostring(reasonOffer) .. ")")
        T.equal(offerState.contextName, "reunion_12h", "Detects >= 12h reunion context (RAM-only)")
        T.equal(offerState.promptKind, "affection", "Offer carries promptKind='affection'")
        T.truthy(deliveredOffer ~= nil and deliveredOffer.offers == nil and #deliveredOffer.offerIDs == 4,
            "Wire payload is strictly flat (offerIDs only, zero nested offers/frames)")

        -- Feed flat offerIDs into CombatResponseSurface -> verify promptKind + client-reconstructed rows
        local okSurf, surfReason = Surface.ObserveReceive({
            npcID = "sa3_spouse",
            eventID = deliveredOffer.eventRef,
            eventType = deliveredOffer.eventType,
            ambientFlavor = deliveredOffer,
            context = deliveredOffer.context,
        })
        T.equal(okSurf, true, "CombatResponseSurface accepts flat affection offer (" .. tostring(surfReason) .. ")")
        local snap = Surface.Snapshot()
        T.equal(snap and snap.promptKind, "affection", "Surface snapshot preserves promptKind='affection'")
        T.equal(snap and snap.presentationClass, "SOCIAL_PROMPT", "Surface uses SOCIAL_PROMPT (not TACTICAL_PROMPT)")
        T.equal(snap and #snap.rows, 4, "Surface reconstructs all 4 1st-person reply rows client-side")

        -- Real CombatResponseSurface.Submit("social.offer.say_love_too") via real DialogueInput (zero first-party mocks!)
        require("PNC/ConvoEngine/Dialogue/Input")
        local submitted, submitReason, submitDetails = Surface.Submit("social.offer.say_love_too")
        T.equal(submitted, true, "Real CombatResponseSurface.Submit succeeds for affection row (" .. tostring(submitReason) .. ")")
        T.equal(CoPresence._activePlayerAffectionOffer, nil, "Active server offer cleared immediately on Surface.Submit")
        local replyText = type(submitDetails) == "table"
            and (submitDetails.lastNpcReply
                or (submitDetails.decision and submitDetails.decision.response and submitDetails.decision.response.text))
            or nil
        T.truthy(type(replyText) == "string" and replyText ~= "",
            "Affection Surface.Submit produces non-empty real NPC reply (got: " .. tostring(replyText) .. ")")

        -- Re-trigger in a group of 6 calm NPCs (#calm == 6) -> still triggers NPC->Player offer!
        CoPresence._playerAffectionOfferCooldownUntil = {}
        local groupOf6 = {
            spouseRec,
            { id = "sa3_g2", alive = true, x = 12, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa3_g3", alive = true, x = 13, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa3_g4", alive = true, x = 14, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa3_g5", alive = true, x = 15, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa3_g6", alive = true, x = 16, y = 10, z = 0, social = { relationships = {} } },
        }
        local okGroupOffer = CoPresence.TryTriggerPlayerAffectionOffer(player, groupOf6, 100500, {
            worldAgeHours = 24.1,
            playerKey = "player:local",
            transport = { Deliver = function() return 1 end },
        })
        T.equal(okGroupOffer, true, "Group camp (#calm == 6) still triggers NPC->Player affection offer")

        -- Nameplate indicator uses agnostic insult.png across all promptKinds and scales down cleanly
        T.equal(Indicator.ResolveTexturePath("affection"), "media/ui/emotes/insult.png", "affection -> agnostic insult.png")
        T.equal(Indicator.ResolveTexturePath("social"), "media/ui/emotes/insult.png", "social -> agnostic insult.png")
        T.equal(Indicator.ResolveTexturePath("tactical"), "media/ui/emotes/insult.png", "tactical -> agnostic insult.png")
        local drawW, drawH = Indicator.ComputeDrawSize(64, 64, 1.0)
        T.equal(drawW, 22, "64px icon scales down to compact 22px width at 1x zoom")
        T.equal(drawH, 22, "64px icon scales down to compact 22px height at 1x zoom")

        -- Walking > 7 tiles away cleanly closes offer with soft line
        player.x = 25
        local softLines = {}
        local expiredOk, expReason, softLine = CoPresence.CheckPlayerAffectionOfferProximity(player, 102000, {
            transport = {
                Deliver = function(_rec, _now, payload)
                    softLines[#softLines + 1] = payload.text
                    return 1
                end,
            },
        })
        T.equal(expiredOk, true, "Walking > 7 tiles away expires active offer")
        T.equal(expReason, "walked_away", "Expiry reason is walked_away")
        T.equal(softLine, "Alright - later then.", "Walk-away emits soft closing line")
        T.equal(CoPresence._activePlayerAffectionOffer, nil, "Active offer cleared after walk-away")

        -- Verify real server-authoritative ApplyAffectionSocialEvent (EXPRESS_LOVE genuine + Stage 4 -2 penalty)
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Core/Relationships/PNC_RelationshipTypes")
        require("PNC/Core/Relationships/PNC_RelationshipStates")
        require("PNC/Core/Relationships/PNC_RelationshipMath")
        require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Social/PNC_RelationshipService")
        require("PNC/Networking/PNC_ServerCommandRouter")
        local SocialHandler = require("PNC/Networking/Handlers/PNC_ServerSemanticSocialInteractionCommandHandler")
        local H = SocialHandler and SocialHandler.Internal and SocialHandler.Internal.SemanticSocial or nil
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        Cadence.Reset()
        local loveRec = {
            id = "sa5_love_spouse",
            alive = true,
            social = {
                relationships = {
                    ["player:tester:1"] = {
                        approval = 0,
                        familiarity = 40,
                        state = "friend",
                        bond = { class = "lover", kind = "spouse" },
                        memories = {},
                    },
                },
            },
        }
        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.Loaded = true
        PNC.Registry.Data["sa5_love_spouse"] = loveRec
        local beforeLoveApp = loveRec.social.relationships["player:tester:1"].approval
        local resLove1 = H.ApplyAffectionSocialEvent({
            npcID = "sa5_love_spouse",
            requestID = "req_love_1",
            speechAct = "EXPRESS_LOVE",
            actorKey = "player:tester:1",
            eventType = "affection_love",
            occurredAt = 30.0,
        })
        T.equal(resLove1 and resLove1.accepted, true, "Real ApplyAffectionSocialEvent handles EXPRESS_LOVE genuine")
        T.equal(resLove1 and resLove1.cadenceStage, "genuine", "First EXPRESS_LOVE is genuine")
        local afterLove1App = loveRec.social.relationships["player:tester:1"].approval
        T.truthy(afterLove1App > beforeLoveApp,
            "Genuine EXPRESS_LOVE increases approval (" .. tostring(beforeLoveApp) .. " -> " .. tostring(afterLove1App) .. ")")
        T.truthy(#(loveRec.social.relationships["player:tester:1"].memories or {}) >= 1,
            "Genuine EXPRESS_LOVE persists a real relationship memory")

        -- Spam EXPRESS_LOVE into Stage 4 annoyed -> must deduct -2 approval
        for k = 1, 3 do
            H.ApplyAffectionSocialEvent({
                npcID = "sa5_love_spouse",
                requestID = "req_love_spam_" .. tostring(k),
                speechAct = "EXPRESS_LOVE",
                actorKey = "player:tester:1",
                eventType = "affection_love",
                occurredAt = 30.0 + k * 0.01,
            })
        end
        local beforeAnnoyedApp = loveRec.social.relationships["player:tester:1"].approval
        local resAnnoyed = H.ApplyAffectionSocialEvent({
            npcID = "sa5_love_spouse",
            requestID = "req_love_annoyed",
            speechAct = "EXPRESS_LOVE",
            actorKey = "player:tester:1",
            eventType = "affection_love",
            occurredAt = 30.05,
        })
        local afterAnnoyedApp = loveRec.social.relationships["player:tester:1"].approval
        T.equal(resAnnoyed and resAnnoyed.cadenceStage, "annoyed", "5th rapid EXPRESS_LOVE hits Stage 4 annoyed")
        T.truthy(math.abs(afterAnnoyedApp - (beforeAnnoyedApp - 2)) < 0.05,
            "Stage 4 annoyed EXPRESS_LOVE deducts ~2 approval (before=" .. tostring(beforeAnnoyedApp) .. ", after=" .. tostring(afterAnnoyedApp) .. ")")
        PNC.Registry.Data["sa5_love_spouse"] = nil
        Cadence.Reset()

        Surface.ResetRuntime()
    end)

    T.test("sa6_real_sp_submit_chain_rain_check_group_pacing_and_inline_chat", function()
        T.addPackagePaths()
        installMinimalISUIStubs()
        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Relationships/PNC_EntityRef")
        require("PNC/Core/Relationships/PNC_RelationshipConstants")
        require("PNC/Core/Relationships/PNC_RelationshipTypes")
        require("PNC/Core/Relationships/PNC_RelationshipStates")
        require("PNC/Core/Relationships/PNC_RelationshipMath")
        require("PNC/Core/Registry/PNC_Registry")
        require("PNC/Social/PNC_RelationshipService")
        require("PNC/Core/Identity/PNC_PlayerCharacterConstants")
        require("PNC/Core/Identity/PNC_PlayerCharacterTypes")
        require("PNC/Player/PNC_PlayerCharacterService")
        require("PNC/Networking/PNC_ServerCommandRouter")
        require("PNC/Networking/Handlers/PNC_ServerSemanticSocialInteractionCommandHandler")
        require("PNC/Core/Networking/PNC_Network")
        require("PNC/Networking/PNC_ClientRequests")
        require("PNC/Networking/ClientRequests/PNC_ClientRequests_Semantic")
        require("PNC/Tasking/Autonomy/PNC_CoPresenceService")
        require("PNC/ConvoEngine/Dialogue/Input")
        local FlavorClient = require("PsychopatzCore/Conversation/PsychopatzSocialFlavorClient")
        local Surface = require("PNC/ConvoEngine/CombatResponseSurface")
        local Cadence = require("PsychopatzCore/ConvoEngine/Social/SocialCadence")
        local CoPresence = PNC.CoPresenceService
        local InlineChat = require("PNC/Conversation/InlineChat/PNC_InlineChat")
        local Targets = require("PNC/Conversation/InlineChat/PNC_InlineChatTargets")
        require("PNC/Definitions/Social/SocialAffectionInteractions")

        Cadence.Reset()
        Surface.ResetRuntime()
        if FlavorClient and type(FlavorClient.Reset) == "function" then FlavorClient.Reset() end
        local deliveredFlavors = {}
        local flavorOwner = {}
        PsychopatzCore.Events.subscribe(FlavorClient.EVENT_DELIVERED, function(payload)
            deliveredFlavors[#deliveredFlavors + 1] = payload
        end, flavorOwner)

        -- Set up real player + real spouse NPC + live body (zero first-party mocks!)
        local fakePlayer = {
            getUsername = function() return "sa6_user" end,
            getOnlineID = function() return 7 end,
            isDead = function() return false end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            getModData = function() return {} end,
        }
        _G.getPlayer = function() return fakePlayer end
        _G.getSpecificPlayer = function() return fakePlayer end
        local worldClock = { h = 40.0 }
        _G.getGameTime = function()
            return { getWorldAgeHours = function() return worldClock.h end }
        end

        local fakeBody = {
            isDead = function() return false end,
            getX = function() return 11 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
            Say = function() end,
            getModData = function() return {} end,
        }
        local playerKey = PNC.PlayerCharacters.GetEntityKey(fakePlayer, { callback = "sa6_test", worldAgeHours = 40.0 })
        local spouseRec = {
            id = "sa6_spouse",
            alive = true,
            x = 11,
            y = 10,
            z = 0,
            name = "Dana",
            zombie = fakeBody,
            social = {
                relationships = {
                    [playerKey] = {
                        approval = 0,
                        familiarity = 60,
                        state = "friend",
                        bond = { class = "lover", kind = "spouse" },
                        memories = {},
                    },
                },
            },
        }
        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.LiveByID = PNC.Registry.LiveByID or {}
        PNC.Registry.Data["sa6_spouse"] = spouseRec
        PNC.Registry.LiveByID["sa6_spouse"] = fakeBody
        PNC.Registry.Loaded = true

        -- 1. Trigger a real NPC->Player affection offer and verify CombatResponseSurface.Submit("social.offer.say_love_too")
        --    flows through REAL Input.Submit -> Preview -> ProcessIR -> Input_Actions_Social ->
        --    Client.RequestSemanticSocialInteraction -> Authority.Handle -> ApplyAffectionSocialEvent!
        CoPresence._activePlayerAffectionOffer = nil
        CoPresence._playerAffectionOfferCooldownUntil = {}
        CoPresence._lastSeenNearPlayerHour = { sa6_spouse = 20.0 }
        local deliveredOffer = nil
        local okOff, _, offerState = CoPresence.TryTriggerPlayerAffectionOffer(fakePlayer, { spouseRec }, 200000, {
            worldAgeHours = 40.0,
            playerKey = playerKey,
            transport = { Deliver = function(_r, _t, p) deliveredOffer = p; return 1 end },
        })
        T.equal(okOff, true, "SA6: Spouse triggers overhead affection offer")
        T.truthy(deliveredOffer ~= nil, "SA6: Offer delivered with flat offerIDs")

        local okObs = Surface.ObserveReceive({
            npcID = "sa6_spouse",
            eventID = deliveredOffer.eventRef,
            eventType = deliveredOffer.eventType,
            ambientFlavor = deliveredOffer,
            context = {
                npcID = "sa6_spouse",
                npcFullName = "Dana",
                playerKey = playerKey,
                characterUUID = playerKey,
                worldAgeHours = 40.0,
                bondClass = "lover",
                bondKind = "spouse",
                approval = 90,
                promptKind = "affection",
                presentationClass = "SOCIAL_PROMPT",
                offerIDs = deliveredOffer.offerIDs,
            },
        })
        T.equal(okObs, true, "SA6: CombatResponseSurface observes affection offer")

        -- Turn 1: "I love you too." via REAL Surface.Submit -> REAL SocialFlavorClient.Enqueue + REAL server ApplyAffectionSocialEvent
        local subOk1, subReason1, subSess1 = Surface.Submit("social.offer.say_love_too")
        T.equal(subOk1, true, "SA6 Turn 1: Surface.Submit('social.offer.say_love_too') succeeds (" .. tostring(subReason1) .. ")")
        T.equal(CoPresence._activePlayerAffectionOffer, nil, "SA6 Turn 1: Server active offer cleared on reply")
        T.truthy(subSess1 and type(subSess1.lastNpcReply) == "string" and subSess1.lastNpcReply ~= "",
            "SA6 Turn 1: Non-empty real NPC reply (" .. tostring(subSess1 and subSess1.lastNpcReply) .. ")")
        T.equal(Cadence.GetCount(playerKey, "sa6_spouse", "love", 40.0), 1,
            "SA6 Turn 1: Cadence count is strictly 1 (NOT double/triple counted by Preview+ProcessIR!)")
        local relAfter1 = spouseRec.social.relationships[playerKey]
        T.truthy(relAfter1.approval > 0, "SA6 Turn 1: Real server ApplyEventMutation increased approval (" .. tostring(relAfter1.approval) .. ")")
        T.truthy(#(relAfter1.memories or {}) >= 1, "SA6 Turn 1: Real affection_love memory persisted")

        -- Turns 2-5 via real Input.Submit -> verify amused(0), amused(0), weirded_out(0), annoyed(-2)
        local loveHostView = {
            headless = true,
            spec = {
                npcID = "sa6_spouse",
                characterUUID = playerKey,
                context = {
                    npcID = "sa6_spouse",
                    npcFullName = "Dana",
                    playerKey = playerKey,
                    characterUUID = playerKey,
                    worldAgeHours = 40.01,
                    bondClass = "lover",
                    bondKind = "spouse",
                    approval = 90,
                    offerEventRef = "aff_offer:sa6_spouse:turns",
                },
            },
            session = {
                conversationID = "conv:sa6_turns",
                characterUUID = playerKey,
                messages = {},
                choices = {},
                append = function(self, spk, txt) self.messages[#self.messages + 1] = { speaker = spk, text = txt }; return self.messages[#self.messages] end,
                queueMessage = function(self, spk, payload)
                    local txt = type(payload) == "table" and tostring(payload.text or payload.fallback or "") or tostring(payload or "")
                    self.lastNpcReply = txt
                    return self:append(spk, txt)
                end,
            },
        }
        local InputMod = require("PNC/ConvoEngine/Dialogue/Input")
        local appAfter1 = relAfter1.approval
        for turn = 2, 4 do
            worldClock.h = 40.0 + turn * 0.01
            loveHostView.spec.context.worldAgeHours = worldClock.h
            CoPresence._activePlayerAffectionOffer = {
                npcID = "sa6_spouse",
                eventRef = "aff_offer:sa6_spouse:turns",
                expiresAt = 999999999999,
            }
            InputMod.Submit(loveHostView, "I love you")
            T.truthy(math.abs(spouseRec.social.relationships[playerKey].approval - appAfter1) < 0.05,
                "SA6 Turn " .. tostring(turn) .. " (amused/weirded_out): 0 approval delta")
        end
        -- Turn 5 (Stage 4 annoyed): real -2 approval penalty
        worldClock.h = 40.05
        loveHostView.spec.context.worldAgeHours = worldClock.h
        CoPresence._activePlayerAffectionOffer = {
            npcID = "sa6_spouse",
            eventRef = "aff_offer:sa6_spouse:turns",
            expiresAt = 999999999999,
        }
        InputMod.Submit(loveHostView, "I love you")
        local appAfter5 = spouseRec.social.relationships[playerKey].approval
        T.truthy(math.abs(appAfter5 - (appAfter1 - 2)) < 0.05,
            "SA6 Turn 5 (Stage 4 annoyed): real -2 approval delta (after1=" .. tostring(appAfter1) .. ", after5=" .. tostring(appAfter5) .. ")")

        -- Verify real PsychopatzCore.SocialFlavorClient delivered the affection reply with nameplate=true, tts=true
        FlavorClient.Pump()
        local foundFlavor = false
        for i = 1, #deliveredFlavors do
            local it = deliveredFlavors[i]
            local msg = type(it) == "table" and (it.message or it) or nil
            local ps = type(msg) == "table" and (msg.presentationState or it.presentationState) or nil
            local txt = type(msg) == "table" and tostring(msg.text or "") or ""
            if txt ~= "" and type(ps) == "table" and ps.nameplate == true and ps.tts == true then
                foundFlavor = true
                break
            end
        end
        T.equal(foundFlavor, true, "SA6: Affection reply enqueued & delivered via real SocialFlavorClient (nameplate=true, tts=true)")
        PsychopatzCore.Events.clearOwner(flavorOwner)

        -- 2. Overhead "/" Rain Check click -> NEVER ASK_CLARIFICATION, clears server offer cleanly
        CoPresence._playerAffectionOfferCooldownUntil = {}
        local delivered2 = nil
        CoPresence.TryTriggerPlayerAffectionOffer(fakePlayer, { spouseRec }, 205000, {
            worldAgeHours = 40.01,
            playerKey = playerKey,
            transport = { Deliver = function(_r, _t, p) delivered2 = p; return 1 end },
        })
        Surface.ObserveReceive({
            npcID = "sa6_spouse",
            eventID = delivered2.eventRef,
            eventType = delivered2.eventType,
            ambientFlavor = delivered2,
            context = delivered2.context,
        })
        local rcOk, rcReason, rcSess = Surface.Submit("social.offer.rain_check")
        T.equal(rcOk, true, "SA6: Rain check click succeeds (" .. tostring(rcReason) .. ")")
        T.equal(rcReason, "affection_rain_check", "SA6: Rain check routes cleanly (NEVER ASK_CLARIFICATION)")
        T.equal(CoPresence._activePlayerAffectionOffer, nil, "SA6: Rain check clears server offer")
        T.truthy(rcSess and type(rcSess.lastNpcReply) == "string" and rcSess.lastNpcReply ~= "",
            "SA6: Rain check produces polite NPC ack")

        -- 3. Group pacing: preferUrgentInGroup defers quiet_camp when roll > 0.25, but fires immediately for reunion_12h
        CoPresence._playerAffectionOfferCooldownUntil = {}
        CoPresence._lastSeenNearPlayerHour = { sa6_spouse = 39.9 } -- only 0.1h ago -> quiet_camp
        local groupOf6 = {
            spouseRec,
            { id = "sa6_g2", alive = true, x = 12, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa6_g3", alive = true, x = 13, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa6_g4", alive = true, x = 14, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa6_g5", alive = true, x = 15, y = 10, z = 0, social = { relationships = {} } },
            { id = "sa6_g6", alive = true, x = 16, y = 10, z = 0, social = { relationships = {} } },
        }
        local qOk, qReason = CoPresence.TryTriggerPlayerAffectionOffer(fakePlayer, groupOf6, 210000, {
            worldAgeHours = 40.0,
            playerKey = playerKey,
            preferUrgentInGroup = true,
            groupQuietRoll = 0.80,
            transport = { Deliver = function() return 1 end },
        })
        T.equal(qOk, false, "SA6: Group quiet_camp deferred when groupQuietRoll=0.80")
        T.equal(qReason, "group_quiet_camp_deferred", "SA6: Deferral reason is group_quiet_camp_deferred")

        -- Reunion >= 12h fires immediately in group even when groupQuietRoll=0.99!
        CoPresence._lastSeenNearPlayerHour = { sa6_spouse = 10.0 }
        local uOk, _, uState = CoPresence.TryTriggerPlayerAffectionOffer(fakePlayer, groupOf6, 211000, {
            worldAgeHours = 40.0,
            playerKey = playerKey,
            preferUrgentInGroup = true,
            groupQuietRoll = 0.99,
            transport = { Deliver = function() return 1 end },
        })
        T.equal(uOk, true, "SA6: Urgent reunion_12h fires immediately in group even with groupQuietRoll=0.99")
        T.equal(uState and uState.contextName, "reunion_12h", "SA6: Urgent context is reunion_12h")

        -- Verify live SP bare characterUUID ("char_...") resolves identically to server GetEntityKey
        -- so LocalResponse_Resolve and SocialProvider see server-recorded cadence (no silent key mismatch!).
        local bareUUID = PNC.PlayerCharacters.GetCharacterUUID(fakePlayer)
        T.truthy(type(bareUUID) == "string" and string.sub(bareUUID, 1, 5) == "char_",
            "SA6: Real bare characterUUID retrieved (" .. tostring(bareUUID) .. ")")
        local LocalResponse = require("PNC/ConvoEngine/Dialogue/LocalResponse")
        local SocialProvider = require("PNC/ConvoEngine/Suggestions/SocialProvider")
        local bareLoveResp = LocalResponse.Resolve(
            { intent = "EXPRESS_LOVE", speechAct = "EXPRESS_LOVE", rawText = "I love you" },
            {},
            {
                npcID = "sa6_spouse",
                characterUUID = bareUUID,
                worldAgeHours = 40.06,
                bondClass = "lover",
                bondKind = "spouse",
                approval = 90,
            },
            "SOCIAL_ACKNOWLEDGED"
        )
        T.equal(bareLoveResp and bareLoveResp.cadenceStage, "annoyed",
            "SA6: Bare characterUUID resolves to canonical server GetEntityKey and hits Stage 4 annoyed")

        -- Record 4 rapid hugs under canonical server playerKey and verify SocialProvider hides hug pill
        -- when queried with bare characterUUID (exact live SP client context shape).
        for h = 1, 4 do
            Cadence.Record(playerKey, "sa6_spouse", "hug", 40.0 + h * 0.01, 2.0)
        end
        local providerRows = SocialProvider.collect({
            npcID = "sa6_spouse",
            characterUUID = bareUUID,
            worldAgeHours = 40.06,
            conversationMode = "in_person",
            actorConversationContext = {
                npcID = "sa6_spouse",
                relationship = { approval = 90, state = "friend" },
                bond = { class = "lover", kind = "spouse" },
            },
        })
        local hasHugPillAfterSpam = false
        for i = 1, #(providerRows or {}) do
            if providerRows[i] and providerRows[i].id == "social.choreography.hug" then
                hasHugPillAfterSpam = true
            end
        end
        T.equal(hasHugPillAfterSpam, false,
            "SA6: SocialProvider hides Hug pill at Stage 4 annoyed even when passed bare characterUUID")

        -- 4. InlineChat landing pill before submit + Targets.ResolveRecipients prefers active offer NPC
        Surface.ResetRuntime()
        InlineChat.State.hasUserSubmitted = false
        InlineChat.State.activeQuickReplies = nil
        local fakeHost = {
            session = {},
            semanticSuggestions = {
                groups = {
                    {
                        id = "conversation_landing",
                        candidates = {
                            {
                                id = "social.choreography.kiss",
                                groupID = "conversation_landing",
                                providerID = "projecthoomans.social_context",
                                enabled = true,
                                display = { labelFallback = "Come here, give me a kiss." },
                            },
                        },
                    },
                },
            },
        }
        InlineChat.State.host = fakeHost
        local st = InlineChat.GetState and InlineChat.GetState(fakeHost) or nil
        T.truthy(type(st) == "table" and type(st.quickReplies) == "table" and #st.quickReplies == 1,
            "SA6: InlineChat.GetState surfaces exactly 1 promoted landing affection pill before submit")
        T.equal(st and st.quickReplies and st.quickReplies[1] and st.quickReplies[1].id,
            "social.choreography.kiss",
            "SA6: Promoted landing affection pill is social.choreography.kiss")

        -- Verify Targets.ResolveRecipients prefers active CombatResponseSurface prompt NPC (Mom at dist 2)
        -- over closer non-offering NPC (Dad at dist 1) using REAL PNC_CompanionTargetResolver (zero mocks!)
        local dadBody = {
            isDead = function() return false end,
            getX = function() return 11 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        local momBody = {
            isDead = function() return false end,
            getX = function() return 12 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }
        PNC.Registry.Data["sa6_dad"] = { id = "sa6_dad", name = "Dad", alive = true, x = 11, y = 10, z = 0, ownerUsername = "sa6_user", zombie = dadBody }
        PNC.Registry.Data["sa6_mom"] = { id = "sa6_mom", name = "Mom", alive = true, x = 12, y = 10, z = 0, ownerUsername = "sa6_user", zombie = momBody }
        PNC.Registry.LiveByID["sa6_dad"] = dadBody
        PNC.Registry.LiveByID["sa6_mom"] = momBody
        Surface.active = { npcID = "sa6_mom", expiresAt = 999999999999 }
        -- Even if State.mode was MODE_NEARBY and State.targetID previously pointed at Dad,
        -- preferActivePrompt=true locks exclusively onto Mom ({ sa6_mom } only).
        InlineChat.State.targetID = "sa6_dad"
        InlineChat.State.mode = "nearby"
        local recips = Targets.ResolveRecipients(fakePlayer, { mode = "nearest", preferActivePrompt = true })
        T.equal(recips and recips.primary and recips.primary.id, "sa6_mom",
            "Targets.ResolveRecipients locks onto active CombatResponseSurface offering NPC (Mom) over stale Dad")
        T.equal(recips and recips.targets and #recips.targets, 1,
            "Active trigger prompt narrows recipients exclusively to that single offering NPC")

        -- Verify PlayerMovement.Face snaps forwardDirection in-place for stationary Build 42 player
        require("PNC/Core/Choreography/PNC_Choreography_Anchors")
        package.preload["TimedActions/WalkToTimedAction"] = function() return true end
        package.preload["TimedActions/ISTimedActionQueue"] = function() return true end
        local PlayerMovement = require("PNC/Choreography/PNC_Choreography_PlayerMovementAdapter")
        local fdX, fdY = 0, 1
        local facedF = false
        local stationaryPlayer = {
            isDead = function() return false end,
            isSeatedInVehicle = function() return false end,
            getX = function() return 10.5 end,
            getY = function() return 10.8 end,
            getForwardDirection = function()
                return { set = function(_, nx, ny) fdX, fdY = nx, ny end }
            end,
            setForwardDirection = function() end,
            faceLocationF = function() facedF = true end,
            faceLocation = function() end,
        }
        _G.getSpecificPlayer = function() return stationaryPlayer end
        local okFace = PlayerMovement.Face({ worldX = 10.5, worldY = 10.4, z = 0 })
        T.equal(okFace, true, "PlayerMovement.Face succeeds on stationary player")
        T.equal(facedF, true, "PlayerMovement.Face uses faceLocationF when available")
        T.truthy(fdY < -0.9, "PlayerMovement.Face snaps forwardDirection toward partner (fdY=" .. tostring(fdY) .. ")")
        _G.getSpecificPlayer = function() return fakePlayer end

        Surface.ResetRuntime()
        Cadence.Reset()
        PNC.Registry.Data["sa6_spouse"] = nil
        PNC.Registry.Data["sa6_dad"] = nil
        PNC.Registry.Data["sa6_mom"] = nil
        PNC.Registry.LiveByID["sa6_spouse"] = nil
        PNC.Registry.LiveByID["sa6_dad"] = nil
        PNC.Registry.LiveByID["sa6_mom"] = nil
    end)
end)

T.finish()
