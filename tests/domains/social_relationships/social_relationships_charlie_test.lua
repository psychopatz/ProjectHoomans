-- Consolidated ProjectHoomans domain test suite: social_relationships/social_relationships_charlie (13 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("social_relationships.social_relationships_charlie", function()
    T.test("related_knowledge_api", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local validated
        local discovery
        local committed
        local player = {}

        PNC = {
            API = {},
            PlayerContext = {
                Resolve = function(_, reason)
                    return {
                        characterUUID = "player-related",
                        bindingRevision = 4,
                        reason = reason,
                    }
                end,
            },
            Registry = {
                Get = function(npcID)
                    if npcID == "guard-related" or npcID == "merchant-related" then
                        return { id = npcID }
                    end
                    return nil
                end,
            },
            Conversation = {
                Authority = {
                    ValidateLease = function(target, record, token)
                    validated = {
                        player = target, npcID = record.id, token = token,
                    }
                        return true, nil, {
                            token = token,
                            processedConversationRequests = {
                                ["referral-related-1"] = {
                                    success = true, choiceID = "trade",
                                },
                            },
                        }
                    end,
                },
            },
            NPCKnowledge = {
                DiscoverTopicForPlayer = function(
                    target, npcID, topicID, _, sourceType, deferCommit
                )
                    discovery = {
                        player = target,
                        npcID = npcID,
                        topicID = topicID,
                        sourceType = sourceType,
                        deferCommit = deferCommit,
                    }
                    return { revealed = { "identity.name" }, failures = {} }
                end,
                BuildPlayerSnapshotForPlayer = function(_, npcID)
                    return { npcID = npcID, revision = 7 }
                end,
            },
            PersistenceCoordinator = {
                Commit = function(reason)
                    committed = reason
                    return true
                end,
            },
        }

        T.load(
            "ProjectHoomans", "server",
            "PNC/Knowledge/PNC_NPCKnowledgeAPI.lua")

        local result, reason = PNC.NPCKnowledgeAPI.DiscloseRelatedForPlayer(
            player,
            "guard-related",
            "merchant-related",
            {
                topicID = "identity_name",
                requestID = "referral-related-1",
                conversationRequestID = "referral-related-1",
                requiredChoiceID = "trade",
                conversationToken = "lease-related-1",
                origin = "conversation",
            }
        )
        T.truthy(result, reason or "related disclosure result")
        T.equal(validated.npcID, "guard-related",
            "related disclosure validates the speaking NPC")
        T.equal(validated.token, "lease-related-1",
            "related disclosure validates the active lease")
        T.equal(discovery.npcID, "merchant-related",
            "related disclosure reveals the target NPC")
        T.equal(discovery.topicID, "identity_name",
            "related disclosure is limited to identity")
        T.equal(discovery.sourceType, "conversation_referral",
            "related disclosure preserves provenance")
        T.equal(discovery.deferCommit, true,
            "related disclosure defers to the API commit boundary")
        T.equal(committed, "knowledge_disclosure:referral-related-1",
            "related disclosure persists through Hoomans")
        T.equal(result.snapshot.npcID, "merchant-related",
            "related disclosure returns the target snapshot")

        local sameResult, sameReason =
            PNC.NPCKnowledgeAPI.DiscloseRelatedForPlayer(
                player,
                "guard-related",
                "guard-related",
                { topicID = "identity_name", conversationToken = "lease" }
            )
        T.falsy(sameResult, "same-NPC referral is rejected")
        T.equal(sameReason, "related_disclosure_target_required",
            "same-NPC rejection is explicit")
    end)

    T.test("relationship_debug_model", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "UI/Relationships/PNC_RelationshipDebugModel.lua"

        local function expectRowContaining(rows, label, fragment)
            for _, row in ipairs(rows) do
                if row.label == label
                    and string.find(row.value, fragment, 1, true)
                then
                    return
                end
            end
            error("missing row " .. label .. " containing " .. fragment)
        end

        PNC = {}
        T.load(FILE)

        local targets = PNC.RelationshipDebugModel.BuildTargets({
            { id = "alice", name = "Alice", alive = true },
            { id = "bob", name = "Bob", alive = true },
            { id = "dead", name = "Dead", deathMarker = true },
        }, "alice")
        T.truthy(#targets == 2, "current player plus one NPC target")
        T.truthy(targets[1].kind == "current_player",
            "current player target comes first")
        T.truthy(targets[2].id == "bob", "observer excluded from targets")

        local rows = PNC.RelationshipDebugModel.BuildRows({
            observer = {
                label = "Alice",
                key = "npc:alice",
                morale = 3,
                moraleBaseline = 0,
                recordRevision = 8,
                presenceRevision = 2,
                socialRevision = 4,
                faction = {
                    organizationalFaction = true,
                    label = "Riverside Cooperative",
                    factionID = "faction_riverside",
                    archetypeID = "settler",
                    membershipStatus = "member",
                    role = "guard",
                    rank = "officer",
                    affiliationRevision = 2,
                },
                personality = {
                    socialStyle = "outgoing",
                    compassion = 0.7,
                    sociability = 0.8,
                    forgiveness = 0.6,
                    bravery = 0.5,
                    materialism = 0.4,
                    aggression = 0.3,
                    loyalty = 0.9,
                },
            },
            target = {
                label = "Bob",
                key = "npc:bob",
                faction = {
                    organizationalFaction = false,
                    label = "No organizational faction",
                },
            },
            observerConduct = {
                entityKey = "npc:alice",
                revision = 2,
                scores = {
                    reliability = 2, generosity = 0, compassion = 0,
                    courage = 2, restraint = 0, honesty = 0,
                    groupLoyalty = 1,
                },
                evidenceCount = 1,
                evidence = {},
            },
            targetConduct = {
                entityKey = "npc:bob",
                revision = 4,
                scores = {
                    reliability = 3, generosity = 1, compassion = 8,
                    courage = 5, restraint = 0, honesty = 0,
                    groupLoyalty = 4,
                },
                evidenceCount = 1,
                evidence = {
                    {
                        id = "conduct:social:test:npc:bob:rescuer",
                        eventID = "social:test",
                        eventType = "saved_from_incapacitation",
                        subjectKey = "npc:alice",
                        createdAt = 5,
                        lastEvaluatedAt = 10,
                        effects = { compassion = 8, courage = 5 },
                        currentStrength = 0.99,
                        decayPerDay = 0.0025,
                        visibility = "direct",
                        shareable = true,
                        tags = { rescue = true },
                    },
                },
            },
            relationship = {
                exists = true,
                approval = 12,
                respect = 15,
                familiarity = 8,
                state = "neutral",
                previousState = "unknown",
                baselineApproval = 0,
                baselineRespect = 0,
                revision = 3,
                lastInteractionAt = 10,
                lastEvaluatedAt = 10,
            },
            reverse = {
                exists = true,
                approval = -5,
                respect = 2,
                familiarity = 4,
                state = "unknown",
                revision = 1,
            },
            cooldowns = { treated_wound = 20 },
            saturation = {
                treated_wound = { approval = 4, respect = 2 },
            },
            memories = {
                {
                    id = "memory:1",
                    type = "treated_wound",
                    approvalEffect = 4,
                    respectEffect = 2,
                    moraleEffect = 2,
                    currentStrength = 0.95,
                    strength = 1,
                    decayPerDay = 0.05,
                    permanent = false,
                    knowledgeSource = "experienced",
                },
            },
            actionResult = {
                ok = true,
                eventType = "treated_wound",
                eventID = "social:test",
                memoriesCreated = 1,
                relationshipsChanged = 1,
                details = {
                    {
                        baseEffects = {
                            approvalEffect = 4,
                            respectEffect = 2,
                            familiarityGain = 2,
                        },
                        modifiedEffects = {
                            approvalEffect = 5,
                            respectEffect = 3,
                            familiarityGain = 2.5,
                        },
                        modifierBreakdown = { compassion = 1.25 },
                    },
                },
            },
        }, true, nil, nil, {
            npcID = "npc:alice",
            source = "conversation",
            blockID = "projecthoomans:wellbeing_neutral",
            delta = { approval = 2, respect = -1, familiarity = 1 },
            effects = { { type = "pnc:relationship" } },
        })

        expectRowContaining(rows, "Approval", "12.00")
        expectRowContaining(rows, "Revisions", "presence 2")
        expectRowContaining(rows, "Observer faction", "Riverside Cooperative")
        expectRowContaining(rows, "  faction ID", "faction_riverside")
        expectRowContaining(rows, "  membership", "member")
        expectRowContaining(rows, "Target faction", "No organizational faction")
        expectRowContaining(rows, "Reverse direction", "stored")
        expectRowContaining(rows, "Saturation treated_wound", "approval=4")
        expectRowContaining(rows, "Observer conduct", "revision 2")
        expectRowContaining(rows, "Target conduct", "revision 4")
        expectRowContaining(rows, "  compassion", "8.00")
        expectRowContaining(rows, "    visibility", "direct / shareable")
        expectRowContaining(rows, "    event", "social:test")
        expectRowContaining(rows, "1. treated_wound", "memory:1")
        expectRowContaining(rows, "  strength", "0.9500 current")
        expectRowContaining(rows, "Last trigger", "treated_wound")
        expectRowContaining(rows, "  approval effect", "+4.00 -> +5.00")
        expectRowContaining(rows, "  modifier compassion", "1.25")
        expectRowContaining(rows, "  changed", "Approval +2.00")
        expectRowContaining(rows, "Last conversation", "wellbeing_neutral")

        local relationshipRows = PNC.RelationshipDebugModel.FilterRows(
            rows,
            "relationship"
        )
        expectRowContaining(relationshipRows, "Approval", "12.00")
        expectRowContaining(relationshipRows, "Baseline approval", "0.00")

        local personalityRows = PNC.RelationshipDebugModel.FilterRows(
            rows,
            "personality"
        )
        expectRowContaining(personalityRows, "Personality", "outgoing")
        expectRowContaining(personalityRows, "  compassion", "0.70")

        local memoryRows = PNC.RelationshipDebugModel.FilterRows(rows, "memories")
        expectRowContaining(memoryRows, "Memories", "1")
        expectRowContaining(memoryRows, "1. treated_wound", "memory:1")

        local unauthorized =
            PNC.RelationshipDebugModel.BuildRows(nil, false)
        expectRowContaining(unauthorized, "Access", "Admin/debug mode required")
    end)

    T.test("relationship_foundation", function()
        -- uses shared kernel T
        local SHARED_ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER_ROOT =
            T.path("ProjectHoomans", "server", "PNC/")

        local function containsMemory(relationship, memoryID)
            local _
            local memory
            for _, memory in pairs(relationship.memories or {}) do
                if memory.id == memoryID then
                    return true
                end
            end
            return false
        end

        local function countMemories(relationship)
            local count = 0
            local _
            for _, _ in pairs(relationship.memories or {}) do
                count = count + 1
            end
            return count
        end

        local function validatePersistedValue(value, path, seen)
            local valueType = type(value)
            local key
            local item
            path = path or "root"
            if valueType == "nil"
                or valueType == "string"
                or valueType == "number"
                or valueType == "boolean"
            then
                return
            end
            if valueType ~= "table" then
                error("unsafe persisted value at " .. path .. ": " .. valueType)
            end
            if getmetatable(value) ~= nil then
                error("metatable found at " .. path)
            end
            seen = seen or {}
            if seen[value] then
                error("cycle found at " .. path)
            end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe key at " .. path)
                end
                validatePersistedValue(item, path .. "." .. tostring(key), seen)
            end
            seen[value] = nil
        end

        T.load(T.path("PsychopatzCore", "shared", "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"))
        PNC = {}
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")

        T.load(SHARED_ROOT .. "Identity/PNC_Identity.lua")
        PNC.Identity.ApplyRecordIdentity =
            function(record, definition)
                record.identitySeed = tonumber(definition.identitySeed)
                    or record.identitySeed or 1
                record.identity = definition.identity or record.identity or {
                    seed = record.identitySeed,
                    survivor = {},
                }
                record.name = definition.displayName or definition.name
                    or record.name or "Relationship Test"
                record.archetypeID = definition.archetypeID
                    or record.archetypeID or "General"
                record.isFemale = definition.isFemale == true
            end

        T.load(SHARED_ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileGenerator.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialTraits.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileMath.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductMath.lua")
        T.load(SHARED_ROOT .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED_ROOT .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED_ROOT .. "Factions/PNC_FactionTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipStates.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipMath.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Types.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_Relationships.lua")
        T.load(SHARED_ROOT .. "Persistence/PNC_Persistence.lua")

        PNC.Registry = {
            Data = {},
            DirtyByID = {},
            DirtyDomains = {},
        }

        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end

        function PNC.Registry.MarkDirty(record, domain)
            local id = tostring(record.id)
            if not PNC.Registry.DirtyByID[id] then
                record.recordRevision =
                    math.max(0, math.floor(tonumber(record.recordRevision) or 0)) + 1
            end
            PNC.Registry.DirtyByID[id] = true
            PNC.Registry.DirtyDomains[id] =
                PNC.Registry.DirtyDomains[id] or {}
            PNC.Registry.DirtyDomains[id][domain] = true
            return true
        end

        T.load(SERVER_ROOT .. "Social/PNC_RelationshipService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_RelationshipDebug.lua")

        T.equal(PNC.Relationships.Personal.Queries.Get,
            PNC.Relationships.Get, "personal relationship query compatibility")
        T.equal(PNC.Relationships.Personal.Commands.AddMemory,
            PNC.Relationships.AddMemory, "personal relationship command compatibility")
        T.equal(PNC.Relationships.Personal.Commands.ApplyEventMutation,
            PNC.Relationships.ApplyEventMutation,
            "personal relationship event command compatibility")
        T.equal(PNC.Relationships.Personal.Commands.ApplyConversationEffect,
            PNC.Relationships.ApplyConversationEffect,
            "personal relationship conversation command compatibility")

        local function newRecord(id)
            local record = PNC.Types.NewRecord({
                id = id,
                displayName = id,
                tacticalClass = "neutral",
                x = 0,
                y = 0,
                z = 0,
                identity = { seed = 1, survivor = {} },
            })
            PNC.Registry.Data[id] = record
            return record
        end

        local function memory(id, targetKey, overrides)
            local spec = {
                id = id,
                type = "test_memory",
                aboutKey = targetKey,
                createdAt = 0,
                lastEvaluatedAt = 0,
                approvalEffect = 10,
                respectEffect = 5,
                moraleEffect = 0,
                strength = 1,
                decayPerDay = 0,
                permanent = false,
                shareable = true,
                knowledgeSource = "experienced",
                tags = { test = true },
            }
            local key
            local value
            for key, value in pairs(overrides or {}) do
                spec[key] = value
            end
            return spec
        end

        -- 1. New social state defaults.
        local defaults = PNC.RelationshipTypes.NewSocialState()
        T.equal(defaults.schemaVersion, 4, "social schema default")
        T.equal(defaults.revision, 0, "social revision default")
        T.equal(defaults.morale, 0, "social morale default")
        T.equal(type(defaults.relationships), "table",
            "social relationships default")

        -- 2-5. Directed keys and safe parsing.
        local alice = newRecord("npc_alice")
        local bob = newRecord("npc_bob")
        T.equal(alice.affiliation.membershipStatus,
            "unaffiliated", "new NPC affiliation default")
        T.equal(alice.affiliation.factionID, nil,
            "new NPC has no invented faction")
        local aliceKey = PNC.EntityRef.ForNPC(alice.id)
        local bobKey = PNC.EntityRef.ForNPC(bob.id)
        local playerKey = PNC.EntityRef.ForPlayerIdentity(
            "Patrick",
            "char_f8d31a"
        )
        T.equal(PNC.EntityRef.Parse(bobKey).npcID, "npc_bob",
            "NPC key parsing")
        local parsedPlayer = PNC.EntityRef.Parse(playerKey)
        T.equal(parsedPlayer.accountIdentity, "Patrick",
            "player account parsing")
        T.equal(parsedPlayer.characterUUID, "char_f8d31a",
            "player character parsing")
        T.equal(PNC.EntityRef.Parse("player:Patrick"), nil,
            "malformed player key")
        T.equal(PNC.EntityRef.Parse("npc:"), nil, "malformed NPC key")
        T.equal(PNC.EntityRef.ForPlayerIdentity("Patrick", nil), nil,
            "username-only identity rejected")

        T.equal(PNC.Relationships.AddMemory(
            alice.id,
            bobKey,
            memory("alice_likes_bob", bobKey)
        ), true, "Alice memory added")
        T.equal(PNC.Relationships.AddMemory(
            bob.id,
            aliceKey,
            memory("bob_dislikes_alice", aliceKey, {
                approvalEffect = -20,
            })
        ), true, "Bob memory added")
        T.equal(PNC.Relationships.GetApproval(alice.id, bobKey), 10,
            "Alice directed approval")
        T.equal(PNC.Relationships.GetApproval(bob.id, aliceKey), -20,
            "Bob reverse approval")
        T.equal(PNC.Relationships.AddMemory(
            alice.id,
            playerKey,
            memory("alice_knows_player_character", playerKey, {
                approvalEffect = 4,
                respectEffect = 2,
            })
        ), true, "player-character relationship added")
        T.equal(PNC.Relationships.GetApproval(alice.id, playerKey), 4,
            "player-character relationship stored")
        local playerChange =
            alice.runtime.relationshipDebugChanges[
                #alice.runtime.relationshipDebugChanges
            ]
        T.equal(playerChange.targetKey, playerKey,
            "debug change targets exact player character")
        T.equal(playerChange.kind, "memory_added",
            "debug change records memory mutation type")
        T.equal(playerChange.memoryType, "test_memory",
            "debug change records social cause")
        T.equal(playerChange.approvalDelta, 4,
            "debug change records approval delta")
        T.equal(playerChange.respectDelta, 2,
            "debug change records respect delta")
        T.equal(playerChange.stateBefore, "unknown",
            "debug change records prior state")
        validatePersistedValue(playerChange, "relationshipDebugChange")
        local debugFeedPayload =
            PNC.Persistence.SerializeRecord(alice)
        T.equal(debugFeedPayload.runtime, nil,
            "runtime relationship change feed is not persisted")
        T.equal(
            debugFeedPayload.social.relationshipDebugChanges,
            nil,
            "debug change feed does not enter social persistence"
        )

        -- 6-9. Numeric clamping.
        local clampKey = PNC.EntityRef.ForNPC("npc_clamp")
        local high = PNC.RelationshipTypes.NewRelationship(clampKey)
        high.baselineApproval = 100
        high.memories = {
            memory("high", clampKey, { approvalEffect = 100 }),
        }
        high = PNC.RelationshipMath.RecalculateRelationship(high, clampKey, 0)
        T.equal(high.approval, 100, "approval upper clamp")
        local low = PNC.RelationshipTypes.NewRelationship(clampKey)
        low.baselineApproval = -100
        low.memories = {
            memory("low", clampKey, { approvalEffect = -100 }),
        }
        low = PNC.RelationshipMath.RecalculateRelationship(low, clampKey, 0)
        T.equal(low.approval, -100, "approval lower clamp")
        local respect = PNC.RelationshipTypes.NewRelationship(clampKey)
        respect.baselineRespect = -100
        respect.memories = {
            memory("respect", clampKey, { respectEffect = -100 }),
        }
        respect = PNC.RelationshipMath.RecalculateRelationship(
            respect,
            clampKey,
            0
        )
        T.equal(respect.respect, -100, "respect clamp")
        local familiarity = PNC.RelationshipTypes.NormalizeRelationship({
            familiarity = 1000,
        }, clampKey)
        T.equal(familiarity.familiarity, 100, "familiarity upper clamp")
        familiarity = PNC.RelationshipTypes.NormalizeRelationship({
            familiarity = -1000,
        }, clampKey)
        T.equal(familiarity.familiarity, 0, "familiarity lower clamp")

        -- 10-11. Deterministic temporary decay and permanent memory.
        local temporary = memory("temporary", clampKey, {
            strength = 1,
            decayPerDay = 0.25,
        })
        T.near(PNC.RelationshipMath.CalculateMemoryStrengthAtTime(
            temporary,
            48
        ), 0.5, 0.000001, "temporary decay")
        local permanent = memory("permanent", clampKey, {
            strength = 0.8,
            decayPerDay = 1,
            permanent = true,
        })
        T.near(PNC.RelationshipMath.CalculateMemoryStrengthAtTime(
            permanent,
            2400
        ), 0.8, 0.000001, "permanent memory")

        -- 12. Duplicate IDs are rejected.
        T.equal(PNC.Relationships.AddMemory(
            alice.id,
            bobKey,
            memory("alice_likes_bob", bobKey)
        ), false, "duplicate memory ID")
        T.equal(PNC.Relationships.AddMemory(
            {},
            bobKey,
            memory("bad_observer", bobKey)
        ), false, "live/table observer rejected")
        T.equal(PNC.Relationships.AddMemory(
            alice.id,
            "player:username-only",
            memory("bad_target", bobKey)
        ), false, "malformed service target rejected")
        T.equal(PNC.Relationships.AddMemory(
            alice.id,
            bobKey,
            { type = "missing_id", aboutKey = bobKey }
        ), false, "invalid memory rejected")

        -- 13-14. Limit preserves permanent entries and removes weakest temporary.
        local limited = PNC.RelationshipTypes.NewRelationship(clampKey)
        limited.memories[1] = memory("permanent_keep", clampKey, {
            permanent = true,
            strength = 0.1,
        })
        for index = 1, 20 do
            limited.memories[#limited.memories + 1] = memory(
                string.format("temporary_%02d", index),
                clampKey,
                { strength = index / 20 }
            )
        end
        limited = PNC.RelationshipMath.PruneMemories(
            limited,
            clampKey,
            0,
            20
        )
        T.equal(countMemories(limited), 20, "memory limit")
        T.equal(containsMemory(limited, "permanent_keep"), true,
            "permanent preserved")
        T.equal(containsMemory(limited, "temporary_01"), false,
            "weakest temporary removed")

        -- 15-18. Entry thresholds and hysteresis.
        local stateRel = PNC.RelationshipTypes.NewRelationship(clampKey)
        stateRel.familiarity = 5
        stateRel.baselineApproval = 35
        stateRel.baselineRespect = 15
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state, "friend", "friend entry")
        stateRel.baselineApproval = 25
        stateRel.baselineRespect = 5
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state, "friend", "friend hysteresis")

        stateRel = PNC.RelationshipTypes.NewRelationship(clampKey)
        stateRel.familiarity = 5
        stateRel.baselineApproval = -25
        stateRel.baselineRespect = 25
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state, "rival", "rival entry")
        stateRel.baselineApproval = -15
        stateRel.baselineRespect = 15
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state, "rival", "rival hysteresis")
        stateRel.baselineApproval = -14
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state ~= "rival", true, "rival exit")

        stateRel = PNC.RelationshipTypes.NewRelationship(clampKey)
        stateRel.familiarity = 5
        stateRel.baselineApproval = -60
        stateRel.baselineRespect = 0
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state, "enemy", "enemy entry")
        stateRel.baselineApproval = -45
        stateRel.baselineRespect = 50
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state, "enemy", "enemy hysteresis")
        stateRel.baselineApproval = -44
        stateRel = PNC.RelationshipMath.RecalculateRelationship(
            stateRel,
            clampKey,
            0
        )
        T.equal(stateRel.state ~= "enemy", true, "enemy exit")

        -- 19. Recalculation never touches the reverse direction.
        local reverseBefore = PNC.Relationships.Get(bob.id, aliceKey)
        PNC.Relationships.Recalculate(alice.id, bobKey, 24)
        local reverseAfter = PNC.Relationships.Get(bob.id, aliceKey)
        T.equal(PNC.RelationshipTypes.AreEqual(
            reverseBefore,
            reverseAfter
        ), true, "reverse relationship remains independent")

        -- 20-22. No-op revisions, mutation revisions, and presence isolation.
        local revisionRecord = newRecord("npc_revisions")
        local revisionTarget = PNC.EntityRef.ForNPC("npc_revision_target")
        PNC.Registry.DirtyByID[revisionRecord.id] = nil
        local presenceBefore = revisionRecord.presenceRevision
        T.equal(PNC.Relationships.AddMemory(
            revisionRecord.id,
            revisionTarget,
            memory("revision_memory", revisionTarget)
        ), true, "revision mutation")
        local revisionRelationship =
            revisionRecord.social.relationships[revisionTarget]
        T.equal(revisionRelationship.revision, 1,
            "relationship revision increment")
        T.equal(revisionRecord.social.revision, 1,
            "social revision increment")
        T.equal(revisionRecord.recordRevision, 1,
            "record revision increment")
        T.equal(revisionRecord.presenceRevision, presenceBefore,
            "presence revision unchanged")
        local relationRevisionBefore = revisionRelationship.revision
        local socialRevisionBefore = revisionRecord.social.revision
        local recordRevisionBefore = revisionRecord.recordRevision
        T.equal(PNC.Relationships.Recalculate(
            revisionRecord.id,
            revisionTarget,
            0
        ), false, "no-op recalculation")
        T.equal(revisionRelationship.revision, relationRevisionBefore,
            "no-op relationship revision")
        T.equal(revisionRecord.social.revision, socialRevisionBefore,
            "no-op social revision")
        T.equal(revisionRecord.recordRevision, recordRevisionBefore,
            "no-op record revision")

        -- 23. Normalization is idempotent and repairs non-finite values.
        local malformed = {
            schemaVersion = 999,
            revision = -4,
            morale = 0 / 0,
            moraleBaseline = math.huge,
            relationships = {
                [clampKey] = {
                    approval = math.huge,
                    respect = -math.huge,
                    familiarity = -5,
                    state = "future_state",
                    memories = {
                        { id = nil, type = "invalid", aboutKey = clampKey },
                        memory("valid", clampKey),
                    },
                },
                ["not-a-key"] = {},
            },
        }
        local normalizedOnce =
            PNC.RelationshipTypes.NormalizeSocialState(malformed)
        local normalizedTwice =
            PNC.RelationshipTypes.NormalizeSocialState(normalizedOnce)
        T.equal(PNC.RelationshipTypes.AreEqual(
            normalizedOnce,
            normalizedTwice
        ), true, "normalization idempotence")
        T.equal(normalizedOnce.morale, 0, "NaN repaired")
        T.equal(normalizedOnce.moraleBaseline, 0, "infinity repaired")
        T.equal(countMemories(
            normalizedOnce.relationships[clampKey]
        ), 1, "invalid memory discarded")

        -- Conversation cooldowns are stored by the same persistent relationship
        -- mutation boundary as the memory and score effects.
        local conversationApplied = PNC.Relationships.ApplyConversationEffect(
            alice.id,
            playerKey,
            {
                memoryType = "player_admired",
                interactionType = "player_admired",
                approval = 3,
                respect = 4,
                familiarity = 1,
            },
            {
                blockID = "llm_social_reaction",
                choiceID = "conversation-cooldown",
                outcomeID = "admire",
                worldAgeHours = 24,
                cooldownType = "llm_positive_social",
                cooldownUntil = 48,
            }
        )
        T.truthy(conversationApplied,
            "conversation effect commits through relationship mutation")
        local conversationRelationship = PNC.Relationships.Get(
            alice.id,
            playerKey
        )
        T.equal(conversationRelationship.cooldowns.llm_positive_social, 48,
            "conversation positive cooldown is persisted")
        T.equal(conversationRelationship.memories[
            #conversationRelationship.memories
        ].type, "player_admired", "conversation memory type is persisted")
        T.equal(#conversationRelationship.interactionJournal, 1,
            "conversation interaction is attached to the relationship journal")
        T.equal(
            conversationRelationship.interactionJournal[1].interactionType,
            "player_admired",
            "relationship journal preserves the interaction type"
        )
        local relationshipPayload = PNC.Persistence.SerializeRecord(
            PNC.Registry.Get(alice.id)
        )
        T.equal(relationshipPayload.social.conduct.scores, nil,
            "conduct scores are omitted from persisted social state")
        local relationshipReloaded = PNC.Persistence.DeserializeRecord(
            relationshipPayload,
            alice.id
        )
        T.truthy(relationshipReloaded.social.conduct.scores,
            "conduct scores are rebuilt from persisted evidence")
        local reloadedJournal = relationshipReloaded.social.relationships[playerKey]
            .interactionJournal
        T.equal(#reloadedJournal, 1,
            "relationship interaction journal survives record serialization")
        T.equal(reloadedJournal[1].eventID,
            conversationRelationship.interactionJournal[1].eventID,
            "relationship journal event identity survives reload")

        -- 24-25. Older records are rejected by the exact-version reset contract.
        T.equal(PNC.Const.PERSISTENCE_VERSION, 16,
            "persistence schema advanced to V16")
        local oldRaw = {
            schemaVersion = 10,
            recordRevision = 7,
            id = "npc_migration",
            tacticalClass = "neutral",
            persist = true,
            position = { x = 1, y = 2, z = 0 },
            spawn = { x = 1, y = 2, z = 0 },
            anchor = { x = 1, y = 2, z = 0 },
            identity = {
                seed = 9,
                displayName = "Migration Test",
                survivor = {},
            },
        }
        local migrated = PNC.Persistence.DeserializeRecord(
            oldRaw,
            oldRaw.id
        )
        T.equal(migrated, nil, "unsupported NPC schema is rejected")

        -- 26. Serialized payload is primitive/table-only and has no metatables.
        validatePersistedValue(relationshipPayload)

        -- Read-only diagnostics and existing faction behavior remain intact.
        local debugText = PNC.RelationshipDebug.Inspect(
            alice.id,
            bobKey,
            24
        )
        T.contains(debugText, "Relationship Debug", "debug heading")
        T.contains(debugText, "test_memory", "debug memory")
        local neutralDefaults = PNC.Types.DefaultHostility("neutral")
        T.equal(neutralDefaults.attackPlayers, false,
            "neutral faction behavior unchanged")
        T.equal(PNC.Relationships.AreNPCsEnemies(
            { id = "one", tacticalClass = "neutral", hostility = neutralDefaults },
            { id = "two", tacticalClass = "hostile" }
        ), true, "existing faction enemy API")
    end)

    T.test("relationship_graph", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Relationships/PNC_RelationshipGraph.lua"
        local MODEL =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "UI/Relationships/PNC_RelationshipDebugModel.lua"
        local PRESENTATION =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Relationships/PNC_RelationshipPresentation.lua"

        PNC = {}
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_RecruitmentPersonalityPolicy.lua")
        T.load(FILE)
        T.load(PRESENTATION)

        local Graph = PNC.RelationshipGraph
        local Presentation = PNC.RelationshipPresentation

        local summary = Presentation.Summarize({
            approval = 25,
            respect = -30,
            familiarity = 7,
            state = "wary",
            revision = 4.9,
        }, true)
        T.equal(summary.approval, 25, "presentation retains approval")
        T.equal(summary.respect, -30, "presentation retains respect")
        T.equal(summary.revision, 4, "presentation normalizes revision")
        T.equal(
            Presentation.BuildEvaluation(summary, "inspect").attitude,
            "pity",
            "presentation uses shared attitude graph"
        )
        local syntheticFear = Presentation.GetDebugStandingPreset("fear")
        T.equal(syntheticFear.approval, -65, "fear baseline approval")
        T.equal(syntheticFear.respect, 65, "fear baseline respect")

        T.equal(Graph.ResolveAttitude(40, 40), "admire",
            "positive approval and respect")
        T.equal(Graph.ResolveAttitude(40, -40), "pity",
            "positive approval and negative respect")
        T.equal(Graph.ResolveAttitude(-40, 40), "fear",
            "negative approval and positive respect")
        T.equal(Graph.ResolveAttitude(-40, -40), "despise",
            "negative approval and respect")
        T.equal(Graph.ResolveAttitude(4, -4), "indifferent",
            "neutral dead zone")
        T.equal(Graph.ResolveAttitude(20, 4), "sympathetic",
            "positive approval neutral respect")
        T.equal(Graph.ResolveAttitude(4, 20), "impressed",
            "neutral approval positive respect")

        local recruit = Graph.Evaluate(85, 85, "recruit")
        T.truthy(recruit.insideSuccessRegion,
            "high approval and respect recruit")
        T.equal(recruit.attitude, "admire", "evaluation attitude")

        local lowLoyaltyRecruit = Graph.EvaluateRecruitment(85, 85, {
            loyalty = 0,
            bravery = 0,
        })
        local highLoyaltyRecruit = Graph.EvaluateRecruitment(85, 85, {
            loyalty = 1,
            bravery = 0,
        })
        T.near(lowLoyaltyRecruit.score, 85,
            "recruitment preserves relationship score without loyalty penalty")
        T.near(highLoyaltyRecruit.score, 65,
            "recruitment applies policy loyalty penalty")
        T.near(highLoyaltyRecruit.personalityBreakdown.admire.scoreModifier, -20,
            "recruitment exposes admire policy breakdown")
        T.near(highLoyaltyRecruit.personalityBreakdown.fear.scoreModifier, -20,
            "fear breakdown includes loyalty")

        local feared = Graph.Evaluate(-30, 80, "challenge_extorter")
        T.truthy(feared.insideSuccessRegion,
            "high respect can pass challenge while disliked")
        T.equal(feared.attitude, "fear",
            "challenge does not turn fear into approval")

        local mercyWithoutContext =
            Graph.Evaluate(20, -20, "request_mercy")
        local mercyWithCompassion = Graph.Evaluate(
            20,
            -20,
            "request_mercy",
            {
                modifiers = {
                    {
                        id = "compassion",
                        label = "Extorter compassion",
                        value = 20,
                    },
                },
            }
        )
        T.equal(mercyWithoutContext.insideSuccessRegion, false,
            "mercy initially outside region")
        T.truthy(mercyWithCompassion.insideSuccessRegion,
            "context expands mercy region")
        T.equal(mercyWithCompassion.contextBonus, 20,
            "context modifier included")

        local x, y = Graph.RelationshipToScreen(
            100,
            -100,
            10,
            20,
            200,
            200
        )
        T.equal(x, 10, "minimum respect maps left")
        T.equal(y, 20, "maximum approval maps top")

        local first = Graph.Evaluate(25, 30, "recruit")
        local second = Graph.Evaluate(25, 30, "recruit")
        T.equal(first.finalScore, second.finalScore,
            "evaluation deterministic")
        T.equal(first.insideSuccessRegion,
            second.insideSuccessRegion,
            "evaluation result deterministic")

        T.load(MODEL)
        local mercyDebug = PNC.RelationshipDebugModel.BuildGraph({
            relationship = {
                approval = 20,
                respect = -20,
            },
            observer = {
                personality = {
                    compassion = 1,
                    materialism = 0,
                    aggression = 0,
                },
                faction = {
                    policy = { caution = 0.5 },
                },
            },
        }, "request_mercy", { bonus = 5 })
        T.equal(mercyDebug.attitude, "pity",
            "debug model retains derived attitude")
        T.equal(mercyDebug.contextBonus, 25,
            "debug model exposes personality and manual context")
        T.truthy(mercyDebug.insideSuccessRegion,
            "debug context redraws success region")
    end)

    T.test("roster_portrait_hydration", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 10000
        local modern, legacy = {}, {}
        local npc = {
            id = "npc", identitySeed = 77, equipment = { worn = { Hat = "Fixture.Hat" } },
            runtime = { appearanceCache = { hairModel = "Short" } },
            x = 0, y = 0, z = 0, alive = true,
        }
        local sent, clients, requested = {}, { modern, legacy }, {}
        local clientHandlers = {}
        local disconnect
        Events = { OnDisconnect = { Add = function(handler) disconnect = handler end } }
        local function copy(source)
            local output = {}
            for key, value in pairs(source or {}) do output[key] = value end
            return output
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                ShallowCopy = copy, DeepCopy = copy,
                ForEachPlayer = function(callback)
                    for _, player in ipairs(clients) do callback(player) end
                end,
            },
            Registry = {
                Data = { npc = npc },
                ForEach = function(callback) callback(PNC.Registry.Data.npc) end,
            },
            Client = {
                Internal = {
                    GetPlayer = function() return modern end,
                    RegisterServerCommand = function(command, callback)
                        clientHandlers[command] = callback
                    end,
                    RequestID = function() return "request-" .. tostring(#requested + 1) end,
                },
            },
        }
        isServer = function() return true end
        sendServerCommand = function(player, _, command, args)
            sent[#sent + 1] = { player = player, command = command, args = args }
        end
        sendClientCommand = function(_, _, command, args)
            requested[#requested + 1] = { command = command, args = args }
        end
        require "PNC/Core/Base/PNC_Constants"
        require "PNC/Core/Identity/PNC_Identity"
        require "PNC/Core/Identity/PNC_Identity_Portrait"
        PNC.Identity.GetCharacterSummary = function(record)
            return { identitySeed = record.identitySeed, displayName = "Fixture", isFemale = false }
        end
        require "PNC/Core/Networking/PNC_Network"
        require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerCharacterReplicationCommandHandler"
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"] = function()
            return {}
        end
        require "PNC/Networking/PNC_ClientRosterCommands"
        local net, const, router, client = PNC.Network, PNC.Const, PNC.ServerCommandRouter, PNC.Client

        local legacyBuild, projectBuild = PNC.Identity.BuildPortraitSummary, PNC.Identity.ProjectPortrait
        local legacyCalls, projectCalls = 0, 0
        PNC.Identity.BuildPortraitSummary = function(record)
            legacyCalls = legacyCalls + 1
            return legacyBuild(record)
        end
        PNC.Identity.ProjectPortrait = function(record)
            projectCalls = projectCalls + 1
            return projectBuild(record)
        end

        local function join(player, protocol)
            sent = {}
            router.Handle(const.CMD_FULL_SYNC_REQUEST, player, { portraitProtocol = protocol })
            T.equal(#sent, 3, "begin, chunk and end")
            if player == modern then
                for _, packet in ipairs(sent) do clientHandlers[packet.command](packet.args) end
            end
            return sent[2].args.snapshots[1]
        end

        local row = join(modern, const.ROSTER_PORTRAIT_PROTOCOL)
        T.equal(row.portrait, nil, "modern roster is lean")
        T.truthy(row.portraitRef, "negotiated roster has reference")
        T.equal(projectCalls + legacyCalls, 0, "cold lean join does not project portraits")
        local oldRow = join(legacy)
        T.truthy(oldRow.portrait, "legacy cold join embeds resolved portrait")
        T.equal(oldRow.portraitRef, nil, "legacy payload shape is preserved")
        local function hydrate(snapshot)
            T.equal(net.ClientState.snapshots.npc.portraitRef.incarnation,
                snapshot.portraitRef.incarnation, "current roster lifetime")
            T.equal(client.GetRosterPortrait("npc"), nil, "initial missing cache")
            local request = requested[#requested]
            T.equal(client.GetRosterPortrait("npc"), nil, "pending requests coalesce")
            T.equal(request, requested[#requested], "unchanged request sequence")
            sent = {}
            router.Handle(request.command, modern, request.args)
            T.equal(#sent, 1, "resolved hydration response")
            return sent[1].args
        end

        local baseline = hydrate(row)
        clientHandlers[const.CMD_ROSTER_PORTRAIT](baseline)
        local hydrated = client.GetRosterPortrait("npc")
        T.equal(hydrated.identitySeed, 77, "hydration preserves identity")
        T.equal(hydrated.equipment.worn.Hat, "Fixture.Hat", "hydration preserves appearance")

        local queued = net.ServerState.rosterRevision
        npc.inventory = { revision = 99 }
        net.RefreshPortraitEquipment(npc)
        net.FlushRosterDeltas(now, true)
        T.equal(net.ServerState.rosterRevision, queued, "nonvisual change does not queue presentation")
        T.equal(projectCalls, 1, "nonvisual change does not rebuild portrait")
        npc.equipment.worn.Hat = "Fixture.BlueHat"
        net.RefreshPortraitEquipment(npc)
        net.RefreshPortraitEquipment(npc)
        sent = {}
        T.equal(net.FlushRosterDeltas(now, true), 1, "one updated roster entry")
        T.equal(net.ServerState.rosterRevision, queued + 1, "visible change queues once")
        local nextRow = sent[1].args.entries[1].snapshot
        T.equal(nextRow.portraitRef.revision, row.portraitRef.revision + 1, "new revision")
        T.equal(sent[2].args.entries[1].snapshot.portrait.equipment.worn.Hat,
            "Fixture.BlueHat", "legacy receives updated resolved portrait")
        clientHandlers[const.CMD_SYNC_RECORD]({
            directoryRevision = net.ServerState.rosterRevision + 1, event = "tick",
            snapshot = { id = npc.id, x = 5 },
        })
        clientHandlers[const.CMD_ROSTER_DELTA](sent[1].args)
        T.equal(net.ClientState.snapshots.npc.portraitRef.revision,
            nextRow.portraitRef.revision, "nearby tick cannot suppress an appearance revision")
        now = now + 1000
        local updated = hydrate(nextRow)
        clientHandlers[const.CMD_ROSTER_PORTRAIT](baseline)
        T.equal(client.GetRosterPortrait("npc"), nil, "late response does not revive previous revision")
        clientHandlers[const.CMD_ROSTER_PORTRAIT](updated)
        T.equal(client.GetRosterPortrait("npc").equipment.worn.Hat, "Fixture.BlueHat", "new visual")

        net.ForgetPortraitRecord(npc)
        net.BroadcastRemoval(npc.id, "removed")
        sent = {}
        net.FlushRosterDeltas(now, true)
        clientHandlers[const.CMD_ROSTER_DELTA](sent[1].args)
        T.equal(net.ClientState.snapshots.npc, nil, "removal drops roster and hydrated rows")
        local recreated = join(modern, const.ROSTER_PORTRAIT_PROTOCOL)
        T.truthy(recreated.portraitRef.incarnation ~= nextRow.portraitRef.incarnation, "ID reuse")
        clientHandlers[const.CMD_SYNC_RECORD]({
            directoryRevision = net.ServerState.rosterRevision,
            snapshot = nextRow, event = "interest_enter",
        })
        T.equal(net.ClientState.snapshots.npc.portraitRef.incarnation,
            recreated.portraitRef.incarnation, "old presence packet cannot restore an old lifetime")
        now = now + 1000
        local replacement = hydrate(recreated)
        clientHandlers[const.CMD_ROSTER_PORTRAIT](updated)
        T.equal(client.GetRosterPortrait("npc"), nil, "previous NPC lifetime stays rejected")
        clientHandlers[const.CMD_ROSTER_PORTRAIT](replacement)
        T.truthy(client.GetRosterPortrait("npc"), "replacement baseline accepted")
        client.ResetRosterPortraits()
        clientHandlers[const.CMD_ROSTER_PORTRAIT](replacement)
        T.equal(client.GetRosterPortrait("npc"), nil, "reconnect requires a fresh request")
        disconnect()
        T.equal(net.ClientState.rosterRevision, 0, "disconnect clears old revision authority")
        T.equal(net.ClientState.snapshots.npc, nil, "disconnect clears old roster")
        net.ResetServerState()
        now = now + 1000
        local afterDisconnect = join(modern, const.ROSTER_PORTRAIT_PROTOCOL)
        T.truthy(net.ClientState.snapshots.npc == afterDisconnect,
            "reconnect accepts lower directory revision from fresh server")
        local codec = require "PNC/Core/Networking/PNC_RosterPortraitCodec"
        local originalPack = codec.Pack
        local packCalls = 0
        codec.Pack = function(value)
            packCalls = packCalls + 1
            return originalPack(value)
        end
        npc.equipment.wornVisuals = { Hat = {
            fullType = "Fixture.Hat", textureChoice = 2, baseTexture = 0,
            modelIndex = 3, hue = 0.12345678901234567, decal = "fixture:hat",
            customColor = true, tint = { r = 0.31, g = 0.58, b = 0.49, a = 1 },
        } }
        net.NegotiateRosterPortraits(modern, const.ROSTER_PORTRAIT_PROTOCOL, codec.Fingerprint)
        net.NegotiateRosterPortraits(legacy, const.ROSTER_PORTRAIT_PROTOCOL, codec.Fingerprint)
        local function requestPacked(player, requestID, force)
            sent = {}
            router.Handle(const.CMD_REQUEST_ROSTER_PORTRAIT, player, {
                id = npc.id, incarnation = afterDisconnect.portraitRef.incarnation,
                requestID = requestID, forceResolved = force,
            })
            T.equal(#sent, 1, "recipient-specific response")
            return sent[1].args
        end
        local encoded = requestPacked(modern, "packed-a")
        T.truthy(encoded.packedPortrait, "compatible, smaller encoding is selected")
        T.equal(encoded.portraitCodec, codec.Fingerprint, "dialect on response")
        local shared = requestPacked(legacy, "packed-b")
        T.equal(shared.packedPortrait, encoded.packedPortrait, "matching class shares compiled data")
        T.equal(packCalls, 1, "matching class encodes once")
        T.truthy(requestPacked(modern, "resolved", true).portrait, "repair forces resolved")
        net.NegotiateRosterPortraits(legacy, const.ROSTER_PORTRAIT_PROTOCOL, "unknown-catalog-dependent-codec")
        T.truthy(requestPacked(legacy, "mismatch").portrait, "mismatched dialect gets resolved")

        local patch = require "PNC/Core/Networking/PNC_RosterPortraitPatch"
        net.NegotiateRosterPortraits(modern, const.ROSTER_PORTRAIT_PROTOCOL, codec.Fingerprint, patch.Protocol)
        now = now + 1000
        local warmed = hydrate(afterDisconnect)
        clientHandlers[const.CMD_ROSTER_PORTRAIT](warmed)
        T.truthy(client.GetRosterPortrait("npc"), "packed baseline warms patch client")

        local function mutateAndFlush(choice)
            npc.equipment.wornVisuals.Hat.textureChoice = choice
            net.RefreshPortraitEquipment(npc)
            sent = {}
            net.FlushRosterDeltas(now, true)
            clientHandlers[const.CMD_ROSTER_DELTA](sent[1].args)
            return net.ClientState.snapshots.npc
        end

        local revised = mutateAndFlush(1)
        now = now + 1000
        local incremental = hydrate(revised)
        T.truthy(incremental.portraitPatch, "adjacent revision gets a patch")
        T.equal(incremental.portraitPatch.baseRevision, warmed.portraitRef.revision, "exact baseline")
        T.equal(incremental.portraitPatch.targetRevision, revised.portraitRef.revision, "exact target")
        clientHandlers[const.CMD_ROSTER_PORTRAIT](incremental)
        T.equal(client.GetRosterPortrait("npc").equipment.wornVisuals.Hat.textureChoice, 1,
            "patch converges to authoritative visible value")
        clientHandlers[const.CMD_ROSTER_PORTRAIT](warmed)
        clientHandlers[const.CMD_ROSTER_PORTRAIT](incremental)
        T.equal(client.GetRosterPortrait("npc").equipment.wornVisuals.Hat.textureChoice, 1,
            "stale and duplicate replies do not change applied state")

        revised = mutateAndFlush(4)
        now = now + 1000
        local malformed = hydrate(revised)
        T.truthy(malformed.portraitPatch, "next update can be patched")
        malformed = copy(malformed)
        malformed.portraitPatch = copy(malformed.portraitPatch)
        malformed.portraitPatch.baseRevision = 0
        clientHandlers[const.CMD_ROSTER_PORTRAIT](malformed)
        now = now + 101
        local repair = hydrate(revised)
        T.truthy(requested[#requested].args.forceResolved, "wrong base coalesces full repair")
        T.truthy(repair.portrait, "repair skips packed and patch formats")
        clientHandlers[const.CMD_ROSTER_PORTRAIT](repair)
        T.equal(client.GetRosterPortrait("npc").equipment.wornVisuals.Hat.textureChoice, 4,
            "repair reaches the newest visual")

        mutateAndFlush(5)
        revised = mutateAndFlush(6)
        now = now + 1000
        local gap = hydrate(revised)
        T.equal(gap.portraitPatch, nil, "skipped revision receives baseline")
        T.truthy(gap.packedPortrait or gap.portrait, "revision gap is recoverable")
        clientHandlers[const.CMD_ROSTER_PORTRAIT](gap)
        T.equal(client.GetRosterPortrait("npc").equipment.wornVisuals.Hat.textureChoice, 6,
            "burst converges at latest revision")

        net.NegotiateRosterPortraits(modern, const.ROSTER_PORTRAIT_PROTOCOL, codec.Fingerprint, "stale-patch-protocol")
        revised = mutateAndFlush(7)
        now = now + 1000
        local downgrade = hydrate(revised)
        T.equal(downgrade.portraitPatch, nil, "capability change invalidates patch lane")
        T.truthy(downgrade.packedPortrait or downgrade.portrait, "capability change resolves")

        local overflow
        for index = 1, 129 do
            local record = copy(npc)
            record.id = "other-" .. tostring(index)
            PNC.Registry.Data[record.id] = record
            local ref = net.Internal.GetPortraitReference(record)
            now = now + 1000
            sent = {}
            router.Handle(const.CMD_REQUEST_ROSTER_PORTRAIT, modern, {
                id = record.id, incarnation = ref.incarnation, requestID = "cap",
            })
            T.equal(#sent, 1, "capacity preserves demand response")
            if index == 129 then overflow = sent[1].args end
        end
        T.equal(overflow.transient, true, "retention has a hard bound")
        T.truthy(overflow.portrait, "overflow keeps a resolved fallback")
    end)

    T.test("server_knowledge_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {}
        local received = {}
        local discoveryResponse

        PNC = {
            Const = {
                CMD_PLAYER_BOOTSTRAP_REQUEST = "PlayerBootstrapRequest",
                CMD_NPC_PRESENTATION_REQUEST = "NPCPresentationRequest",
                CMD_KNOWLEDGE_DISCLOSURE_REQUEST = "KnowledgeDisclosureRequest",
                CMD_WORLD_DISCOVERY_REQUEST = "WorldDiscoveryRequest",
                CMD_WORLD_DISCOVERY_ACTION = "WorldDiscoveryAction",
            },
            PlayerKnowledgeCommands = {
                HandleBootstrap = function(receivedPlayer, args)
                    received.bootstrap = { player = receivedPlayer, args = args }
                end,
                HandlePresentation = function(receivedPlayer, args)
                    received.presentation = { player = receivedPlayer, args = args }
                end,
                HandleDisclosure = function(receivedPlayer, args)
                    received.disclosure = { player = receivedPlayer, args = args }
                end,
            },
            WorldDiscovery = {
                HandleAction = function(receivedPlayer, args)
                    received.discovery = { player = receivedPlayer, args = args }
                    return { revision = 7 }
                end,
            },
            Network = {
                SendWorldDiscovery = function(receivedPlayer, payload)
                    discoveryResponse = { player = receivedPlayer, payload = payload }
                end,
            },
        }

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerKnowledgeCommandHandler"

        local bootstrapArgs = { requestID = "bootstrap:1" }
        T.equal(Router.Handle("PlayerBootstrapRequest", player, bootstrapArgs), true,
            "bootstrap handled")
        T.equal(received.bootstrap.player, player, "bootstrap player")
        T.equal(received.bootstrap.args, bootstrapArgs, "bootstrap payload")

        local presentationArgs = { npcID = "npc-1", requestID = "presentation:1" }
        T.equal(Router.Handle(
            "NPCPresentationRequest",
            player,
            presentationArgs
        ), true, "presentation handled")
        T.equal(received.presentation.args, presentationArgs,
            "presentation payload")

        local disclosureArgs = { npcID = "npc-1", topicID = "identity_name" }
        T.equal(Router.Handle(
            "KnowledgeDisclosureRequest",
            player,
            disclosureArgs
        ), true, "disclosure handled")
        T.equal(received.disclosure.args, disclosureArgs, "disclosure payload")

        local discoveryArgs = { action = "debug_discover_all" }
        T.equal(Router.Handle(
            "WorldDiscoveryAction",
            player,
            discoveryArgs
        ), true, "world-discovery action handled")
        T.equal(received.discovery.args, discoveryArgs, "discovery payload")
        T.equal(discoveryResponse.player, player, "discovery response player")
        T.equal(discoveryResponse.payload.revision, 7,
            "discovery response payload")

        T.equal(Router.Handle("WorldDiscoveryRequest", player, nil), true,
            "world-discovery request handled")
        T.equal(type(received.discovery.args), "table",
            "nil payload normalized to table")
    end)

    T.test("server_lag_budget_and_unified_social", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Context.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Commit.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Queries.lua")
        T.load("ProjectHoomans", "server", "PNC/Server/Server/PNC_Server_TickRegistry.lua")

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Adapter = PNC.Persistence.CoreSocial

        -- 1. Unified CoreSocial incremental sync preserves foreign DynamicTrading
        --    extensions, avoids bumping untouched edges, and detects Core drift.
        local registry = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry

        local actor = assert(registry:Create({
            actorId = "actor:lagfix:trader",
            identitySeed = "seed-lagfix-trader",
            archetypeID = "trader.resident",
            providerLease = { leaseID = "lease:lagfix:1", provider = "DTAbstract", owner = "DynamicTrading" },
        }))

        local playerKey = "player:online:7"
        local peerKey = "npc:peer_idle"
        local committed = assert(registry:Commit(actor.actorId, {
            social = {
                relationships = {
                    [playerKey] = {
                        approval = 10,
                        respect = 10,
                        familiarity = 5,
                        extensions = {
                            DynamicTrading = { totalTrades = 2, commercialReliability = 85 },
                            ProjectHoomans = { bond = { schemaVersion = 1, class = "none", stage = "none" } },
                        },
                    },
                    [peerKey] = {
                        approval = 25,
                        respect = 20,
                        familiarity = 15,
                        extensions = {
                            ProjectHoomans = { bond = { schemaVersion = 1, class = "none", stage = "none" } },
                        },
                    },
                },
            },
        }))

        local rec = {
            id = "npc:lagfix:trader",
            coreActorID = actor.actorId,
            alive = true,
            runtime = {},
        }
        local okFrom = Adapter.SyncFromCore(rec, PsychopatzCore)
        T.truthy(okFrom, "initial SyncFromCore succeeded")
        local peerRevBefore = registry:Peek(actor.actorId).social.relationships[peerKey].revision

        -- Single-edge Hoomans update on playerKey via incremental path
        rec.social.relationships[playerKey].approval = 18
        rec.social.relationships[playerKey].revision = (rec.social.relationships[playerKey].revision or 0) + 1
        local okInc, incReason = Adapter.SyncToCore(rec, PsychopatzCore, {
            kind = "npc_social_exchange",
            targetKey = playerKey,
        }, playerKey)
        T.truthy(okInc, incReason)

        local afterInc = registry:Peek(actor.actorId)
        T.equal(afterInc.social.relationships[playerKey].approval, 18, "Core immediately reflects Hoomans approval update")
        T.equal(afterInc.social.relationships[playerKey].extensions.DynamicTrading.totalTrades, 2, "DynamicTrading extension preserved")
        T.equal(afterInc.social.relationships[peerKey].revision, peerRevBefore, "untouched peer edge revision was not needlessly bumped")

        -- Simulate external DynamicTrading write advancing Core revision on playerKey
        assert(registry:Commit(actor.actorId, {
            social = (function()
                local s = CoreActors.Social.NewState(afterInc.social)
                s.relationships[playerKey].approval = 30
                s.relationships[playerKey].extensions.DynamicTrading.totalTrades = 3
                s.relationships[playerKey].revision = (s.relationships[playerKey].revision or 0) + 1
                s.revision = (s.revision or 0) + 1
                return s
            end)(),
        }))

        -- Next Hoomans update on peerKey detects Core drift and pulls DT's update into rec.social!
        rec.social.relationships[peerKey].approval = 28
        rec.social.relationships[peerKey].revision = (rec.social.relationships[peerKey].revision or 0) + 1
        local okDrift, driftReason = Adapter.SyncToCore(rec, PsychopatzCore, {
            kind = "npc_social_exchange",
            targetKey = peerKey,
        }, peerKey)
        T.truthy(okDrift, driftReason)
        T.equal(rec.social.relationships[playerKey].approval, 30, "Hoomans picks up external DynamicTrading Core update on drift")
        T.equal(registry:Peek(actor.actorId).social.relationships[playerKey].extensions.DynamicTrading.totalTrades, 3, "DT totalTrades remains intact")
        T.equal(registry:Peek(actor.actorId).social.relationships[peerKey].approval, 28, "Hoomans peerKey update committed to Core")

        -- 2. TickRegistry deferrable pump defers under tick budget pressure and never starves
        local TickRegistry = PNC.Server.TickRegistry
        TickRegistry.Unregister("test_deferrable_pump")
        local deferRuns = 0
        TickRegistry.Register("test_deferrable_pump", {
            phase = "finish",
            priority = 99,
            deferrable = true,
            pump = function()
                deferRuns = deferRuns + 1
            end,
        })
        for tick = 1, 4 do
            TickRegistry.PumpPhase("finish", 1000 + tick * 16, nil, function() return true end)
        end
        T.equal(deferRuns, 0, "deferrable pump deferred for 4 consecutive over-budget ticks")
        TickRegistry.PumpPhase("finish", 1000 + 5 * 16, nil, function() return true end)
        T.equal(deferRuns, 1, "deferrable pump executes on 5th tick to prevent starvation")
        TickRegistry.Unregister("test_deferrable_pump")
    end)

    T.test("social_events", function()
        -- uses shared kernel T
        local SHARED_ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER_ROOT =
            T.path("ProjectHoomans", "server", "PNC/")

        local function memoryCount(relationship, memoryType)
            local count = 0
            local _, memory
            for _, memory in pairs(relationship and relationship.memories or {}) do
                if not memoryType or memory.type == memoryType then
                    count = count + 1
                end
            end
            return count
        end

        local function evidenceCount(conduct, eventType)
            local count = 0
            for _, evidence in ipairs(conduct and conduct.evidence or {}) do
                if not eventType or evidence.eventType == eventType then
                    count = count + 1
                end
            end
            return count
        end

        local function validatePersistedValue(value, seen)
            local valueType = type(value)
            local key
            local item
            if valueType == "nil"
                or valueType == "string"
                or valueType == "number"
                or valueType == "boolean"
            then
                return
            end
            if valueType ~= "table" or getmetatable(value) ~= nil then
                error("unsafe persisted value: " .. valueType)
            end
            seen = seen or {}
            if seen[value] then error("cycle in persisted value") end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe persisted key")
                end
                validatePersistedValue(item, seen)
            end
            seen[value] = nil
        end

        T.load(T.path("PsychopatzCore", "shared", "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"))
        PNC = {}
        T.load(SHARED_ROOT .. "Base/PNC_Core.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Constants.lua")
        T.load(SHARED_ROOT
            .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(SHARED_ROOT .. "Identity/PNC_Identity.lua")
        PNC.Identity.ApplyRecordIdentity =
            function(record, definition)
                record.identitySeed = 1
                record.identity = definition.identity
                    or { seed = 1, survivor = {} }
                record.name = definition.displayName
                    or definition.name or record.id
                record.archetypeID = definition.archetypeID or "General"
                record.isFemale = definition.isFemale == true
            end
        T.load(SHARED_ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileGenerator.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialTraits.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialProfileMath.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductMath.lua")
        T.load(SHARED_ROOT .. "Conduct/PNC_ConductDefinitions.lua")
        T.load(SHARED_ROOT
            .. "Identity/PNC_PlayerCharacterTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipConstants.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipStates.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_RelationshipMath.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_SocialEventDefinitions.lua")
        T.load(SHARED_ROOT .. "Base/PNC_Types.lua")
        T.load(SHARED_ROOT .. "Relationships/PNC_Relationships.lua")
        T.load(SHARED_ROOT .. "Persistence/PNC_Persistence.lua")

        PNC.Registry = {
            Data = {},
            DirtyByID = {},
            DirtyDomains = {},
        }

        local Lifecycle = T.load(
            T.path(
                "ProjectHoomans",
                "shared",
                "PNC/ConvoEngine/Interaction/Lifecycle.lua"
            )
        )
        local lifecycleStore = Lifecycle.New({ worldHour = 0 })
        PNC.ConvoEngine = { InteractionLifecycle = Lifecycle }
        PNC.Conversation = {
            InteractionLifecyclePersistence = {
                RegisterSharedEvent = function(event)
                    return Lifecycle.RegisterSharedEvent(lifecycleStore, event)
                end,
                Apply = function(envelope, options)
                    return Lifecycle.Apply(lifecycleStore, envelope, options)
                end,
                RecordNPCSpeech = function(spec)
                    return Lifecycle.RecordNPCSpeech(lifecycleStore, spec)
                end,
            },
        }

        local identityGlobalData = {
            PNC_PlayerCharacters =
                PNC.PlayerCharacterTypes.NewRegistry(),
        }
        identityGlobalData.PNC_PlayerCharacters.byUUID.char_phase2 =
            PNC.PlayerCharacterTypes.NewCharacterRecord({
                uuid = "char_phase2",
                accountIdentity = "Patrick",
                status = "active",
                createdAt = 0,
                firstSeenAt = 0,
                lastSeenAt = 0,
                revision = 1,
            })
        identityGlobalData.PNC_PlayerCharacters.byAccount.Patrick = {
            char_phase2 = true,
        }
        ModData = {
            getOrCreate = function(key)
                identityGlobalData[key] = identityGlobalData[key] or {}
                return identityGlobalData[key]
            end,
        }

        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end

        function PNC.Registry.MarkDirty(record, domain)
            local id = tostring(record.id)
            if not PNC.Registry.DirtyByID[id] then
                record.recordRevision =
                    (tonumber(record.recordRevision) or 0) + 1
            end
            PNC.Registry.DirtyByID[id] = true
            PNC.Registry.DirtyDomains[id] =
                PNC.Registry.DirtyDomains[id] or {}
            PNC.Registry.DirtyDomains[id][domain] = true
            return true
        end

        local PNCStorage = require "PNC/Core/Persistence/PNC_Storage"
        PNCStorage.Write("PNC_PlayerCharacters", identityGlobalData.PNC_PlayerCharacters)
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterDebug.lua")
        T.load(SERVER_ROOT .. "Player/PNC_PlayerCharacterService.lua")
        PNC.PlayerCharacters.Load()
        T.load(SERVER_ROOT .. "Social/PNC_ConductService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_RelationshipService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_RelationshipDebug.lua")
        T.load(SERVER_ROOT .. "Social/PNC_ConductDebug.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEventDebug.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialProfileDebug.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialProfileService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEventService.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEncounterTracker.lua")
        T.load(SERVER_ROOT .. "Social/PNC_SocialEventHooks.lua")

        local function newRecord(id)
            local record = PNC.Types.NewRecord({
                id = id,
                displayName = id,
                tacticalClass = "neutral",
                x = 0,
                y = 0,
                z = 0,
                identity = { seed = 1, survivor = {} },
                social = {
                    personality = {
                        schemaVersion = 1,
                        orientation = "straight",
                        foodPreference = "neutral",
                        romanceStyle = "neutral",
                        jealousyStyle = "normal",
                        socialStyle = "neutral",
                        compassion = 0.5,
                        sociability = 0.5,
                        forgiveness = 0.5,
                        bravery = 0.5,
                        materialism = 0.5,
                        aggression = 0.5,
                        loyalty = 0.5,
                        generatedFromSeed = true,
                        generationVersion = 1,
                    },
                },
            })
            PNC.Registry.Data[id] = record
            return record
        end

        local function clearDirty()
            PNC.Registry.DirtyByID = {}
            PNC.Registry.DirtyDomains = {}
        end

        local function event(id, eventType, actorKey, targetKey, at)
            local source = eventType == "treated_wound"
                and "wounds"
                or eventType == "saved_from_incapacitation"
                    and "health"
                    or "combat"
            return {
                id = id,
                type = eventType,
                actorKey = actorKey,
                targetKey = targetKey,
                occurredAt = at,
                sourceSystem = source,
                context = {},
            }
        end

        local function insultEvent(id, actorKey, targetKey, at)
            return {
                id = id,
                type = "player_emote_insult",
                actorKey = actorKey,
                targetKey = targetKey,
                occurredAt = at,
                sourceSystem = "player_emote",
                context = {},
            }
        end

        local alice = newRecord("npc_social_alice")
        local bob = newRecord("npc_social_bob")
        local carol = newRecord("npc_social_carol")
        local aliceKey = PNC.EntityRef.ForNPC(alice.id)
        local bobKey = PNC.EntityRef.ForNPC(bob.id)
        local carolKey = PNC.EntityRef.ForNPC(carol.id)
        local playerKey = PNC.EntityRef.ForPlayerIdentity(
            "Patrick",
            "char_phase2"
        )

        -- 1. Exactly the known data-driven definitions load.
        local definitionCount = 0
        for _, _ in pairs(PNC.SocialEventDefinitions) do
            definitionCount = definitionCount + 1
        end
        T.equal(definitionCount, 27, "social event definitions")
        T.truthy(PNC.SocialEventDefinitions.player_harassed_friendly_npc,
            "friendly harassment definition")
        T.truthy(PNC.SocialEventDefinitions.necroa_mask_removed,
            "Necroa mask removal definition")
        T.truthy(PNC.SocialEventDefinitions.necroa_player_mask_removed,
            "Necroa player mask removal definition")
        T.truthy(PNC.SocialEventDefinitions.faction_member_attacked,
            "faction attack definition")
        T.truthy(PNC.SocialEventDefinitions.survived_horde_attack,
            "horde survival definition")
        T.truthy(PNC.ConductDefinitions.survived_horde_attack,
            "horde survival conduct definition")
        T.truthy(PNC.ConductDefinitions.faction_member_attacked,
            "faction attack conduct definition")
        T.equal(
            PNC.SocialEvents.GetDefinition("treated_wound")
                .targetMemory.approvalEffect,
            4,
            "treated wound balance"
        )

        -- 2-3. Unknown and malformed/unsafe events fail safely.
        T.equal(PNC.SocialEvents.Emit(event(
            "social:unknown:1",
            "not_registered",
            playerKey,
            bobKey,
            1
        )).reason, "unknown_event_type", "unknown event rejected")
        local malformed = event(
            "social:bad:1",
            "treated_wound",
            playerKey,
            bobKey,
            1
        )
        malformed.context.unsafe = function() end
        T.equal(
            PNC.SocialEvents.Emit(malformed).reason,
            "unsafe_event",
            "unsafe event rejected"
        )

        -- Autonomous semantic NPC hostility uses the same SocialEvent transaction
        -- without masquerading as a player-originated event.
        local sceneActor = newRecord("npc_social_scene_actor")
        local sceneTarget = newRecord("npc_social_scene_target")
        local sceneActorKey = PNC.EntityRef.ForNPC(sceneActor.id)
        local sceneTargetKey = PNC.EntityRef.ForNPC(sceneTarget.id)
        local npcDialogueInsult = {
            id = "social:semantic_scene:test:1",
            type = "npc_dialogue_insult",
            actorKey = sceneActorKey,
            targetKey = sceneTargetKey,
            occurredAt = 1.5,
            sourceSystem = "semantic_scene",
            context = {
                sceneID = "scene:test",
                sequence = 1,
                speechAct = "HOSTILE_REMARK",
            },
        }
        local npcDialogueResult = PNC.SocialEvents.Emit(npcDialogueInsult)
        T.truthy(npcDialogueResult.ok,
            "autonomous NPC dialogue consequence uses SocialEvent authority")
        local sceneRelationship = PNC.Relationships.Get(
            sceneTarget.id,
            sceneActorKey
        )
        T.truthy(sceneRelationship and sceneRelationship.approval < 0,
            "NPC dialogue hostility changes target directed relationship")
        T.equal(memoryCount(sceneRelationship, "npc_spoke_insult"), 1,
            "NPC dialogue hostility records one NPC-specific relationship memory")
        local sceneConduct = PNC.Conduct.GetForEntity(sceneActorKey)
        T.equal(evidenceCount(sceneConduct, "npc_dialogue_insult"), 1,
            "NPC dialogue hostility records one conduct evidence row")
        T.equal(PNC.SocialEvents.Emit(npcDialogueInsult).reason, "duplicate_event",
            "replayed semantic Scene consequence is exactly-once deduplicated")
        T.equal(memoryCount(
            PNC.Relationships.Get(sceneTarget.id, sceneActorKey),
            "npc_spoke_insult"
        ), 1, "duplicate semantic Scene consequence creates no second memory")

        -- 4-9. Treatment effects, dedupe, cooldown, and expiry.
        local treated = event(
            "social:treated_wound:1",
            "treated_wound",
            playerKey,
            bobKey,
            1
        )
        local first = PNC.SocialEvents.Emit(treated)
        T.truthy(first.ok, "treatment event accepted")
        local treatedLifecycle = Lifecycle.Project(
            lifecycleStore,
            playerKey,
            bob.id
        )
        T.truthy(
            treatedLifecycle.thread and treatedLifecycle.thread.activeBeat,
            "grounded event speech creates a response beat"
        )
        T.equal(
            treatedLifecycle.thread.activeBeat.responsePlanID,
            "social.reaction.treated_wound",
            "grounded event beat retains its semantic response plan"
        )
        T.truthy(string.find(
            PNC.SocialEventDebug.FormatProcessed(
                first,
                PNC.SocialEvents.GetDefinition("treated_wound")
            ),
            "Memory created:",
            1,
            true
        ) ~= nil, "social event debug formatter")
        local bobToPlayer = PNC.Relationships.Get(bob.id, playerKey)
        T.equal(memoryCount(bobToPlayer, "treated_wound"), 1,
            "target memory created")
        T.equal(bobToPlayer.approval, 4, "treatment approval")
        T.equal(bobToPlayer.familiarity, 2, "treatment familiarity")
        T.equal(bob.social.morale, 2, "treatment morale")
        local playerConduct = PNC.Conduct.GetForEntity(playerKey)
        T.equal(playerConduct.scores.compassion, 2,
            "treatment actor compassion conduct")
        T.equal(playerConduct.scores.generosity, 1,
            "treatment actor generosity conduct")
        T.equal(evidenceCount(playerConduct, "treated_wound"), 1,
            "treatment actor evidence")
        T.equal(PNC.SocialEvents.Emit(treated).reason, "duplicate_event",
            "duplicate event rejected")
        T.equal(memoryCount(PNC.Relationships.Get(bob.id, playerKey)), 1,
            "duplicate creates no memory")
        local cooldown = PNC.SocialEvents.Emit(event(
            "social:treated_wound:2",
            "treated_wound",
            playerKey,
            bobKey,
            2
        ))
        T.equal(cooldown.reason, "cooldown_active",
            "treatment cooldown blocks farming")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(playerKey),
            "treated_wound"
        ), 1, "cooldown creates no conduct")
        local afterCooldown = PNC.SocialEvents.Emit(event(
            "social:treated_wound:3",
            "treated_wound",
            playerKey,
            bobKey,
            13
        ))
        T.truthy(afterCooldown.ok, "cooldown expiration")

        -- 10. Contribution saturation clips and then rejects repeated gains.
        for index = 1, 6 do
            T.truthy(PNC.SocialEvents.Emit(event(
                "social:treated_wound:cap" .. tostring(index),
                "treated_wound",
                playerKey,
                bobKey,
                13 + index * 12
            )).ok, "treatment cap setup " .. tostring(index))
        end
        T.equal(
            PNC.Relationships.Get(bob.id, playerKey)
                .saturation.treated_wound.approval,
            20,
            "treatment cumulative approval cap"
        )
        T.equal(PNC.SocialEvents.Emit(event(
            "social:treated_wound:saturated",
            "treated_wound",
            playerKey,
            bobKey,
            97
        )).reason, "contribution_saturated", "saturation rejection")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(playerKey),
            "treated_wound"
        ), 8, "saturation creates no conduct")

        -- 10b. Repeated direct insults can cross the enemy threshold instead of
        -- stopping at the old event-specific -40/-35 cap.
        local insultTarget = newRecord("npc_social_insult_target")
        local insultKey = PNC.EntityRef.ForNPC(insultTarget.id)
        for index = 1, 16 do
            T.truthy(PNC.SocialEvents.Emit(insultEvent(
                "social:insult:" .. tostring(index),
                playerKey,
                insultKey,
                200 + index
            )).ok, "insult event " .. tostring(index))
        end
        local insultRelationship = PNC.Relationships.Get(
            insultTarget.id,
            playerKey
        )
        T.equal(insultRelationship.familiarity, 16,
            "direct insults establish familiarity")
        T.truthy(insultRelationship.approval <= -60,
            "direct insults reach enemy approval threshold")
        T.equal(insultRelationship.state, "enemy",
            "direct insults enter enemy state")
        T.truthy(insultRelationship.saturation.player_emote_insult.approval < -40,
            "direct insult saturation no longer stops at old cap")

        -- The vanilla emote handler calls ApplyConversationEffect directly, so keep
        -- a regression check for that path in addition to SocialEvents.Emit above.
        local directInsultTarget = newRecord("npc_social_direct_insult")
        local directInsultKey = PNC.EntityRef.ForNPC(directInsultTarget.id)
        local insultMemory = PNC.SocialEventDefinitions.player_emote_insult
            .targetMemory
        for index = 1, 16 do
            local applied = PNC.Relationships.ApplyConversationEffect(
                directInsultTarget.id,
                playerKey,
                {
                    memoryType = insultMemory.type,
                    interactionType = "player_emote_insult",
                    approval = insultMemory.approvalEffect,
                    respect = insultMemory.respectEffect,
                    familiarity = insultMemory.familiarityGain,
                    morale = insultMemory.moraleEffect,
                    decayPerDay = insultMemory.decayPerDay,
                    permanent = insultMemory.permanent,
                    shareable = insultMemory.shareable,
                    tags = insultMemory.tags,
                },
                {
                    eventID = "conversation:direct_insult:" .. tostring(index),
                    sourceSystem = "player_emote",
                    worldAgeHours = 400 + index,
                }
            )
            T.truthy(applied, "vanilla direct insult " .. tostring(index))
        end
        local directInsultRelationship = PNC.Relationships.Get(
            directInsultTarget.id,
            playerKey
        )
        T.equal(directInsultRelationship.familiarity, 16,
            "vanilla direct insults establish familiarity")
        T.equal(directInsultRelationship.state, "enemy",
            "vanilla direct insults enter enemy state")

        -- 11-12. One rescue per episode and no nearest-player guessing.
        local rescue = event(
            "social:save:episode_1:" .. playerKey,
            "saved_from_incapacitation",
            playerKey,
            carolKey,
            70
        )
        T.truthy(PNC.SocialEvents.Emit(rescue).ok, "rescue accepted")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(playerKey),
            "saved_from_incapacitation"
        ), 1, "rescue actor evidence")
        T.equal(PNC.SocialEvents.Emit(rescue).reason, "duplicate_event",
            "rescue episode idempotent")
        carol.health.state = "normal"
        T.equal(PNC.SocialEventHooks.OnIncapacitationRecovered(
            carol,
            "downed:untracked",
            71
        ).reason, "unverified_rescuer", "unverified nearby player not credited")
        local hookTarget = newRecord("npc_hook_rescue")
        hookTarget.health.state = "incapacitated"
        hookTarget.health.downedAt = 12345
        local fakePlayer = {
            getUsername = function() return "Patrick" end,
            getModData = function()
                return { PNC_CharacterUUID = "char_phase2" }
            end,
        }
        T.truthy(PNC.SocialEventHooks.OnTreatmentCompleted(
            fakePlayer,
            hookTarget,
            "Torso_Upper",
            { occurredAt = 72, actionID = "hook_action" }
        ).ok, "treatment hook emits centralized event")
        local hookEpisode =
            PNC.SocialEventHooks.GetDownedEpisodeID(hookTarget)
        hookTarget.health.state = "normal"
        T.truthy(PNC.SocialEventHooks.OnIncapacitationRecovered(
            hookTarget,
            hookEpisode,
            73
        ).ok, "verified treatment contributor receives rescue credit")
        T.equal(memoryCount(
            PNC.Relationships.Get(hookTarget.id, playerKey),
            "saved_from_incapacitation"
        ), 1, "recovery hook creates one rescue memory")

        -- 13-15. Protection is threat-attributed and encounter-aggregated.
        PNC.SocialEncounterTracker.Reset()
        local encounterID = PNC.SocialEncounterTracker.RecordNPCDamaged(
            bob,
            "zombie_1",
            80,
            { x = 1, y = 1, z = 0 }
        )
        PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            targetKey = bobKey,
            threatID = "zombie_1",
            threatWasTargeting = true,
            occurredAt = 80,
        })
        T.truthy(select(1, PNC.SocialEncounterTracker.OnThreatNeutralized({
            actorKey = aliceKey,
            targetKey = bobKey,
            threatID = "zombie_1",
            threatWasTargeting = true,
            occurredAt = 80.01,
        })), "protection accepted")
        PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            targetKey = bobKey,
            threatID = "zombie_2",
            threatWasTargeting = true,
            occurredAt = 80.02,
        })
        PNC.SocialEncounterTracker.OnThreatNeutralized({
            actorKey = aliceKey,
            targetKey = bobKey,
            threatID = "zombie_2",
            threatWasTargeting = true,
            occurredAt = 80.03,
        })
        T.equal(memoryCount(
            PNC.Relationships.Get(bob.id, aliceKey),
            "protected_from_attacker"
        ), 1, "several kills aggregate to one protection memory")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(aliceKey),
            "protected_from_attacker"
        ), 1, "protection aggregated conduct evidence")
        PNC.SocialEncounterTracker.Reset()
        PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            threatID = "unrelated_zombie",
            threatWasTargeting = false,
            occurredAt = 81,
        })
        local unrelatedOK, unrelatedReason =
            PNC.SocialEncounterTracker.OnThreatNeutralized({
                actorKey = aliceKey,
                threatID = "unrelated_zombie",
                threatWasTargeting = false,
                occurredAt = 81.01,
            })
        T.truthy(unrelatedOK, "unrelated kill tracked as combat")
        T.equal(unrelatedReason, "neutralized_without_protection",
            "unrelated kill grants no protection")

        -- Routine zombie kills no longer enter SocialEvents. They are ephemeral
        -- semantic presentation only; meaningful protection/shared-combat outcomes
        -- above remain the durable combat-memory boundary.
        T.falsy(PNC.SocialEventDefinitions.witnessed_player_kill,
            "routine witnessed kill definition is retired")
        T.falsy(PNC.ConductDefinitions.witnessed_player_kill,
            "routine witnessed kill conduct definition is retired")
        local retiredKill = PNC.SocialEvents.Emit(event(
            "social:witnessed_player_kill:retired",
            "witnessed_player_kill",
            playerKey,
            aliceKey,
            216
        ))
        T.equal(retiredKill.reason, "unknown_event_type",
            "retired routine kill cannot mutate the social-event pipeline")
        T.equal(memoryCount(
            PNC.Relationships.Get(alice.id, playerKey),
            "witnessed_player_kill"
        ), 0, "retired routine kill creates no relationship memory")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(playerKey),
            "witnessed_player_kill"
        ), 0, "retired routine kill creates no conduct evidence")
        local conductBeforeFactionAttack = PNC.Conduct.GetForEntity(playerKey)
        local restraintBeforeFactionAttack =
            conductBeforeFactionAttack.scores.restraint
        local compassionBeforeFactionAttack =
            conductBeforeFactionAttack.scores.compassion
        local factionAttack = PNC.SocialEvents.Emit(event(
            "social:faction_member_attacked:1",
            "faction_member_attacked",
            playerKey,
            carolKey,
            83
        ))
        T.truthy(factionAttack.ok, "faction member attack accepted")
        T.equal(memoryCount(
            PNC.Relationships.Get(carol.id, playerKey),
            "faction_member_attacked"
        ), 1, "faction member attack creates teammate memory")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(playerKey),
            "faction_member_attacked"
        ), 0, "faction member fanout skips duplicate conduct evidence")
        T.equal(PNC.Conduct.GetForEntity(playerKey).scores.restraint,
            restraintBeforeFactionAttack,
            "faction fanout does not multiply restraint conduct")
        T.equal(PNC.Conduct.GetForEntity(playerKey).scores.compassion,
            compassionBeforeFactionAttack,
            "faction fanout does not multiply compassion conduct")
        -- 16-18. Shared combat is reciprocal for NPCs, one-sided for players, and
        -- trivial encounters do not qualify.
        PNC.SocialEncounterTracker.Reset()
        local sharedNPC = PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            targetKey = carolKey,
            threatID = "shared_1",
            occurredAt = 90,
            targetTookDamage = true,
        })
        PNC.SocialEncounterTracker.RecordActivity({
            encounterID = sharedNPC,
            actorKey = aliceKey,
            targetKey = carolKey,
            threatID = "shared_2",
            occurredAt = 90.001,
        })
        T.truthy(select(1, PNC.SocialEncounterTracker.EndEncounter(
            sharedNPC,
            90.002
        )), "NPC shared encounter ended")
        T.equal(memoryCount(
            PNC.Relationships.Get(alice.id, carolKey),
            "survived_combat_together"
        ), 1, "Alice reciprocal shared memory")
        T.equal(memoryCount(
            PNC.Relationships.Get(carol.id, aliceKey),
            "survived_combat_together"
        ), 1, "Carol reciprocal shared memory")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(aliceKey),
            "survived_combat_together"
        ), 1, "Alice participant conduct")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(carolKey),
            "survived_combat_together"
        ), 1, "Carol participant conduct")

        PNC.SocialEncounterTracker.Reset()
        local sharedPlayer = PNC.SocialEncounterTracker.RecordActivity({
            actorKey = playerKey,
            targetKey = aliceKey,
            threatID = "shared_player_1",
            occurredAt = 91,
            targetTookDamage = true,
        })
        PNC.SocialEncounterTracker.EndEncounter(sharedPlayer, 91.002)
        T.equal(memoryCount(
            PNC.Relationships.Get(alice.id, playerKey),
            "survived_combat_together"
        ), 1, "player NPC shared combat has NPC-owned memory")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(playerKey),
            "survived_combat_together"
        ), 1, "player shared-combat conduct")

        PNC.SocialEncounterTracker.Reset()
        local sharedHorde = PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            targetKey = carolKey,
            threatID = "shared_horde_1",
            occurredAt = 91.1,
            targetTookDamage = true,
        })
        PNC.SocialEncounterTracker.RecordActivity({
            encounterID = sharedHorde,
            actorKey = aliceKey,
            targetKey = carolKey,
            threatID = "shared_horde_2",
            occurredAt = 91.101,
        })
        T.truthy(PNC.SocialEncounterTracker.MarkHordeAttack(alice.id),
            "combat retreat marks the current encounter as a horde attack")
        T.truthy(select(1, PNC.SocialEncounterTracker.EndEncounter(
            sharedHorde,
            91.102
        )), "shared horde encounter ended")
        T.equal(memoryCount(
            PNC.Relationships.Get(alice.id, carolKey),
            "survived_horde_attack"
        ), 1, "Alice remembers shared horde survival")
        T.equal(memoryCount(
            PNC.Relationships.Get(carol.id, aliceKey),
            "survived_horde_attack"
        ), 1, "Carol remembers shared horde survival")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(aliceKey),
            "survived_horde_attack"
        ), 1, "Alice horde-survival conduct")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(carolKey),
            "survived_horde_attack"
        ), 1, "Carol horde-survival conduct")

        PNC.SocialEncounterTracker.Reset()
        local trivial = PNC.SocialEncounterTracker.RecordActivity({
            actorKey = bobKey,
            targetKey = carolKey,
            threatID = "trivial_1",
            occurredAt = 92,
        })
        local bobBeforeTrivial = memoryCount(
            PNC.Relationships.Get(bob.id, carolKey)
        )
        PNC.SocialEncounterTracker.EndEncounter(trivial, 92)
        T.equal(memoryCount(
            PNC.Relationships.Get(bob.id, carolKey)
        ), bobBeforeTrivial, "trivial combat grants no memory")

        -- 19-23. Abandonment requires continued serious danger, honors grace and
        -- return cancellation, creates one negative memory, and raises familiarity.
        PNC.SocialEncounterTracker.Reset()
        local abandonEncounter = PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            targetKey = bobKey,
            threatID = "abandon_1",
            threatWasTargeting = true,
            targetTookDamage = true,
            occurredAt = 100,
        })
        T.truthy(PNC.SocialEncounterTracker.MarkPotentialAbandonment(
            abandonEncounter,
            aliceKey,
            bobKey,
            100,
            "test_departure"
        ), "serious danger creates abandonment candidate")
        PNC.SocialEncounterTracker.Pump(
            100 + PNC.SocialEncounterTracker.ABANDON_GRACE_HOURS / 2
        )
        local beforeAbandon = PNC.Relationships.Get(bob.id, aliceKey)
        local negativeBefore = memoryCount(beforeAbandon, "abandoned_in_combat")
        PNC.SocialEncounterTracker.UpdateParticipantPosition(
            aliceKey, 0, 0, 0, 100.002
        )
        PNC.SocialEncounterTracker.Pump(
            100 + PNC.SocialEncounterTracker.ABANDON_GRACE_HOURS + 0.001
        )
        T.equal(memoryCount(
            PNC.Relationships.Get(bob.id, aliceKey),
            "abandoned_in_combat"
        ), negativeBefore, "return during grace cancels abandonment")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(aliceKey),
            "abandoned_in_combat"
        ), 0, "canceled abandonment creates no conduct")
        T.truthy(PNC.SocialEncounterTracker.MarkPotentialAbandonment(
            abandonEncounter,
            aliceKey,
            bobKey,
            100.01,
            "test_departure"
        ), "second departure marked")
        alice.x = 30
        bob.x = 0
        PNC.SocialEncounterTracker.Pump(
            100.01 + PNC.SocialEncounterTracker.ABANDON_GRACE_HOURS
                + 0.0001
        )
        local afterAbandon = PNC.Relationships.Get(bob.id, aliceKey)
        T.equal(memoryCount(
            afterAbandon,
            "abandoned_in_combat"
        ), negativeBefore + 1, "confirmed abandonment creates one memory")
        T.truthy(afterAbandon.familiarity > beforeAbandon.familiarity,
            "negative experience raises familiarity")
        T.equal(evidenceCount(
            PNC.Conduct.GetForEntity(aliceKey),
            "abandoned_in_combat"
        ), 1, "confirmed abandonment actor conduct")

        -- Ending danger prevents confirmation.
        PNC.SocialEncounterTracker.Reset()
        local safeDeparture = PNC.SocialEncounterTracker.RecordActivity({
            actorKey = aliceKey,
            targetKey = bobKey,
            threatID = "safe_departure",
            threatWasTargeting = true,
            targetTookDamage = true,
            occurredAt = 101,
        })
        PNC.SocialEncounterTracker.MarkPotentialAbandonment(
            safeDeparture, aliceKey, bobKey, 101, "test"
        )
        local safeEncounter =
            PNC.SocialEncounterTracker.GetEncounter(safeDeparture)
        safeEncounter.activeThreatIDs.safe_departure = nil
        PNC.SocialEncounterTracker.Pump(
            101 + PNC.SocialEncounterTracker.ABANDON_GRACE_HOURS
                + 0.0001
        )
        T.equal(memoryCount(
            PNC.Relationships.Get(bob.id, aliceKey),
            "abandoned_in_combat"
        ), negativeBefore + 1, "ended danger prevents abandonment")

        -- 24-26. Accepted mutations update social/relationship/record only; rejected
        -- events update no revisions, including presence.
        local revisionTarget = newRecord("npc_revision_target")
        local revisionKey = PNC.EntityRef.ForNPC(revisionTarget.id)
        clearDirty()
        local recordRevision = revisionTarget.recordRevision
        local socialRevision = revisionTarget.social.revision
        local presenceRevision = revisionTarget.presenceRevision
        T.truthy(PNC.SocialEvents.Emit(event(
            "social:treated_wound:revision",
            "treated_wound",
            playerKey,
            revisionKey,
            110
        )).ok, "revision event accepted")
        local revisionRelationship =
            PNC.Relationships.Get(revisionTarget.id, playerKey)
        T.truthy(revisionRelationship.revision > 0,
            "relationship revision updated")
        T.truthy(revisionTarget.social.revision > socialRevision,
            "social revision updated")
        T.truthy(revisionTarget.recordRevision > recordRevision,
            "record revision updated")
        T.equal(revisionTarget.presenceRevision, presenceRevision,
            "presence revision unchanged")
        clearDirty()
        recordRevision = revisionTarget.recordRevision
        socialRevision = revisionTarget.social.revision
        local rejected = PNC.SocialEvents.Emit(event(
            "social:treated_wound:revision_blocked",
            "treated_wound",
            playerKey,
            revisionKey,
            111
        ))
        T.equal(rejected.reason, "cooldown_active", "revision rejection")
        T.equal(revisionTarget.recordRevision, recordRevision,
            "rejected event record revision unchanged")
        T.equal(revisionTarget.social.revision, socialRevision,
            "rejected event social revision unchanged")

        -- 27. Feature flag disables the pipeline without changing gameplay state.
        PNC.Config.Relationships.EnableSocialEvents = false
        recordRevision = revisionTarget.recordRevision
        T.equal(PNC.SocialEvents.Emit(event(
            "social:treated_wound:disabled",
            "treated_wound",
            playerKey,
            revisionKey,
            130
        )).reason, "feature_disabled", "feature flag")
        T.equal(revisionTarget.recordRevision, recordRevision,
            "disabled feature has no mutation")
        PNC.Config.Relationships.EnableSocialEvents = true

        -- Conduct reads are copies, and a conduct-only mutation updates only the
        -- owning conduct/social/record revisions.
        local conductCopy = PNC.Conduct.GetForEntity(aliceKey)
        conductCopy.scores.reliability = 99
        T.truthy(PNC.Conduct.GetScore(aliceKey, "reliability") ~= 99,
            "conduct read returns copy")
        local conductOnlyRelationship =
            PNC.Relationships.Get(alice.id, bobKey)
        local conductOnlyRelationshipRevision =
            conductOnlyRelationship and conductOnlyRelationship.revision
        local conductOnlySocialRevision = alice.social.revision
        local conductOnlyRecordRevision = alice.recordRevision
        local conductOnlyPresenceRevision = alice.presenceRevision
        clearDirty()
        local conductOnlySpec = {
            id = "conduct:social:conduct_only:" .. aliceKey,
            eventID = "social:conduct_only",
            eventType = "test",
            actorKey = aliceKey,
            subjectKey = bobKey,
            createdAt = 150,
            effects = { honesty = 3 },
            strength = 1,
            decayPerDay = 0,
            visibility = "private",
            tags = { test = true },
        }
        T.truthy(PNC.Conduct.AddEvidence(
            aliceKey, conductOnlySpec
        ), "conduct-only evidence accepted")
        T.equal(PNC.Conduct.AddEvidence(
            aliceKey, conductOnlySpec
        ), false, "duplicate conduct evidence rejected")
        T.truthy(alice.social.revision > conductOnlySocialRevision,
            "conduct-only social revision")
        T.truthy(alice.recordRevision > conductOnlyRecordRevision,
            "conduct-only record revision")
        T.equal(alice.presenceRevision, conductOnlyPresenceRevision,
            "conduct-only presence unchanged")
        local relationshipAfterConductOnly =
            PNC.Relationships.Get(alice.id, bobKey)
        T.equal(
            relationshipAfterConductOnly
                and relationshipAfterConductOnly.revision,
            conductOnlyRelationshipRevision,
            "conduct-only relationship revision unchanged"
        )

        -- C9. Conduct capacity is a persistence outcome, not social rejection.
        -- Saturate the player conduct ledger entirely with permanent evidence so the
        -- next non-permanent social-event evidence is deterministically pruned.
        local saturationTarget = newRecord("npc_c9_conduct_saturation")
        local saturationTargetKey = PNC.EntityRef.ForNPC(saturationTarget.id)
        local playerRecord =
            PNC.PlayerCharacters.Registry.byUUID.char_phase2
        local playerConductBeforeSaturation =
            PNC.ConductTypes.NormalizeConductRecord(playerRecord.conduct)
        playerRecord.conduct = PNC.ConductTypes.NewConductRecord()
        for index = 1, PNC.ConductConstants.EVIDENCE_LIMIT do
            playerRecord.conduct.evidence[index] =
                PNC.ConductTypes.NewConductEvidence({
                    id = "conduct:social:c9_seed:" .. tostring(index),
                    eventID = "social:c9_seed:" .. tostring(index),
                    eventType = "c9_saturation_seed",
                    actorKey = playerKey,
                    subjectKey = saturationTargetKey,
                    createdAt = index,
                    lastEvaluatedAt = index,
                    effects = { compassion = 1 },
                    strength = 1,
                    decayPerDay = 0,
                    permanent = true,
                    visibility = "private",
                })
        end
        playerRecord.conduct =
            PNC.ConductTypes.NormalizeConductRecord(playerRecord.conduct)
        T.equal(
            #playerRecord.conduct.evidence,
            PNC.ConductConstants.EVIDENCE_LIMIT,
            "C9 saturation fixture fills conduct evidence"
        )

        local relationshipBeforeSaturation =
            PNC.Relationships.Get(saturationTarget.id, playerKey)
        local approvalBeforeSaturation =
            relationshipBeforeSaturation
                and relationshipBeforeSaturation.approval or 0
        local saturationResult = PNC.SocialEvents.Emit(insultEvent(
            "social:c9_saturation:insult",
            playerKey,
            saturationTargetKey,
            500
        ))
        T.truthy(saturationResult.ok,
            "conduct saturation does not reject social event")
        T.equal(
            saturationResult.relationshipsChanged,
            1,
            "relationship effect still applies at conduct capacity"
        )
        T.equal(
            saturationResult.memoriesCreated,
            1,
            "relationship memory still applies at conduct capacity"
        )
        T.equal(
            saturationResult.conductEvidenceCreated,
            0,
            "no durable conduct evidence is falsely reported"
        )
        T.equal(
            saturationResult.conductEvidenceOutcome.status,
            "bounded",
            "conduct outcome reports bounded persistence"
        )
        T.equal(
            saturationResult.conductEvidenceOutcome.persisted,
            0,
            "bounded outcome reports zero persisted rows"
        )
        T.equal(
            saturationResult.conductEvidenceOutcome.pruned,
            1,
            "bounded outcome reports pruned evidence"
        )
        T.equal(
            saturationResult.conductPersistence[1].reason,
            "evidence_pruned_by_limit",
            "capacity reason remains observable"
        )
        T.equal(
            saturationResult.conductPersistence[1].status,
            "pruned",
            "capacity result is persistence status, not rejection"
        )
        T.equal(
            saturationResult.conductPersistence[1].durable,
            false,
            "pruned evidence is explicitly non-durable"
        )
        local relationshipAfterSaturation =
            PNC.Relationships.Get(saturationTarget.id, playerKey)
        T.truthy(
            relationshipAfterSaturation.approval
                < approvalBeforeSaturation,
            "social relationship reaction remains effective"
        )
        T.equal(
            #playerRecord.conduct.evidence,
            PNC.ConductConstants.EVIDENCE_LIMIT,
            "bounded conduct storage remains unchanged at capacity"
        )
        playerRecord.conduct = playerConductBeforeSaturation

        -- L2. Relationship-memory capacity is also persistence outcome, not social
        -- rejection. Fill the relationship with permanent memories so the new
        -- temporary insult memory is deterministically the only removable entry.
        local relationshipCapacityTarget =
            newRecord("npc_l2_relationship_memory_saturation")
        local relationshipCapacityKey =
            PNC.EntityRef.ForNPC(relationshipCapacityTarget.id)
        local capacityRelationship =
            PNC.RelationshipTypes.NewRelationship(playerKey)
        for index = 1, PNC.RelationshipConstants.MEMORY_LIMIT do
            capacityRelationship.memories[index] =
                PNC.RelationshipTypes.NewMemory({
                    id = "memory:l2_seed:" .. tostring(index),
                    type = "l2_capacity_seed",
                    aboutKey = playerKey,
                    createdAt = 520 + index,
                    lastEvaluatedAt = 520 + index,
                    approvalEffect = 0,
                    respectEffect = 0,
                    strength = 1,
                    decayPerDay = 0,
                    permanent = true,
                    shareable = false,
                    knowledgeSource = "experienced",
                    tags = { test = true },
                })
        end
        capacityRelationship = select(1,
            PNC.RelationshipMath.RecalculateRelationship(
                capacityRelationship, playerKey, 600
            )
        )
        relationshipCapacityTarget.social.relationships[playerKey] =
            capacityRelationship

        local relationshipCapacityResult = PNC.SocialEvents.Emit(insultEvent(
            "social:l2_relationship_capacity:insult",
            playerKey,
            relationshipCapacityKey,
            700
        ))
        T.truthy(relationshipCapacityResult.ok,
            "relationship memory capacity does not reject social event")
        T.equal(relationshipCapacityResult.relationshipsChanged, 1,
            "relationship event still processes at memory capacity")
        T.equal(relationshipCapacityResult.memoriesCreated, 0,
            "pruned relationship memory is not reported as persisted")
        T.equal(
            relationshipCapacityResult.relationshipMemoryOutcomes[1].status,
            "pruned",
            "relationship memory outcome reports pruning"
        )
        T.equal(
            relationshipCapacityResult.relationshipMemoryOutcomes[1].reason,
            "memory_pruned_by_limit",
            "relationship capacity reason remains observable"
        )
        T.equal(
            relationshipCapacityResult.relationshipMemoryOutcomes[1].durable,
            false,
            "pruned relationship memory is explicitly non-durable"
        )
        local relationshipAfterCapacity = PNC.Relationships.Get(
            relationshipCapacityTarget.id, playerKey
        )
        T.equal(
            #relationshipAfterCapacity.memories,
            PNC.RelationshipConstants.MEMORY_LIMIT,
            "bounded relationship memory remains at capacity"
        )
        T.equal(relationshipAfterCapacity.familiarity, 1,
            "non-memory interaction state still applies at capacity")
        T.equal(
            relationshipAfterCapacity.saturation.player_emote_insult.approval,
            -4,
            "social saturation still records bounded interaction contribution"
        )

        -- The per-NPC dedupe cache is bounded and evicts oldest successful IDs.
        local cacheRecord = newRecord("npc_event_cache")
        for index = 1, 70 do
            T.truthy(PNC.Relationships.ApplyEventMutation(
                cacheRecord.id,
                playerKey,
                {
                    eventID = "social:cache:" .. tostring(index),
                    worldAgeHours = 200 + index,
                    familiarityDelta = 0,
                    moraleDelta = 0,
                    memory = {
                        id = "memory:cache:" .. tostring(index),
                        type = "cache_test",
                        aboutKey = playerKey,
                        createdAt = 200 + index,
                        lastEvaluatedAt = 200 + index,
                        approvalEffect = 0,
                        respectEffect = 0,
                        strength = 1,
                        decayPerDay = 0,
                        permanent = false,
                        shareable = false,
                        knowledgeSource = "experienced",
                        tags = { test = true },
                    },
                }
            ), "cache mutation " .. tostring(index))
        end
        T.equal(#cacheRecord.social.recentEventIDs, 64,
            "recent event cache bound")
        T.equal(cacheRecord.social.recentEventIDs[1], "social:cache:7",
            "recent event oldest-first eviction")
        T.equal(cacheRecord.social.recentEventIDs[64], "social:cache:70",
            "recent event newest retained")
        T.equal(
            #cacheRecord.runtime.relationshipDebugChanges,
            16,
            "runtime relationship change feed bounded"
        )
        local latestRelationshipChange =
            cacheRecord.runtime.relationshipDebugChanges[16]
        T.equal(latestRelationshipChange.kind, "social_event",
            "social event change type retained")
        T.equal(latestRelationshipChange.eventID,
            "social:cache:70",
            "social event ID retained")
        T.equal(latestRelationshipChange.memoryType, "cache_test",
            "social memory type retained")

        -- 28-30. Persisted output is save-safe, round-trips event memories, and a
        -- deterministic authoritative event remains idempotent after the round trip.
        validatePersistedValue(revisionTarget.social)
        local serialized = PNC.Persistence.SerializeRecord(revisionTarget)
        validatePersistedValue(serialized)
        local loaded = PNC.Persistence.DeserializeRecord(serialized)
        T.equal(memoryCount(
            loaded.social.relationships[playerKey],
            "treated_wound"
        ), 1, "save load preserves event memory")
        PNC.Registry.Data[revisionTarget.id] = loaded
        T.equal(PNC.SocialEvents.Emit(event(
            "social:treated_wound:revision",
            "treated_wound",
            playerKey,
            revisionKey,
            110
        )).reason, "duplicate_event", "episode idempotent after load")

        -- Deterministic temporary/permanent decay remains a Phase 1 regression guard.
        local temporary = PNC.RelationshipTypes.NewMemory({
            id = "phase2_decay",
            type = "test",
            aboutKey = aliceKey,
            createdAt = 0,
            approvalEffect = 1,
            respectEffect = 1,
            strength = 1,
            decayPerDay = 0.25,
            permanent = false,
            knowledgeSource = "experienced",
        })
        T.near(PNC.RelationshipMath.CalculateMemoryStrengthAtTime(
            temporary, 48
        ), 0.5, 0.00001, "temporary decay regression")
        temporary.permanent = true
        T.near(PNC.RelationshipMath.CalculateMemoryStrengthAtTime(
            temporary, 480
        ), 1, 0.00001, "permanent decay regression")

        -- Developer inspection is read-only; guarded triggers use the real event
        -- service and return the independently stored reverse direction.
        local debugObserver = newRecord("npc_debug_observer")
        local debugTarget = newRecord("npc_debug_target")
        local debugRecordRevision = debugObserver.recordRevision
        local debugSocialRevision = debugObserver.social.revision
        local debugPresenceRevision = debugObserver.presenceRevision
        getGameTime = function()
            return {
                getWorldAgeHours = function() return 300 end,
            }
        end
        local debugRandom = 4241
        ZombRand = function()
            debugRandom = debugRandom + 1
            return debugRandom
        end
        local debugRead, debugReadReason =
            PNC.RelationshipDebug.BuildSnapshotForRequest(
                fakePlayer,
                {
                    observerNPCID = debugObserver.id,
                    targetKind = "current_player",
                }
            )
        T.truthy(debugRead ~= nil, "debug read snapshot")
        T.equal(debugReadReason, nil, "debug read reason")
        T.equal(debugRead.relationship.exists, false,
            "debug read previews missing relationship")
        T.truthy(debugRead.observerConduct ~= nil,
            "debug read includes observer conduct")
        T.truthy(debugRead.targetConduct ~= nil,
            "debug read includes target conduct")
        T.equal(debugObserver.recordRevision, debugRecordRevision,
            "debug read record revision unchanged")
        T.equal(debugObserver.social.revision, debugSocialRevision,
            "debug read social revision unchanged")
        T.equal(debugObserver.presenceRevision, debugPresenceRevision,
            "debug read presence revision unchanged")

        local debugTriggered, debugTriggerReason =
            PNC.RelationshipDebug.TriggerSocialEvent(
                fakePlayer,
                {
                    observerNPCID = debugObserver.id,
                    targetKind = "current_player",
                    eventType = "treated_wound",
                }
            )
        T.truthy(debugTriggered ~= nil, "debug trigger snapshot")
        T.equal(debugTriggerReason, nil, "debug trigger reason")
        T.truthy(debugTriggered.actionResult.ok,
            "debug trigger uses social event service")
        T.equal(debugTriggered.relationship.exists, true,
            "debug trigger stores relationship")
        T.equal(#debugTriggered.memories, 1,
            "debug trigger returns memory detail")
        T.equal(debugTriggered.actionResult.conductEvidenceCreated, 1,
            "debug trigger returns conduct result")
        T.truthy(debugTriggered.targetConduct.scores.compassion > 0,
            "debug trigger refreshes target conduct")
        T.truthy(string.find(
            PNC.ConductDebug.Format(
                debugTriggered.targetConduct.entityKey,
                300
            ),
            "Conduct Debug",
            1,
            true
        ) ~= nil, "conduct debug formatter")
        T.truthy(debugObserver.recordRevision > debugRecordRevision,
            "debug trigger record revision")
        T.truthy(debugObserver.social.revision > debugSocialRevision,
            "debug trigger social revision")
        T.equal(debugObserver.presenceRevision, debugPresenceRevision,
            "debug trigger leaves presence revision")

        local reciprocalSnapshot =
            PNC.RelationshipDebug.TriggerSocialEvent(
                fakePlayer,
                {
                    observerNPCID = debugObserver.id,
                    targetKind = "npc",
                    targetNPCID = debugTarget.id,
                    eventType = "survived_combat_together",
                }
            )
        T.truthy(reciprocalSnapshot.actionResult.ok,
            "debug reciprocal event")
        T.truthy(reciprocalSnapshot.relationship.exists,
            "debug forward relationship")
        T.truthy(reciprocalSnapshot.reverse.exists,
            "debug reverse relationship")
        T.equal(
            reciprocalSnapshot.relationship.memoryCount,
            1,
            "debug forward memory"
        )
        T.equal(
            reciprocalSnapshot.reverse.memoryCount,
            1,
            "debug reverse memory"
        )
        T.equal(
            PNC.RelationshipDebug.TriggerSocialEvent(
                fakePlayer,
                {
                    observerNPCID = debugObserver.id,
                    targetKind = "npc",
                    targetNPCID = debugTarget.id,
                    eventType = "made_up_event",
                }
            ),
            nil,
            "unsupported debug event rejected"
        )
    end)

    T.test("social_profiles", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")

        local function deepEqual(left, right, seen)
            local key
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            seen = seen or {}
            if seen[left] == right then return true end
            seen[left] = right
            for key, _ in pairs(left) do
                if not deepEqual(left[key], right[key], seen) then
                    return false
                end
            end
            for key, _ in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do
                output[key] = deepCopy(item)
            end
            return output
        end

        local function validatePersistedValue(value, seen)
            local valueType = type(value)
            local key
            local item
            if valueType == "nil"
                or valueType == "string"
                or valueType == "number"
                or valueType == "boolean"
            then
                return
            end
            if valueType ~= "table" or getmetatable(value) ~= nil then
                error("unsafe persisted profile value: " .. valueType)
            end
            seen = seen or {}
            if seen[value] then error("profile cycle") end
            seen[value] = true
            for key, item in pairs(value) do
                if type(key) ~= "string" and type(key) ~= "number" then
                    error("unsafe persisted profile key")
                end
                validatePersistedValue(item, seen)
            end
            seen[value] = nil
        end

        local globalData = {
            PNC_PlayerCharacters = {
                schemaVersion = 1,
                revision = 4,
                byUUID = {
                    char_historical = {
                        uuid = "char_historical",
                        accountIdentity = "History",
                        status = "dead",
                        createdAt = 1,
                        firstSeenAt = 1,
                        lastSeenAt = 2,
                        diedAt = 2,
                        revision = 2,
                    },
                },
                byAccount = {
                    History = { char_historical = true },
                },
            },
        }
        local worldHour = 10

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
                getYear = function() return 1993 end,
                getMonth = function() return 6 end,
                getDay = function() return 15 end,
            }
        end

        function getTimeInMillis()
            return math.floor(worldHour * 3600000)
        end

        local function javaList(values)
            return {
                values = values,
                size = function(self) return #self.values end,
                get = function(self, index) return self.values[index + 1] end,
            }
        end

        local function trait(resource)
            return {
                resource = resource,
                toString = function(self) return self.resource end,
                getName = function(self)
                    return string.match(self.resource, ":(.+)$")
                end,
            }
        end

        local function makePlayer(account, selected, modData)
            local player = {
                selected = selected or {},
                data = modData or {},
            }
            player.getUsername = function() return account end
            player.getOnlineID = function() return 1 end
            player.getModData = function(self) return self.data end
            player.getDisplayName = function() return account end
            player.getDescriptor = function()
                return {
                    getForename = function() return account end,
                    getSurname = function() return "Survivor" end,
                }
            end
            player.getX = function() return 1 end
            player.getY = function() return 2 end
            player.getZ = function() return 0 end
            player.getCharacterTraits = function(self)
                local values = {}
                for _, resource in ipairs(self.selected) do
                    values[#values + 1] = trait(resource)
                end
                return {
                    getKnownTraits = function()
                        return javaList(values)
                    end,
                }
            end
            player.isDead = function() return false end
            return player
        end

        T.load(T.path("PsychopatzCore", "shared", "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"))
        PNC = {}
        T.load(ROOT .. "Base/PNC_Core.lua")
        T.load(ROOT .. "Base/PNC_Constants.lua")
        T.load(ROOT .. "Identity/PNC_PlayerCharacterConstants.lua")
        T.load(ROOT .. "Identity/PNC_Identity.lua")
        T.load(ROOT .. "Relationships/PNC_EntityRef.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileConstants.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileGenerator.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileTypes.lua")
        T.load(ROOT .. "Relationships/PNC_SocialTraits.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileMath.lua")
        T.load(ROOT .. "Conduct/PNC_ConductConstants.lua")
        T.load(ROOT .. "Conduct/PNC_ConductTypes.lua")
        T.load(ROOT .. "Conduct/PNC_ConductMath.lua")
        T.load(ROOT .. "Conduct/PNC_ConductDefinitions.lua")
        T.load(ROOT .. "Factions/PNC_FactionConstants.lua")
        T.load(ROOT .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(ROOT .. "Factions/PNC_FactionTypes.lua")
        T.load(ROOT .. "Identity/PNC_PlayerCharacterTypes.lua")
        T.load(ROOT .. "Relationships/PNC_RelationshipConstants.lua")
        T.load(ROOT .. "Relationships/PNC_RelationshipStates.lua")
        T.load(ROOT .. "Relationships/PNC_RelationshipTypes.lua")
        T.load(ROOT .. "Relationships/PNC_RelationshipMath.lua")
        T.load(ROOT .. "Relationships/PNC_SocialEventDefinitions.lua")

        PNC.Archetypes = {
            Get = function(id)
                return {
                    id = id or "General",
                    label = id or "General",
                    tags = {},
                    allowedJobs = {},
                    skillBias = {},
                    loadout = {},
                }
            end,
            GetColonistDefaults = function() return { "General" } end,
            GetHostileDefaults = function() return { "General" } end,
        }
        PNC.Identity.ApplyRecordIdentity = function(record, definition)
            record.identitySeed = PNC.Identity.NormalizeSeed(
                definition.identitySeed or record.identitySeed,
                record.id
            )
            record.identity = definition.identity or record.identity or {
                seed = record.identitySeed,
                survivor = {},
            }
            record.name = definition.displayName or definition.name
                or record.name or record.id
            record.archetypeID = definition.archetypeID
                or record.archetypeID or "General"
            record.isFemale = definition.isFemale == true
            return record
        end
        T.load(ROOT .. "Base/PNC_Types.lua")
        T.load(ROOT .. "Relationships/PNC_Relationships.lua")
        T.load(ROOT .. "Persistence/PNC_Persistence.lua")

        PNC.Registry = {
            Data = {},
            DirtyByID = {},
            DirtyDomains = {},
        }
        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end
        function PNC.Registry.MarkDirty(record, domain)
            local id = tostring(record.id)
            if not PNC.Registry.DirtyByID[id] then
                record.recordRevision =
                    (tonumber(record.recordRevision) or 0) + 1
            end
            PNC.Registry.DirtyByID[id] = true
            PNC.Registry.DirtyDomains[id] =
                PNC.Registry.DirtyDomains[id] or {}
            PNC.Registry.DirtyDomains[id][domain] = true
            return true
        end

        T.load(SERVER .. "Player/PNC_PlayerCharacterDebug.lua")
        T.load(SERVER .. "Player/PNC_PlayerCharacterService.lua")
        T.load(SERVER .. "Social/PNC_SocialProfileDebug.lua")
        T.load(SERVER .. "Social/PNC_SocialProfileService.lua")
        T.load(SERVER .. "Social/PNC_ConductService.lua")
        T.load(SERVER .. "Social/PNC_RelationshipService.lua")
        T.load(SERVER .. "Social/PNC_SocialEventDebug.lua")
        T.load(SERVER .. "Social/PNC_SocialEventService.lua")

        local Constants = PNC.SocialProfileConstants
        local Types = PNC.SocialProfileTypes
        local Profiles = PNC.SocialProfiles
        local Math = PNC.SocialProfileMath

        -- Pure defaults, enums, numeric repair, and deterministic generation.
        local playerDefaults = Types.NewPlayerSocialProfile()
        T.equal(playerDefaults.orientation, "straight",
            "player default orientation")
        T.equal(playerDefaults.foodPreference, "neutral",
            "player default food")
        T.equal(playerDefaults.romanceStyle, "neutral",
            "player default romance")
        T.equal(playerDefaults.jealousyStyle, "normal",
            "player default jealousy")
        T.equal(playerDefaults.socialStyle, "neutral",
            "player default social")
        T.equal(playerDefaults.schemaVersion, 1,
            "player profile schema")

        for _, orientation in ipairs({ "straight", "gay", "bisexual" }) do
            T.equal(Types.NormalizePlayerSocialProfile({
                orientation = orientation,
            }).orientation, orientation, orientation .. " enum")
        end
        T.equal(Types.NormalizePlayerSocialProfile({
            orientation = "future",
        }).orientation, "straight", "invalid orientation")
        T.equal(Types.NormalizePlayerSocialProfile({
            foodPreference = "spicy",
            romanceStyle = "reserved",
            jealousyStyle = "unpossessive",
            socialStyle = "withdrawn",
        }).foodPreference, "spicy", "food enum")
        T.equal(Types.NormalizePlayerSocialProfile({
            romanceStyle = "reserved",
        }).romanceStyle, "reserved", "romance enum")
        T.equal(Types.NormalizePlayerSocialProfile({
            jealousyStyle = "unpossessive",
        }).jealousyStyle, "unpossessive", "jealousy enum")
        T.equal(Types.NormalizePlayerSocialProfile({
            socialStyle = "withdrawn",
        }).socialStyle, "withdrawn", "social enum")

        local repaired = Types.NormalizeNPCPersonality({
            compassion = -4,
            sociability = 4,
            forgiveness = 0 / 0,
            bravery = math.huge,
            materialism = -math.huge,
            aggression = 0.25,
            loyalty = 0.75,
            orientation = "invalid",
        }, 101, "General")
        T.equal(repaired.compassion, 0, "unit lower clamp")
        T.equal(repaired.sociability, 1, "unit upper clamp")
        T.truthy(repaired.forgiveness >= 0
            and repaired.forgiveness <= 1, "NaN repaired")
        T.truthy(repaired.bravery >= 0 and repaired.bravery <= 1,
            "infinity repaired")
        T.truthy(repaired.materialism >= 0
            and repaired.materialism <= 1, "negative infinity repaired")
        T.truthy(Constants.VALID_ORIENTATIONS[repaired.orientation],
            "invalid NPC enum repaired")

        local generatedA = Profiles.GenerateNPCProfile(3819401, "General")
        local generatedA2 = Profiles.GenerateNPCProfile(3819401, "General")
        local generatedB = Profiles.GenerateNPCProfile(3819402, "General")
        T.truthy(deepEqual(generatedA, generatedA2),
            "same seed deterministic")
        T.truthy(not deepEqual(generatedA, generatedB),
            "different seeds can differ")
        T.truthy(Constants.VALID_ORIENTATIONS[generatedA.orientation],
            "generated orientation valid")
        T.equal(
            Types.NormalizeNPCPersonality(generatedA, 999, "Doctor")
                .compassion,
            generatedA.compassion,
            "valid profile does not reroll"
        )
        local staleGenerated = deepCopy(generatedA)
        staleGenerated.generationVersion = 99
        local regenerated = Types.NormalizeNPCPersonality(
            staleGenerated, 3819401, "General")
        T.equal(regenerated.generationVersion,
            Constants.NPC_GENERATION_VERSION,
            "stale generated personality records current version")
        T.truthy(deepEqual(
            regenerated,
            Profiles.GenerateNPCProfile(3819401, "General")
        ), "stale generated personality regenerates from identity")
        local authoredPersonality = deepCopy(generatedA)
        authoredPersonality.generatedFromSeed = false
        authoredPersonality.generationVersion = 99
        local preservedAuthored = Types.NormalizeNPCPersonality(
            authoredPersonality, 999, "Doctor")
        T.equal(preservedAuthored.compassion, authoredPersonality.compassion,
            "authored personality is not regenerated")
        T.equal(preservedAuthored.generationVersion, 99,
            "authored personality version is preserved")
        local normalizedTwice = Types.NormalizeNPCPersonality(
            Types.NormalizeNPCPersonality(nil, 42, "Mechanic"),
            42,
            "Mechanic"
        )
        T.truthy(deepEqual(
            normalizedTwice,
            Types.NormalizeNPCPersonality(normalizedTwice, 42, "Mechanic")
        ), "NPC normalization idempotent")

        local general = Profiles.GenerateNPCProfile(222, "General")
        local doctor = Profiles.GenerateNPCProfile(222, "Doctor")
        local mechanic = Profiles.GenerateNPCProfile(222, "Mechanic")
        T.near(doctor.compassion - general.compassion, 0.10, 0.0001, "Doctor compassion modifier")
        T.near(doctor.aggression - general.aggression, -0.05, 0.0001, "Doctor aggression modifier")
        T.near(mechanic.materialism - general.materialism, 0.05, 0.0001, "Mechanic materialism modifier")
        local overridden = Profiles.GenerateNPCProfile(222, "Doctor", {
            orientation = "gay",
            compassion = 0.99,
            foodPreference = "bland",
            aggression = 9,
        })
        T.equal(overridden.orientation, "gay",
            "authored orientation override")
        T.equal(overridden.foodPreference, "bland",
            "authored food override")
        T.equal(overridden.compassion, 0.99,
            "authored numeric override")
        T.equal(overridden.aggression, 1,
            "authored override clamp")
        local badOverride = Profiles.GenerateNPCProfile(222, "General", {
            orientation = "invalid",
            compassion = 0 / 0,
        })
        T.truthy(Constants.VALID_ORIENTATIONS[badOverride.orientation],
            "invalid enum override ignored")
        T.truthy(badOverride.compassion == badOverride.compassion,
            "invalid numeric override ignored")

        -- NPC constructor/migration persistence and copy/revision safety.
        local authoredNPC = PNC.Types.NewRecord({
            id = "npc_authored_profile",
            displayName = "Authored",
            identitySeed = 555,
            archetypeID = "Doctor",
            social = {
                personalityOverrides = {
                    orientation = "gay",
                    compassion = 0.88,
                },
            },
        })
        T.equal(authoredNPC.social.schemaVersion, 4, "NPC social V4")
        T.equal(authoredNPC.social.personality.orientation, "gay",
            "constructor applies authored enum")
        T.equal(authoredNPC.social.personality.compassion, 0.88,
            "constructor applies authored number")
        local serialized = PNC.Persistence.SerializeRecord(authoredNPC)
        local loaded = PNC.Persistence.DeserializeRecord(serialized)
        T.truthy(deepEqual(
            authoredNPC.social.personality,
            loaded.social.personality
        ), "save/load does not reroll")
        local staleSocialPayload = deepCopy(serialized)
        staleSocialPayload.social.personality.generationVersion = 99
        local healedSocialNPC = PNC.Persistence.DeserializeRecord(staleSocialPayload)
        T.equal(healedSocialNPC.social.personality.generationVersion,
            Constants.NPC_GENERATION_VERSION,
            "deserialization heals stale personality generation")
        T.equal(healedSocialNPC.social.personality.orientation, "gay",
            "personality healing reapplies authored enum override")
        T.equal(healedSocialNPC.social.personality.compassion, 0.88,
            "personality healing reapplies authored numeric override")
        T.equal(serialized.schemaVersion, 16, "NPC schema V16")
        validatePersistedValue(serialized.social)

        local oldNPC = PNC.Persistence.DeserializeRecord({
            schemaVersion = 11,
            id = "npc_old_profile",
            tacticalClass = "neutral",
            identity = {
                seed = 700,
                archetypeID = "General",
                displayName = "Old NPC",
                isFemale = false,
                survivor = {},
            },
            social = {
                schemaVersion = 1,
                revision = 3,
                relationships = {},
                recentEventIDs = { "social:old" },
            },
        })
        T.equal(oldNPC, nil, "unsupported NPC schema resets instead of migrating")

        PNC.Registry.Data[authoredNPC.id] = authoredNPC
        local readNPC = Profiles.GetNPCProfile(authoredNPC.id)
        readNPC.compassion = 0
        T.equal(authoredNPC.social.personality.compassion, 0.88,
            "NPC read returns copy")
        local malformedNPC = PNC.Types.NewRecord({
            id = "npc_profile_repair",
            identitySeed = 808,
        })
        PNC.Registry.Data[malformedNPC.id] = malformedNPC
        malformedNPC.social.personality = nil
        local beforePresence = malformedNPC.presenceRevision
        local beforeRecordRevision = malformedNPC.recordRevision
        local beforeSocialRevision = malformedNPC.social.revision
        Profiles.EnsureNPCProfile(malformedNPC)
        T.equal(malformedNPC.presenceRevision, beforePresence,
            "NPC profile repair leaves presence revision")
        T.equal(malformedNPC.recordRevision, beforeRecordRevision + 1,
            "NPC profile repair record revision")
        T.equal(malformedNPC.social.revision,
            beforeSocialRevision + 1, "NPC profile repair social revision")

        -- Unsupported player-registry versions reset instead of running migrations.
        PNC.PlayerCharacters.Load()
        local historical = PNC.PlayerCharacters.GetRegistryRecord(
            "char_historical"
        )
        T.equal(PNC.PlayerCharacters.GetRegistrySnapshot().schemaVersion, 6,
            "player registry reset version")
        T.equal(historical, nil, "unsupported historical identity was restored")
        local normalizedRegistry = PNC.PlayerCharacterTypes.NormalizeRegistry(
            PNC.PlayerCharacters.GetRegistrySnapshot()
        )
        T.truthy(deepEqual(
            normalizedRegistry,
            PNC.PlayerCharacterTypes.NormalizeRegistry(normalizedRegistry)
        ), "player reset state is idempotent")

        -- Authoritative player resolution, revision idempotence, and UUID isolation.
        local uuidIndex = 0
        PNC.PlayerCharacters.UUIDGenerator = function()
            uuidIndex = uuidIndex + 1
            return "char_profile_" .. tostring(uuidIndex)
        end
        local player = makePlayer("Patrick", {
            "pnc:pnc_gay",
            "pnc:pnc_spicelover",
            "pnc:pnc_reserved",
            "pnc:pnc_jealous",
            "pnc:pnc_friendly",
        })
        local profile = Profiles.ResolvePlayerProfile(player, 20)
        local playerUUID = PNC.PlayerCharacters.GetCharacterUUID(player)
        T.equal(profile.orientation, "gay", "live Gay trait")
        T.equal(profile.foodPreference, "spicy", "live Spice trait")
        T.equal(profile.romanceStyle, "reserved", "live Reserved trait")
        T.equal(profile.jealousyStyle, "jealous", "live Jealous trait")
        T.equal(profile.socialStyle, "friendly", "live Friendly trait")
        T.equal(profile.sourceTraits.PNC_Gay, true,
            "canonical primitive source trait")
        validatePersistedValue(profile)

        local recordBefore = PNC.PlayerCharacters.GetRegistryRecord(playerUUID)
        local registryBefore =
            PNC.PlayerCharacters.GetRegistrySnapshot().revision
        local repeated, repeatReason =
            Profiles.ResolvePlayerProfile(player, 21)
        local recordRepeated =
            PNC.PlayerCharacters.GetRegistryRecord(playerUUID)
        T.equal(repeatReason, "unchanged", "same survivor profile reused")
        T.equal(recordRepeated.revision, recordBefore.revision,
            "repeat character revision unchanged")
        T.equal(recordRepeated.socialProfile.revision,
            recordBefore.socialProfile.revision,
            "repeat profile revision unchanged")
        T.equal(PNC.PlayerCharacters.GetRegistrySnapshot().revision,
            registryBefore, "repeat registry revision unchanged")

        player.selected = { "pnc:pnc_bisexual", "pnc:pnc_withdrawn" }
        local changed = Profiles.RefreshPlayerProfile(player, 22)
        local recordChanged =
            PNC.PlayerCharacters.GetRegistryRecord(playerUUID)
        T.equal(changed.orientation, "bisexual",
            "changed trait orientation")
        T.equal(changed.socialStyle, "withdrawn",
            "changed trait social style")
        T.equal(recordChanged.socialProfile.revision,
            recordBefore.socialProfile.revision + 1,
            "exactly one profile revision")
        T.equal(recordChanged.revision, recordBefore.revision + 1,
            "exactly one character revision")
        T.equal(PNC.PlayerCharacters.GetRegistrySnapshot().revision,
            registryBefore + 1, "exactly one registry revision")

        local playerRead = Profiles.GetPlayerProfile(playerUUID)
        playerRead.orientation = "gay"
        T.equal(Profiles.GetPlayerProfile(playerUUID).orientation,
            "bisexual", "player read returns copy")
        local oldProfileSnapshot = Profiles.GetPlayerProfile(playerUUID)
        PNC.PlayerCharacters.MarkDead(player, 23, "test")
        local successor = makePlayer(
            "Patrick",
            { "pnc:pnc_gay", "pnc:pnc_friendly" },
            {}
        )
        local successorProfile = Profiles.ResolvePlayerProfile(successor, 24)
        local successorUUID =
            PNC.PlayerCharacters.GetCharacterUUID(successor)
        T.truthy(successorUUID ~= playerUUID,
            "new survivor receives new UUID")
        T.equal(successorProfile.orientation, "gay",
            "new survivor resolves own profile")
        T.equal(successorProfile.socialStyle, "friendly",
            "new survivor does not inherit")
        T.truthy(deepEqual(
            Profiles.GetPlayerProfile(playerUUID),
            oldProfileSnapshot
        ), "dead character profile unchanged")

        -- Pure event modifiers: bounded, observer-only, and non-mutating.
        local treatedDefinition = PNC.SocialEventDefinitions.treated_wound
        local abandonedDefinition =
            PNC.SocialEventDefinitions.abandoned_in_combat
        local treatedCopy = PNC.Core.DeepCopy(treatedDefinition)
        local highCompassion = Profiles.GenerateNPCProfile(1, "General", {
            compassion = 1,
            socialStyle = "neutral",
        })
        local lowCompassion = Profiles.GenerateNPCProfile(1, "General", {
            compassion = 0,
            socialStyle = "neutral",
        })
        local profileCopy = PNC.Core.DeepCopy(highCompassion)
        local highTreatment = Math.ModifySocialEvent(
            highCompassion,
            treatedDefinition,
            { type = "treated_wound" },
            treatedDefinition.targetMemory
        )
        local lowTreatment = Math.ModifySocialEvent(
            lowCompassion,
            treatedDefinition,
            { type = "treated_wound" },
            treatedDefinition.targetMemory
        )
        T.truthy(highTreatment.approvalEffect
            > lowTreatment.approvalEffect,
            "compassion changes treatment interpretation")
        T.truthy(highTreatment.moraleEffect
            >= lowTreatment.moraleEffect,
            "compassion changes treatment morale")
        T.truthy(deepEqual(treatedDefinition, treatedCopy),
            "modifier does not mutate definition")
        T.truthy(deepEqual(highCompassion, profileCopy),
            "modifier does not mutate profile")

        local loyal = Profiles.GenerateNPCProfile(2, "General", {
            loyalty = 1,
            forgiveness = 0.5,
        })
        local disloyal = Profiles.GenerateNPCProfile(2, "General", {
            loyalty = 0,
            forgiveness = 0.5,
        })
        local forgiving = Profiles.GenerateNPCProfile(2, "General", {
            loyalty = 0.5,
            forgiveness = 1,
        })
        local unforgiving = Profiles.GenerateNPCProfile(2, "General", {
            loyalty = 0.5,
            forgiveness = 0,
        })
        local loyalAbandon = Math.ModifySocialEvent(
            loyal,
            abandonedDefinition,
            { type = "abandoned_in_combat" },
            abandonedDefinition.targetMemory
        )
        local disloyalAbandon = Math.ModifySocialEvent(
            disloyal,
            abandonedDefinition,
            { type = "abandoned_in_combat" },
            abandonedDefinition.targetMemory
        )
        local forgivingAbandon = Math.ModifySocialEvent(
            forgiving,
            abandonedDefinition,
            { type = "abandoned_in_combat" },
            abandonedDefinition.targetMemory
        )
        local unforgivingAbandon = Math.ModifySocialEvent(
            unforgiving,
            abandonedDefinition,
            { type = "abandoned_in_combat" },
            abandonedDefinition.targetMemory
        )
        T.truthy(loyalAbandon.approvalEffect
            < disloyalAbandon.approvalEffect,
            "loyalty strengthens abandonment")
        T.truthy(forgivingAbandon.approvalEffect
            > unforgivingAbandon.approvalEffect,
            "forgiveness softens abandonment")

        local friendly = Profiles.GenerateNPCProfile(3, "General", {
            compassion = 0.5,
            socialStyle = "friendly",
        })
        local withdrawn = Profiles.GenerateNPCProfile(3, "General", {
            compassion = 0.5,
            socialStyle = "withdrawn",
        })
        local friendlyEffects = Math.ModifySocialEvent(
            friendly,
            treatedDefinition,
            { type = "treated_wound" },
            treatedDefinition.targetMemory
        )
        local withdrawnEffects = Math.ModifySocialEvent(
            withdrawn,
            treatedDefinition,
            { type = "treated_wound" },
            treatedDefinition.targetMemory
        )
        T.truthy(friendlyEffects.familiarityGain
            > withdrawnEffects.familiarityGain,
            "social style familiarity")
        local negativeFamiliarity = Math.ModifySocialEvent(
            withdrawn,
            abandonedDefinition,
            { type = "abandoned_in_combat" },
            { familiarityGain = -20 }
        )
        T.equal(negativeFamiliarity.familiarityGain, 0,
            "negative familiarity clamped")
        local clamped = Math.ModifySocialEvent(
            friendly,
            treatedDefinition,
            { type = "treated_wound" },
            {
                approvalEffect = 1000,
                respectEffect = -1000,
                moraleEffect = 1000,
                familiarityGain = 1000,
            }
        )
        T.equal(clamped.approvalEffect, 100,
            "modified approval clamp")
        T.equal(clamped.respectEffect, -100,
            "modified respect clamp")
        T.equal(clamped.moraleEffect, 100,
            "modified morale clamp")
        T.equal(clamped.familiarityGain, 100,
            "modified familiarity clamp")

        local straightObserver = PNC.Core.DeepCopy(friendly)
        local gayObserver = PNC.Core.DeepCopy(friendly)
        local straightEffects
        local gayEffects
        straightObserver.orientation = "straight"
        gayObserver.orientation = "gay"
        straightEffects = Math.ModifySocialEvent(
            straightObserver,
            treatedDefinition,
            { type = "treated_wound" },
            treatedDefinition.targetMemory
        )
        gayEffects = Math.ModifySocialEvent(
            gayObserver,
            treatedDefinition,
            { type = "treated_wound" },
            treatedDefinition.targetMemory
        )
        T.truthy(
            deepEqual(straightEffects, gayEffects),
            "orientation has no event effect"
        )

        -- Integrated event creation uses only the observer profile and preserves old
        -- memories while retaining Phase 2 dedupe/cooldown behavior.
        local observer = PNC.Types.NewRecord({
            id = "npc_profile_observer",
            displayName = "Observer",
            identitySeed = 900,
            social = { personality = highCompassion },
        })
        PNC.Registry.Data[observer.id] = observer
        local observerKey = PNC.EntityRef.ForNPC(observer.id)
        local actorKey = PNC.EntityRef.ForPlayerIdentity(
            "Patrick",
            successorUUID
        )
        local event = {
            id = "social:profile:treatment:1",
            type = "treated_wound",
            actorKey = actorKey,
            targetKey = observerKey,
            occurredAt = 30,
            sourceSystem = "health",
            context = {},
        }
        local eventResult = PNC.SocialEvents.Emit(event)
        T.truthy(eventResult.ok, "profile-modified event accepted")
        local relationship = PNC.Relationships.Get(observer.id, actorKey)
        local originalMemoryEffect =
            relationship.memories[1].approvalEffect
        T.equal(originalMemoryEffect, highTreatment.approvalEffect,
            "observer profile modifies new memory")
        local objectiveConduct = PNC.Conduct.GetForEntity(actorKey)
        local objectiveEvidence =
            objectiveConduct.evidence[#objectiveConduct.evidence]
        T.equal(objectiveEvidence.effects.compassion, 2,
            "personality does not modify conduct compassion")
        T.equal(objectiveEvidence.effects.generosity, 1,
            "personality does not modify conduct generosity")
        T.equal(PNC.SocialEvents.Emit(event).reason, "duplicate_event",
            "profile event deduplication")
        local cooldownEvent = PNC.Core.DeepCopy(event)
        cooldownEvent.id = "social:profile:treatment:2"
        cooldownEvent.occurredAt = 31
        T.equal(PNC.SocialEvents.Emit(cooldownEvent).reason,
            "cooldown_active", "profile event cooldown")
        observer.social.personality.compassion = 0
        relationship = PNC.Relationships.Get(observer.id, actorKey)
        T.equal(relationship.memories[1].approvalEffect,
            originalMemoryEffect, "existing memory not rewritten")
        validatePersistedValue(PNC.Persistence.SerializeRecord(observer).social)
    end)

    T.test("social_traits", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local CLIENT_ROOT =
            T.path("ProjectHoomans", "client", "PNC/")
        local function validatePersistedValue(value, seen)
            local valueType = type(value)
            local key
            local item
            if valueType == "nil"
                or valueType == "string"
                or valueType == "number"
                or valueType == "boolean"
            then
                return
            end
            if valueType ~= "table" or getmetatable(value) ~= nil then
                error("unsafe social trait profile value: " .. valueType)
            end
            seen = seen or {}
            if seen[value] then error("profile cycle") end
            seen[value] = true
            for key, item in pairs(value) do
                validatePersistedValue(key, seen)
                validatePersistedValue(item, seen)
            end
            seen[value] = nil
        end

        local engineTraits = {}
        local engineDefinitions = {}
        local gameBootCallbacks = {}

        getText = function(key) return "Localized " .. tostring(key) end

        Events = {
            OnGameBoot = {
                Add = function(callback)
                    gameBootCallbacks[#gameBootCallbacks + 1] = callback
                end,
            },
        }

        ResourceLocation = {
            of = function(value)
                return string.lower(tostring(value))
            end,
        }

        CharacterTrait = {
            get = function(location)
                return engineTraits[location]
            end,
            register = function(resource)
                resource = string.lower(tostring(resource))
                local trait = engineTraits[resource]
                if not trait then
                    trait = {
                        resource = resource,
                        getName = function(self)
                            return string.match(self.resource, ":(.+)$")
                        end,
                        toString = function(self)
                            return self.resource
                        end,
                    }
                    engineTraits[resource] = trait
                end
                return trait
            end,
        }

        CharacterTraitDefinition = {
            getCharacterTraitDefinition = function(trait)
                return engineDefinitions[trait]
            end,
            addCharacterTraitDefinition = function(
                trait,
                uiName,
                cost,
                uiDescription,
                isProfession,
                disabledInMP
            )
                local definition = {
                    trait = trait,
                    uiName = getText and getText(uiName) or uiName,
                    cost = cost,
                    uiDescription = getText and getText(uiDescription) or uiDescription,
                    isProfession = isProfession,
                    disabledInMP = disabledInMP,
                    exclusions = {},
                    getLabel = function(self)
                        return self.uiName
                    end,
                    getDescription = function(self)
                        return self.uiDescription
                    end,
                    getCost = function(self)
                        return self.cost
                    end,
                    getType = function(self)
                        return self.trait
                    end,
                    isFree = function(self)
                        return self.isProfession
                    end,
                }
                engineDefinitions[trait] = definition
                return definition
            end,
            setMutualExclusive = function(left, right)
                engineDefinitions[left].exclusions[right] = true
                engineDefinitions[right].exclusions[left] = true
            end,
        }

        T.load(T.path("PsychopatzCore", "shared", "PsychopatzCore/Traits/PsychopatzTraitRegistry.lua"))
        PNC = {}
        T.load(ROOT .. "Identity/PNC_Identity.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileConstants.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileGenerator.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileTypes.lua")
        T.load(ROOT .. "Relationships/PNC_SocialTraits.lua")
        T.load(ROOT .. "Relationships/PNC_SocialProfileMath.lua")

        local Constants = PNC.SocialProfileConstants
        local Traits = PNC.SocialTraits
        local Math = PNC.SocialProfileMath
        local TraitIds = Constants.TRAIT_IDS
        local nativeEnglishCatalog = T.read(
            "ProjectHoomans", "common_mod",
            "media/lua/shared/Translate/EN/UI.json"
        )

        -- Registration, point values, and engine-level exclusions.
        T.truthy(Traits.Registered, "traits registered")
        T.equal(#gameBootCallbacks, 1, "game boot registration fallback")
        T.equal(#Traits.GetDefinitions(), 11, "eleven trait definitions")
        for _, spec in ipairs(Constants.TRAIT_DEFINITIONS) do
            local trait = Traits.EngineTraits[spec.id]
            local definition = engineDefinitions[trait]
            T.truthy(trait ~= nil, spec.id .. " engine trait")
            T.truthy(definition ~= nil, spec.id .. " engine definition")
            T.equal(definition.uiName, "Localized " .. spec.uiName,
                spec.id .. " label resolved once by engine")
            T.equal(definition.uiDescription, "Localized " .. spec.uiDescription,
                spec.id .. " description resolved once by engine")
            T.truthy(string.find(
                nativeEnglishCatalog, '"' .. spec.uiName .. '"', 1, true
            ) ~= nil, spec.id .. " has native translated name")
            T.truthy(string.find(
                nativeEnglishCatalog, '"' .. spec.uiDescription .. '"', 1, true
            ) ~= nil, spec.id .. " has native translated description")
            T.equal(definition.cost, spec.cost, spec.id .. " cost")
            T.equal(definition.isProfession, false,
                spec.id .. " normal trait")
            T.equal(definition.disabledInMP, false,
                spec.id .. " multiplayer enabled")
        end
        T.equal(Traits.GetDefinition(TraitIds.FRIENDLY).cost, 2,
            "Friendly costs two points")
        T.equal(Traits.GetDefinition(TraitIds.WITHDRAWN).cost, -2,
            "Withdrawn grants two points")
        for _, group in ipairs(Constants.EXCLUSION_GROUPS) do
            local left = Traits.EngineTraits[group[1]]
            local right = Traits.EngineTraits[group[2]]
            T.truthy(engineDefinitions[left].exclusions[right],
                group[1] .. " excludes " .. group[2])
            T.truthy(engineDefinitions[right].exclusions[left],
                group[2] .. " excludes " .. group[1])
        end
        local definitionCount = 0
        for _, _ in pairs(engineDefinitions) do
            definitionCount = definitionCount + 1
        end
        Traits.Register()
        gameBootCallbacks[1]()
        local repeatCount = 0
        for _, _ in pairs(engineDefinitions) do repeatCount = repeatCount + 1 end
        T.equal(repeatCount, definitionCount, "registration idempotent")

        -- Starting relationships are independent two-point traits backed by the same
        -- Core registry, allowing any combination of family, lover, and friend.
        T.load(ROOT .. "Traits/PNC_StartingCompanionTraits.lua")
        local StartingTraits = PNC.StartingCompanionTraits
        T.equal(#StartingTraits.DEFINITIONS, 6, "six starting companion traits")
        T.equal(#StartingTraits.EXCLUSIONS, 0,
            "starting companion traits are not mutually exclusive")
        local englishCatalog = T.read(
            "ProjectHoomans", "common_mod",
            "media/translation/EN/Character/Character.json"
        )
        for _, spec in ipairs(StartingTraits.DEFINITIONS) do
            local trait = PsychopatzCore.Traits.EngineTraits[spec.id]
            local definition = engineDefinitions[trait]
            T.equal(definition.uiName, "Localized " .. spec.uiName,
                spec.id .. " label resolved once by engine")
            T.equal(definition.uiDescription, "Localized " .. spec.uiDescription,
                spec.id .. " description resolved once by engine")
            T.truthy(string.find(
                nativeEnglishCatalog, '"' .. spec.uiName .. '"', 1, true
            ) ~= nil, spec.id .. " has native translated name")
            T.truthy(string.find(
                nativeEnglishCatalog, '"' .. spec.uiDescription .. '"', 1, true
            ) ~= nil, spec.id .. " has native translated description")
            T.equal(engineDefinitions[trait].cost, 2,
                spec.id .. " costs two points")
            T.equal(engineDefinitions[trait].disabledInMP, false,
                spec.id .. " multiplayer enabled")
            T.truthy(string.find(
                englishCatalog, '"' .. spec.uiName .. '"', 1, true
            ) ~= nil, spec.id .. " has translated name")
            T.truthy(string.find(
                englishCatalog, '"' .. spec.uiDescription .. '"', 1, true
            ) ~= nil, spec.id .. " has translated description")
        end
        local marriedSpec = StartingTraits.GetDefinition(StartingTraits.IDS.IS_MARRIED)
        T.truthy(StartingTraits.ResolveCompanionFemale(
            marriedSpec, true, "gay", false
        ), "gay female survivor receives female lover")
        T.equal(StartingTraits.ResolveCompanionFemale(
            marriedSpec, false, "straight", false
        ), true, "straight male survivor receives female lover")
        T.equal(StartingTraits.ResolveCompanionFemale(
            marriedSpec, false, "bisexual", false
        ), false, "bisexual lover follows deterministic roll")

        -- The vanilla trait lists exclude cost-zero definitions. The
        -- client adapter keeps the standard screen and adds only PNC's eight
        -- zero-point definitions to its normal positive-trait list.
        local populateCalls = 0
        local list = {
            items = {},
            addUniqueItem = function(self, label, item, description)
                local itemIndex
                for itemIndex = 1, #self.items do
                    if self.items[itemIndex].item == item then
                        return self.items[itemIndex]
                    end
                end
                self.items[#self.items + 1] = {
                    label = label,
                    item = item,
                    description = description,
                }
                return self.items[#self.items]
            end,
        }
        CharacterCreationProfession = {
            populateTraitList = function(_, target)
                populateCalls = populateCalls + 1
                target.items = {}
            end,
            repopulateTraitLists = function(self)
                self.repopulateCalls = (self.repopulateCalls or 0) + 1
            end,
            isTraitEnabled = function()
                return true
            end,
            isTraitExcluded = function()
                return false
            end,
        }
        package.preload["OptionScreens/CharacterCreationProfession"] =
            function()
                return CharacterCreationProfession
            end
        T.load(T.path("PsychopatzCore", "client", "PsychopatzCore/Traits/PsychopatzTraitCharacterCreation.lua"))
        T.load(
            CLIENT_ROOT
                .. "Patches/PNC_SocialTraitCharacterCreationPatch.lua"
        )
        local screen = setmetatable(
            {},
            { __index = CharacterCreationProfession }
        )
        screen:populateTraitList(list)
        T.equal(populateCalls, 1, "vanilla population preserved")
        T.equal(#list.items, 8, "all zero-point traits visible")
        for _, entry in ipairs(list.items) do
            T.equal(entry.item:getCost(), 0,
                "UI adapter adds zero-cost traits only")
        end
        T.load(
            CLIENT_ROOT
                .. "Patches/PNC_SocialTraitCharacterCreationPatch.lua"
        )
        screen:populateTraitList(list)
        T.equal(populateCalls, 2, "UI adapter idempotent")
        T.equal(#list.items, 8, "UI adapter avoids duplicates")

        -- Project Hoomans consumes the provider-neutral Core seam. The adapter reads
        -- the actual selected list and normal/co-op screens inherit the same wrapper.
        screen.listboxTraitSelected = {
            items = {
                { item = engineDefinitions[PsychopatzCore.Traits.EngineTraits[
                    StartingTraits.IDS.BROTHER
                ]] },
            },
        }
        screen:repopulateTraitLists()
        local adapter = PNC.StartingCompanionCharacterCreationAdapter
        local lastEvent = adapter.GetLastEvent()
        T.truthy(lastEvent, "starting companion adapter observed normal screen")
        T.equal(lastEvent.selectedCompanionTraitIDs[1], StartingTraits.IDS.BROTHER,
            "normal screen selected companion trait")

        local coopScreen = setmetatable({
            listboxTraitSelected = {
                items = {
                    { item = engineDefinitions[PsychopatzCore.Traits.EngineTraits[
                        StartingTraits.IDS.SISTER
                    ]] },
                },
            },
        }, { __index = CharacterCreationProfession })
        coopScreen:repopulateTraitLists()
        lastEvent = adapter.GetLastEvent()
        T.equal(lastEvent.screen, coopScreen,
            "co-op screen uses the same Core extension path")
        T.equal(lastEvent.selectedCompanionTraitIDs[1], StartingTraits.IDS.SISTER,
            "co-op selected companion trait")

        -- Default and each individual trait resolve to canonical primitive profile.
        local defaults = Traits.ResolveTraits({})
        T.equal(defaults.orientation, "straight", "default orientation")
        T.equal(defaults.foodPreference, "neutral", "default food")
        T.equal(defaults.romanceStyle, "neutral", "default romance")
        T.equal(defaults.jealousyStyle, "normal", "default jealousy")
        T.equal(defaults.socialStyle, "neutral", "default social")

        T.equal(Traits.ResolveTraits({ [TraitIds.GAY] = true }).orientation,
            "gay", "Gay resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.BISEXUAL] = true }).orientation,
            "bisexual", "Bisexual resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.BLAND_PALATE] = true })
            .foodPreference, "bland", "Bland Palate resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.SPICE_LOVER] = true })
            .foodPreference, "spicy", "Spice Lover resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.FLIRTY] = true })
            .romanceStyle, "flirty", "Flirty resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.RESERVED] = true })
            .romanceStyle, "reserved", "Reserved resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.JEALOUS] = true })
            .jealousyStyle, "jealous", "Jealous resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.UNPOSSESSIVE] = true })
            .jealousyStyle, "unpossessive", "Unpossessive resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.FRIENDLY] = true })
            .socialStyle, "friendly", "Friendly resolution")
        T.equal(Traits.ResolveTraits({ [TraitIds.WITHDRAWN] = true })
            .socialStyle, "withdrawn", "Withdrawn resolution")

        local conflictProfile, conflicts = Traits.ResolveTraits({
            [TraitIds.GAY] = true,
            [TraitIds.BISEXUAL] = true,
            [TraitIds.BLAND_PALATE] = true,
            [TraitIds.SPICE_LOVER] = true,
            [TraitIds.FLIRTY] = true,
            [TraitIds.RESERVED] = true,
            [TraitIds.JEALOUS] = true,
            [TraitIds.UNPOSSESSIVE] = true,
            [TraitIds.FRIENDLY] = true,
            [TraitIds.WITHDRAWN] = true,
        })
        T.equal(conflictProfile.orientation, "bisexual",
            "orientation precedence")
        T.equal(conflictProfile.foodPreference, "spicy",
            "food precedence")
        T.equal(conflictProfile.romanceStyle, "reserved",
            "romance precedence")
        T.equal(conflictProfile.jealousyStyle, "jealous",
            "jealousy precedence")
        T.equal(conflictProfile.socialStyle, "friendly",
            "social precedence")
        T.equal(#conflicts, 5, "all conflicts reported")
        T.equal(conflictProfile.sourceTraits[TraitIds.GAY], nil,
            "discarded contradiction not persisted")

        local mixed = Traits.ResolveTraits({
            "pnc:pnc_gay",
            "pnc_spicelover",
            "PNC_Reserved",
            "PNC_Unpossessive",
            "PNC_Friendly",
        })
        T.equal(mixed.orientation, "gay", "resource alias accepted")
        T.equal(mixed.foodPreference, "spicy",
            "separate groups coexist")
        T.equal(mixed.romanceStyle, "reserved",
            "separate romance group")
        T.equal(mixed.jealousyStyle, "unpossessive",
            "separate jealousy group")
        T.equal(mixed.socialStyle, "friendly",
            "separate social group")
        validatePersistedValue(mixed)

        -- Orientation compatibility is pure and requires both sides for mutual use.
        local straight = { orientation = "straight" }
        local gay = { orientation = "gay" }
        local bisexual = { orientation = "bisexual" }
        T.truthy(Math.IsGenderCompatible(straight, "male", "female"),
            "straight other gender")
        T.equal(Math.IsGenderCompatible(straight, "male", "male"),
            false, "straight same gender")
        T.truthy(Math.IsGenderCompatible(gay, "female", "female"),
            "gay same gender")
        T.equal(Math.IsGenderCompatible(gay, "female", "male"),
            false, "gay other gender")
        T.truthy(Math.IsGenderCompatible(bisexual, "male", "male"),
            "bisexual same gender")
        T.truthy(Math.IsGenderCompatible(bisexual, "male", "female"),
            "bisexual other gender")
        T.equal(Math.AreMutuallyOrientationCompatible(
            straight, "male", gay, "female"
        ), false, "mutual compatibility requires both")
        T.truthy(Math.AreMutuallyOrientationCompatible(
            bisexual, "male", bisexual, "female"
        ), "mutual bisexual compatibility")
        T.equal(Math.IsGenderCompatible(straight, "unknown", "female"),
            false, "invalid gender safe")
    end)

    T.test("unified_authority_social_events", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- This characterization deliberately does not load any Project Hoomans
        -- SocialFlavorDefinitions_* shard.  The migrated families must still select
        -- a semantic ResponsePlan and selected wording when the old prose registry is
        -- absent.  Generic PsychopatzCore compatibility remains a separate boundary.
        PNC = { ConvoEngine = {} }
        PNC.ConvoEngine = PNC.ConvoEngine or {}
        local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        require("tests.dialogue_test_loader").loadAll()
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
        local Authority = PNC.ConvoEngine.RealizationAuthority

        T.falsy(PNC.SocialFlavorDefinitions,
            "semantic selection does not require first-party Flavor definitions")

        local function fact(eventRef, values)
            values = values or {}
            values.eventRef = eventRef
            values.authoritative = true
            values.disclosure = "player"
            return { [eventRef] = values }
        end

        local function resolve(eventType, eventID, context)
            context = context or {}
            context.eventType = eventType
            context.eventRef = eventID
            context.eventID = eventID
            local result = Reactions.Resolve({
                eventType = eventType,
                eventID = eventID,
                npcID = "npc-social-event",
                act = "REACT",
                context = context,
            })
            T.truthy(result, eventType .. " selects a semantic realization")
            T.truthy(result.responsePlanID,
                eventType .. " carries a semantic response plan")
            T.truthy(result.realizationID,
                eventType .. " carries a semantic realization ID")
            T.truthy(result.fallback and result.fallback ~= "",
                eventType .. " carries selected wording")
            T.truthy(result.responsePlan,
                eventType .. " carries the selected ResponsePlan")
            T.falsy(string.find(result.fallback, "social.", 1, true),
                eventType .. " does not expose a legacy Flavor key")
            return result
        end

        local farewell = Authority.Resolve({
            poolID = "semantic.social.farewell.depart",
            responsePlanID = "semantic.social.farewell.depart",
            realizationFamily = "farewell",
            act = "FAREWELL",
            topic = "farewell",
            context = { socialRole = "friendly" },
            salt = "social-event-farewell",
        })
        T.truthy(farewell and farewell.fallback,
            "farewell selects through the semantic flow without legacy prose")

        local safety = resolve(
            "conversation_safety",
            "event:social:safety",
            {
                semanticEventFacts = fact("event:social:safety", {
                    summary = "danger is close",
                    location = "the east road",
                }),
                factRefs = { "event:social:safety" },
            }
        )
        T.equal(safety.realizationID, "semantic.conversation.safety.danger",
            "safety selects the semantic danger variant")

        local playerSpoke = resolve("player_spoke", "event:social:player", {
            socialRole = "colonist",
        })
        T.equal(playerSpoke.realizationFamily, "semantic.social.reaction",
            "player-spoke acknowledgement uses the semantic social pool")

        local witness = resolve(
            "zombie_kill_witnessed",
            "event:social:witness",
            {
                combatReactionRole = "witness",
                combatReactionStyle = "practical",
                combatReactionMood = "steady",
                combatPressure = "several",
                killerActorKind = "player",
                factRefs = { "event:social:witness" },
                semanticEventFacts = fact("event:social:witness", {
                    summary = "the player killed a zombie nearby",
                    happened = "the player killed a zombie nearby",
                    countBand = "several",
                    quantity = "5 zombies are still close enough to matter.",
                    health = "I'm okay.",
                    nextAction = "Clear the nearby zombies before we relax.",
                }),
            }
        )
        T.truthy(string.find(
            witness.realizationID,
            "semantic.combat.kill.witness.practical",
            1,
            true
        ), "witnessed kill selects the practical witness reaction family")
        T.equal(#(witness.offerIDs or {}), 4,
            "witnessed kill exposes the four grounded event follow-ups")

        local abandoned = resolve(
            "follower_abandoned_hostile_npc",
            "event:social:abandonment",
            {
                factRefs = { "event:social:abandonment" },
                semanticEventFacts = fact("event:social:abandonment", {
                    summary = "the follower was left behind during combat",
                    happened = "the follower was left behind during combat",
                    pursuer = "hostile NPC scout",
                    pursuerName = "hostile NPC scout",
                }),
            }
        )
        T.equal(#(abandoned.offerIDs or {}), 1,
            "abandonment exposes the grounded pursuer follow-up")
        for _, id in ipairs(abandoned.offerIDs or {}) do
            T.falsy(string.find(id, "health", 1, true),
                "abandonment does not expose an unsupported health follow-up")
        end

        local horde = resolve(
            "zombie_horde_detected",
            "event:social:horde",
            {
                factRefs = {
                    "event:social:horde",
                    "event:social:horde:location",
                    "event:social:horde:quantity",
                },
                semanticEventFacts = fact("event:social:horde", {
                    summary = "a zombie horde was detected",
                    location = "the north road",
                    countBand = "several",
                }),
            }
        )
        T.equal(horde.realizationID, "semantic.combat.horde.default",
            "legacy horde event uses the dedicated semantic horde authority")
        T.equal(#horde.offerIDs, 3,
            "horde exposes its bounded grounded follow-up set")

        local retreat = resolve(
            "zombie_stamina_retreat",
            "event:social:retreat",
            {
                factRefs = { "event:social:retreat" },
                semanticEventFacts = fact("event:social:retreat", {
                    summary = "the group retreated to recover stamina",
                }),
            }
        )
        T.equal(retreat.realizationID, "semantic.combat.reaction.retreat",
            "stamina retreat has a dedicated semantic realization")

        local leader = resolve(
            "witnessed_leader_death",
            "event:social:leader",
            {
                leaderGrief = "devoted",
                factRefs = {
                    "event:social:leader",
                    "event:social:leader:deceased",
                    "event:social:leader:next",
                },
                semanticEventFacts = fact("event:social:leader", {
                    summary = "the faction leader died",
                    deceasedName = "Mara",
                    nextAction = "follow Rook",
                }),
            }
        )
        T.equal(leader.realizationID, "semantic.leader_loss.reaction.devoted",
            "leader loss uses the semantic grief realization")
        T.equal(#leader.offerIDs, 3,
            "leader loss exposes its bounded grounded follow-up set")

        local stale = resolve(
            "follower_abandoned_hostile_npc",
            "event:social:stale",
            {
                factRefs = { "event:social:stale" },
                semanticEventFacts = {
                    ["event:social:other"] = {
                        eventRef = "event:social:other",
                        authoritative = true,
                        disclosure = "player",
                        pursuer = "wrong event",
                    },
                },
            }
        )
        T.equal(#stale.offerIDs, 0,
            "stale event facts do not expose unsupported follow-ups")
    end)

    T.test("world_knowledge_debug_model", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {}
        local Model = T.load("ProjectHoomans", "client",
            "PNC/UI/WorldKnowledge/PNC_WorldKnowledgeDebugModel.lua")
        local snapshot = {
            actorID = "alice",
            facts = {
                { factID = "fact-1", kind = "faction.status",
                    producer = "hoomans:faction", payload = { status = "destroyed" } },
            },
            actors = { { actorID = "alice", referenceCount = 1 } },
            actor = {
                actorID = "alice", known = true, references = {
                    { factID = "fact-1", provenance = "told", confidence = 0.8,
                        source = "conversation", acquisitionPath = "conversation" },
                },
            },
            context = {
                worldKnowledge = { candidates = {
                    { factID = "fact-1", kind = "faction.status", producer = "hoomans:faction",
                        provenance = "told", confidence = 0.8, score = 50 },
                } },
                npcGossip = { statements = { "I heard news." }, factRefs = { "fact-1" } },
            },
            explanation = {
                factID = "fact-1", provenance = "told", confidence = 0.8,
                acquisitionPath = "conversation", ranking = {},
            },
            trace = { { factID = "fact-1", fromActorID = "alice",
                toActorID = "bob", provenance = "told", reason = "opportunistic_share" } },
            consumerEvidence = {
                { factID = "fact-1", system = "PNC.Health.Kill",
                    role = "producer", status = "published", evidence = "fact_record" },
                { factID = "fact-1", system = "Core.ActorWorldKnowledge.BuildContext",
                    role = "relevance", status = "debug_preview_selected",
                    evidence = "inspector_context_preview" },
            },
        }

        local actorItems = Model.ActorItems(snapshot, {
            { id = "runtime-alice", coreActorID = "alice" },
        })
        T.equal(actorItems[1].actorID, "alice", "actor model row")
        T.equal(actorItems[1].referenceCount, 1, "snapshot references overlay roster")
        T.equal(Model.Rows(snapshot, "facts")[1].factID, "fact-1",
            "fact model row")
        T.equal(Model.Rows(snapshot, "knowledge")[1].reference.provenance, "told",
            "knowledge provenance model row")
        T.equal(Model.Rows(snapshot, "context")[1].candidate.factID, "fact-1",
            "candidate model row")
        T.equal(Model.Rows(snapshot, "why")[1].factID, "fact-1",
            "explanation model row")
        T.equal(Model.Rows(snapshot, "trace")[1].trace.toActorID, "bob",
            "propagation trace model row")
        T.equal(Model.Rows(snapshot, "consumers")[1].consumer.system,
            "PNC.Health.Kill", "consumer evidence model row")
        local detailRows = Model.DetailRows(snapshot, Model.Rows(snapshot, "facts")[1], "facts")
        local kindDetail
        for _, detail in ipairs(detailRows) do
            if detail.label == "Kind" then kindDetail = detail.value end
        end
        T.equal(kindDetail, "faction.status", "fact detail projection")
    end)

    T.test("world_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "PsychopatzCore", "common" },
        })

        PNC = { Registry = {}, Factions = {} }
        local Adapter = require "PNC/WorldKnowledge/PNC_WorldKnowledge"
        require "PNC/WorldKnowledge/PNC_WorldKnowledge_PZ"
        local WKG = Adapter.Core
        T.truthy(WKG, "Core WorldKnowledge loaded")
        WKG.Reset({ maxFacts = 8, maxRefs = 8 })
        Adapter.ResetWorldStateRuntime()

        local alice = { id = "npc:alice", coreActorID = "actor:alice", alive = true,
            name = "Alice", affiliation = { factionID = "faction:one" } }
        local bob = { id = "npc:bob", coreActorID = "actor:bob", alive = true,
            name = "Bob", affiliation = { factionID = "faction:one" } }
        PNC.Registry.Get = function(id)
            return tostring(id) == alice.id and alice or tostring(id) == bob.id and bob or nil
        end
        PNC.Factions.Get = function(id)
            return tostring(id) == "faction:one" and {
                id = "faction:one", name = "One", memberIDs = {
                    [alice.id] = true, [bob.id] = true,
                },
            } or nil
        end

        local pressure = Adapter.PublishZombiePressure(alice, 12, "follow", 10)
        T.truthy(pressure, "pressure fact")
        T.truthy(WKG.ActorKnowledge.Get(WKG.KnowledgeState, alice.coreActorID,
            pressure.factID), "experienced actor reference")
        local context = Adapter.BuildConversationContext(alice, { language = "EN" })
        T.equal(#context.npcGossip.statements, 1, "grounded statement")
        T.equal(context.npcGossip.factRefs[1], pressure.factID, "statement reference")

        local death = Adapter.PublishDeath(alice, { attackerKind = "player",
            attackerID = "player:one" }, "combat", 11)
        T.truthy(death, "death fact")
        T.equal(death.payload.cause, "player", "player cause attribution")
        T.truthy(death.payload.causeKnown, "player cause is authoritative")
        T.truthy(WKG.ActorKnowledge.Get(WKG.KnowledgeState, bob.coreActorID,
            death.factID), "faction dissemination")
        local explanation = Adapter.Explain(bob, death.factID, 12)
        T.truthy(explanation, "explainability")
        T.equal(explanation.provenance, "faction", "faction provenance")

        local zombieDeath = Adapter.PublishDeath(alice, {
            attackerKind = "zombie", attackerZombieID = "zombie:one",
        }, "combat", 12)
        T.equal(zombieDeath.payload.cause, "zombie", "zombie cause attribution")
        T.truthy(zombieDeath.payload.causeKnown, "zombie cause is authoritative")
        local hostileDeath = Adapter.PublishDeath(alice, {
            attackerKind = "foreign_npc", attackerID = "npc:hostile",
        }, "combat", 13)
        T.equal(hostileDeath.payload.cause, "hostile_npc",
            "hostile NPC cause attribution")
        T.truthy(hostileDeath.payload.causeKnown,
            "hostile NPC cause is authoritative")
        local unknownDeath = Adapter.PublishDeath(alice, {
            attackerKind = "environment", attackerID = "unknown",
        }, "combat", 14)
        T.equal(unknownDeath.payload.cause, "unknown",
            "unknown cause remains unknown")
        T.falsy(unknownDeath.payload.causeKnown,
            "unknown cause is not fabricated")

        local treatyKinds = {
            "war_declared", "peace_made", "truce_started",
            "alliance_formed", "alliance_broken",
        }
        for index, treatyKind in ipairs(treatyKinds) do
            local treaty = Adapter.PublishIncident(
                "faction:one", "faction:two", treatyKind,
                { incident = { id = "incident:" .. treatyKind, severity = 0.6 } },
                20 + index
            )
            T.truthy(treaty, treatyKind .. " fact")
            T.equal(treaty.payload.incidentType, treatyKind,
                treatyKind .. " fact kind")
        end
        local destroyed = Adapter.PublishFactionStatus(
            "faction:one", "destroyed", "members_lost", 30)
        T.truthy(destroyed, "faction destruction fact")
        T.equal(destroyed.payload.status, "destroyed",
            "faction destruction status")

        local publicFact = Adapter.Publish({
            producer = "hoomans:public", kind = "world.state",
            subject = { id = "world:bell", kind = "world_state" },
            eventID = "public:bell", retention = "historical", occurredAt = 31,
            observedAt = 31,
        })
        T.truthy(publicFact, "public fact")
        T.truthy(Adapter.AcquirePublicFact(bob, publicFact.factID, {
            authorized = true, source = "public_broadcast", acquisitionPath = "public",
            learnedAt = 31,
        }), "public acquisition")

        WKG.Reset({ maxFacts = 16, maxRefs = 8 })
        Adapter.ResetWorldStateRuntime()
        local firstState, firstFacts = Adapter.ObserveAuthoritativeWorldState({
            helicopter = function() return true, "pz_authority" end,
            power = function() return true, "pz_authority" end,
            water = function() return nil, "unverified_water" end,
            season = function() return "Summer", "climate_authority" end,
        }, { at = 20 })
        T.equal(firstState.helicopter.status, "on", "helicopter authority")
        T.equal(firstState.water.status, "unknown", "water remains unknown")
        T.equal(#firstFacts, 3, "known initial world states only")
        local _, repeatFacts = Adapter.ObserveAuthoritativeWorldState({
            helicopter = function() return true end,
            power = function() return true end,
            water = function() return nil end,
            season = function() return "Summer" end,
        }, { at = 21 })
        T.equal(#repeatFacts, 0, "same world state deduped")
        local changedState, changedFacts = Adapter.ObserveAuthoritativeWorldState({
            helicopter = function() return false, "pz_authority" end,
            power = function() return false, "pz_authority" end,
            water = function() return false, "pz_authority" end,
            season = function() return "Autumn", "climate_authority" end,
        }, { at = 22 })
        T.equal(changedState.power.status, "off", "power transition")
        T.equal(changedState.water.status, "off", "water transition")
        T.equal(#changedFacts, 4, "meaningful world transitions")

        WKG.Reset({ maxFacts = 16, maxRefs = 8 })
        Adapter.ResetWorldStateRuntime()
        local alicePressure = Adapter.PublishZombiePressure(alice, 12, "follow", 30)
        local aliceBefore = Adapter.BuildConversationContext(alice, { language = "EN" })
        local bobBefore = Adapter.BuildConversationContext(bob, { language = "EN" })
        T.equal(#aliceBefore.npcGossip.statements, 1, "Alice knows the pressure")
        T.equal(#bobBefore.npcGossip.statements, 0, "Bob has truthful no-news")
        local transferred = Adapter.PropagateConversation(alice, bob, {
            authorized = true, channel = "conversation", now = 31,
        })
        T.truthy(transferred and #transferred == 1, "opportunistic transfer")
        local bobAfter = Adapter.BuildConversationContext(bob, { language = "EN" })
        T.equal(#bobAfter.npcGossip.statements, 1, "Bob receives one grounded fact")
        T.equal(bobAfter.npcGossip.factRefs[1], alicePressure.factID,
            "Bob receives the same fact")
        local told = Adapter.Explain(bob, alicePressure.factID, 32)
        T.equal(told.provenance, "told", "propagation provenance")
        T.equal(told.sourceActorID, alice.coreActorID, "propagation source")

        -- The adopter owns only the ModData placement; Core still filters runtime
        -- observations and actor references by retention policy.
        local modData = {}
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            get = function(key) return modData[key] end,
        }
        WKG.Reset({ maxFacts = 8, maxRefs = 8 })
        local historical = Adapter.Publish({
            producer = "hoomans:faction", kind = "faction.status",
            subject = { id = "faction:one", kind = "faction" },
            eventID = "faction:one:active:40", retention = "historical",
            occurredAt = 40, observedAt = 40,
        })
        local runtime = Adapter.Publish({
            producer = "hoomans:zombie", kind = "zombie.pressure",
            subject = { id = "npc:alice", kind = "npc" },
            eventID = "runtime:40", retention = "ephemeral",
            occurredAt = 40, observedAt = 40,
        })
        T.truthy(historical and runtime, "persistence fixture facts")
        T.truthy(WKG.Acquire(alice.coreActorID, historical.factID, {
            authorized = true, provenance = "faction", confidence = 0.9,
            source = "faction", acquisitionPath = "faction", learnedAt = 40,
        }), "historical knowledge")
        T.truthy(WKG.Acquire(alice.coreActorID, runtime.factID, {
            authorized = true, provenance = "experienced", confidence = 0.9,
            source = "runtime", acquisitionPath = "runtime", learnedAt = 40,
        }), "runtime knowledge")
        T.truthy(Adapter.Save(), "Hoomans WKG save")
        T.falsy(modData["PsychopatzCore.WorldKnowledge"],
            "Core WorldKnowledge persists to ModStorage instead of ModData")
        T.falsy(modData["PNC.WorldKnowledge"],
            "Hoomans does not duplicate WorldKnowledge into a separate ModData key")
        WKG.Reset({ maxFacts = 8, maxRefs = 8 })
        T.truthy(Adapter.Load(), "Hoomans WKG load")
        T.truthy(WKG.Ledger.Get(WKG.LedgerState, historical.factID),
            "historical fact reload")
        T.truthy(WKG.ActorKnowledge.Get(WKG.KnowledgeState, alice.coreActorID,
            historical.factID), "historical actor reference reload")
        T.falsy(WKG.Ledger.Get(WKG.LedgerState, runtime.factID),
            "ephemeral fact does not reload")
        T.falsy(WKG.ActorKnowledge.Get(WKG.KnowledgeState, alice.coreActorID,
            runtime.factID), "ephemeral actor reference does not reload")

        print("pnc_world_knowledge_smoke: PASS")
    end)
end)

return T.finish("social_relationships.social_relationships_charlie")
