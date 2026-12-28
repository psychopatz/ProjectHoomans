local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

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
        T.truthy(type(details.afterglowLine) == "string" and details.afterglowLine ~= "", "Afterglow line spoken")
        T.equal(details.witnessTriggered, true, "Sibling witness banter triggered")
        T.equal(details.witnessId, "sa3_sis", "Sister reacted as witness")
        T.truthy(#spoken >= 2, "Both afterglow and witness banter delivered via SpeechTransport")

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
        T.truthy(deliveredOffer ~= nil and #deliveredOffer.offers == 4, "Spouse offer has 4 1st-person 1-tap replies (hug, kiss, love, rain check)")

        -- Feed offer into CombatResponseSurface -> verify promptKind + 1st-person rows
        local okSurf, surfReason = Surface.ObserveReceive({
            npcID = "sa3_spouse",
            eventID = deliveredOffer.eventRef,
            eventType = deliveredOffer.eventType,
            ambientFlavor = deliveredOffer,
            context = deliveredOffer.context,
        })
        T.equal(okSurf, true, "CombatResponseSurface accepts affection offer (" .. tostring(surfReason) .. ")")
        local snap = Surface.Snapshot()
        T.equal(snap and snap.promptKind, "affection", "Surface snapshot preserves promptKind='affection'")
        T.equal(snap and #snap.rows, 4, "Surface exposes all 4 1st-person reply rows")

        -- Nameplate indicator maps promptKind to verified B42 textures
        T.equal(Indicator.ResolveTexturePath("affection"), "media/ui/emotes/thankyou.png", "affection -> thankyou.png")
        T.equal(Indicator.ResolveTexturePath("social"), "media/ui/emotes/wavehello.png", "social -> wavehello.png")
        T.equal(Indicator.ResolveTexturePath("tactical"), "media/ui/emotes/insult.png", "tactical -> insult.png")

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

        Surface.ResetRuntime()
    end)
end)

T.finish()
