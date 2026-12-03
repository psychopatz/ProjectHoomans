-- Consolidated ProjectHoomans domain test suite: social_relationships/social_relationships_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("social_relationships.social_relationships_bravo", function()
    T.test("npc_foundation_social_adapter", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        local Core = require "PsychopatzCore/Actors/PsychopatzActors"
        local CoreSocial = PsychopatzCore.Social
        local Adapter = PNC.Persistence.CoreSocial

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local copy = {}
            for key, item in pairs(value) do
                copy[key] = deepCopy(item)
            end
            return copy
        end

        local function equalValue(left, right, seen)
            if type(left) ~= type(right) then return false end
            if type(left) ~= "table" then return left == right end
            if left == right then return true end
            seen = seen or {}
            seen[left] = seen[left] or {}
            if seen[left][right] then return true end
            seen[left][right] = true
            for key, value in pairs(left) do
                if not equalValue(value, right[key], seen) then return false end
            end
            for key in pairs(right) do
                if left[key] == nil then return false end
            end
            return true
        end

        local function prepareSourceRecord(id)
            local record = PNC.Types.NewRecord({
                id = id,
                displayName = "Parity Merchant",
                identitySeed = 731,
                archetypeID = "parity_merchant",
                uniqueDefinitionVersion = 1,
                tacticalClass = "neutral",
                x = 104.5,
                y = 208.25,
                z = 0,
                anchorX = 100,
                anchorY = 200,
                anchorZ = 0,
                equipment = { worn = {}, attached = {} },
            })
            local targetKey = "npc:p0b_friend"
            local relationship = PNC.RelationshipTypes.NewRelationship(targetKey)
            relationship.memories = {
                PNC.RelationshipTypes.NewMemory({
                    id = "memory:p0b:friend",
                    type = "trade_helped",
                    aboutKey = targetKey,
                    createdAt = 14,
                    lastEvaluatedAt = 14,
                    approvalEffect = 11,
                    respectEffect = 7,
                    strength = 1,
                    knowledgeSource = "experienced",
                }),
            }
            record.social.relationships[targetKey] = relationship
            record.social.revision = 3
            return record, targetKey
        end

        T.truthy(Adapter, "Core social adapter was not registered")
        local sourceRecord, targetKey = prepareSourceRecord("npc:p4:social")
        local originalSocial = deepCopy(sourceRecord.social)
        local projected, projectReason = Adapter.Project(sourceRecord, PsychopatzCore)
        T.truthy(projected, projectReason)
        local projMemories = CoreSocial.GetMemoriesForTarget(projected, targetKey)
        T.equal(projMemories[1].id,
            "memory:p0b:friend", "relationship memory projected")
        T.equal(projected.relationships[targetKey].memories, nil,
            "actor-level memoryBank omits embedded relationship.memories")
        T.equal(projected.relationships[targetKey].targetKey, targetKey,
            "relationship direction projected")
        T.equal(projected.revision, sourceRecord.social.revision,
            "social revision projected")
        T.truthy(projected.personality, "personality projected")
        T.truthy(equalValue(sourceRecord.social, originalSocial),
            "projection changed Hoomans source social state")

        local event = {
            targetKey = targetKey,
            eventID = "event:p4:authorized",
            type = "conversation_completed",
            approvalDelta = 6,
            respectDelta = 2,
            familiarityDelta = 5,
            createdAt = 88,
            authority = "server",
            authorized = true,
        }
        local approvalBeforeEvent = projected.relationships[targetKey].approval
        local applied, eventReason = Adapter.RecordAuthorizedEvent(projected,
            PsychopatzCore, event)
        T.truthy(applied, eventReason)
        T.equal(applied.relationships[targetKey].approval,
            approvalBeforeEvent + 6,
            "authorized approval delta")
        local appliedMemories = CoreSocial.GetMemoriesForTarget(applied, targetKey)
        T.equal(appliedMemories[#appliedMemories].id, event.eventID, "authorized event memory")

        local duplicate, duplicateReason = Adapter.RecordAuthorizedEvent(applied,
            PsychopatzCore, event)
        T.equal(duplicate, nil, "duplicate social event accepted")
        T.equal(duplicateReason, "duplicate_event", "duplicate social event reason")

        local unauthorized, unauthorizedReason = Adapter.RecordAuthorizedEvent(
            projected, PsychopatzCore, {
                targetKey = targetKey,
                eventID = "event:p4:client",
                authority = "client",
                authorized = false,
            })
        T.equal(unauthorized, nil, "unauthorized social event accepted")
        T.equal(unauthorizedReason, "server_authority_required",
            "unauthorized social event reason")

        local missing, missingReason = Adapter.Project({}, PsychopatzCore)
        T.equal(missing, nil, "missing social source accepted")
        T.equal(missingReason, "source_social_missing", "missing social reason")
    end)

    T.test("npc_knowledge_boundary", function()
        -- uses shared kernel T
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        PNC = { Core = {
            DeepCopy = function(value)
                if type(value) ~= "table" then return value end
                local output = {}
                for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
                return output
            end,
        } }

        T.load(SHARED .. "Needs/PNC_ConditionStats.lua")
        T.load(SHARED .. "Needs/PNC_PlayerNeedsModel.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeRegistry.lua")
        T.load(SHARED .. "Knowledge/PNC_KnowledgeBuiltins.lua")

        local highThirst = PNC.KnowledgeDescriptors.Get("trait.highthirst")
        local traitProvider = PNC.KnowledgeProviders.GetTruth(
            { vanillaTraits = { highthirst = true } }, highThirst
        )
        T.truthy(highThirst, "vanilla traits are independently registered as knowledge")
        T.equal(traitProvider, true, "trait provider returns the authoritative boolean")
        T.equal(PNC.KnowledgeProviders.GetTruth({ vanillaTraits = {} }, highThirst),
            false, "trait provider preserves a known negative")
        T.equal(PNC.KnowledgeDescriptors.Get("faction.identity").presentation.topicID,
            "faction", "faction disclosure is not coupled to name disclosure")

        local disclosureCalls = 0
        local commitCalls = 0
        local leaseToken = "lease:good"
        PNC.Registry = {
            Get = function(id)
                return id == "npc_one" and { id = id } or nil
            end,
        }
        PNC.PlayerContext = {
            Resolve = function(_, reason)
                return {
                    characterUUID = "character_one", bindingRevision = 2,
                }, reason
            end,
        }
        PNC.Conversation = { Authority = { Internal = {
            ValidateLease = function(_, _, token)
                return token == leaseToken, token == leaseToken and "validated" or "invalid_lease", {
                    token = token,
                }
            end,
        } } }
        PNC.PersistenceCoordinator = {
            Commit = function() commitCalls = commitCalls + 1; return true, "committed" end,
        }
        PNC.NPCKnowledge = {
            BuildPlayerSnapshotForPlayer = function(_, npcID)
                return { npcID = npcID, categories = {}, revision = 1 }
            end,
            DiscoverTopicForPlayer = function(_, npcID, topicID)
                disclosureCalls = disclosureCalls + 1
                return { npcID = npcID, topicID = topicID,
                    revealed = { "trait.highthirst" }, failures = {} }
            end,
        }

        T.load(SERVER .. "Knowledge/PNC_NPCKnowledgeAPI.lua")
        local API = PNC.NPCKnowledgeAPI
        T.truthy(API and PNC.API.Knowledge == API, "knowledge API is reusable and namespaced")

        local denied, deniedReason = API.DiscloseForPlayer({}, {
            npcID = "npc_one", topicID = "traits", requestID = "request:missing",
        })
        T.equal(denied, nil, "disclosure without a conversation token is rejected")
        T.equal(deniedReason, "conversation_token_required",
            "missing token has an explicit authorization reason")
        T.equal(disclosureCalls, 0, "unauthorized disclosure never evaluates NPC truth")

        local invalid, invalidReason = API.DiscloseForPlayer({}, {
            npcID = "npc_one", topicID = "traits", requestID = "request:bad",
            conversationToken = "lease:bad", origin = "conversation",
        })
        T.equal(invalid, nil, "invalid lease is rejected")
        T.equal(invalidReason, "invalid_lease", "invalid lease is diagnosable")
        T.equal(disclosureCalls, 0, "invalid lease never evaluates NPC truth")

        local accepted, acceptedReason = API.DiscloseForPlayer({}, {
            npcID = "npc_one", topicID = "traits", requestID = "request:good",
            conversationToken = leaseToken, origin = "llm_tool",
        })
        T.truthy(accepted and accepted.accepted == true,
            "authorized SP/MP-compatible disclosure is accepted")
        T.equal(acceptedReason, nil, "successful disclosure has no error reason")
        T.equal(disclosureCalls, 1, "authorized disclosure reaches the knowledge service")
        T.equal(commitCalls, 1, "authorized disclosure commits once")
        T.equal(accepted.snapshot.npcID, "npc_one", "disclosure returns a player snapshot")

        local topics = API.ListTopics()
        local foundTraits = false
        for _, topic in ipairs(topics) do
            if topic.topicID == "traits" then foundTraits = topic.disclosable end
        end
        T.truthy(foundTraits, "registered trait topic is exposed to adapters")
    end)

    T.test("npc_social_exchange", function()
        -- uses shared kernel T
        T.addPackagePaths()

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_EntityRef.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileGenerator.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileMath.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipProposalPolicy.lua"))

        local records = {}
        local startedThreads = {}
        local hearsayCalls = 0
        local hearsayShouldPropagate = false

        PNC.Core = {
            Now = function() return 0 end,
            ForEachPlayer = function(fn)
                fn({
                    isDead = function() return false end,
                    getX = function() return 10 end,
                    getY = function() return 10 end,
                })
            end,
        }

        PNC.Registry = {
            GetRecord = function(id) return records[tostring(id)] end,
        }

        PNC.SpatialIndex = {
            QueryNPCs = function()
                local out = {}
                for _, rec in pairs(records) do out[#out + 1] = rec end
                table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
                return out
            end,
        }

        PNC.SemanticDialogueBeats = {
            StartThread = function(plan)
                startedThreads[#startedThreads + 1] = plan
                return plan.threadID
            end,
        }

        PNC.SocialWitness = {
            PropagateHearsay = function()
                hearsayCalls = hearsayCalls + 1
                return { ok = true, propagated = hearsayShouldPropagate }
            end,
        }

        PNC.Relationships = PNC.Relationships or {}
        PNC.Relationships.Internal = PNC.Relationships.Internal or {}
        PNC.Relationships.Internal.isAuthority = function() return true end
        PNC.Relationships.Internal.resolveObserver = function(id) return records[tostring(id)] end
        PNC.Relationships.Internal.getRelationship = function(rec, key)
            return rec and rec.social and rec.social.relationships and rec.social.relationships[key] or nil
        end
        PNC.Relationships.Internal.commit = function(rec, social)
            rec.social = social
            return true
        end
        PNC.Relationships.Internal.hasRecentEvent = function() return false end
        PNC.Relationships.Internal.appendRecentEvent = function() end

        T.load(T.path("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_Bond.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_NPCSocial.lua"))
        T.load(T.path("ProjectHoomans", "server", "PNC/Social/PNC_NPCSocialExchangeService.lua"))

        local Service = PNC.NPCSocialExchange
        local Policy = PNC.RelationshipProposalPolicy

        local function makeNPC(id, name, isFemale, kinsey, factionID, tacticalClass)
            local prof = PNC.SocialProfileGenerator.Generate(200 + #id, "General", {
                kinsey = kinsey,
                socialStyle = "friendly",
                romanceStyle = "flirty",
                jealousyStyle = "normal",
            })
            local rec = {
                id = id,
                name = name,
                alive = true,
                isFemale = isFemale,
                tacticalClass = tacticalClass or "neutral",
                x = 11, y = 11, z = 0,
                identitySeed = 500,
                archetypeID = "General",
                affiliation = factionID and { factionID = factionID } or nil,
                social = {
                    personality = prof,
                    relationships = {},
                },
                runtime = {},
            }
            records[id] = rec
            return rec
        end

        -- Colonist + Neutral stranger nearby a player
        local colonist = makeNPC("npc_a", "Carmela Jane", true, 3, "colony_1", "friendly")
        local neutral = makeNPC("npc_b", "Marcus Cole", false, 0, nil, "neutral")

        -- Stage 1: Visible name introduction via Service.Update
        local ok1, stage1 = Service.Update(20000, 10)
        T.truthy(ok1, "colonist and neutral stranger initiate an exchange")
        T.equal(stage1, "intro", "first exchange between strangers is an introduction")
        T.equal(#startedThreads, 1, "introduction emits an overhead dialogue beat")
        T.equal(startedThreads[1].opening.poolID, "semantic.social.npc_exchange.intro",
            "opening beat uses compiled ConvoDSL intro pool")
        T.equal(startedThreads[1].opening.role, "open",
            "opening beat selects open role")
        T.equal(startedThreads[1].opening.tokens["speaker.name"], "Carmela Jane",
            "opening beat passes speaker A's name token")
        T.equal(startedThreads[1].replies[1].poolID, "semantic.social.npc_exchange.intro",
            "reply beat uses compiled ConvoDSL intro pool")
        T.equal(startedThreads[1].replies[1].role, "reply",
            "reply beat selects reply role")
        T.equal(startedThreads[1].replies[1].tokens["speaker.name"], "Marcus Cole",
            "reply beat passes speaker B's name token")
        T.equal(colonist.social.relationships["npc:npc_b"].knowsName, true,
            "colonist now knows neutral NPC's name")
        T.equal(neutral.social.relationships["npc:npc_a"].knowsName, true,
            "neutral NPC now knows colonist's name")

        -- Anti-spam: immediate retry blocked by global cooldown, then pair cooldown
        local okGlobal, reasonGlobal = Service.TryExchange(colonist, neutral, { nowMs = 25000, worldAgeHours = 10.5 })
        T.falsy(okGlobal, "global cooldown prevents back-to-back ambient spam")
        T.equal(reasonGlobal, "global_cooldown", "reports global_cooldown")

        local okPair, reasonPair = Service.TryExchange(colonist, neutral, { nowMs = 60000, worldAgeHours = 11.0 })
        T.falsy(okPair, "pair cooldown prevents same pair spamming")
        T.equal(reasonPair, "pair_cooldown", "reports pair_cooldown")

        -- Stage 2a: Gossip exchange when hearsay propagates
        hearsayShouldPropagate = true
        local ok2, stage2, info2 = Service.TryExchange(colonist, neutral, { nowMs = 60000, worldAgeHours = 13.0 })
        T.truthy(ok2, "pair can exchange again after pair cooldown")
        T.equal(stage2, "gossip", "exchange reports gossip when hearsay propagates")
        T.truthy(info2.hearsayPropagated, "hearsay propagation flag recorded")
        T.truthy(hearsayCalls >= 1, "SocialWitness.PropagateHearsay was invoked")

        -- Stage 2b: Friend promotion when thresholds are reached
        hearsayShouldPropagate = false
        colonist.social.relationships["npc:npc_b"].approval = 80
        colonist.social.relationships["npc:npc_b"].respect = 80
        colonist.social.relationships["npc:npc_b"].familiarity = 80
        neutral.social.relationships["npc:npc_a"].approval = 80
        neutral.social.relationships["npc:npc_a"].respect = 80
        neutral.social.relationships["npc:npc_a"].familiarity = 80
        local ok3, stage3 = Service.TryExchange(colonist, neutral, { nowMs = 100000, worldAgeHours = 16.0 })
        T.truthy(ok3, "acquaintances can promote to friends")
        T.equal(stage3, "friend", "friend promotion triggers friend milestone beat")
        T.equal(colonist.social.relationships["npc:npc_b"].bond.class, "friend", "colonist->neutral bond is friend")
        T.equal(neutral.social.relationships["npc:npc_a"].bond.class, "friend", "neutral->colonist bond is friend")

        -- Stage 3: Organic Kinsey-compatible Lover promotion after minimum age (24h+)
        colonist.social.relationships["npc:npc_b"].approval = 90
        colonist.social.relationships["npc:npc_b"].respect = 90
        colonist.social.relationships["npc:npc_b"].familiarity = 90
        neutral.social.relationships["npc:npc_a"].approval = 90
        neutral.social.relationships["npc:npc_a"].respect = 90
        neutral.social.relationships["npc:npc_a"].familiarity = 90
        local origRoll = Policy.Roll
        Policy.Roll = function() return 0.01 end
        local ok4, stage4 = Service.TryExchange(colonist, neutral, { nowMs = 150000, worldAgeHours = 45.0 })
        Policy.Roll = origRoll
        T.truthy(ok4, "mature compatible friends can organically promote to lovers")
        T.equal(stage4, "lover", "lover promotion triggers romance milestone beat")
        T.equal(colonist.social.relationships["npc:npc_b"].bond.class, "lover", "colonist->neutral bond is lover")
        T.equal(neutral.social.relationships["npc:npc_a"].bond.class, "lover", "neutral->colonist bond is lover")

        -- Ineligible participants: hostile / in-combat / in-conversation are skipped
        local raider = makeNPC("npc_c", "Bad Guy", false, 0, nil, "hostile")
        T.falsy(Service.IsEligibleParticipant(raider), "hostile NPC is ineligible for social exchange")
        colonist.runtime.inCombat = true
        T.falsy(Service.IsEligibleParticipant(colonist), "NPC in combat is ineligible for social exchange")
        colonist.runtime.inCombat = false
        colonist.runtime.conversationActive = true
        T.falsy(Service.IsEligibleParticipant(colonist), "NPC in player conversation is ineligible")
    end)

    T.test("npc_social_relationships", function()
        -- uses shared kernel T
        T.addPackagePaths()

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_EntityRef.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileConstants.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileGenerator.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialProfileMath.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua"))
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipProposalPolicy.lua"))

        local records = {}
        PNC.Registry = {
            GetRecord = function(id) return records[tostring(id)] end,
        }

        PNC.Relationships = PNC.Relationships or {}
        PNC.Relationships.Internal = PNC.Relationships.Internal or {}
        PNC.Relationships.Internal.isAuthority = function() return true end
        PNC.Relationships.Internal.resolveObserver = function(id) return records[tostring(id)] end
        PNC.Relationships.Internal.getRelationship = function(rec, key)
            return rec and rec.social and rec.social.relationships and rec.social.relationships[key] or nil
        end
        PNC.Relationships.Internal.commit = function(rec, social)
            rec.social = social
            return true
        end

        T.load(T.path("ProjectHoomans", "server", "PNC/Social/RelationshipService/PNC_RelationshipService_NPCSocial.lua"))

        local Relationships = PNC.Relationships
        local Policy = PNC.RelationshipProposalPolicy

        local function makeNPC(id, isFemale, kinsey, overrides)
            local prof = PNC.SocialProfileGenerator.Generate(100 + #id, "General", {
                kinsey = kinsey,
                jealousyStyle = overrides and overrides.jealousyStyle or "normal",
                romanceStyle = overrides and overrides.romanceStyle or "flirty",
            })
            local rec = {
                id = id,
                name = "NPC " .. id,
                alive = true,
                isFemale = isFemale,
                identitySeed = 1000,
                archetypeID = "General",
                social = {
                    personality = prof,
                    relationships = {},
                },
            }
            records[id] = rec
            return rec
        end

        -- 1. MarkKnownName sets knowsName + firstMetAt and preserves through normalization.
        local alice = makeNPC("alice", true, 3)
        local bob = makeNPC("bob", false, 0)
        local okMark, markReason, relAB = Relationships.MarkKnownName("alice", "npc:bob", 10)
        T.truthy(okMark, "MarkKnownName succeeds")
        T.equal(markReason, "name_marked", "first MarkKnownName reports name_marked")
        T.equal(relAB.knowsName, true, "knowsName persisted on edge")
        T.equal(relAB.firstMetAt, 10, "firstMetAt recorded on edge")
        local okRepeat, repeatReason = Relationships.MarkKnownName("alice", "npc:bob", 12)
        T.truthy(okRepeat, "repeat MarkKnownName succeeds")
        T.equal(repeatReason, "already_known", "repeat MarkKnownName is idempotent")

        -- 2. PruneNPCRelationships evicts stalest/lowest-familiarity neutral edges only.
        local social = { relationships = {} }
        social.relationships["player:acc:p1"] = { state = "neutral", familiarity = 0, lastInteractionAt = 1 }
        social.relationships["npc:bestie"] = {
            state = "friend", familiarity = 5, lastInteractionAt = 1, bond = { class = "friend" },
        }
        social.relationships["npc:enemy1"] = { state = "enemy", familiarity = 0, lastInteractionAt = 1 }
        for i = 1, 18 do
            social.relationships["npc:stranger_" .. i] = {
                state = "neutral",
                familiarity = i,
                lastInteractionAt = i,
            }
        end
        local removed = Relationships.PruneNPCRelationships(social, "npc:stranger_1", 16)
        T.equal(removed, 4, "prunes excess npc edges down to cap")
        T.truthy(social.relationships["player:acc:p1"], "player edge is never evicted")
        T.truthy(social.relationships["npc:bestie"], "friend bond edge is never evicted")
        T.truthy(social.relationships["npc:enemy1"], "enemy edge is never evicted")
        T.truthy(social.relationships["npc:stranger_1"], "protected key is never evicted")
        T.falsy(social.relationships["npc:stranger_2"], "lowest familiarity neutral edge is evicted")
        T.truthy(social.relationships["npc:stranger_18"], "highest familiarity neutral edge is retained")

        -- 3. EvaluateNPCRomancePromotion enforces age, Kinsey compatibility, exclusivity, and promotes both edges.
        local function setFriendEdge(fromRec, toKey, firstMetAt)
            fromRec.social.relationships[toKey] = {
                state = "friend",
                approval = 90,
                respect = 90,
                familiarity = 90,
                knowsName = true,
                firstMetAt = firstMetAt,
                bond = { class = "friend" },
                memories = {},
                cooldowns = {},
            }
        end

        setFriendEdge(alice, "npc:bob", 10)
        setFriendEdge(bob, "npc:alice", 10)

        local okTooNew, reasonTooNew = Relationships.EvaluateNPCRomancePromotion("alice", "bob", 20)
        T.falsy(okTooNew, "romance blocked before minimum relationship age")
        T.equal(reasonTooNew, "relationship_too_new", "reports relationship_too_new")

        -- Incompatible Kinsey (Kinsey 0 female + Kinsey 0 female).
        local cara = makeNPC("cara", true, 0)
        local dana = makeNPC("dana", true, 0)
        setFriendEdge(cara, "npc:dana", 0)
        setFriendEdge(dana, "npc:cara", 0)
        local okIncompat, reasonIncompat = Relationships.EvaluateNPCRomancePromotion("cara", "dana", 50)
        T.falsy(okIncompat, "Kinsey 0 same-gender pair is incompatible")
        T.equal(reasonIncompat, "orientation_incompatible", "reports orientation_incompatible")

        -- Deterministic roll forced to accept for alice + bob after age threshold.
        local origRoll = Policy.Roll
        Policy.Roll = function() return 0.01 end
        local okPromo, reasonPromo = Relationships.EvaluateNPCRomancePromotion("alice", "bob", 50)
        T.truthy(okPromo, "compatible mature friends promote to lovers")
        T.equal(reasonPromo, "lover_promoted", "reports lover_promoted")
        T.equal(alice.social.relationships["npc:bob"].bond.class, "lover", "alice->bob bond is lover")
        T.equal(bob.social.relationships["npc:alice"].bond.class, "lover", "bob->alice bond is lover")

        -- Exclusivity: alice (normal jealousyStyle) already has living lover bob.
        local evan = makeNPC("evan", false, 3)
        setFriendEdge(alice, "npc:evan", 0)
        setFriendEdge(evan, "npc:alice", 0)
        local okSecond, reasonSecond = Relationships.EvaluateNPCRomancePromotion("alice", "evan", 80)
        T.falsy(okSecond, "monogamous NPC with living lover cannot promote a second lover")
        T.equal(reasonSecond, "already_has_lover", "reports already_has_lover")

        Policy.Roll = origRoll
    end)

    T.test("npc_trait_debug_model", function()
        -- uses shared kernel T
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        local Model = T.load(
            "ProjectHoomans", "client", "PNC/UI/PNC_NPCTraitDebugModel.lua")

        local items = Model.BuildItems()
        T.truthy(#items >= 14, "debug model lists all built-in NPC traits")
        local friendly
        for _, item in ipairs(items) do
            if item.id == "pnc_friendly" then friendly = item end
        end
        T.truthy(friendly, "debug model includes friendly trait")
        T.contains(friendly.detail, "Behavior", "list shows effect channels")

        local rows = Model.BuildRows(friendly.definition)
        local rendered = {}
        for _, row in ipairs(rows) do
            rendered[#rendered + 1] = row.label .. "=" .. row.value
        end
        local detail = table.concat(rendered, "\n")
        T.contains(detail, "ID=pnc_friendly", "detail view shows canonical ID")
        T.contains(detail, "Personality / Forgiveness=+0.10",
            "detail view shows readable personality contribution")
        T.contains(detail, "Behavior / Social Interaction=+0.20",
            "detail view shows readable behavior contribution")

        local triggerHappy
        for _, item in ipairs(items) do
            if item.id == "pnc_trigger_happy" then triggerHappy = item end
        end
        T.truthy(triggerHappy, "debug model includes trigger happy trait")
        local firearmRows = {}
        for _, row in ipairs(Model.BuildRows(triggerHappy.definition)) do
            firearmRows[#firearmRows + 1] = row.label .. "=" .. row.value
        end
        T.contains(table.concat(firearmRows, "\n"),
            "Combat / Firearm / Fire rate=x1.25 (+25%)",
            "detail view explains firearm cadence")
        T.contains(table.concat(firearmRows, "\n"),
            "Combat / Firearm / Hit chance=-8.00 percentage points",
            "detail view explains firearm accuracy")

        local lightSleeper
        for _, item in ipairs(items) do
            if item.id == "pnc_light_sleeper" then lightSleeper = item end
        end
        local sleepRows = {}
        for _, row in ipairs(Model.BuildRows(lightSleeper.definition)) do
            sleepRows[#sleepRows + 1] = row.label .. "=" .. row.value
        end
        T.contains(table.concat(sleepRows, "\n"),
            "Sleep policy / Action threshold=x1.10 (+10%)",
            "detail view explains sleep threshold multipliers")

        local ok = Registry.Register({
            id = "debugmod:registered",
            labelKey = "UI_DebugMod_Trait_Registered",
            source = "debugmod",
            effects = { needs = { fatigue = { awakeMultiplier = 0.5 } } },
        })
        T.truthy(ok, "debug trait registration succeeds")
        local found
        for _, item in ipairs(Model.BuildItems()) do
            if item.id == "debugmod:registered" then found = item end
        end
        T.truthy(found, "debug model updates for third-party registration")
        T.contains(Model.BuildRows(found.definition)[1].value,
            "debugmod:registered", "registered trait detail uses canonical ID")
    end)

    T.test("npc_trait_effects", function()
        -- uses shared kernel T
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        local Effects = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        local FatigueGate = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Needs/PNC_WorkFatigueGate.lua")

        local record = {
            npcTraits = {
                pnc_friendly = true,
                pnc_withdrawn = true,
                pnc_jealous = true,
                hasfriend = true,
            },
            dynamicTraits = { pnc_secondwind = true },
        }

        local collected = Registry.Collect(record)
        T.truthy(collected.pnc_friendly, "friendly NPC trait is collected")
        T.falsy(collected.pnc_withdrawn, "mutually exclusive NPC trait is resolved")
        T.truthy(collected.pnc_jealous, "jealous NPC trait is collected")
        T.falsy(collected.hasfriend, "player history trait is not an NPC trait")

        local profile = Effects.ApplyPersonality({
            sociability = 0.50,
            forgiveness = 0.50,
            compassion = 0.50,
            aggression = 0.50,
        }, record)
        T.near(profile.sociability, 0.62, 0.0001,
            "friendly modifies sociability")
        T.near(profile.forgiveness, 0.52, 0.0001,
            "friendly and jealous effects compound")
        T.near(profile.compassion, 0.56, 0.0001,
            "friendly modifies compassion")

        local fatigueMultiplier = Effects.GetNeedRateMultiplier(
            record, "fatigue", { fatigue = 0.80 }, "idle")
        T.near(fatigueMultiplier, 0.70, 0.0001,
            "second wind modifies awake fatigue rate")
        T.near(Effects.GetBehaviorModifier(record, "continueWorking"), 0.08,
            0.0001, "second wind exposes a behavior modifier")
        local canContinue = FatigueGate.Check({
            dynamicTraits = { pnc_secondwind = true },
            fatigue = 0.95,
        })
        T.truthy(canContinue, "second wind changes work fatigue admission")

        local stressMultiplier = Effects.GetConditionRateMultiplier(
            { dynamicTraits = { pnc_ironnerves = true } }, "stress", 1)
        T.near(stressMultiplier, 0.75, 0.0001,
            "iron nerves modifies stress rate")

        local sleepPolicy = Effects.ResolveSleepPolicy({
            npcTraits = { pnc_light_sleeper = true },
        }, {
            actionable = 0.70,
            critical = 0.80,
            completion = 0.12,
            recoveryPerGameHour = 0.45,
        })
        T.near(sleepPolicy.actionable, 0.77, 0.0001,
            "light sleeper changes sleep trigger")
        T.near(sleepPolicy.completion, 0.15, 0.0001,
            "light sleeper changes wake threshold")
        T.near(sleepPolicy.recoveryPerGameHour, 0.60, 0.0001,
            "light sleeper changes sleep recovery")
        T.near(Effects.GetNeedRateMultiplier({
            npcTraits = { pnc_light_sleeper = true },
        }, "fatigue", { fatigue = 0.2 }, "idle"), 0.70, 0.0001,
            "canonical light-sleeper trait changes fatigue rate")

        local firearmRecord = {
            npcTraits = { pnc_trigger_happy = true },
            dynamicTraits = {},
            npcTraitFingerprint = Registry.Fingerprint({ pnc_trigger_happy = true }),
            runtime = {},
        }
        local firearmModifiers = Effects.ResolveFirearmModifiers(firearmRecord)
        T.near(firearmModifiers.fireRateMultiplier, 1.25, 0.0001,
            "trigger happy increases firearm rate")
        T.near(firearmModifiers.aimTimeMultiplier, 0.82, 0.0001,
            "trigger happy settles aim sooner")
        T.near(firearmModifiers.hitChanceBias, -0.08, 0.0001,
            "trigger happy reduces firearm hit chance")
        T.near(firearmModifiers.pressureAccuracyBias, -0.023, 0.0001,
            "trigger happy reduces pressure accuracy")
        T.equal(Effects.ResolveFirearmModifiers(firearmRecord), firearmModifiers,
            "firearm modifiers are cached for an unchanged trait set")
        Registry.Set(firearmRecord, {})
        T.near(Effects.ResolveFirearmModifiers(firearmRecord).fireRateMultiplier,
            1.0, 0.0001, "changing traits invalidates firearm modifier cache")

        local ok, registered = Registry.Register({
            id = "testmod:kind",
            labelKey = "UI_Test_Trait_Kind",
            effects = { personality = { forgiveness = 0.05 } },
        })
        T.truthy(ok, "third-party NPC trait registration")
        T.equal(registered, "testmod:kind", "registered ID is canonical")
        T.truthy(Registry.GetDefinition("testmod:kind"),
            "registered NPC trait is discoverable")
        T.falsy(Registry.NormalizeID("needslesssleep"),
            "unregistered player trait IDs do not enter the NPC registry")

        local invalidCombat, invalidCombatReason = Registry.Register({
            id = "testmod:invalid_firearm",
            labelKey = "UI_Test_Trait_InvalidFirearm",
            effects = { combat = { firearm = { hitChanceBias = "not-a-number" } } },
        })
        T.falsy(invalidCombat, "invalid firearm effect definitions are rejected")
        T.contains(invalidCombatReason, "invalid_combat_firearm_hitChanceBias",
            "invalid firearm registration explains the rejected field")
    end)

    T.test("npc_trait_generation", function()
        -- uses shared kernel T
        PNC = {
            Const = {
                DEFAULT_HP_MAX = 100,
                UNARMED_DAMAGE = 4,
                UNARMED_GROUND_DAMAGE = 7,
                UNARMED_COOLDOWN_MS = 900,
                PRESENCE_ABSTRACT = "abstract",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_MELEE = "melee",
                ATTACK_TYPE_RANGED = "ranged",
                ATTACK_TYPE_NONE = "none",
            },
            Core = {
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do
                        output[key] = PNC.Core.DeepCopy(item)
                    end
                    return output
                end,
                Now = function() return 100 end,
                GenerateID = function() return "generated_npc" end,
            },
            Identity = {},
            RelationshipTypes = {
                NewSocialState = function() return { schemaVersion = 3 } end,
            },
            FactionTypes = {
                NewAffiliation = function() return {} end,
            },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Identity/PNC_Identity.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        local Stats = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Needs/PNC_ConditionStats.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitContext.lua")
        local Types = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Base/PNC_Types.lua")

        local function findGroup(groups, id)
            for index = 1, #groups do
                if groups[index].id == id then return groups[index] end
            end
            return nil
        end

        local groups = Registry.GetGenerationGroups()
        local combatStyle = findGroup(groups, "combat_style")
        local combatTemperament = findGroup(groups, "combat_temperament")
        T.truthy(combatStyle, "combat style generation group is registered")
        T.truthy(combatTemperament, "combat temperament generation group is registered")
        T.equal(combatStyle.noneWeight, 55, "combat style none weight")
        T.equal(combatTemperament.noneWeight, 65,
            "combat temperament none weight")
        T.equal(Stats.TRAIT_GENERATION_VERSION, 2,
            "registry-driven generation version")

        local styleTraits = {
            pnc_brawler = true,
            pnc_disciplined_fighter = true,
            pnc_cautious_fighter = true,
            pnc_patient = true,
            pnc_hasty = true,
            pnc_scrapper = true,
            pnc_peacemaker = true,
        }
        local temperamentTraits = {
            pnc_reckless = true,
            pnc_berserker = true,
            pnc_cowardly = true,
            pnc_veteran = true,
            pnc_nervous_fighter = true,
        }
        local sawStyle = false
        local sawTemperament = false
        local sawCompound = false
        local firstFingerprint
        for seed = 1, 2000 do
            local generated = Stats.GenerateTraits(seed, "General")
            local hasStyle = false
            local hasTemperament = false
            for id, _ in pairs(generated) do
                if styleTraits[id] then hasStyle = true end
                if temperamentTraits[id] then hasTemperament = true end
            end
            if hasStyle then sawStyle = true end
            if hasTemperament then sawTemperament = true end
            if hasStyle and hasTemperament then sawCompound = true end
            if seed == 137 then
                firstFingerprint = Registry.Fingerprint(generated)
            end
        end
        T.truthy(sawStyle, "generated NPCs receive a combat style")
        T.truthy(sawTemperament, "generated NPCs receive a combat temperament")
        T.truthy(sawCompound,
            "independent combat groups can compound on one generated NPC")
        T.equal(Registry.Fingerprint(Stats.GenerateTraits(137, "General")),
            firstFingerprint, "generation is deterministic for the same identity")

        local ok, reason = Registry.Register({
            id = "testmod:unknown_generation",
            labelKey = "UI_Test_Trait_UnknownGeneration",
            generation = { group = "testmod:missing", weight = 1 },
            effects = {},
        })
        T.falsy(ok, "unknown generation groups are rejected")
        T.contains(reason, "unknown_generation_group",
            "unknown generation group rejection reason")

        ok, reason = Registry.Register({
            id = "testmod:negative_generation",
            labelKey = "UI_Test_Trait_NegativeGeneration",
            generation = { group = "combat_style", weight = -1 },
            effects = {},
        })
        T.falsy(ok, "negative generation weights are rejected")
        T.contains(reason, "invalid_generation_weight",
            "invalid generation weight rejection reason")

        ok, reason = Registry.Register({
            id = "testmod:generated_style",
            labelKey = "UI_Test_Trait_GeneratedStyle",
            generation = { group = "combat_style", weight = 1 },
            effects = { personality = { sociability = 0.01 } },
        })
        T.truthy(ok, "a mod trait can join a built-in generation group")
        local sawModTrait = false
        for seed = 1, 2000 do
            if Stats.GenerateTraits(seed, "General")["testmod:generated_style"] then
                sawModTrait = true
                break
            end
        end
        T.truthy(sawModTrait,
            "a registered mod trait is available to new NPC generation")

        ok, reason = Registry.RegisterGenerationGroup({
            id = "testmod:occupation_style",
            noneWeight = 99,
            priority = 200,
        })
        T.truthy(ok, "mods can register a generation group")
        ok, reason = Registry.Register({
            id = "testmod:occupation_trait",
            labelKey = "UI_Test_Trait_Occupation",
            generation = { group = "testmod:occupation_style", weight = 1 },
            effects = { behavior = { continueWorking = 0.10 } },
        })
        T.truthy(ok, "a trait can use a mod generation group")

        local spawned = Types.NewRecord({
            id = "npc_generated_from_registry",
            identitySeed = 137,
            archetypeID = "General",
        })
        T.falsy(spawned.dynamicTraitsAuthored,
            "new NPCs use generated traits unless explicitly authored")
        T.equal(spawned.dynamicTraitsGenerationVersion,
            Stats.TRAIT_GENERATION_VERSION, "new NPC stores the current generation version")
        T.equal(Registry.Fingerprint(spawned.dynamicTraits),
            Registry.Fingerprint(Stats.GenerateTraits(
                spawned.identitySeed, spawned.archetypeID)),
            "new NPCs receive registry-driven generated traits")

        local authored = {
            dynamicTraits = { pnc_brawler = true },
            dynamicTraitsAuthored = true,
            dynamicTraitsGenerationVersion = 0,
        }
        local authoredBefore = Registry.Fingerprint(authored.dynamicTraits)
        local _, authoredChanged = Stats.EnsureTraits(authored)
        T.falsy(authoredChanged, "authored dynamic traits are not regenerated")
        T.equal(Registry.Fingerprint(authored.dynamicTraits), authoredBefore,
            "authored dynamic traits remain unchanged")
    end)

    T.test("npc_trait_personality", function()
        -- uses shared kernel T
        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")

        PNC.Identity = {
            NormalizeSeed = function(seed)
                return tonumber(seed) or 1
            end,
            Float = function()
                return 0.50
            end,
        }

        T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialProfileConstants.lua")
        local Generator = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Relationships/PNC_SocialProfileGenerator.lua")

        local base = Generator.Generate(1, "General", nil, {})
        local friendly = Generator.Generate(1, "General", nil, {
            npcTraits = { pnc_friendly = true },
        })

        T.near(friendly.sociability, base.sociability + 0.12, 0.0001,
            "NPC trait modifies generated personality")
        T.near(friendly.forgiveness, base.forgiveness + 0.10, 0.0001,
            "friendly trait contributes forgiveness")
        T.equal(friendly.traitFingerprint, "pnc_friendly",
            "generated profile records trait fingerprint")
        T.truthy(Registry.GetDefinition("pnc_friendly"),
            "canonical NPC trait resolves through registry")
    end)

    T.test("npc_trait_translation", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
        })

        PNC = {}
        local translationSource = T.read(
            "ProjectHoomans", "common_mod",
            "media/translation/EN/Character/Character.json")

        local function splitLines(text)
            local lines = {}
            for line in string.gmatch(text, "([^\n]*)\n?") do
                lines[#lines + 1] = line
                if string.sub(text, -1) ~= "\n" and lines[#lines] == ""
                    and #lines > 1
                then
                    lines[#lines] = nil
                    break
                end
            end
            return lines
        end

        getModFileReader = function(modID, path)
            if modID ~= "ProjectHoomans" then return nil end
            local ok, content = pcall(T.read, "ProjectHoomans", "common_mod", path)
            if not ok then return nil end
            local lines = splitLines(content)
            local index = 0
            return {
                readLine = function()
                    index = index + 1
                    return lines[index]
                end,
                close = function() end,
            }
        end

        T.load("ProjectHoomans", "shared",
            "PNC/Translation/PNC_TranslationBootstrap.lua")

        local function translationValue(key)
            if type(key) ~= "string" or key == "" then return nil end
            return string.match(
                translationSource,
                "\"" .. key .. "\"%s*:%s*\"([^\"]+)\"")
        end

        getText = function(key)
            return translationValue(key) or key
        end

        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        local Shared = T.load(
            "ProjectHoomans", "client",
            "PNC/UI/CharacterWindow/PNC_CharacterWindow_Shared.lua")

        local definitions = Registry.GetDefinitions()
        T.truthy(#definitions > 0, "NPC trait registry is not empty")
        for index = 1, #definitions do
            local definition = definitions[index]
            local label = translationValue(definition.labelKey)
            local description = translationValue(definition.descriptionKey)
            T.truthy(type(definition.labelKey) == "string"
                and definition.labelKey ~= "",
                definition.id .. " has a label key")
            T.truthy(type(definition.descriptionKey) == "string"
                and definition.descriptionKey ~= "",
                definition.id .. " has a description key")
            T.truthy(label and label ~= definition.labelKey,
                definition.id .. " label translation exists")
            T.truthy(description and description ~= definition.descriptionKey,
                definition.id .. " description translation exists")
            T.truthy(type(definition.iconPath) == "string"
                and definition.iconPath ~= "",
                definition.id .. " has an icon path")
            T.equal(Shared.TraitLabel(definition.id, definition), label,
                definition.id .. " resolves its translated label")
            T.equal(Shared.TraitDescription(definition.id, definition), description,
                definition.id .. " resolves its translated description")
        end

        -- Simulate a language/runtime where an unresolved key is returned verbatim.
        -- The UI must remain readable and must never expose the canonical ID.
        local originalGetKey = PNC.Translation.GetKey
        PNC.Translation.GetKey = function(key) return key end
        local scrapper = Registry.GetDefinition("pnc_scrapper")
        T.equal(Shared.TraitLabel("pnc_scrapper", scrapper), "Scrapper",
            "unresolved label falls back to a readable trait name")
        T.equal(Shared.TraitDescription("pnc_scrapper", scrapper),
            "Description unavailable",
            "unresolved description avoids exposing the trait ID")
        PNC.Translation.GetKey = originalGetKey
    end)

    T.test("npc_vanilla_traits", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "root", "")

        local function deepCopy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = deepCopy(item) end
            return output
        end

        PNC = {
            Const = {
                DEFAULT_HP_MAX = 100,
                UNARMED_DAMAGE = 4,
                UNARMED_GROUND_DAMAGE = 7,
                UNARMED_COOLDOWN_MS = 900,
                PRESENCE_ABSTRACT = "abstract",
                ATTACK_TYPE_AUTO = "auto",
                ATTACK_TYPE_MELEE = "melee",
                ATTACK_TYPE_RANGED = "ranged",
                ATTACK_TYPE_NONE = "none",
            },
            Core = {
                DeepCopy = deepCopy,
                Now = function() return 100 end,
                GenerateID = function() return "generated_npc" end,
            },
            Identity = {},
            RelationshipTypes = {
                NewSocialState = function() return { schemaVersion = 3 } end,
            },
            FactionTypes = {
                NewAffiliation = function() return {} end,
            },
        }

        T.load(ROOT .. "shared/PNC/Core/Identity/PNC_Identity.lua")
        T.load(ROOT .. "shared/PNC/Core/Needs/PNC_NeedsDefinitions.lua")
        T.load(ROOT .. "shared/PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        T.load(ROOT .. "shared/PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(ROOT .. "shared/PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        T.load(ROOT .. "shared/PNC/Core/Needs/PNC_ConditionStats.lua")
        T.load(ROOT .. "shared/PNC/Core/Needs/PNC_PlayerNeedsModel.lua")
        T.load(ROOT .. "shared/PNC/Core/Traits/PNC_NPCTraitContext.lua")
        T.load(ROOT .. "shared/PNC/Core/Base/PNC_Types.lua")

        local combinedTraits = PNC.NPCTraitContext.Collect({
            npcTraits = { pnc_friendly = true },
            dynamicTraits = { pnc_ironnerves = true },
        })
        T.equal(combinedTraits.pnc_friendly, true,
            "trait context includes canonical NPC traits")
        T.equal(combinedTraits.pnc_ironnerves, true,
            "trait context includes dynamic NPC traits")
        T.falsy(combinedTraits.overweight,
            "player physiology traits are not part of NPC trait context")

        local generatedA = PNC.Types.NewRecord({
            id = "npc_generated_a", identitySeed = 321, archetypeID = "General",
        })
        local generatedB = PNC.Types.NewRecord({
            id = "npc_generated_b", identitySeed = 321, archetypeID = "General",
        })
        T.equal(generatedA.vanillaTraitsAuthored, false,
            "generated traits are not marked authored")
        T.equal(generatedA.vanillaTraitsGenerationVersion,
            PNC.PlayerNeedsModel.GENERATION_VERSION, "generation version")
        T.equal(table.concat(PNC.PlayerNeedsModel.GetActiveTraitIDs(generatedA), "|"),
            table.concat(PNC.PlayerNeedsModel.GetActiveTraitIDs(generatedB), "|"),
            "same permanent identity seed produces the same traits")

        local expectedVanillaTraits = PNC.PlayerNeedsModel.GenerateTraits(
            generatedA.identitySeed, generatedA.archetypeID)
        generatedA.vanillaTraitsGenerationVersion = 99
        local _, vanillaRegenerated = PNC.PlayerNeedsModel.EnsureTraits(generatedA)
        T.truthy(vanillaRegenerated, "stale generated vanilla traits regenerate")
        T.equal(generatedA.vanillaTraitsGenerationVersion,
            PNC.PlayerNeedsModel.GENERATION_VERSION,
            "vanilla regeneration records current version")
        T.equal(table.concat(PNC.PlayerNeedsModel.GetActiveTraitIDs(generatedA), "|"),
            table.concat(PNC.PlayerNeedsModel.GetActiveTraitIDs(expectedVanillaTraits), "|"),
            "vanilla regeneration remains seed deterministic")

        local authored = PNC.Types.NewRecord({
            id = "npc_authored", identitySeed = 321,
            vanillaTraits = { "Base.HighThirst", "Overweight" },
        })
        T.equal(authored.vanillaTraitsAuthored, true, "authored trait source")
        T.equal(authored.vanillaTraitsGenerationVersion, 0, "authored generation version")
        T.equal(authored.vanillaTraits.highthirst, true, "authored high thirst")
        T.equal(authored.vanillaTraits.overweight, true, "authored overweight")
        authored.vanillaTraitsGenerationVersion = 99
        local _, authoredVanillaChanged = PNC.PlayerNeedsModel.EnsureTraits(authored)
        T.falsy(authoredVanillaChanged, "authored vanilla traits never regenerate")
        T.equal(authored.vanillaTraitsGenerationVersion, 0,
            "authored vanilla traits keep version zero")

        local explicitlyTraitless = PNC.Types.NewRecord({
            id = "npc_traitless", identitySeed = 321, vanillaTraits = {},
        })
        T.equal(explicitlyTraitless.vanillaTraitsAuthored, true,
            "explicit empty traits are authoritative")
        T.equal(#PNC.PlayerNeedsModel.GetActiveTraitIDs(explicitlyTraitless), 0,
            "explicit empty traits suppress generation")
        explicitlyTraitless.vanillaTraitsGenerationVersion = 99
        local _, traitlessChanged = PNC.PlayerNeedsModel.EnsureTraits(
            explicitlyTraitless)
        T.falsy(traitlessChanged, "explicit empty traits never regenerate")
        T.equal(explicitlyTraitless.vanillaTraitsGenerationVersion, 0,
            "explicit empty traits keep version zero")

        local fingerprints = {}
        for seed = 1, 200 do
            local traits = PNC.PlayerNeedsModel.GenerateTraits(seed, "General")
            local ids = PNC.PlayerNeedsModel.GetActiveTraitIDs(traits)
            fingerprints[table.concat(ids, "|")] = true
            T.truthy(not (traits.highthirst and traits.lowthirst),
                "thirst traits are mutually exclusive")
            T.truthy(not (traits.heartyappetite and traits.lighteater),
                "appetite traits are mutually exclusive")
            T.truthy(not (traits.needslesssleep and traits.needsmoresleep),
                "sleep traits are mutually exclusive")
            T.truthy(not (traits.veryunderweight and traits.heartyappetite),
                "vanilla very-underweight exclusion")
            T.truthy(not (traits.obese and traits.lighteater),
                "vanilla obese exclusion")
        end
        local variety = 0
        for _ in pairs(fingerprints) do variety = variety + 1 end
        T.truthy(variety > 10, "generated population has physiological variety")

        local dynamicA = PNC.ConditionStats.GetActiveTraitIDs(generatedA)
        local dynamicB = PNC.ConditionStats.GetActiveTraitIDs(generatedB)
        T.equal(table.concat(dynamicA, "|"), table.concat(dynamicB, "|"),
            "custom traits are deterministic")
        T.equal(generatedA.dynamicTraitsGenerationVersion,
            PNC.ConditionStats.TRAIT_GENERATION_VERSION,
            "custom trait generation version")
        local expectedDynamicTraits = PNC.ConditionStats.GenerateTraits(
            generatedA.identitySeed, generatedA.archetypeID)
        generatedA.dynamicTraitsGenerationVersion = 99
        local _, dynamicRegenerated = PNC.ConditionStats.EnsureTraits(generatedA)
        T.truthy(dynamicRegenerated, "stale generated custom traits regenerate")
        T.equal(generatedA.dynamicTraitsGenerationVersion,
            PNC.ConditionStats.TRAIT_GENERATION_VERSION,
            "custom regeneration records current version")
        T.equal(table.concat(PNC.ConditionStats.GetActiveTraitIDs(generatedA), "|"),
            table.concat(PNC.ConditionStats.GetActiveTraitIDs(expectedDynamicTraits), "|"),
            "custom regeneration remains seed deterministic")

        local iron = PNC.Types.NewRecord({
            id = "npc_iron", identitySeed = 9, vanillaTraits = {},
            dynamicTraits = { "pnc_ironnerves", "pnc_busyhands" },
        })
        iron.needs = { hunger = 0.8, hydration = 0.2, fatigue = 0.2 }
        local normalCondition = PNC.Types.NewRecord({
            id = "npc_condition_normal", identitySeed = 9, vanillaTraits = {},
            dynamicTraits = {},
        })
        normalCondition.needs = deepCopy(iron.needs)
        local ironRates = PNC.ConditionStats.GetRates(iron, "fighting")
        local normalRates = PNC.ConditionStats.GetRates(normalCondition, "fighting")
        T.truthy(ironRates.stress < normalRates.stress,
            "Iron Nerves reduces stress gain")
        T.truthy(ironRates.panic < normalRates.panic,
            "Iron Nerves reduces panic gain")
        PNC.ConditionStats.Update(iron, 1, "fighting", 1)
        T.truthy(iron.conditionStats.panic > 0, "fighting raises panic")
        PNC.ConditionStats.Update(iron, 1, "idle", 2)
        T.truthy(iron.conditionStats.boredom > 0, "idle time raises boredom")

        local hardy = PNC.Types.NewRecord({
            id = "npc_hardy", identitySeed = 4, vanillaTraits = {},
            dynamicTraits = { "pnc_hardy" },
        })
        local plain = PNC.Types.NewRecord({
            id = "npc_plain", identitySeed = 4, vanillaTraits = {},
            dynamicTraits = {},
        })
        local state = { hunger = 0, hydration = 0, fatigue = 0 }
        T.truthy(PNC.PlayerNeedsModel.GetRates(hardy, state, "idle").hunger
            < PNC.PlayerNeedsModel.GetRates(plain, state, "idle").hunger,
            "Hardy Constitution changes primary need rates")
    end)

    T.test("patience_mood_redundant_command", function()
        -- Smoke test for PatienceTracker, redundant commands, annoyance escalation,
        -- mood resolution, and mood/annoyance-driven .convo pool realization.
        -- uses shared kernel T
        T.addPackagePaths()

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return 10 end,
                getWorldAgeHours = function() return 240 end,
                getTimeOfDay = function() return 14 end,
            }
        end
        getClimateManager = function()
            return {
                isRaining = function() return false end,
                getRainIntensity = function() return 0 end,
                getFogIntensity = function() return 0 end,
                isSnowing = function() return false end,
                getTemperature = function() return 20 end,
            }
        end
        getSandboxOptions = function()
            return {
                getElecShutModifier = function() return 30 end,
                getWaterShutModifier = function() return 30 end,
                doesPowerGridExist = function() return true end,
            }
        end

        require "PNC/ConvoEngine/PatienceTracker"
        require "PNC/ConvoEngine/TokenFormatter"
        require "PNC/ConvoEngine/Lexicon"
        require "PNC/ConvoEngine/OfferRealizer"
        require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL").EnsureActiveLanguage()
        require "PNC/Semantics/PNC_SemanticBeatContext"

        local Patience = PNC.ConvoEngine.PatienceTracker
        local Catalog = PNC.ConvoEngine.ResponseCatalog
        local Lex = PNC.ConvoEngine.Lexicon
        local Offers = PNC.ConvoEngine.OfferRealizer
        local BC = PNC.Semantics.BeatContext

        -- 1. Redundant command detection from live orderKind (independent of previousAction)
        T.equal(Patience.IsRedundantCommand("FOLLOW", "follow"), true, "FOLLOW while following is redundant")
        T.equal(Patience.IsRedundantCommand("FOLLOW", "stay"), false, "FOLLOW while staying is not redundant")
        T.equal(Patience.IsRedundantCommand("STAY", "guard"), true, "STAY while guarding is redundant")
        T.equal(Patience.IsRedundantCommand("STAY", "follow"), false, "STAY while following is not redundant")
        T.equal(Patience.IsRedundantCommand("CAMP", "camp"), true, "CAMP while camping is redundant")
        T.equal(Patience.IsRedundantCommand("STOP", "none"), true, "STOP while idle is redundant")

        -- 2. Annoyance escalation, personality scaling, apology cooldown, and time decay
        Patience.Reset()
        local t0 = 10000

        local p1 = Patience.RecordTurn("npc_1", "player:a", {
            now = t0, intentKey = "FOLLOW", redundantCommand = true,
        })
        T.equal(p1.level, "mild", "1st redundant command reaches mild")
        T.equal(p1.repeatCount, 1, "repeatCount is 1")

        local p2 = Patience.RecordTurn("npc_1", "player:a", {
            now = t0 + 5000, intentKey = "FOLLOW", redundantCommand = true,
        })
        T.equal(p2.annoyed, true, "2nd redundant command makes NPC annoyed")
        T.equal(p2.repeatCount, 2, "repeatCount is 2")

        local p3 = Patience.RecordTurn("npc_1", "player:a", {
            now = t0 + 10000, intentKey = "FOLLOW", redundantCommand = true, playerRude = true,
        })
        T.equal(p3.fedUp, true, "3rd redundant + rude reaches fed_up")
        T.equal(p3.level, "fed_up", "level is fed_up")

        local p4 = Patience.RecordTurn("npc_1", "player:a", {
            now = t0 + 12000, intentKey = "APOLOGY", apology = true,
        })
        T.truthy(p4.score < p3.score, "apology reduces annoyance score")

        local p5 = Patience.Inspect("npc_1", "player:a", t0 + 200000)
        T.equal(p5.level, "calm", "annoyance decays back to calm over time")

        local pf = Patience.RecordTurn("npc_friendly", "player:a", {
            now = t0, intentKey = "FOLLOW", redundantCommand = true, socialStyle = "friendly",
        })
        local pa = Patience.RecordTurn("npc_aggro", "player:a", {
            now = t0, intentKey = "FOLLOW", redundantCommand = true, socialStyle = "aggressive",
        })
        T.truthy(pf.score < pa.score, "friendly NPC loses patience slower than aggressive NPC")

        -- 3. Mood resolution from conditionStats, needs, moods, and patience
        T.equal(Patience.ResolveMood({ conditionStats = { panic = 70 } }).primary, "panicked", "high panic -> panicked")
        T.equal(Patience.ResolveMood({ conditionStats = { pain = 60 } }).primary, "in_pain", "high pain -> in_pain")
        T.equal(Patience.ResolveMood({ needs = { boredom = 0.75 } }).primary, "bored", "high boredom -> bored")
        T.equal(Patience.ResolveMood({ needs = { hunger = 0.80 } }).primary, "hungry", "high hunger -> hungry")
        T.equal(Patience.ResolveMood({ socialStyle = "friendly", conditionStats = { stress = 0.05 } }).primary, "cheerful", "friendly + calm -> cheerful")
        T.equal(Patience.ResolveMood({}, { level = "fed_up", annoyed = true, fedUp = true, score = 85 }).primary, "fed_up", "fed_up overrides calm mood")

        -- 4. .convo pool selection, dynamic offers, BeatContext flattening, and mood lexicon
        Patience.Reset()
        BC.ResetRuntime()

        local vCheer = Catalog.Select("command.follow.redundant", {
            moodCheerful = true, stateAlreadyFollowing = true, npcAnnoyance = "calm",
        }, "cheer1")
        T.equal(vCheer and vCheer.id, "command.follow.redundant.cheerful", "cheerful redundant follow selected")

        local vFed = Catalog.Select("command.follow.redundant", {
            npcFedUp = true, npcAnnoyed = true, npcAnnoyance = "fed_up", stateAlreadyFollowing = true,
        }, "fed1")
        T.equal(vFed and vFed.id, "command.follow.redundant.fed_up", "fed_up redundant follow selected")

        local offers = Offers.BuildForPool("command.follow.redundant", {
            stateAlreadyFollowing = true, npcAnnoyed = true,
        })
        T.equal(#offers, 2, "offers include switch_stay and sorry_nag when annoyed")

        local speaker = {
            id = "npc_follow_ctx",
            orderKind = "follow",
            needs = { boredom = 0.8 },
        }
        local ctx = BC.Build(speaker, { isPlayer = true, name = "Alex" }, {
            now = 5000, commandAction = "FOLLOW", partnerKey = "player:alex",
        })
        local flat = BC.FlattenForSpeech(ctx)
        T.equal(flat.stateOrderKind, "follow", "BeatContext flattens stateOrderKind")
        T.equal(flat.stateAlreadyFollowing, true, "BeatContext flattens stateAlreadyFollowing")
        T.equal(flat.commandRedundant, true, "BeatContext flattens commandRedundant")
        T.equal(flat.moodPrimary, "bored", "BeatContext flattens moodPrimary")
        T.equal(flat.moodBored, true, "BeatContext flattens moodBored")

        local vBored = Catalog.Select("semantic.question.activity", flat, "bored1")
        T.equal(vBored and vBored.id, "semantic.question.activity.idle_bored", "bored NPC answers activity with bored line")

        local expanded = Lex.Expand("{?mood.opener} Right now I'm {state.job}{end}", {
            moodTired = true,
        }, { ["state.job"] = "standing guard" }, { salt = "exp1" })
        T.truthy(string.find(expanded, "standing guard", 1, true) ~= nil, "expanded line keeps job label: " .. tostring(expanded))

        print("pnc_patience_mood_redundant_command_smoke: ok")
    end)

    T.test("player_knowledge_commands", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")

        local function copy(value)
            if type(value) ~= "table" then return value end
            local result = {}
            for key, item in pairs(value) do result[key] = copy(item) end
            return result
        end

        local learned = false
        local commitSucceeds = false
        local disclosureCalls = 0
        local commits = 0
        local sent = { bootstrap = {}, presentation = {}, disclosure = {} }
        local context = {
            accountKey = "sp_slot_0", characterUUID = "char_one",
            entityKey = "player:sp_slot_0:char_one", bindingRevision = 4,
        }

        PNC = {
            Core = { DeepCopy = copy, Now = function() return 1000 end },
            PlayerContext = { Resolve = function() return copy(context), "resolved" end },
            PlayerCharacters = { Registry = {
                migration = { status = "complete" },
                uuidAliases = { char_old = "char_one" },
            } },
            Registry = { Get = function(id)
                return id == "npc_doyle" and {
                    id = id, name = "Doyle Wild",
                    affiliation = { factionID = "pinecrest" },
                } or nil
            end },
            Identity = { GetCharacterSummary = function(record)
                return { displayName = record.name }
            end },
            Factions = { GetPresentation = function()
                return { name = "Pinecrest Settlement" }
            end },
            ServerCommandRouter = {
                CanUseDebug = function() return true end,
            },
            NPCKnowledge = {
                Registry = { revision = 9 },
                GetDescriptor = function()
                    return learned and { value = "Doyle Wild" } or nil
                end,
                DiscoverTopicForPlayer = function()
                    disclosureCalls = disclosureCalls + 1
                    learned = true
                    return { revealed = { "identity.name" }, failures = {} }
                end,
                BuildPlayerSnapshotForPlayer = function(_, npcID)
                    return {
                        npcID = npcID, revision = learned and 2 or 1,
                        identity = { displayName = "Doyle Wild",
                            archetypeLabel = "Survivor" },
                        categories = learned and { { descriptors = {
                            { descriptorID = "identity.name", status = "confirmed",
                                value = "Doyle Wild" },
                        } } } or {},
                    }
                end,
                BuildKnownSnapshotsForPlayer = function(_, requestedNPCIDs)
                    local output = {}
                    if type(requestedNPCIDs) == "table" then
                        for index = 1, #requestedNPCIDs do
                            output[index] = {
                                npcID = requestedNPCIDs[index], revision = 1,
                                identity = { displayName = "RAW " .. index },
                                categories = {},
                            }
                        end
                        return output
                    end
                    for index = 1, 65 do
                        output[index] = {
                            npcID = "npc_" .. index, revision = 1,
                            identity = { displayName = "RAW " .. index },
                            categories = {},
                        }
                    end
                    return output
                end,
            },
            PersistenceCoordinator = { Commit = function()
                commits = commits + 1
                return commitSucceeds, commitSucceeds and "committed" or "disk_failed"
            end },
            Conversation = { Authority = { Internal = {
                ValidateLease = function(_, _, token)
                    return token == "lease:one", token == "lease:one"
                        and "validated" or "invalid_lease", { token = token }
                end,
            } } },
            Network = {
                SendPlayerBootstrap = function(_, payload)
                    sent.bootstrap[#sent.bootstrap + 1] = copy(payload)
                end,
                SendNPCPresentation = function(_, payload)
                    sent.presentation[#sent.presentation + 1] = copy(payload)
                end,
                SendKnowledgeDisclosure = function(_, payload)
                    sent.disclosure[#sent.disclosure + 1] = copy(payload)
                end,
            },
        }

        T.load(SERVER .. "Knowledge/PNC_PlayerKnowledgeCommands.lua")
        local Commands = PNC.PlayerKnowledgeCommands

        local unknown = Commands.HandlePresentation({}, {
            requestID = "present:1", npcID = "npc_doyle",
        })
        T.equal(unknown.state, "unknown", "unknown projection is authoritative")
        T.equal(unknown.canAskName, true, "unknown projection allows name question")
        T.equal(unknown.snapshot.identity.displayName, nil,
            "unknown projection does not leak raw NPC name")

        local failed = Commands.HandleDisclosure({}, {
            requestID = "disclose:1", npcID = "npc_doyle", topicID = "identity_name",
            conversationToken = "lease:one",
            origin = "debug",
        })
        T.equal(failed.success, false, "failed commit rejects disclosure")
        T.equal(failed.responseText, nil, "failed commit cannot display introduction")
        T.equal(disclosureCalls, 1, "failed attempt records fact once")
        local pending = Commands.HandlePresentation({}, {
            requestID = "present:2", npcID = "npc_doyle",
        })
        T.equal(pending.state, "error", "dirty disclosure stays gated")
        T.equal(pending.reason, "knowledge_commit_pending", "pending commit is diagnosable")

        commitSucceeds = true
        local retried = Commands.HandleDisclosure({}, {
            requestID = "disclose:1", npcID = "npc_doyle", topicID = "identity_name",
            conversationToken = "lease:one",
            origin = "debug",
        })
        T.truthy(retried.success, "retry succeeds after durable commit")
        T.equal(disclosureCalls, 1, "retry does not duplicate learned evidence")
        T.equal(retried.responseText,
            "I'm Doyle Wild.",
            "response text is supplied by authority after commit")
        T.equal(retried.presentation.state, "known", "committed projection is known")

        local replay = Commands.HandleDisclosure({}, {
            requestID = "disclose:1", npcID = "npc_doyle", topicID = "identity_name",
            conversationToken = "lease:one",
            origin = "debug",
        })
        T.truthy(replay.success and replay.replayed == true,
            "successful request ID is idempotently replayed")
        T.equal(commits, 2, "replay does not perform a third commit")

        sent.bootstrap = {}
        local bootstrap = Commands.HandleBootstrap({}, { requestID = "bootstrap:1" })
        T.equal(#sent.bootstrap, 3, "large bootstrap is chunked")
        T.equal(sent.bootstrap[1].chunkIndex, 1, "first bootstrap chunk index")
        T.equal(sent.bootstrap[3].chunkCount, 3, "bootstrap chunk count")
        T.equal(sent.bootstrap[3].state, "known", "last bootstrap chunk completes")
        T.equal(sent.bootstrap[1].snapshots[1].identity.displayName, nil,
            "bootstrap also strips undisclosed raw names")
        T.equal(bootstrap.context.characterUUID, "char_one", "bootstrap binds context")

        sent.bootstrap = {}
        local scoped = Commands.HandleBootstrap({}, {
            requestID = "bootstrap:live",
            scope = "live",
            npcIDs = { "npc_live_1", "npc_live_2" },
        })
        T.equal(#sent.bootstrap, 1, "live bootstrap remains one batched response")
        T.equal(#scoped.snapshots, 2, "live bootstrap returns only requested NPCs")
        T.equal(scoped.snapshots[1].npcID, "npc_live_1",
            "live bootstrap preserves requested identity")
        T.equal(scoped.scope, "live", "live bootstrap echoes merge scope")

        sent.bootstrap = {}
        local interested = Commands.HandleBootstrap({}, {
            requestID = "bootstrap:interest",
            scope = "interest",
            npcIDs = { "npc_live_2" },
        })
        T.equal(#sent.bootstrap, 1, "interest bootstrap remains batched")
        T.equal(#interested.snapshots, 1,
            "interest bootstrap returns only consumer-requested NPCs")
        T.equal(interested.scope, "interest",
            "interest bootstrap echoes non-destructive merge scope")

        sent.bootstrap = {}
        local malformedInterest = Commands.HandleBootstrap({}, {
            requestID = "bootstrap:interest:malformed",
            scope = "interest",
        })
        T.equal(#malformedInterest.snapshots, 0,
            "malformed scoped request cannot fall back to every known NPC")
    end)

    T.test("portable_social_convergence", function()
        -- uses shared kernel T
        T.load("tests/support/npc_foundation_fixture.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Travel/PNC_Travel.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipTypes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipStates.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipMath.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_SocialEventDefinitions.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreSocial.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Interaction/Relations.lua")
        T.load("ProjectHoomans", "shared", "PNC/ConvoEngine/Interaction/Evidence.lua")
        T.load("ProjectHoomans", "shared", "PNC/Conversation/Memory/PNC_ConversationMemory.lua")
        T.load("ProjectHoomans", "server", "PNC/Social/PNC_RelationshipService.lua")

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local pncPolicyReg = require "PNC/SocialPolicy/Registry"
        local dtOk, dtPolicyReg = pcall(require, "DTCommon/SocialPolicy/Registry")
        if not dtOk then
            local savedPath = package.path
            package.path = "../DynamicTrading/Contents/mods/DTCommon/common/media/lua/shared/?.lua;" .. package.path
            dtOk, dtPolicyReg = pcall(require, "DTCommon/SocialPolicy/Registry")
            package.path = savedPath
        end
        if not dtOk or type(dtPolicyReg) ~= "table" then
            dtPolicyReg = {
                schema = "psychopatz.social-policy.runtime-plan.v1",
                owner = "DTCommon",
                package = "dynamic_trading.social_policy",
                events = {
                    ["trade.fair_high_value"] = {
                        id = "trade.fair_high_value",
                        owner = "DTCommon",
                        retentionClass = "LONG",
                        salience = 145,
                        decayPerDay = 0.03,
                        consolidationFamily = "dt:trade:high_value",
                        maxConsolidatedApproval = 25,
                        maxConsolidatedRespect = 15,
                        maxConsolidatedFamiliarity = 25,
                        approvalDelta = 2,
                        respectDelta = 1,
                        familiarityDelta = 2,
                    },
                },
                aliases = {},
            }
        end
        CoreActors.SocialPolicy.RegisterRegistry(pncPolicyReg)
        CoreActors.SocialPolicy.RegisterRegistry(dtPolicyReg)

        -- 1. Verify CodeBuilder PNC/SocialPolicy registry synchronized into PNC.SocialEventDefinitions
        T.equal(PNC.SocialEventDefinitions.treated_wound.targetMemory.retentionClass, "LONG",
            "CodeBuilder retentionClass hydrated on PNC_SocialEventDefinitions")
        T.equal(PNC.SocialEventDefinitions.saved_from_incapacitation.targetMemory.salience, 245,
            "CodeBuilder salience hydrated on PNC_SocialEventDefinitions")

        -- 2. Verify cross-adopter DT trade -> Hoomans Recalculate -> SyncToCore preservation
        local registry = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry

        local actor = assert(registry:Create({
            actorId = "actor:p4:shared_npc",
            identitySeed = "p4-shared-seed",
            providerLease = { leaseID = "lease:p4:1", provider = "ProjectHoomans", owner = "ProjectHoomans" },
        }))

        local playerKey = "player:sp_slot_1:char_p4"
        local updatedSocial = assert(CoreActors.Social.RecordAuthorizedEvent(actor.social, {
            targetKey = playerKey,
            eventID = "dt:trade:p4_1",
            type = "trade.fair_high_value",
            createdAt = 100,
            authority = "server",
            authorized = true,
        }))
        actor = assert(registry:Commit(actor.actorId, { social = updatedSocial }, actor.revision))

        local hoomansRecord = {
            id = "actor:p4:shared_npc",
            coreActorID = "actor:p4:shared_npc",
            alive = true,
            identitySeed = 42,
            archetypeID = "General",
            social = PNC.Persistence.CoreSocial.FromCoreSocial(actor.social),
        }
        PNC.Registry = PNC.Registry or {}
        PNC.Registry.Get = function(id)
            if id == hoomansRecord.id then return hoomansRecord end
            return nil
        end
        PNC.Registry.MarkDirty = function() end
        PNC.Core = PNC.Core or {}
        PNC.Core.IsAuthority = function() return true end

        local relBefore = assert(PNC.Relationships.Get(hoomansRecord.id, playerKey))
        T.equal(relBefore.approval, 2, "DT fair_high_value approval preserved in Hoomans")
        T.equal(relBefore.respect, 1, "DT fair_high_value respect preserved in Hoomans")

        -- Hoomans recalculates relationship and adds a Hoomans memory
        local recalcOk, recalcReason = PNC.Relationships.Recalculate(hoomansRecord.id, playerKey, 100)
        T.truthy(recalcOk, recalcReason)
        local recalculated = assert(PNC.Relationships.Get(hoomansRecord.id, playerKey))
        T.equal(recalculated.approval, 2, "Recalculate preserves DT trade approval")
        T.equal(recalculated.respect, 1, "Recalculate preserves DT trade respect")

        local added, addReason = PNC.Relationships.AddMemory(hoomansRecord.id, playerKey, {
            id = "hoomans:treated:p4_1",
            type = "treated_wound",
            aboutKey = playerKey,
            createdAt = 105,
            approvalEffect = 4,
            respectEffect = 2,
            strength = 1,
            decayPerDay = 0.05,
            retentionClass = "LONG",
        })
        T.truthy(added, addReason)

        local finalActor = assert(registry:Get(hoomansRecord.id))
        local finalCoreRel = assert(CoreActors.Social.Get(finalActor.social, playerKey))
        -- trade.fair_high_value (createdAt=100, decayPerDay=0.03) lazily decays over 5h to 2 * (1 - 0.03*5/24) = 1.9875 + 4 = 5.9875
        T.truthy(math.abs(finalCoreRel.approval - 5.9875) < 0.001,
            "Core converges DT (+2 lazily decayed 5h) + Hoomans (+4) = 5.9875")
        T.truthy(math.abs(finalCoreRel.respect - 2.99375) < 0.001,
            "Core converges DT (+1 lazily decayed 5h) + Hoomans (+2) = 2.99375")
        T.equal(#finalCoreRel.memories, 2, "Both DT trade and Hoomans memories retained")
        T.equal(finalCoreRel.baselineApproval, 0, "baselineApproval moved to first-class Core field")
        T.equal(finalCoreRel.extensions.ProjectHoomans.baselineApproval, nil,
            "baselineApproval no longer duplicated in ProjectHoomans extension")

        -- 3. Verify QuerySemanticEvidence surfaces BOTH Hoomans and DT trade memories via Core SocialPolicy
        local evidenceRows = PNC.Relationships.QuerySemanticEvidence(
            hoomansRecord.id, playerKey, hoomansRecord.id, 106, {}
        )
        T.truthy(#evidenceRows >= 2, "QuerySemanticEvidence projects both Hoomans and DT memories")

        -- 4. Verify EntityRef supports canonical actor keys while keeping malformed 2-segment player key rejected
        T.truthy(PNC.EntityRef.Parse("actor:dt:world:7"), "EntityRef parses actor:*")
        T.truthy(PNC.EntityRef.Parse("npc:colon:id"), "EntityRef parses colon npc:*")
        T.equal(PNC.EntityRef.Parse("player:Patrick"), nil, "malformed 2-segment player key still rejected")

        -- 5. Verify single persisted generic social authority (P10 / H7)
        local p10Actor = assert(registry:Create({
            actorId = "actor:p10:single_auth",
            identitySeed = "p10-single-auth-seed",
            providerLease = { leaseID = "lease:p10:1", provider = "ProjectHoomans", owner = "ProjectHoomans" },
        }))
        local dtP10Social = assert(CoreActors.Social.RecordAuthorizedEvent(p10Actor.social, {
            targetKey = playerKey,
            eventID = "dt:trade:p10_1",
            type = "trade.fair_high_value",
            createdAt = 100,
            authority = "server",
            authorized = true,
        }))
        p10Actor = assert(registry:Commit(p10Actor.actorId, { social = dtP10Social }, p10Actor.revision))

        local p10Record = assert(PNC.Types.NewRecord({
            id = "actor:p10:single_auth",
            coreActorID = "actor:p10:single_auth",
            displayName = "P10 Authority NPC",
            identitySeed = 731,
            archetypeID = "parity_merchant",
            tacticalClass = "neutral",
            x = 10,
            y = 20,
            z = 0,
            equipment = { worn = {}, attached = {} },
        }))
        PNC.Registry.Data = PNC.Registry.Data or {}
        PNC.Registry.Data[p10Record.id] = p10Record
        PNC.Registry.Get = function(id)
            if id == hoomansRecord.id then return hoomansRecord end
            return PNC.Registry.Data[tostring(id)]
        end

        local syncFromOk, syncFromErr = PNC.Persistence.CoreSocial.SyncFromCore(p10Record, PsychopatzCore)
        T.truthy(syncFromOk, syncFromErr)

        local baseOk, baseErr = PNC.Relationships.SetInitialBaseline(
            p10Record.id, playerKey, { approval = 5, respect = 3 }, 105
        )
        T.truthy(baseOk, baseErr)

        local p10Added, p10AddErr = PNC.Relationships.AddMemory(p10Record.id, playerKey, {
            id = "hoomans:treated:p10_1",
            type = "treated_wound",
            aboutKey = playerKey,
            createdAt = 105,
            approvalEffect = 6,
            respectEffect = 4,
            strength = 1,
            decayPerDay = 0.05,
            retentionClass = "LONG",
        })
        T.truthy(p10Added, p10AddErr)

        local bondOk, bondErr = PNC.Relationships.SetDurableBond(
            p10Record.id, playerKey, { class = "friend" }, 105, "relationship_milestone"
        )
        T.truthy(bondOk, bondErr)

        local intOk, intErr = PNC.Relationships.RecordInteraction(p10Record.id, playerKey, {
            eventID = "p10:int:1",
            interactionType = "conversation",
            worldAgeHours = 105,
            applied = true,
        })
        T.truthy(intOk, intErr)

        p10Record.social.morale = 17
        p10Record.social.moraleBaseline = 4
        p10Record.social.conduct.evidence = {
            {
                id = "conduct:p10:1",
                eventID = "social:p10:1",
                eventType = "treated_wound",
                actorKey = "npc:" .. p10Record.id,
                subjectKey = playerKey,
                createdAt = 105,
                lastEvaluatedAt = 105,
                effects = { compassion = 5 },
                strength = 1,
                decayPerDay = 0,
                permanent = true,
                visibility = "public",
                shareable = true,
            },
        }
        local syncP10Ok, syncP10Err = PNC.Persistence.CoreSocial.SyncToCore(p10Record, PsychopatzCore)
        T.truthy(syncP10Ok, syncP10Err)

        local coreActorAfterP10 = assert(registry:Get(p10Record.id))
        local coreEncoded = assert(CoreActors.Persistence.EncodeActor(coreActorAfterP10))
        local pncPayload = assert(PNC.Persistence.SerializeRecord(p10Record))

        -- PNC save envelope keeps ONLY PNC-specific extensions; zero generic social graph!
        T.equal(pncPayload.social.authority, "core", "PNC social envelope records core authority")
        T.equal(pncPayload.social.coreSocialMigrationVersion, nil, "PNC social envelope omits retired migration version")
        T.equal(pncPayload.social.relationships, nil, "PNC save payload omits generic relationships table")
        T.equal(pncPayload.social.recentEventIDs, nil, "PNC save payload omits generic recentEventIDs")
        T.equal(pncPayload.social.personality, nil, "PNC save payload omits generic personality")
        T.equal(pncPayload.social.revision, nil, "PNC save payload omits generic social revision")
        T.equal(pncPayload.social.morale, 17, "PNC save payload preserves morale")
        T.equal(pncPayload.social.moraleBaseline, 4, "PNC save payload preserves moraleBaseline")
        T.truthy(pncPayload.social.conduct and #pncPayload.social.conduct.evidence == 1,
            "PNC save payload preserves conduct evidence")
        T.equal(pncPayload.social.conduct.scores, nil, "PNC save payload omits derived conduct scores")
        T.equal(pncPayload.social.relationshipExtensions[playerKey].bond.class, "friend",
            "PNC save payload preserves durable bond extension")
        T.equal(#pncPayload.social.relationshipExtensions[playerKey].interactionJournal, 1,
            "PNC save payload preserves interaction journal extension")

        -- Core payload holds the single authoritative generic relationship and actor-level memoryBank
        local coreP10Rel = coreEncoded.social.relationships[playerKey]
        T.truthy(coreP10Rel, "Core actor social carries canonical directed relationship")
        T.equal(coreP10Rel.baselineApproval, 5, "Core actor persists baselineApproval once")
        T.equal(coreP10Rel.baselineRespect, 3, "Core actor persists baselineRespect once")
        T.equal(coreP10Rel.memories, nil, "Core relationship omits embedded memories array")
        local coreP10Memories = CoreActors.Social.GetMemoriesForTarget(coreEncoded.social, playerKey)
        T.equal(#coreP10Memories, 2, "Core actor persists both DT and Hoomans memories once in memoryBank")

        -- Strip ProjectHoomans extension from Core save and verify full reload reconstructs from Core + PNC envelope
        local savedCoreActor = assert(registry:Get(p10Record.id))
        savedCoreActor.social.extensions.ProjectHoomans = nil
        savedCoreActor.social.relationships[playerKey].extensions.ProjectHoomans = nil
        local savedCoreJson = assert(CoreActors.Persistence.SerializeRegistry({ savedCoreActor }, registry.revision))

        local freshReg = CoreActors.NewRegistry()
        T.truthy(freshReg:Load(savedCoreJson), "Reload stripped Core registry")
        PsychopatzCore.Actors.DefaultRegistry = freshReg

        local reloadedP10 = assert(PNC.Persistence.DeserializeRecord(pncPayload, p10Record.id))
        T.truthy(reloadedP10.social, "Reloaded record reconstructs ephemeral runtime social view")
        T.equal(reloadedP10.social.morale, 17, "Reloaded record restores PNC morale independently")
        T.equal(reloadedP10.social.moraleBaseline, 4, "Reloaded record restores PNC moraleBaseline independently")
        T.truthy(reloadedP10.social.conduct.scores and reloadedP10.social.conduct.scores.compassion > 0,
            "Reloaded record rebuilds conduct scores from PNC conduct evidence")
        local reloadedRel = reloadedP10.social.relationships[playerKey]
        T.truthy(reloadedRel, "Reloaded record reconstructs relationship view")
        T.equal(reloadedRel.approval, coreP10Rel.approval, "Reloaded approval comes from Core authority")
        T.equal(reloadedRel.baselineApproval, 5, "Reloaded baselineApproval comes from Core authority")
        T.equal(#reloadedRel.memories, 2, "Reloaded memories come from Core authority")
        T.equal(reloadedRel.bond.class, "friend", "Reloaded bond comes from PNC extension envelope")
        T.equal(#reloadedRel.interactionJournal, 1, "Reloaded interactionJournal comes from PNC extension envelope")

        PsychopatzCore.Actors.DefaultRegistry = registry
    end)

    T.test("portrait_summary", function()
        -- uses shared kernel T
        local ROOT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")

        local function deepCopy(value)
            local output
            local key
            if type(value) ~= "table" then return value end
            output = {}
            for key, value in pairs(value) do
                output[key] = deepCopy(value)
            end
            return output
        end

        local coreAppearance = {
            schemaVersion = 2,
            mode = "authored",
            authority = "authored",
            variants = {
                male = { { "Base.Shirt_FormalWhite", "Base.Trousers" } },
                female = { { "Base.Shirt_FormalWhite", "Base.Trousers" } },
            },
            spawnOutfit = {
                male = "PNCCompanionMale",
                female = "PNCCompanionFemale",
            },
        }

        PNC = {
            Core = {
                DeepCopy = deepCopy,
            },
            Archetypes = {
                Get = function()
                    return {
                        id = "General",
                        label = "General",
                        allowedJobs = {},
                        appearance = coreAppearance,
                    }
                end,
                GetColonistDefaults = function() return { "General" } end,
                GetHostileDefaults = function() return { "General" } end,
            },
            Types = {
                NormalizeTacticalClass = function(value) return value or "colonist" end,
            },
        }

        T.load(ROOT .. "Identity/PNC_Identity.lua")
        T.load(ROOT .. "Identity/PNC_Identity_Profile.lua")
        PNC.Identity.GetCoreArchetypePlan = function(record)
            return {
                archetypeID = "General",
                appearance = coreAppearance,
                appearanceItems = { "Base.Shirt_FormalWhite", "Base.Trousers" },
                spawnOutfit = coreAppearance.spawnOutfit,
            }
        end
        T.load(ROOT .. "Identity/PNC_Identity_Portrait.lua")

        local record = {
            id = "npc_portrait_summary",
            name = "Portrait NPC",
            identitySeed = 44,
            archetypeID = "General",
            tacticalClass = "colonist",
            isFemale = false,
            identity = {
                seed = 44,
                displayName = "Portrait NPC",
                archetypeID = "General",
                archetypeLabel = "General",
                isFemale = false,
                survivor = {
                    skinTexture = "MaleBody03",
                    hairModel = "Short",
                    beardModel = "Goatee",
                    hairColor = { r = 0.2, g = 0.1, b = 0.05 },
                },
            },
            equipment = {
                worn = {
                    Hat = "Base.Hat_HardHat",
                    Mask = "Base.Hat_DustMask",
                    Jacket = "Base.Jacket_WhiteTINT",
                    Shirt = "Base.Shirt_FormalWhite",
                },
                wornVisuals = {
                    Jacket = {
                        fullType = "Base.Jacket_WhiteTINT",
                        textureChoice = 2,
                        tint = { r = 0.7, g = 0.8, b = 0.9 },
                    },
                },
            },
            runtime = {},
        }

        local portrait = T.truthy(PNC.Identity.BuildPortraitSummary(record))
        T.truthy(PNC.Identity.BuildPortraitSummary(record) == portrait,
            "unchanged portrait summary was rebuilt instead of cached")
        T.equal(portrait.faceOnly, true, "portrait summary face-only flag")
        T.equal(portrait.identitySeed, 44, "portrait identity seed")
        T.truthy((tonumber(portrait.revision) or 0) > 0,
            "portrait summary revision was not generated")
        T.equal(portrait.appearance.hairModel, "Short",
            "portrait hair model")
        T.equal(portrait.equipment.worn.Hat, "Base.Hat_HardHat",
            "portrait did not retain the current worn loadout")
        T.equal(portrait.equipment.wornVisuals.Jacket.textureChoice, 2,
            "portrait did not retain the current clothing visual choice")
        T.truthy(type(portrait.appearance.outfitItems) == "table",
            "portrait did not retain its bounded fallback outfit")

        record.equipment.worn.Hat = "Base.Hat_Beret"
        local changedPortrait = PNC.Identity.BuildPortraitSummary(record)
        T.truthy(changedPortrait ~= portrait,
            "equipment-only change did not invalidate the portrait")
        T.equal(changedPortrait.equipment.worn.Hat, "Base.Hat_Beret",
            "portrait cache kept the stale hat")

        local normalized = PNC.Identity.NormalizePortraitSummary({
            id = "oversized",
            identitySeed = 9,
            appearance = {
                hairModel = string.rep("H", 200),
            },
            equipment = {
                worn = {
                    Hat = "Base.Hat_HardHat",
                    Mask = "Base.Hat_DustMask",
                },
            },
        })
        T.equal(normalized.equipment.worn.Hat, "Base.Hat_HardHat",
            "normalized portrait discarded clothing metadata")
        T.truthy(#normalized.appearance.hairModel <= 128,
            "portrait appearance string was not bounded")
    end)

    T.test("portrait_surface_parity_and_cache", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.load("tests/support/npc_foundation_fixture.lua")

        -- Provide minimal ISUI stubs so PsychopatzPortraitPanel_DescriptorSupport
        -- can be loaded directly to verify content-addressed cache keys.
        ISUI3DModel = ISUI3DModel or {
            derive = function(_, name)
                return { __name = name }
            end,
        }
        package.preload["ISUI/ISUI3DModel"] = function() return ISUI3DModel end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorPresentation = require
            "PsychopatzCore/Actors/PsychopatzActorPresentation"
        local DescriptorSupport = require
            "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_DescriptorSupport"
        local SurvivorWorldClient = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"

        local registry = Actors.NewRegistry()
        local dirtyReasons = {}
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.Actors.DefaultRegistry = registry
        PsychopatzCore.SurvivorWorldClient = SurvivorWorldClient
        PsychopatzCore.ActorProjectionSync = {
            MarkDirty = function(reason)
                dirtyReasons[#dirtyReasons + 1] = tostring(reason or "")
                return true
            end,
        }

        PNC = PNC or {}
        PNC.Core = PNC.Core or {}
        PNC.Core.IsAuthority = function() return true end
        PNC.Core.IsClientOnly = function() return false end
        PNC.Core.Now = function() return 5000 end
        PNC.Registry = {
            Data = {},
            MarkDirty = function() end,
            Get = function(id) return PNC.Registry.Data[tostring(id)] end,
            GetLiveZombie = function() return nil end,
        }
        PNC.Network = {
            ClientState = {
                snapshots = {},
                npcPresentations = {},
            },
        }
        PNC.Persistence = PNC.Persistence or {}

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Identity/PNC_Identity_Portrait.lua")
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")

        PNC.Identity.GetCharacterSummary = function(rec)
            return {
                identitySeed = rec.identitySeed or 1,
                isFemale = rec.isFemale == true,
            }
        end
        PNC.Identity.NormalizeSeed = function(seed) return tonumber(seed) or 1 end
        PNC.Identity.HashText = function(text)
            local h = 17
            for i = 1, #text do
                h = (h * 31 + string.byte(text, i)) % 2147483647
            end
            return h
        end
        PNC.Identity.RollAppearance = function(rec)
            return rec.appearance or {}
        end

        local CoreProvider = PNC.Persistence.CoreProvider
        local ClientPortraitSpec = T.load(
            "ProjectHoomans", "client", "PNC/UI/PNC_ClientPortraitSpec.lua"
        )

        -- 1. Adopted female NPC preserves gender and appearance in Core (never flipped
        --    to male or replaced with a random Core face).
        local record = {
            id = "npc:myrna:1",
            name = "Myrna Patz",
            displayName = "Myrna Patz",
            identitySeed = 918273,
            isFemale = true,
            identity = {
                displayName = "Myrna Patz",
                isFemale = true,
                survivor = {
                    forename = "Myrna",
                    surname = "Patz",
                    skinTexture = "FemaleBody02",
                    hairModel = "Long2",
                    hairColor = { r = 0.45, g = 0.22, b = 0.12, a = 1 },
                },
            },
            appearance = {
                skinTexture = "FemaleBody02",
                skinColor = { r = 1, g = 1, b = 1, a = 1 },
                hairModel = "Long2",
                hairColor = { r = 0.45, g = 0.22, b = 0.12, a = 1 },
                outfitItems = { "Base.Shirt_FormalWhite" },
            },
            equipment = {
                worn = {
                    Torso1 = "Base.Jacket_Varsity",
                    Hat = "Base.Hat_BeanieHat",
                },
                wornVisuals = {
                    Torso1 = {
                        fullType = "Base.Jacket_Varsity",
                        tint = { r = 0.8, g = 0.1, b = 0.1, a = 1 },
                    },
                },
                attached = {},
            },
            x = 100,
            y = 200,
            z = 0,
            runtime = {},
        }
        PNC.Registry.Data[record.id] = record

        local adopted, adoptErr = CoreProvider.EnsureActor(record, PsychopatzCore)
        T.truthy(adopted, adoptErr)
        local canonical = registry:Get(record.id)
        T.equal(canonical.identity.gender, "female",
            "Core adoption preserves isFemale=true as female gender")
        T.equal(canonical.appearance.resolved.hairModel, "Long2",
            "Core adoption preserves Hoomans hairModel")
        T.equal(canonical.appearance.resolved.skinTexture, "FemaleBody02",
            "Core adoption preserves Hoomans skinTexture")

        -- 2. Map hover and conversation both use PNC.ClientPortraitSpec and produce
        --    identical specs and identical Descriptor cache keys, even if Core's
        --    entry.portrait is stale or missing wornVisuals.
        local staleCoreEntry = {
            actorID = record.id,
            revision = canonical.revision,
            portrait = ActorPresentation.BuildPortrait(canonical),
        }
        staleCoreEntry.portrait.face.hairModel = "StaleWrongHair"
        staleCoreEntry.portrait.equipment = { worn = { Torso1 = "Base.Tshirt_Default" } }

        local hoverSpec = ClientPortraitSpec.Build(staleCoreEntry, {
            faceOnly = true,
            includeCurrentClothing = true,
            clothingMode = "current",
            coreFallback = SurvivorWorldClient.GetPortraitSpec,
        })
        local convoSpec = ClientPortraitSpec.Build({ id = record.id, record = record }, {
            id = record.id,
            record = record,
            faceOnly = true,
            includeCurrentClothing = true,
            clothingMode = "current",
        })

        T.truthy(hoverSpec and convoSpec, "both surfaces built portrait specs")
        T.equal(hoverSpec.isFemale, true, "hover portrait preserves female gender")
        T.equal(hoverSpec.appearance.hairModel, "Long2",
            "hover portrait uses live Hoomans hair instead of stale Core projection")
        T.equal(hoverSpec.equipment.worn.Torso1, "Base.Jacket_Varsity",
            "hover portrait uses live Hoomans worn clothing")
        T.equal(hoverSpec.equipment.wornVisuals.Torso1.tint.r, 0.8,
            "hover portrait preserves wornVisuals item tint")

        local hoverKey = DescriptorSupport.Key(hoverSpec)
        local convoKey = DescriptorSupport.Key(convoSpec)
        T.equal(hoverKey, convoKey,
            "hover and conversation share the exact same SurvivorDesc cache key")

        -- 3. Changing NPC looks or worn item tint invalidates the key AND syncs
        --    updated appearance/identity back to Core.
        record.appearance.hairModel = "Bob"
        record.identity.survivor.hairModel = "Bob"
        record.equipment.worn.Torso1 = "Base.HoodieDOWN_WhiteTINT"
        record.equipment.wornVisuals.Torso1 = {
            fullType = "Base.HoodieDOWN_WhiteTINT",
            tint = { r = 0.1, g = 0.2, b = 0.9, a = 1 },
        }

        local updatedHoverSpec = ClientPortraitSpec.Build(staleCoreEntry, {
            faceOnly = true,
            includeCurrentClothing = true,
            clothingMode = "current",
            coreFallback = SurvivorWorldClient.GetPortraitSpec,
        })
        local updatedConvoSpec = ClientPortraitSpec.Build({ id = record.id, record = record }, {
            id = record.id,
            record = record,
            faceOnly = true,
            includeCurrentClothing = true,
            clothingMode = "current",
        })
        local updatedHoverKey = DescriptorSupport.Key(updatedHoverSpec)
        local updatedConvoKey = DescriptorSupport.Key(updatedConvoSpec)
        T.truthy(updatedHoverKey ~= hoverKey,
            "changing hair/clothes/tint produces a new Descriptor cache key")
        T.equal(updatedHoverKey, updatedConvoKey,
            "updated hover and conversation still share one Descriptor cache key")
        T.equal(updatedHoverSpec.appearance.hairModel, "Bob",
            "hover portrait immediately reflects updated hairModel")
        T.equal(updatedHoverSpec.equipment.worn.Torso1, "Base.HoodieDOWN_WhiteTINT",
            "hover portrait immediately reflects updated clothing")

        local syncOk, syncRes = CoreProvider.SyncPromotedCoreActorToCore(
            record, PsychopatzCore
        )
        T.truthy(syncOk, tostring(syncRes))
        local syncedCanonical = registry:Get(record.id)
        T.equal(syncedCanonical.appearance.resolved.hairModel, "Bob",
            "SyncPromotedCoreActorToCore syncs updated appearance into Core")
        T.equal(syncedCanonical.identity.survivor.hairModel, "Bob",
            "SyncPromotedCoreActorToCore syncs updated survivor identity into Core")
        T.equal(dirtyReasons[#dirtyReasons], "core_actor_presentation_sync",
            "appearance/identity sync marks ActorProjectionSync dirty")

        -- 4. Pure Core actor without a Hoomans record still falls back cleanly to
        --    SurvivorWorldClient.GetPortraitSpec with matching id/identitySeed/revision.
        local pureActor, pureErr = registry:Ensure({
            actorId = "core:abstract:1",
            ownerMod = "PsychopatzCore",
            identitySeed = 555,
            isFemale = true,
            displayName = "Core Wanderer",
            archetypeID = "core.survivor",
            world = { location = { position = { x = 10, y = 20, z = 0 } } },
        })
        T.truthy(pureActor, pureErr)
        local pureEntry = {
            actorID = "core:abstract:1",
            revision = pureActor.revision,
            portrait = ActorPresentation.BuildPortrait(pureActor),
        }
        local pureSpec = ClientPortraitSpec.Build(pureEntry, {
            coreFallback = SurvivorWorldClient.GetPortraitSpec,
        })
        T.truthy(pureSpec, "pure Core actor falls back to SurvivorWorldClient spec")
        T.equal(pureSpec.id, "core:abstract:1", "Core fallback populates spec.id")
        T.equal(pureSpec.identitySeed, 555, "Core fallback preserves identitySeed")
        T.equal(pureSpec.isFemale, true, "Core fallback preserves female gender")
        T.equal(pureSpec.revision, pureActor.revision,
            "Core fallback preserves actor revision for hover change tracking")
    end)

    T.test("radio_discovery_knowledge", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Knowledge/")
        PNC = {}
        T.load(ROOT .. "PNC_KnowledgeRegistry.lua")
        T.load(ROOT .. "PNC_KnowledgeBuiltins.lua")

        local source = PNC.KnowledgeEvidenceSources.Get("radio_disclosure")
        T.truthy(source, "radio introductions have a registered evidence source")
        T.equal(source.reliability, 1,
            "radio introductions preserve authoritative fact reliability")
        T.equal(source.mayConfirm, true,
            "radio-disclosed faction facts remain authoritative")
        T.equal(source.bypassDiscovery, true,
            "radio faction disclosures do not require a face-to-face discovery path")
        T.equal(PNC.KnowledgeDescriptors.Get("identity.name").presentation.topicID,
            "identity_name", "radio identity uses the name knowledge topic")
        T.equal(PNC.KnowledgeDescriptors.Get("faction.identity").presentation.topicID,
            "faction", "radio faction uses the faction knowledge topic")
    end)

    T.test("ranged_trait_resolution", function()
        -- uses shared kernel T
        PNC = {
            Core = {
                IsAuthority = function() return true end,
            },
            Const = {
                RANGED_RANGE = 8.5,
            },
            Skills = {
                GetLevel = function() return 0 end,
            },
            CombatResolution = {},
        }

        local Registry = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitRegistry.lua")
        local Effects = T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitEffects.lua")
        T.load(
            "ProjectHoomans", "shared", "PNC/Core/Traits/PNC_NPCTraitDefinitions.lua")
        local Resolution = T.load(
            "ProjectHoomans", "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_RangedOutcome.lua")

        local neutral = {
            npcTraits = {},
            dynamicTraits = {},
            runtime = { combatAim = { confidence = 0.80 } },
        }
        local triggerHappy = {
            npcTraits = { pnc_trigger_happy = true },
            dynamicTraits = {},
            runtime = { combatAim = { confidence = 0.80 } },
        }
        local target = { kind = "zombie", distSq = 9, x = 3, y = 0 }

        local neutralModifiers = Effects.ResolveFirearmModifiers(neutral)
        local triggerModifiers = Effects.ResolveFirearmModifiers(triggerHappy)
        local neutralCooldown = Resolution.GetRangedCooldown(
            neutral, 1800, neutralModifiers)
        local triggerCooldown = Resolution.GetRangedCooldown(
            triggerHappy, 1800, triggerModifiers)
        T.near(neutralCooldown, 1800, 0.0001,
            "neutral NPC keeps the base ranged cooldown")
        T.near(triggerCooldown, 1440, 0.0001,
            "trigger happy NPC gets a shorter ranged cooldown")

        local neutralProfile = Resolution.BuildRangedShotProfile(neutral, target, {
            modifiers = neutralModifiers,
            aimConfidence = 0.80,
            pressureCount = 0,
        })
        local triggerProfile = Resolution.BuildRangedShotProfile(triggerHappy, target, {
            modifiers = triggerModifiers,
            aimConfidence = 0.80,
            pressureCount = 0,
        })
        T.truthy(neutralProfile.hitChance > triggerProfile.hitChance,
            "trigger happy lowers ranged hit chance")
        local neutralHit = Resolution.ResolveRangedShot(neutral, target, {
            profile = neutralProfile,
            roll = 0,
        })
        T.truthy(neutralHit, "a low authoritative roll can hit")
        local hit, reason, result = Resolution.ResolveRangedShot(neutral, target, {
            profile = neutralProfile,
            roll = 1,
        })
        T.falsy(hit, "a high authoritative roll can miss")
        T.equal(reason, "ranged_miss", "misses have an explicit ranged outcome")
        T.equal(result.roll, 1, "the shot stores its single accuracy roll")

        PNC.Core.IsAuthority = function() return false end
        local authorityHit, authorityReason = Resolution.ResolveRangedShot(
            neutral, target, { profile = neutralProfile, roll = 0 })
        T.falsy(authorityHit, "clients cannot resolve ranged damage outcomes")
        T.equal(authorityReason, "not_authority",
            "ranged accuracy is authority-gated")
    end)

    T.test("recipe_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, entry in pairs(value) do output[key] = copy(entry) end
            return output
        end

        local descriptor = {
            key = "Base.MakeWoodenSpear", name = "Make Wooden Spear",
            needToBeLearn = true,
        }
        local catalog = {
            Queries = {
                Get = function(_, key)
                    return tostring(key) == descriptor.key and descriptor or nil
                end,
                List = function() return { descriptor } end,
            },
        }
        local xpCalls = 0
        PNC = {
            Core = { DeepCopy = copy },
            RecipeCatalog = catalog,
            Skills = { AddXP = function() xpCalls = xpCalls + 1; return true end },
        }

        local Knowledge = require "PNC/Core/Production/PNC_RecipeKnowledge"
        local record = { id = "npc-1", recruited = true, runtime = {} }
        local item = {
            getFullType = function() return "Base.BookSpear" end,
            getLearnedRecipes = function()
                return { size = function() return 1 end,
                    get = function(_, index)
                        return index == 0 and "Make Wooden Spear" or nil
                    end }
            end,
            getSkillTrained = function() return "Carpentry" end,
            getLvlSkillTrained = function() return 2 end,
        }

        T.falsy(Knowledge.Queries.CanCraft(record, descriptor),
            "book recipe starts unknown")
        local bodyData = {}
        local readCalled = false
        local body = {
            getModData = function() return bodyData end,
            ReadLiterature = function(_, nativeItem)
                readCalled = nativeItem == item
            end,
        }
        local ok, reason, details = Knowledge.Commands.ReadBook(record, item, {
            fullType = "Base.BookSpear", liveBody = body, nativeItem = item,
        })
        T.truthy(ok, "book read")
        T.equal(reason, "BOOK_READ", "book read reason")
        T.truthy(readCalled, "engine literature call")
        T.equal(details.skillID, "Carpentry", "skill book metadata")
        T.equal(xpCalls, 1, "skill book xp")
        T.truthy(Knowledge.Queries.HasRecipe(record, descriptor.key),
            "recipe learned by book")
        T.truthy(Knowledge.Queries.HasReadBook(record, "Base.BookSpear"),
            "book persisted in npc state")
        T.truthy(Knowledge.Queries.CanCraft(record, descriptor),
            "learned recipe can craft")
        T.equal(bodyData.PNC_RecipeKnowledge.v, 1, "compact body moddata version")
        T.equal(bodyData.PNC_RecipeKnowledge.r[1], descriptor.key,
            "compact body recipe array")

        local saved = Knowledge.Serialize(record)
        T.equal(#saved.learnedRecipeKeys, 1, "compact persisted recipe array")
        T.equal(#saved.readBookTypes, 1, "compact persisted book array")
        local normalized = Knowledge.Normalize({ v = 1, n = saved.revision,
            r = saved.learnedRecipeKeys, b = saved.readBookTypes })
        T.equal(normalized.learnedRecipeKeys[1], descriptor.key,
            "short persisted form normalizes")
        T.equal(Knowledge.Commands.ReadBook(record, item, {
            fullType = "Base.BookSpear" }), true, "duplicate read is idempotent")
        T.equal(Knowledge.Queries.CanCraft(record, {
            key = "Base.FreeRecipe", needToBeLearn = false }), true,
            "recipes without literature remain available")
    end)
end)

return T.finish("social_relationships.social_relationships_bravo")
