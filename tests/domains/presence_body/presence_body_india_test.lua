-- Consolidated ProjectHoomans domain test suite: presence_body/presence_body_india (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("presence_body.presence_body_india", function()
    T.test("scheduler", function()
        -- uses shared kernel T
        PNC = {
            Const = {
                PRESENCE_ABSTRACT = "abstract",
                TICK_ABSTRACT_MS = 3000,
                TICK_LIVE_HOT_MS = 100,
                TICK_LIVE_WARM_MS = 250,
                TICK_LIVE_COLD_MS = 1000,
                SCHEDULER_MAX_RECORDS_PER_TICK = 24,
                SCHEDULER_MAX_JOBS_PER_TICK = 1,
            },
            Identity = {
                MixSeed = function(seed) return (tonumber(seed) or 1) * 97 end,
            },
        }

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Scheduling/PNC_Scheduler.lua"))

        local records = {}
        for i = 1, 500 do
            records["npc_" .. tostring(i)] = {
                id = "npc_" .. tostring(i),
                identitySeed = i,
                presenceState = "abstract",
                runtime = {},
            }
        end

        local first = PNC.Scheduler.PopDue(records, 1000)
        T.truthy(#first < 500, "abstract scheduler processed every NPC in one tick")

        local hot = {
            id = "npc_hot",
            identitySeed = 999,
            presenceState = "live",
            runtime = { attackAction = {} },
        }
        records[hot.id] = hot
        PNC.Scheduler.Schedule(hot, 1050)
        local due = PNC.Scheduler.PopDue(records, 1050)
        local found = false
        for i = 1, #due do found = found or due[i] == hot end
        T.truthy(found, "hot record did not retain 50ms cadence")

        PNC.Scheduler.Buckets = {}
        PNC.Scheduler.SlotByID = {}
        PNC.Scheduler.Initialized = true
        PNC.Scheduler.LastSlot = 20
        local crowded = {}
        for i = 1, 100 do
            local crowdedRecord = {
                id = "crowded_" .. tostring(i),
                identitySeed = i,
                presenceState = "live",
                runtime = { attackAction = {} },
            }
            crowded[crowdedRecord.id] = crowdedRecord
            PNC.Scheduler.Schedule(crowdedRecord, 1050)
        end
        local bounded = PNC.Scheduler.PopDue(crowded, 1050)
        T.truthy(#bounded <= 24, "scheduler exceeded the per-tick record budget")
        local deferred = PNC.Scheduler.PopDue(crowded, 1100)
        T.truthy(#deferred > 0 and #deferred <= 24,
            "scheduler did not defer crowded records")

        local downed = {
            presenceState = "live",
            health = { state = "incapacitated" },
            runtime = {},
        }
        T.truthy(PNC.Scheduler.GetCadence(downed) <= 100, "incapacitated maintenance cadence is too slow")

        local passenger = {
            presenceState = "abstract",
            runtime = {
                vehiclePassenger = { active = true },
            },
        }
        T.truthy(PNC.Scheduler.GetCadence(passenger) <= 100, "vehicle passenger tracking cadence is too slow")

        -- A nearby interest wake must survive scheduler initialization. This is the
        -- relog regression: the old order inserted a wake and then PopDue reset the
        -- buckets while initializing the scheduler.
        local relogRecord = {
            id = "relog_interest",
            identitySeed = 1234,
            presenceState = "abstract",
            runtime = {},
        }
        PNC.Scheduler.Initialized = false
        PNC.Scheduler.Buckets = {}
        PNC.Scheduler.SlotByID = {}
        PNC.Scheduler.LastSlot = nil
        PNC.Scheduler.EnsureInitialized({
            [relogRecord.id] = relogRecord,
        }, 3000)
        PNC.Scheduler.Schedule(relogRecord, 3000)
        local relogDue = PNC.Scheduler.PopDue({
            [relogRecord.id] = relogRecord,
        }, 3000)
        T.equal(#relogDue, 1, "relog interest wake was lost during initialization")
        T.equal(relogDue[1], relogRecord,
            "relog interest wake returned the wrong record")

        local strategicRuns = {}
        PNC.Scheduler.RegisterJob("strategic_a", 10, function()
            strategicRuns[#strategicRuns + 1] = "a"
        end, { startAt = 2000 })
        PNC.Scheduler.RegisterJob("strategic_b", 10, function()
            strategicRuns[#strategicRuns + 1] = "b"
        end, { startAt = 2000 })
        T.truthy(PNC.Scheduler.PumpJobs(2000) == 1,
            "scheduler ran aligned strategic jobs in one frame")
        T.truthy(#strategicRuns == 1,
            "strategic per-frame budget was not enforced")
        T.truthy(PNC.Scheduler.PumpJobs(2000) == 1 and #strategicRuns == 2,
            "deferred strategic job did not run on the next frame")
    end)

    T.test("self_treatment", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Treatment.lua")

        local now = 1000
        local threat
        local groupAlert
        local treatable = true
        local consumed = 0
        local bumpType
        local bumpFinished = 0
        local moveRequest
        local treatmentSounds = 0
        local zombieModData = {}
        local maintainedBumps = 0
        local bumpLeaseUntil
        local retreatClears = 0

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                TACTICAL_CLASS_HOSTILE = "hostile",
                SELF_BANDAGE_THREAT_RADIUS = 10,
                SELF_BANDAGE_INTERRUPT_RADIUS = 7,
                NPC_ZOMBIE_DEFENSE_RADIUS = 2.2,
                SELF_BANDAGE_RETREAT_DISTANCE = 5,
                SELF_BANDAGE_RETREAT_STOP_DISTANCE = 1,
                SELF_BANDAGE_RETRY_MS = 5000,
                ABSTRACT_SELF_BANDAGE_INTERVAL_MS = 30000,
            },
            Core = {
                Now = function() return now end,
            },
            Perception = {
                ResolveRecentAttacker = function() return nil end,
                FindImmediateZombieThreat = function() return threat end,
                FindNPCGroupAlert = function() return groupAlert end,
                FindNearestEnemyNPC = function() return nil end,
                FindNearestEnemyZombie = function() return threat end,
                FindNearestEnemyPlayer = function() return nil end,
            },
            NPCWounds = {
                FindTreatableWound = function()
                    return treatable and "Hand_L" or nil
                end,
            },
            Treatment = {
                FindNPCBandage = function()
                    return {
                        fullType = "Base.RippedSheets",
                        displayName = "Ripped Sheets",
                    }
                end,
                HasNPCBandage = function() return true end,
                GetNPCBandageDuration = function() return 1000 end,
                TryNPCBandage = function()
                    consumed = consumed + 1
                    treatable = false
                    return true, "Ripped Sheets"
                end,
            },
            Animation = {
                PlayBump = function(_, _, selected, options)
                    bumpType = selected
                    bumpLeaseUntil = options and options.leaseUntil or nil
                end,
                MaintainBump = function(_, _, selected, leaseUntil)
                    bumpType = selected
                    bumpLeaseUntil = leaseUntil
                    maintainedBumps = maintainedBumps + 1
                end,
                FinishBump = function()
                    bumpFinished = bumpFinished + 1
                end,
            },
            BehaviorMoveIntent = {
                Hold = function() end,
                RequestMove = function(_, x, y, z, mode, stopDistance, reason)
                    moveRequest = {
                        x = x, y = y, z = z, mode = mode,
                        stopDistance = stopDistance, reason = reason,
                    }
                end,
            },
            CombatTactics = {
                NeedsRecoveryRetreat = function(targetRecord)
                    return targetRecord
                        and targetRecord.stamina
                        and (tonumber(targetRecord.stamina.current) or 100) < 20
                        or false
                end,
                ClearRetreatState = function()
                    retreatClears = retreatClears + 1
                end,
            },
            BehaviorCommon = {
                SetCombatTarget = function(record, target)
                    record.runtime.target = target
                    return true
                end,
                ClearCombatTarget = function(record)
                    record.runtime.target = nil
                    record.runtime.inCombatUntil = 0
                end,
            },
        }

        T.load(FILE)

        local record = {
            id = "live_treatment",
            alive = true,
            tacticalClass = "neutral",
            hostility = { attackNPCs = true, attackZombies = true },
            presenceState = "live",
            x = 0, y = 0, z = 0,
            runtime = {},
            health = { state = "normal" },
            stamina = { current = 10, max = 100 },
        }
        local zombie = {
            getModData = function() return zombieModData end,
            getEmitter = function()
                return {
                    playSound = function(_, sound)
                        T.equal(sound, "FirstAidApplyBandage", "vanilla bandage SFX")
                        treatmentSounds = treatmentSounds + 1
                    end,
                }
            end,
        }

        threat = { kind = "zombie", x = 1, y = 0, z = 0, distSq = 1 }
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), false,
            "injured NPC yields the tick to combat")
        T.equal(moveRequest, nil, "treatment did not replace combat with retreat")
        T.equal(record.runtime.target, threat, "threat handed directly to combat")
        T.equal(record.runtime.selfTreatment.interruptedReason, "threat_nearby",
            "unsafe treatment reason")
        T.equal(retreatClears, 1, "stale treatment retreat released")
        T.equal(consumed, 0, "unsafe treatment consumed no bandage")

        threat = nil
        now = now + 5100
        record.stamina.current = 100
        record.runtime.inCombatUntil = now + 2500
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), true,
            "safe NPC starts treatment")
        T.equal(bumpType, "BandageLeftArm", "body-part-specific animation")
        T.equal(record.runtime.selfTreatment.phase, "bandaging", "bandage phase")
        T.equal(record.runtime.inCombatUntil, 0,
            "bandaging clears the previous combat presentation lease")
        T.equal(treatmentSounds, 1, "self-bandage SFX")
        T.equal(bumpLeaseUntil, 7100, "bandage action lease covers treatment")
        T.equal(zombieModData.PNC_ClientTreatmentSoundKey, "Hand_L:6100",
            "local replicated SFX dedupe key")
        T.equal(zombieModData.PNC_ClientTreatmentAnimKey, "Hand_L:6100",
            "local replicated animation dedupe key")

        now = now + 100
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), true,
            "safe treatment remains active")
        T.equal(maintainedBumps, 1,
            "authority did not maintain the bandage selector")

        threat = { kind = "zombie", x = 2.3, y = 0, z = 0, distSq = 5.29 }
        now = now + 100
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), true,
            "enemy outside red safety radius does not cancel treatment")

        threat = nil
        groupAlert = {
            kind = "npc",
            id = "hostile_group_source",
            x = 4,
            y = 0,
            z = 0,
            distSq = 16,
            alertRadius = 8,
            groupAlert = true,
            threatening = true,
            visible = false,
            alertOnly = true,
        }
        now = now + 100
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), false,
            "owner group alert interrupts treatment even without direct perception")
        T.equal(record.runtime.target, groupAlert,
            "group alert is handed directly to the combat lane")
        T.equal(bumpFinished, 1, "group threat releases the treatment animation")
        groupAlert = nil

        threat = { kind = "zombie", x = 2, y = 0, z = 0, distSq = 4 }
        now = now + 100
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), false,
            "fit NPC interrupts treatment and returns to combat")
        T.equal(consumed, 0, "interrupted treatment consumed no item")
        T.equal(bumpFinished, 1, "interrupted animation released")

        threat = nil
        now = now + 5100
        PNC.BehaviorTreatment.Tick(record, zombie, now)
        now = now + 1000
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now), true,
            "completed treatment tick")
        T.equal(consumed, 1, "completed treatment consumes one item")
        T.equal(bumpFinished, 2, "completed animation released")

        treatable = true
        local abstractRecord = {
            id = "abstract_treatment",
            alive = true,
            tacticalClass = "neutral",
            hostility = { attackNPCs = true, attackZombies = true },
            presenceState = "abstract",
            x = 50, y = 50, z = 0,
            runtime = {},
            health = { state = "normal" },
        }
        local beforeAbstract = consumed
        T.equal(PNC.BehaviorTreatment.Tick(abstractRecord, nil, now), true,
            "abstract NPC simplifies treatment")
        T.equal(consumed, beforeAbstract + 1, "abstract treatment consumes once")
        T.equal(PNC.BehaviorTreatment.Tick(abstractRecord, nil, now + 1000), false,
            "abstract treatment cadence bounded")

        treatable = true
        threat = { kind = "zombie", x = 1, y = 0, z = 0, distSq = 1 }
        record.runtime.selfTreatment.phase = "idle"
        record.stamina.current = 10
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now + 2000), false,
            "low stamina does not let treatment starve defensive combat")
        T.equal(record.runtime.selfTreatment.interruptedReason, "threat_nearby",
            "low stamina still reports combat interruption")

        record.hostility.attackZombies = false
        T.equal(PNC.BehaviorTreatment.Tick(record, zombie, now + 2100), false,
            "non-aggressive NPC still treats a targeting zombie as danger")
        T.equal(record.runtime.target, threat,
            "defensive zombie bypasses no-initiation policy")
    end)

    T.test("server_authority_diagnostic_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {
            access = "",
            getAccessLevel = function(self) return self.access end,
        }
        local calls = {}
        local factionArgs
        local membershipActionArgs
        local communityArgs
        local needsArgs
        local directorArgs

        local function capture(name)
            return function(...)
                calls[name] = { ... }
            end
        end

        PNC = {
            Const = {
                CMD_FACTION_DEBUG_REQUEST = "FactionDebugRequest",
                CMD_FACTION_MEMBERS_REQUEST = "FactionMembersRequest",
                CMD_FACTION_MEMBER_ACTION = "FactionMemberAction",
                CMD_COMMUNITY_DEBUG_REQUEST = "CommunityDebugRequest",
                CMD_NEEDS_DEBUG_REQUEST = "NeedsDebugRequest",
                CMD_DIRECTOR_DEBUG_REQUEST = "DirectorDebugRequest",
            },
            Network = {
                SendFactionDebug = capture("factionDebug"),
                SendFactionMembers = capture("factionMembers"),
                SendCommunityDebug = capture("communityDebug"),
                SendNeedsDebug = capture("needsDebug"),
                SendDirectorDebug = capture("directorDebug"),
            },
            FactionDebug = {
                BuildSnapshot = function(...)
                    factionArgs = { ... }
                    return { kind = "faction" }
                end,
            },
            FactionMembership = {
                BuildSnapshot = function(receivedPlayer)
                    return { kind = "members", player = receivedPlayer },
                        "members_reason"
                end,
                PerformAction = function(receivedPlayer, args)
                    membershipActionArgs = args
                    return { kind = "member_action", player = receivedPlayer },
                        "action_reason"
                end,
            },
            CommunityDebug = {
                BuildSnapshot = function(...)
                    communityArgs = { ... }
                    return { kind = "community" }
                end,
            },
            NeedsDebug = {
                BuildSnapshot = function(...)
                    needsArgs = { ... }
                    return { kind = "needs" }
                end,
            },
            AbstractDirectorDebug = {
                BuildSnapshot = function(...)
                    directorArgs = { ... }
                    return { kind = "director" }
                end,
            },
        }

        isServer = function() return true end

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerAuthorityDiagnosticCommandHandler"

        Router.Handle("FactionDebugRequest", player, {})
        T.equal(calls.factionDebug[2], nil, "unauthorized faction snapshot")
        T.equal(calls.factionDebug[3], false, "unauthorized faction flag")
        T.equal(calls.factionDebug[4], "not_authorized",
            "unauthorized faction reason")
        T.equal(factionArgs, nil, "unauthorized faction builder called")

        Router.Handle("CommunityDebugRequest", player, {})
        T.equal(calls.communityDebug[3], false, "unauthorized community flag")
        T.equal(calls.communityDebug[4], "not_authorized",
            "unauthorized community reason")
        T.equal(communityArgs, nil, "unauthorized community builder called")

        Router.Handle("NeedsDebugRequest", player, {})
        T.equal(calls.needsDebug[3], false, "unauthorized Needs flag")
        T.equal(calls.needsDebug[4], "not_authorized",
            "unauthorized Needs reason")
        T.equal(needsArgs, nil, "unauthorized Needs builder called")

        Router.Handle("DirectorDebugRequest", player, {})
        T.equal(calls.directorDebug[3], false, "unauthorized Director flag")
        T.equal(calls.directorDebug[4], "not_authorized",
            "unauthorized Director reason")
        T.equal(directorArgs, nil, "unauthorized Director builder called")

        Router.Handle("FactionMembersRequest", player, nil)
        T.equal(calls.factionMembers[2].kind, "members",
            "faction members snapshot")
        T.equal(calls.factionMembers[2].player, player,
            "faction members player")
        T.equal(calls.factionMembers[3], "members_reason",
            "faction members reason")

        Router.Handle("FactionMemberAction", player, nil)
        T.equal(type(membershipActionArgs), "table",
            "nil faction action not normalized")
        T.equal(calls.factionMembers[2].kind, "member_action",
            "faction action snapshot")
        T.equal(calls.factionMembers[3], "action_reason",
            "faction action reason")
        local actionArgs = { action = "promote", npcID = "npc-1" }
        Router.Handle("FactionMemberAction", player, actionArgs)
        T.equal(membershipActionArgs, actionArgs, "faction action payload identity")

        player.access = "admin"
        Router.Handle("FactionDebugRequest", player, {
            factionID = "faction-1",
            npcID = "npc-2",
            targetFactionID = "faction-2",
        })
        T.equal(factionArgs[1], "faction-1", "faction debug faction")
        T.equal(factionArgs[2], "npc-2", "faction debug NPC")
        T.equal(factionArgs[3], nil, "faction debug record")
        T.equal(factionArgs[4], player, "faction debug player")
        T.equal(factionArgs[5], "faction-2", "faction debug target")
        T.equal(calls.factionDebug[2].kind, "faction", "faction response")
        T.equal(calls.factionDebug[3], true, "faction authorized flag")

        Router.Handle("CommunityDebugRequest", player, {
            communityID = "community-1",
            factionID = "faction-1",
            npcID = "npc-3",
        })
        T.equal(communityArgs[1], "community-1", "community ID")
        T.equal(communityArgs[2], "faction-1", "community faction")
        T.equal(communityArgs[3], "npc-3", "community NPC")
        T.equal(communityArgs[4], nil, "community record")
        T.equal(communityArgs[5], player, "community player")
        T.equal(calls.communityDebug[3], true, "community authorized flag")

        Router.Handle("NeedsDebugRequest", player, {
            groupID = "group-1",
            npcID = "npc-4",
        })
        T.equal(needsArgs[1], "group-1", "Needs group")
        T.equal(needsArgs[2], "npc-4", "Needs NPC")
        T.equal(needsArgs[3], nil, "Needs record")
        T.equal(calls.needsDebug[3], true, "Needs authorized flag")

        Router.Handle("DirectorDebugRequest", player, {
            groupID = "group-2",
            locationID = "location-1",
            populationSectorID = "sector-1",
        })
        T.equal(directorArgs[1], "group-2", "Director group")
        T.equal(directorArgs[2], "location-1", "Director location")
        T.equal(directorArgs[3], nil, "Director state")
        T.equal(directorArgs[4], "sector-1", "Director sector")
        T.equal(calls.directorDebug[3], true, "Director authorized flag")
    end)

    T.test("server_diagnostic_query_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {
            access = "",
            getAccessLevel = function(self) return self.access end,
        }
        local rosterCall
        local uniqueCall
        local relationshipCall
        local conversationCall
        local knowledgeCalls = {}
        local knowledgeDebugCall
        local worldKnowledgeDebugCall
        local audited
        local relationshipArgs
        local debugArgs
        local worldKnowledgeDebugArgs
        local discovered

        PNC = {
            Const = {
                CMD_DEBUG_ROSTER_REQUEST = "DebugRosterRequest",
                CMD_UNIQUE_NPC_DEBUG_REQUEST = "UniqueNPCDebugRequest",
                CMD_RELATIONSHIP_DEBUG_REQUEST = "RelationshipDebugRequest",
                CMD_CONVERSATION_RELATIONSHIP_REQUEST = "ConversationRelationshipRequest",
                CMD_NPC_KNOWLEDGE_REQUEST = "NPCKnowledgeRequest",
                CMD_KNOWLEDGE_DEBUG_REQUEST = "KnowledgeDebugRequest",
                CMD_WORLD_KNOWLEDGE_DEBUG_REQUEST = "WorldKnowledgeDebugRequest",
            },
            Core = { Now = function() return 123 end },
            BodyLifecycle = {
                LastAudit = { marker = "audit" },
                AuditLoadedBodies = function(now, forced)
                    audited = { now = now, forced = forced }
                end,
                BuildDebugRoster = function()
                    return { { id = "npc-1" } }
                end,
            },
            Network = {
                SendDebugRoster = function(...)
                    rosterCall = { ... }
                end,
                SendUniqueNPCDebug = function(...)
                    uniqueCall = { ... }
                end,
                SendRelationshipDebug = function(...)
                    relationshipCall = { ... }
                end,
                SendConversationRelationship = function(...)
                    conversationCall = { ... }
                end,
                SendNPCKnowledge = function(...)
                    knowledgeCalls[#knowledgeCalls + 1] = { ... }
                end,
                SendKnowledgeDebug = function(...)
                    knowledgeDebugCall = { ... }
                end,
                SendWorldKnowledgeDebug = function(...)
                    worldKnowledgeDebugCall = { ... }
                end,
            },
            RelationshipDebug = {
                BuildSnapshotForRequest = function(receivedPlayer, args)
                    relationshipArgs = args
                    return { kind = "relationship" }, "relationship_reason"
                end,
            },
            UniqueNPCRegistry = {
                BuildDebugSnapshot = function()
                    return { entries = { { definitionId = "gorgon_ramsee" } } }, "ok"
                end,
            },
            RelationshipPresentation = {
                BuildForConversation = function(receivedPlayer, npcID)
                    return { npcID = npcID }, "conversation_reason"
                end,
            },
            NPCKnowledge = {
                BuildKnownSnapshotsForPlayer = function()
                    return { { id = "known-1" }, { id = "known-2" } }, "ignored"
                end,
                DiscoverTopicForPlayer = function(receivedPlayer, npcID, topicID,
                        sourcePlayer, source)
                    discovered = {
                        player = receivedPlayer,
                        npcID = npcID,
                        topicID = topicID,
                        sourcePlayer = sourcePlayer,
                        source = source,
                    }
                    return true, "disclosed"
                end,
                BuildPlayerSnapshotForPlayer = function(receivedPlayer, npcID)
                    return { npcID = npcID }, "snapshot_reason"
                end,
                BuildDebugSnapshotForPlayer = function(receivedPlayer, npcID,
                        showTruth, descriptorID)
                    debugArgs = {
                        player = receivedPlayer,
                        npcID = npcID,
                        showTruth = showTruth,
                        descriptorID = descriptorID,
                    }
                    return { kind = "knowledge_debug" }, "debug_reason"
                end,
            },
            WorldKnowledgeDebug = {
                BuildSnapshotForPlayer = function(receivedPlayer, args)
                    worldKnowledgeDebugArgs = {
                        player = receivedPlayer, args = args,
                    }
                    return { schema = "PNC.WorldKnowledgeDebug" }, "ok"
                end,
            },
        }

        isServer = function() return true end

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerDiagnosticQueryCommandHandler"

        Router.Handle("DebugRosterRequest", player, { audit = true })
        T.equal(rosterCall[1], player, "unauthorized roster player")
        T.equal(#rosterCall[2], 0, "unauthorized roster not empty")
        T.equal(rosterCall[3], false, "unauthorized roster authorized")
        T.equal(rosterCall[4], PNC.BodyLifecycle.LastAudit,
            "unauthorized roster audit")
        T.equal(audited, nil, "unauthorized roster ran audit")

        player.access = "admin"
        Router.Handle("DebugRosterRequest", player, { audit = true })
        T.equal(audited.now, 123, "roster audit time")
        T.equal(audited.forced, true, "roster audit force")
        T.equal(rosterCall[2][1].id, "npc-1", "authorized roster payload")
        T.equal(rosterCall[3], true, "authorized roster flag")

        player.access = ""
        Router.Handle("UniqueNPCDebugRequest", player, {})
        T.equal(uniqueCall[2], nil, "unauthorized unique snapshot")
        T.equal(uniqueCall[3], false, "unauthorized unique flag")
        T.equal(uniqueCall[4], "not_authorized", "unauthorized unique reason")
        player.access = "admin"
        Router.Handle("UniqueNPCDebugRequest", player, {})
        T.equal(uniqueCall[2].entries[1].definitionId, "gorgon_ramsee",
            "authorized unique snapshot")
        T.equal(uniqueCall[3], true, "authorized unique flag")
        T.equal(uniqueCall[4], "ok", "authorized unique reason")

        player.access = ""
        Router.Handle("RelationshipDebugRequest", player, nil)
        T.equal(relationshipCall[2], nil, "unauthorized relationship snapshot")
        T.equal(relationshipCall[3], false, "unauthorized relationship flag")
        T.equal(relationshipCall[4], "not_authorized",
            "unauthorized relationship reason")

        player.access = "admin"
        local requestArgs = { npcID = "npc-2" }
        Router.Handle("RelationshipDebugRequest", player, requestArgs)
        T.equal(relationshipArgs, requestArgs, "relationship payload identity")
        T.equal(relationshipCall[2].kind, "relationship",
            "relationship snapshot")
        T.equal(relationshipCall[4], "relationship_reason",
            "relationship reason")

        Router.Handle("ConversationRelationshipRequest", player, requestArgs)
        T.equal(conversationCall[2].npcID, "npc-2",
            "conversation relationship NPC")
        T.equal(conversationCall[3], "conversation_reason",
            "conversation relationship reason")
        PNC.RelationshipPresentation = nil
        Router.Handle("ConversationRelationshipRequest", player, nil)
        T.equal(conversationCall[2], nil,
            "unavailable relationship presentation snapshot")
        T.equal(conversationCall[3], "presentation_unavailable",
            "unavailable relationship presentation reason")

        knowledgeCalls = {}
        Router.Handle("NPCKnowledgeRequest", player, { allKnown = true })
        T.equal(#knowledgeCalls, 2, "known knowledge snapshot count")
        T.equal(knowledgeCalls[1][2].id, "known-1", "first known snapshot")
        T.equal(knowledgeCalls[2][2].id, "known-2", "second known snapshot")

        knowledgeCalls = {}
        local disclosureArgs = { npcID = "npc-3", topicID = "topic-1" }
        Router.Handle("NPCKnowledgeRequest", player, disclosureArgs)
        T.equal(discovered.npcID, "npc-3", "disclosure NPC")
        T.equal(discovered.topicID, "topic-1", "disclosure topic")
        T.equal(discovered.sourcePlayer, nil, "disclosure source player")
        T.equal(discovered.source, "direct_disclosure", "disclosure source")
        T.equal(knowledgeCalls[1][2].npcID, "npc-3", "knowledge snapshot")
        T.equal(knowledgeCalls[1][3], "disclosed", "disclosure reason priority")

        player.access = ""
        Router.Handle("KnowledgeDebugRequest", player, {})
        T.equal(knowledgeDebugCall[2], nil, "unauthorized knowledge snapshot")
        T.equal(knowledgeDebugCall[3], false, "unauthorized knowledge flag")
        T.equal(knowledgeDebugCall[4], "not_authorized",
            "unauthorized knowledge reason")

        player.access = "admin"
        Router.Handle("KnowledgeDebugRequest", player, nil)
        T.equal(debugArgs.showTruth, nil, "nil show-truth behavior changed")
        T.equal(knowledgeDebugCall[3], true, "knowledge debug flag")
        T.equal(knowledgeDebugCall[4], "debug_reason", "knowledge debug reason")

        Router.Handle("KnowledgeDebugRequest", player, {})
        T.equal(debugArgs.showTruth, true, "empty show-truth behavior changed")

        Router.Handle("KnowledgeDebugRequest", player, {
            npcID = "npc-4",
            showTruth = false,
            descriptorID = "descriptor-1",
        })
        T.equal(debugArgs.npcID, "npc-4", "knowledge debug NPC")
        T.equal(debugArgs.showTruth, false, "knowledge show-truth flag")
        T.equal(debugArgs.descriptorID, "descriptor-1",
            "knowledge debug descriptor")

        player.access = ""
        Router.Handle("WorldKnowledgeDebugRequest", player, { actorID = "alice" })
        T.equal(worldKnowledgeDebugCall[2], nil,
            "unauthorized world knowledge snapshot")
        T.equal(worldKnowledgeDebugCall[3], false,
            "unauthorized world knowledge flag")
        T.equal(worldKnowledgeDebugCall[4], "not_authorized",
            "unauthorized world knowledge reason")

        player.access = "admin"
        local worldKnowledgeArgs = { actorID = "alice", factID = "fact-1" }
        Router.Handle("WorldKnowledgeDebugRequest", player, worldKnowledgeArgs)
        T.equal(worldKnowledgeDebugArgs.player, player,
            "world knowledge debug player")
        T.equal(worldKnowledgeDebugArgs.args, worldKnowledgeArgs,
            "world knowledge debug request identity")
        T.equal(worldKnowledgeDebugCall[2].schema, "PNC.WorldKnowledgeDebug",
            "world knowledge debug snapshot")
        T.equal(worldKnowledgeDebugCall[3], true,
            "world knowledge debug authorized flag")
        T.equal(worldKnowledgeDebugCall[4], "ok",
            "world knowledge debug reason")

        player.access = ""
        debugArgs = nil
        Router.Handle("KnowledgeDebugRequest", player, {
            npcID = "npc-profile", showTruth = true, profileRequestID = 7,
        })
        T.equal(debugArgs, nil, "unauthorized profile request cannot read truth")
        T.equal(knowledgeDebugCall[2], nil, "unauthorized profile response contains no snapshot")
        T.equal(knowledgeDebugCall[5], 7, "denied profile response matches the request")

        player.access = "admin"
        Router.Handle("KnowledgeDebugRequest", player, {
            npcID = "npc-profile", showTruth = true, profileRequestID = 8,
        })
        T.equal(debugArgs.npcID, "npc-profile", "authorized profile requests the selected NPC")
        T.equal(debugArgs.showTruth, true, "authorized profile reads truth")
        T.equal(knowledgeDebugCall[5], 8, "authorized profile response matches the request")

        PNC.NPCKnowledge = nil
        knowledgeCalls = {}
        Router.Handle("NPCKnowledgeRequest", player, nil)
        T.equal(knowledgeCalls[1][3], "knowledge_service_unavailable",
            "knowledge unavailable reason")
        Router.Handle("KnowledgeDebugRequest", player, {})
        T.equal(knowledgeDebugCall[4], "knowledge_service_unavailable",
            "knowledge debug unavailable reason")
    end)

    T.test("server_gameplay_request_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local player = {
            access = "admin",
            getAccessLevel = function(self) return self.access end,
        }
        local companion
        local map
        local toll
        local sent
        local commandLogs = {}

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_COMPANION_COMMAND = "CompanionCommand",
                CMD_COMPANION_COMMAND_RESULT = "CompanionCommandResult",
                CMD_MAP_COMMAND = "MapCommand",
                CMD_MAP_COMMAND_RESULT = "MapCommandResult",
                CMD_FACTION_TOLL_RESPONSE = "FactionTollResponse",
            },
            CompanionCommands = {
                Execute = function(receivedPlayer, args)
                    companion = { player = receivedPlayer, args = args }
                    if args and args.commandID == "manual_corpse_haul" then
                        return 0, "NPC_NOT_AT_HOME"
                    end
                    if args and args.commandID == "manual_refill" then
                        return 0, "WATER_CONTAINER_FULL"
                    end
                    if args and args.commandID == "camp" then
                        return 0, "camp_requires_building"
                    end
                    return 1, "commanded",
                        args and args.id and { tostring(args.id) } or {}
                end,
            },
            MapCommandService = {
                Execute = function(receivedPlayer, args, context)
                    map = {
                        player = receivedPlayer,
                        args = args,
                        context = context,
                    }
                    return { ok = true, marker = "result" }
                end,
            },
            FactionTolls = {
                HandleResponse = function(receivedPlayer, args)
                    toll = { player = receivedPlayer, args = args }
                end,
            },
            Core = {
                Log = function(level, message)
                    commandLogs[#commandLogs + 1] = {
                        level = level, message = message,
                    }
                end,
            },
        }

        isServer = function() return true end
        sendServerCommand = function(receivedPlayer, module, command, args)
            sent = {
                player = receivedPlayer,
                module = module,
                command = command,
                args = args,
            }
        end

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerGameplayRequestCommandHandler"

        local companionArgs = { commandID = "follow" }
        T.equal(Router.Handle("CompanionCommand", player, companionArgs), true,
            "companion command handled")
        T.equal(companion.player, player, "companion player")
        T.equal(companion.args, companionArgs, "companion payload identity")

        sent = nil
        Router.Handle("CompanionCommand", player, {
            commandID = "camp", id = "npc:one", requestID = "camp:one",
        })
        T.equal(sent.command, "CompanionCommandResult",
            "unsafe camp rejection response command")
        T.equal(sent.args.reason, "camp_requires_building",
            "unsafe camp rejection response reason")
        T.equal(sent.args.requestID, "camp:one",
            "unsafe camp rejection response request identity")
        T.equal(sent.args.accepted, false,
            "unsafe camp rejection response accepted state")

        Router.Handle("CompanionCommand", player, {
            commandID = "manual_corpse_haul", id = "npc:one",
            requestID = "manual:one", commandSource = "colonist_activities",
        })
        T.truthy(commandLogs[#commandLogs]
            and string.find(commandLogs[#commandLogs].message,
                "reason=NPC_NOT_AT_HOME", 1, true),
            "manual corpse command logs the server routing rejection reason")

        sent = nil
        Router.Handle("CompanionCommand", player, {
            commandID = "manual_refill", id = "npc:one",
            requestID = "manual:refill", commandSource = "colonist_activities",
        })
        T.equal(sent.command, "CompanionCommandResult",
            "manual refill rejection response command")
        T.equal(sent.args.reason, "WATER_CONTAINER_FULL",
            "manual refill response preserves the service rejection reason")
        T.equal(sent.args.requestID, "manual:refill",
            "manual refill response preserves request identity")
        T.equal(sent.args.accepted, false,
            "manual refill response reports the rejected state")

        sent = nil
        Router.Handle("CompanionCommand", player, {
            commandID = "stay", id = "npc:one", scope = "conversation",
            requestID = "llm:stay", callID = "tool:stay",
            commandSource = "llm_tool",
        })
        T.equal(sent.command, "CompanionCommandResult",
            "LLM order response command")
        T.equal(sent.args.commandID, "stay",
            "LLM order response preserves command identity")
        T.equal(sent.args.requestID, "llm:stay",
            "LLM order response preserves request identity")
        T.equal(sent.args.callID, "tool:stay",
            "LLM order response preserves tool-call identity")
        T.equal(sent.args.commandSource, "llm_tool",
            "LLM order response preserves source")
        T.equal(sent.args.targets[1], "npc:one",
            "LLM order response preserves affected target")
        T.equal(sent.args.accepted, true,
            "LLM order response reports accepted state")

        companion = nil
        T.equal(Router.Handle("CompanionCommand", player, nil), true,
            "malformed companion command consumed")
        T.equal(companion, nil, "malformed companion command invoked service")

        local mapArgs = { action = "travel" }
        T.equal(Router.Handle("MapCommand", player, mapArgs), true,
            "map command handled")
        T.equal(map.player, player, "map player")
        T.equal(map.args, mapArgs, "map payload identity")
        T.equal(map.context.debugAuthorized, true,
            "map debug authorization changed")
        T.equal(map.context.source, "network", "map source changed")
        T.equal(sent.player, player, "map response player")
        T.equal(sent.module, "PNC", "map response module")
        T.equal(sent.command, "MapCommandResult", "map response command")
        T.equal(sent.args.marker, "result", "map response payload")

        player.access = ""
        Router.Handle("MapCommand", player, mapArgs)
        T.equal(map.context.debugAuthorized, false,
            "non-admin map debug authorization changed")
        player.access = "admin"

        map = nil
        Router.Handle("MapCommand", player, nil)
        T.equal(type(map.args), "table", "nil map payload not normalized")

        PNC.MapCommandService.Execute = nil
        Router.Handle("MapCommand", player, mapArgs)
        T.equal(sent.args.ok, false, "unavailable map command reported success")
        T.equal(sent.args.reason, "map_commands_unavailable",
            "unavailable map command reason changed")

        local tollArgs = { demandID = "demand-1", accepted = true }
        T.equal(Router.Handle("FactionTollResponse", player, tollArgs), true,
            "faction toll response handled")
        T.equal(toll.player, player, "faction toll player")
        T.equal(toll.args, tollArgs, "faction toll payload identity")

        Router.Handle("FactionTollResponse", player, nil)
        T.equal(type(toll.args), "table", "nil toll payload not normalized")

        PNC.FactionTolls = nil
        T.equal(Router.Handle("FactionTollResponse", player, tollArgs), true,
            "unavailable faction toll command not consumed")
    end)

    T.test("server_tick_safety", function()
        -- uses shared kernel T
        local SERVER = T.path("ProjectHoomans", "server", "PNC/")
        local entry = T.read(SERVER .. "Server/PNC_Server.lua")
        local pumps = T.read(SERVER .. "Server/Server/PNC_Server_SubsystemPumps.lua")
        local tick = T.read(SERVER .. "Server/Server/PNC_Server_Tick.lua")
        local safePhase = T.read(
            SERVER .. "Server/Server/PNC_Server_SafePhase.lua"
        )

        T.contains(entry, "PNC_Server_SafePhase",
            "server entry loads the fault-containment boundary")
        T.contains(pumps, "H.SafePhase",
            "subsystem phases use the fault-containment boundary")
        T.contains(pumps, "server_prepare.live_body_safety",
            "prepare tick lost the live-body virtualization safety phase")
        T.contains(pumps, "RetireUnsafeLiveBodies",
            "prepare tick no longer invokes the bounded live-body safety sweep")
        T.contains(tick, "server_tick.process_record",
            "record failures are isolated from the tick")
        T.contains(safePhase, "function H.SafePhase",
            "safe phase API remains behind the internal boundary")

        PNC = {
            Core = {
                Now = function() return 100 end,
                LogWarn = function() end,
            },
            Server = { Internal = {} },
        }
        local H = T.load(
            "ProjectHoomans",
            "server",
            "PNC/Server/Server/PNC_Server_SafePhase.lua"
        )

        local failedOK, failedValue, failedReason = H.SafePhase(
            "test.failure",
            function() error("synthetic phase failure") end,
            { npcId = "npc_test" }
        )
        T.falsy(failedOK, "failed phase was reported")
        T.equal(failedValue, nil, "failed phase has no result")
        T.contains(failedReason, "synthetic phase failure",
            "failed phase preserves the error reason")
        T.equal(H.SafePhaseDiagnostics.totalFailures, 1,
            "failed phase increments diagnostics")

        local callbackRan = false
        local successOK, result, detail = H.SafePhase(
            "test.success",
            function(value) callbackRan = true; return value, "ok" end,
            nil,
            42
        )
        T.truthy(successOK, "successful phase was reported")
        T.truthy(callbackRan, "successful callback ran")
        T.equal(result, 42, "successful phase returns callback result")
        T.equal(detail, "ok", "successful phase preserves callback details")

        local calls = {}
        H.PrepareTick = function()
            calls[#calls + 1] = "prepare"
            return { { id = "npc_bad" }, { id = "npc_good" } }
        end
        H.ProcessRecord = function(record)
            calls[#calls + 1] = record.id
            if record.id == "npc_bad" then error("synthetic npc failure") end
        end
        H.FinishTick = function()
            calls[#calls + 1] = "finish"
        end
        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Server/Server/PNC_Server_Tick.lua"
        )
        PNC.Server.OnTick()
        T.equal(calls[1], "prepare", "tick prepared before records")
        T.equal(calls[2], "npc_bad", "first record was attempted")
        T.equal(calls[3], "npc_good", "failed record did not abort the queue")
        T.equal(calls[4], "finish", "finish phase ran after a record failure")
    end)

    T.test("shared_npc_authoring_editor", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local profileSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor_Profile.lua")
        local editorSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor.lua")
        local debugSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow.lua")
        local companionSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/StartingCompanions/PNC_StartingCompanionComposerWindow.lua")
        local composerSource = T.read(
            "ProjectHoomans", "client",
            "PNC/Identity/PNC_NPCAuthoringComposer.lua")
        local adapterSource = T.read(
            "ProjectHoomans", "client",
            "PNC/CharacterCreation/PNC_StartingCompanionAuthoringAdapter.lua")
        local previewSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Preview.lua")
        local lifecycleSource = T.read(
            "ProjectHoomans", "client",
            "PNC/UI/UniqueNPCEditor/PNC_UniqueNPCEditorWindow_Lifecycle.lua")
        local segmentSource = T.read(
            "ProjectHoomans", "shared",
            "PNC/Translation/PNC_TranslationBootstrap_Segments.lua")

        T.contains(profileSource, "identity.nickname",
            "presentation profile owns canonical nickname metadata")
        T.contains(editorSource, "ISPNCNPCAuthoringEditor",
            "shared authoring component has a stable class")
        T.contains(editorSource, "clearPresentation",
            "shared authoring component clears stale no-selection state")
        T.contains(editorSource, "self:refreshFromAdapter(true)",
            "shared authoring component rebuilds after every valid adapter bind")
        T.contains(debugSource, "ISPNCNPCAuthoringEditor:new",
            "debug creator hosts the shared authoring component")
        T.contains(debugSource, 'mode = "debug"',
            "debug creator uses the debug presentation profile")
        T.contains(companionSource, "ISPNCNPCAuthoringEditor:new",
            "starting companion hosts the shared authoring component")
        T.contains(companionSource, 'mode = "companion"',
            "starting companion uses the companion presentation profile")
        T.contains(companionSource, "PsychopatzFixedWindow",
            "starting companion uses the fixed non-collapsible host")
        T.contains(companionSource, "Store.Save",
            "starting companion exposes the existing preset store")
        T.contains(companionSource, "Store.Load",
            "starting companion loads through the existing preset store")
        T.contains(companionSource, "Presets.ApplyToSession",
            "preset application stays on the canonical session")
        T.contains(adapterSource, "self:_commitCandidate",
            "companion edits use the policy-aware session setter")
        T.contains(adapterSource, "Blueprint.Clear(candidate",
            "companion clears use the policy-aware session clearer")
        T.contains(lifecycleSource, "ISPNCNPCAuthoringEditor",
            "mature editor lifecycle is attached to the shared component")
        T.contains(previewSource, "Model.BuildPortraitSpec",
            "both hosts retain the mature portrait preview path")
        T.contains(previewSource, "previewSpecKey",
            "portrait preview exposes an explicit current spec identity")
        T.contains(adapterSource, "PreviewGenerationIdentity",
            "companion adapter exposes deterministic preview generation identity")
        T.contains(companionSource, "SelectCompanion",
            "companion selection uses one bounded state transaction")
        T.contains(companionSource, "target, combo",
            "companion callbacks use the vanilla combo argument order")
        T.contains(segmentSource, "NPCAuthoring = \"Character\"",
            "authoring labels resolve through the Character catalog")
        T.contains(segmentSource, "Relationship = \"Character\"",
            "relationship labels resolve through the Character catalog")
        T.contains(composerSource, "Composer:FieldRows",
            "canonical field rows remain available for diagnostics")
        T.falsy(string.find(companionSource, "FieldRows(", 1, true),
            "normal companion presentation does not enumerate raw registry rows")
        T.falsy(string.find(companionSource, "<table>", 1, true),
            "normal companion presentation does not render table placeholders")

        PNC = {
            Translation = {
                GetKey = function(_, fallback) return fallback end,
            },
        }
        local Profile = T.load(
            "ProjectHoomans", "client",
            "PNC/UI/NPCAuthoring/PNC_NPCAuthoringEditor_Profile.lua")
        local companionFields = Profile.List("companion")
        local companionIDs = {}
        for _, field in ipairs(companionFields) do companionIDs[field.id] = true end

        T.truthy(companionIDs["identity.forename"],
            "companion profile includes first name")
        T.truthy(companionIDs["identity.nickname"],
            "companion profile includes canonical nickname")
        T.truthy(companionIDs["identity.surname"],
            "companion profile includes surname")
        T.truthy(companionIDs["appearance.hairModel"],
            "companion profile includes hair")
        T.truthy(companionIDs["appearance.beardModel"],
            "companion profile includes beard")
        T.truthy(companionIDs["skills.baseLevels"],
            "companion profile includes shared skills")
        T.truthy(companionIDs["traits.npc"],
            "companion profile includes shared NPC traits")
        T.truthy(companionIDs["traits.physiological"],
            "companion profile includes shared vanilla traits")
        T.truthy(companionIDs["traits.dynamic"],
            "companion profile includes shared dynamic traits")
        T.falsy(companionIDs.factionID,
            "companion profile does not leak debug faction authoring")
        T.equal(Profile.Label("identity.nickname"), "Nickname",
            "profile resolves nickname to a human label")
        T.equal(Profile.SourceHelp("inherited"), "Inherited from Player",
            "profile gives inherited fields a human source explanation")
        T.equal(Profile.SourceHelp("derived"), "Relationship Rule",
            "profile gives derived fields a human source explanation")
    end)

    T.test("simulation_lod", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        PNC = {
            Const = {
                PRESENCE_ABSTRACT = "abstract",
                ORDER_GUARD = "guard",
                ORDER_FOLLOW = "follow",
                ABSTRACT_NEAR_DISTANCE = 80,
                TICK_ABSTRACT_MS = 3000,
                TICK_ABSTRACT_FAR_MS = 15000,
                TICK_ABSTRACT_DORMANT_MS = 60000,
                TICK_LIVE_HOT_MS = 100,
                TICK_LIVE_WARM_MS = 250,
                TICK_LIVE_COLD_MS = 1000,
                SIMULATION_LIVE_IDLE_MS = 1000,
                SIMULATION_VITALS_HOT_MS = 250,
                SIMULATION_VITALS_LIVE_MS = 1000,
                SIMULATION_VITALS_ABSTRACT_MS = 5000,
                SIMULATION_PRESENCE_LIVE_MS = 500,
                SIMULATION_PRESENCE_ABSTRACT_MS = 3000,
                SIMULATION_PATH_HOT_MS = 50,
                SIMULATION_PATH_MOVING_MS = 100,
                SIMULATION_PATH_IDLE_MS = 500,
                FOLLOW_TICK_INTERVAL_MS = 100,
                FOLLOW_DECISION_INTERVAL_MS = 100,
                FOLLOW_IDLE_TICK_INTERVAL_MS = 350,
                ROAM_IDLE_TICK_INTERVAL_MS = 500,
                ABSTRACT_TRAVEL_SPEED = 1.6666667,
                TICK_ABSTRACT_MS = 3000,
            },
        }
        PNC.Travel = {
            Model = {
                IsActive = function(journey)
                    return journey and journey.state == "en_route" or false
                end,
            },
        }

        T.load(ROOT .. "Scheduling/PNC_SimulationClock.lua")
        T.load(ROOT .. "Scheduling/PNC_SimulationLOD.lua")

        local far = {
            x = 0,
            y = 0,
            presenceState = "abstract",
            orderSpec = { kind = "roam" },
            health = { current = 100, max = 100 },
            runtime = {},
        }
        T.truthy(PNC.SimulationLOD.Resolve(far) == "abstract_far",
            "far active NPC received the wrong LOD")
        T.truthy(PNC.SimulationLOD.GetCadence(far) == 15000,
            "far abstract cadence was not reduced")

        local travelling = {
            x = 0,
            y = 0,
            presenceState = "abstract",
            orderSpec = { kind = "travel" },
            travel = { state = "en_route" },
            health = { current = 100, max = 100 },
            runtime = {},
        }
        T.truthy(PNC.SimulationLOD.Resolve(travelling) == "abstract_travel",
            "abstract journey did not receive the travel LOD")
        T.truthy(PNC.SimulationLOD.GetCadence(travelling) == 3000,
            "abstract journey cadence is incorrect")

        local dormant = {
            x = 0,
            y = 0,
            anchorX = 0,
            anchorY = 0,
            presenceState = "abstract",
            orderSpec = { kind = "guard", x = 0, y = 0 },
            health = { current = 100, max = 100 },
            runtime = {},
        }
        T.truthy(PNC.SimulationLOD.Resolve(dormant) == "abstract_dormant",
            "stationary far guard did not become dormant")
        T.truthy(PNC.SimulationLOD.GetCadence(dormant) == 60000,
            "dormant cadence is incorrect")

        far.runtime.nearestPlayerDistSq = 25
        T.truthy(PNC.SimulationLOD.Resolve(far) == "abstract_near",
            "near abstract NPC did not wake to the near tier")
        T.truthy(PNC.SimulationLOD.GetCadence(far) == 3000,
            "near abstract cadence is incorrect")

        far.runtime.forcePresenceCheck = true
        T.truthy(PNC.SimulationLOD.Resolve(far) == "presence_wake"
            and PNC.SimulationLOD.GetCadence(far) == 50,
            "deferred materialization did not retain its fast wake cadence")
        far.runtime.forcePresenceCheck = nil

        local follower = {
            x = 0,
            y = 0,
            presenceState = "live",
            orderSpec = { kind = "follow" },
            health = { current = 100, max = 100 },
            runtime = {},
        }
        local abstractFollower = {
            x = 0,
            y = 0,
            presenceState = "abstract",
            orderSpec = { kind = "follow" },
            health = { current = 100, max = 100 },
            runtime = {},
        }
        T.truthy(PNC.SimulationLOD.Resolve(abstractFollower) == "abstract_follow",
            "far abstract follower did not receive the follower LOD")
        T.truthy(PNC.SimulationLOD.GetCadence(abstractFollower) == 3000,
            "abstract follower retained the far dormant cadence")
        T.truthy(PNC.SimulationLOD.GetDecisionInterval(abstractFollower) == 3000,
            "abstract follower decision cadence was not bounded")
        abstractFollower.runtime.target = { kind = "zombie" }
        T.truthy(PNC.SimulationLOD.Resolve(abstractFollower) == "abstract_follow",
            "stale abstract combat target displaced follower LOD")
        T.truthy(PNC.SimulationLOD.Resolve(follower) == "follow_owner",
            "stationary follower was incorrectly classified as idle")
        T.truthy(PNC.SimulationLOD.GetCadence(follower) == 100,
            "stationary follower retained the one-second wake delay")
        T.truthy(PNC.SimulationLOD.GetDecisionInterval(follower) == 100,
            "moving-owner decisions were not refreshed responsively")
        T.truthy(PNC.SimulationLOD.GetPathInterval(follower) == 100,
            "follow path pumping remained on the idle cadence")

        -- Once a follower has acquired and is holding formation beside a stationary
        -- owner, it must leave the 100 ms hot tier. This is the common steady-state
        -- case for groups and is where population-scale savings matter most.
        follower.runtime.followState = {
            mode = "formation_hold",
            ownerMoving = false,
        }
        T.truthy(PNC.SimulationLOD.Resolve(follower) == "follow_idle",
            "stationary formation follower remained in the hot tier")
        T.truthy(PNC.SimulationLOD.GetCadence(follower) == 350,
            "stationary formation follower did not receive the cool cadence")
        T.truthy(PNC.SimulationLOD.GetDecisionInterval(follower) == 350,
            "stationary follower decisions were not throttled")
        T.truthy(PNC.SimulationLOD.GetPathInterval(follower) == 500,
            "stationary follower kept pumping an inactive path")

        -- Owner movement/path acquisition must wake the follower immediately on its
        -- next scheduled decision and return path servicing to the moving cadence.
        follower.runtime.followState.ownerMoving = true
        T.truthy(PNC.SimulationLOD.Resolve(follower) == "follow_owner",
            "moving owner did not wake a stationary follower")
        T.truthy(PNC.SimulationLOD.GetCadence(follower) == 100,
            "moving owner did not restore responsive follow cadence")
        follower.runtime.followState.ownerMoving = false
        follower.runtime.pathing = { phase = "active" }
        T.truthy(PNC.SimulationLOD.Resolve(follower) == "follow_owner",
            "active follow path was incorrectly cooled")
        T.truthy(PNC.SimulationLOD.GetPathInterval(follower) == 100,
            "active follow path did not retain its moving pump cadence")

        -- A completed moveIntent is historical bookkeeping, not proof that an NPC is
        -- still moving. Treating it as live kept roamers hot forever and prevented
        -- ambient scenes from becoming eligible.
        local idleRoamer = {
            x = 0,
            y = 0,
            presenceState = "live",
            orderSpec = { kind = "roam" },
            health = { current = 100, max = 100 },
            runtime = {
                moveIntent = { kind = "move" },
                roaming = { phase = "idle" },
            },
        }
        T.truthy(PNC.SimulationLOD.Resolve(idleRoamer) == "roam_idle",
            "stale move intent kept an idle roamer in the moving tier")
        T.truthy(PNC.SimulationLOD.GetCadence(idleRoamer) == 500,
            "idle roamer did not receive the population-safe cadence")
        T.truthy(PNC.SimulationLOD.GetPathInterval(idleRoamer) == 500,
            "idle roamer kept pumping an inactive path")

        T.truthy(PNC.SimulationClock.IsDue(far, "vitals", 1000, 5000, false),
            "new subsystem clock was not due")
        T.truthy(not PNC.SimulationClock.IsDue(far, "vitals", 2000, 5000, false),
            "subsystem clock ignored its independent deadline")
        PNC.SimulationClock.Wake(far, "vitals", 2000)
        T.truthy(PNC.SimulationClock.IsDue(far, "vitals", 2000, 5000, false),
            "woken subsystem clock did not run")

        PNC.PathService = {
            Internal = {
                Core = {
                    Distance = function(x1, y1, x2, y2)
                        local dx = x2 - x1
                        local dy = y2 - y1
                        return math.sqrt(dx * dx + dy * dy)
                    end,
                },
            },
        }
        T.load(ROOT .. "Pathing/PNC_PathService/PNC_PathService_Motion.lua")

        far.x = 0
        far.y = 0
        far.z = 0
        far.runtime.abstractStepElapsedMs = 15000
        PNC.PathService.AdvanceAbstract(far, 100, 0, 0, 0)
        T.truthy(math.abs(far.x - 25) < 0.001,
            "abstract travel speed changed with the slower cadence")
    end)

    T.test("sleep_executor_renewal", function()
        -- uses shared kernel T
        local now = 1000
        local renewals = 0
        local executors = {}
        local record = { id = "npc:1", runtime = {
            facilityActivity = { phase = "TRAVELLING" },
        } }

        PsychopatzCore = { RuntimeRole = {
            AllowsServerCode = function() return true end,
        } }
        PNC = {
            Core = { Now = function() return now end },
            Registry = { Get = function() return record end },
            FacilityReservations = {
                ByID = { ["bed:1"] = { id = "bed:1" } },
                Start = function(id, ttl)
                    T.equal(id, "bed:1", "renewed reservation")
                    T.equal(ttl, 30000, "renewal ttl")
                    renewals = renewals + 1
                    return true
                end,
            },
            Tasking = { Commands = {
                RegisterExecutor = function(name, executor) executors[name] = executor end,
                MarkDirty = function() error("valid sleep lease was invalidated") end,
            } },
            TaskLeaseService = { SetPhase = function(_, phase)
                T.equal(phase, "TRAVEL", "travelling sleep phase")
            end },
            NeedsUtils = { WorldAgeHours = function() return 1 end },
            IndividualNeeds = { Commands = {} },
        }

        local Subject = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_TaskExecutors.lua")

        T.truthy(Subject, "subject did not load")
        local lease = { leaseId = "lease:1", npcId = record.id,
            reservationId = "bed:1" }
        T.truthy(executors.LIVE.Tick(lease), "live sleep executor remains valid")
        T.equal(renewals, 1, "travel renews the bed before expiry")
        now = 5000
        T.truthy(executors.LIVE.Tick(lease), "renewal interval keeps lease alive")
        T.equal(renewals, 1, "bed is not renewed on every tick")
        now = 12000
        T.truthy(executors.LIVE.Tick(lease), "later travel tick remains valid")
        T.equal(renewals, 2, "bed renews again during long travel")
    end)

    T.test("sleep_placement", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local squares = {}
        local other = {}
        local blocked = false
        local body = { x = 10.5, y = 20.5, z = 0 }
        function body:getX() return self.x end
        function body:getY() return self.y end
        function body:getZ() return self.z end

        local function square(free, moving)
            return {
                isFree = function() return free end,
                getMovingObjects = function() return moving or {} end,
            }
        end

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":"
                        .. tostring(z)] or blocked and square(true, { other })
                end,
            }
        end

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Distance = function(x1, y1, x2, y2)
                    local dx, dy = x2 - x1, y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            LiveBodyControl = {
                SetAuthoritativePosition = function(target, x, y, z)
                    target.x, target.y, target.z = x, y, z
                end,
            },
        }

        squares["10:20:0"] = square(true, { body })
        local placement = require
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_SleepPlacement"
        local Internal = PNC.FacilityJobsBehaviorInternal
        local record = { id = "npc:placement", runtime = {} }
        local runtime = {
            capability = "sleep", positioned = false,
            approachCandidates = {},
            approachPosition = nil,
        }
        local order = {
            capability = "sleep", x = 10.5, y = 20.5, z = 0,
            interactionX = 11.5, interactionY = 20.5, interactionZ = 0,
            sleepAnchorX = 11, sleepAnchorY = 20.5, sleepGridWidth = 2,
            sleepGridHeight = 1,
        }
        T.truthy(placement == Internal, "sleep placement module exports its internal API")
        local entered, entryReason = Internal.TrySnapToSleep(
            record, body, runtime, order)
        T.truthy(entered, "sleep entry snaps from a valid approach square")
        T.equal(entryReason, "SLEEP_POSITIONED", "sleep entry reports its snap state")
        T.equal(body.x, 11.5, "sleep entry writes the interaction pose")

        squares["10:20:0"] = square(true, {})
        local exit, exitReason = Internal.FindSleepExit(record, body, runtime, order)
        T.truthy(exit, "sleep wake finds a free exit square")
        T.equal(exitReason, nil, "free sleep exit has no rejection reason")
        local exited = Internal.CommitSleepExit(record, body, runtime, exit)
        T.truthy(exited, "sleep wake commits the validated exit square")
        T.equal(body.x, 10.5, "sleep wake returns to the free approach square")

        squares["10:20:0"] = square(true, { other })
        blocked = true
        runtime.positioned = true
        runtime.approachPosition = { x = 10.5, y = 20.5, z = 0 }
        local blockedExit, blockedReason = Internal.FindSleepExit(
            record, body, runtime, order)
        T.equal(blockedExit, nil, "occupied sleep exit is not selected")
        T.equal(blockedReason, "SLEEP_SQUARE_OCCUPIED",
            "occupied sleep exit reports the moving-object guard")

        blocked = false
        local floorBody = { x = 30.5, y = 40.5, z = 0 }
        function floorBody:getX() return self.x end
        function floorBody:getY() return self.y end
        function floorBody:getZ() return self.z end
        squares["30:40:0"] = square(true, { floorBody })
        local floorRecord = { id = "npc:floor-placement", runtime = {} }
        local floorRuntime = {
            capability = "sleep", positioned = false,
            approachPosition = nil, approachCandidates = {},
        }
        local floorOrder = {
            capability = "sleep", x = 30.5, y = 40.5, z = 0,
        }
        local floorEntered, floorEntryReason = Internal.TrySnapToSleep(
            floorRecord, floorBody, floorRuntime, floorOrder)
        T.truthy(floorEntered, "floor sleep records its live approach position")
        T.equal(floorEntryReason, "SLEEP_APPROACH_RECORDED",
            "floor sleep reports its non-object placement state")
        T.truthy(floorRuntime.approachPosition,
            "floor sleep retained a wake position")
        floorRuntime.approachPosition = nil
        local floorExit, floorExitReason = Internal.FindSleepExit(
            floorRecord, floorBody, floorRuntime, floorOrder)
        T.truthy(floorExit, "floor sleep finds the current free body square")
        T.equal(floorExitReason, nil,
            "floor sleep current-square exit has no rejection reason")
        T.truthy(Internal.CommitSleepExit(
            floorRecord, floorBody, floorRuntime, floorExit),
            "floor sleep commits its validated exit")
        T.equal(floorBody.x, 30.5,
            "floor sleep exit keeps the body in the validated free square")
    end)

    T.test("sleep_spot_resolver", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local function javaList(values)
            return {
                size = function() return #values end,
                get = function(_, index) return values[index + 1] end,
            }
        end

        local bedObjects = {}
        local squares = {}
        local function square(x, y, objects, free)
            local value = {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return 0 end,
                getObjects = function() return javaList(objects or {}) end,
                isFree = function() return free ~= false end,
            }
            squares[x .. ":" .. y .. ":0"] = value
            return value
        end

        local sleepSquare = square(10, 20, bedObjects, false)
        square(10, 21, {}, true)
        square(11, 20, {}, true)
        square(10, 19, {}, true)
        square(9, 20, {}, true)

        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[x .. ":" .. y .. ":" .. z]
                end,
            }
        end

        PNC = {}
        local Targets = require "PNC/Settlement/PNC_InteractionTargetResolver"
        local component = {
            id = "sleep_a", revision = 1, kind = "anchor", role = "sleep.bed",
            targetResolver = "sleepSpot", x = 10, y = 20, z = 0,
        }

        local target = Targets.Resolve(component)[1]
        T.equal(target.sceneId, "facility.sleep.floor", "empty spot uses floor XML")
        T.equal(target.x, 10.5, "floor sleep x")
        T.equal(target.y, 20.5, "floor sleep y")
        T.equal(target.interactionX, nil, "floor sleep does not teleport")

        local sofaProperties = {
            get = function(_, key)
                local values = { CustomName = "Sofa", Facing = "E" }
                return values[key]
            end,
        }
        local sofaSprite = {
            getName = function() return "furniture_seating_01_0" end,
            getProperties = function() return sofaProperties end,
            tilesetName = "furniture_seating",
        }
        local sofaObject = {
            getSprite = function() return sofaSprite end,
            getProperties = function() return sofaProperties end,
        }
        bedObjects[1] = sofaObject
        target = Targets.Resolve(component)[1]
        T.equal(target.sceneId, "facility.sleep.sofa",
            "legacy sleep spots recognize approved sofas")
        T.equal(target.sleepSurface, "sofa",
            "legacy sofa targets preserve their sleep classification")

        local properties = {
            get = function(_, key)
                local values = { CustomName = "Bed", BedType = "GoodBed", Facing = "E" }
                return values[key]
            end,
        }
        local grid = {
            getSpriteGridPosX = function() return 0 end,
            getSpriteGridPosY = function() return 0 end,
            getWidth = function() return 2 end,
            getHeight = function() return 1 end,
        }
        local sprite = {
            getName = function() return "furniture_bedding_01_0" end,
            getProperties = function() return properties end,
            getSpriteGrid = function() return grid end,
        }
        bedObjects[1] = {
            getSprite = function() return sprite end,
            getProperties = function() return properties end,
        }

        target = Targets.Resolve(component)[1]
        T.equal(target.sceneId, "facility.sleep.bed", "new bed changes XML without reassignment")
        T.equal(target.x, 10.5, "bed approach x")
        T.equal(target.y, 21.5, "bed approach y")
        T.equal(target.interactionX, 11, "2x1 single bed center x")
        T.equal(target.interactionY, 20.5, "2x1 single bed center y")
        T.equal(target.interactionAxis, "x", "bed long axis")
        T.equal(target.sleepSurface, "bed", "bed surface metadata")
        T.equal(target.sleepAnchorX, 11, "bed target carries the sprite-grid center")
        T.equal(target.sleepGridWidth, 2,
            "bed target carries sprite-grid dimensions")
        local bedTargets = Targets.Resolve(component)
        T.equal(#bedTargets, 1, "2x1 single bed exposes one sleep slot")
        T.equal(bedTargets[1].sleepSlotId, "slot:1",
            "legacy bed first slot is stable")

        grid.getHeight = function() return 2 end
        local doubleBedTargets = Targets.Resolve(component)
        T.equal(#doubleBedTargets, 2, "2x2 double bed exposes two lateral sleep slots")
        T.equal(doubleBedTargets[1].sleepSlotId, "slot:1", "double bed first slot is stable")
        T.equal(doubleBedTargets[2].sleepSlotId, "slot:2", "double bed second slot is stable")
        T.truthy(doubleBedTargets[1].interactionY ~= doubleBedTargets[2].interactionY,
            "double bed sleepers are offset laterally across the mattress")
        grid.getHeight = function() return 1 end

        bedObjects[1] = nil
        component.targetResolver = nil
        target = Targets.Resolve(component)[1]
        T.equal(target.sceneId, "facility.sleep.floor",
            "legacy resolver-less spot returns to floor XML")
    end)

    T.test("sleep_surface_rules", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Rules = require "PsychopatzCore/World/PsychopatzSquareRules"

        local function properties(values)
            return {
                get = function(_, key) return values[key] end,
            }
        end

        local function object(options)
            options = options or {}
            local spriteProperties = properties(options.spriteProperties or {})
            local sprite = {
                getName = function() return options.spriteName or "" end,
                getProperties = function() return spriteProperties end,
                tilesetName = options.tilesetName,
            }
            if options.grid then
                local grid = options.grid
                sprite.getSpriteGrid = function() return {
                    getWidth = function() return grid.width end,
                    getHeight = function() return grid.height end,
                } end
            end
            return {
                getName = function() return options.name end,
                getSprite = function() return sprite end,
                getProperties = function() return properties(options.properties or {}) end,
            }
        end

        local bed = object({
            name = "Bedroom Bed",
            properties = { CustomName = "Bed", BedType = "AverageBed" },
            spriteName = "furniture_bedding_01_0",
        })
        T.equal(Rules.ClassifySleepSurface(bed), "bed",
            "real beds remain valid sleep surfaces")

        local tent = object({
            name = "Tent",
            properties = { CustomName = "Tent", BedType = "BadBed" },
            spriteName = "camping_01_0",
        })
        T.equal(Rules.ClassifySleepSurface(tent), "bed",
            "tents retain the native bad-bed sleep classification")

        local sleepingBag = object({
            name = "Sleeping Bag",
            properties = { CustomName = "Sleeping Bag", BedType = "BadBed" },
            spriteName = "camping_02_0",
        })
        T.equal(Rules.ClassifySleepSurface(sleepingBag), "bed",
            "sleeping bags retain the native bad-bed sleep classification")

        local bedsideTable = object({
            name = "Bedside Table",
            properties = { CustomName = "Bedside Table" },
            spriteName = "furniture_storage_01_0",
        })
        T.falsy(Rules.IsActualBed(bedsideTable),
            "bedside furniture is not treated as a bed")
        T.falsy(Rules.ClassifySleepSurface(bedsideTable),
            "bedside furniture has no sleep classification")

        local diningChair = object({
            name = "Dining Chair",
            properties = {
                CustomName = "Dining Chair", BedType = "BadChair",
                FurnitureType = "Seating",
            },
            spriteName = "furniture_seating_01_0",
            tilesetName = "furniture_seating",
        })
        T.falsy(Rules.IsSleepSurface(diningChair),
            "ordinary dining chairs are not sleep surfaces")

        local stool = object({
            name = "Bar Stool",
            properties = { CustomName = "Bar Stool", FurnitureType = "Seating" },
            spriteName = "furniture_seating_01_20",
            tilesetName = "furniture_seating",
        })
        T.falsy(Rules.IsSleepSurface(stool),
            "stools are not sleep surfaces")

        local mislabeledChair = object({
            name = "Dining Chair",
            properties = {
                CustomName = "Bed", BedType = "GoodBed",
                FurnitureType = "Seating",
            },
            spriteName = "furniture_seating_01_0",
            tilesetName = "furniture_seating",
        })
        T.falsy(Rules.IsActualBed(mislabeledChair),
            "generic seating remains rejected despite bed metadata")

        local sofa = object({
            name = "Sofa",
            properties = { CustomName = "Sofa", FurnitureType = "Seating" },
            spriteName = "furniture_seating_01_0",
            tilesetName = "furniture_seating",
            grid = { width = 2, height = 1 },
        })
        T.equal(Rules.ClassifySleepSurface(sofa), "sofa",
            "named multi-tile sofas are classified separately")

        local genericLargeSeat = object({
            name = "Large Bench",
            properties = { FurnitureType = "Seating" },
            spriteName = "furniture_seating_01_0",
            tilesetName = "furniture_seating",
            grid = { width = 2, height = 1 },
        })
        T.falsy(Rules.ClassifySleepSurface(genericLargeSeat),
            "multi-tile benches remain excluded from sofa sleep")
    end)

    T.test("sleep_transition_audit", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local logs = {}
        local now = 1000

        PNC = {
            Core = {
                Now = function() return now end,
                LogInfo = function(message)
                    logs[#logs + 1] = tostring(message)
                end,
            },
            LiveBodyControl = {
                GetActionContextStateName = function()
                    return "bumped"
                end,
            },
            FacilityJobsBehaviorInternal = {},
        }

        local Diagnostics = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua"
        )
        Diagnostics.SetSleepAuditEnabled(true)
        logs = {}

        local object = { satChair = false }
        function object:setSatChair(value) self.satChair = value == true end
        function object:isFurnitureOccupied() return false end

        local body = {
            x = 11.5,
            y = 20.5,
            z = 0,
            bed = nil,
            modData = {
                PNC_BumpRequestedType = "PNC_SleepBed",
                PNC_BumpActionLease = true,
            },
            variables = {
                OnBed = false,
                SittingOnFurniture = false,
            },
        }
        function body:getX() return self.x end
        function body:getY() return self.y end
        function body:getZ() return self.z end
        function body:getModData() return self.modData end
        function body:getActionStateName() return "bumped" end
        function body:getBumpType() return "PNC_SleepBed" end
        function body:getBed() return self.bed end
        function body:getVariableBoolean(name) return self.variables[name] == true end
        function body:setOnFloor() end
        function body:setSitOnGround() end
        function body:setSitOnFurnitureObject(value) self.furniture = value end
        function body:setSitOnFurnitureDirection(value) self.direction = value end
        function body:reportEvent(eventName) self.lastEvent = eventName end
        function body:setIsResting(value) self.resting = value == true end
        function body:setBed(value) self.bed = value end
        function body:clearVariable(name) self.variables[name] = nil end

        local record = {
            id = "sleep-audit-npc",
            x = body.x,
            y = body.y,
            z = body.z,
            runtime = {
                capability = "sleep",
                sleepSurface = "bed",
                resourceKey = "bed:11:20:0",
                phase = "STARTING",
                arrivalSettled = true,
                positioned = true,
                sleepSurfaceEntered = false,
                animationScene = {
                    id = "facility.sleep.bed",
                    bump = "SleepBed",
                },
            },
        }

        local Internal = PNC.FacilityJobsBehaviorInternal
        Internal.LiveSleepObject = function() return object end
        IsoDirections = { S = "S" }

        local Surfaces = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces.lua"
        )

        local prepared, prepareReason = Surfaces.PrepareSleepSurface(
            record,
            body,
            record.runtime,
            { sleepSurface = "bed", sleepFacing = "S" }
        )
        T.truthy(prepared and prepareReason == nil,
            "sleep surface preparation failed in the audit seam")
        T.truthy(record.runtime.sleepSurfaceEntered,
            "sleep surface entry did not latch")
        T.truthy(body.bed == object,
            "sleep surface entry did not assign the bed object")
        T.contains(logs[1], "event=sleep_surface_entry_attempt",
            "sleep entry attempt was not logged")
        T.contains(logs[2], "event=sleep_surface_entry_complete",
            "sleep entry completion was not logged")
        T.contains(logs[2], "surface=bed",
            "sleep audit omitted the selected surface")
        T.contains(logs[2], "scene=facility.sleep.bed",
            "sleep audit omitted the active scene")
        T.contains(logs[2], "requestedBump=PNC_SleepBed",
            "sleep audit omitted the requested bump")

        Surfaces.ClearSleepSurface(record, body, record.runtime)
        T.falsy(record.runtime.sleepSurfaceEntered,
            "sleep surface cleanup did not clear the entry latch")
        T.truthy(body.bed == nil,
            "sleep surface cleanup did not clear the bed object")
        T.contains(logs[3], "event=sleep_surface_clear_begin",
            "sleep cleanup start was not logged")
        T.contains(logs[4], "event=sleep_surface_clear_complete",
            "sleep cleanup completion was not logged")

        Diagnostics.SetSleepAuditEnabled(false)
        T.falsy(Diagnostics.LogSleepState(
            "disabled",
            record,
            body,
            record.runtime.animationScene,
            "disabled"
        ), "disabled sleep audit still emitted an event")
    end)

    T.test("spatial_throttle", function()
        -- uses shared kernel T
        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Spatial/PNC_SpatialIndex.lua")

        local scans = 0
        local now = 1000
        local zombies = {
            {
                isDead = function() return false end,
                getX = function() return 2 end,
                getY = function() return 2 end,
                getModData = function(self)
                    self.data = self.data or {}
                    return self.data
                end,
            },
        }

        PNC = {
            Const = {
                SPATIAL_CELL_SIZE = 16,
                SPATIAL_REBUILD_MS = 100,
                PRESENCE_CORPSE = "corpse",
            },
            Core = {
                Now = function() return now end,
                GenerateID = function() return "zombie-1" end,
                ForEachPlayer = function() end,
                IsManagedNPCBody = function() return false end,
            },
            Registry = {
                ForEach = function() end,
            },
        }
        getCell = function()
            return {
                getZombieList = function()
                    scans = scans + 1
                    return {
                        size = function() return #zombies end,
                        get = function(_, index) return zombies[index + 1] end,
                    }
                end,
            }
        end

        T.load(FILE)

        T.equal(PNC.SpatialIndex.Rebuild(now, false), true, "initial rebuild")
        T.equal(scans, 1, "initial zombie scan")
        now = 1050
        T.equal(PNC.SpatialIndex.Rebuild(now, false), false, "throttled rebuild")
        T.equal(scans, 1, "throttled scan count")
        T.equal(PNC.SpatialIndex.Rebuild(now, true), true, "forced rebuild")
        T.equal(scans, 2, "forced scan count")
        T.equal(#PNC.SpatialIndex.QueryZombies(2, 2, 4), 1,
            "indexed zombie query")
    end)

    T.test("split_fence_traversal", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
        })

        local now = 1000
        local bumpTypes = {}
        local finished = false
        local moveWarnings = {}
        local pathInvalidations = {}
        local traversalEvents = {}
        local traversalWriteOptions

        local fromSquare = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local toSquare = {
            getX = function() return 1 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local zombie = {
            x = 0.5,
            y = 0.5,
            z = 0,
            variables = {},
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            setX = function(self, value) self.x = value end,
            setY = function(self, value) self.y = value end,
            setZ = function(self, value) self.z = value end,
            setVariable = function(self, key, value)
                self.variables[key] = value
            end,
            getVariableBoolean = function(self, key)
                return self.variables[key] == true
            end,
            getVariableString = function(self, key)
                return tostring(self.variables[key] or "")
            end,
            getActionStateName = function() return "bumped" end,
            setTarget = function() end,
            setPath2 = function() end,
            setRunning = function() end,
        }

        PNC = {
            Core = { Now = function() return now end },
            PathService = {
                Internal = {
                    Core = { Now = function() return now end },
                    syncRecordPosition = function(record, body)
                        record.x = body:getX()
                        record.y = body:getY()
                        record.z = body:getZ()
                    end,
                },
            },
            Animation = {
                PlayBump = function(_, _, bumpType)
                    bumpTypes[#bumpTypes + 1] = bumpType
                end,
                FinishBump = function()
                    finished = true
                end,
            },
            LiveBodyControl = {
                IsMultiplayer = function() return false end,
                SetManagedBodyUseless = function() end,
                SuppressZombieState = function() end,
                SetAuthoritativePosition = function(body, x, y, z)
                    body:setX(x)
                    body:setY(y)
                    body:setZ(z)
                end,
            },
            ActorControl = {
                IsPuppetOwned = function() return true end,
                CanWrite = function(_, _, laneName, options)
                    traversalWriteOptions = {
                        lane = laneName,
                        options = options,
                    }
                    return options and options.allowPuppetMovement == true
                end,
                NoteBlocked = function() end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_TraversalAction.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/PNC_PathService_TraversalRuntime.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionPassage.lua"
        )

        local lane = {}
        local record = { id = "split-fence" }
        local internal = PNC.PathService.Internal
        internal.logMoveWarning = function(_, _, _, event, reason, detail)
            moveWarnings[#moveWarnings + 1] = {
                event = event,
                reason = reason,
                detail = detail,
            }
        end
        internal.logMoveDebug = function() end
        internal.logTraversalEvent = function(_, _, _, event, reason, detail)
            traversalEvents[#traversalEvents + 1] = {
                event = event,
                reason = reason,
                detail = detail,
            }
        end
        internal.describeGoal = function() return "test_goal" end
        local function installPathPlanner()
            PNC.EnginePathPlanner = {
                Invalidate = function(_, reason, body)
                    pathInvalidations[#pathInvalidations + 1] = {
                        reason = reason,
                        body = body,
                    }
                end,
            }
        end
        T.truthy(PNC.PathService.Internal.beginTraversalAction(
            zombie,
            record,
            lane,
            {
                kind = "fence_climb",
                anim = "PNC_ClimbFence",
                startAnim = "PNC_LegacyClimbFenceStart",
                endAnim = "PNC_LegacyClimbFenceEnd",
                upDurationMs = 420,
                crossingDurationMs = 560,
                finishHoldMs = 320,
                fromX = 0.5,
                fromY = 0.5,
                fromZ = 0,
                toX = 1.5,
                toY = 0.5,
                toZ = 0,
                fromSquare = fromSquare,
                toSquare = toSquare,
                travelDurationMs = 600,
            }
        ), "split fence traversal did not start")
        T.equal(bumpTypes[1], "PNC_LegacyClimbFenceStart",
            "split fence did not start with the raise clip")

        now = 1200
        T.truthy(PNC.PathService.Internal.updateTraversalAction(
            zombie, record, lane, now
        ), "raise phase ended early")
        T.truthy(traversalWriteOptions
            and traversalWriteOptions.options.allowPuppetMovement == true,
            "Puppet Opera-owned traversal did not use its movement write allowance")
        T.equal(zombie.x, 0.5, "raise phase moved before the transfer event")

        zombie.variables.PNCTraversalPhase = "transfer"
        now = 1420
        T.truthy(PNC.PathService.Internal.updateTraversalAction(
            zombie, record, lane, now
        ), "crossing phase did not start")
        T.equal(bumpTypes[2], nil,
            "split fence changed clips before the transition settled")
        T.equal(lane.traversalAction.phase, "cross_pending",
            "split fence did not hold the transition boundary")
        T.equal(zombie.x, 0.5, "crossing did not begin at the fence contact")

        now = 1480
        T.truthy(PNC.PathService.Internal.updateTraversalAction(
            zombie, record, lane, now
        ), "split fence did not resume after the transition settled")
        T.equal(bumpTypes[2], "PNC_LegacyClimbFenceEnd",
            "split fence did not select the landing clip")
        T.equal(lane.traversalAction.phase, "cross",
            "split fence did not enter its crossing phase")

        now = 1700
        T.truthy(PNC.PathService.Internal.updateTraversalAction(
            zombie, record, lane, now
        ), "crossing phase was released before the landing clip")
        T.truthy(zombie.x > 0.5 and zombie.x < 1.5,
            "crossing phase did not move toward the landing square")

        zombie.variables.PNCTraversalPhase = "finished"
        zombie.variables.BumpAnimFinished = true
        now = 2050
        lane.navigationProvider = "engine_path"
        lane.goal = { x = 2.5, y = 0.5, z = 0 }
        installPathPlanner()
        local handled, state = internal.updateScriptedSpecialMove(
            zombie, record, lane, now
        )
        T.truthy(handled, "split fence completion was not handled")
        T.equal(state, "traversal_completed",
            "normal split fence completion changed state")
        T.equal(zombie.x, 1.5, "split fence did not land on the other side")
        T.falsy(lane.traversalAction, "split fence action was not cleared")
        T.truthy(finished, "split fence did not release its bump")
        T.equal(#pathInvalidations, 0,
            "normal split fence completion invalidated its route")
        PNC.EnginePathPlanner = nil

        -- Missing XML phase/finish events must still complete on the bounded
        -- profile deadline. This characterizes the fallback before phase policy is
        -- extracted from the scripted executor.
        finished = false
        zombie.variables = {}
        zombie.x = 0.5
        zombie.y = 0.5
        now = 3000
        T.truthy(PNC.PathService.Internal.beginTraversalAction(
            zombie,
            record,
            lane,
            {
                kind = "fence_climb",
                anim = "PNC_ClimbFence",
                startAnim = "PNC_LegacyClimbFenceStart",
                endAnim = "PNC_LegacyClimbFenceEnd",
                upDurationMs = 420,
                crossingDurationMs = 560,
                finishHoldMs = 320,
                fromX = 0.5,
                fromY = 0.5,
                fromZ = 0,
                toX = 1.5,
                toY = 0.5,
                toZ = 0,
                fromSquare = fromSquare,
                toSquare = toSquare,
                travelDurationMs = 600,
            }
        ), "timeout traversal did not start")
        now = 3420
        T.truthy(PNC.PathService.Internal.updateTraversalAction(
            zombie, record, lane, now
        ), "deadline did not enter the pending handoff")
        T.equal(lane.traversalAction.phase, "cross_pending",
            "missing transfer event did not use the profile deadline")
        now = 3480
        T.truthy(PNC.PathService.Internal.updateTraversalAction(
            zombie, record, lane, now
        ), "timeout traversal did not enter crossing")
        now = 4300
        installPathPlanner()
        handled, state = internal.updateScriptedSpecialMove(
            zombie, record, lane, now
        )
        T.truthy(handled, "timeout traversal handoff was not handled")
        T.equal(state, "traversal_completed",
            "crossed traversal did not complete without an animation signal")
        T.equal(lane.lastTraversalFinishReason, "crossed",
            "crossed traversal completion reason")
        T.equal(zombie.x, 1.5, "timeout traversal did not reach its landing")
        T.truthy(finished, "timeout traversal did not release its bump")
        T.equal(#pathInvalidations, 0,
            "crossed traversal incorrectly invalidated its native route")
        T.equal(lane.ownerMode, "fake_locomotion",
            "crossed traversal did not return ownership to locomotion")
        local timeoutEvent = traversalEvents[#traversalEvents]
        T.equal(timeoutEvent.event, "complete",
            "crossed timeout was not logged as traversal completion")
        T.equal(timeoutEvent.reason, "crossed",
            "crossed timeout completion reason changed")
        T.contains(timeoutEvent.detail, "crossed=true",
            "timeout traversal log lost the crossing result")
        T.contains(timeoutEvent.detail, "finished=false",
            "timeout traversal log lost the animation result")
        T.contains(timeoutEvent.detail, "timedOut=true",
            "timeout traversal log lost the deadline result")
    end)

    T.test("state_remediation_watcher", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "client" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        PNC = { Core = { Now = function() return 100000 end } }

        local weatherState = {
            isRaining = true,
            rainIntensity = 0.85, -- storm
            fogIntensity = 0,
            isSnowing = false,
            snowIntensity = 0,
            windIntensity = 0.3,
            windKph = 18,
            temp = 14,
            isThunder = false,
            isBlizzard = false,
            isTropical = false,
        }

        function getClimateManager()
            return {
                isRaining = function() return weatherState.isRaining end,
                getRainIntensity = function() return weatherState.rainIntensity end,
                getFogIntensity = function() return weatherState.fogIntensity end,
                isSnowing = function() return weatherState.isSnowing end,
                getSnowIntensity = function() return weatherState.snowIntensity end,
                getWindIntensity = function() return weatherState.windIntensity end,
                getWindspeedKph = function() return weatherState.windKph end,
                getTemperature = function() return weatherState.temp end,
                getIsThunderStorming = function() return weatherState.isThunder end,
                getWeatherPeriod = function()
                    return {
                        isRunning = function() return weatherState.isBlizzard or weatherState.isTropical or weatherState.isThunder end,
                        isBlizzard = function() return weatherState.isBlizzard end,
                        isTropicalStorm = function() return weatherState.isTropical end,
                        isThunderStorm = function() return weatherState.isThunder end,
                    }
                end,
            }
        end

        -- 1. Load & verify both relief .convo packs
        local Catalog = require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
        local ConvoDSL = require "PNC/ConvoEngine/ConvoDSL/ConvoDSL"
        local convoFiles = {
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/world/world_exposure_relief.convo",
            "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/needs/needs_relief.convo",
        }
        for _, path in ipairs(convoFiles) do
            local fh = assert(io.open(path, "r"), "convo file exists: " .. path)
            local text = fh:read("*a")
            fh:close()
            local script, err = ConvoDSL.ParseText(text, path, "EN")
            T.equal(err, nil, "parse clean: " .. path)
            ConvoDSL.ApplyScripts({ script }, "EN")
        end

        local reliefChecks = {
            { "semantic.world.exposure.relief", "out_of_rain_open" },
            { "semantic.world.exposure.relief", "dried_off_open" },
            { "semantic.world.exposure.relief", "warmed_up_open" },
            { "semantic.world.exposure.relief", "cooled_down_open" },
            { "semantic.world.exposure.relief", "weather_cleared_open" },
            { "semantic.needs.relief", "wound_healed_open" },
            { "semantic.needs.relief", "fed_hydrated_open" },
            { "semantic.needs.relief", "rested_open" },
            { "semantic.needs.relief", "cold_recovered_open" },
            { "semantic.needs.relief", "panic_calmed_open" },
        }
        for _, c in ipairs(reliefChecks) do
            local sel = Catalog.Select(c[1], { npcID = "ai1", combatReactionRole = c[2] }, "s1")
            T.truthy(sel ~= nil and type(sel.fallback) == "string" and #sel.fallback > 0,
                "resolved " .. c[1] .. " role=" .. c[2])
        end

        -- 2. Test actor-agnostic AI-controlled group + hysteresis + remediation + StoryMoment
        local Beats = require "PNC/ConvoEngine/PNC_SemanticDialogueBeats"
        local Dir = PNC.ConvoEngine.ConversationDirector

        -- Pure AI-controlled squad (no player owner, no player moodles)
        local aiMemberA = {
            id = "ai_alpha",
            alive = true,
            isIndoors = false,
            health = { state = "injured", bleeding = true },
            needs = { hunger = 0.2, thirst = 0.2, fatigue = 0.2 },
            conditionStats = { wetness = 50, wetLevel = 2, panic = 0, stress = 0 },
        }
        local aiMemberB = {
            id = "ai_beta",
            alive = true,
            isIndoors = false,
            health = { state = "normal", bleeding = false },
            needs = { hunger = 0.2, thirst = 0.2, fatigue = 0.2 },
            conditionStats = { wetness = 45, wetLevel = 2, panic = 0, stress = 0 },
        }
        local aiGroup = {
            key = "faction:ai_squad_1",
            members = { aiMemberA, aiMemberB },
        }

        local origFindGroups = Beats.FindCalmGroupsNearPlayer
        local origEmit = Beats.Emit
        local origEmitGroups = Beats.EmitForNearbyGroups
        local emitted = {}
        Beats.FindCalmGroupsNearPlayer = function() return { aiGroup } end
        Beats.Emit = function(eventName, payload)
            emitted[#emitted + 1] = { eventName = eventName, payload = payload }
            return true, "ok"
        end
        Beats.EmitForNearbyGroups = function(eventName, payload)
            emitted[#emitted + 1] = { eventName = eventName, payload = payload }
            return true, "ok", 1
        end

        local auditEvents = {}
        PNC.PerformanceScalingDiagnostics = {
            BeatsAuditEnabled = true,
            LogBeatsAudit = function(ev, fields)
                auditEvents[ev] = fields
                return true
            end,
        }

        Beats.ResetRuntime()

        -- Step A: Hysteresis check (outside for 3s < 10s, then indoors -> must NOT emit relief)
        Beats.CheckStateWatchers(100000)
        aiMemberA.isIndoors = true
        aiMemberB.isIndoors = true
        Beats.CheckStateWatchers(103000)
        T.equal(#emitted, 0, "short 3s flicker below hysteresis does not emit relief")

        -- Step B: AI squad goes outside in storm for 15s (arms rain_shelter + wound_healed + weather_cleared)
        aiMemberA.isIndoors = false
        aiMemberB.isIndoors = false
        Beats.CheckStateWatchers(200000)
        Beats.CheckStateWatchers(225000) -- dwell = 25s >= all minActiveMs

        -- Now AI squad ducks indoors AND aiMemberA's wound is healed AND storm clears!
        aiMemberA.isIndoors = true
        aiMemberB.isIndoors = true
        aiMemberA.health.state = "normal"
        aiMemberA.health.bleeding = false
        weatherState.isRaining = false
        weatherState.rainIntensity = 0

        Beats.CheckStateWatchers(235000)

        local sawRainRelief = false
        local sawWoundRelief = false
        local sawWeatherCleared = false
        for _, e in ipairs(emitted) do
            local p = e.payload or {}
            if p.rolePrefix == "out_of_rain" and p.phase == "remediated" then sawRainRelief = true end
            if p.rolePrefix == "wound_healed" and p.phase == "remediated" then sawWoundRelief = true end
            if p.rolePrefix == "weather_cleared" and p.phase == "remediated" then sawWeatherCleared = true end
        end
        T.equal(sawRainRelief, true, "AI group stepping indoors fires out_of_rain remediation beat")
        T.equal(sawWoundRelief, true, "AI actor wound healed fires wound_healed remediation beat")
        T.equal(sawWeatherCleared, true, "storm clearing fires weather_cleared remediation beat")

        -- Verify StoryMoment recorded in ConversationDirector for the AI squad
        local recall = Dir.GatherStoryRecall(aiGroup.key, aiGroup.members, nil, 236000)
        T.truthy(type(recall) == "table" and #recall >= 1, "ConversationDirector recorded StoryMoment for AI group remediation")

        -- Verify watcher_state and beats_health in audit snapshot
        Beats.LogAuditSnapshot("test", 240000)
        T.truthy(auditEvents.watcher_state ~= nil, "audit snapshot includes watcher_state")
        T.truthy(auditEvents.beats_health ~= nil, "audit snapshot includes beats_health rollup")

        -- 3. Verify ResponseCatalog _byRole bucket indexing
        local reliefPool = Catalog.GetRaw("semantic.world.exposure.relief")
        T.truthy(reliefPool ~= nil and type(reliefPool._byRole) == "table", "ResponseCatalog builds _byRole bucket index")
        T.truthy(reliefPool._byRole["out_of_rain_open"] ~= nil, "_byRole indexes out_of_rain_open")

        -- 4. Verify BeatContext.GetActorRoomKind
        local BC = PNC.ConvoEngine.BeatContext
        T.equal(BC.GetActorRoomKind({ roomName = "medicalstorage" }), "clinic", "medical room classified as clinic")
        T.equal(BC.GetActorRoomKind({ roomName = "pharmacy_back" }), "pharmacy", "pharmacy room classified as pharmacy")
        T.equal(BC.GetActorRoomKind({ roomName = "kitchen" }), "kitchen", "kitchen classified as kitchen")
        T.equal(BC.GetActorRoomKind({ isIndoors = false }), "outside", "outdoor actor classified as outside")

        -- 5. Verify ConversationDirector interruption & resume (within TTL and after expiry)
        Dir.RecordInterruption("faction:ai_squad_1", { topic = "weather_talk", speakerID = "ai_alpha" }, 300000)
        local resumed = Dir.ConsumeInterruption("faction:ai_squad_1", 320000)
        T.truthy(resumed ~= nil and resumed.topic == "weather_talk", "interrupted banter resumes within 60s TTL")
        T.equal(Dir.ConsumeInterruption("faction:ai_squad_1", 321000), nil, "consumed interruption is cleared")
        Dir.RecordInterruption("faction:ai_squad_1", { topic = "camp_life" }, 300000)
        T.equal(Dir.ConsumeInterruption("faction:ai_squad_1", 370000), nil, "expired interruption (>60s) is discarded")

        -- 6. Verify shared frame snapshot calls FindCalmGroupsNearPlayer only once
        local groupScanCount = 0
        local sharedFrame = {
            now = 400000,
            env = BC.GetWorldWeather(400000),
            util = BC.GetWorldUtilities(400000),
            groups = nil,
        }
        sharedFrame.getGroups = function()
            if sharedFrame.groups == nil then
                groupScanCount = groupScanCount + 1
                sharedFrame.groups = { aiGroup }
            end
            return sharedFrame.groups
        end
        Beats.CheckStateWatchers(400000, sharedFrame)
        Beats.CheckStateWatchers(400000, sharedFrame)
        T.equal(groupScanCount, 1, "shared frame reuses single group scan across checkers")

        Beats.FindCalmGroupsNearPlayer = origFindGroups
        Beats.Emit = origEmit
        Beats.EmitForNearbyGroups = origEmitGroups
        print("pnc_state_remediation_watcher_smoke: ok")
    end)

    T.test("stealth_discovery_server", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        local now = 1000
        local discovered = false
        local sent = {}
        local players = {}
        local player = {
            getUsername = function() return "local-player" end,
            isDead = function() return false end,
            isSneaking = function() return true end,
        }
        players[1] = player

        PNC = {
            Const = {
                CMD_STEALTH_DISCOVERY = "StealthDiscovery",
                STEALTH_INDICATOR_UPDATE_MS = 200,
                STEALTH_INDICATOR_HEARTBEAT_MS = 1000,
                STEALTH_INDICATOR_TIMEOUT_MS = 1500,
            },
            Core = {
                Now = function() return now end,
                ForEachPlayer = function(callback)
                    for index = 1, #players do callback(players[index]) end
                end,
            },
            Network = {
                PlayerKey = function(value) return value:getUsername() end,
                SendToPlayer = function(target, command, payload)
                    sent[#sent + 1] = {
                        target = target, command = command, payload = payload,
                    }
                    return true
                end,
            },
            Registry = {
                Data = {
                    follower = {
                        alive = true,
                        tacticalClass = "colonist",
                        recruited = true,
                        ownerUsername = "local-player",
                        orderSpec = {
                            kind = "follow",
                            ownerUsername = "local-player",
                        },
                    },
                    roam_group = {
                        alive = true,
                        tacticalClass = "neutral",
                        recruited = false,
                        ownerUsername = "local-player",
                        orderSpec = {
                            kind = "roam",
                            ownerUsername = "local-player",
                        },
                    },
                },
            },
            Stealth = {
                IsOwnerActuallySneaking = function() return true end,
                IsOwnerDiscovered = function()
                    return discovered, discovered and "owner_seen" or "owner_hidden"
                end,
            },
        }
        isServer = function() return true end

        T.load(
            "ProjectHoomans",
            "server",
            "PNC/Stealth/PNC_ServerStealthDiscovery.lua"
        )

        local service = PNC.ServerStealthDiscovery
        T.equal(service.Pump(now), 1, "initial stealth state was not sent")
        T.equal(#sent, 1, "initial stealth packet count")
        T.equal(sent[1].command, "StealthDiscovery", "stealth command")
        T.equal(sent[1].payload.discovered, false, "hidden state")
        T.equal(sent[1].payload.sneaking, true, "sneaking state")
        T.equal(sent[1].payload.hasFollowingColonist, true,
            "colonist follower gate")

        now = 1100
        T.equal(service.Pump(now), 0, "pump ignored its update cadence")
        T.equal(#sent, 1, "unchanged state sent too often")

        now = 2000
        T.equal(service.Pump(now), 1, "heartbeat state was not sent")
        T.equal(#sent, 2, "heartbeat packet count")

        discovered = true
        now = 2200
        T.equal(service.Pump(now), 1, "discovery transition was not sent")
        T.equal(sent[3].payload.discovered, true, "discovered state")
        T.equal(sent[3].payload.reason, "owner_seen", "discovery reason")

        PNC.Registry.Data.follower = nil
        now = 2400
        T.equal(service.Pump(now), 1, "follower removal was not sent")
        T.equal(sent[4].payload.hasFollowingColonist, false,
            "non-follower state")
        T.equal(sent[4].payload.discovered, false,
            "non-follower discovery was not cleared")
    end)

    T.test("stealth_indicator", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local now = 1000
        local discovered = false
        local isClientOnly = false
        local offTexture = { name = "off", getWidth = function() return 70 end, getHeight = function() return 39 end }
        local onTexture = { name = "on", getWidth = function() return 70 end, getHeight = function() return 39 end }
        getTexture = function(path)
            return string.find(path, "eyeconOn", 1, true) and onTexture or offTexture
        end
        isClient = function() return isClientOnly end

        local player = {
            isDead = function() return false end,
            isSneaking = function() return true end,
            isRunning = function() return false end,
            isSprinting = function() return false end,
            getVehicle = function() return nil end,
            getX = function() return 10 end,
            getY = function() return 20 end,
            getZ = function() return 0 end,
            getAlpha = function() return 0.9 end,
        }
        local draws = {}
        local manager = {
            player = player,
            playerIndex = 0,
            x = 100,
            y = 50,
            drawTextureScaled = function(_, texture, x, y, width, height, alpha)
                draws[#draws + 1] = {
                    texture = texture, x = x, y = y,
                    width = width, height = height, alpha = alpha,
                }
            end,
        }

        isoToScreenX = function() return 300 end
        isoToScreenY = function() return 400 end

        PNC = {
            Const = { STEALTH_INDICATOR_TIMEOUT_MS = 1500 },
            Core = { Now = function() return now end },
            Network = { ClientState = {} },
            Stealth = {
                IsOwnerActuallySneaking = function() return player:isSneaking() end,
                IsOwnerDiscovered = function()
                    return discovered, discovered and "owner_seen" or "owner_hidden"
                end,
            },
        }
        PNC.Network.ClientState.snapshots = {
            follower = {
                alive = true,
                recruited = true,
                tacticalClass = "colonist",
                orderKind = "follow",
                ownerUsername = "local-player",
            },
        }
        player.getUsername = function() return "local-player" end

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/UI/Nameplates/PNC_NameplateStealthIndicator.lua"
        )

        local indicator = PNC.NameplateStealthIndicator
        PNC.Network.ClientState.snapshots = {}
        T.equal(indicator.Render(manager, { showStealthIndicator = true }), false,
            "icon rendered without a colonist follower")
        PNC.Network.ClientState.snapshots = {
            follower = {
                alive = true,
                recruited = true,
                tacticalClass = "colonist",
                orderKind = "follow",
                ownerUsername = "local-player",
            },
        }
        now = 1300
        local visible = indicator.ResolveState(player, now)
        T.equal(visible, false, "single-player hidden state")
        T.equal(indicator.Render(manager, { showStealthIndicator = true }), true,
            "single-player icon did not render")
        T.equal(draws[1].texture, offTexture, "hidden icon texture")
        T.equal(draws[1].width, 70, "native icon width")

        discovered = true
        now = 1500
        T.equal(indicator.Render(manager, { showStealthIndicator = true }), true,
            "discovered icon did not render")
        T.equal(draws[2].texture, onTexture, "discovered icon texture")

        player.isSneaking = function() return false end
        T.equal(indicator.Render(manager, { showStealthIndicator = true }), false,
            "icon rendered while not sneaking")

        player.isSneaking = function() return true end
        isClientOnly = true
        PNC.Network.ClientState.stealthDiscovery = {
            hasFollowingColonist = true,
            sneaking = true, discovered = true, revision = 1, expiresAt = 1200,
        }
        now = 1100
        T.equal(indicator.ResolveState(player, now), true,
            "multiplayer server state was not used")
        now = 1300
        T.equal(indicator.Render(manager, { showStealthIndicator = true }), false,
            "expired multiplayer state remained visible")
    end)
end)

return T.finish("presence_body.presence_body_india")
