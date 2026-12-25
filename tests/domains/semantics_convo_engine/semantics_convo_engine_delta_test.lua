-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_delta (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_delta", function()
    T.test("semantic_combat_banter_b0_routing", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        require("tests.dialogue_test_loader").loadAll()
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
        local Reactions = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )

        local function fact(eventRef, phase)
            return {
                [eventRef] = {
                    eventRef = eventRef,
                    authoritative = true,
                    disclosure = "player",
                    summary = "a zombie horde was detected",
                    location = { x = 10, y = 20, z = 0 },
                    count = 6,
                    countBand = "several",
                    quantity = "6 zombies are close enough to matter.",
                    hordePhase = phase,
                },
            }
        end

        local eventRef = "social:zombie_horde_encounter:npc-b1:1000:1"
        local horde = T.truthy(Reactions.Resolve({
            eventType = "zombie_horde_encounter",
            eventID = eventRef,
            npcID = "npc-b1",
            act = "REACT",
            topic = "combat",
            context = {
                eventType = "zombie_horde_encounter",
                eventRef = eventRef,
                hordePhase = "started",
                factRefs = { eventRef },
                semanticEventFacts = fact(eventRef, "started"),
            },
        }), "runtime horde event resolves")

        T.equal(
            horde.responsePlanID,
            "semantic.combat.horde",
            "runtime horde event uses its dedicated semantic pool"
        )
        T.equal(
            horde.realizationID,
            "cw_h_str",
            "runtime horde start selects the dedicated start realization"
        )
        T.equal(
            horde.fallback,
            "That's a lot of them. Stay sharp.",
            "runtime horde no longer uses the generic good-work fallback"
        )
        T.equal(
            #(horde.offerIDs or {}),
            3,
            "horde start carries the bounded grounded horde follow-ups"
        )

        local escalationRef = "social:zombie_horde_encounter:npc-b1:2000:2"
        local escalation = T.truthy(Reactions.Resolve({
            eventType = "zombie_horde_encounter",
            eventID = escalationRef,
            npcID = "npc-b1",
            act = "REACT",
            topic = "combat",
            context = {
                eventType = "zombie_horde_encounter",
                eventRef = escalationRef,
                hordePhase = "escalated",
                factRefs = { escalationRef },
                semanticEventFacts = fact(escalationRef, "escalated"),
            },
        }), "horde escalation resolves")
        T.equal(
            escalation.realizationID,
            "cw_h_esc",
            "material horde escalation has dedicated wording"
        )

        local legacyRef = "event:b1:legacy-horde"
        local legacy = T.truthy(Reactions.Resolve({
            eventType = "zombie_horde_detected",
            eventID = legacyRef,
            npcID = "npc-b1",
            act = "REACT",
            topic = "combat",
            context = {
                eventType = "zombie_horde_detected",
                eventRef = legacyRef,
                factRefs = { legacyRef },
                semanticEventFacts = fact(legacyRef),
            },
        }), "legacy horde event resolves")
        T.equal(
            legacy.responsePlanID,
            "semantic.combat.horde",
            "legacy horde event routes through the same dedicated horde authority"
        )
        T.equal(
            #(legacy.offerIDs or {}),
            3,
            "legacy horde compatibility retains grounded follow-ups"
        )
    end)

    T.test("semantic_combat_encounter_intent", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = {
            ConvoEngine = {},
            Const = {
                ORDER_FOLLOW = "follow",
            },
        }

        local Intent = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatEncounterIntent.lua"
        )

        local first = {
            id = "npc-a",
            alive = true,
            ownerOnlineID = 7,
            ownerUsername = "owner",
            activeJob = "FollowOwner",
            attackType = "ranged",
            runtime = {},
        }
        local second = {
            id = "npc-b",
            alive = true,
            ownerOnlineID = 7,
            ownerUsername = "owner",
            activeJob = "FollowOwner",
            attackType = "melee",
            runtime = {},
        }
        local player = {
            getOnlineID = function() return 7 end,
            getUsername = function() return "owner" end,
        }

        local state, reason = Intent.OnHordeTransition(
            first, "started", "horde:one", 1000
        )
        T.equal(reason, "team_started", "first follower starts team encounter")
        T.equal(state.intent, "undecided", "new encounter begins undecided")
        T.equal(state.spokespersonID, "npc-a", "first eligible follower is spokesperson")
        T.truthy(Intent.IsPromptSpeaker(first, "horde:one"),
            "spokesperson owns the active prompt")
        T.falsy(Intent.IsPromptSpeaker(second, "horde:one"),
            "second follower is not a duplicate spokesperson")
        T.truthy(Intent.MatchesOwner(first, player), "prompt can target actual owner")

        local joined, joinReason = Intent.OnHordeTransition(
            second, "started", "horde:two", 1100
        )
        T.equal(joinReason, "member_joined", "second follower joins existing team episode")
        T.equal(joined.spokespersonID, "npc-a", "spokesperson remains stable")
        T.equal(Intent.Snapshot(first).memberCount, 2, "team state tracks bounded members")

        local stale, staleReason = Intent.Resolve(
            first, "engage", "horde:stale", "semantic_command", 1200
        )
        T.falsy(stale, "stale prompt cannot change a newer encounter")
        T.equal(staleReason, "encounter_prompt_stale", "stale prompt reason is explicit")

        local accepted, resolved = Intent.Resolve(
            first, "avoid", "horde:one", "semantic_command", 1300
        )
        T.truthy(accepted, "valid owner prompt can resolve team intent")
        T.equal(resolved, "avoid", "resolved intent is returned")
        T.equal(Intent.IntentFor(first), "avoid", "spokesperson sees team intent")
        T.equal(Intent.IntentFor(second), "avoid", "all followers share team intent")
        T.equal(first.attackType, "ranged", "temporary intent never mutates attackType")
        T.equal(second.attackType, "melee", "team intent never mutates peer attackType")

        local _, memberClear = Intent.OnHordeTransition(
            first, "cleared", "horde:one", 2000
        )
        T.equal(memberClear, "member_cleared", "one clear keeps team episode active")
        T.truthy(Intent.GetForRecord(second).active, "remaining follower keeps encounter alive")
        local cleared, clearReason = Intent.OnHordeTransition(
            second, "cleared", "horde:two", 2100
        )
        T.equal(clearReason, "team_cleared", "last member clear ends team episode")
        T.falsy(cleared.active, "team episode becomes inactive")
        T.equal(cleared.intent, "undecided", "cleared encounter drops temporary intent")

        Intent.ResetRuntime()
        Intent.OnHordeTransition(first, "started", "horde:three", 3000)
        local implicit, implicitReason = Intent.ObserveOwnerEngaged(first, true, 3100)
        T.equal(implicit, "engage", "owner starting combat implicitly answers engage")
        T.equal(implicitReason, "owner_combat", "implicit resolution source is explicit")
        T.equal(Intent.IntentFor(first), "engage", "implicit engage updates team intent")

        local hordeHandoff = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowOwner_CombatHorde.lua"
        )
        local selfDefenseAt = string.find(
            hordeHandoff, "TryRespondToImmediateThreat(record, zombie)", 1, true
        )
        local intentGateAt = string.find(
            hordeHandoff, "local encounterIntent = EncounterIntent", 1, true
        )
        T.truthy(selfDefenseAt and intentGateAt and selfDefenseAt < intentGateAt,
            "immediate self-defense remains ahead of encounter-intent proactive gating")
    end)

    T.test("semantic_combat_encounter_state_sync", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        local Intent = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatEncounterIntent.lua"
        )

        local notifications = {}
        Intent.SetNotifier(function(record, state, reason)
            notifications[#notifications + 1] = {
                npcID = record.id,
                active = state.active,
                intent = state.intent,
                promptEventRef = state.promptEventRef,
                lastPromptEventRef = state.lastPromptEventRef,
                reason = reason,
            }
        end)

        local record = {
            id = "npc-a",
            ownerOnlineID = 42,
            alive = true,
            activeJob = "FollowOwner",
            runtime = {},
        }
        local eventRef = "social:zombie_horde_encounter:npc-a:1000:1"
        local state = Intent.OnHordeTransition(record, "started", eventRef, 1000)
        T.truthy(state and state.active, "encounter starts")
        T.equal(#notifications, 0,
            "initial prompt packet remains the start-state presentation authority")

        local ok = Intent.Resolve(record, "engage", eventRef, "owner_combat", 1100)
        T.truthy(ok, "implicit owner combat resolves encounter intent")
        T.equal(#notifications, 1, "intent resolution emits one compact state change")
        T.equal(notifications[1].intent, "engage",
            "state change carries authoritative resolved intent")
        T.equal(notifications[1].promptEventRef, eventRef,
            "resolution state change retains prompt event identity")
        T.equal(notifications[1].reason, "intent_resolved",
            "resolution notification has stable reason")

        Intent.OnHordeTransition(record, "cleared", eventRef, 1200)
        T.equal(#notifications, 2, "episode clear emits one compact state change")
        T.falsy(notifications[2].active, "clear state is inactive")
        T.equal(notifications[2].lastPromptEventRef, eventRef,
            "clear notification preserves the prompt identity for client invalidation")
        T.equal(notifications[2].reason, "team_cleared",
            "clear notification has stable reason")

        Intent.ResetRuntime()
        local secondRef = "social:zombie_horde_encounter:npc-a:2000:2"
        Intent.OnHordeTransition(record, "started", secondRef, 2000)
        Intent.Resolve(record, "hold", secondRef, "semantic", 2100)
        T.equal(#notifications, 3,
            "runtime reset clears teams without silently removing notifier wiring")
        T.equal(notifications[3].intent, "hold",
            "notifier remains configuration rather than persisted encounter state")
    end)

    T.test("semantic_combat_observatory", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        PNC = {
            ConvoEngine = {},
            Const = { ORDER_FOLLOW = "follow" },
        }
        local Catalog = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
            require("tests.dialogue_test_loader").loadAll()
        local Moment = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatMoment.lua"
        )
        local Arbiter = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/CombatBanterArbiter.lua"
        )
        local Encounter = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatEncounterIntent.lua"
        )
        local Observatory = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatObservatory.lua"
        )

        local record = {
            id = "npc-a",
            alive = true,
            ownerOnlineID = 7,
            activeJob = "FollowOwner",
            runtime = {
                zombieHordeAwareness = {
                    active = true,
                    sequence = 2,
                    lastPhase = "escalated",
                    episodeID = "horde:two",
                    lastBand = "horde",
                    lastCount = 14,
                    startedAt = 900,
                    lastObservedAt = 1000,
                },
            },
        }
        Encounter.OnHordeTransition(record, "started", "horde:two", 900)

        Arbiter.ResetRuntime()
        local tactical = Moment.Build({
            kind = "tactical_prompt",
            eventType = "zombie_horde_encounter",
            actorKind = "npc",
            actorID = "npc-a",
            targetKind = "zombie_group",
            pressureBand = "horde",
            nearbyCount = 14,
            encounterID = "horde:two",
            encounterIntent = "undecided",
            presentationClass = "TACTICAL_PROMPT",
            occurredAt = 1000,
        })
        local allowed = Arbiter.Reserve({
            streamKey = "awareness:player:p1:horde_tactical_prompt",
            now = 1000,
            cooldownMs = 12000,
            maxSpeakers = 1,
            speakerID = "npc-a",
            audienceKey = "player:p1",
            family = "horde_tactical_prompt",
            familyCooldownMs = 12000,
            priority = tactical.priority,
            moment = tactical,
        })
        T.truthy(allowed, "tactical prompt is admitted by production arbiter")

        local offerRows = Catalog.OffersForSelection(
            "semantic.combat.horde.prompt",
            "semantic.combat.horde.prompt.default"
        )
        local offerIDs = {}
        for _, offer in ipairs(offerRows or {}) do
            offerIDs[#offerIDs + 1] = offer.id
        end
        Arbiter.RecordPresentation({
            accepted = true,
            reason = "presentation_sent",
            at = 1001,
            speakerID = "npc-a",
            audienceKey = "player:p1",
            family = "horde_tactical_prompt",
            moment = tactical,
            eventRef = "horde:two",
            responsePlanID = "semantic.combat.horde.prompt",
            realizationID = "cw_hp_def",
            presentationClass = "TACTICAL_PROMPT",
            offerIDs = offerIDs,
        })

        local tacticalView = Observatory.Inspect(record, {
            eventRef = "horde:two",
            limit = 6,
        })
        T.equal(tacticalView.schema, "semantic.combat.observatory.v1",
            "combat observatory exposes stable bounded schema")
        T.equal(tacticalView.hordeEpisode.phase, "escalated",
            "current horde transition comes from runtime episode state")
        T.equal(tacticalView.hordeEpisode.nearbyCount, 14,
            "horde episode exposes bounded observed count")
        T.equal(tacticalView.encounterIntent.intent, "undecided",
            "current tactical team intent comes from production encounter owner")
        T.equal(tacticalView.combatMoment.kind, "tactical_prompt",
            "combat moment is recovered from arbiter decision evidence")
        T.equal(tacticalView.presentation.class, "TACTICAL_PROMPT",
            "selected presentation class is explicit")
        T.equal(tacticalView.presentation.offerCount, 3,
            "response-plan offers are bounded and inspectable")
        local actions = {}
        for _, offer in ipairs(tacticalView.presentation.offers) do
            actions[offer.action] = true
        end
        T.truthy(actions.COMBAT_ENGAGE and actions.COMBAT_AVOID
            and actions.COMBAT_HOLD,
            "tactical offer inspection exposes the three executable actions")
        T.equal(tacticalView.explanation.outcome, "asked",
            "successful tactical presentation is explained as a question")
        T.equal(tacticalView.explanation.reason, "presentation_sent",
            "successful tactical explanation retains terminal reason")
        T.truthy(#tacticalView.arbiter.decisions <= 6,
            "combat decision evidence respects requested bound")

        Arbiter.ResetRuntime()
        local urgent = Moment.Build({
            kind = "tactical_prompt",
            eventType = "zombie_horde_encounter",
            actorKind = "npc",
            actorID = "npc-a",
            targetKind = "zombie_group",
            presentationClass = "TACTICAL_PROMPT",
            occurredAt = 2000,
        })
        T.truthy(Arbiter.Reserve({
            streamKey = "awareness:player:p1:horde",
            now = 2000,
            cooldownMs = 12000,
            maxSpeakers = 1,
            speakerID = "npc-a",
            audienceKey = "player:p1",
            family = "horde_tactical_prompt",
            familyCooldownMs = 12000,
            priorityHoldMs = 5000,
            priority = urgent.priority,
            moment = urgent,
        }), "urgent team lane is occupied")

        local kill = Moment.Build({
            kind = "kill",
            eventType = "zombie_kill_witnessed",
            actorKind = "player",
            actorID = "player:p1",
            targetKind = "zombie",
            outcome = "killed",
            attackType = "ranged",
            attackKind = "firearm",
            weaponDisplayName = "M9 Pistol",
            weaponFamily = "firearm",
            weaponSkill = "Aiming",
            weaponSkillLevel = 8,
            weaponSkillBand = "high",
            weaponNameEligible = true,
            hitZone = "head_neck",
            woundType = "gunshot",
            presentationClass = "BARK",
            occurredAt = 2100,
        })
        local gate = T.truthy(Arbiter.Begin({
            streamKey = "player_kill:player:p1",
            now = 2100,
            cooldownMs = 5000,
            maxSpeakers = 2,
            priority = kill.priority,
            moment = kill,
        }), "ordinary kill stream opens")
        local canSpeak, silenceReason = Arbiter.Consider(gate, {
            now = 2100,
            speakerID = "npc-b",
            audienceKey = "player:p1",
            family = "combat_kill_witness",
            priority = kill.priority,
            moment = kill,
        })
        T.falsy(canSpeak, "ordinary line is silenced under urgent team speech")
        T.equal(silenceReason, "higher_priority_active",
            "production arbiter returns the silence reason")

        local silentView = Observatory.Inspect({ id = "npc-b", runtime = {} }, {
            limit = 4,
        })
        T.equal(silentView.explanation.outcome, "silent",
            "rejected candidate is explained as silence")
        T.equal(silentView.explanation.reason, "higher_priority_active",
            "silence explanation comes from arbiter rejection")
        T.equal(silentView.weapon.family, "firearm",
            "weapon-family predicate comes from real combat moment")
        T.equal(silentView.weapon.skill, "Aiming",
            "weapon skill predicate remains grounded")
        T.truthy(silentView.weapon.highSkill,
            "bounded skill-band predicate is exposed")
        T.truthy(silentView.weapon.nameAvailable,
            "safe actual weapon display-name predicate is explicit")
        T.truthy(silentView.weapon.headNeckResult,
            "hit-zone predicate remains grounded")
        T.equal(silentView.presentation.offerCount, 0,
            "ordinary bark has no invented tactical offers")
    end)

    T.test("semantic_combat_presentation_class", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Plan = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponsePlan.lua"
        )
        local Catalog = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
            require("tests.dialogue_test_loader").loadAll()
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity.lua"
        )
        local Suggestions = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Suggestions.lua"
        )

        local allowed = {
            BARK = true,
            TACTICAL_PROMPT = true,
            TERMINAL = true,
        }
        local pools, variants = 0, 0
        local sawPrompt, sawBark = false, false

        local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue
        local allPools = {}
        for poolID in pairs(Catalog.POOLS or {}) do allPools[poolID] = true end
        for poolID in pairs((dlg and dlg._pools) or {}) do allPools[poolID] = true end
        for poolID in pairs(allPools) do
            local pool = Catalog.Get(poolID)
            if type(pool) == "table" and string.sub(tostring(poolID), 1, 16) == "semantic.combat." then
                pools = pools + 1
                for _, variant in ipairs(pool.variants or {}) do
                    variants = variants + 1
                    local plan = variant.plan
                    T.truthy(type(plan) == "table",
                        poolID .. " variant has a response plan")
                    local class = tostring(plan.presentationClass or "")
                    T.truthy(allowed[class] == true,
                        poolID .. " variant explicitly declares presentation class")
                    if class == "TACTICAL_PROMPT" then
                        sawPrompt = true
                        local offers = plan.turns
                            and plan.turns[1] and plan.turns[1].offers or {}
                        T.truthy(#offers > 0,
                            poolID .. " tactical prompt requires executable offers")
                        for _, offer in ipairs(offers) do
                            T.truthy(
                                type(offer.frame) == "table"
                                    and tostring(offer.frame.action or "") ~= "",
                                poolID .. " tactical offer has a typed gameplay action"
                            )
                        end
                    elseif class == "BARK" then
                        sawBark = true
                        -- Barks may offer optional contextual continuation, but those
                        -- are not required response actions.
                        for _, turn in ipairs(plan.turns or {}) do
                            for _, offer in ipairs(turn.offers or {}) do
                                T.falsy(
                                    type(offer.frame) == "table"
                                        and tostring(offer.frame.action or ""):match(
                                            "^COMBAT_"
                                        ),
                                    poolID
                                        .. " bark cannot require a tactical combat action"
                                )
                            end
                        end
                    end
                end
            end
        end

        T.truthy(pools >= 5, "dynamic combat pool audit found expected semantic pools")
        T.truthy(variants > 20, "dynamic combat pool audit covers generated variants")
        T.truthy(sawPrompt, "combat catalog contains tactical prompt classification")
        T.truthy(sawBark, "combat catalog contains autonomous bark classification")

        local prompt = T.truthy(Catalog.Get("semantic.combat.horde.prompt"),
            "horde prompt pool exists")
        for _, variant in ipairs(prompt.variants or {}) do
            T.equal(variant.plan.presentationClass, "TACTICAL_PROMPT",
                "every horde prompt variant is response-required")
        end

        local ack = T.truthy(Catalog.Get("semantic.combat.horde.ack"),
            "horde acknowledgement pool exists")
        for _, variant in ipairs(ack.variants or {}) do
            T.equal(variant.plan.presentationClass, "BARK",
                "post-decision acknowledgement is autonomous bark")
            T.equal(#(variant.plan.turns[1].offers or {}), 0,
                "acknowledgement does not ask for another response")
        end

        local kill = T.truthy(Catalog.Get(
            "semantic.combat.kill.killer.aggressive"
        ), "killer combat pool exists")
        local hasOptionalOffers = false
        for _, variant in ipairs(kill.variants or {}) do
            T.equal(variant.plan.presentationClass, "BARK",
                "kill commentary is autonomous even when follow-ups exist")
            if #(variant.plan.turns[1].offers or {}) > 0 then
                hasOptionalOffers = true
            end
        end
        T.truthy(hasOptionalOffers,
            "bark classification permits optional contextual continuations")

        -- A typed equivalent of an active tactical button must bind back to that
        -- current authoritative click frame, rather than become a second parser/action
        -- implementation.
        local eventRef = "combat:horde:typed-parity"
        local promptOffers = Catalog.OffersForSelection(
            "semantic.combat.horde.prompt",
            "cw_hp_def"
        )
        local promptOfferIDs = {}
        for index, offer in ipairs(promptOffers or {}) do
            promptOfferIDs[index] = offer.id
        end
        local lifecycle = {
            schema = "semantic.interaction.lifecycle.v1",
            status = "ACTIVE",
            topic = "combat",
            activeBeat = {
                id = "beat:horde:typed-parity",
                topic = "combat",
                act = "QUESTION",
                eventRef = eventRef,
                eventType = "zombie_horde_encounter",
                responsePlanID = "semantic.combat.horde.prompt",
                realizationID = "cw_hp_def",
                factRefs = { eventRef },
                offerIDs = promptOfferIDs,
            },
        }
        local tacticalContext = {
            npcID = "npc-typed-parity",
            presentationClass = "TACTICAL_PROMPT",
            interactionLifecycle = lifecycle,
            actorAuthority = { owned = true, companion = true },
            npcState = { activeBehavior = "FollowOwner" },
        }
        local tacticalProjection = Suggestions.Build({
            sequence = 9,
            accepted = true,
            ir = {},
            decision = {},
        }, tacticalContext, {})
        local tacticalView = {
            semanticSuggestions = tacticalProjection,
            session = { semanticInteractionLifecycle = lifecycle },
            spec = {
                npcID = "npc-typed-parity",
                context = tacticalContext,
            },
        }
        PNC.ConvoEngine.DialogueInput = {
            Internal = {
                Suggestions = Suggestions,
                audit = function() end,
                attachInteractionEnvelope = function() end,
            },
        }
        local Input = PNC.ConvoEngine.DialogueInput
        T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Interpretation.lua"
        )
        local typedFrame = T.truthy(Input.Internal.TacticalFrameForTyped(
            tacticalView, "Take them!", tacticalContext
        ), "typed tactical utterance resolves to the active canonical offer frame")
        T.equal(typedFrame.action, "COMBAT_ENGAGE",
            "typed equivalent converges on the same combat engage action")
        T.equal(typedFrame.origin.eventRef, eventRef,
            "typed equivalent remains guarded by the current encounter event")
        local barkContext = {}
        for key, value in pairs(tacticalContext) do barkContext[key] = value end
        barkContext.presentationClass = "BARK"
        T.equal(Input.Internal.TacticalFrameForTyped(
            tacticalView, "Take them.", barkContext
        ), nil, "ordinary bark context cannot reinterpret text as tactical command")

        local ok, reason = Plan.Build({
            dialogueAct = "REACT",
            sourcePoolID = "semantic.combat.invalid",
            presentationClass = "CHATBOT",
            segments = {
                { kind = "literal", text = "bad class" },
            },
        })
        T.falsy(ok, "unknown presentation class is rejected by plan authority")
        T.equal(reason, "response_plan_presentation_class_invalid",
            "invalid class has stable validation reason")

        -- Equal-priority named-firearm variants must rotate rather than repeat the
        -- exact boast every eligible kill.
        Catalog.ResetSelections()
        local context = {
            npcID = "npc-antirepeat",
            combatWeaponFamily = "firearm",
            combatSkillBand = "high",
            combatWeaponNamed = true,
        }
        local first = T.truthy(Catalog.Select(
            "semantic.combat.kill.killer.aggressive",
            context,
            "antirepeat-seed"
        ), "first named firearm variant selects")
        local second = T.truthy(Catalog.Select(
            "semantic.combat.kill.killer.aggressive",
            context,
            "antirepeat-seed"
        ), "second named firearm variant selects")
        T.truthy(first.id ~= second.id,
            "equal-priority combat variants rotate instead of repeating")
        T.contains(first.id, "wk_kk_agg_fn_",
            "first anti-repeat selection stays in grounded firearm family")
        T.contains(second.id, "wk_kk_agg_fn_",
            "second anti-repeat selection stays in grounded firearm family")
    end)

    T.test("semantic_combat_reaction_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = { ConvoEngine = {} }
        require("tests.dialogue_test_loader").loadAll()
        local Reactions = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )

        local styles = {
            "aggressive", "supportive", "shaken", "brave",
            "reserved", "cold", "practical",
        }
        local firstTextByStyle = {}

        local function resolve(role, style, eventID)
            local eventType = role == "killer"
                and "zombie_kill_self" or "zombie_kill_witnessed"
            local result = Reactions.Resolve({
                eventType = eventType,
                eventID = eventID,
                npcID = "npc-catalog",
                act = "REACT",
                topic = "combat",
                context = {
                    eventType = eventType,
                    eventRef = eventID,
                    combatReactionRole = role,
                    combatReactionStyle = style,
                    combatReactionMood = style == "shaken" and "panicked" or "steady",
                    combatPressure = "several",
                    killerActorKind = role == "killer" and "npc" or "player",
                    factRefs = { eventID },
                    semanticEventFacts = {
                        [eventID] = {
                            eventRef = eventID,
                            authoritative = true,
                            disclosure = "player",
                            summary = "a zombie was killed nearby",
                            happened = "a zombie was killed nearby",
                            quantity = "5 zombies are still close enough to matter.",
                            health = "I'm okay.",
                            nextAction = "Clear the nearby zombies before we relax.",
                        },
                    },
                },
            })
            T.truthy(result, role .. "/" .. style .. " resolves")
            T.truthy(string.find(
                result.realizationFamily,
                "semantic.combat.kill." .. role .. "." .. style,
                1,
                true
            ), role .. "/" .. style .. " uses its bounded pool")
            T.equal(#(result.offerIDs or {}), 4,
                role .. "/" .. style .. " exposes grounded follow-ups")
            T.truthy(result.fallback and result.fallback ~= "",
                role .. "/" .. style .. " has authored fallback text")
            return result
        end

        for _, role in ipairs({ "witness", "killer" }) do
            for _, style in ipairs(styles) do
                local eventID = "event:kill:" .. role .. ":" .. style
                local first = resolve(role, style, eventID)
                local repeated = resolve(role, style, eventID)
                T.equal(first.realizationFamily,
                    "semantic.combat.kill." .. role .. "." .. style,
                    role .. "/" .. style .. " stays in one semantic family")
                T.equal(repeated.realizationFamily, first.realizationFamily,
                    role .. "/" .. style .. " repeat stays in same semantic family")
                firstTextByStyle[role .. ":" .. style] = first.fallback

                local texts = {
                    [first.fallback] = true,
                    [repeated.fallback] = true,
                }
                for index = 1, 18 do
                    local varied = resolve(
                        role,
                        style,
                        eventID .. ":" .. tostring(index)
                    )
                    texts[varied.fallback] = true
                end
                local count = 0
                for _ in pairs(texts) do count = count + 1 end
                T.truthy(count >= 2,
                    role .. "/" .. style .. " exposes more than one deterministic variant")
            end
        end

        T.truthy(
            firstTextByStyle["witness:supportive"]
                ~= firstTextByStyle["witness:cold"],
            "relationship/personality styles do not collapse to one witness line"
        )
        T.truthy(
            firstTextByStyle["killer:shaken"]
                ~= firstTextByStyle["killer:aggressive"],
            "mood/personality styles do not collapse to one killer line"
        )
    end)

    T.test("semantic_combat_reaction_profile", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local styleVariant = "neutral"
        PNC = {
            ConvoEngine = {
                SpeechStyleContext = {
                    Resolve = function()
                        return { variant = styleVariant }
                    end,
                },
            },
            NPCTraitContext = {
                Collect = function(record)
                    return record.npcTraits or {}
                end,
            },
        }

        local Profile = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatReactionProfile.lua"
        )

        local function build(spec)
            spec = spec or {}
            local personality = nil
            if not spec.noPersonality then
                personality = {
                    aggression = spec.aggression or 0.5,
                    bravery = spec.bravery or 0.5,
                    compassion = spec.compassion or 0.5,
                    sociability = spec.sociability or 0.5,
                    materialism = spec.materialism or 0.5,
                    socialStyle = spec.socialStyle or "neutral",
                }
            end
            local record = {
                id = "npc",
                npcTraits = spec.traits or {},
                conditionStats = {
                    panic = spec.panic or 0,
                    stress = spec.stress or 0,
                },
                health = { current = 100, max = 100, state = "normal" },
                social = {
                    personality = personality,
                    relationships = {
                        ["player:p1"] = {
                            state = spec.relationshipState or "unknown",
                            approval = spec.approval or 0,
                            familiarity = spec.familiarity or 0,
                        },
                    },
                },
                runtime = {
                    zombieObservation = {
                        band = spec.pressure or "few",
                        nearbyCount = spec.nearbyCount or 2,
                    },
                },
            }
            styleVariant = spec.speechVariant or "neutral"
            return Profile.Build(record, "player:p1", {
                role = spec.role or "witness",
                actorKind = spec.actorKind or "player",
                temporaryDemeanor = spec.temporaryDemeanor,
            }), record
        end

        T.equal(build({ relationshipState = "enemy" }).combatReactionStyle,
            "cold", "enemy relationship wins reaction style")
        T.equal(build({ relationshipState = "enemy", compassion = 0.9, traits = { pnc_friendly = true } }).combatReactionStyle,
            "cold", "enemy relationship is not overridden by compassion/friendly precedence")
        T.equal(build({ panic = 80, bravery = 0.4 }).combatReactionStyle,
            "shaken", "panic and low bravery produce shaken response")
        T.equal(build({ aggression = 0.9 }).combatReactionStyle,
            "aggressive", "high aggression produces aggressive response")
        T.equal(build({
            noPersonality = true, traits = { pnc_berserker = true },
        }).combatReactionStyle, "aggressive",
            "traits-only actor derives aggressive baseline once via DispositionProjection")
        T.equal(build({
            traits = { pnc_berserker = true }, aggression = 0.2,
        }).combatReactionStyle, "practical",
            "berserker trait does not override or double-count resolved numeric aggression")
        T.equal(build({
            traits = { pnc_cowardly = true }, pressure = "horde",
            bravery = 0.8,
        }).combatReactionStyle, "brave",
            "cowardly trait does not override resolved high numeric bravery")
        T.equal(build({
            traits = { pnc_veteran = true }, bravery = 0.4,
        }).combatReactionStyle, "practical",
            "veteran trait does not force brave when resolved numeric bravery disagrees")
        T.equal(build({
            compassion = 0.9, relationshipState = "friend",
        }).combatReactionStyle, "supportive",
            "compassion and warm relationship produce supportive response")
        T.equal(build({ bravery = 0.9 }).combatReactionStyle,
            "brave", "high numeric bravery produces brave response without veteran trait")
        T.equal(build({
            sociability = 0.25,
        }).combatReactionStyle, "reserved",
            "low resolved sociability produces reserved response")

        local modulated, modRecord = build({
            bravery = 0.72,
            temporaryDemeanor = { vigilanceFear = 45, confidencePressure = 40 },
        })
        T.equal(modulated.combatReactionStyle, "shaken",
            "temporaryDemeanor modulates effectiveDisposition into shaken style")
        T.equal(modulated.allyWarnStyle, "shaken",
            "allyWarnStyle derives from the same resolved disposition projection")
        T.equal(modRecord.social.personality.bravery, 0.72,
            "temporaryDemeanor modulation never mutates stored social.personality")

        local practical = build({ pressure = "horde", nearbyCount = 9 })
        T.equal(practical.combatReactionStyle, "practical",
            "neutral profile stays practical")
        T.equal(practical.combatPressure, "horde", "pressure is projected")
        T.equal(practical.nearbyZombieCount, 9, "nearby count is projected")
        T.truthy(string.find(practical.nextAction, "surrounded", 1, true),
            "horde pressure changes grounded next action")
        T.equal(practical.schema, "semantic.combat.reaction_profile.v1",
            "profile schema is bounded and explicit")
        T.equal(practical.provenance.disposition, "DispositionProjection",
            "provenance records DispositionProjection ownership")
    end)

    T.test("semantic_combat_reaction_service", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local sends = {}
        local queryCount = 0
        local bodies = {}
        local records = {}
        for i = 1, 3 do
            records[i] = {
                id = "npc" .. tostring(i),
                alive = true,
                x = i + 1,
                y = 0,
                z = 0,
                style = i == 1 and "supportive" or "practical",
                runtime = {
                    zombieObservation = {
                        band = "several",
                        nearbyCount = 5,
                    },
                },
            }
            bodies[records[i].id] = {
                isDead = function() return false end,
            }
        end

        local player = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "tester" end,
        }
        local zombie = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Const = { ZOMBIE_TARGET_RADIUS = 12 },
            Core = {
                Now = function() return now end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return dx * dx + dy * dy
                end,
            },
            Registry = {
                GetLiveZombie = function(id) return bodies[id] end,
            },
            SpatialIndex = {
                QueryNPCs = function()
                    queryCount = queryCount + 1
                    return records
                end,
                QueryPlayers = function()
                    return { player }
                end,
            },
            Perception = {
                CanSeeWorldObject = function() return true end,
            },
            Network = {
                SendConversationRelationshipForNPC = function(
                    targetPlayer, npcID, reason, payload
                )
                    sends[#sends + 1] = {
                        player = targetPlayer,
                        npcID = npcID,
                        reason = reason,
                        payload = payload,
                    }
                    return true
                end,
            },
            SocialEventHooks = {
                ResolvePlayerKey = function() return "player:p1" end,
            },
            ConvoEngine = {
                CombatReactionProfile = {
                    Build = function(record, _, options)
                        return {
                            combatReactionRole = options.role,
                            combatReactionStyle = record.style or "practical",
                            combatReactionMood = "steady",
                            combatPressure = "several",
                            killerActorKind = options.actorKind,
                            relationshipState = "friend",
                            relationshipTier = "warm",
                            socialStyle = "friendly",
                            healthState = "okay",
                            health = "I'm okay.",
                            nextAction = "Clear the nearby zombies before we relax.",
                            quantity = "5 zombies are still close enough to matter.",
                            nearbyZombieCount = 5,
                        }
                    end,
                },
            },
            ConvoEngine = {
                SocialReactions = {
                    Resolve = function(spec)
                        local c = spec.context
                        return {
                            fallback = c.combatReactionRole == "killer"
                                and c.combatWeaponNamed == true
                                and "This {combatWeaponDisplayName} works."
                                or c.combatReactionStyle == "supportive"
                                    and "Good one. You okay?"
                                    or "Good. Check the area.",
                            semanticAct = "REACT",
                            topic = "combat",
                            responsePlanID = "semantic.combat.kill."
                                .. c.combatReactionRole .. "."
                                .. c.combatReactionStyle,
                            realizationFamily = "semantic.combat.kill."
                                .. c.combatReactionRole .. "."
                                .. c.combatReactionStyle,
                            realizationID = "semantic.test",
                            offerIDs = {
                                "semantic.followup.event.happened",
                                "semantic.followup.event.quantity",
                                "semantic.followup.event.health",
                                "semantic.followup.event.next",
                            },
                            }
                        end,
                    },
                },
        }

        local Service = T.load(
            "ProjectHoomans", "server",
            "PNC/ConvoEngine/PNC_SemanticCombatReactionService.lua"
        )

        local emitted, reason = Service.OnPlayerKill(player, zombie, { now = now })
        T.equal(emitted, 2, "player kill is bounded to two nearby speakers")
        T.equal(reason, "semantic_reaction_emitted", "player reaction reason")
        T.equal(queryCount, 1, "player kill performs one spatial NPC query")
        T.equal(#sends, 2, "only two presentation sends occur")
        T.equal(sends[1].reason, "zombie_kill_witnessed",
            "routine kill uses ephemeral semantic event type")
        T.equal(sends[1].payload.meaningful, false,
            "routine kill interaction is not marked meaningful")
        T.equal(sends[1].payload.transientInteraction, true,
            "routine kill follow-up context is live-only")
        T.equal(sends[1].payload.ambientFlavor.memoryEligible, false,
            "routine kill speech is not memory eligible")
        T.equal(sends[1].payload.ambientFlavor.llmEligible, false,
            "routine kill does not invoke expensive LLM generation")
        T.equal(sends[1].payload.ambientFlavor.presentationClass, "BARK",
            "routine kill is explicitly non-blocking combat chatter")
        T.equal(
            sends[1].payload.ambientFlavor.context.combatMoment.schema,
            "semantic.combat.moment.v1",
            "routine kill carries the unified bounded combat-moment contract"
        )
        T.equal(
            sends[1].payload.ambientFlavor.context.combatMoment.kind,
            "kill",
            "kill reaction moment identifies its authoritative event kind"
        )
        T.equal(#sends[1].payload.ambientFlavor.offerIDs, 4,
            "kill reaction exposes grounded follow-ups")
        T.equal(
            sends[1].payload.semanticEventFacts[sends[1].payload.eventID].quantity,
            "5 zombies are still close enough to matter.",
            "quantity follow-up is grounded"
        )
        T.falsy(PNC.SocialEvents,
            "routine semantic reaction requires no SocialEvents mutation owner")
        for _, record in ipairs(records) do
            T.falsy(record.runtime.semanticCombatReaction,
                "unified arbiter replaces the old per-record kill throttle")
        end

        now = 1200
        local coalesced, coalescedReason = Service.OnPlayerKill(
            player, zombie, { now = now }
        )
        T.equal(coalesced, 0, "rapid kill does not fan out again")
        T.equal(coalescedReason, "reaction_coalesced", "rapid reaction is coalesced")
        T.equal(queryCount, 1, "coalesced kill skips even the spatial witness query")
        T.equal(#sends, 2, "coalesced kill sends no presentation")

        now = 2000
        local cooldown, cooldownReason = Service.OnPlayerKill(
            player, zombie, { now = now }
        )
        T.equal(cooldown, 0, "global cooldown suppresses repeated speech")
        T.equal(cooldownReason, "reaction_coalesced",
            "global cooldown skips the whole reaction fanout")
        T.equal(queryCount, 1,
            "coalesced kill performs no spatial query or presentation work")
        T.equal(#sends, 2, "global cooldown sends no presentation")

        now = 7000
        local later = Service.OnPlayerKill(player, zombie, { now = now })
        T.equal(later, 2, "eligible speakers can react again after cooldown")
        T.equal(#sends, 4, "only eligible cooldown-expired speeches are sent")
        local laterFact = sends[3].payload.semanticEventFacts[
            sends[3].payload.eventID
        ]
        T.equal(laterFact.killBurstCount, 3,
            "suppressed kills coalesce into the next spoken event fact")

        Service.ResetRuntime()
        for _, record in ipairs(records) do
            record.runtime.semanticCombatReaction = nil
        end
        sends = {}
        PNC.Skills = {
            ResolveWeaponSkill = function() return "LongBlade" end,
            GetLevel = function() return 6 end,
        }
        local machete = {
            getFullType = function() return "Base.Machete" end,
            getDisplayName = function() return "Machete" end,
        }
        now = 10000
        local npcListeners, npcReason = Service.OnNPCKill(records[1], zombie, {
            now = now,
            attackType = "melee",
            attackKind = "swing",
            weaponItem = machete,
            weaponFullType = "Base.Machete",
            partId = "Head",
            woundType = "cut",
        })
        T.equal(npcListeners, 1, "NPC self-kill speaks to nearby player")
        T.equal(npcReason, "semantic_reaction_emitted", "NPC kill reaction reason")
        T.equal(sends[1].reason, "zombie_kill_self",
            "NPC kill uses the same semantic reaction system")
        T.equal(
            sends[1].payload.ambientFlavor.context.combatReactionRole,
            "killer",
            "NPC kill selects killer-role response family"
        )
        local killContext = sends[1].payload.ambientFlavor.context
        T.equal(killContext.combatWeaponFamily, "long_blade",
            "NPC kill semantics receive normalized actual weapon family")
        T.equal(killContext.combatWeaponSkill, "LongBlade",
            "NPC kill semantics reuse existing weapon-skill authority")
        T.equal(killContext.combatSkillBand, "high",
            "NPC kill semantics receive bounded actual skill band")
        T.equal(killContext.combatHitZone, "head_neck",
            "NPC kill semantics receive authoritative hit zone")
        T.equal(killContext.combatWeaponDisplayName, "Machete",
            "safe actual weapon display name is available as optional flavor")
        T.equal(killContext.combatMoment.weaponFullType, "Base.Machete",
            "bounded internal combat moment retains authoritative weapon provenance")
        T.equal(killContext.combatMoment.woundType, "cut",
            "bounded combat moment retains authoritative wound type")
        T.equal(sends[1].payload.ambientFlavor.text, "This Machete works.",
            "safe actual weapon name is substituted before player presentation")
        T.falsy(string.find(
            sends[1].payload.ambientFlavor.text, "Base.", 1, true
        ), "internal item type never leaks through named-weapon flavor")

        Service.ResetRuntime()
        sends = {}
        now = 16000
        local hostileTarget = {
            id = "human-target",
            alive = false,
            x = 2,
            y = 0,
            z = 0,
        }
        local humanListeners, humanReason = Service.OnNPCHumanKill(
            records[1],
            hostileTarget,
            nil,
            {
                now = now,
                attackType = "ranged",
                attackKind = "ranged",
                weaponItem = {
                    getFullType = function() return "Base.Pistol" end,
                    getDisplayName = function() return "M9 Pistol" end,
                },
                weaponFullType = "Base.Pistol",
                partId = "Torso_Upper",
                woundType = "bullet",
                hostilityReason = "enemy",
            }
        )
        T.equal(humanListeners, 1, "hostile-human self-kill speaks to nearby player")
        T.equal(humanReason, "semantic_reaction_emitted",
            "hostile-human kill uses the semantic combat reaction service")
        T.equal(sends[1].reason, "hostile_npc_kill_self",
            "hostile-human kill uses a distinct event type")
        local humanContext = sends[1].payload.ambientFlavor.context
        T.equal(humanContext.combatMoment.targetKind, "human_npc",
            "hostile-human combat moment cannot masquerade as zombie kill")
        T.equal(
            sends[1].payload.ambientFlavor.llmEligible,
            false,
            "routine hostile-human kill bark remains non-LLM"
        )
        T.equal(
            sends[1].payload.ambientFlavor.memoryEligible,
            false,
            "routine hostile-human kill bark remains non-memory"
        )
    end)

    T.test("semantic_combat_response_surface", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {}, Network = { ClientState = {
            playerContext = { characterUUID = "player-one" },
            snapshots = {
                ["npc-a"] = { id = "npc-a", activeBehavior = "FollowOwner" },
            },
        } } }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
            require("tests.dialogue_test_loader").loadAll()
        local Reactions = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Social/Reaction.lua"
        )
        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity.lua"
        )
        local Suggestions = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/Suggestions.lua"
        )

        local submitted
        PNC.ConvoEngine.DialogueInput = {
            Internal = {
                RouterFor = function(view)
                    view._router = view._router or { state = { sequence = 7 } }
                    return view._router
                end,
                ShallowContext = function(view)
                    return view.spec.context
                end,
            },
            SubmitSemanticFrame = function(view, frame, options)
                submitted = { view = view, frame = frame, options = options }
                return true, "accepted"
            end,
        }

        local Surface = T.load(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/CombatResponseSurface.lua"
        )

        local clock = 1000
        local conversationOpen = false
        local shows, hides, syncs = 0, 0, 0
        Surface.SetClock(function() return clock end)
        Surface.SetConversationProbe(function() return conversationOpen end)
        Surface.SetUIAdapter({
            Show = function(model)
                shows = shows + 1
                T.truthy(model and #model.rows == 3,
                    "combat surface adapter receives three tactical rows")
                return true
            end,
            Hide = function()
                hides = hides + 1
                return true
            end,
            Sync = function()
                syncs = syncs + 1
                return true
            end,
        })

        local eventRef = "social:zombie_horde_encounter:npc-a:3000:1"
        local resolved = T.truthy(Reactions.Resolve({
            eventType = "zombie_horde_encounter",
            eventID = eventRef,
            npcID = "npc-a",
            act = "QUESTION",
            topic = "combat",
            context = {
                eventType = "zombie_horde_encounter",
                eventRef = eventRef,
                hordePhase = "started",
                combatTacticalPrompt = true,
                presentationClass = "TACTICAL_PROMPT",
                combatReactionStyle = "practical",
                factRefs = { eventRef },
                semanticEventFacts = {
                    [eventRef] = {
                        eventRef = eventRef,
                        authoritative = true,
                        disclosure = "player",
                        summary = "a zombie horde was detected",
                        quantity = "8 zombies are close enough to matter.",
                    },
                },
            },
        }), "tactical prompt resolves for surface")

        local receive = {
            npcID = "npc-a",
            eventID = eventRef,
            eventType = "zombie_horde_encounter",
            ambientFlavor = {
                npcID = "npc-a",
                eventRef = eventRef,
                responsePlanID = resolved.responsePlanID,
                poolID = resolved.realizationFamily,
                realizationID = resolved.realizationID,
                offerIDs = resolved.offerIDs,
                factRefs = { eventRef },
                act = "QUESTION",
                topic = "combat",
                ttlMs = 5000,
            },
            context = {
                npcID = "npc-a",
                eventRef = eventRef,
                presentationClass = "TACTICAL_PROMPT",
                combatTacticalPrompt = true,
                offerIDs = resolved.offerIDs,
                factRefs = { eventRef },
                semanticEventFacts = {
                    [eventRef] = {
                        eventRef = eventRef,
                        authoritative = true,
                        disclosure = "player",
                        summary = "a zombie horde was detected",
                        quantity = "8 zombies are close enough to matter.",
                    },
                },
            },
        }

        local observed, reason = Surface.ObserveReceive(receive)
        T.truthy(observed, "closed-conversation tactical prompt is projected")
        T.equal(reason, "combat_surface_shown",
            "closed prompt chooses the compact combat surface")
        local snapshot = T.truthy(Surface.Snapshot(), "surface exposes bounded snapshot")
        T.equal(#snapshot.rows, 3, "surface snapshot has exactly tactical choices")
        T.equal(snapshot.rows[1].id, "semantic.combat.horde.choice.engage",
            "surface row comes from canonical tactical offer")
        T.truthy(snapshot.uiVisible, "surface is visible while conversation is closed")
        T.truthy(shows >= 1, "UI adapter was asked to show")

        local accepted, submitReason = Surface.Submit(
            "semantic.combat.horde.choice.engage"
        )
        T.truthy(accepted, "compact tactical row submits")
        T.equal(submitReason, "accepted", "compact submit returns semantic result")
        T.truthy(submitted and submitted.view.headless == true,
            "compact surface submits through a headless semantic host")
        T.equal(submitted.frame.action, "COMBAT_ENGAGE",
            "compact surface submits the canonical typed action frame")
        T.equal(submitted.frame.origin.eventRef, eventRef,
            "compact surface preserves encounter event guard")
        T.truthy(submitted.options.transientCombatSurface,
            "compact submit marks only presentation suppression")
        T.equal(Surface.Snapshot(), nil,
            "accepted compact choice closes its local prompt immediately")

        submitted = nil
        conversationOpen = true
        clock = 2000
        local openObserved, openReason = Surface.ObserveReceive(receive)
        T.truthy(openObserved, "same semantic prompt remains available to conversation")
        T.equal(openReason, "conversation_owns_prompt",
            "full conversation suppresses the compact duplicate surface")
        T.falsy(Surface.Snapshot().uiVisible,
            "compact surface is hidden while full conversation owns the prompt")
        conversationOpen = false
        Surface.OnTick()
        T.truthy(Surface.Snapshot().uiVisible,
            "compact surface reappears if conversation closes before resolution")

        local invalidated = Surface.ApplyAuthorityState({
            eventRef = eventRef,
            active = true,
            intent = "engage",
            reason = "intent_resolved",
        })
        T.truthy(invalidated, "authoritative implicit engage invalidates prompt")
        T.equal(Surface.Snapshot(), nil,
            "implicit authority resolution removes stale compact choices")

        clock = 3000
        Surface.ObserveReceive(receive)
        T.truthy(Surface.Snapshot(), "third prompt is active for timeout case")
        clock = 9001
        Surface.OnTick()
        T.equal(Surface.Snapshot(), nil, "expired tactical prompt is removed")

        local preflightSource = T.read(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Preflight.lua"
        )
        local commitSource = T.read(
            "ProjectHoomans", "client",
            "PNC/ConvoEngine/Dialogue/Input_Lifecycle_Submission_Single_Commit.lua"
        )
        T.contains(preflightSource, "semanticTransientSurface",
            "transient presentation flag survives semantic preflight")
        T.contains(commitSource, "skipInputPresentation = transientSemanticSurface",
            "compact semantic click does not fabricate a chat transcript line")
        T.contains(commitSource, "deferResponse = transientSemanticSurface",
            "compact semantic click does not queue a duplicate chatbot acknowledgement")
        T.contains(commitSource, "not transientSemanticSurface",
            "compact semantic click skips conversation-only suggestion refresh")

        T.truthy(hides >= 2, "surface adapter receives bounded hide transitions")
    end)

    T.test("semantic_combat_weapon_context", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        PNC = {
            ConvoEngine = {},
            Skills = {
                ResolveWeaponSkill = function(_, fullType, attackType)
                    local value = string.lower(tostring(fullType or ""))
                    if attackType == "ranged" then return "Aiming" end
                    if string.find(value, "machete", 1, true) then return "LongBlade" end
                    if string.find(value, "axe", 1, true) then return "Axe" end
                    if string.find(value, "spear", 1, true) then return "Spear" end
                    if string.find(value, "bat", 1, true) then return "LongBlunt" end
                    return "Strength"
                end,
                GetLevel = function(record, skillID)
                    return record.levels and record.levels[skillID] or 0
                end,
            },
        }
        local Weapon = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatWeaponContext.lua"
        )

        local record = { levels = { Aiming = 8, LongBlade = 5 } }
        local pistol = {
            getFullType = function() return "Base.Pistol" end,
            getDisplayName = function() return "M9 Pistol" end,
        }
        local firearm = Weapon.Build(record, {
            weaponItem = pistol,
            attackType = "ranged",
            partId = "Head",
            woundType = "gunshot",
            source = "test",
        })
        T.equal(firearm.weaponFamily, "firearm", "ranged hit normalizes to firearm")
        T.equal(firearm.weaponSkill, "Aiming", "firearm reuses Aiming skill authority")
        T.equal(firearm.weaponSkillLevel, 8, "actual skill level is projected")
        T.equal(firearm.weaponSkillBand, "high", "skill level has bounded band")
        T.equal(firearm.hitZone, "head_neck", "head hit uses head/neck semantic zone")
        T.equal(firearm.weaponDisplayName, "M9 Pistol",
            "human-readable actual item display name is retained")
        T.truthy(firearm.weaponNameEligible, "safe display name is eligible")

        local machete = {
            getFullType = function() return "Base.Machete" end,
            getDisplayName = function() return "Machete" end,
        }
        local blade = Weapon.Build(record, {
            weaponItem = machete,
            attackType = "melee",
            partId = "Torso_Upper",
            woundType = "cut",
        })
        T.equal(blade.weaponFamily, "long_blade", "machete uses existing weapon skill map")
        T.equal(blade.hitZone, "torso", "torso blade hit cannot claim a head result")

        local rawName = {
            getFullType = function() return "ExampleMod.CustomCarbine" end,
            getDisplayName = function() return "ExampleMod.CustomCarbine" end,
        }
        local modded = Weapon.Build({ levels = { Aiming = 1 } }, {
            weaponItem = rawName,
            attackType = "ranged",
        })
        T.equal(modded.weaponFamily, "firearm",
            "unknown modded ranged weapon degrades to firearm family")
        T.equal(modded.weaponDisplayName, nil,
            "module-qualified internal item ID is never eligible as display flavor")
        T.falsy(modded.weaponNameEligible, "unsafe raw item name is suppressed")

        local bare = Weapon.Build({ levels = { Strength = 3 } }, {
            attackType = "melee",
        })
        T.equal(bare.weaponFamily, "unarmed", "missing actual weapon is unarmed")
        T.equal(bare.weaponDisplayName, nil, "unarmed context has no invented weapon")
    end)

    T.test("semantic_combat_weapon_selection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = { ConvoEngine = {} }
        require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Catalog = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )
            require("tests.dialogue_test_loader").loadAll()

        local function explain(pool, context, salt)
            local result = Catalog.ExplainSelection(pool, context, salt or "b5")
            T.truthy(result and result.ok, "selection explanation is available")
            return result
        end

        local blade = explain("semantic.combat.kill.killer.aggressive", {
            npcID = "npc-blade",
            combatWeaponFamily = "long_blade",
            combatHitZone = "head_neck",
            combatSkillBand = "trained",
            combatWeaponNamed = true,
        }, "blade-head")
        T.equal(blade.selectedID,
            "wk_kk_agg_bh",
            "aggressive head blade kill selects grounded gore family")

        local torsoBlade = explain("semantic.combat.kill.killer.aggressive", {
            npcID = "npc-blade-torso",
            combatWeaponFamily = "long_blade",
            combatHitZone = "torso",
            combatSkillBand = "trained",
            combatWeaponNamed = true,
        }, "blade-torso")
        T.falsy(string.find(tostring(torsoBlade.selectedID), "_bh", 1, true),
            "torso blade kill cannot select head/teeth family")

        local firearm = explain("semantic.combat.kill.killer.brave", {
            npcID = "npc-gun",
            combatWeaponFamily = "firearm",
            combatHitZone = "head_neck",
            combatSkillBand = "high",
            combatWeaponNamed = true,
        }, "gun-high")
        T.equal(firearm.selectedID,
            "wk_kk_brv_fh",
            "high-skill brave firearm kill selects sharpshooting family")
        T.falsy(string.find(firearm.selectedID, "blade", 1, true),
            "firearm kill cannot select blade family")

        local nervous = explain("semantic.combat.kill.killer.shaken", {
            npcID = "npc-lowgun",
            combatWeaponFamily = "firearm",
            combatHitZone = "head_neck",
            combatSkillBand = "low",
            combatWeaponNamed = true,
        }, "gun-low")
        T.equal(nervous.selectedID,
            "wk_kk_shk_fl",
            "low-skill shaken firearm kill selects relief/surprise family")

        local unarmed = explain("semantic.combat.kill.killer.practical", {
            npcID = "npc-hands",
            combatWeaponFamily = "unarmed",
            combatHitZone = "head_neck",
            combatSkillBand = "trained",
            combatWeaponNamed = false,
        }, "hands")
        T.equal(unarmed.selectedID,
            "wk_kk_prc_un",
            "unarmed kill has a distinct grounded family")

        local unknown = explain("semantic.combat.kill.killer.practical", {
            npcID = "npc-unknown",
            combatWeaponFamily = "other_melee",
            combatHitZone = "unknown",
            combatSkillBand = "low",
            combatWeaponNamed = false,
        }, "unknown")
        T.equal(unknown.selectedID, "wk_kk_prc_def",
            "unknown/modded melee degrades to existing generic safe fallback")
    end)

    T.test("semantic_command_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Adapter = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticCommandAdapter.lua"
        )

        local commandCalls = {}
        PNC.Client = {
            SendCompanionCommand = function(commandID, npcID, scope, context)
                commandCalls[#commandCalls + 1] = {
                    commandID = commandID,
                    npcID = npcID,
                    scope = scope,
                    context = context,
                }
                return true, "network_queued", { npcID }
            end,
        }

        local follow = Adapter.Dispatch({ action = "FOLLOW" }, {
            npcID = "npc-alice",
            dialogueID = "dialogue-1",
        })
        T.equal(follow.status, "accepted", "follow uses the existing command path")
        T.equal(commandCalls[1].commandID, "follow", "follow command mapping")
        T.equal(commandCalls[1].npcID, "npc-alice", "conversation target is preserved")
        T.equal(commandCalls[1].context.origin, "semantic_dialogue",
            "semantic source is visible to the authoritative adapter")

        local home = Adapter.Resolve({
            action = "GO",
            destination = { category = "HOME" },
        })
        T.equal(home, "return_home", "go home reuses the existing home command")

        local negated = Adapter.Dispatch({
            action = "TAKE",
            modifiers = { negated = true },
        }, { npcID = "npc-alice" })
        T.equal(negated.status, "skipped", "negated actions never dispatch")

        local fetch = Adapter.Dispatch({
            action = "FETCH",
            object = { category = "WATER" },
        }, { npcID = "npc-alice" })
        T.equal(fetch.status, "unmapped",
            "task requests wait for a dedicated downstream task adapter")
        T.equal(#commandCalls, 1, "unmapped actions do not call gameplay transport")

        local campHint = {
            scope = "room",
            siteScope = "room",
            siteID = "room:test",
            roomType = "LIVING_ROOM",
            label = "living room",
            risk = "sheltered",
        }
        local camp = Adapter.Dispatch({ action = "CAMP" }, {
            npcID = "npc-alice",
            scope = "group",
            targets = { "npc-alice", "npc-bob" },
            groupID = "group:test",
            groupTurnID = "turn:1",
            campSiteHint = campHint,
        })
        T.equal(camp.status, "pending",
            "group camp reports transport pending until the server confirms it")
        T.equal(commandCalls[2].commandID, "camp", "camp command mapping")
        T.equal(commandCalls[2].scope, "group", "camp keeps group scope")
        T.equal(commandCalls[2].context.targets[2], "npc-bob",
            "group camp preserves the compact recipient projection")
        T.equal(camp.siteLabel, "living room",
            "camp result preserves the client site label for acknowledgement")

        local singleCamp = Adapter.Dispatch({ action = "CAMP" }, {
            npcID = "npc-alice",
            scope = "single",
            campSiteHint = campHint,
        })
        T.equal(singleCamp.status, "pending",
            "single camp uses the same authoritative command path")
        T.equal(commandCalls[3].commandID, "camp",
            "single camp command mapping")
        T.equal(commandCalls[3].scope, "single",
            "single camp preserves the single-recipient scope")
        T.equal(#commandCalls, 3,
            "single camp creates one bounded transport call")

        local engage = Adapter.Dispatch({
            action = "COMBAT_ENGAGE",
            modifiers = { encounterEpisodeID = "horde:active" },
        }, {
            npcID = "npc-alice",
            requestID = "combat-choice:1",
        })
        T.equal(engage.status, "accepted",
            "combat engage reuses the existing semantic command adapter")
        T.equal(commandCalls[4].commandID, "combat_engage",
            "combat engage maps to transient companion command")
        T.equal(commandCalls[4].context.encounterEpisodeID, "horde:active",
            "active encounter identity reaches command transport")

        local avoid = Adapter.Dispatch({
            action = "COMBAT_AVOID",
            modifiers = { encounterEpisodeID = "horde:active" },
        }, { npcID = "npc-alice" })
        T.equal(avoid.status, "accepted", "combat avoid uses registered command path")
        T.equal(commandCalls[5].commandID, "combat_avoid",
            "combat avoid command mapping")

        local hold = Adapter.Dispatch({
            action = "COMBAT_HOLD",
            modifiers = { encounterEpisodeID = "horde:active" },
        }, { npcID = "npc-alice" })
        T.equal(hold.status, "accepted", "combat hold uses registered command path")
        T.equal(commandCalls[6].commandID, "combat_hold",
            "combat hold command mapping")
        T.equal(#commandCalls, 6,
            "three tactical choices each create one bounded transport call")
    end)

    T.test("semantic_command_collision", function()
        -- Regression & collision test for semantic command parsing, ClausePreParser
        -- competitive raw vs coreText evaluation, VerbFrame alias uniqueness, and
        -- DiscourseResolver unconsumed action-concept guards.
        -- uses shared kernel T
        T.addPackagePaths()

        local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Parser = Semantic.Parser
        local VerbFrameParser = Semantic.VerbFrameParser
        local ClausePreParser = Semantic.ClausePreParser

        require "PNC/ConvoEngine/PNC_SemanticCatalog"
        local DiscourseResolver = require "PNC/ConvoEngine/PNC_SemanticDiscourseResolver"

        -- 1. VerbFrame alias uniqueness audit (prevents verbs like "camp" or "stand"
        --    from silently colliding across incompatible frames).
        local collisions = VerbFrameParser.AuditCollisions()
        T.equal(#collisions, 0, "VerbFrameParser must have zero verb/concept collisions")

        -- 2. Prefix-permutation matrix across BOTH Parser.Parse and Parser.ParseCandidates
        --    (Parser.ParseCandidates is the live in-game Input_Context.lua entry point).
        local COMMAND_CASES = {
            -- CAMP commands with conversational openers, vocatives, modals, and trailing softeners
            { text = "camp here",                                      action = "CAMP" },
            { text = "okay lets camp here",                            action = "CAMP" },
            { text = "ok let's camp here",                             action = "CAMP" },
            { text = "alright let us camp here",                       action = "CAMP" },
            { text = "alright guys, can we camp here",                 action = "CAMP" },
            { text = "hey everyone, let us set up camp here for a bit", action = "CAMP" },
            { text = "well please camp here right now",                action = "CAMP" },
            { text = "so we should camp here",                         action = "CAMP" },
            -- Unpatterned camping phrasing falling back to VerbFrameParser must still be CAMP, never STAY
            { text = "let's go camping over by the gas station",       action = "CAMP" },

            -- STAY / WAIT commands
            { text = "stay here",                                      action = "STAY" },
            { text = "okay wait here",                                 action = "STAY" },
            { text = "alright guys, stay here for a bit",              action = "STAY" },

            -- FOLLOW commands
            { text = "follow me",                                      action = "FOLLOW" },
            { text = "okay follow me",                                 action = "FOLLOW" },
            { text = "alright everyone, please follow me",             action = "FOLLOW" },

            -- GUARD commands
            { text = "guard here",                                     action = "GUARD" },
            { text = "okay guys, guard here",                          action = "GUARD" },

            -- Casual / gamer slang + shorthand wrappers
            { text = "aight yall, lets camp here",                     action = "CAMP" },
            { text = "kk pls follow me",                               action = "FOLLOW" },
            { text = "alr guys, guard here",                           action = "GUARD" },

            -- Mid-combat distance-1 / transposition typos (VerbFrame typo recovery)
            { text = "cmpp here",                                      action = "CAMP" },
            { text = "fllow me",                                       action = "FOLLOW" },
            { text = "gaurd here",                                     action = "GUARD" },
            { text = "stya here",                                      action = "STAY" },
        }

        for i = 1, #COMMAND_CASES do
            local tc = COMMAND_CASES[i]
            Parser.ResetCache()

            local ir = Parser.Parse(tc.text, {})
            assert(type(ir) == "table", "Parser.Parse returns IR for: " .. tc.text)
            T.equal(ir.action, tc.action, "Parser.Parse action for: " .. tc.text)

            Parser.ResetCache()
            local bundle = Parser.ParseCandidates(tc.text, {})
            assert(type(bundle) == "table" and type(bundle.selected) == "table",
                "Parser.ParseCandidates selects candidate for: " .. tc.text)
            T.equal(bundle.selected.ir and bundle.selected.ir.action, tc.action,
                "Parser.ParseCandidates action for: " .. tc.text)
        end

        -- 3. Standalone discourse replies must remain intact (not stripped to empty).
        local STANDALONE_CASES = {
            { text = "okay", intent = "ACCEPT" },
            { text = "yes",  intent = "ACCEPT" },
        }
        for i = 1, #STANDALONE_CASES do
            local tc = STANDALONE_CASES[i]
            Parser.ResetCache()
            local ir = Parser.Parse(tc.text, {})
            T.equal(ir.intent, tc.intent, "Standalone intent preserved for: " .. tc.text)
            T.equal(ir.action, nil, "Standalone reply has no action for: " .. tc.text)
        end
        T.equal(ClausePreParser.Analyze("alright").coreText, "alright",
            "Standalone opener 'alright' is not stripped to empty")

        -- 4. ClausePreParser peels opener + group vocative + modal + trailing softener cleanly.
        local frame = ClausePreParser.Analyze("alright guys, can we please camp here for a bit")
        T.equal(frame.coreText, "camp here", "ClausePreParser peels multi-layer wrapper cleanly")
        T.equal(frame.audienceScope and frame.audienceScope.scope, "GROUP",
            "ClausePreParser detects GROUP scope after leading opener")

        -- 5. Negation must not invert into positive FOLLOW.
        Parser.ResetCache()
        local negIR = Parser.Parse("don't follow me", {})
        assert(type(negIR) == "table" and negIR.action ~= "FOLLOW",
            "Negated follow command must not resolve to positive FOLLOW")

        -- 6. DiscourseResolver unconsumed action-concept guard:
        --    A higher-confidence verb_frame STAY fallback must lose to an exact CAMP
        --    candidate when the utterance explicitly contains the CAMP concept.
        local syntheticBundle = {
            rawText = "okay lets camp here",
            normalizedText = "okay lets camp here",
            candidates = {
                {
                    patternID = "core.verbframe.WAIT",
                    pass = "verb_frame",
                    exact = false,
                    confidence = 0.86,
                    score = 0.86,
                    priority = 50,
                    match = { unmatchedCount = 1, unresolvedCount = 0, ambiguousCount = 0 },
                    ir = Semantic.IR.New({
                        rawText = "okay lets camp here",
                        normalizedText = "okay lets camp here",
                        intent = "REQUEST",
                        speechAct = "REQUEST",
                        action = "STAY",
                        confidence = 0.86,
                        analysis = { concepts = { { id = "CAMP" } } },
                    }),
                },
                {
                    patternID = "hoomans.command.camp.here",
                    pass = "exact",
                    exact = true,
                    confidence = 0.78,
                    score = 0.78,
                    priority = 170,
                    match = { unmatchedCount = 0, unresolvedCount = 0, ambiguousCount = 0 },
                    ir = Semantic.IR.New({
                        rawText = "okay lets camp here",
                        normalizedText = "okay lets camp here",
                        intent = "REQUEST",
                        speechAct = "REQUEST",
                        action = "CAMP",
                        confidence = 0.78,
                        analysis = { concepts = { { id = "CAMP" } } },
                    }),
                },
            },
        }

        local selectedIR, diag = DiscourseResolver.Select(syntheticBundle, {}, {}, {})
        assert(type(selectedIR) == "table", "DiscourseResolver returns selected IR")
        T.equal(selectedIR.action, "CAMP",
            "Unconsumed CAMP concept penalizes STAY fallback so CAMP wins")
        assert(type(diag) == "table" and type(diag.rows) == "table" and #diag.rows == 2,
            "DiscourseResolver diagnostics include both ranked rows")
        local sawPenaltyEvidence = false
        for i = 1, #diag.rows do
            local row = diag.rows[i]
            if row.action == "STAY" and type(row.evidence) == "table" then
                for j = 1, #row.evidence do
                    if row.evidence[j] == "unconsumed_action_concept:CAMP" then
                        sawPenaltyEvidence = true
                    end
                end
            end
        end
        T.equal(sawPenaltyEvidence, true,
            "STAY fallback row records unconsumed_action_concept:CAMP penalty evidence")

        -- 7. Normalizer slang & PZ survival vocabulary expansion
        local normSlang = Semantic.Normalizer.Normalize("aight yall watch for zeds and grab grub", {})
        T.equal(normSlang.normalizedText, "alright you all watch for zombies and grab food",
            "Normalizer expands casual & PZ survival slang tokens")

        -- 8. Registry inverted pattern index prunes irrelevant patterns while preserving matches
        local idxStats = Semantic.Registry.GetPatternIndexStats()
        assert(idxStats.totalPatterns > 20, "Registry has patterns loaded")
        assert(idxStats.anchoredCount > 0, "Registry inverted index anchored patterns")
        local campNorm = Semantic.Normalizer.Normalize("camp here", {})
        local campSyms = Semantic.ConceptMatcher.Build(campNorm, { enableFuzzy = false })
        local prunedPatterns = Semantic.Registry.GetCandidatePatterns(campSyms, campNorm)
        assert(#prunedPatterns < idxStats.totalPatterns,
            "Inverted pattern index prunes irrelevant patterns for 'camp here'")

        -- 9. Pre-compiled pattern rules are cached on first match and reused
        local samplePattern = Semantic.Registry.GetPatterns()[1]
        Semantic.PatternMatcher.Match(samplePattern, campSyms, campNorm)
        assert(type(samplePattern._compiledRules) == "table",
            "PatternMatcher caches compiled rules on the pattern")
        assert(type(samplePattern._minRequiredSymbols) == "number",
            "PatternMatcher caches minimum required symbol count")

        -- 10. Tier-3 IntentClassifier slot extraction keeps spatial/source/quantity slots
        local slotNorm = Semantic.Normalizer.Normalize("hole up in that clinic", {})
        local campSlots = Semantic.IntentClassifier.ExtractImplicitSlots(slotNorm, "CAMP")
        T.equal(campSlots.destination and campSlots.destination.text, "clinic",
            "CAMP-like Tier-3 result extracts destination slot")
        local fetchNorm = Semantic.Normalizer.Normalize("grab food from the kitchen", {})
        local fetchSlots = Semantic.IntentClassifier.ExtractImplicitSlots(fetchNorm, "FETCH")
        T.equal(fetchSlots.source and fetchSlots.source.text, "kitchen",
            "FETCH-like Tier-3 result extracts source slot")

        -- 11. Caller-owned options table is never mutated by the parser
        local callerOpts = {}
        Parser.ResetCache()
        Parser.ParseCandidates("camp here", callerOpts)
        T.equal(callerOpts._preNormalized, nil, "Parser does not mutate caller options")

        -- 12. Missed-utterance telemetry is opt-in, bounded, and records only misses
        Parser.ResetMissedUtterances()
        Parser.SetTelemetryEnabled(false)
        Parser.ResetCache()
        Parser.ParseCandidates("xqzv blorp wibble", {})
        T.equal(#Parser.GetMissedUtterances(), 0, "Telemetry disabled records nothing")
        Parser.SetTelemetryEnabled(true)
        Parser.ResetCache()
        Parser.ParseCandidates("xqzv blorp wibble", {})
        Parser.ResetCache()
        Parser.ParseCandidates("camp here", {})
        local missed = Parser.GetMissedUtterances()
        T.equal(#missed, 1, "Telemetry records only the missed utterance")
        T.equal(missed[1].rawText, "xqzv blorp wibble", "Telemetry keeps raw missed text")
        Parser.SetTelemetryEnabled(false)
        Parser.ResetMissedUtterances()

        print("PASS: pnc_semantic_command_collision_smoke")
    end)

    T.test("semantic_command_ir_bridge", function()
        -- Unified Command-to-IR & Dialogue Bridge + GrammarJoin smoke test.
        T.addPackagePaths({ "PsychopatzCore", "ProjectHoomans" })

        -- uses shared kernel T

        local simNow = 300000
        local delivered = {}

        local npc1 = { id = "npc_1", name = "Jarrod", alive = true }
        local npc2 = { id = "npc_2", name = "Meghan", alive = true }
        local npc3 = { id = "npc_3", name = "Rory", alive = true }
        local player = { getDisplayName = function() return "Rick" end }

        _G.PNC = {
            Core = { Now = function() return simNow end },
            Registry = {
                Get = function(id)
                    if id == "npc_1" then return npc1 end
                    if id == "npc_2" then return npc2 end
                    if id == "npc_3" then return npc3 end
                    return nil
                end,
            },
            ConvoEngine = {
                SpeechTransport = {
                    ResolveLine = function(rec, spec)
                        return tostring(rec.id) .. ":" .. tostring(spec.poolID) .. ":" .. tostring(spec.role)
                            .. ":" .. tostring(spec.tokens["listener.name"])
                            .. ":" .. tostring(spec.tokens["slot.target"]), { poolID = spec.poolID }
                    end,
                    Deliver = function(rec, at, opts)
                        delivered[#delivered + 1] = { id = rec.id, at = at, text = opts.text, act = opts.act }
                        return 1
                    end,
                },
            },
        }

        local Grammar = require "PNC/ConvoEngine/GrammarJoin"
        local Bridge = require "PNC/ConvoEngine/CommandIRBridge"

        -- 1) GrammarJoin fixes missing-glyph em-dashes ("Good—nobody" -> "Good - nobody")
        T.equal(Grammar.CleanSurface("Good\226\128\148nobody gets left behind."), "Good - nobody gets left behind.",
            "em-dash converted to PZ-font-safe ASCII dash with spaces")
        T.equal(Grammar.CleanSurface("Hold on ,  please\226\128\166"), "Hold on, please...",
            "collapses extra spaces, punctuation spacing, and ellipsis")
        T.equal(Grammar.FormatTargetWithArticle("garbage"), "the garbage", "adds definite article")
        T.equal(Grammar.FormatTargetWithArticle("the campfire"), "the campfire", "preserves existing article")
        T.equal(Grammar.FormatTargetWithArticle("there"), "there", "skips article for deictics")
        T.equal(Grammar.JoinClause("Good", "nobody gets left behind."), "Good, nobody gets left behind.", "safe clause join")

        -- 2) Command-to-IR normalization
        local irInv = Bridge.BuildIRFromCommand("access_inventory", { source = "colonist_activities" })
        T.equal(irInv.action, "OPEN_INVENTORY", "access_inventory maps to OPEN_INVENTORY")
        T.equal(irInv.extensions.commandRole, "ack_inventory", "access_inventory role")

        local irWait = Bridge.BuildIRFromCommand("wait_at", { target = "garbage", isGroup = true })
        T.equal(irWait.action, "WAIT_AT", "wait_at maps to WAIT_AT")
        T.equal(irWait.target, "the garbage", "target formatted with article")
        T.equal(irWait.extensions.audienceScope.scope, "GROUP", "group scope preserved")

        local irEmote = Bridge.BuildIRFromEmote("shhh")
        T.equal(irEmote.action, "QUIET", "shhh emote maps to QUIET")
        T.equal(irEmote.extensions.commandRole, "emote_shhh", "shhh role")

        -- 3) Single-target command emits ConvoDSL line & anti-spam cooldown prevents rapid duplicates
        delivered = {}
        local n1 = Bridge.EmitCommandFeedback(player, "access_inventory", "npc_1", "accepted", { now = simNow })
        T.equal(n1, 1, "access_inventory emits 1 reply")
        T.truthy(string.find(delivered[1].text, "npc_1:semantic.command.ack:ack_inventory:Rick", 1, true) ~= nil,
            "delivered ack_inventory line")

        local n1Dup = Bridge.EmitCommandFeedback(player, "access_inventory", "npc_1", "accepted", { now = simNow + 500 })
        T.equal(n1Dup, 0, "anti-spam cooldown suppresses immediate duplicate")

        -- 4) Group command caps responders to 2 and staggers delivery timestamps
        delivered = {}
        local nGrp = Bridge.EmitCommandFeedback(player, "corpse_haul", { npc1, npc2, npc3 }, "accepted", { now = simNow + 5000 })
        T.equal(nGrp, 2, "group command caps responders to 2")
        T.equal(delivered[2].at - delivered[1].at, 900, "second responder staggered by 900ms")

        -- 5) Rejected command emits reject_generic with REFUSE act
        delivered = {}
        local nRej = Bridge.EmitCommandFeedback(player, "sleep", "npc_2", "rejected", { now = simNow + 10000 })
        T.equal(nRej, 1, "rejected command emits rejection line")
        T.equal(delivered[1].act, "REFUSE", "rejection uses REFUSE act")
        T.truthy(string.find(delivered[1].text, "reject_generic", 1, true) ~= nil, "uses reject_generic role")

        -- 6) Emote feedback routes through same pipeline
        delivered = {}
        local nEm = Bridge.EmitEmoteFeedback(player, "shhh", { npc3 }, { now = simNow + 15000 })
        T.equal(nEm, 1, "emote feedback delivered")
        T.truthy(string.find(delivered[1].text, "emote_shhh", 1, true) ~= nil, "uses emote_shhh role")

        print("pnc_semantic_command_ir_bridge_smoke: OK")
    end)

    T.test("semantic_concept_conflict", function()
        T.addPackagePaths(); require("tests.dialogue_test_loader").loadAll()
        -- Dynamic semantic concept & pattern conflict detector.
        -- Loads every semantic catalog and pack together, detects equal-priority alias
        -- collisions across distinct concepts, and verifies every single-concept pattern
        -- resolves cleanly instead of silently collapsing to 0 candidates.

        local repoRoot = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans"
        local coreRoot = "/home/psychopatz/Zomboid/Workshop/psychopatzCore"
        local dtRoot = "/home/psychopatz/Zomboid/Workshop/DynamicTrading"

        package.path = table.concat({
            repoRoot .. "/Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua",
            repoRoot .. "/Contents/mods/ProjectHoomans/common/media/lua/shared/?.lua",
            coreRoot .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua",
            dtRoot .. "/Contents/mods/DTCommon/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua",
            package.path,
        }, ";")

        local Sem = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        require "PNC/ConvoEngine/PNC_SemanticCatalog"
        pcall(require, "PNC/ConvoEngine/PNC_SemanticConsumptionCatalog")
        require "PNC/ConvoEngine/PNC_CoreSemanticPack"
        pcall(require, "DTCommon/DTCommon_SemanticPack")

        local Registry = Sem.Registry
        local Parser = Sem.Parser

        -- 1. Detect equal-priority alias collisions across distinct concepts.
        local aliasOwners = {}
        local conceptIDs = Registry.ListConcepts()
        for _, cid in ipairs(conceptIDs) do
            local concept = Registry.GetConcept(cid)
            if type(concept) == "table" and type(concept.aliases) == "table" then
                local pri = tonumber(concept.priority) or 1
                for _, rawAlias in ipairs(concept.aliases) do
                    local alias = string.lower(tostring(rawAlias or ""))
                    if alias ~= "" then
                        aliasOwners[alias] = aliasOwners[alias] or {}
                        aliasOwners[alias][#aliasOwners[alias] + 1] = {
                            id = tostring(cid),
                            priority = pri,
                        }
                    end
                end
            end
        end

        local collisions = {}
        for alias, owners in pairs(aliasOwners) do
            if #owners > 1 then
                table.sort(owners, function(a, b)
                    if a.priority ~= b.priority then return a.priority > b.priority end
                    return a.id < b.id
                end)
                -- Equal top priority between two distinct concepts creates an ambiguous symbol.
                if owners[1].priority == owners[2].priority then
                    local names = {}
                    for _, o in ipairs(owners) do
                        if o.priority == owners[1].priority then
                            names[#names + 1] = o.id .. "(pri=" .. tostring(o.priority) .. ")"
                        end
                    end
                    collisions[#collisions + 1] = string.format(
                        'alias="%s" -> %s', alias, table.concat(names, " vs ")
                    )
                end
            end
        end
        table.sort(collisions, function(a, b) return a < b end)

        -- 2. Verify every single-concept pattern resolves at least its first alias to >= 1 candidate.
        local brokenPatterns = {}
        local patterns = Registry.GetPatterns() or {}
        for _, pat in ipairs(patterns) do
            local seq = pat and (pat.sequence or pat.match or pat.tokens) or nil
            if type(seq) == "table" and #seq == 1 then
                local step = seq[1]
                local cid = nil
                if type(step) == "string" and string.sub(step, 1, 1) == "@" then
                    cid = string.sub(step, 2)
                elseif type(step) == "table" and (step.kind == "concept" or step.concept) then
                    cid = step.id or step.concept
                end
                if cid then
                    local concept = Registry.GetConcept(cid)
                    local aliases = concept and concept.aliases or {}
                    if #aliases > 0 then
                        local sample = tostring(aliases[1])
                        local caps = {}
                        for _, c in ipairs(pat.capabilitiesRequired or {}) do caps[c] = true end
                        local bundle = Parser.ParseCandidates(sample, {
                            capabilities = (#(pat.capabilitiesRequired or {}) > 0) and caps or nil,
                        })
                        local count = bundle and type(bundle.candidates) == "table" and #bundle.candidates or 0
                        if count == 0 then
                            brokenPatterns[#brokenPatterns + 1] = string.format(
                                'pattern="%s" concept="%s" sample="%s" -> 0 candidates',
                                tostring(pat.id), tostring(cid), sample
                            )
                        end
                    end
                end
            end
        end
        table.sort(brokenPatterns, function(a, b) return a < b end)

        if #collisions > 0 or #brokenPatterns > 0 then
            if #collisions > 0 then
                print("CONCEPT_COLLISIONS (" .. tostring(#collisions) .. "):")
                for _, line in ipairs(collisions) do print("  " .. line) end
            end
            if #brokenPatterns > 0 then
                print("BROKEN_SINGLE_CONCEPT_PATTERNS (" .. tostring(#brokenPatterns) .. "):")
                for _, line in ipairs(brokenPatterns) do print("  " .. line) end
            end
            error("Semantic concept conflict check failed: "
                .. tostring(#collisions) .. " collision(s), "
                .. tostring(#brokenPatterns) .. " broken pattern(s)")
        end

        print("PASS pnc_semantic_concept_conflict_smoke concepts=" .. tostring(#conceptIDs)
            .. " patterns=" .. tostring(#patterns))
    end)

    T.test("semantic_consumption_task", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 100
        local consumed = {}
        local refilled = {}
        local source = {
            key = "faucet@5:0:0#1",
            x = 5,
            y = 0,
            z = 0,
            object = { live = true },
        }
        local records = {
            ["npc:alice"] = {
                id = "npc:alice",
                alive = true,
                x = 0,
                y = 0,
                z = 0,
                inventory = {
                    revision = 1,
                    items = {
                        apple = {
                            id = "apple",
                            type = "Base.Apple",
                            stack = 1,
                        },
                    },
                },
            },
            ["npc:bob"] = {
                id = "npc:bob",
                alive = true,
                x = 0,
                y = 0,
                z = 0,
                inventory = {
                    revision = 2,
                    items = {
                        bottle = {
                            id = "bottle",
                            type = "Base.EmptyBottle",
                            stack = 1,
                        },
                    },
                },
            },
        }

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Now = function() return now end,
            },
            Registry = {
                Get = function(id) return records[tostring(id or "")] end,
                ForEach = function(callback)
                    for _, record in pairs(records) do callback(record) end
                end,
                MarkDirty = function() end,
            },
            NearbyResourceLocator = {},
            NearbyWaterService = {
                ResolveFillSource = function(_, key)
                    if key and tostring(key) ~= source.key then
                        return nil, "WATER_FILL_SOURCE_UNAVAILABLE"
                    end
                    return source
                end,
                BuildApproach = function() return {
                    x = 5.5,
                    y = 0.5,
                    z = 0,
                    interactionFacing = "N",
                    approachKey = "5:0:0",
                } end,
            },
            WaterHydrationPolicy = {
                GetContext = function(_, options)
                    if options and options.manualOverride == true then
                        return { kind = "MANUAL_OVERRIDE", manualOverride = true }
                    end
                    return nil, "WATER_LOCATION_REQUIRED"
                end,
            },
            WaterContainerService = {
                FindContainer = function(record, itemID)
                    local item = record.inventory.items[tostring(itemID or "")]
                    if not item or item.id ~= "bottle" then
                        return nil, "WATER_CONTAINER_NOT_REFILLABLE"
                    end
                    return item, { canFill = true, freeCapacity = 2 }
                end,
                Refill = function(record, itemID, foundSource)
                    if foundSource ~= source then
                        return false, "wrong_source"
                    end
                    if tostring(itemID) ~= "bottle" then
                        return false, "wrong_item"
                    end
                    refilled[#refilled + 1] = {
                        npcID = record.id,
                        itemID = itemID,
                        sourceKey = foundSource.key,
                    }
                    return true, 2, itemID
                end,
            },
            NPCSupplyService = {
                ConsumePersonalItem = function(record, itemID, required, kind)
                    if tostring(itemID) ~= "apple" or kind ~= "FOOD" then
                        return false, "PERSONAL_ITEM_NOT_SUITABLE"
                    end
                    record.inventory.items[itemID] = nil
                    consumed[#consumed + 1] = {
                        npcID = record.id,
                        itemID = itemID,
                        required = required,
                        resourceKind = kind,
                    }
                    return true, "PERSONAL_ITEM_CONSUMED", {
                        hunger = 0.25,
                        thirst = 0.05,
                        consumedFraction = 1,
                        undo = function() end,
                    }
                end,
            },
            ConvoEngine = {},
            Tasking = { Events = { Emit = function() end } },
        }

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticTaskRequest.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticActionPlanService.lua"
        )
        local Plans = PNC.ConvoEngine.ActionPlanService
        Plans.PUMP_INTERVAL_MS = 0
        Plans.RECONCILE_INTERVAL_MS = 0

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetResolver.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticWaterTargetResolver.lua"
        )

        local selectedByRequest = {}
        PNC.ConvoEngine.ItemSelector = {
            Find = function(record, request)
                local item
                local classification
                local capabilities = request and request.capabilities or {}
                local required = {}
                for index = 1, #capabilities do
                    required[string.lower(tostring(capabilities[index]))] = true
                end
                if request and request.itemID then
                    item = record.inventory.items[tostring(request.itemID)]
                elseif required.edible then
                    item = record.inventory.items.apple
                elseif required.refillable then
                    item = record.inventory.items.bottle
                end
                if not item then return nil, "item_not_found" end
                classification = { capabilities = required }
                selectedByRequest[#selectedByRequest + 1] = {
                    itemID = item.id,
                    capabilities = required,
                }
                return {
                    itemID = item.id,
                    fullType = item.type,
                    available = item.stack,
                    quantity = 1,
                    score = 100,
                    classification = classification,
                }, "matched"
            end,
        }

        local WorldTargets = PNC.ConvoEngine.WorldTargetResolver
        Plans.RegisterProvider("MOVE_TO", {
            Resolve = function(_, step, record)
                return WorldTargets.Resolve(step.parameters.target, { record = record })
            end,
            Start = function(_, step)
                return { complete = true, result = {
                    targetID = step.assignment and step.assignment.targetID,
                } }
            end,
            Tick = function(_, step)
                return { complete = true, result = {
                    targetID = step.assignment and step.assignment.targetID,
                } }
            end,
        })

        local Requests = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticTaskRequestService.lua"
        )
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticItemTaskRuntime.lua"
        )
        local Handler = PNC.ConvoEngine.ConsumptionTaskHandler

        local function request(action, npcID, object, requestID)
            return {
                requestID = requestID,
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = action,
                object = object,
                confidence = 0.96,
                rawText = action,
                normalizedText = string.lower(action),
                recipient = { id = npcID },
            }
        end

        local eat = request("EAT", "npc:alice", {
            text = "apple",
            unresolved = true,
        }, "task:eat:1")
        local eatPlan = Handler.BuildPlan(eat, { npcID = "npc:alice" })
        T.equal(eatPlan.steps[1].action, "SELECT_ITEM",
            "eat starts with a queued item selection")
        T.equal(eatPlan.steps[2].action, "CONSUME_ITEM",
            "eat commits through a separate authoritative step")
        T.equal(eatPlan.steps[1].parameters.object.capabilities[1], "edible",
            "the action constraint is carried into selection")
        local accepted = Requests.Submit(eat, {
            npcID = "npc:alice",
            internal = true,
        })
        T.equal(accepted.accepted, true, "eat request is admitted locally")
        local eatRuntime = Plans.GetMutable("npc:alice")
        now = now + 1
        Plans.Pump(now)
        T.equal(eatRuntime.steps[1].state, "ASSIGNED",
            "eat selection resolves in the plan pump")
        T.equal(eatRuntime.steps[1].assignment.itemID, "apple",
            "eat selects the actual compact inventory item")
        now = now + 1
        Plans.Pump(now)
        T.equal(eatRuntime.steps[2].state, "PENDING",
            "selection completes before consumption starts")
        now = now + 1
        Plans.Pump(now)
        now = now + 1
        Plans.Pump(now)
        T.equal(eatRuntime.steps[2].state, "ASSIGNED",
            "consumption re-resolves before commit")
        now = now + 1
        Plans.Pump(now)
        T.equal(eatRuntime.state, "COMPLETED",
            "eat completes through the ordered plan")
        T.equal(#consumed, 1, "only the authoritative consumption service mutates")
        T.equal(consumed[1].itemID, "apple",
            "the exact selected item is passed to the authority")

        local refill = request("REFILL", "npc:bob", {
            text = "bottle",
            unresolved = true,
        }, "task:refill:1")
        local refillResult = Requests.Submit(refill, {
            npcID = "npc:bob",
            internal = true,
        })
        T.equal(refillResult.accepted, true, "refill request is admitted locally")
        local refillRuntime = Plans.GetMutable("npc:bob")
        T.equal(refillRuntime.manualOverride, true,
            "semantic refill plan preserves manual override authority")
        now = now + 1
        Plans.Pump(now)
        now = now + 1
        Plans.Pump(now)
        T.equal(refillRuntime.steps[2].state, "PENDING",
            "refill selection completes before travel")
        now = now + 1
        Plans.Pump(now)
        now = now + 1
        Plans.Pump(now)
        T.equal(refillRuntime.steps[2].state, "ASSIGNED",
            "water source resolves inside MOVE_TO")
        T.equal(refillRuntime.steps[2].assignment.targetID, source.key,
            "movement stores only a stable source key")
        T.falsy(refillRuntime.steps[2].assignment.object,
            "live source objects never enter the queued assignment")
        now = now + 1
        Plans.Pump(now)
        T.equal(refillRuntime.steps[3].state, "PENDING",
            "arrival advances the refill queue")
        now = now + 1
        Plans.Pump(now)
        now = now + 1
        Plans.Pump(now)
        T.equal(refillRuntime.steps[3].state, "ASSIGNED",
            "refill revalidates the selected container")
        now = now + 1
        Plans.Pump(now)
        T.equal(refillRuntime.state, "COMPLETED",
            "refill completes after movement")
        T.equal(#refilled, 1, "refill uses the authoritative water service")
        T.equal(refilled[1].sourceKey, source.key,
            "refill resolves the live source by the queued stable key")
    end)

    T.test("semantic_context", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        local Context = Semantic.Context
        Context.ClearResolvers()

        local ir = Semantic.IR.New({
            rawText = "Take this",
            normalizedText = "take this",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "TAKE",
            object = { reference = "THIS", unresolved = true },
            confidence = 0.90,
        })

        local registered = Context.RegisterResolver("resolve_this", function(value)
            return Semantic.IR.New({
                rawText = value.rawText,
                normalizedText = value.normalizedText,
                intent = value.intent,
                speechAct = value.speechAct,
                action = value.action,
                object = { id = "item:water" },
                confidence = value.confidence,
                diagnostics = value.diagnostics,
                provenance = value.provenance,
            })
        end)
        T.equal(registered, true, "context resolver registers")

        local resolved, reason = Context.Resolve(ir, {})
        T.truthy(resolved, "valid IR reaches context resolution")
        T.equal(reason, nil, "valid context resolution has no reason")
        T.equal(resolved.object.id, "item:water",
            "resolver may replace an unresolved reference")
        T.equal(resolved.diagnostics.contextResolvers, 1,
            "resolver diagnostics remain attached")

        local malformed, malformedReason = Context.Resolve({
            schema = "psychopatz.semantic.dialogue-ir.v1",
            schemaVersion = 1,
            kind = "utterance",
            rawText = "bad",
            normalizedText = "bad",
            intent = 7,
            confidence = 0.90,
        }, {})
        T.falsy(malformed, "malformed context input is rejected")
        T.equal(malformedReason, "invalid_intent",
            "context validation returns the concrete reason")

        Context.ClearResolvers()
    end)

    T.test("semantic_contextual_reference", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticContextConstraints.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticContextResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        local ContextState = PNC.ConvoEngine.DialogueContextState
        local store = ContextState.New({
            maxTurns = 4,
            maxMentions = 8,
            maxFocus = 4,
            currentTopic = "INVENTORY",
        })

        local npcInventoryAnswer = Semantic.IR.New({
            rawText = "I have a bottle of water and an apple.",
            normalizedText = "i have a bottle of water and an apple",
            intent = "INFORM",
            speechAct = "INFORM",
            subject = "INVENTORY",
            confidence = 0.96,
            extensions = {
                semanticMentions = {
                    {
                        id = "item:water",
                        entityType = "item",
                        concept = "BOTTLE_OF_WATER",
                        text = "bottle of water",
                        capabilities = { drinkable = true },
                    },
                    {
                        id = "item:apple",
                        entityType = "item",
                        concept = "APPLE",
                        text = "apple",
                        capabilities = { edible = true },
                    },
                },
            },
        })

        local recorded, event = store:RecordTurn(npcInventoryAnswer, {
            timestamp = 100,
            speaker = "npc",
            source = "npc_semantic_response",
        })
        T.equal(recorded, true, "NPC semantic response enters context")
        T.equal(event.topic, "INVENTORY", "inventory becomes the active topic")
        T.equal(store.currentTopic, "INVENTORY", "context keeps current topic")
        T.equal(store:GetFocus(1)[1].concept, "APPLE",
            "latest item mention leads the discourse focus")

        local eat = Semantic.IR.New({
            rawText = "eat it",
            normalizedText = "eat it",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "EAT",
            object = { reference = "IT", unresolved = true },
            confidence = 0.90,
        })
        local resolved = ReferenceResolver.Resolve(
            eat,
            nil,
            { semanticContextState = store },
            {}
        )
        T.equal(resolved.object.id, "item:apple",
            "eat resolves it to the compatible edible item")
        T.equal(resolved.object.unresolved, false,
            "resolved references are no longer unresolved")
        T.equal(resolved.object.resolution.method,
            "context_salience_and_capability",
            "resolution records its contextual method")
        T.equal(resolved.diagnostics.contextualResolver, true,
            "contextual resolver is visible in diagnostics")
        T.truthy(resolved.diagnostics.contextualReferenceDetails.object.confidence
            >= 0.58, "compatible reference has usable confidence")

        local giveStore = ContextState.New({ currentTopic = "INVENTORY" })
        giveStore:RecordMention({
            id = "item:apple", entityType = "item", concept = "APPLE",
            text = "apple", capabilities = { edible = true, consumable = true },
        }, { turn = 1, role = "object", topic = "INVENTORY" })
        local give = Semantic.IR.New({
            rawText = "give it to me",
            normalizedText = "give it to me",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "GIVE",
            object = { reference = "IT", unresolved = true },
            confidence = 0.96,
        })
        local resolvedGive = ReferenceResolver.Resolve(
            give,
            nil,
            { semanticContextState = giveStore },
            {}
        )
        T.equal(resolvedGive.object.id, "item:apple",
            "give-it-to-me binds to the exact item from inventory dialogue")
        T.equal(resolvedGive.object.unresolved, false,
            "the existing reference resolver completes the GIVE object")

        local useStore = ContextState.New({ currentTopic = "INVENTORY" })
        useStore:RecordMention({
            id = "item:apple", entityType = "item", concept = "APPLE",
            text = "apple", capabilities = { edible = true, consumable = true },
        }, { turn = 1, role = "object", topic = "INVENTORY" })
        useStore:RecordMention({
            id = "item:rifle", entityType = "item", concept = "RIFLE",
            text = "rifle", capabilities = { weapon = true },
        }, { turn = 1, role = "object", topic = "INVENTORY" })
        local use = Semantic.IR.New({
            rawText = "use it",
            normalizedText = "use it",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "CONSUME",
            object = { reference = "IT", unresolved = true },
            confidence = 0.94,
        })
        local resolvedUse = ReferenceResolver.Resolve(
            use,
            nil,
            { semanticContextState = useStore },
            {}
        )
        T.equal(resolvedUse.object.id, "item:apple",
            "use-it resolves only to the MarketSense-backed consumable")

        local nonConsumableStore = ContextState.New({ currentTopic = "INVENTORY" })
        nonConsumableStore:RecordMention({
            id = "item:rifle", entityType = "item", concept = "RIFLE",
            text = "rifle", capabilities = { weapon = true },
        }, { turn = 1, role = "object", topic = "INVENTORY" })
        local unresolvedUse = ReferenceResolver.Resolve(
            use,
            nil,
            { semanticContextState = nonConsumableStore },
            {}
        )
        T.equal(unresolvedUse.object.reference, "IT",
            "generic use stays unresolved for an item without a supported capability")

        local ambiguousStore = ContextState.New({ currentTopic = "INVENTORY" })
        ambiguousStore:RecordMention({
            id = "item:apple", entityType = "item", concept = "APPLE",
            capabilities = { edible = true },
        }, { turn = 1, role = "object", topic = "INVENTORY" })
        ambiguousStore:RecordMention({
            id = "item:pear", entityType = "item", concept = "PEAR",
            capabilities = { edible = true },
        }, { turn = 1, role = "object", topic = "INVENTORY" })
        local ambiguous = ReferenceResolver.Resolve(
            eat,
            nil,
            { semanticContextState = ambiguousStore },
            { minimumMargin = 0.08 }
        )
        T.equal(ambiguous.object.reference, "IT",
            "ambiguous references remain unresolved")
        T.equal(ambiguous.diagnostics.contextualReferenceDetails.object.reason,
            "ambiguous_reference",
            "ambiguous compatible candidates request clarification")

        local bounded = ContextState.New({ maxTurns = 1, maxMentions = 2 })
        bounded:RecordMention({ id = "item:first", concept = "FIRST" }, { turn = 1 })
        bounded:RecordMention({ id = "item:second", concept = "SECOND" }, { turn = 1 })
        bounded:RecordMention({ id = "item:third", concept = "THIRD" }, { turn = 1 })
        T.equal(#bounded:GetMentions(), 2, "mention history is bounded")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_delta")
