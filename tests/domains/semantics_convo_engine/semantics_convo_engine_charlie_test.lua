-- Consolidated ProjectHoomans domain test suite: semantics_convo_engine/semantics_convo_engine_charlie (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.semantics_convo_engine_charlie", function()
    T.test("semantic_address_projection", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = {}
        getText = function(key) return key end

        T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticAddressResolver.lua")

        local Address = PNC.ConvoEngine.AddressResolver
        local femalePlayer = {
            isFemale = function() return true end,
            getDisplayName = function() return "Alexandra Mercer" end,
            getDescriptor = function()
                return {
                    isFemale = function() return true end,
                    getForename = function() return "Alexandra" end,
                    getSurname = function() return "Mercer" end,
                }
            end,
        }

        local first = Address.ResolvePlayer({
            npcID = "npc-one",
            npcIdentitySeed = 101,
            player = femalePlayer,
            playerUUID = "character-one",
        })
        local repeated = Address.ResolvePlayer({
            npcID = "npc-one",
            npcIdentitySeed = 101,
            player = femalePlayer,
            playerUUID = "character-one",
        })
        T.equal(first.isFemale, true, "resolver preserves canonical isFemale flag")
        T.equal(first.genderKey, nil, "resolver does not introduce a genderKey alias")
        T.equal(first.known, false, "unknown player name defaults to masked")
        T.equal(first.addressName, repeated.addressName,
            "same NPC seed and player identity keep the same nickname")
        T.equal(first.firstName, first.addressName,
            "unknown first name uses the safe address")
        T.equal(first.fullName, first.addressName,
            "unknown full name uses the safe address")
        T.equal(first.surname, "", "unknown surname is empty")
        T.falsy(string.find(first.addressName, "Alexandra", 1, true),
            "unknown address does not contain the real first name")
        T.falsy(string.find(first.addressName, "Mercer", 1, true),
            "unknown address does not contain the real surname")

        local known = Address.ResolvePlayer({
            npcID = "npc-one",
            npcIdentitySeed = 101,
            player = femalePlayer,
            playerUUID = "character-one",
            playerNameKnown = true,
        })
        T.equal(known.known, true, "explicit name knowledge exposes identity")
        T.equal(known.firstName, "Alexandra", "known first name is authoritative")
        T.equal(known.fullName, "Alexandra Mercer",
            "known full name is authoritative")
        T.equal(known.surname, "Mercer", "known surname is authoritative")

        local mapped = Address.ResolveForNPC({
            npcID = "npc-one",
            npcIdentitySeed = 101,
            player = femalePlayer,
            playerUUID = "character-one",
            state = {
                playerNameKnowledge = {
                    ["npc-one"] = { ["character-one"] = true },
                },
            },
        })
        T.equal(mapped.known, true,
            "directional player-name knowledge map is respected")

        local male = Address.ResolvePlayer({
            npcID = "npc-one",
            npcIdentitySeed = 101,
            playerUUID = "character-one",
            isFemale = false,
        })
        T.equal(male.isFemale, false, "default pool uses isFemale false")
        T.truthy(male.nicknameID ~= nil, "default nickname pool returns an entry")

        local differentNPC = Address.ResolvePlayer({
            npcID = "npc-two",
            npcIdentitySeed = 202,
            playerUUID = "character-one",
            isFemale = false,
        })
        T.truthy(differentNPC.nicknameID ~= nil,
            "different NPC identity seed resolves independently")
        T.truthy(differentNPC.addressName ~= male.addressName,
            "different NPC identity seeds select different addresses")

        local applied = {}
        local _, appliedAddress = Address.ApplyPlayer(applied, {
            npcID = "npc-one",
            npcIdentitySeed = 101,
            player = femalePlayer,
            playerUUID = "character-one",
        })
        T.equal(applied.player, applied.playerAddressName,
            "context uses the canonical safe address field")
        T.equal(applied.playerNameKnown, false,
            "applied context carries the knowledge state")
        T.equal(appliedAddress.known, false,
            "ApplyPlayer returns the resolved address")
    end)

    T.test("semantic_address_resolver", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        PNC = {
            Translation = {
                GetKey = function(_, _, fallback) return fallback end,
            },
            ConvoEngine = {},
        }

        T.load(SHARED .. "PNC/ConvoEngine/PNC_SemanticAddressResolver.lua")
        local Resolver = PNC.ConvoEngine.AddressResolver

        local unknown = Resolver.Resolve({
            identityKnown = false,
            knownName = "Unknown survivor",
            npcID = "npc-unknown",
        })
        T.equal(unknown.known, false, "unknown identity became a known name")
        T.equal(unknown.id, "stranger", "neutral unknown address is not constrained")
        T.equal(unknown.address, "stranger", "unknown address text")
        T.falsy(Resolver.IsPlaceholder(unknown.address),
            "valid unknown address was classified as a placeholder")

        local varied = Resolver.Resolve({
            identityKnown = false,
            npcID = "npc-unknown",
            recentAddresses = { "stranger" },
        })
        T.equal(varied.id, "mate", "bounded anti-repeat did not advance safely")

        local friendlyMale = Resolver.Resolve({
            identityKnown = false,
            npcID = "npc-companion",
            isMale = true,
            relationshipKind = "companion",
            persona = "slang",
        })
        T.equal(friendlyMale.id, "bro", "slang male companion address")

        local friendlyMaleAfterBro = Resolver.Resolve({
            identityKnown = false,
            npcID = "npc-companion",
            isMale = true,
            relationshipKind = "companion",
            persona = "slang",
            recentAddresses = { "bro" },
        })
        T.equal(friendlyMaleAfterBro.id, "mate",
            "anti-repeat left the constrained friendly style")

        local formalMale = Resolver.Resolve({
            identityKnown = false,
            isMale = true,
            tone = "formal",
        })
        T.equal(formalMale.id, "mister", "formal male address")

        local formalFemale = Resolver.Resolve({
            identityKnown = false,
            isFemale = true,
            tone = "formal",
        })
        T.equal(formalFemale.id, "miss", "formal female address")

        local unavailableGender = Resolver.Resolve({
            identityKnown = false,
            tone = "formal",
        })
        T.equal(unavailableGender.id, "stranger",
            "unavailable gender did not use a neutral address")

        local known = Resolver.Resolve({
            identityKnown = true,
            knownName = "Mara",
            recentAddresses = { "Mara" },
        })
        T.equal(known.known, true, "authoritative known name was not preserved")
        T.equal(known.address, "Mara", "known name was replaced by a nickname")

        local leaked = Resolver.Resolve({
            target = { displayName = "Unknown survivor" },
        })
        T.falsy(leaked.address == "Unknown survivor",
            "internal Unknown survivor placeholder leaked")

        local context = {}
        local applied, resolved = Resolver.Apply(context, {
            identityKnown = false,
            relationshipKind = "hostile",
        })
        T.equal(applied.addressKind, "term", "applied address kind")
        T.equal(applied.semanticAddress, resolved.address,
            "applied semantic address was not returned")
        T.equal(applied.identityKnown, false,
            "applied address invented identity knowledge")

        local unknownMale = Resolver.ResolveForNPC({
            npcID = "npc-neutral-male",
            playerUUID = "player-1",
            isMale = true,
            relationshipState = "neutral",
            state = { playerNameKnowledge = { ["npc-neutral-male"] = false } },
        })
        T.equal(unknownMale.known, false,
            "neutral NPC unexpectedly learned the player's name")
        T.equal(unknownMale.addressName, "mister",
            "neutral unknown male did not use the formal address")

        local unknownFemale = Resolver.ResolveForNPC({
            npcID = "npc-neutral-female",
            playerUUID = "player-1",
            isFemale = true,
            relationshipState = "stranger",
            state = { playerNameKnowledge = { ["npc-neutral-female"] = false } },
        })
        T.equal(unknownFemale.addressName, "miss",
            "neutral unknown female did not use the formal address")

        local missingKnowledgeFlag = Resolver.ResolveForNPC({
            npcID = "npc-missing-knowledge",
            playerUUID = "player-1",
            isFemale = true,
            playerFirstName = "ActualPlayerName",
            relationshipState = "neutral",
        })
        T.equal(missingKnowledgeFlag.known, false,
            "missing name-knowledge flag defaulted to known")
        T.falsy(missingKnowledgeFlag.addressName == "ActualPlayerName",
            "real player name leaked without explicit knowledge")
    end)

    T.test("semantic_affordance_continuation", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = { ConvoEngine = {} }
        local Context = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        local context = Context.New({ maxTurns = 3 })
        local ok = context:RecordTurn({
            intent = "HOSTILE_REMARK",
            speechAct = "HOSTILE_REMARK",
            extensions = {
                dynamicAffordance = {
                    strategy = "DOUBLE_DOWN",
                    stance = "NEGATIVE",
                },
            },
        }, {
            speaker = "player",
            source = "semantic_click",
        })
        T.truthy(ok, "generated semantic turn recorded")
        local turns = context:RecentTurns(3, true)
        T.equal(turns[1].strategy, "DOUBLE_DOWN", "strategy stays in session turn")
        T.equal(turns[1].stance, "NEGATIVE", "stance stays in session turn")

        local Policy = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/AffordanceContinuationPolicy.lua"
        )
        local allowed, reason = Policy.Allowed("DOUBLE_DOWN", {
            semanticContextState = context,
        })
        T.falsy(allowed, "immediate double-down button is suppressed")
        T.equal(reason, "recent_generated_strategy", "suppression reason")

        context:RecordTurn({
            intent = "QUESTION", speechAct = "QUESTION",
        }, { speaker = "player" })
        context:RecordTurn({
            intent = "ACKNOWLEDGE", speechAct = "ACKNOWLEDGE",
        }, { speaker = "player" })
        allowed = Policy.Allowed("DOUBLE_DOWN", {
            semanticContextState = context,
        })
        T.truthy(allowed, "strategy becomes eligible after bounded player turns")
        T.equal(#context:RecentTurns(10, true), 3, "session history remains bounded")
    end)

    T.test("semantic_affordance_responder", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        PNC = { ConvoEngine = {} }

        local Responder = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/AffordanceResponder.lua"
        )

        local legacy = Responder.Project({
            playerName = "Patrick Patz",
            playerTraits = { Brave = true },
        })
        T.truthy(legacy.legacyPlayer, "legacy player projection stays explicit")
        T.equal(legacy.turnSpeaker, "player", "legacy player speaker stays stable")
        T.equal(legacy.name, "Patrick Patz", "legacy player name stays stable")
        T.equal(legacy.visibility, "player", "legacy player visibility stays stable")
        T.equal(legacy.recipient.ref, "npc", "legacy player target stays stable")
        T.truthy(Responder.HasTrait({
            playerTraits = { Brave = true },
        }, "Brave"), "legacy player trait lookup stays compatible")
        T.equal(
            Responder.TraitReason({ playerTraits = { Brave = true } }, "Brave"),
            "player_trait:Brave",
            "legacy player trait provenance stays stable"
        )

        local npcContext = {
            affordanceResponder = {
                actorID = "npc-aaron",
                turnSpeaker = "npc-aaron",
                name = "Aaron Hitchcock",
                traits = { Brave = true, Kind = true },
                visibility = "semantic",
            },
            affordanceRecipientRef = "npc-percy",
        }
        local npc = Responder.Project(npcContext)
        T.falsy(npc.legacyPlayer, "explicit responder is actor-neutral")
        T.equal(npc.actorID, "npc-aaron", "NPC actor id is projected")
        T.equal(npc.turnSpeaker, "npc-aaron", "NPC turn speaker is projected")
        T.equal(npc.name, "Aaron Hitchcock", "NPC display name is projected")
        T.equal(npc.visibility, "semantic", "NPC frontier is not player UI visibility")
        T.equal(npc.recipient.ref, "npc-percy", "NPC recipient is explicit")
        T.equal(
            Responder.HasAnyTrait(npcContext, { "Desensitized", "Brave" }),
            "Brave",
            "NPC traits use the same affordance gate"
        )
        T.equal(
            Responder.TraitReason(npcContext, "Brave"),
            "responder_trait:Brave",
            "NPC trait provenance is responder-neutral"
        )
        T.truthy(
            Responder.MatchesTurnSpeaker(npcContext, "npc-aaron"),
            "NPC recurrence matches its own semantic turns"
        )
        T.falsy(
            Responder.MatchesTurnSpeaker(npcContext, "player"),
            "NPC recurrence ignores unrelated player turns"
        )

        local Context = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Dialogue/ContextState.lua"
        )
        local semanticState = Context.New({ maxTurns = 5 })
        semanticState:RecordTurn({
            intent = "HOSTILE_REMARK",
            speechAct = "HOSTILE_REMARK",
            extensions = {
                dynamicAffordance = {
                    strategy = "DOUBLE_DOWN",
                    stance = "NEGATIVE",
                },
            },
        }, {
            speaker = "npc-aaron",
            source = "semantic_choice",
        })

        local Policy = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/Suggestions/AffordanceContinuationPolicy.lua"
        )
        local allowed, reason = Policy.Allowed("DOUBLE_DOWN", {
            semanticContextState = semanticState,
            affordanceResponder = npcContext.affordanceResponder,
        })
        T.falsy(allowed, "NPC cannot immediately repeat its generated strategy")
        T.equal(reason, "recent_generated_strategy", "NPC recurrence uses shared reason")

        semanticState:RecordTurn({
            intent = "QUESTION", speechAct = "QUESTION",
        }, { speaker = "npc-aaron" })
        semanticState:RecordTurn({
            intent = "ACKNOWLEDGE", speechAct = "ACKNOWLEDGE",
        }, { speaker = "npc-aaron" })
        allowed = Policy.Allowed("DOUBLE_DOWN", {
            semanticContextState = semanticState,
            affordanceResponder = npcContext.affordanceResponder,
        })
        T.truthy(allowed, "NPC strategy becomes eligible after responder turns")
    end)

    T.test("semantic_animation_handoff", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 100
        local finishCalls = 0
        local maintainCalls = 0
        local holdCalls = 0
        local modData = {}

        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }
        PNC = {
            Core = {
                Now = function() return now end,
            },
            Const = {
                PRESENCE_LIVE = "live",
                ANIMATION_IDLE_SCENE_MIN_MS = 8000,
                ANIMATION_IDLE_SCENE_JITTER_MS = 12000,
            },
            Animation = {
                FinishBump = function()
                    finishCalls = finishCalls + 1
                    return true
                end,
                MaintainBump = function()
                    maintainCalls = maintainCalls + 1
                    return true
                end,
                PlayBump = function() return true end,
            },
            BehaviorMoveIntent = {
                Hold = function()
                    holdCalls = holdCalls + 1
                    return true
                end,
            },
            ConvoEngine = {
                ActionPlanService = {
                    GetExecutionOwner = function()
                        return PNC.TestMovementOwner
                    end,
                },
            },
        }

        local Scenes = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_AnimationScenes.lua"
        )
        Scenes.Register("social.conversation", {
            blocking = true,
            repeatMode = "loop",
            interrupts = { movement = false },
            steps = {
                { id = "shift", bump = "ShiftWeight", durationMs = 1000 },
            },
        })

        local record = {
            id = "npc:conversation",
            alive = true,
            presenceState = "live",
            runtime = {
                animationScene = {
                    id = "social.conversation",
                    revision = 1,
                    playbackRevision = 1,
                    stepPosition = 1,
                    order = { 1 },
                    stepIndex = 1,
                    stepId = "shift",
                    bump = "ShiftWeight",
                    loop = true,
                    finishAt = 0,
                },
                pathing = {
                    phase = "active",
                },
            },
        }
        local zombie = {
            getModData = function() return modData end,
            isDead = function() return false end,
        }

        PNC.TestMovementOwner = {
            action = "MOVE_TO",
            stepState = "TRAVEL",
        }
        local blocked = Scenes.Tick(record, zombie, now)
        T.equal(blocked, false,
            "conversation presentation yields to semantic movement")
        T.equal(record.activeBehavior, "SemanticActionPlan:MOVE_TO",
            "movement remains the authoritative behavior owner")
        T.equal(record.runtime.animationScene.semanticMovementHandoff, true,
            "conversation scene records the movement handoff")
        T.equal(finishCalls, 1, "the active conversation bump is released once")
        T.equal(maintainCalls, 0,
            "conversation playback is not replayed over the movement lane")
        T.equal(holdCalls, 0,
            "conversation blocking does not hold an owned movement lane")

        now = 101
        Scenes.Tick(record, zombie, now)
        T.equal(finishCalls, 1, "movement handoff does not repeatedly finish bumps")

        PNC.TestMovementOwner = {
            action = "WAIT",
            stepState = "WAITING",
        }
        now = 102
        local waiting = Scenes.Tick(record, zombie, now)
        T.equal(waiting, true,
            "conversation blocking resumes after movement reaches the next step")
        T.equal(record.runtime.animationScene.semanticMovementHandoff, nil,
            "movement handoff is cleared when movement ownership ends")
        T.equal(holdCalls, 1,
            "conversation can hold the actor again during the wait step")

        PNC.ConvoEngine.ActionPlanService.GetExecutionOwner = function()
            return nil
        end
        record.semanticActionPlan = {
            planID = "plan:replicated-move",
            state = "RUNNING",
            currentStep = 1,
            steps = {
                { id = "move", action = "MOVE_TO", state = "TRAVEL" },
            },
        }
        record.runtime.pathing = { phase = "active" }
        now = 103
        local replicatedHandoff = Scenes.Tick(record, zombie, now)
        T.equal(replicatedHandoff, false,
            "replicated movement state also yields the conversation scene")
        T.equal(record.activeBehavior, "SemanticActionPlan:MOVE_TO",
            "replicated movement remains the visual owner")
        T.equal(finishCalls, 2,
            "replicated movement releases the resumed presentation bump once")
    end)

    T.test("semantic_backstory_fact", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {}

        getModFileReader = function(modID, path)
            local file = io.open(T.path(tostring(modID), "common_mod", path), "r")
            if not file then return nil end
            return {
                readLine = function() return file:read("*l") end,
                close = function() file:close() end,
            }
        end

        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Memory/PNC_ConversationMemory.lua"
        )
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/00_PNC_ConversationMemoryDefinitions.lua"
        )
        local Facts = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Facts.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/BackstoryFactSource.lua"
        )

        local record = {
            id = "npc:semantic:backstory",
            identitySeed = 44,
            tacticalClass = "colonist",
            identity = {
                seed = 44,
                backstory = {
                    schemaVersion = 1,
                    catalogVersion = 1,
                    selectionClass = "colonist",
                    overrides = {
                        former_job = "backstory.colonist.former_job.doctor",
                        hometown = "backstory.shared.hometown.rosewood",
                    },
                },
            },
        }

        T.truthy(Facts.GetProvider("npc_backstory"),
            "offline NPC backstory provider was not registered")

        T.autoLoadDir(
            "ProjectHoomans",
            "common_shared",
            "PNC/Conversation/Definitions/Memory/Backstories"
        )
        local english = Facts.Resolve({
            subject = "NPC_BACKSTORY",
            slots = { kind = "former_job" },
        }, nil, {
            npcRecord = record,
            language = "EN",
            authoritativeBackstoryAccess = true,
        })
        T.equal(english.status, "known", "English backstory fact is not known")
        T.equal(english.factID, "backstory.colonist.former_job.doctor",
            "stable former-job fact ID changed")
        T.equal(english.content, "doctor", "English backstory label changed")
        T.equal(english.immutable, true, "backstory fact lost immutable marker")
        T.equal(english.provenance,
            "PNC.Conversation.Memory.BackstoryDefinitions",
            "backstory fact provenance changed")

        local tagalog = Facts.Resolve({
            subject = "NPC_BACKSTORY",
            slots = { topic = "job" },
        }, nil, {
            npcRecord = record,
            language = "TL",
            authoritativeBackstoryAccess = true,
        })
        T.equal(tagalog.status, "known", "TL backstory fact is not known")
        T.equal(tagalog.factID, english.factID,
            "language changed the stable former-job fact ID")
        T.equal(tagalog.content, "doktor", "TL backstory label was not resolved")

        local hometown = Facts.Resolve({
            subject = "NPC_BACKSTORY",
            slots = { kind = "hometown" },
        }, nil, {
            npcRecord = record,
            language = "EN",
            authoritativeBackstoryAccess = true,
        })
        T.equal(hometown.status, "known", "hometown backstory fact is not known")
        T.equal(hometown.content, "Rosewood", "hometown label changed")

        local ambiguous = Facts.Resolve({
            subject = "NPC_BACKSTORY",
        }, nil, { npcRecord = record, language = "EN" })
        T.equal(ambiguous.status, "ambiguous",
            "missing backstory kind did not remain ambiguous")

        local missing = Facts.Resolve({
            subject = "NPC_BACKSTORY",
            slots = { kind = "hobby" },
        }, nil, { language = "EN" })
        T.equal(missing.status, "unknown",
            "backstory provider exposed facts without an authoritative record")
        T.equal(missing.reason, "backstory_not_disclosed",
            "missing unauthorized record reason changed")

        local unsupported = Facts.Resolve({
            subject = "NPC_BACKSTORY",
            slots = { kind = "current_residence" },
        }, nil, { npcRecord = record, language = "EN",
            authoritativeBackstoryAccess = true })
        T.equal(unsupported.status, "unknown",
            "mutable residence was treated as immutable backstory")
    end)

    T.test("semantic_camp_client_request", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local sent = {}
        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }

        PsychopatzCore = {}
        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_SEMANTIC_TASK_REQUEST = "semantic_task_request",
            },
            Core = {
                IsClientOnly = function() return true end,
                Now = function() return 100 end,
            },
            Network = { ClientState = {} },
            KnowledgeInterest = {},
            ConvoEngine = {},
        }
        getSpecificPlayer = function() return player end
        sendClientCommand = function(_, module, command, args)
            sent[#sent + 1] = { module = module, command = command, args = args }
        end

        T.load("ProjectHoomans", "client",
            "PNC/Networking/PNC_ClientRequests.lua")
        local Client = PNC.Client

        local rejected, rejectedReason = Client.RequestSemanticTask({
            action = "CAMP",
            target = { kind = "camp_site", scope = "here" },
        }, { npcID = "npc:camp" })
        T.falsy(rejected,
            "client semantic CAMP without a visible hint is rejected locally")
        T.equal(rejectedReason, "camp_no_visible_site",
            "local semantic CAMP rejection has a stable reason")
        T.equal(#sent, 0,
            "missing semantic camp hint does not send a server request")

        local accepted, acceptedReason = Client.RequestSemanticTask({
            action = "CAMP",
            target = {
                kind = "camp_site",
                scope = "here",
                clientHint = {
                    kind = "camp_site",
                    scope = "campfire",
                    x = 11.5,
                    y = 10.5,
                    z = 0,
                },
            },
        }, { npcID = "npc:camp" })
        T.truthy(accepted, "client semantic CAMP with a hint is queued")
        T.equal(acceptedReason, "sent", "hinted semantic CAMP uses normal transport")
        T.equal(#sent, 1, "hinted semantic CAMP sends exactly one request")
        T.equal(sent[1].args.target.clientHint.x, 11.5,
            "the primitive camp hint crosses the transport boundary")
    end)

    T.test("semantic_camp_site_hint_client", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {
            RuntimeRole = { AllowsClientCode = function() return true end },
        }

        local roomLookups = 0
        local campfireLookups = 0
        local roomSite = {
            distance = 4,
            siteID = "site:bedroom",
            roomID = "room:bedroom",
            buildingID = "building:1",
            roomType = "bedroom",
            roomName = "Bedroom",
            label = "the bedroom",
            labelKey = "room.bedroom",
            risk = "low",
            x = 10,
            y = 11,
            z = 0,
            roomBounds = { minX = 9, minY = 10, maxX = 12, maxY = 13 },
        }
        local worldHint = {
            kind = "campfire",
            targetID = "campfire@14:10:0",
            x = 14,
            y = 10,
            z = 0,
            radius = 16,
            score = 0.9,
        }
        local lastRoomQuery
        local lastRoomOptions
        local lastEnumerationQuery = "unset"
        local lastCampfireTarget
        local origin = { x = 10, y = 10, z = 0 }
        local cell = {}

        PNC = {
            ConvoEngine = {
                CampSite = {
                    KIND = "camp_site",
                    MAX_QUERY = 96,
                    MAX_LABEL = 80,
                    SCOPES = {
                        HERE = "here",
                        ROOM = "room",
                        CAMPFIRE = "campfire",
                    },
                    NormalizeTarget = function(target) return target end,
                    NormalizeScope = function(scope) return scope end,
                },
                CampSiteGeometry = {
                    RuntimeAccess = {
                        Position = function(value)
                            if type(value) ~= "table" then return nil end
                            return value.x, value.y, value.z
                        end,
                    },
                    FindNearestRoom = function(_, _, query, options)
                        roomLookups = roomLookups + 1
                        lastRoomQuery = query
                        lastRoomOptions = options
                        if roomSite then return roomSite end
                        return nil, "room_not_found"
                    end,
                    EnumerateRooms = function(_, callback)
                        callback({}, {})
                        return 1
                    end,
                    DescribeRoom = function(_, _, _, _, options)
                        lastEnumerationQuery = options and options.query
                        return roomSite
                    end,
                },
                ClientWorldTargetHints = {
                    Resolve = function(target)
                        campfireLookups = campfireLookups + 1
                        lastCampfireTarget = target
                        return worldHint
                    end,
                },
                SemanticDiagnostics = {
                    IsEnabled = function() return false end,
                },
            },
        }

        getTimeInMillis = function() return 100 end

        local Hints = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticCampSiteHints.lua"
        )

        local roomHint, roomReason = Hints.Resolve({
            kind = "camp_site",
            scope = "room",
            roomQuery = "bedroom",
            roomType = "bedroom",
        }, { selectionOrigin = origin, cell = cell })
        T.truthy(roomHint, "room lookup produces a camp-site hint")
        T.equal(roomReason, nil, "a found room has no fallback reason")
        T.equal(roomHint.kind, "camp_site", "room hint keeps the primitive kind")
        T.equal(roomHint.scope, "room", "room hint keeps the resolved scope")
        T.equal(roomHint.siteID, "site:bedroom", "room hint keeps stable site identity")
        T.equal(roomHint.x, 10, "room projection keeps the selected coordinate")
        T.equal(roomHint.minX, 9, "room projection keeps bounded room geometry")
        T.equal(roomHint.score, 0.875, "room confidence keeps distance scoring")
        T.falsy(roomHint.object, "room projection does not retain world objects")
        T.equal(lastRoomQuery.text, "bedroom", "room search receives the bounded query")
        T.equal(lastRoomOptions.radius, 32, "room search keeps the local radius")

        local cachedRoom = Hints.Resolve({
            kind = "camp_site",
            scope = "room",
            roomQuery = "bedroom",
            roomType = "bedroom",
        }, { selectionOrigin = origin, cell = cell })
        T.equal(cachedRoom.siteID, "site:bedroom", "repeated room query returns cache")
        T.equal(roomLookups, 1, "repeated room query does not rescan geometry")

        local enumerated = Hints.Enumerate({
            selectionOrigin = origin,
            cell = cell,
        }, { maxRooms = 8 })
        T.equal(#enumerated, 1,
            "dynamic Camp discovery projects a valid loaded room")
        T.equal(enumerated[1].roomType, "bedroom",
            "dynamic Camp discovery preserves the room identity")
        T.equal(lastEnumerationQuery, nil,
            "dynamic Camp discovery does not filter rooms by the literal word room")

        local nearbyOnly = Hints.Enumerate({
            selectionOrigin = origin,
            cell = cell,
            campfireCandidates = {
                {
                    kind = "campfire",
                    campfireID = "far-fire",
                    x = 100,
                    y = 100,
                    z = 0,
                },
            },
        }, { maxRooms = 8 })
        T.equal(#nearbyOnly, 1,
            "dynamic Camp discovery rejects candidates outside server admission range")

        local campfireHint, campfireReason = Hints.Resolve({
            kind = "camp_site",
            scope = "campfire",
        }, { selectionOrigin = origin, cell = cell })
        T.truthy(campfireHint, "campfire lookup projects a world-target hint")
        T.equal(campfireReason, nil, "direct campfire lookup has no failure reason")
        T.equal(campfireHint.kind, "campfire", "campfire projection keeps its kind")
        T.equal(campfireHint.campfireID, "campfire@14:10:0",
            "campfire projection keeps the shared stable identity")
        T.equal(campfireHint.x, 14, "campfire projection keeps the primitive position")
        T.equal(lastCampfireTarget.concept, "CAMPFIRE",
            "campfire lookup delegates to the world-target resolver")

        roomSite = nil
        local fallbackHint, fallbackReason = Hints.Resolve({
            kind = "camp_site",
            scope = "room",
            roomID = "room:explicit",
            siteID = "site:explicit",
        }, { selectionOrigin = origin, cell = cell })
        T.truthy(fallbackHint, "explicit room may fall back to a nearby campfire")
        T.equal(fallbackReason, "campfire_fallback",
            "campfire fallback remains visible in the reason")
        T.equal(campfireLookups, 2, "explicit room fallback resolves one campfire")

        Hints.ClearCache()
        local exactHint, exactReason = Hints.Resolve({
            kind = "camp_site",
            scope = "room",
            roomID = "room:explicit",
            siteID = "site:explicit",
            requireExact = true,
        }, { selectionOrigin = origin, cell = cell })
        T.falsy(exactHint,
            "selected primitive refresh does not silently fall back to a campfire")
        T.equal(exactReason, "camp_site_hint_stale",
            "selected primitive refresh reports a stale exact room")
        T.equal(campfireLookups, 2,
            "exact selected-room refresh does not perform an extra campfire lookup")

        local ActionTargetHints = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_ActionTargetHints.lua"
        )
        local refreshCalls = 0
        local refreshedAction = ActionTargetHints.AttachCampSiteHint({
            action = "CAMP",
            target = {
                kind = "camp_site",
                scope = "room",
                roomID = "room:selected",
                siteID = "site:selected",
                x = 10,
                y = 10,
                z = 0,
            },
        }, { npcID = "npc-refresh" }, PNC.ConvoEngine.CampSite, {
            Resolve = function(target)
                refreshCalls = refreshCalls + 1
                T.truthy(target.requireExact,
                    "selected primitive refresh requests exact identity")
                return { kind = "camp_site", scope = "room", x = 11, y = 11, z = 0 }
            end,
        }, function() end)
        T.equal(refreshCalls, 1,
            "camp click refresh performs one bounded resolver call")
        T.equal(refreshedAction.target.clientHint.x, 11,
            "camp click sends the freshly resolved primitive")

        local reusedCalls = 0
        local reusedAction = ActionTargetHints.AttachCampSiteHint({
            action = "CAMP",
            target = {
                kind = "camp_site",
                scope = "here",
                clientHint = {
                    kind = "camp_site",
                    scope = "room",
                    siteID = "site:best",
                    roomID = "room:best",
                    x = 12,
                    y = 12,
                    z = 0,
                },
            },
        }, { npcID = "npc-auto" }, PNC.ConvoEngine.CampSite, {
            Resolve = function()
                reusedCalls = reusedCalls + 1
                return nil, "should_not_resolve"
            end,
        }, function() end)
        T.equal(reusedCalls, 0,
            "automatic camp selection reuses its bounded hint without rescanning")
        T.equal(reusedAction.target.clientHint.siteID, "site:best",
            "automatic camp selection preserves the observed best-site identity")

        Hints.ClearCache()
        local missingOrigin, missingReason = Hints.Resolve({
            kind = "camp_site",
            scope = "room",
        }, { cell = cell })
        T.falsy(missingOrigin, "missing origin does not produce a world hint")
        T.equal(missingReason, "world_origin_unavailable",
            "missing origin keeps its failure reason")
    end)

    T.test("semantic_camp_site", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local function list(values)
            return values
        end

        local function distance(x1, y1, x2, y2)
            local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
            local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
            return math.sqrt(dx * dx + dy * dy)
        end

        local function square(x, y, z, room, objects)
            local value = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getRoom = function() return room end,
                isInARoom = function() return room ~= nil end,
                isFree = function() return true end,
                getObjects = function() return objects or {} end,
            }
            return value
        end

        local bedroomDefinition = {
            getIDString = function() return "bedroom-1" end,
            getName = function() return "bedroom" end,
            getX = function() return 10 end,
            getY = function() return 10 end,
            getX2 = function() return 12 end,
            getY2 = function() return 12 end,
            getZ = function() return 0 end,
        }

        local bathroomDefinition = {
            getIDString = function() return "bathroom-1" end,
            getName = function() return "bathroom" end,
            getX = function() return 20 end,
            getY = function() return 10 end,
            getX2 = function() return 22 end,
            getY2 = function() return 12 end,
            getZ = function() return 0 end,
        }

        local bedroom = {}
        local bathroom = {}
        local bedroomBed = { bed = true }
        local outsideBed = { bed = true }
        local bedroomSquare = square(10, 10, 0, bedroom, { bedroomBed })
        local bedroomSquareTwo = square(11, 10, 0, bedroom, {})
        local bathroomSquare = square(20, 10, 0, bathroom, {})
        local outsideSquare = square(12, 10, 0, nil, { outsideBed })

        bedroom.getRoomDef = function() return bedroomDefinition end
        bedroom.getSquares = function() return list({ bedroomSquare, bedroomSquareTwo }) end
        bedroom.getFreeTile = function() return bedroomSquare end

        bathroom.getRoomDef = function() return bathroomDefinition end
        bathroom.getSquares = function() return list({ bathroomSquare }) end
        bathroom.getFreeTile = function() return bathroomSquare end

        local bedroomBuilding = {
            getID = function() return "building-1" end,
            getDef = function()
                return { getIDString = function() return "building-1" end }
            end,
            rooms = list({ bedroom, bathroom }),
            isToxic = function() return false end,
            isResidential = function() return true end,
        }
        bedroom.getBuilding = function() return bedroomBuilding end
        bathroom.getBuilding = function() return bedroomBuilding end

        local squares = {
            ["10:10:0"] = bedroomSquare,
            ["11:10:0"] = bedroomSquareTwo,
            ["12:10:0"] = outsideSquare,
            ["20:10:0"] = bathroomSquare,
        }
        local cell = {
            getBuildingList = function() return list({ bedroomBuilding }) end,
            getGridSquare = function(_, x, y, z)
                return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end,
        }
        getCell = function() return cell end

        local Geometry = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry.lua")
        local CampSite = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCampSite.lua")

        T.equal(CampSite.RoomLabel("UNKNOWN_ROOM", "custom_room"),
            "room", "unclassified rooms use the generic camp label")
        T.equal(CampSite.DisplayLabel({
            scope = CampSite.SCOPES.ROOM,
            roomName = "hallway",
        }), "hallway", "room display labels use a recognized room name")
        T.equal(CampSite.DisplayLabel({
            scope = CampSite.SCOPES.ROOM,
            roomName = "Custom Back Room",
        }), "Custom Back Room",
            "room display labels retain a bounded concrete room name")
        T.equal(CampSite.DisplayLabel({
            scope = CampSite.SCOPES.CAMPFIRE,
        }), "campfire", "campfire display labels remain explicit")
        local normalizedHere = CampSite.NormalizeTarget({
            kind = CampSite.KIND, scope = "room", query = "here",
        })
        T.equal(normalizedHere.scope, CampSite.SCOPES.HERE,
            "deictic room-shaped camp targets normalize to here")
        T.falsy(normalizedHere.query,
            "deictic normalization clears the stale room query")

        local player = {
            getX = function() return 10.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return bedroomSquare end,
        }

        local roomSite, roomReason = Geometry.FindNearestRoom(
            cell, player, { roomType = "BEDROOM", text = "bedroom" }, { radius = 32 })
        T.truthy(roomSite, "a loaded bedroom resolves as a camp site")
        T.equal(roomReason, nil, "room resolution has no failure reason")
        T.equal(roomSite.scope, CampSite.SCOPES.ROOM, "room site has room scope")
        T.equal(roomSite.roomID, "bedroom-1", "room identity uses RoomDef id")
        T.equal(roomSite.buildingID, "building-1", "room identity keeps building id")
        T.equal(roomSite.roomType, "BEDROOM", "room identity keeps normalized type")
        local fallbackCellSite, fallbackCellReason = Geometry.FindNearestRoom(
            nil, player, { roomType = "BEDROOM", text = "bedroom" },
            { cell = cell, radius = 32 })
        T.truthy(fallbackCellSite,
            "room discovery uses the cell supplied through options")
        T.equal(fallbackCellReason, nil, "option cell fallback resolves cleanly")
        T.truthy(Geometry.MatchesRoom(bedroomSquare, roomSite),
            "the selected room accepts its own squares")
        T.falsy(Geometry.MatchesRoom(bathroomSquare, roomSite),
            "the selected room rejects another room in the building")

        local outsideCell = {
            getBuildingList = function() return {} end,
            getGridSquare = cell.getGridSquare,
        }
        local outsidePlayer = {
            getX = function() return 12.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
            getCurrentSquare = function() return outsideSquare end,
        }
        local outsideRoom, outsideReason = Geometry.FindNearestRoom(
            outsideCell, outsidePlayer, {}, { radius = 8 })
        T.truthy(outsideRoom,
            "a nearby loaded room resolves even when the building index is empty")
        T.equal(outsideReason, nil,
            "nearby loaded-square room discovery has no failure reason")
        T.equal(outsideRoom.roomID, "bedroom-1",
            "outside discovery returns the nearby room identity")

        local localSquareLookups = 0
        local cappedCell = {
            getGridSquare = function(_, x, y, z)
                localSquareLookups = localSquareLookups + 1
                return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
            end,
        }
        local cappedRoom, cappedReason = Geometry.FindNearestRoom(
            cappedCell, outsidePlayer, {}, { radius = 8, maxLocalRooms = 1 })
        T.truthy(cappedRoom, "the local candidate cap still resolves a nearby room")
        T.equal(cappedRoom.roomID, "bedroom-1",
            "the local candidate cap keeps the nearby room selection")
        T.equal(cappedReason, nil, "capped local discovery succeeds")
        T.equal(localSquareLookups, 8,
            "nearby scanning stops after it reaches the unique-room candidate cap")

        PNC = {
            Const = {
                ORDER_CAMP = "camp",
                CAMP_RESOURCE_RADIUS = 3,
                CAMP_RESOURCE_MAX = 16,
                CAMP_RESOURCE_SCAN_SQUARES_PER_TICK = 64,
            },
            Core = { Now = function() return 1000 end, Distance = distance },
            Registry = { MarkDirty = function() end },
            FacilityResources = {},
            FacilityInteractionTargets = {
                ResolveResource = function(resource)
                    return { {
                        x = resource.x + 0.5, y = resource.y, z = resource.z,
                        resourceKey = resource.resourceKey,
                        resourceKind = resource.resourceKind,
                        sleepSurface = resource.sleepSurface,
                    } }
                end,
            },
        }

        -- The provider receives (square, object), so keep the test detector's
        -- signature aligned with the production detector contract.
        PNC.FacilityResources.GetDetector = function(id)
            if id ~= "bed" then return nil end
            return {
                matches = function(_, object) return object.bed == true end,
                describe = function(sq)
                    return {
                        x = sq:getX() + 0.5, y = sq:getY() + 0.5,
                        z = sq:getZ(), sleepSurface = "bed",
                    }
                end,
                key = function(resource) return "bed:" .. tostring(resource.x) end,
                sleepSurface = "bed", sleepPriority = 100,
            }
        end

        T.load("ProjectHoomans", "server", "PNC/World/CampResourceService/PNC_CampResourceService.lua")
        local Service = PNC.CampResourceService
        local record = {
            id = "npc:room-camp", alive = true, x = 10.5, y = 10.5, z = 0,
            runtime = {}, orderSpec = {
                kind = "camp", campId = "room:building-1:bedroom-1",
                scope = "room", siteScope = "room",
                siteID = roomSite.siteID, roomID = roomSite.roomID,
                buildingID = roomSite.buildingID, roomType = roomSite.roomType,
                roomBounds = roomSite.roomBounds,
                x = roomSite.x, y = roomSite.y, z = roomSite.z,
                radius = 3, resourceRadius = 3,
            },
        }

        local snapshot = Service.Capture(record, true)
        T.truthy(snapshot, "room camp capture completes")
        T.equal(snapshot.scope, "room", "room camp snapshot preserves scope")
        T.equal(#snapshot.resources, 1,
            "room camp capture excludes objects outside the selected room")
        T.equal(snapshot.resources[1].resourceKey, "bed:10.5",
            "room camp keeps the selected room's resource")

        local resource, target = Service.FindSleep(record, { abstract = true })
        T.truthy(resource and target, "room camp can use an in-room sleep resource")
        T.equal(resource.resourceKey, "bed:10.5",
            "room camp resource selection remains room-scoped")

        local CampBehavior = T.load("ProjectHoomans", "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Camp.lua")
        local activity = {
            campActivity = true, scope = CampSite.SCOPES.ROOM,
            siteScope = CampSite.SCOPES.ROOM,
            roomBounds = { minX = 10, minY = 10, maxX = 20, maxY = 20, z = 0 },
            campX = 10.5, campY = 10.5, campZ = 0, campRadius = 3,
        }
        local activityRecord = {
            id = "npc:room-activity", alive = true, x = 10.5, y = 10.5, z = 0,
            runtime = { facilityActivity = activity },
        }
        local safe, safetyReason = CampBehavior.CampActivityIsSafe(
            activityRecord, nil, activity, {
                kind = "facility_activity", x = 16.5, y = 10.5, z = 0,
            })
        T.truthy(safe,
            "room activities accept targets beyond the camp anchor radius")
        T.equal(safetyReason, nil,
            "room activity safety has no failure for an in-room target")
        local outsideSafe, outsideReason = CampBehavior.CampActivityIsSafe(
            activityRecord, nil, activity, {
                kind = "facility_activity", x = 22.5, y = 10.5, z = 0,
            })
        T.falsy(outsideSafe,
            "room activities reject targets outside the selected room")
        T.equal(outsideReason, "CAMP_ACTIVITY_TARGET_OUTSIDE_ROOM",
            "room boundary rejection reports a room-specific reason")

        local campfireActivity = {
            campActivity = true, scope = CampSite.SCOPES.CAMPFIRE,
            siteScope = CampSite.SCOPES.CAMPFIRE,
            campX = 10.5, campY = 10.5, campZ = 0, campRadius = 3,
        }
        local travellingZombie = {
            getX = function() return 20.5 end,
            getY = function() return 10.5 end,
            getZ = function() return 0 end,
        }
        local campfireSafe, campfireReason = CampBehavior.CampActivityIsSafe(
            { id = "npc:campfire-activity", alive = true,
                x = 20.5, y = 10.5, z = 0,
                runtime = { facilityActivity = campfireActivity } },
            travellingZombie, campfireActivity,
            { kind = "facility_activity", x = 10.5, y = 10.5, z = 0 })
        T.truthy(campfireSafe,
            "campfire activity allows travel toward the camp anchor")
        T.equal(campfireReason, nil,
            "campfire travel does not report a premature outside-area failure")
        campfireActivity.arrivalSettled = true
        local arrivedSafe, arrivedReason = CampBehavior.CampActivityIsSafe(
            { id = "npc:campfire-activity", alive = true,
                x = 10.5, y = 10.5, z = 0,
                runtime = { facilityActivity = campfireActivity } },
            { getX = function() return 10.5 end,
                getY = function() return 10.5 end,
                getZ = function() return 0 end },
            campfireActivity,
            { kind = "facility_activity", x = 10.5, y = 10.5, z = 0 })
        T.truthy(arrivedSafe, "arrived campfire activity remains inside its zone")
        T.equal(arrivedReason, nil,
            "arrived campfire activity has no safety failure")

        -- Public engine reads retain the exact geometry implementation functions.
        T.equal(Geometry.RuntimeAccess.Call, Geometry.Internal.Call)
        T.equal(Geometry.RuntimeAccess.Position, Geometry.Internal.Position)
        T.equal(Geometry.RuntimeAccess.RoomFor, Geometry.Internal.RoomFor)
        T.equal(Geometry._Internal, nil, "obsolete private adapter export removed")
    end)

    T.test("semantic_camp_task", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local CampSite = T.load("ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCampSite.lua")
        local roomAvailable = true
        local roomSite = {
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.ROOM,
            siteScope = CampSite.SCOPES.ROOM,
            siteID = "room:building-1:bedroom-1",
            roomID = "bedroom-1",
            buildingID = "building-1",
            roomType = "BEDROOM",
            x = 10.5, y = 10.5, z = 0,
            label = "bedroom", risk = "sheltered",
            mode = "walk", stopDistance = 0.7,
            radius = 3, resourceRadius = 12,
            roomBounds = { minX = 10, minY = 10, maxX = 12, maxY = 12, z = 0 },
        }
        local campfireSite = {
            kind = "campfire",
            targetID = "campfire@4:4:0",
            x = 4.5, y = 4.5, z = 0,
            stopDistance = 1.25,
        }
        local Geometry = {
            FindNearestRoom = function()
                if roomAvailable then return roomSite end
                return nil, "room_not_found"
            end,
        }
        local WorldTargets = {
            Resolve = function(target)
                if target and target.kind == "campfire" then
                    return campfireSite
                end
                return nil, "unsupported_target"
            end,
        }
        local submittedPlan
        local registeredHandler
        local Plans = {
            Submit = function(plan)
                submittedPlan = plan
                return true, plan
            end,
        }
        local Requests = {
            RegisterHandler = function(action, handler)
                if action == "CAMP" then registeredHandler = handler end
                return true
            end,
        }
        local player = {
            getX = function() return 10 end,
            getY = function() return 10 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Core = { Now = function() return 1000 end },
            ConvoEngine = {
                CampSite = CampSite,
                CampSiteGeometry = Geometry,
                WorldTargetResolver = WorldTargets,
                ActionPlanService = Plans,
                TaskRequestService = Requests,
            },
        }

        local Resolver = T.load("ProjectHoomans", "server",
            "PNC/ConvoEngine/PNC_SemanticCampSiteResolver.lua")

        local resolvedRoom, roomReason = Resolver.Resolve({
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.ROOM,
            roomQuery = "bedroom",
        }, { player = player, cell = {} })
        T.equal(roomReason, nil, "explicit room camp has no resolution error")
        T.equal(resolvedRoom.siteID, roomSite.siteID,
            "explicit room camp resolves the authoritative room")

        roomAvailable = false
        local resolvedHere, hereReason = Resolver.Resolve({
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.HERE,
        }, { player = player, cell = {} })
        T.equal(hereReason, nil, "here camp falls back without an error")
        T.equal(resolvedHere.scope, CampSite.SCOPES.CAMPFIRE,
            "here camp falls back to a nearby campfire")

        local missingRoom, missingReason = Resolver.Resolve({
            kind = CampSite.KIND,
            scope = CampSite.SCOPES.ROOM,
            roomQuery = "bedroom",
        }, { player = player, cell = {} })
        T.truthy(missingRoom,
            "missing room type falls back to the nearest available camp site")
        T.equal(missingRoom.scope, CampSite.SCOPES.CAMPFIRE,
            "missing room type falls back to a campfire")
        T.equal(missingReason, nil,
            "campfire fallback does not report an unresolved room")

        roomAvailable = true
        local Handler = T.load("ProjectHoomans", "server",
            "PNC/ConvoEngine/PNC_SemanticCampTaskHandler.lua")
        T.truthy(registeredHandler == Handler,
            "CAMP handler registers with the shared task service")
        local clientValidationCalls = 0
        local broadResolutionCalls = 0
        local originalValidateClientSite = Resolver.ValidateClientSite
        local originalResolve = Resolver.Resolve
        Resolver.ValidateClientSite = function(target, context)
            clientValidationCalls = clientValidationCalls + 1
            return roomSite
        end
        Resolver.Resolve = function(target, context)
            broadResolutionCalls = broadResolutionCalls + 1
            return originalResolve(target, context)
        end
        local result = Handler.Submit({
            intent = "REQUEST",
            action = "CAMP",
            rawText = "Let's camp in the bedroom",
            confidence = 0.96,
            recipient = { id = "npc:camp" },
            target = {
                kind = CampSite.KIND,
                scope = CampSite.SCOPES.ROOM,
                roomQuery = "bedroom",
                clientHint = {
                    kind = CampSite.KIND,
                    scope = CampSite.SCOPES.ROOM,
                    siteID = roomSite.siteID,
                    roomID = roomSite.roomID,
                    buildingID = roomSite.buildingID,
                    x = roomSite.x,
                    y = roomSite.y,
                    z = roomSite.z,
                },
            },
        }, { npcID = "npc:camp", player = player })
        T.truthy(result.accepted, "CAMP admission accepts a resolved room")
        T.equal(submittedPlan.steps[1].action, "MOVE_TO",
            "camp plan starts with the shared movement step")
        T.equal(submittedPlan.steps[2].action, "VERIFY_CAMP_SITE",
            "camp plan verifies arrival before committing")
        T.equal(submittedPlan.steps[3].action, "COMMIT_CAMP_ORDER",
            "camp plan commits the durable order last")
        T.equal(submittedPlan.steps[1].parameters.target.x, roomSite.x,
            "camp movement uses the resolved room anchor")
        T.equal(clientValidationCalls, 1,
            "client-originated CAMP uses exact hint validation")
        T.equal(broadResolutionCalls, 0,
            "client-originated CAMP does not fall back to broad discovery")
        Resolver.ValidateClientSite = originalValidateClientSite
        Resolver.Resolve = originalResolve

        local noHint = Handler.Submit({
            intent = "REQUEST",
            action = "CAMP",
            rawText = "Let's camp here",
            confidence = 0.96,
            recipient = { id = "npc:camp" },
            target = { kind = CampSite.KIND, scope = CampSite.SCOPES.HERE },
        }, { npcID = "npc:camp", player = player })
        T.falsy(noHint.accepted,
            "client-originated CAMP without an observation is rejected")
        T.equal(noHint.reason, "camp_site_hint_required",
            "missing client observation has a stable rejection reason")
    end)

    T.test("semantic_client_world_target_hint", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = { ConvoEngine = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        local object = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return nil end,
            getSpriteName = function() return "trashcontainers_01_16" end,
            getSprite = function()
                return { getName = function() return "trashcontainers_01_16" end }
            end,
        }
        local clutterObjectA = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return "unrelated furniture" end,
            getSpriteName = function() return "furniture_misc_01_0" end,
        }
        local clutterObjectB = {
            getObjectName = function() return "IsoObject" end,
            getName = function() return "unrelated furniture" end,
            getSpriteName = function() return "furniture_misc_01_1" end,
        }
        local campfire = {
            getX = function() return 4 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local squareLookups = 0
        local square = {
            getX = function() return 4 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getCampfire = function() return campfire end,
            getObjects = function()
                return {
                    size = function() return 1 end,
                    get = function(_, index) return index == 0 and object or nil end,
                }
            end,
        }
        local clutterSquareA = {
            getX = function() return -11 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getObjects = function() return { clutterObjectA } end,
        }
        local clutterSquareB = {
            getX = function() return -10 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
            getObjects = function() return { clutterObjectB } end,
        }
        local cell = {
            getGridSquare = function(_, x, y, z)
                squareLookups = squareLookups + 1
                if x == -11 and y == 0 and z == 0 then return clutterSquareA end
                if x == -10 and y == 0 and z == 0 then return clutterSquareB end
                return x == 4 and y == 0 and z == 0 and square or nil
            end,
        }
        local origin = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local now = 100
        local scans = 0

        getCell = function()
            scans = scans + 1
            return cell
        end
        getTimeInMillis = function() return now end

        local Hints = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticWorldTargetHints.lua"
        )

        local hint, reason = Hints.Resolve({
            kind = "phrase",
            text = "bin",
            unresolved = true,
        }, { origin = origin })
        T.truthy(hint, "a loaded recycle-bin sprite is found for the word bin")
        T.equal(reason, nil, "a confident client target has no failure reason")
        T.equal(hint.kind, "recycle_bin", "the client returns the canonical target kind")
        T.equal(hint.x, 4, "the client returns only the object position")
        T.equal(hint.y, 0, "the client returns the object position y")
        T.truthy(hint.score >= 0.9, "an exact target alias receives high confidence")
        T.falsy(hint.object, "a Java object is not included in the client hint")
        T.falsy(hint.square, "a Java square is not included in the client hint")
        local firstSquareLookups = squareLookups

        local campfireHint, campfireReason = Hints.Resolve({
            kind = "phrase",
            text = "campfire",
            unresolved = true,
        }, { origin = origin })
        T.truthy(campfireHint, "a loaded GlobalObject campfire is found locally")
        T.equal(campfireReason, nil, "a confident campfire target has no failure reason")
        T.equal(campfireHint.kind, "campfire",
            "the client returns the canonical campfire target kind")
        T.equal(campfireHint.targetID, "campfire@4:0:0",
            "GlobalObject campfires use the shared server-compatible identity")
        T.equal(squareLookups, firstSquareLookups,
            "campfire lookup reuses the loaded-cell observation cache")

        local typoHint, typoReason = Hints.Resolve({
            kind = "phrase",
            text = "recycel bin",
            unresolved = true,
        }, { origin = origin })
        T.truthy(typoHint, "a bounded spelling correction finds the same object")
        T.equal(typoReason, nil, "a corrected object phrase remains actionable")
        T.equal(typoHint.kind, "recycle_bin",
            "a corrected phrase uses the canonical world-target kind")
        T.equal(squareLookups, firstSquareLookups,
            "different phrases reuse the short-lived loaded-cell observation cache")

        local cached = Hints.Resolve({
            kind = "phrase",
            text = "bin",
            unresolved = true,
        }, { origin = origin })
        T.equal(cached.x, 4, "repeated target lookup returns the cached primitive")
        T.equal(scans, 3,
            "each distinct phrase is scanned once and exact repeats are cached")

        local boundedHint, boundedReason = Hints.Resolve({
            kind = "phrase",
            text = "bin",
            unresolved = true,
        }, { origin = origin }, { maxObjects = 2, cacheMs = 0 })
        T.truthy(boundedHint,
            "nearby targets are found even when the bounded scan sees distant clutter")
        T.equal(boundedReason, nil, "a bounded nearest-first scan remains actionable")
        T.equal(boundedHint.x, 4, "nearest-first scanning reaches the nearby bin")

        local unavailable, unavailableReason = Hints.Resolve({
            kind = "phrase",
            text = "tree",
            unresolved = true,
        }, { origin = origin })
        T.falsy(unavailable, "unknown world vocabulary does not invent a target")
        T.equal(unavailableReason, "target_profile_unavailable",
            "unknown world vocabulary reports a safe reason")

        local captured
        PNC.Registry = {
            GetLiveZombie = function() return origin end,
        }
        PNC.ConvoEngine.CommandAdapter = {
            Dispatch = function() return { status = "unmapped" } end,
        }
        PNC.ConvoEngine.TaskAdapter = {
            Dispatch = function(actionIntent)
                captured = actionIntent
                return {
                    status = "accepted",
                    accepted = true,
                    request = { requestID = "task:1" },
                }
            end,
        }
        PNC.ConvoEngine.DialogueInput = { Internal = {} }
        local Input = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/Input_Actions.lua"
        )
        local dispatched = Input.Internal.DispatchAction({
            spec = {
                npcID = "npc:alice",
                context = { player = origin },
            },
            session = {
                conversationID = "conversation:1",
                characterUUID = "player:1",
            },
        }, {
            sequence = "turn:1",
            ir = { normalizedText = "wait at the bin", confidence = 0.96 },
            decision = {
                branch = "COMMAND_ACCEPTED",
                route = "deterministic",
                actionIntent = {
                    intent = "REQUEST",
                    action = "WAIT_AT",
                    target = {
                        kind = "phrase",
                        text = "bin",
                        unresolved = true,
                    },
                },
            },
        }, "wait at the bin")
        T.equal(dispatched.status, "accepted",
            "the semantic action remains on the normal task transport")
        T.truthy(captured and captured.target and captured.target.clientHint,
            "the client hint is attached at the action boundary")
        T.equal(captured.target.clientHint.kind, "recycle_bin",
            "the attached hint preserves the canonical target kind")
    end)

    T.test("semantic_cognition_client", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
        })
        getModFileReader = function(modID, path)
            if modID ~= "ProjectHoomans" and modID ~= "PsychopatzCore" then
                return nil
            end
            local handle = io.open(
                T.path(modID, "common_mod", path),
                "r"
            )
            if not handle then return nil end
            return {
                readLine = function() return handle:read("*l") end,
                close = function() return handle:close() end,
            }
        end

        PNC = {
            Core = { Now = function() return 100 end },
            Network = { ClientState = {} },
        }
        PNC.ConvoEngine = PNC.ConvoEngine or {}

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Memory/PNC_ConversationMemory.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCognitionProjection.lua"
        )
        local Cognition = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticCognitionClient.lua"
        )

        Cognition.Reset()
        local memory = PNC.Conversation.Memory
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/EventTypes/00_PNC_ConversationMemoryEventTypes.lua"
        )
        T.autoLoadDir(
            "ProjectHoomans",
            "common_shared",
            "PNC/Conversation/Definitions/Memory/GossipTemplates"
        )
        local accepted
        local reason
        accepted, reason = Cognition.ApplyPayload({
            requestID = "request:1",
            projection = {
                npcID = "observer",
                revision = 2,
                facts = {
                    {
                        subject = "SEEN",
                        targetID = "sarah",
                        targetName = "Sarah",
                        status = "known",
                        value = true,
                        source = "witnessed",
                        observedAt = 10,
                    },
                },
            },
        })
        T.equal(accepted, true, "client accepts a valid cognition projection")
        T.equal(reason, "updated", "client reports a fresh projection")
        T.equal(
            Cognition.GetFact("observer", "SEEN", "sarah").value,
            true,
            "client cache exposes the received fact"
        )

        accepted, reason = Cognition.ApplyPayload({
            projection = {
                npcID = "observer",
                revision = 1,
                facts = {
                    {
                        subject = "SEEN",
                        targetID = "sarah",
                        status = "known",
                        value = false,
                        observedAt = 1,
                    },
                },
            },
        })
        T.equal(accepted, true, "stale packets are harmlessly acknowledged")
        T.equal(reason, "stale_projection", "client identifies stale packets")
        T.equal(
            Cognition.GetFact("observer", "SEEN", "sarah").value,
            true,
            "stale packets cannot overwrite the current fact"
        )

        accepted, reason = Cognition.ApplyPayload({
            projection = {
                npcID = "observer",
                revision = 3,
                replace = true,
                scope = { subject = "SEEN", targetID = "sarah" },
                facts = {},
            },
        })
        T.equal(accepted, true, "client accepts an empty scoped replacement")
        T.equal(reason, "updated", "client reports the cache removal")
        T.falsy(Cognition.GetFact("observer", "SEEN", "sarah"),
            "client removes facts absent from an authoritative replacement")

        accepted, reason = Cognition.ApplyPayload({
            projection = {
                npcID = "other_observer",
                revision = 1,
                facts = {},
            },
        })
        T.equal(accepted, true, "a distinct NPC receives an isolated cache entry")
        T.falsy(Cognition.GetFact("other_observer", "SEEN", "sarah"),
            "NPC cognition caches remain isolated by observer")

        accepted, reason = Cognition.ApplyPayload({
            npcID = "observer",
            reason = "invalid_lease",
            requestID = "request:2",
        })
        T.equal(accepted, false, "failed server projection does not create facts")
        T.equal(reason, "invalid_lease", "client preserves server rejection reason")

        local completedRequest
        local completedPayload
        local gossipRequest = { requestID = "gossip:1" }
        local clientState = PNC.Network.ClientState
        PNC.ConvoEngine.DialogueInput = {
            CompleteGossipRequest = function(request, payload)
                completedRequest = request
                completedPayload = payload
                return true
            end,
        }
        clientState.pendingSemanticCognition.observer = {
            requestID = "gossip:1",
            targetID = "self",
            subject = "GOSSIP",
        }
        clientState.semanticCognitionDialogueRequests["gossip:1"] = gossipRequest
        accepted = Cognition.ApplyPayload({
            requestID = "gossip:1",
            targetID = "self",
            projection = {
                npcID = "observer",
                revision = 4,
                facts = {},
            },
            g = { 4002 },
            gs = "Mara",
        })
        T.equal(accepted, true,
            "client accepts server-projected shareable gossip")
        T.equal(completedRequest, gossipRequest,
            "server gossip response completes its matching dialogue request")
        T.equal(completedPayload.requestID, "gossip:1",
            "gossip callback preserves response correlation")
        local gossipContext = Cognition.GetGossipContext("observer", "self")
        T.equal(gossipContext.statements[1],
            "I got away when a whole horde came after me.",
            "client renders the horde gossip template from the server payload")
        T.falsy(clientState.pendingSemanticCognition.observer,
            "completed gossip request leaves no stale cognition request")

        local failedGossipRequest = { requestID = "gossip:2" }
        clientState.pendingSemanticCognition.observer = {
            requestID = "gossip:2",
            targetID = "self",
            subject = "GOSSIP",
        }
        clientState.semanticCognitionDialogueRequests["gossip:2"] =
            failedGossipRequest
        accepted, reason = Cognition.ApplyPayload({
            npcID = "observer",
            requestID = "gossip:2",
            targetID = "self",
            reason = "invalid_lease",
        })
        T.equal(accepted, false,
            "server rejection does not create a cognition projection")
        T.equal(reason, "invalid_lease",
            "client preserves a gossip request rejection")
        T.equal(completedRequest, failedGossipRequest,
            "rejected gossip request still completes its pending dialogue turn")
        T.equal(completedPayload.reason, "invalid_lease",
            "rejected gossip completion keeps the server reason")
        T.falsy(Cognition.GetGossipContext("observer", "self"),
            "rejected gossip does not leave stale memory statements")

        local staleTargetRequest = { requestID = "gossip:3" }
        clientState.pendingSemanticCognition.observer = {
            requestID = "gossip:3",
            targetID = "sarah",
            subject = "GOSSIP",
        }
        clientState.semanticCognitionDialogueRequests["gossip:3"] =
            staleTargetRequest
        accepted, reason = Cognition.ApplyPayload({
            npcID = "observer",
            requestID = "gossip:3",
            targetID = "mara",
            projection = {
                npcID = "observer",
                revision = 5,
                facts = {},
            },
            g = { 1001 },
            gs = "Mara",
        })
        T.equal(accepted, false,
            "matching request IDs cannot cross cognition target scopes")
        T.equal(reason, "stale_cognition_target",
            "client reports a stale target response")
        T.equal(completedRequest, staleTargetRequest,
            "stale target responses complete the matching pending dialogue turn")
        T.equal(completedPayload.reason, "stale_cognition_target",
            "stale target completion preserves the rejection reason")
        T.falsy(clientState.pendingSemanticCognition.observer,
            "stale target responses clear the pending cognition request")
        T.falsy(Cognition.GetGossipContext("observer", "sarah"),
            "stale target gossip cannot populate the requested target context")

        local staleRequest = { requestID = "gossip:4" }
        clientState.pendingSemanticCognition.observer = {
            requestID = "gossip:4",
            targetID = "sarah",
            subject = "GOSSIP",
        }
        clientState.semanticCognitionDialogueRequests["gossip:4"] = staleRequest
        accepted, reason = Cognition.ApplyPayload({
            npcID = "observer",
            requestID = "gossip:old",
            targetID = "sarah",
            projection = {
                npcID = "observer",
                revision = 6,
                facts = {},
            },
            g = { 1001 },
            gs = "Sarah",
        })
        T.equal(accepted, false,
            "late cognition responses cannot replace a newer pending request")
        T.equal(reason, "stale_cognition_request",
            "client reports a stale request response")
        T.equal(completedRequest, staleRequest,
            "stale request responses complete the current pending dialogue turn")
        T.equal(completedPayload.reason, "stale_cognition_request",
            "stale request completion preserves the rejection reason")
        T.falsy(clientState.pendingSemanticCognition.observer,
            "stale request responses clear the pending cognition request")
    end)

    T.test("semantic_cognition_evidence", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
        })

        local remembered
        local rememberCount = 0

        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            ConvoEngine = {},
        }

        PNC.ConvoEngine.CognitionService = {
            Remember = function(observerID, fact)
                rememberCount = rememberCount + 1
                remembered = { observerID = observerID, fact = fact }
                return true, fact, { revision = rememberCount }
            end,
        }

        local Evidence = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticCognitionEvidence.lua"
        )

        local observer = {
            id = "observer",
            x = 0,
            y = 0,
            z = 0,
            alive = true,
        }
        local target = {
            id = "sarah",
            name = "Sarah",
            x = 5,
            y = 0,
            z = 0,
            alive = true,
        }

        local accepted, fact = Evidence.RecordVisibleNPC(observer, target, {
            observedAt = 10,
            visibilityKind = "clear",
        })
        T.equal(accepted, true, "line-of-sight evidence is recorded")
        T.equal(remembered.observerID, "observer",
            "evidence is stored against the observing NPC")
        T.equal(fact.subject, "SEEN", "visibility maps to the SEEN semantic subject")
        T.equal(fact.targetID, "sarah", "visibility retains the target identity")
        T.equal(fact.status, "known", "proven visibility is known, not guessed")
        T.equal(fact.location.distanceBand, "nearby",
            "visibility stores a bounded location band")
        T.equal(fact.location.observedX, 5,
            "observation retains server-side position evidence")
        T.equal(fact.evidence.kind, "line_of_sight",
            "fact diagnostics identify the evidence source")

        accepted = Evidence.RecordVisibleNPC(observer, target, {
            observedAt = 10.01,
            visibilityKind = "clear",
        })
        T.equal(accepted, false, "repeated observations are throttled")
        T.equal(rememberCount, 1, "throttling avoids repeated persistence writes")

        target.x = 30
        accepted, fact = Evidence.RecordVisibleNPC(observer, target, {
            observedAt = 10.1,
            visibilityKind = "clearthroughwindow",
        })
        T.equal(accepted, true, "a later observation refreshes cognition")
        T.equal(rememberCount, 2, "later evidence is persisted once")
        T.equal(fact.location.distanceBand, "not_far",
            "later observations update the location band")

        accepted = Evidence.RecordVisibleNPC(observer, observer, {
            observedAt = 11,
        })
        T.equal(accepted, false, "self-observation is rejected safely")

        PNC.Core.IsAuthority = function() return false end
        accepted = Evidence.RecordVisibleNPC(observer, target, {
            observedAt = 12,
        })
        T.equal(accepted, false, "clients cannot write cognition evidence")
    end)

    T.test("semantic_cognition_fact", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PsychopatzCore = {}
        PNC = {
            Network = { ClientState = {} },
        }

        local Semantic = T.load(
            "PsychopatzCore",
            "shared",
            "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic.lua"
        )
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueState.lua")
        T.load("PsychopatzCore", "shared", "PsychopatzCore/ConvoEngine/DialogueRouter.lua")
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCatalog.lua"
        )
        local Facts = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Facts.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCognitionProjection.lua"
        )
        local Cognition = T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/PNC_SemanticCognitionClient.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/ConvoEngine/Dialogue/CognitionFactSource.lua"
        )
        local Policy = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Policy.lua"
        )
        local EntityResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticEntityResolver.lua"
        )
        local ReferenceResolver = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ReferenceResolver.lua"
        )

        Cognition.ApplyPayload({
            projection = {
                npcID = "observer",
                revision = 1,
                facts = {
                    {
                        subject = "SEEN",
                        targetID = "sarah",
                        targetName = "Sarah",
                        status = "known",
                        value = true,
                        source = "witnessed",
                        observedAt = 10,
                    },
                },
            },
        })

        local entityIndex = EntityResolver.BuildIndex({
            { id = "sarah", entityType = "npc", name = "Sarah" },
        })
        local router = PsychopatzCore.ConvoEngine.DialogueRouter.New({
            stateSpec = { maxEvents = 4 },
            parser = Semantic.Parser.Parse,
            contextResolver = function(ir, state, context, options)
                local output = ReferenceResolver.Resolve(ir, state, context, options)
                return Facts.Annotate(output, state, context, options)
            end,
            policy = Policy,
            context = {
                npcID = "observer",
                llmEnabled = false,
                semanticEntityIndex = entityIndex,
            },
        })

        local preview = router:Preview("Did you see Sarah?")
        T.equal(preview.ir.extensions.facts.SEEN.status, "known",
            "NPC cognition projection becomes a semantic fact")
        T.equal(preview.ir.extensions.facts.SEEN.provider,
            "client_npc_cognition_projection",
            "cognition facts identify their authoritative projection provider")
        T.equal(preview.decision.route, "deterministic",
            "known NPC cognition stays on the local route")
        T.equal(preview.decision.response.fallback, "Yes, I saw Sarah.",
            "local dialogue uses the NPC cognition fact")
    end)

    T.test("semantic_cognition_projection", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        PNC = {}
        local Projection = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCognitionProjection.lua"
        )

        local projection = Projection.Normalize({
            npcID = "observer",
            revision = 4,
            facts = {
                {
                    subject = "SEEN",
                    targetID = "sarah",
                    targetName = "Sarah",
                    status = "known",
                    value = true,
                    source = "witnessed",
                    confidence = 0.94,
                    observedAt = 12,
                    recordedAt = 12,
                },
                {
                    subject = "LOCATION",
                    targetID = "john",
                    status = "known",
                    location = { label = "church", precision = "named" },
                    source = "witnessed",
                    observedAt = 10,
                },
                {
                    subject = "SECRET",
                    targetID = "sarah",
                    status = "known",
                    value = "not for the client",
                    clientVisible = false,
                    observedAt = 20,
                },
            },
        }, "observer")

        T.equal(projection.npcID, "observer", "projection keeps observer identity")
        T.equal(projection.revision, 4, "projection keeps authoritative revision")
        T.equal(
            projection.facts[Projection.Key("SEEN", "sarah")].value,
            true,
            "projection normalizes a boolean cognition fact"
        )
        T.equal(
            projection.facts[Projection.Key("LOCATION", "john")].location.label,
            "church",
            "projection preserves bounded structured fact values"
        )

        local filtered = Projection.BuildClientProjection(projection, "observer", {
            subject = "SEEN",
            targetID = "sarah",
        })
        T.truthy(filtered.facts[Projection.Key("SEEN", "sarah")],
            "client projection includes the requested fact")
        T.equal(filtered.replace, true,
            "client projection is an authoritative scoped replacement")
        T.equal(filtered.scope.subject, "SEEN",
            "client projection records its subject scope")
        T.falsy(filtered.facts[Projection.Key("LOCATION", "john")],
            "client projection does not send unrelated facts")
        T.falsy(filtered.facts[Projection.Key("SECRET", "sarah")],
            "client projection excludes non-visible facts")

        local privateObservation = Projection.BuildClientProjection(
            Projection.Normalize({
                npcID = "observer",
                facts = {
                    {
                        subject = "SEEN",
                        targetID = "sarah",
                        status = "known",
                        value = true,
                        source = "witnessed",
                        sourceID = "server-only-observer",
                        location = {
                            distanceBand = "nearby",
                            precision = "band",
                            observedX = 100,
                            observedY = 200,
                        },
                        evidence = { kind = "line_of_sight" },
                        observedAt = 22,
                    },
                },
            }, "observer"),
            "observer",
            { subject = "SEEN", targetID = "sarah" }
        )
        T.falsy(privateObservation.facts[Projection.Key("SEEN", "sarah")]
            .location.observedX,
            "client projection redacts exact observation coordinates")
        T.falsy(privateObservation.facts[Projection.Key("SEEN", "sarah")].sourceID,
            "client projection redacts private source identity")
        T.falsy(privateObservation.facts[Projection.Key("SEEN", "sarah")].evidence,
            "client projection redacts private observation evidence")

        local accepted
        local updated
        accepted, updated, projection = Projection.Upsert(projection, {
            subject = "SEEN",
            targetID = "sarah",
            targetName = "Sarah",
            status = "known",
            value = false,
            source = "heard",
            confidence = 0.60,
            observedAt = 13,
        }, "observer")
        T.equal(accepted, true, "newer cognition evidence is accepted")
        T.equal(updated.value, false, "newer cognition replaces an older belief")
        T.equal(projection.revision, 5, "accepted cognition increments revision")

        accepted = Projection.Upsert(projection, {
            subject = "SEEN",
            targetID = "sarah",
            status = "known",
            value = true,
            source = "witnessed",
            confidence = 1,
            observedAt = 11,
        }, "observer")
        T.equal(accepted, false, "older cognition evidence is rejected")

        local merged
        local changed
        merged, changed = Projection.Merge(nil, {
            npcID = "observer",
            revision = 8,
            facts = {
                {
                    subject = "SEEN",
                    targetID = "sarah",
                    status = "known",
                    value = true,
                    observedAt = 15,
                },
            },
        }, "observer")
        T.truthy(merged, "client merge accepts a matching observer projection")
        T.equal(changed, true, "client merge reports fact changes")
        T.equal(
            Projection.Get(merged, "SEEN", "sarah").value,
            true,
            "client merge exposes the received cognition fact"
        )

        merged, changed = Projection.Merge(merged, {
            npcID = "observer",
            revision = 9,
            replace = true,
            scope = { subject = "SEEN", targetID = "sarah" },
            facts = {},
        }, "observer")
        T.equal(changed, true,
            "scoped replacement removes facts forgotten by the authority")
        T.falsy(Projection.Get(merged, "SEEN", "sarah"),
            "forgotten scoped facts do not remain in the client cache")

        local stale
        local staleChanged
        stale, staleChanged = Projection.Merge(merged, {
            npcID = "observer",
            revision = 7,
            facts = {},
        }, "observer")
        T.truthy(stale, "stale merge keeps the current projection")
        T.equal(staleChanged, false, "client merge rejects stale projection revisions")

        local expired = Projection.Normalize({
            npcID = "observer",
            facts = {
                {
                    subject = "SEEN",
                    targetID = "sarah",
                    status = "known",
                    value = true,
                    observedAt = 1,
                    expiresAt = 2,
                },
            },
        }, "observer")
        T.falsy(Projection.Get(expired, "SEEN", "sarah", 2),
            "expired cognition does not become a deterministic fact")
    end)

    T.test("semantic_cognition_service", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        local dirtyDomain
        local sent

        PNC = {
            Core = {
                Now = function() return 48 end,
                IsAuthority = function() return true end,
            },
            ConvoEngine = {},
            Registry = { Data = {} },
            Network = {},
            ConversationScene = {},
            Identity = {
                HashText = function(value, seed)
                    local hash = tonumber(seed) or 5381
                    local index
                    for index = 1, #tostring(value or "") do
                        hash = (hash * 33 + string.byte(value, index)) % 2147483646
                    end
                    return math.max(1, hash)
                end,
                MixSeed = function(seed) return tonumber(seed) end,
            },
        }

        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end

        function PNC.Registry.MarkDirty(_, domain)
            dirtyDomain = domain
            return true
        end

        function PNC.ConversationScene.ValidateConversationLease(
            record, _, token
        )
            if record.runtime and record.runtime.conversationLease
                and tostring(record.runtime.conversationLease.token)
                    == tostring(token or "")
            then
                return true, record.runtime.conversationLease
            end
            return false, "invalid_conversation"
        end

        function PNC.Network.SendSemanticCognition(
            player, projection, reason, requestID, npcID, targetID
        )
            sent = {
                player = player,
                projection = projection,
                reason = reason,
                requestID = requestID,
                npcID = npcID,
                targetID = targetID,
            }
            return true
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Conversation/Memory/PNC_ConversationMemory.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/PNC_SemanticCognitionProjection.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Relationships/PNC_EntityRef.lua"
        )
        local Service = T.load(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticCognitionService.lua"
        )

        local record = {
            id = "observer",
            name = "Mara",
            identitySeed = 17,
            alive = true,
            runtime = {
                conversationLease = { token = "lease:1" },
            },
        }
        PNC.Registry.Data.observer = record

        local accepted, fact, projection = Service.Remember("observer", {
            subject = "SEEN",
            targetID = "sarah",
            targetName = "Sarah",
            known = true,
            value = true,
            source = "witnessed",
            evidence = { method = "line_of_sight" },
            observedAt = 40,
            recordedAt = 40,
        })
        T.equal(accepted, true, "authority accepts evidenced cognition")
        T.equal(fact.status, "known", "known compatibility flag normalizes safely")
        T.equal(record.semanticCognition.revision, 1,
            "remembering cognition increments the projection revision")
        T.equal(dirtyDomain, "semantic_cognition",
            "cognition writes use the existing persistence dirty boundary")

        accepted = Service.Remember("observer", {
            subject = "SECRET",
            targetID = "sarah",
            status = "known",
            value = "private",
            clientVisible = false,
            observedAt = 41,
        })
        T.equal(accepted, true, "private cognition can be stored authoritatively")

        local filtered = Service.BuildProjection("observer", {
            subject = "SEEN",
            targetID = "sarah",
        })
        T.truthy(filtered.facts["SEEN|sarah"],
            "projection includes only the requested public fact")
        T.falsy(filtered.facts["SECRET|sarah"],
            "projection never exposes private cognition")

        local player = {
            getUsername = function() return "Alex" end,
        }
        local conversationProjection, reason = Service.BuildForConversation(
            player,
            "observer",
            {
                subject = "SEEN",
                targetID = "sarah",
                conversationToken = "lease:1",
            }
        )
        T.truthy(conversationProjection, "valid conversation lease permits projection")
        T.equal(reason, nil, "valid cognition projection has no failure reason")

        local memory = PNC.Conversation.Memory
        T.load(
            "ProjectHoomans",
            "common_lua",
            "PNC/Conversation/Definitions/Memory/EventTypes/00_PNC_ConversationMemoryEventTypes.lua"
        )
        T.autoLoadDir(
            "ProjectHoomans",
            "common_shared",
            "PNC/Conversation/Definitions/Memory/GossipTemplates"
        )
        local playerKey = "player:Alex:char_gossip"
        PNC.PlayerCharacters = {
            GetEntityKey = function() return playerKey end,
        }
        local playerTarget = memory.Events.ResolveTarget(playerKey)
        record.memory = {
            v = memory.Events.VERSION,
            d = 1,
            l = {
                1102,
                playerTarget.seed,
                1,
                memory.Events.FLAG_SHAREABLE + memory.Events.FLAG_DURABLE,
            },
        }
        local gossipProjection = Service.BuildForConversation(
            player,
            "observer",
            {
                subject = "GOSSIP",
                targetID = "self",
                conversationToken = "lease:1",
            }
        )
        T.equal(gossipProjection._memoryGossip.codes[1], 2003,
            "targetless gossip resolves the authenticated player's shareable memory")
        T.equal(gossipProjection._memoryGossip.subject, "Alex",
            "targetless gossip uses the authenticated player's display identity")

        local npcTarget = memory.Events.ResolveTarget("npc:observer")
        record.memory = {
            v = memory.Events.VERSION,
            d = 1,
            l = {
                1104,
                npcTarget.seed,
                1,
                memory.Events.FLAG_SHAREABLE + memory.Events.FLAG_DURABLE,
            },
        }
        local selfGossipProjection = Service.BuildForConversation(
            player,
            "observer",
            {
                subject = "GOSSIP",
                targetID = "self",
                conversationToken = "lease:1",
            }
        )
        T.equal(selfGossipProjection._memoryGossip.codes[1], 4002,
            "targetless gossip falls back to the NPC's shareable horde memory")
        T.equal(selfGossipProjection._memoryGossip.subject, "Mara",
            "horde survival story keeps the speaking NPC as its subject")

        accepted, reason = Service.HandleRequest(player, {
            npcID = "observer",
            subject = "SEEN",
            targetID = "sarah",
            conversationToken = "lease:1",
            requestID = "request:1",
        })
        T.equal(accepted, true, "request handler accepts a valid scoped request")
        T.equal(sent.requestID, "request:1", "response preserves request correlation")
        T.equal(sent.targetID, "sarah", "response preserves the requested target scope")
        T.truthy(sent.projection.facts["SEEN|sarah"],
            "response sends the scoped cognition projection")

        accepted, reason = Service.HandleRequest(player, {
            npcID = "observer",
            subject = "SEEN",
            targetID = "sarah",
            conversationToken = "wrong-lease",
            requestID = "request:2",
        })
        T.equal(accepted, false, "invalid lease cannot read private cognition")
        T.equal(reason, "invalid_conversation",
            "invalid lease reason is returned to the client")
        T.equal(sent.requestID, "request:2",
            "rejection still correlates to the requesting turn")
        T.equal(sent.npcID, "observer",
            "rejection preserves the observer identity for the client cache")
        T.equal(sent.projection, nil, "rejection does not send a fact projection")

        accepted = Service.Forget("observer", "SEEN", "sarah")
        T.equal(accepted, true, "authority can forget a cognition fact")
        T.falsy(record.semanticCognition.facts["SEEN|sarah"],
            "forgotten cognition is removed from the authority store")

        PNC.Core.IsAuthority = function() return false end
        accepted, reason = Service.Remember("observer", {
            subject = "SEEN",
            targetID = "sarah",
            status = "known",
            observedAt = 50,
        })
        T.equal(accepted, false, "non-authority cannot mutate cognition")
        T.equal(reason, "not_authority", "non-authority mutation is rejected")
    end)

    T.test("semantic_combat_banter_arbiter", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "shared" } })

        PNC = { ConvoEngine = {} }
        local Moment = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/PNC_SemanticCombatMoment.lua"
        )
        local Arbiter = T.load(
            "ProjectHoomans", "shared",
            "PNC/ConvoEngine/CombatBanterArbiter.lua"
        )

        local ordinary = Moment.Build({
            kind = "kill",
            eventType = "zombie_kill_witnessed",
            actorKind = "player",
            actorID = "player:p1",
            targetKind = "zombie",
            outcome = "killed",
            pressureBand = "several",
            nearbyCount = 5,
            occurredAt = 1000,
        })
        T.equal(ordinary.schema, "semantic.combat.moment.v1",
            "combat moment has bounded explicit schema")
        T.equal(ordinary.priority, 24, "ordinary kill has low chatter priority")
        T.equal(ordinary.presentationClass, "BARK",
            "ordinary moment defaults to non-blocking bark")
        T.falsy(ordinary.llmEligible, "combat moment is routine non-LLM context")
        T.falsy(ordinary.memoryEligible, "combat moment is routine non-memory context")

        local tactical = Moment.Build({
            kind = "tactical_prompt",
            eventType = "zombie_horde_encounter",
            actorKind = "npc",
            actorID = "npc-a",
            targetKind = "zombie_group",
            encounterID = "horde:one",
            presentationClass = "TACTICAL_PROMPT",
            occurredAt = 1000,
        })
        T.equal(tactical.priority, 100, "tactical prompt outranks ordinary banter")
        T.equal(tactical.urgency, "critical", "tactical prompt is critical urgency")

        Arbiter.ResetRuntime()
        local tacticalAllowed = Arbiter.Reserve({
            streamKey = "awareness:player:p1:horde",
            now = 1000,
            cooldownMs = 12000,
            maxSpeakers = 1,
            speakerID = "npc-a",
            audienceKey = "player:p1",
            family = "horde_tactical_prompt",
            familyCooldownMs = 12000,
            priorityHoldMs = 5000,
            priority = tactical.priority,
            moment = tactical,
        })
        T.truthy(tacticalAllowed, "tactical prompt reserves the player chatter lane")

        local killGate = T.truthy(Arbiter.Begin({
            streamKey = "player_kill:player:p1",
            now = 1100,
            cooldownMs = 5000,
            maxSpeakers = 2,
            priority = ordinary.priority,
            moment = ordinary,
        }), "ordinary kill stream still coalesces before witness query")
        local killAllowed, killReason = Arbiter.Consider(killGate, {
            now = 1100,
            speakerID = "npc-b",
            audienceKey = "player:p1",
            family = "combat_kill_witness",
            speakerCooldownMs = 5000,
            familyCooldownMs = 5000,
            priority = ordinary.priority,
            moment = ordinary,
        })
        T.falsy(killAllowed, "ordinary boast stays silent under active tactical prompt")
        T.equal(killReason, "higher_priority_active",
            "silence has explainable higher-priority reason")

        local laterGate = T.truthy(Arbiter.Begin({
            streamKey = "player_kill:player:p1",
            now = 7000,
            cooldownMs = 5000,
            maxSpeakers = 2,
            priority = ordinary.priority,
            moment = ordinary,
        }), "kill stream opens after cooldown")
        local laterAllowed = Arbiter.Consider(laterGate, {
            now = 7000,
            speakerID = "npc-b",
            audienceKey = "player:p1",
            family = "combat_kill_witness",
            speakerCooldownMs = 5000,
            familyCooldownMs = 5000,
            priority = ordinary.priority,
            moment = ordinary,
        })
        T.truthy(laterAllowed, "ordinary banter becomes eligible after urgent hold clears")

        local budgetGate = T.truthy(Arbiter.Begin({
            streamKey = "budget:test",
            now = 13000,
            cooldownMs = 0,
            maxSpeakers = 2,
            priority = ordinary.priority,
            moment = ordinary,
        }), "budget stream opens")
        for _, speakerID in ipairs({ "npc-c", "npc-d" }) do
            local ok = Arbiter.Consider(budgetGate, {
                now = 13000,
                speakerID = speakerID,
                audienceKey = "player:p2",
                family = "combat_kill_witness",
                priority = ordinary.priority,
                moment = ordinary,
            })
            T.truthy(ok, "bounded speaker is accepted")
        end
        local third, thirdReason = Arbiter.Consider(budgetGate, {
            now = 13000,
            speakerID = "npc-e",
            audienceKey = "player:p2",
            family = "combat_kill_witness",
            priority = ordinary.priority,
            moment = ordinary,
        })
        T.falsy(third, "third simultaneous speaker is silenced")
        T.equal(thirdReason, "team_budget", "fanout rejection is explainable")

        local snapshot = Arbiter.Snapshot(12)
        T.truthy(#snapshot.decisions > 0 and #snapshot.decisions <= 12,
            "arbiter exposes a bounded recent decision trace")
        local foundPriority, foundBudget = false, false
        for _, row in ipairs(snapshot.decisions) do
            if row.reason == "higher_priority_active" then foundPriority = true end
            if row.reason == "team_budget" then foundBudget = true end
        end
        T.truthy(foundPriority, "trace records priority silence")
        T.truthy(foundBudget, "trace records fanout-budget silence")
    end)

    T.test("semantic_combat_banter_b0_boundaries", function()
        -- uses shared kernel T
        local receiveSource = T.read(
            "ProjectHoomans",
            "client",
            "PNC/Conversation/PNC_SemanticSpeechPresentation_Receive_Context.lua"
        )
        local buildSources = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/Suggestions_Build_Sources.lua"
        )
        local zombieResolution = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Zombie.lua"
        )
        local hitEvent = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_HitEvent.lua"
        )
        local reactionService = T.read(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticCombatReactionService.lua"
        ) .. "\n" .. T.read(
            "ProjectHoomans",
            "server",
            "PNC/ConvoEngine/PNC_SemanticCombatReactionService_Delivery.lua"
        )
        local catalog = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/ConvoEngine/Dialogue/ResponseCatalog.lua"
        )

        T.contains(receiveSource,
            "if not view or not view.spec or not view.spec.context",
            "current event-offer projection requires an active conversation view")
        T.contains(buildSources, "\"npc_event_response_plan\"",
            "open conversation suggestions consume lifecycle event offers")

        T.contains(hitEvent, "weaponItem",
            "authoritative hit context carries the actual weapon item")
        T.contains(hitEvent, "weaponFullType",
            "authoritative hit context carries weapon full type")
        T.contains(hitEvent, "woundType",
            "authoritative hit context carries wound type")
        T.contains(zombieResolution, "partId = hit.partId",
            "zombie damage resolution receives hit body-part context")
        T.contains(zombieResolution, "woundType = hit.woundType",
            "zombie damage resolution receives wound context")

        local onKillCall = string.match(
            zombieResolution,
            "reactionService%.OnNPCKill%b()"
        )
        T.truthy(onKillCall, "zombie kill forwards a bounded spec to semantic reaction")
        T.contains(onKillCall, "weaponItem = hit.weaponItem",
            "B5 forwards the actual resolved weapon item")
        T.contains(onKillCall, "weaponFullType = hit.weaponFullType",
            "B5 forwards the actual resolved weapon type")
        T.contains(onKillCall, "partId = hit.partId",
            "B5 forwards the authoritative hit body part")
        T.contains(onKillCall, "woundType = hit.woundType",
            "B5 forwards the authoritative wound type")
        T.contains(reactionService, "CombatWeaponContext",
            "B5 derives skill/family from one canonical weapon context")

        T.contains(reactionService, "llmEligible = false",
            "routine kill reaction remains non-LLM")
        T.contains(reactionService, "memoryEligible = false",
            "routine kill reaction remains non-memory")

        local directives = io.open(
            "Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/Dialogue/Commands/orders.lua",
            "r"
        )
        local dirText = directives and directives:read("*a") or ""
        if directives then directives:close() end
        local reactions = io.open(
            "Contents/mods/ProjectHoomans/common/media/lua/shared/PNC/Dialogue/Combat/callouts_and_horde.lua",
            "r"
        )
        local reactText = reactions and reactions:read("*a") or ""
        if reactions then reactions:close() end

        T.contains(dirText, "camp_rejected",
            "combat-adjacent catalog includes offerless companion rejection")
        T.contains(reactText, "fallback",
            "catalog contains generic offerless/default families")
        T.contains(reactText, "combatStyle",
            "style-aware combat variants are explicit catalog predicates")
    end)
end)

return T.finish("semantics_convo_engine.semantics_convo_engine_charlie")
