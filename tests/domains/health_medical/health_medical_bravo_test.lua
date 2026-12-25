-- Consolidated ProjectHoomans domain test suite: health_medical/health_medical_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.health_medical_bravo", function()
    T.test("dead_damage_gate", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local now = 1000

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Clamp = function(value, minimum, maximum)
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            Const = {
                DEFAULT_HP_MAX = 100,
                RECENT_DAMAGE_SHOW_MS = 4000,
                DEBUG_COMBAT_HOLD_MS = 1000,
                INCAPACITATED_GRACE_MS = 1000,
                PRESENCE_LIVE = "live",
                PRESENCE_CORPSE = "corpse",
            },
            Sandbox = {},
            Registry = {},
        }

        SandboxVars = nil
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Base/PNC_Sandbox.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health.lua"
        )

        local deadRecord = {
            id = "dead_gate",
            alive = false,
            presenceState = "corpse",
            runtime = {},
            health = { state = "dead", current = 0, max = 100 },
        }
        local liveRecord = {
            id = "live_gate",
            alive = true,
            presenceState = "live",
            runtime = {},
            health = { state = "normal", current = 100, max = 100 },
        }
        local deadBody = {
            isDead = function() return true end,
        }
        local liveBody = {
            isDead = function() return false end,
        }

        T.falsy(
            PNC.Sandbox.CanZombieTargetRecord(deadRecord, now),
            "dead records remain outside the zombie target set"
        )
        T.truthy(PNC.Health.IsDead(deadRecord, liveBody),
            "dead registry state is authoritative")
        T.truthy(PNC.Health.IsDead(liveRecord, deadBody),
            "dead engine body is authoritative")
        local applied, reason = PNC.Health.ApplyDamage(deadRecord, liveBody, {
                amount = 10,
                attackerKind = "zombie",
            })
        T.falsy(applied, "damage cannot be applied to a dead record")
        T.equal(reason, "dead_record", "dead record returns a stable damage reason")
        applied, reason = PNC.Health.ApplyDamage(liveRecord, deadBody, {
            amount = 10,
            attackerKind = "zombie",
        })
        T.falsy(applied, "damage cannot be applied through a dead engine body")
        T.equal(reason, "dead_body", "dead body returns a stable damage reason")
        T.falsy(PNC.Health.ApplyStrainDamage(deadRecord, liveBody, 10, 0.75, "strain"),
            "strain cannot be applied to a dead record")
        T.falsy(PNC.Health.Kill(deadRecord, liveBody, "repeat_death"),
            "death conversion is idempotent")
    end)

    T.test("death_marker", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local now = 1000
        local authority = true
        local directory = { records = {}, deathMarkers = {} }
        local removedRecords = {}
        local removalBroadcasts = {}
        local deathRetirementOrder = {}
        local releasedWorker

        local function recordRemovalBroadcast(id, reason)
            deathRetirementOrder[#deathRetirementOrder + 1] = "broadcast"
            removalBroadcasts[#removalBroadcasts + 1] = {
                id = tostring(id),
                reason = tostring(reason),
            }
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return authority end,
                GenerateID = function(prefix) return tostring(prefix) .. "_token" end,
                DeepCopy = function(value) return value end,
                LogWarn = function() end,
            },
            Const = {
                BODY_TAG_VERSION = 1,
                PRESENCE_CORPSE = "corpse",
                PRESENCE_ABSTRACT = "abstract",
                RECENT_DAMAGE_SHOW_MS = 4000,
                DEFAULT_HP_MAX = 100,
                DEATH_MARKER_MISSING_GRACE_MS = 5000,
                CORPSE_REANIMATE_RETRY_MS = 2000,
            },
            Sandbox = {
                NPCReanimationSeconds = function() return 3 end,
            },
            Identity = {
                BuildPortraitSummary = function(record)
                    return record and record.portrait or nil
                end,
                NormalizePortraitSummary = function(source)
                    return source
                end,
            },
            Registry = {
                Data = {},
                LiveByID = {},
                GetStorageDirectory = function() return directory end,
                RemoveRecord = function(id)
                    id = tostring(id)
                    deathRetirementOrder[#deathRetirementOrder + 1] = "remove"
                    removedRecords[id] = true
                    PNC.Registry.Data[id] = nil
                end,
                MarkDirty = function() end,
            },
            Network = {
                BroadcastRemoval = recordRemovalBroadcast,
                BroadcastDeathMarkerRemoval = recordRemovalBroadcast,
            },
            BodyLifecycle = { Internal = {} },
            WorkService = { Commands = {
                ReleaseWorker = function(id, reason)
                    releasedWorker = { id = id, reason = reason }
                    deathRetirementOrder[#deathRetirementOrder + 1] = "release_work"
                    return true
                end,
            } },
        }

        T.load(ROOT .. "Registry/PNC_DeathMarkers.lua")

        local record = {
            id = "dead_npc",
            name = "Morgan Reed",
            x = 10,
            y = 20,
            z = 0,
            alive = false,
            recruited = true,
            colonyOwned = true,
            tacticalClass = "colonist",
            portrait = {
                identitySeed = 12,
                faceOnly = true,
                appearance = { hairModel = "Short" },
                equipment = { worn = { Hat = "Base.Hat_HardHat" } },
            },
            runtime = {},
            inventory = { deliberately = "large" },
            equipment = { deliberately = "large" },
            corpse = {
                token = "corpse_dead_npc",
                x = 11,
                y = 21,
                z = 0,
                createdWorldHour = 50,
            },
            health = {
                body = {
                    infection = { fatal = true },
                },
            },
        }
        PNC.Registry.Data[record.id] = record
        local marker = PNC.Registry.AddDeathMarker(record)
        T.truthy(marker, "death marker was not created")
        T.equal(marker.name, "Morgan Reed", "death marker name")
        T.equal(marker.x, 11, "death marker corpse x")
        T.equal(marker.corpseToken, "corpse_dead_npc", "death marker token")
        T.equal(marker.infected, true, "death marker infection")
        T.equal(marker.colonist, true, "death marker colonist classification")
        T.equal(marker.portrait.appearance.hairModel, "Short",
            "death marker compact portrait")
        T.equal(marker.inventory, nil, "death marker retained inventory")
        T.equal(marker.equipment, nil, "death marker retained equipment")
        T.equal(marker.health, nil, "death marker retained health")
        T.equal(PNC.Registry.GetDeathMarkerRuntime(record.id).reanimateAt, 4000,
            "three-second wall-clock reanimation")

        local communityRecord = {
            id = "community_dead_npc",
            name = "Community Resident",
            tacticalClass = "neutral",
            affiliation = { communityID = "community_1" },
            x = 12,
            y = 13,
            z = 0,
        }
        local communityMarker = PNC.Registry.AddDeathMarker(communityRecord)
        T.equal(communityMarker, nil,
            "unaffiliated community NPC received a colony death marker")

        local infectedWorldRecord = {
            id = "infected_world_npc",
            name = "Infected World NPC",
            x = 14, y = 15, z = 0,
            colonyOwned = false,
            corpse = {
                token = "infected_world_corpse",
                x = 14, y = 15, z = 0,
                createdWorldHour = 50,
            },
            health = {
                body = { infection = { fatal = true } },
            },
        }
        local lifecycleMarker = PNC.Registry.AddDeathMarker(infectedWorldRecord)
        T.truthy(lifecycleMarker,
            "infected unowned NPC did not receive reanimation lifecycle marker")
        T.equal(lifecycleMarker.lifecycleOnly, true,
            "infected unowned NPC marker became player-visible")
        T.equal(lifecycleMarker.colonyOwned, false,
            "infected unowned NPC marker was misclassified as colony-owned")
        T.equal(lifecycleMarker.infected, true,
            "infected unowned NPC lifecycle marker lost infection state")

        PNC.Network.Internal = PNC.Network.Internal or {}
        PNC.Network.Internal.SnapshotParts =
            PNC.Network.Internal.SnapshotParts or {}
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_RosterPayloads.lua"
        )
        T.equal(PNC.Network.BuildDeathMarkerSnapshot(lifecycleMarker), nil,
            "lifecycle-only reanimation marker leaked into roster/map replication")
        T.truthy(PNC.Network.BuildDeathMarkerSnapshot(marker),
            "colony death marker was hidden from normal replication")

        PNC.BodyLifecycle.CreateVanillaCorpse = function(killedRecord)
            killedRecord.corpse = killedRecord.corpse or {
                token = "health_kill_token",
                x = killedRecord.x,
                y = killedRecord.y,
                z = killedRecord.z,
                createdWorldHour = 50,
            }
            return true, {}
        end
        T.load(ROOT .. "Health/PNC_Health.lua")

        local normalRecord = {
            id = "ordinary_dead_npc",
            name = "Taylor Wells",
            x = 4,
            y = 5,
            z = 0,
            alive = true,
            recruited = false,
            tacticalClass = "neutral",
            presenceState = "live",
            presenceRevision = 1,
            runtime = {},
            health = { current = 5, max = 100, state = "normal" },
        }
        PNC.Registry.Data[normalRecord.id] = normalRecord
        local sourceBody = { setHealth = function() end }
        local retired, normalMarker =
            PNC.Health.Kill(normalRecord, sourceBody, "weapon_damage")
        T.equal(retired, true, "ordinary dead NPC was not retired")
        T.equal(releasedWorker.id, normalRecord.id,
            "death did not release the active worker")
        T.equal(releasedWorker.reason, "worker_died",
            "death worker release reason")
        T.equal(normalMarker, nil, "ordinary death created a persistent marker")
        T.equal(removedRecords[normalRecord.id], true, "full NPC record was retained")
        T.equal(PNC.Registry.Data[normalRecord.id], nil, "retired NPC still registered")
        T.equal(removalBroadcasts[#removalBroadcasts].id, normalRecord.id,
            "retired NPC removal was not broadcast")
        T.equal(removalBroadcasts[#removalBroadcasts].reason, "death_untracked",
            "unowned death used the persistent death-marker event")
        T.equal(deathRetirementOrder[#deathRetirementOrder - 1], "broadcast",
            "death snapshot was broadcast after registry retirement")
        T.equal(deathRetirementOrder[#deathRetirementOrder], "remove",
            "death record was not retired after its final snapshot")

        local infectedUnowned = {
            id = "infected_unowned_kill",
            name = "Infected Unowned",
            x = 6, y = 7, z = 0,
            alive = true,
            colonyOwned = false,
            recruited = false,
            tacticalClass = "hostile",
            presenceState = "live",
            runtime = {},
            health = {
                current = 5, max = 100, state = "normal",
                body = { infection = { fatal = true } },
            },
        }
        PNC.Registry.Data[infectedUnowned.id] = infectedUnowned
        local infectedRetired, infectedMarker = PNC.Health.Kill(
            infectedUnowned,
            sourceBody,
            "zombie_infection"
        )
        T.equal(infectedRetired, true,
            "infected unowned NPC was not retired through lifecycle marker")
        T.truthy(infectedMarker,
            "infected unowned death lost reanimation lifecycle state")
        T.equal(infectedMarker.lifecycleOnly, true,
            "infected unowned death exposed a player-visible death marker")
        T.equal(PNC.Registry.Data[infectedUnowned.id], nil,
            "infected unowned dead NPC retained the full live record")

        getGameTime = function()
            return { getWorldAgeHours = function() return 50 end }
        end
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_State.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_World.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Corpses.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_Reanimation.lua")
        T.load(ROOT .. "Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseAudit.lua")

        local zombieFlags = {}
        local zombieModData = {
            PNC_DeathMarkerID = marker.id,
            PNC_DeathName = marker.name,
        }
        local reanimatedZombie = {
            getModData = function() return zombieModData end,
            clearVariable = function() end,
            setUseless = function(_, value) zombieFlags.useless = value end,
            setNoTeeth = function(_, value) zombieFlags.noTeeth = value end,
            setZombiesDontAttack = function(_, value) zombieFlags.zombiesDontAttack = value end,
            setInvincible = function(_, value) zombieFlags.invincible = value end,
        }
        local reanimateCalls = 0
        local corpseModData = {
            PNC_DeathMarkerID = marker.id,
            PNC_DeathName = marker.name,
            PNC_CorpseToken = marker.corpseToken,
        }
        local corpse = {
            getModData = function() return corpseModData end,
            getX = function() return marker.x end,
            getY = function() return marker.y end,
            getZ = function() return marker.z end,
            reanimate = function()
                reanimateCalls = reanimateCalls + 1
                return reanimatedZombie
            end,
        }
        local corpseList = {
            size = function() return 1 end,
            get = function() return corpse end,
        }
        local square = {
            getDeadBodys = function() return corpseList end,
            getStaticMovingObjects = function() return nil end,
        }
        getCell = function()
            return { getGridSquare = function() return square end }
        end

        now = 3999
        PNC.BodyLifecycle.Internal.auditCorpseRecord(marker)
        T.equal(reanimateCalls, 0, "infected corpse reanimated before three seconds")
        T.truthy(PNC.Registry.GetDeathMarker(marker.id), "early audit removed death marker")

        now = 4000
        PNC.BodyLifecycle.Internal.auditCorpseRecord(marker)
        T.equal(reanimateCalls, 1, "infected corpse did not reanimate at three seconds")
        T.equal(PNC.Registry.GetDeathMarker(marker.id), nil,
            "reanimated corpse marker was retained")
        T.equal(zombieFlags.useless, false, "reanimated zombie remained useless")
        T.equal(zombieFlags.noTeeth, false, "reanimated zombie remained toothless")
        T.equal(zombieFlags.zombiesDontAttack, false,
            "reanimated zombie retained NPC targeting safeguard")
        T.equal(zombieFlags.invincible, false,
            "reanimated zombie remained invincible")
        T.equal(zombieModData.PNC_DeathMarkerID, nil,
            "reanimated zombie retained death-marker ownership")

        local authorityMarker = PNC.Registry.AddDeathMarker({
            id = "authority_marker",
            name = "Authority Marker",
            recruited = true,
            colonyOwned = true,
            x = 7,
            y = 8,
            z = 0,
        })
        T.truthy(authorityMarker, "authority guard fixture marker was not created")
        authority = false
        T.equal(PNC.Registry.AddDeathMarker({
            id = "client_marker",
            name = "Client Marker",
        }), nil, "client created an authoritative death marker")
        T.equal(PNC.Registry.RemoveDeathMarker(authorityMarker.id), false,
            "client removed an authoritative death marker")
        T.truthy(PNC.Registry.GetDeathMarker(authorityMarker.id),
            "client authority guard lost an existing death marker")
        authority = true

        local missingRecord = {
            id = "missing_corpse",
            name = "Missing Body",
            x = 30,
            y = 40,
            z = 0,
            recruited = true,
            colonyOwned = true,
            corpse = {
                token = "missing_token",
                x = 30,
                y = 40,
                z = 0,
                createdWorldHour = 50,
            },
            health = { body = { infection = { fatal = false } } },
        }
        local missingMarker = PNC.Registry.AddDeathMarker(missingRecord)
        local emptyList = { size = function() return 0 end }
        local emptySquare = {
            getDeadBodys = function() return emptyList end,
            getStaticMovingObjects = function() return nil end,
        }
        getCell = function()
            return { getGridSquare = function() return emptySquare end }
        end
        now = 5000
        PNC.BodyLifecycle.Internal.auditCorpseRecord(missingMarker)
        T.truthy(PNC.Registry.GetDeathMarker(missingMarker.id),
            "missing corpse marker ignored cleanup grace")
        now = 10001
        PNC.BodyLifecycle.Internal.auditCorpseRecord(missingMarker)
        T.equal(PNC.Registry.GetDeathMarker(missingMarker.id), nil,
            "missing loaded corpse marker was not cleared")
        T.equal(removalBroadcasts[#removalBroadcasts].reason, "corpse_collected",
            "garbage-collected corpse did not broadcast marker removal")

        local collectedRecord = {
            id = "collected_corpse",
            name = "Collected Body",
            x = 50,
            y = 60,
            z = 0,
            recruited = true,
            colonyOwned = true,
            corpse = {
                token = "collected_token",
                x = 50,
                y = 60,
                z = 0,
                createdWorldHour = 50,
            },
            health = { body = { infection = { fatal = false } } },
        }
        local collectedMarker = PNC.Registry.AddDeathMarker(collectedRecord)
        PNC.Registry.GetDeathMarkerRuntime(collectedMarker.id).corpseState =
            "inert_loaded"
        now = 11000
        PNC.BodyLifecycle.Internal.auditCorpseRecord(collectedMarker)
        T.equal(PNC.Registry.GetDeathMarker(collectedMarker.id), nil,
            "known loaded corpse marker survived corpse garbage collection")
        T.equal(removalBroadcasts[#removalBroadcasts].id, collectedMarker.id,
            "garbage-collected corpse broadcast the wrong marker removal")
        T.equal(removalBroadcasts[#removalBroadcasts].reason, "corpse_collected",
            "garbage-collected corpse removal reason")

        directory.deathMarkers = {
            retained_colony = {
                id = "retained_colony",
                name = "Retained Colony NPC",
                colonyOwned = true,
                colonist = true,
                x = 1, y = 2, z = 0,
            },
            unowned_world_npc = {
                id = "unowned_world_npc",
                name = "Unowned World NPC",
                colonist = false,
                x = 3, y = 4, z = 0,
            },
            class_only_npc = {
                id = "class_only_npc",
                name = "Class Only NPC",
                colonist = true,
                x = 5, y = 6, z = 0,
            },
        }
        PNC.Registry.DirectoryDirty = false
        local loadedMarkers = PNC.Registry.LoadDeathMarkers(directory)
        T.truthy(loadedMarkers.retained_colony ~= nil,
            "colony death marker was discarded during load cleanup")
        T.equal(loadedMarkers.unowned_world_npc, nil,
            "unowned death marker survived load cleanup")
        T.equal(loadedMarkers.class_only_npc, nil,
            "tactical-class-only death marker survived load cleanup")
        T.equal(PNC.Registry.DirectoryDirty, true,
            "death-marker cleanup was not scheduled for persistence")
    end)

    T.test("follow_need_preemption", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "server" } })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        local serial = 0
        local record = {
            id = "npc:following", alive = true, runtime = {},
            orderSpec = { kind = "follow" },
        }
        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                ORDER_CAMP = "camp",
                ORDER_GUARD = "guard",
            },
            Core = {
                Now = function() return 1000 end,
                GenerateID = function(prefix)
                    serial = serial + 1
                    return prefix .. ":" .. tostring(serial)
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = item end
                    return output
                end,
            },
            Registry = {
                Get = function() return record end,
                ForEach = function() end,
            },
        }
        Events = { OnTick = { Add = function() end } }

        local Priority = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskPriority.lua")
        local Intent = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskIntent.lua")
        local Leases = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_TaskLeaseService.lua")
        package.preload["PNC/Tasking/PNC_TaskPriority"] = function() return Priority end
        package.preload["PNC/Tasking/PNC_TaskIntent"] = function() return Intent end
        package.preload["PNC/Tasking/PNC_TaskLeaseService"] = function() return Leases end
        package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
        package.preload[
            "PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"
        ] = function() return {} end

        local releaseCalls, starts = 0, 0
        PNC.WorkService = { Commands = { ReleaseWorker = function()
            releaseCalls = releaseCalls + 1
            return false
        end } }
        local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
        Tasking.Commands.RegisterProvider("NeedTest", {
            GetCandidates = function()
                return {{
                    taskId = "drink:npc:following", npcId = record.id,
                    kind = "DRINK", sourceDomain = "NeedTest", sourceRef = "water",
                    precedence = "NORMAL_NEED", urgency = 0.45,
                    capability = "survival.drink.world",
                }}
            end,
            Validate = function() return true end,
            Assign = function()
                return { executionMode = "LIVE", target = { x = 2, y = 2, z = 0 } }
            end,
            Start = function()
                starts = starts + 1
                return true
            end,
            CanContinue = function() return true end,
        })

        local ok = Tasking.Commands.Reevaluate(record.id, "NEED_STATE_CHANGED")
        T.truthy(ok, "a normal need can suspend passive follow formation")
        T.equal(starts, 1, "the drink task starts while the owner is stationary")
        T.equal(releaseCalls, 0,
            "follow preemption does not use the unrelated work-release path")
        T.truthy(Tasking.Queries.GetLease(record.id), "the need owns a task lease")

        local firstLease = Tasking.Queries.GetLease(record.id)
        T.truthy(firstLease and Leases.Release(firstLease.leaseId, "test_reset"),
            "test reset released the first need lease")
        record.orderSpec = { kind = "camp" }
        local campOK = Tasking.Commands.Reevaluate(record.id, "CAMP_NEED_STATE_CHANGED")
        T.truthy(campOK, "a normal need can suspend passive camp anchoring")
        T.equal(starts, 2, "the drink task starts while the NPC is camped")
        T.equal(releaseCalls, 0,
            "camp preemption does not use the unrelated work-release path")
    end)

    T.test("health_api_authority", function()
        -- uses shared kernel T
        local records = { npc_1 = { id = "npc_1", alive = true } }
        local authority = false
        local healthCalls = 0
        local debugWoundCalls = 0
        local debugInfectionCalls = 0
        local broadcasts = 0

        PNC = {
            Core = {
                IsAuthority = function() return authority end,
            },
            Registry = {
                Get = function(id) return records[id] end,
                GetLiveZombie = function() return {} end,
            },
            Health = {
                ApplyDamage = function()
                    healthCalls = healthCalls + 1
                    return true
                end,
            },
            NPCWounds = {
                ApplyDebugWound = function()
                    debugWoundCalls = debugWoundCalls + 1
                    return true
                end,
                ApplyDebugInfection = function()
                    debugInfectionCalls = debugInfectionCalls + 1
                    return true
                end,
            },
            Network = {
                BroadcastRecord = function() broadcasts = broadcasts + 1 end,
                BroadcastRemoval = function() broadcasts = broadcasts + 1 end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/API/PNC_API/HealthSnapshots.lua"
        )

        local applied, reason = PNC.API.ApplyDamage("npc_1", { amount = 10 })
        T.equal(applied, false, "client cannot apply damage through the public API")
        T.equal(reason, "not_authority", "API reports an authority rejection")
        T.equal(healthCalls, 0, "non-authority request does not reach health state")
        T.equal(broadcasts, 0, "non-authority request does not broadcast")
        applied, reason = PNC.API.ApplyDebugWound("npc_1", {})
        T.equal(applied, false, "client cannot request a debug wound")
        T.equal(reason, "not_authority", "debug wound reports authority rejection")
        applied, reason = PNC.API.ApplyDebugInfection("npc_1", {})
        T.equal(applied, false, "client cannot request debug infection")
        T.equal(reason, "not_authority", "debug infection reports authority rejection")
        T.equal(debugWoundCalls, 0, "client debug wound does not reach wound mutation")
        T.equal(debugInfectionCalls, 0,
            "client debug infection does not reach infection mutation")

        authority = true
        PNC.Health.ApplyDamage = function()
            healthCalls = healthCalls + 1
            return false
        end
        applied, reason = PNC.API.ApplyDamage("npc_1", { amount = 10 })
        T.equal(applied, false, "rejected damage is not reported as applied")
        T.equal(reason, "damage_rejected", "API returns the health rejection reason")
        T.equal(broadcasts, 0, "rejected damage does not broadcast")

        PNC.Health.ApplyDamage = function()
            healthCalls = healthCalls + 1
            return true
        end
        applied = PNC.API.ApplyDamage("npc_1", { amount = 10 })
        T.equal(applied, true, "authoritative damage is applied")
        T.equal(broadcasts, 1, "accepted damage broadcasts once")

        print("pnc_health_api_authority_smoke: PASS")
    end)

    T.test("health_mobility", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "PsychopatzCore", "common" },
        })

        local now = 1000

        local function clamp(value, minimum, maximum)
            return math.max(minimum, math.min(maximum, value))
        end

        local function ensureHealth(record)
            record.health = record.health or {
                current = 100,
                max = 100,
                state = "normal",
                lastDamageAt = 0,
                downedAt = 0,
                recentDamageUntil = 0,
                reviveUntil = 0,
                reviveProtectionUntil = 0,
                body = { parts = {}, wounds = {} },
            }
            return record.health
        end

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                Clamp = clamp,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
            },
            Const = {
                DEFAULT_HP_MAX = 100,
                DEBUG_COMBAT_HOLD_MS = 2500,
                RECENT_DAMAGE_SHOW_MS = 4000,
                LIMP_HEALTH_RATIO = 0.40,
                LIMP_WALK_SPEED = 0.44,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Registry = {
                MarkDirty = function() end,
            },
            Health = {
                Internal = {},
                Ensure = ensureHealth,
                MarkRecentDamage = function(record, damageAt)
                    record.health.lastDamageAt = damageAt
                end,
            },
            NPCWounds = {
                Internal = {},
            },
        }

        local Wounds = T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Health/PNC_Health_Damage.lua"
        )

        PNC.Health.EnterIncapacitated = function(record)
            record.health.state = "incapacitated"
            return true
        end

        PNC.Health.Kill = function(record, _, reason)
            record.alive = false
            record.health.state = "dead"
            record.health.current = 0
            record.deathReason = reason
            return true
        end

        local function makeRecord(id)
            local record = {
                id = id,
                alive = true,
                runtime = {},
                health = {
                    current = 100,
                    max = 100,
                    state = "normal",
                    body = { parts = {}, wounds = {} },
                },
            }
            Wounds.Ensure(record)
            return record
        end

        local headVictim = makeRecord("head_victim")
        local applied, reason = PNC.Health.ApplyDamage(
            headVictim,
            nil,
            { amount = 50, partId = "Head", type = "test_head" }
        )
        T.equal(applied, true, "head damage was accepted")
        T.equal(reason, "killed", "zero head health is lethal")
        T.equal(headVictim.health.state, "dead", "head failure enters dead state")
        T.equal(headVictim.deathReason, "vital_part_Head",
            "head death keeps a stable reason")

        local torsoVictim = makeRecord("torso_victim")
        applied, reason = PNC.Health.ApplyDamage(
            torsoVictim,
            nil,
            { amount = 50, partId = "Torso_Upper", type = "test_torso" }
        )
        T.equal(applied, true, "torso damage was accepted")
        T.equal(reason, "incapacitated", "non-massive zero upper torso health incapacitates")
        T.equal(torsoVictim.health.state, "incapacitated", "torso failure enters incapacitated state")

        local legVictim = makeRecord("leg_victim")
        applied, reason = PNC.Health.ApplyDamage(
            legVictim,
            nil,
            { amount = 30, partId = "LowerLeg_L", type = "test_leg" }
        )
        T.equal(applied, true, "leg damage was accepted")
        T.equal(reason, "applied", "non-vital leg damage does not kill")
        local mobility = Wounds.GetMobilityState(legVictim)
        T.truthy(mobility, "damaged leg produces a mobility state")
        T.equal(mobility.mode, "limp", "damaged leg selects limp mode")
        T.equal(mobility.side, "left", "mobility state preserves the injured side")
        T.equal(mobility.partId, "LowerLeg_L", "mobility state preserves the injured part")

        Wounds.ApplyBodyHealing(legVictim, 30, "LowerLeg_L")
        T.falsy(Wounds.GetMobilityState(legVictim),
            "healed leg releases the limp state")

        PNC.Stamina = {
            BuildMovementProfile = function(_, requestedMode, options)
                return {
                    profileKey = requestedMode,
                    staminaMode = options and options.staminaMode or "travel",
                    ratio = 1,
                    moveExhausted = false,
                }
            end,
        }
        PNC.LocomotionProfiles = nil
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_LocomotionProfiles.lua"
        )
        local profiles = PNC.LocomotionProfiles
        local mobilityRecord = makeRecord("mobility_path")
        mobilityRecord.health.body.parts.UpperLeg_R.current = 30
        local lane = {
            mode = "run",
            phase = "active",
            stopDistance = 0.7,
        }
        local goal = { x = 10, y = 0, z = 0, mode = "run" }
        PNC.PathService = {
            Internal = {
                Core = PNC.Core,
                LocomotionProfiles = profiles,
                RUN_STOP_DISTANCE = 1.2,
                RUN_START_DISTANCE = 4.0,
            },
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_Goals.lua"
        )
        local mode = PNC.PathService.Internal.computeResolvedMode(
            mobilityRecord,
            lane,
            { getX = function() return 0 end, getY = function() return 0 end },
            goal
        )
        T.equal(mode, "limp", "pathing resolves injured NPCs to limp mode")
        lane.resolvedMode = mode
        local profile = profiles.Resolve(
            mobilityRecord,
            lane,
            nil,
            goal,
            now
        )
        T.equal(profile.walkType, "Limp", "limp profile selects limp animation")
        T.equal(profile.engineWalkType, "Limp",
            "limp profile selects the engine walk type")
        T.equal(profile.isRunning, false, "limping never remains a run profile")
        T.near(profile.speed, 0.44, 0.000001, "limp profile slows movement")

        local animationWrites = {}
        local zombie = {
            setVariable = function(_, key, value)
                animationWrites[key] = value
            end,
            setMoving = function() end,
            setSneaking = function() end,
            setWalkType = function(_, value)
                animationWrites.engineWalkType = value
            end,
            setSpeedMod = function() end,
            setAnimatingBackwards = function() end,
        }
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_Animation/PNC_Animation_LocomotionVariables.lua"
        )
        local Animation = PNC.Animation
        Animation.Internal.setLocomotionVars(zombie, profile, true, profile.animSpeed)
        Animation.Internal.applyWalkType(zombie, profile.engineWalkType, profile.animSpeed)
        T.equal(animationWrites.PNCWalkType, "Limp",
            "animation writes the limp walk type")
        T.equal(animationWrites.engineWalkType, "Limp",
            "animation applies the engine limp walk type")
    end)

    T.test("health_ui_overlays_and_debug", function()
        -- uses shared kernel T
        package.preload["ISUI/ISContextMenu"] = function() return {} end

        local function hasPath(list, expected)
            for i = 1, #list do
                if list[i] and list[i].path == expected then return true end
            end
            return false
        end

        local debugSent = {}
        local function newMenu()
            local menu = { options = {} }
            function menu:addOption(name, target, callback)
                local option = { name = name, target = target, callback = callback }
                self.options[#self.options + 1] = option
                return option
            end
            function menu:getNew() return newMenu() end
            function menu:addSubMenu(option, child) option.subMenu = child end
            return menu
        end

        local rootMenu
        ISContextMenu = {
            get = function(_, x, y)
                rootMenu = newMenu()
                rootMenu.x = x
                rootMenu.y = y
                return rootMenu
            end,
        }

        getGameTime = function()
            return { getWorldAgeHours = function() return 50 end }
        end
        getSpecificPlayer = function() return {} end
        getTexture = function(path) return path end
        ZombRand = function(n) return 0 end

        PNC = {
            Core = {
                IsAuthority = function() return true end,
                Now = function() return 1000 end,
                Clamp = function(v, lo, hi)
                    v = tonumber(v) or 0
                    return math.max(lo, math.min(hi, v))
                end,
            },
            Health = {
                ApplyDamage = function(record, dmg)
                    record.health.hp = math.max(0, (record.health.hp or 100) - (dmg or 0))
                    return true, { hp = record.health.hp }
                end,
                Recover = function(record)
                    record.health.hp = record.health.maxHp or 100
                    record.health.state = "healthy"
                    if record.health.body then
                        record.health.body.wounds = {}
                    end
                end,
            },
            CharacterWindowTabs = {},
            CharacterWindowShared = {
                GetSnapshot = function(snapshot, payload)
                    return payload and payload.snapshot or snapshot or {}
                end,
                Text = function(_, fallback) return fallback end,
                Clamp = function(value, minimum, maximum)
                    value = tonumber(value) or 0
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            Client = {
                CanUseDebug = function() return true end,
                SendDebug = function(action, payload)
                    debugSent[#debugSent + 1] = { action = action, payload = payload }
                end,
            },
        }

        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds.lua"))
        T.load(T.path("ProjectHoomans", "client", "PNC/UI/CharacterWindow/PNC_CharacterWindow_Health.lua"))

        local Health = PNC.CharacterWindowHealth
        local Wounds = PNC.NPCWounds

        -- 1. Verify vanilla BodyDamage overlay resolution for all wound types & states
        local burnLayers = Health.ResolvePartOverlays("male", "forearm_l", "ForeArm_L", {
            type = "burn", bleeding = true, bandaged = false,
        }, {})
        T.equal(#burnLayers, 1, "burn overlay count")
        T.equal(burnLayers[1].path, "media/ui/BodyDamage/male_burn_forearm_l", "burn uses burn texture, not scratch")

        local glassLayers = Health.ResolvePartOverlays("female", "hand_r", "Hand_R", {
            type = "deep_wound_glass", bandaged = false,
        }, {})
        T.truthy(hasPath(glassLayers, "media/ui/BodyDamage/female_deepwound_hand_r"), "glass deep wound shows deepwound")
        T.truthy(hasPath(glassLayers, "media/ui/BodyDamage/female_glass_hand_r"), "glass deep wound shows lodged glass")

        local bulletLayers = Health.ResolvePartOverlays("male", "torso_upper", "Torso_Upper", {
            type = "bullet", bandaged = false,
        }, {})
        T.truthy(hasPath(bulletLayers, "media/ui/BodyDamage/male_bullet_torso_upper"), "bullet shows bullet texture")

        local fractureLayers = Health.ResolvePartOverlays("male", "shin_l", "LowerLeg_L", {
            type = "fracture", bandaged = false, splinted = false,
        }, {})
        T.truthy(hasPath(fractureLayers, "media/ui/BodyDamage/male_bones_shin_l"), "un-splinted fracture shows bones")

        local splintedLayers = Health.ResolvePartOverlays("male", "shin_l", "LowerLeg_L", {
            type = "fracture", bandaged = false, splinted = true,
        }, {})
        T.truthy(hasPath(splintedLayers, "media/ui/BodyDamage/male_splint_shin_l"), "splinted fracture shows splint")
        T.truthy(not hasPath(splintedLayers, "media/ui/BodyDamage/male_bones_shin_l"), "splint replaces bones")

        local stitchedLayers = Health.ResolvePartOverlays("male", "head", "Head", {
            type = "deep_wound", stitched = true, bandaged = false,
        }, {})
        T.truthy(hasPath(stitchedLayers, "media/ui/BodyDamage/male_stitches_head"), "stitched shows stitches texture")

        local dirtyBandageLayers = Health.ResolvePartOverlays("male", "upperarm_r", "UpperArm_R", {
            type = "burn", bandaged = true, bandageDirty = true, infected = true,
        }, {})
        T.equal(#dirtyBandageLayers, 1, "bandaged hides burn and infection glow")
        T.equal(dirtyBandageLayers[1].path, "media/ui/BodyDamage/male_bandagedirty_upperarm_r", "dirty bandage texture")

        local infectedBiteLayers = Health.ResolvePartOverlays("male", "neck", "Neck", {
            type = "bite", bandaged = false, infected = true,
        }, { infection = { active = true, partId = "Neck" } })
        T.equal(infectedBiteLayers[1].path, "media/ui/BodyDamage/male_infection_neck", "infection glow renders beneath bite")
        T.equal(infectedBiteLayers[2].path, "media/ui/BodyDamage/male_bite_neck", "bite renders above infection glow")

        -- 2. Verify ApplyDebugWound accepts all 8 wound types + aliases
        local record = { id = "npc_debug_health", alive = true, health = { hp = 100, maxHp = 100 } }
        local expectedTypes = {
            { input = "scratch", expected = "scratch", part = "Head" },
            { input = "laceration", expected = "laceration", part = "Neck" },
            { input = "bite", expected = "bite", part = "Torso_Upper" },
            { input = "burned", expected = "burn", part = "ForeArm_L" },
            { input = "fractured", expected = "fracture", part = "LowerLeg_L" },
            { input = "deep_wound", expected = "deep_wound", part = "UpperArm_R" },
            { input = "glass", expected = "deep_wound_glass", part = "Hand_R" },
            { input = "bullet", expected = "bullet", part = "Torso_Lower" },
        }
        for i = 1, #expectedTypes do
            local tc = expectedTypes[i]
            local ok, detail = Wounds.ApplyDebugWound(record, nil, tc.part, tc.input)
            T.equal(ok, true, "debug wound applied " .. tc.input)
            local wound = record.health.body.wounds and record.health.body.wounds[tc.part]
            T.truthy(wound, "debug wound exists on " .. tc.part)
            T.equal(detail.partId, tc.part, "debug wound part " .. tc.input)
            T.equal(wound.type, tc.expected, "debug wound normalized type " .. tc.input)
        end

        -- 3. Verify ApplyDebugWoundState covers all 8 state actions
        local body = record.health.body
        local ok, err = Wounds.ApplyDebugWoundState(record, nil, "ForeArm_L", "dirty_bandage")
        T.truthy(ok, "dirty_bandage ok: " .. tostring(err))
        T.equal(body.wounds.ForeArm_L.bandaged, true, "dirty_bandage sets bandaged")
        T.equal(body.wounds.ForeArm_L.bandageDirty, true, "dirty_bandage sets bandageDirty")

        ok = Wounds.ApplyDebugWoundState(record, nil, "UpperArm_R", "toggle_stitched")
        T.truthy(ok, "toggle_stitched ok")
        T.equal(body.wounds.UpperArm_R.stitched, true, "toggle_stitched enables stitches")
        T.truthy(not body.wounds.UpperArm_R.bleeding, "toggle_stitched stops bleeding")

        ok = Wounds.ApplyDebugWoundState(record, nil, "LowerLeg_L", "toggle_splint")
        T.truthy(ok, "toggle_splint ok")
        T.equal(body.wounds.LowerLeg_L.splinted, true, "toggle_splint enables splint")

        ok = Wounds.ApplyDebugWoundState(record, nil, "Head", "toggle_ordinary_infection")
        T.truthy(ok, "toggle_ordinary_infection ok")
        T.equal(body.wounds.Head.infected, true, "toggle_ordinary_infection enables infection")

        ok = Wounds.ApplyDebugWoundState(record, nil, "Neck", "toggle_bleeding")
        T.truthy(ok, "toggle_bleeding ok")
        T.equal(body.wounds.Neck.bleedingRate, 0, "toggle_bleeding flips bleedingRate to 0")

        ok = Wounds.ApplyDebugWoundState(record, nil, "Hand_R", "clear_part_wound")
        T.truthy(ok, "clear_part_wound ok")
        T.equal(body.wounds.Hand_R, nil, "clear_part_wound removes wound")

        ok = Wounds.ApplyDebugWoundState(record, nil, nil, "incapacitate")
        T.truthy(ok, "incapacitate ok")
        T.equal(record.health.state, "incapacitated", "incapacitate sets health.state")

        ok = Wounds.ApplyDebugWoundState(record, nil, nil, "heal_all")
        T.truthy(ok, "heal_all ok")
        T.equal(record.health.state, "healthy", "heal_all clears incapacitated")
        T.equal(record.health.hp, 100, "heal_all restores health")

        -- 4. Verify Debug context menu exposes all 8 wound types & 8 state actions
        local view = {
            npcId = "npc_debug_health",
            snapshot = { bodyHealth = { wounds = { ForeArm_L = { type = "burn", bandaged = false } } } },
            payload = {},
            healthHitRegions = { { x = 10, y = 10, width = 40, height = 20, partId = "ForeArm_L" } },
            getAbsoluteX = function() return 0 end,
            getAbsoluteY = function() return 0 end,
        }
        T.equal(PNC.CharacterWindowTabs.OnHealthRightMouseUp(view, 20, 15), true, "debug context opened")

        local injuryOption, stateOption
        for i = 1, #rootMenu.options do
            if rootMenu.options[i].name == "Debug Injury" then injuryOption = rootMenu.options[i] end
            if rootMenu.options[i].name == "Debug Wound & Body States" then stateOption = rootMenu.options[i] end
        end
        T.truthy(injuryOption and injuryOption.subMenu, "Debug Injury submenu exists")
        T.truthy(stateOption and stateOption.subMenu, "Debug Wound & Body States submenu exists")

        local selectedPartTypeMenu = injuryOption.subMenu.options[2].subMenu
        T.equal(#selectedPartTypeMenu.options, 9, "all 9 wound types in selected part submenu")
        selectedPartTypeMenu.options[5].callback()
        T.equal(debugSent[#debugSent].action, "damage_part", "burn debug action")
        T.equal(debugSent[#debugSent].payload.partId, "ForeArm_L", "burn debug part")
        T.equal(debugSent[#debugSent].payload.woundType, "burn", "burn debug woundType")

        T.equal(#stateOption.subMenu.options, 11, "all 11 state actions in wound state submenu")
        stateOption.subMenu.options[1].callback()
        T.equal(debugSent[#debugSent].action, "debug_wound_state", "dirty bandage debug action")
        T.equal(debugSent[#debugSent].payload.stateAction, "dirty_bandage", "dirty bandage stateAction")
    end)

    T.test("hit_event_wound_type", function()
        -- uses shared kernel T
        T.addPackagePaths()

        PNC = {
            CombatResolution = {},
            Equipment = {
                Internal = {
                    buildWeaponDescriptor = function(fullType)
                        return {
                            hasUsableFirearm = tostring(fullType or "")
                                == "Base.Pistol",
                        }
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_HitEvent.lua"
        )

        local gun = {
            getFullType = function() return "Base.Pistol" end,
            isRanged = function() return true end,
        }
        local knife = {
            getFullType = function() return "Base.HuntingKnife" end,
            IsWeapon = function() return true end,
        }

        local hit = PNC.CombatResolution.BuildHitEvent(
            { id = "shooter" },
            { kind = "npc" },
            {
                damage = 12,
                attackType = "ranged",
                attackKind = "ranged",
                woundType = "laceration",
                weaponItem = gun,
            }
        )
        T.equal(hit.woundType, "bullet",
            "ranged attack cannot degrade into a laceration")
        T.equal(hit.weaponFullType, "Base.Pistol",
            "firearm full type is retained on the hit event")

        hit = PNC.CombatResolution.BuildHitEvent(
            { id = "shooter" },
            { kind = "npc" },
            {
                damage = 12,
                attackType = "melee",
                attackKind = "melee",
                woundType = "laceration",
                weaponFullType = "Base.Pistol",
            }
        )
        T.equal(hit.woundType, "bullet",
            "stale firearm action metadata is normalized to a bullet wound")

        hit = PNC.CombatResolution.BuildHitEvent(
            { id = "shooter" },
            { kind = "npc" },
            {
                damage = 8,
                attackType = "melee",
                attackKind = "ranged_windup",
                woundType = "scratch",
                weaponItem = gun,
            }
        )
        T.equal(hit.woundType, "bullet",
            "ranged windup metadata survives the delayed hit boundary")

        hit = PNC.CombatResolution.BuildHitEvent(
            { id = "shooter" },
            { kind = "npc" },
            {
                damage = 8,
                attackType = "melee",
                attackKind = "melee",
                weaponItem = knife,
            }
        )
        T.equal(hit.woundType, "laceration",
            "ordinary weapon melee remains a laceration")
    end)

    T.test("incapacitated_pose", function()
        -- uses shared kernel T
        local CLIENT_ROOT = T.path("ProjectHoomans", "client", "")
        T.addPackagePaths()

        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/")

        local variables = {}
        local crawler = false
        local onFloor = false
        local fallOnFront = false
        local canWalk = nil
        local actionState = "staggerback"
        local staggerBack = true
        local stateEventDelay = 700
        local legacyIdleResets = 0
        local finishingEvents = 0

        ZombieIdleState = {
            instance = function() return "idle_state" end,
        }

        PNC = {
            Core = { Now = function() return 1000 end },
            LocomotionProfiles = {
                GetBaseProfile = function(mode)
                    return {
                        moveAnim = mode == "crawl" and "Crawl" or "Walk",
                        walkType = mode == "crawl" and "Crawl" or "Walk",
                        engineWalkType = "",
                        animSpeed = 0.72,
                        isRunning = false,
                        isCrawling = mode == "crawl",
                    }
                end,
            },
        }

        T.load(ROOT .. "Pathing/PNC_LiveBodyControl.lua")
        PNC.LiveBodyControl.SyncLocomotionState = function()
            error("generic locomotion sync ran for an incapacitated body")
        end
        T.load(ROOT .. "Visuals/PNC_Animation.lua")

        local function advanceActionContext()
            if string.find(actionState, "staggerback", 1, true) == 1
                and staggerBack == false
                and stateEventDelay <= 0
            then
                actionState = "idle"
            end
        end

        local bodyData = { PNC_UUID = "npc_1", PNC_NPC = true }
        local zombie = {
            getActionStateName = function() return actionState end,
            getModData = function() return bodyData end,
            changeState = function(_, state)
                T.equal(state, "idle_state", "downed idle transition state")
                -- This is the legacy AI state machine, not animation ActionContext.
                -- ZombieIdleState.enter() installs a new random state-event delay.
                stateEventDelay = 600
                legacyIdleResets = legacyIdleResets + 1
            end,
            setVariable = function(_, key, value) variables[key] = value end,
            setBumpDone = function() end,
            setBumpStaggered = function() end,
            setBumpFall = function() end,
            setBumpType = function() end,
            setHitReaction = function() end,
            setStaggerBack = function(_, value) staggerBack = value == true end,
            setStateEventDelayTimer = function(_, value) stateEventDelay = value end,
            reportEvent = function(_, event)
                if event == "ActiveAnimFinishing" then
                    finishingEvents = finishingEvents + 1
                    actionState = "idle"
                end
            end,
            setTarget = function() end,
            clearAggroList = function() end,
            setAttackedBy = function() end,
            setCrawler = function(_, value) crawler = value == true end,
            setOnFloor = function(_, value) onFloor = value == true end,
            setFallOnFront = function(_, value) fallOnFront = value == true end,
            setCanWalk = function(_, value) canWalk = value == true end,
            setRunning = function() end,
            setUseless = function() end,
            setWalkType = function() end,
            setSpeedMod = function() end,
            setAnimatingBackwards = function() end,
        }

        local stationary = {
            health = { state = "incapacitated" },
            runtime = { pathing = { phase = "idle", mode = "walk", visualMovingUntil = 0 } },
            activeBehavior = "Incapacitated",
        }

        PNC.Animation.SyncLocomotion(zombie, stationary)
        T.falsy(canWalk, "stationary incapacitated body cannot retain engine walking")
        T.equal(staggerBack, false, "incapacitation clears stagger latch")
        T.equal(stateEventDelay, 0, "incapacitation expires stagger action timer")
        T.equal(legacyIdleResets, 0, "incapacitation avoids legacy idle timer reset")
        advanceActionContext()
        T.equal(actionState, "idle", "stale stagger exits on next ActionContext update")
        T.equal(crawler, false, "stationary incapacitated avoids vanilla crawler state")
        T.equal(onFloor, false, "stationary incapacitated avoids vanilla floor state")
        T.equal(fallOnFront, false, "stationary incapacitated avoids vanilla front state")
        T.equal(variables.bCrawling, false, "stationary incapacitated vanilla crawler variable")
        T.equal(variables.PNCActor, true, "stationary incapacitated custom animation actor")
        T.equal(variables.PNCWalkType, "Crawl", "stationary incapacitated idle crawl selector")
        T.equal(variables.PNCAnim, "Downed", "stationary incapacitated animation")
        T.equal(variables.bMoving, false, "stationary incapacitated movement variable")

        variables = {}
        crawler = false
        onFloor = false
        fallOnFront = false
        actionState = "hitreaction"
        staggerBack = true
        stateEventDelay = 700
        local moving = {
            health = { state = "incapacitated" },
            runtime = {
                pathing = {
                    phase = "active",
                    mode = "crawl",
                    resolvedMode = "crawl",
                    visualMovingUntil = 0,
                    motionProfile = {
                        animSpeed = 0.72,
                        isCrawling = true,
                    },
                },
            },
            activeBehavior = "Incapacitated",
        }

        PNC.Animation.SyncLocomotion(zombie, moving)
        T.truthy(canWalk, "intentional crawl keeps engine movement available")
        T.equal(actionState, "idle", "moving crawl releases repeated hit reaction")
        T.equal(finishingEvents, 1, "moving crawl reports hit-reaction completion")
        T.equal(staggerBack, false, "moving crawl clears pending stagger latch")
        T.equal(legacyIdleResets, 0, "moving crawl avoids legacy idle timer reset")
        T.equal(crawler, false, "moving incapacitated avoids vanilla crawler state")
        T.equal(onFloor, false, "moving incapacitated avoids vanilla floor state")
        T.equal(fallOnFront, false, "moving incapacitated avoids vanilla front state")
        T.equal(variables.PNCActor, true, "moving incapacitated custom animation actor")
        T.equal(variables.PNCAnim, "Crawl", "moving incapacitated animation")
        T.equal(variables.PNCMoveAnim, "Crawl", "moving incapacitated crawl-cycle selector")
        T.equal(variables.PNCWalkType, "Crawl", "moving incapacitated crawl family selector")
        T.equal(variables.bMoving, true, "moving incapacitated movement variable")

        -- Remote clients receive the same snapshot many times while the engine may
        -- independently reconcile zombie animation flags. The client tick must
        -- restore the downed state even when the snapshot motion key is unchanged.
        PNC.Const = {
            PRESENCE_LIVE = "live",
            PRESENCE_ABSTRACT = "abstract",
            BODY_TAG_VERSION = 1,
        }
        PNC.Core.IsClientOnly = function() return false end
        PNC.Client = {}
        PNC.Registry = nil
        PNC.Visuals = nil
        PNC.Equipment = nil
        PNC.ClientInterpolation = nil
        PNC.Network = {
            ClientState = {
                snapshots = {
                    npc_1 = {
                        id = "npc_1",
                        presenceState = "live",
                        alive = true,
                        liveBodyOnlineID = 77,
                        presenceRevision = 4,
                        healthState = "incapacitated",
                        activeBehavior = "Incapacitated",
                        visualState = {
                            anim = "Downed",
                            mode = "crawl",
                            moving = false,
                            isCrawling = true,
                        },
                    },
                },
            },
        }

        T.load(T.path("ProjectHoomans", "client", "PNC/PNC_ClientPresenceSync.lua"))
        PNC.ClientPresenceSync.BodyByOnlineID["77"] = zombie

        local visualKeySnapshot = {
            liveBodyInstanceID = "body_1",
            liveBodyLease = "lease_1",
            liveBodyOnlineID = 77,
            presenceRevision = 4,
            attackMode = false,
            isFemale = false,
            appearance = { outfit = "Naked" },
            equipmentSummary = {
                primaryFullType = "Base.Axe",
                worn = { Shirt = "Base.Shirt_FormalWhite" },
                attached = {},
            },
        }
        local visualKey = PNC.ClientPresenceSync.Internal.BuildVisualKey(
            visualKeySnapshot
        )
        local handsKey = PNC.ClientPresenceSync.Internal.BuildHandsKey(
            visualKeySnapshot
        )
        visualKeySnapshot.presenceRevision = 5
        visualKeySnapshot.attackMode = true
        T.equal(
            PNC.ClientPresenceSync.Internal.BuildVisualKey(visualKeySnapshot),
            visualKey,
            "combat transition rebuilt immutable clothing presentation"
        )
        if PNC.ClientPresenceSync.Internal.BuildHandsKey(visualKeySnapshot)
            == handsKey
        then
            error("combat transition did not invalidate hand presentation")
        end

        PNC.ClientPresenceSync.OnTick()
        T.equal(crawler, false, "remote client avoids vanilla crawler state")
        T.equal(onFloor, false, "remote client avoids vanilla floor state")

        crawler = false
        onFloor = false
        fallOnFront = false
        actionState = "staggerback"
        staggerBack = true
        stateEventDelay = 700
        variables.PNCActor = false
        variables.PNCWalkType = ""
        local legacyResetsBeforeRemoteRepair = legacyIdleResets

        PNC.ClientPresenceSync.OnTick()
        T.equal(staggerBack, false, "remote client clears repeated stagger latch")
        T.equal(stateEventDelay, 0, "remote client expires repeated stagger timer")
        T.equal(legacyIdleResets, legacyResetsBeforeRemoteRepair, "remote client avoids legacy idle timer reset")
        advanceActionContext()
        T.equal(actionState, "idle", "remote client releases stale hit reaction")
        T.equal(crawler, false, "remote client repeated vanilla crawler state")
        T.equal(onFloor, false, "remote client repeated vanilla floor state")
        T.equal(fallOnFront, false, "remote client repeated vanilla front state")
        T.equal(variables.bCrawling, false, "remote client repeated vanilla crawler variable")
        T.equal(variables.PNCActor, true, "remote client restores custom animation actor")
        T.equal(variables.PNCWalkType, "Crawl", "remote client restores idle crawl selector")

        -- The authoritative path tick sees the same state after late damage callbacks.
        -- Its suppression path must use the ActionContext exit condition as well.
        actionState = "staggerback"
        staggerBack = true
        stateEventDelay = 900
        local suppressed, suppressedState = PNC.LiveBodyControl.SuppressZombieState(zombie, {}, 2000)
        T.equal(suppressed, true, "path suppression recognizes staggerback")
        T.equal(suppressedState, "staggerback", "path suppression reports staggerback")
        T.equal(staggerBack, false, "path suppression clears stagger latch")
        T.equal(stateEventDelay, 0, "path suppression expires stagger timer")
        T.equal(legacyIdleResets, legacyResetsBeforeRemoteRepair, "path suppression avoids legacy idle timer reset")
        advanceActionContext()
        T.equal(actionState, "idle", "path-suppressed stagger exits next ActionContext update")
    end)

    T.test("individual_needs_update_fast_path", function()
        -- uses shared kernel T
        -- The passive update path should reuse the state acquired by AdvanceTo instead
        -- of re-entering the public Ensure/Get/Set stack for every need.

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local eventCount = 0
        local ensureTraitsCalls = 0
        local repositoryGetCalls = 0
        local dirtyCalls = 0
        local evaluatedAt = 0
        local eventName = "NPC_NEED_SEVERITY_CHANGED"
        local entry = {
            needs = { hunger = 0.49, thirst = 0.20, fatigue = 0.20 },
            hungerOverflow = 0.05,
        }
        local definitions = {
            DEBUG_HISTORY_LIMIT = 20,
            MAX_CATCHUP_HOURS = 168,
            INDIVIDUAL_ACTIVITY = { idle = true },
            TYPES = { "hunger", "thirst", "fatigue" },
        }
        local needDefinitions = {
            hunger = { minimum = 0, maximum = 1, default = 0,
                thresholds = { 0.5 } },
            thirst = { minimum = 0, maximum = 1, default = 0,
                thresholds = { 0.5 } },
            fatigue = { minimum = 0, maximum = 1, default = 0,
                thresholds = { 0.5 } },
        }

        function definitions.Get(needType)
            return needDefinitions[needType]
        end

        function definitions.Clamp(needType, value)
            local definition = needDefinitions[needType]
            value = tonumber(value) or definition.default
            return math.max(definition.minimum,
                math.min(definition.maximum, value))
        end

        function definitions.GetLevel(needType, value)
            local definition = needDefinitions[needType]
            return value < definition.thresholds[1] and "GOOD" or "CRITICAL"
        end

        package.preload["PsychopatzCore/Events/PC_EventBus"] = function()
            return {
                emit = function(name)
                    if name == eventName then eventCount = eventCount + 1 end
                end,
            }
        end

        PNC = {
            EventTypes = { NPC_NEED_SEVERITY_CHANGED = eventName },
            NeedsDefinitions = definitions,
            NeedsUtils = {
                WorldAgeHours = function() return 12 end,
                CopyState = function(value)
                    local copy = {}
                    for key, item in pairs(value or {}) do copy[key] = item end
                    return copy
                end,
            },
            PlayerNeedsModel = {
                EnsureTraits = function()
                    ensureTraitsCalls = ensureTraitsCalls + 1
                end,
                GetRates = function()
                    return { hunger = 0.10, thirst = 0.20, fatigue = 0 }
                end,
            },
            NeedsRepository = {
                Get = function()
                    repositoryGetCalls = repositoryGetCalls + 1
                    return entry
                end,
                GetEvaluatedAt = function() return evaluatedAt end,
                SetEvaluatedAt = function(_, value) evaluatedAt = value end,
                MarkDirty = function() dirtyCalls = dirtyCalls + 1 end,
            },
            IndividualNeeds = { Internal = {} },
        }

        local root = T.path("ProjectHoomans", "root", "")
        T.load(root .. "server/PNC/Needs/IndividualNeeds/PNC_IndividualNeeds_Core.lua")
        T.load(root .. "server/PNC/Needs/IndividualNeeds/PNC_IndividualNeeds_Evolution.lua")

        local record = { id = "fast-path", recruited = true, alive = true }
        local updated = PNC.IndividualNeeds.AdvanceTo(record, 1, "fast_path")

        T.truthy(updated, "AdvanceTo updates the needs state")
        T.near(entry.needs.hunger, 0.54, 0.000001,
            "passive hunger consumes overflow before increasing hunger")
        T.near(entry.needs.thirst, 0.40, 0.000001,
            "passive thirst updates the acquired state")
        T.near(entry.needs.fatigue, 0.20, 0.000001,
            "zero-rate fatigue remains stable")
        T.near(entry.hungerOverflow, 0, 0.000001,
            "passive hunger consumes the overflow reserve")
        T.equal(ensureTraitsCalls, 1,
            "AdvanceTo initializes traits once for the whole update")
        T.equal(repositoryGetCalls, 1,
            "AdvanceTo acquires the repository entry once for the whole update")
        T.equal(dirtyCalls, 1,
            "passive update coalesces repository dirty marking")
        T.equal(eventCount, 1,
            "severity transition still emits the normal event")
        T.equal(evaluatedAt, 1, "AdvanceTo records the requested evaluation time")
    end)

    T.test("infected_reanimation", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/")

        local removedId
        local broadcastId
        local authority = true
        PNC = {
            Core = {
                Now = function() return 1000 end,
                GenerateID = function() return "token" end,
                IsAuthority = function() return authority end,
                LogWarn = function() end,
            },
            Const = {
                BODY_TAG_VERSION = 1,
                PRESENCE_CORPSE = "corpse",
            },
            Registry = {
                MarkDirty = function() end,
                RemoveRecord = function(id) removedId = id end,
            },
            Network = {
                BroadcastRemoval = function(id) broadcastId = id end,
            },
            BodyLifecycle = { Internal = {} },
            Identity = {
                RollAppearance = function()
                    return { outfit = "Survivalist" }
                end,
            },
        }

        getGameTime = function()
            return { getWorldAgeHours = function() return 25 end }
        end

        T.load(ROOT .. "PNC_BodyLifecycle_State.lua")
        T.load(ROOT .. "PNC_BodyLifecycle_World.lua")
        T.load(ROOT .. "PNC_BodyLifecycle_LiveBodies.lua")
        T.load(ROOT .. "PNC_BodyLifecycle_Corpses.lua")
        T.load(ROOT .. "PNC_BodyLifecycle_Reanimation.lua")
        T.load(ROOT .. "PNC_BodyLifecycle_CorpseAudit.lua")

        local reanimateAt
        local corpseModData = {}
        local corpse = {
            getModData = function() return corpseModData end,
            getX = function() return 1 end,
            getY = function() return 2 end,
            getZ = function() return 0 end,
            setFakeDead = function() end,
            setReanimateTime = function(_, value) reanimateAt = value end,
        }
        local record = {
            id = "infected_npc",
            alive = false,
            presenceState = "corpse",
            x = 1, y = 2, z = 0,
            runtime = {},
            corpse = { token = "corpse_token", createdWorldHour = 20 },
            health = {
                body = {
                    infection = { fatal = true, reanimateAtWorldHour = 25 },
                },
            },
        }

        T.truthy(PNC.BodyLifecycle.Internal.stampCorpse(record, corpse, "corpse_token"), "corpse stamp failed")
        T.truthy(reanimateAt > 25, "managed corpse was not kept inert for authority handoff")
        T.equal(corpseModData.PNC_NPC, nil, "corpse released from managed NPC tag")
        T.equal(corpseModData.PNC_UUID, nil, "corpse released from managed UUID")
        T.equal(corpseModData.PNC_DeathMarkerID, "infected_npc", "death marker corpse tag")

        local clearedVariables = {}
        local released = {}
        released.getModData = function() return corpseModData end
        released.clearVariable = function(_, name) clearedVariables[name] = true end
        released.setUseless = function(_, value) released.useless = value end
        released.setNoTeeth = function(_, value) released.noTeeth = value end
        released.setZombiesDontAttack = function(_, value) released.zombiesDontAttack = value end
        released.setInvincible = function(_, value) released.invincible = value end

        T.truthy(PNC.BodyLifecycle.ReleaseReanimatedNPC(record, released), "reanimated release failed")
        T.equal(corpseModData.PNC_NPC, nil, "managed NPC tag cleared")
        T.equal(corpseModData.PNC_UUID, nil, "managed UUID cleared")
        T.equal(corpseModData.PNC_ReanimatedFrom, "infected_npc", "reanimation provenance")
        T.equal(released.useless, false, "ordinary zombie AI restored")
        T.equal(released.noTeeth, false, "ordinary zombie bite restored")
        T.equal(released.zombiesDontAttack, false, "ordinary zombie is attackable")
        T.equal(released.invincible, false, "ordinary zombie is vulnerable")
        T.equal(clearedVariables.PNCLive, true, "humanized variables cleared")
        T.equal(broadcastId, "infected_npc", "client removal broadcast")
        T.equal(removedId, "infected_npc", "registry removal")

        local spawnedFlags = {}
        local spawnedModData = {
            PNC_NPC = true,
            PNC_UUID = "stale",
            PNC_PersistedShell = true,
            PNC_ShellVersion = 1,
            PNC_BaseOutfit = "Naked",
        }
        local spawnedZombie = {
            getModData = function() return spawnedModData end,
            clearVariable = function(_, name) spawnedFlags["cleared_" .. name] = true end,
            setUseless = function(_, value) spawnedFlags.useless = value end,
            setNoTeeth = function(_, value) spawnedFlags.noTeeth = value end,
            setZombiesDontAttack = function(_, value) spawnedFlags.zombiesDontAttack = value end,
            setInvincible = function(_, value) spawnedFlags.invincible = value end,
            setCanWalk = function(_, value) spawnedFlags.canWalk = value end,
            setCrawler = function(_, value) spawnedFlags.crawler = value end,
            setOnFloor = function(_, value) spawnedFlags.onFloor = value end,
            setHealth = function(_, value) spawnedFlags.health = value end,
            DoZombieStats = function() spawnedFlags.stats = true end,
        }
        local spawnArgs
        local spawnCalls = 0
        addZombiesInOutfit = function(...)
            spawnCalls = spawnCalls + 1
            spawnArgs = { ... }
            return {
                size = function() return 1 end,
                get = function() return spawnedZombie end,
            }
        end

        local corpseRemoved = false
        local corpseReanimateCalls = 0
        local spawnCorpseModData = {
            PNC_NPC = true,
            PNC_UUID = "spawn_infected_npc",
            PNC_BodyKind = "corpse",
            PNC_CorpseToken = "spawn_token",
        }
        local square
        local spawnCorpse = {
            getModData = function() return spawnCorpseModData end,
            getX = function() return 4 end,
            getY = function() return 5 end,
            getZ = function() return 0 end,
            getSquare = function() return square end,
            setFakeDead = function() end,
            setReanimateTime = function() end,
            reanimate = function()
                corpseReanimateCalls = corpseReanimateCalls + 1
                corpseRemoved = true
                return spawnedZombie
            end,
            removeFromWorld = function() corpseRemoved = true end,
            removeFromSquare = function() corpseRemoved = true end,
            setSquare = function() end,
        }
        local corpseList = {
            size = function() return 1 end,
            get = function() return spawnCorpse end,
        }
        square = {
            getDeadBodys = function() return corpseList end,
            getStaticMovingObjects = function() return nil end,
            transmitRemoveItemFromSquare = function() corpseRemoved = true end,
        }
        getCell = function()
            return {
                getGridSquare = function() return square end,
            }
        end
        local spawnRecord = {
            id = "spawn_infected_npc",
            alive = false,
            isFemale = true,
            x = 4, y = 5, z = 0,
            runtime = {},
            corpse = {
                token = "spawn_token",
                x = 4, y = 5, z = 0,
                createdWorldHour = 20,
            },
            health = {
                body = {
                    infection = {
                        fatal = true,
                        reanimateAtWorldHour = 25,
                    },
                },
            },
        }

        removedId = nil
        broadcastId = nil
        local identityEnsureCount = 0
        PNC.BodyLifecycle.Internal.ensureCorpseIdentityCard = function(_, target)
            T.equal(target, spawnCorpse, "identity card target before reanimation")
            identityEnsureCount = identityEnsureCount + 1
            spawnCorpseModData.IdentityCardReady = true
            return {}, true
        end
        local originalReanimate = spawnCorpse.reanimate
        spawnCorpse.reanimate = function(self)
            T.equal(spawnCorpseModData.IdentityCardReady, true,
                "identity card ensured before reanimation")
            return originalReanimate(self)
        end
        PNC.BodyLifecycle.Internal.auditCorpseRecord(spawnRecord)
        T.equal(identityEnsureCount, 1, "infected corpse identity ensure count")
        T.equal(spawnCalls, 0, "fallback used despite vanilla corpse reanimation")
        T.equal(corpseReanimateCalls, 1, "vanilla corpse reanimation count")
        T.equal(corpseRemoved, true, "vanilla reanimation consumed corpse")
        T.equal(spawnedFlags.useless, false, "spawned zombie AI enabled")
        T.equal(spawnedFlags.noTeeth, false, "spawned zombie teeth enabled")
        T.equal(spawnedFlags.zombiesDontAttack, false, "spawned zombie is attackable")
        T.equal(spawnedFlags.invincible, false, "spawned zombie vulnerability enabled")
        T.equal(spawnedFlags.canWalk, nil, "vanilla locomotion state was overwritten")
        T.equal(spawnedFlags.crawler, nil, "vanilla crawler state was overwritten")
        T.equal(spawnedFlags.onFloor, nil, "vanilla reanimation pose was overwritten")
        T.equal(spawnedFlags.health, nil, "vanilla toughness health was overwritten")
        T.equal(spawnedModData.PNC_NPC, nil, "spawned zombie managed tag cleared")
        T.equal(spawnedModData.PNC_UUID, nil, "spawned zombie managed UUID cleared")
        T.equal(spawnedModData.PNC_PersistedShell, nil,
            "spawned zombie persisted-shell marker cleared")
        T.equal(spawnedModData.PNC_ShellVersion, nil,
            "spawned zombie shell version cleared")
        T.equal(spawnedModData.PNC_BaseOutfit, nil,
            "spawned zombie shell outfit marker cleared")
        T.equal(spawnedModData.PNC_ReanimatedFrom, "spawn_infected_npc",
            "spawned zombie provenance")
        T.equal(broadcastId, "spawn_infected_npc", "spawned NPC client removal")
        T.equal(removedId, "spawn_infected_npc", "spawned NPC registry removal")

        local spawnedAgain, duplicateReason =
            PNC.BodyLifecycle.SpawnReanimatedZombie(spawnRecord, spawnCorpse)
        T.equal(spawnedAgain, false, "duplicate zombie spawn")
        T.equal(duplicateReason, "already_spawned", "duplicate spawn guard")
        T.equal(spawnCalls, 0, "reanimated zombie fallback unexpectedly ran")
        T.equal(corpseReanimateCalls, 1, "duplicate vanilla corpse reanimation")

        local fallbackRecord = {
            id = "fallback_infected_npc",
            alive = false,
            isFemale = true,
            x = 4, y = 5, z = 0,
            runtime = {},
            health = {
                body = {
                    infection = { fatal = true, reanimateAtWorldHour = 25 },
                },
            },
        }
        local fallbackCorpse = {
            getX = function() return 4 end,
            getY = function() return 5 end,
            getZ = function() return 0 end,
            getSquare = function() return square end,
            removeFromWorld = function() corpseRemoved = true end,
            removeFromSquare = function() corpseRemoved = true end,
            setSquare = function() end,
        }
        local fallbackSpawned =
            PNC.BodyLifecycle.SpawnReanimatedZombie(fallbackRecord, fallbackCorpse)
        T.equal(fallbackSpawned, true, "authority fallback spawn failed")
        T.equal(spawnCalls, 1, "authority fallback spawn count")
        T.equal(spawnArgs[1], 4, "fallback spawn x")
        T.equal(spawnArgs[2], 5, "fallback spawn y")
        T.equal(spawnArgs[4], 1, "single fallback zombie")
        T.equal(spawnArgs[5], "Survivalist", "fallback outfit")
        T.equal(spawnArgs[6], 100, "fallback sex")
        T.equal(spawnArgs[11], false, "fallback zombie is not invulnerable")
        T.equal(spawnedFlags.stats, true, "fallback vanilla stats initialized")

        authority = false
        local clientSpawned, clientReason =
            PNC.BodyLifecycle.SpawnReanimatedZombie({
                id = "client_must_not_spawn",
                alive = false,
                runtime = {},
                health = {
                    body = {
                        infection = { fatal = true, reanimateAtWorldHour = 25 },
                    },
                },
            }, spawnCorpse)
        T.equal(clientSpawned, false, "client created a reanimated zombie")
        T.equal(clientReason, "not_authority_or_missing", "client authority guard")
        T.equal(spawnCalls, 1, "client invoked vanilla zombie spawn API")
        T.equal(corpseReanimateCalls, 1, "client invoked vanilla corpse reanimation")
    end)

    T.test("injury_pain_reaction", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
        })

        isClient = function() return false end
        isServer = function() return true end
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        PNC = {
            Core = { Now = function() return 0 end },
            ConvoEngine = {},
        }
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_SituationQuery"
        local S = PNC.ConvoEngine.CombatTargetCallouts
        require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_PainReaction"

        local function prof(t, sev, region, pri)
            return {
                woundType = t, woundTierPriority = pri, isBite = t == "bite",
                physicalSeverityBand = sev, bodyRegion = region,
                selectedWound = { woundType = t, physicalSeverity = sev, bodyRegion = region },
            }
        end
        local function seed(rec, p, at)
            rec.runtime = {
                lastPainBeatAt = at, lastPainBeatPriority = p.woundTierPriority,
                lastPainBeatSeverityRank = 1, lastPainBeatRegion = p.bodyRegion,
            }
        end

        local rec = { id = "p1" }
        local scratch = prof("scratch", "minor", "upper_limb", 1)
        seed(rec, scratch, 1000)
        T.equal(select(1, S.ShouldPreemptWoundCooldown(rec, scratch, 3000, 2500)), false, "repeat scratch within 2s suppressed")
        T.equal(select(1, S.ShouldPreemptWoundCooldown(rec, prof("laceration", "severe", "upper_limb", 3), 3000, 2500)), true, "severe laceration preempts scratch cooldown")
        T.equal(select(1, S.ShouldPreemptWoundCooldown(rec, prof("bullet", "moderate", "torso", 5), 3000, 2500)), true, "gunshot preempts minor cooldown")
        T.equal(select(1, S.ShouldPreemptWoundCooldown(rec, prof("bite", "moderate", "upper_limb", 6), 3000, 2500)), true, "bite preempts minor cooldown")
        T.equal(select(1, S.ShouldPreemptWoundCooldown(rec, scratch, 4000, 2500)), true, "cooldown expiry allows next pain beat")

        T.equal(S.ResolvePainReactionVariant({}, prof("scratch", "minor", "upper_limb", 1)), "scratch_minor", "neutral scratch variant")
        local nt = prof("bite", "severe", "upper_limb", 6); nt.salivaTransmissible = false
        T.equal(S.ResolvePainReactionVariant({}, nt), "bite_non_transmissible", "non-transmissible bite variant")
        local stoic = { disposition = { bravery = 0.9, confidence = 0.9, aggression = 0.2 } }
        T.equal(S.ResolvePainReactionVariant(stoic, prof("bullet", "severe", "torso", 5)), "bullet_stoic", "stoic gunshot variant")
        local multi = prof("laceration", "severe", "torso", 3); multi.woundCountBand = "multiple"
        T.equal(S.ResolvePainReactionVariant({}, multi), "multiple_hits_severe", "multiple severe wounds variant")
    end)

    T.test("medical_care_executor", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local now = 1000
        local records = {}
        local bodies = {}
        local tasks = {}
        local leases = {}
        local registered
        local lastTreatmentOptions
        local doctorBandagesConsumed = 0
        local animationStarts = 0
        local animationMaintains = 0
        local animationFinishes = 0
        local moveRequests = 0

        local function body(x, y, z)
            local value = { x = x, y = y, z = z, vars = {}, modData = {} }
            function value:getX() return self.x end
            function value:getY() return self.y end
            function value:getZ() return self.z end
            function value:setVariable(key, entry) self.vars[key] = entry end
            function value:getModData() return self.modData end
            function value:faceThisObject(target) self.facing = target end
            function value:getEmitter()
                return { playSound = function() end }
            end
            return value
        end

        local function statusTable()
            return {
                QUEUED = "QUEUED",
                WAITING_FOR_DOCTOR = "WAITING_FOR_DOCTOR",
                WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
                CLAIMED = "CLAIMED",
                TRAVELING = "TRAVELING",
                AT_PATIENT = "AT_PATIENT",
                TREATING = "TREATING",
                COMPLETED = "COMPLETED",
                CANCELLED = "CANCELLED",
                FAILED = "FAILED",
                QUARANTINED = "QUARANTINED",
            }
        end

        local Status = statusTable()
        local terminal = {
            COMPLETED = true, CANCELLED = true, FAILED = true, QUARANTINED = true,
        }

        local function copyTask(task)
            local output = {}
            for key, value in pairs(task) do output[key] = value end
            return output
        end

        PNC = {
            Const = { BANDAGE_RANGE = 3, PRESENCE_LIVE = "live" },
            Core = {
                Now = function() return now end,
                DeepCopy = function(value) return value end,
            },
            Types = {
                IsColonist = function(record)
                    return record and record.tacticalClass == "colonist"
                end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
            },
            BehaviorCommon = {
                HaltMovement = function() end,
                MoveRecord = function()
                    moveRequests = moveRequests + 1
                    return true, "move_intent"
                end,
            },
            Animation = {
                PlayBump = function(_, record, bump, options)
                    animationStarts = animationStarts + 1
                    record.lastBump = bump
                    record.lastBumpLease = options.leaseUntil
                    return true
                end,
                MaintainBump = function() animationMaintains = animationMaintains + 1 end,
                FinishBump = function() animationFinishes = animationFinishes + 1 end,
            },
            TaskLeaseService = {
                SetPhase = function(id, phase)
                    local lease = leases[tostring(id)]
                    if lease then lease.phase = phase end
                    return lease ~= nil
                end,
                Get = function(id) return leases[tostring(id)] end,
            },
            Tasking = { Commands = {}, Internal = {} },
            MedicalCareRepository = { STATUS = Status, TERMINAL = terminal },
            MedicalCareService = {},
            Treatment = {
                GetNPCBandagePlan = function(record)
                    if record and record.tacticalClass == "colonist" then
                        local items = record.inventory and record.inventory.items or {}
                        local bandage = items.bandage
                        if not bandage or (tonumber(bandage.stack) or 0) <= 0 then
                            return nil
                        end
                        return {
                            fullType = "Base.Bandage",
                            displayName = "Bandage",
                            requiresItem = true,
                        }
                    end
                    return { fullType = "PNC.AbstractMedical", displayName = "abstract" }
                end,
                GetNPCBandageDuration = function() return 100 end,
                TryNPCMedicalTreatment = function(actor, patient, partId, options)
                    lastTreatmentOptions = options
                    T.equal(actor.alive, true, "doctor remains alive at commit")
                    T.equal(patient.alive, true, "patient remains alive at commit")
                    if actor.tacticalClass == "colonist" then
                        actor.inventory.items.bandage.stack =
                            actor.inventory.items.bandage.stack - 1
                        doctorBandagesConsumed = doctorBandagesConsumed + 1
                    end
                    patient.wounds = {}
                    return true, "treated"
                end,
            },
            NPCWounds = {
                GetTreatableWounds = function(record)
                    local output = {}
                    for _, partId in ipairs(record.wounds or {}) do
                        output[#output + 1] = { partId = partId, wound = {} }
                    end
                    return output
                end,
            },
        }

        PNC.MedicalCareService.TERMINAL = terminal

        PNC.MedicalCareService.List = function()
            local output = {}
            for _, task in pairs(tasks) do
                if not terminal[task.status] then output[#output + 1] = copyTask(task) end
            end
            table.sort(output, function(left, right)
                return left.priority > right.priority
            end)
            return output
        end
        PNC.MedicalCareService.Get = function(id)
            local task = tasks[tostring(id)]
            return task and copyTask(task) or nil
        end
        PNC.MedicalCareService.SetPhase = function(id, phase, options)
            local task = tasks[tostring(id)]
            if not task or terminal[task.status] then return false end
            task.status = phase
            task.phase = phase
            options = options or {}
            if options.actorId ~= nil then task.actorId = tostring(options.actorId) end
            if options.clearActor then task.actorId = nil end
            if options.clearReservation then task.reservationId = nil end
            if options.supplyRequesterId ~= nil then
                task.supplyRequesterId = tostring(options.supplyRequesterId)
            end
            if options.supplyRequestId ~= nil then
                task.supplyRequestId = tostring(options.supplyRequestId)
            elseif phase == Status.WAITING_FOR_SUPPLY and not task.supplyRequestId then
                task.supplyRequestId = "medical-bandage:" .. tostring(task.id) .. ":1"
            end
            task.blockedReason = options.blockedReason or task.blockedReason
            task.lastProgressAt = now
            return true
        end
        PNC.MedicalCareService.MarkProgress = function(id)
            local task = tasks[tostring(id)]
            if task then task.lastProgressAt = now end
            return task ~= nil
        end
        PNC.MedicalCareService.Complete = function(id, reason)
            local task = tasks[tostring(id)]
            if not task or terminal[task.status] then return false end
            task.status, task.phase = Status.COMPLETED, Status.COMPLETED
            task.completionReason = reason
            task.actorId = nil
            return true
        end
        PNC.MedicalCareService.Cancel = function(id)
            local task = tasks[tostring(id)]
            if not task or terminal[task.status] then return false end
            task.status, task.phase = Status.CANCELLED, Status.CANCELLED
            task.actorId = nil
            return true
        end
        PNC.MedicalCareService.Requeue = function(id, reason)
            local task = tasks[tostring(id)]
            if not task or terminal[task.status] then return false end
            task.status, task.phase = Status.WAITING_FOR_DOCTOR, Status.WAITING_FOR_DOCTOR
            task.blockedReason = reason
            task.actorId = nil
            return true
        end

        function PNC.Tasking.Commands.RegisterProvider(_, provider)
            registered = provider
            return true
        end
        function PNC.Tasking.Commands.Complete(id)
            local lease = leases[tostring(id)]
            if not lease then return false end
            registered.Complete(lease, "test_complete")
            leases[tostring(id)] = nil
            return true
        end
        function PNC.Tasking.Commands.CancelForNPC(npcId, reason)
            local lease
            for _, entry in pairs(leases) do
                if tostring(entry.npcId) == tostring(npcId) then lease = entry end
            end
            if not lease then return false end
            registered.Cancel(lease, reason)
            leases[lease.leaseId] = nil
            return true
        end

        local Executor = T.load("ProjectHoomans", "server",
            "PNC/Medical/PNC_MedicalCareExecutor.lua")
        T.equal(registered, Executor, "medical provider registered with tasking")
        T.equal(Executor.Internal.ResolveLootBump("Low"), "LootLow",
            "downed/low patient uses player bedside low loot animation")
        T.equal(Executor.Internal.ResolveLootBump("High"), "LootHigh",
            "head patient uses player bedside high loot animation")
        T.equal(Executor.Internal.ResolveLootBump("Mid"), "Loot",
            "normal patient uses player bedside loot animation")

        local doctor = {
            id = "doctor", alive = true, tacticalClass = "colonist",
            archetypeID = "Doctor", affiliation = { factionID = "colony" },
            inventory = { items = {
                bandage = { stack = 1 },
            } },
            runtime = {},
        }
        local patient = {
            id = "patient", alive = true, tacticalClass = "colonist",
            affiliation = { factionID = "colony" },
            runtime = {}, wounds = { "UpperArm_L" },
        }
        records.doctor, records.patient = doctor, patient
        bodies.doctor, bodies.patient = body(0, 0, 0), body(5, 0, 0)

        local task = {
            id = "medical:live", patientKind = "npc", patientId = "patient",
            status = Status.WAITING_FOR_DOCTOR, phase = Status.WAITING_FOR_DOCTOR,
            priority = 100, retryAt = 0, revision = 1, createdAt = 1,
            lastProgressAt = now, actorId = nil,
        }
        tasks[task.id] = task
        T.truthy(Executor.GetCandidates("doctor")[1],
            "doctor discovers a same-faction patient request")
        local assignment = Executor.Assign(Executor.GetCandidates("doctor")[1])
        T.truthy(assignment, "doctor claims the durable medical request")
        local lease = {
            leaseId = "lease:live", npcId = "doctor", sourceRef = task.id,
            sourceDomain = "medical", phase = "ASSIGNED", lastProgressAt = now,
        }
        leases[lease.leaseId] = lease
        T.truthy(Executor.Start(lease), "live doctor enters medical travel")
        T.truthy(Executor.Tick(lease), "live doctor requests movement to patient")
        T.equal(moveRequests, 1, "movement is routed through the common movement intent")
        bodies.doctor.x = 4.5
        T.truthy(Executor.Tick(lease), "doctor starts bedside treatment in range")
        T.equal(doctor.lastBump, "Loot", "doctor uses player-to-NPC Loot animation")
        T.equal(bodies.doctor.vars.LootPosition, "Mid",
            "doctor sets the player bedside LootPosition")
        now = 1200
        T.truthy(Executor.Tick(lease), "doctor commits treatment after animation")
        T.equal(lastTreatmentOptions.consumeItem, false,
            "non-item policy is passed explicitly to the treatment commit")
        T.equal(doctorBandagesConsumed, 1,
            "colonist doctor consumed its own bandage at the treatment commit")
        T.equal(doctor.inventory.items.bandage.stack, 0,
            "colonist doctor bandage stack was decremented")
        T.equal(task.status, Status.COMPLETED,
            "completed patient request is closed durably")
        T.equal(animationStarts, 1, "bedside animation starts once")
        T.truthy(animationFinishes > 0, "bedside animation is released")

        local aiDoctor = {
            id = "ai-doctor", alive = true, tacticalClass = "neutral",
            affiliation = { factionID = "raiders", role = "medic" },
            runtime = {},
        }
        local aiPatient = {
            id = "ai-patient", alive = true, tacticalClass = "neutral",
            affiliation = { factionID = "raiders" },
            runtime = {}, wounds = { "Head" },
        }
        records[aiDoctor.id], records[aiPatient.id] = aiDoctor, aiPatient
        local aiTask = {
            id = "medical:abstract", patientKind = "npc", patientId = aiPatient.id,
            status = Status.WAITING_FOR_DOCTOR, phase = Status.WAITING_FOR_DOCTOR,
            priority = 40, retryAt = 0, revision = 1, createdAt = 1,
            lastProgressAt = now, actorId = nil,
        }
        tasks[aiTask.id] = aiTask
        local aiIntent = Executor.GetCandidates(aiDoctor.id)[1]
        T.truthy(aiIntent, "AI medic discovers same-faction abstract patient")
        T.truthy(Executor.Assign(aiIntent), "AI medic claims abstract patient")
        local aiLease = {
            leaseId = "lease:abstract", npcId = aiDoctor.id,
            sourceRef = aiTask.id, sourceDomain = "medical", phase = "ASSIGNED",
            lastProgressAt = now,
        }
        leases[aiLease.leaseId] = aiLease
        T.truthy(Executor.Start(aiLease), "AI medic starts abstract care")
        T.truthy(Executor.Tick(aiLease), "AI medic treats without a live body")
        T.equal(lastTreatmentOptions.consumeItem, false,
            "AI faction treatment remains item-free")
        T.equal(aiTask.status, Status.COMPLETED,
            "abstract patient request also closes durably")

        local donorSearches = 0
        PNC.Registry.ForEach = function(callback)
            donorSearches = donorSearches + 1
            callback(doctor)
            callback(patient)
        end
        patient.wounds = { "UpperArm_L" }
        local supplyTask = {
            id = "medical:supply", patientKind = "npc", patientId = patient.id,
            status = Status.WAITING_FOR_SUPPLY, supplyRequesterId = doctor.id,
            supplyRequestId = "medical-bandage:medical:supply:1",
            policy = { requireItem = true },
        }
        tasks[supplyTask.id] = supplyTask
        local nonFollowOk, nonFollowReason = Executor.RequestBandageSupport(supplyTask.id)
        T.equal(nonFollowOk, false, "base/non-following colonist does not spam RequestBandageSupport")
        T.equal(nonFollowReason, "follow_only_bandage_support")
        doctor.orderSpec = { kind = "follow" }
        local waiting, supplyReason = Executor.RequestBandageSupport(supplyTask.id)
        T.truthy(waiting, "missing bandage starts support for following companion without an exception")
        T.equal(supplyReason, "waiting_for_supply")
        local firstSearches = donorSearches
        T.truthy(Executor.RequestBandageSupport(supplyTask.id))
        T.equal(donorSearches - firstSearches, 0, "repeat checks reuse cached groupDoctors and skip the donor scan")
        now = now + Executor.Internal.SUPPLY_RETRY_MS
        local searchesBeforeRetry = donorSearches
        T.truthy(Executor.RequestBandageSupport(supplyTask.id))
        T.equal(donorSearches - searchesBeforeRetry, 2,
            "expired throttle refreshes groupDoctors once and allows another donor scan")

        -- Regression: player-patient supply preflight and RequestBandageSupport must
        -- route through player wound inspection rather than NPCWounds.GetTreatableWounds.
        local playerPart = T.javaObject({
            getIndex = function() return 0 end,
            getType = function() return "ForeArm_L" end,
            bandaged = function() return false end,
            isBandageDirty = function() return false end,
            bleeding = function() return true end,
            getBleedingTime = function() return 5 end,
            bitten = function() return false end,
            isCut = function() return true end,
            scratched = function() return false end,
            isDeepWounded = function() return false end,
            getBurnTime = function() return 0 end,
        }, "BodyPart")
        local mockPlayer = T.javaObject({
            isDead = function() return false end,
            getOnlineID = function() return 7 end,
            getUsername = function() return "tester" end,
            getBodyDamage = function()
                return T.javaObject({
                    getBodyParts = function()
                        return T.javaObject({
                            size = function() return 1 end,
                            get = function(_, idx) return idx == 0 and playerPart or nil end,
                        }, "ArrayList")
                    end,
                }, "BodyDamage")
            end,
        }, "IsoPlayer")
        T.equal(type(mockPlayer), "userdata", "Kahlua Java mock reports userdata type")
        local writeOk = pcall(function() mockPlayer.health = {} end)
        T.falsy(writeOk, "Kahlua Java mock rejects field writes like IsoPlayer")
        PNC.Core.ForEachPlayer = function(fn) fn(mockPlayer) end
        local origGetTreatableWounds = PNC.NPCWounds.GetTreatableWounds
        PNC.NPCWounds.GetTreatableWounds = function(target)
            T.truthy(target ~= mockPlayer,
                "player patient must never be passed to NPCWounds.GetTreatableWounds")
            return origGetTreatableWounds(target)
        end
        doctor.inventory.items.bandage.stack = 0
        local playerTask = {
            id = "medical:player_supply", patientKind = "player", patientId = "player:7",
            status = Status.QUEUED, phase = Status.QUEUED,
            priority = 60, retryAt = 0, revision = 1, createdAt = now,
            lastProgressAt = now, policy = { requireItem = true },
        }
        tasks = { [playerTask.id] = playerTask }
        now = now + 5000
        local playerCandidates = Executor.GetCandidates(doctor.id)
        T.equal(#playerCandidates, 0, "doctor without bandages does not claim player task")
        T.equal(playerTask.status, Status.WAITING_FOR_SUPPLY,
            "player task transitions to WAITING_FOR_SUPPLY via preflight")
        local playerWaiting, playerSupplyReason = Executor.RequestBandageSupport(playerTask.id)
        T.truthy(playerWaiting, "player supply support succeeds without NPC wound lookup")
        T.equal(playerSupplyReason, "waiting_for_supply")
        PNC.NPCWounds.GetTreatableWounds = origGetTreatableWounds
    end)

    T.test("medical_care_interrupt_and_cleanup", function()
        -- MedicalCareExecutor stuck-pose cleanup, hostile interruption, patient hold,
        -- player action stop, and patient-moved-away cancellation + dialogue smoke test.
        T.addPackagePaths({ { "PsychopatzCore", "shared" } })
        package.path = "./tests/?.lua;./tests/?/init.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/shared/?.lua;./Contents/mods/ProjectHoomans/" .. T.runtime("ProjectHoomans") .. "/media/lua/server/?.lua;" .. package.path

        -- uses shared kernel T

        local simNow = 100000
        local finishedBumps = 0
        local clearedPlayerActions = 0
        local haltedActors = {}
        local spoken = {}
        local cancelledTasks = {}
        local completedLeases = {}

        _G.ISTimedActionQueue = {
            clear = function() clearedPlayerActions = clearedPlayerActions + 1 end,
        }

        local function makeBody(x, y, z)
            local vars = {}
            local md = {}
            return {
                x = x, y = y, z = z or 0,
                vars = vars, modData = md,
                getX = function(self) return self.x end,
                getY = function(self) return self.y end,
                getZ = function(self) return self.z end,
                setVariable = function(self, k, v) vars[k] = v end,
                getModData = function(self) return md end,
                faceThisObject = function() end,
            }
        end

        local medic = { id = "medic_1", name = "Mitzi", alive = true, x = 10, y = 10, z = 0, runtime = {} }
        local medicBody = makeBody(10, 10, 0)
        local npcPatient = { id = "pat_1", name = "Wilfredo", alive = true, x = 10.5, y = 10, z = 0, runtime = {} }
        local npcPatientBody = makeBody(10.5, 10, 0)
        local playerPatient = makeBody(10.5, 10, 0)
        playerPatient.getUsername = function() return "Rick" end
        playerPatient.getDisplayName = function() return "Rick" end
        playerPatient.isDead = function() return false end

        local activeTask = nil
        local treatablePart = "ForeArm_L"
        local combatFlags = {}

        _G.PNC = {
            Core = { Now = function() return simNow end },
            MedicalCareRepository = {
                STATUS = { CLAIMED = "CLAIMED", TRAVELING = "TRAVELING", AT_PATIENT = "AT_PATIENT", TREATING = "TREATING", WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY" },
            },
            MedicalCareService = {
                TERMINAL = { COMPLETED = true, CANCELLED = true },
                Get = function(id) return (activeTask and activeTask.id == id) and activeTask or nil end,
                SetPhase = function() return true end,
                Complete = function() if activeTask then activeTask.status = "COMPLETED" end return true end,
                Cancel = function() if activeTask then activeTask.status = "CANCELLED" end return true end,
                Requeue = function(_, reason, delayMs) cancelledTasks[#cancelledTasks + 1] = { reason = reason, delayMs = delayMs } return true end,
                MarkProgress = function() end,
            },
            Registry = {
                Get = function(id)
                    if id == medic.id then return medic end
                    if id == npcPatient.id then return npcPatient end
                    return nil
                end,
                GetLiveZombie = function(id)
                    if id == medic.id then return medicBody end
                    if id == npcPatient.id then return npcPatientBody end
                    return nil
                end,
            },
            BehaviorCommon = {
                HaltMovement = function(rec, _, reason)
                    haltedActors[#haltedActors + 1] = { id = rec and rec.id, reason = reason }
                end,
            },
            Animation = {
                PlayBump = function() end,
                MaintainBump = function() end,
                FinishBump = function() finishedBumps = finishedBumps + 1 end,
            },
            Treatment = {
                GetNPCBandagePlan = function() return { requiresItem = false } end,
                GetNPCBandageDuration = function() return 4000 end,
                TryNPCMedicalTreatment = function() return true end,
            },
            Tasking = {
                Commands = {
                    Complete = function(lid, reason) completedLeases[#completedLeases + 1] = { lid = lid, reason = reason } return true end,
                    CancelForNPC = function(_, reason) cancelledTasks[#cancelledTasks + 1] = reason return true end,
                },
            },
            ConvoEngine = {
                SpeechTransport = {
                    ResolveLine = function(_, spec) return tostring(spec.role) .. "|" .. tostring(spec.tokens["listener.name"]), { poolID = spec.poolID } end,
                    Deliver = function(_, _, opts) spoken[#spoken + 1] = opts.text return true end,
                },
            },
        }

        PNC.MedicalCareExecutor = {
            Internal = {
                Patient = function(task) return task.patientKind == "player" and playerPatient or npcPatient end,
                CurrentPart = function() return treatablePart, treatablePart and { partId = treatablePart } or nil end,
                Treatable = function() return treatablePart and { { partId = treatablePart } } or {} end,
                ResolveLootPosition = function() return "High" end,
                ResolveLootBump = function() return "LootHigh" end,
                Position = function(_, body) return body:getX(), body:getY(), body:getZ() end,
                InTreatmentRange = function(_, aBody, _, pBody)
                    local dx, dy = aBody:getX() - pBody:getX(), aBody:getY() - pBody:getY()
                    return (dx * dx + dy * dy) <= 9
                end,
                Face = function() end,
                combatActive = function(rec) return combatFlags[rec and rec.id] == true end,
            },
        }

        require "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Speech"
        require "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Actions"
        require "PNC/Core/Health/PNC_Treatment/PNC_Treatment_Snapshot"
        local Exec = PNC.MedicalCareExecutor
        local lease = { leaseId = "lease_1", npcId = medic.id, sourceRef = "task_1" }

        -- 1) NPC-to-NPC treatment holds patient still, and wound resolving mid-treatment cleans up medic pose!
        activeTask = { id = "task_1", patientId = npcPatient.id, patientKind = "npc", status = "CLAIMED" }
        treatablePart = "ForeArm_L"
        local ok1 = Exec.Tick(lease)
        T.equal(ok1, true, "medic starts treating NPC patient")
        T.equal(medicBody.vars.LootPosition, "High", "medic sets LootPosition while treating")
        T.equal(npcPatient.runtime.receivingMedicalCareBy, medic.id, "NPC patient is held still during treatment")

        -- Wound resolves externally while medic is mid-treatment -> must NOT leave medic stuck!
        treatablePart = nil
        finishedBumps = 0
        local ok2 = Exec.Tick(lease)
        T.equal(ok2, true, "wound resolved mid-treatment completes cleanly")
        T.truthy(finishedBumps >= 1, "Animation.FinishBump called on wound resolved mid-treatment")
        T.equal(medicBody.vars.LootPosition, "", "LootPosition cleared so medic is not stuck in raised-arms pose")
        T.equal(medic.runtime.medicalCare, nil, "medic medicalCare runtime cleared")
        T.equal(npcPatient.runtime.receivingMedicalCareBy, nil, "patient hold released")

        -- 2) Hostile interruption on patient aborts treatment, clears pose, and speaks hostile_interrupted
        activeTask = { id = "task_1", patientId = npcPatient.id, patientKind = "npc", status = "CLAIMED" }
        treatablePart = "ForeArm_L"
        spoken = {}
        finishedBumps = 0
        Exec.Tick(lease) -- starts treating
        combatFlags[npcPatient.id] = true
        local okHostile, reasonHostile = Exec.Tick(lease)
        T.equal(okHostile, false, "hostile threat on patient interrupts treatment")
        T.equal(reasonHostile, "combat_active", "interrupt reason is combat_active")
        T.truthy(finishedBumps >= 1, "Animation.FinishBump called on hostile interruption")
        T.equal(medicBody.vars.LootPosition, "", "LootPosition cleared on hostile interruption")
        T.truthy(#spoken >= 1 and string.find(spoken[#spoken], "hostile_interrupted", 1, true) ~= nil, "medic calls out hostile_interrupted")
        combatFlags[npcPatient.id] = false

        -- 3) Player target: stops player's timed action on start, and if player moves away -> cancels + says stop moving!
        activeTask = { id = "task_1", patientId = "player:Rick", patientKind = "player", status = "CLAIMED" }
        playerPatient.x, playerPatient.y = 10.5, 10
        clearedPlayerActions = 0
        spoken = {}
        finishedBumps = 0
        Exec.Tick(lease) -- starts treating player
        T.equal(clearedPlayerActions, 1, "player's current timed action is stopped when medic begins bandaging")

        -- Player walks 3 tiles away mid-bandage
        playerPatient.x = 13.5
        local okMoved, reasonMoved = Exec.Tick(lease)
        T.equal(okMoved, false, "treatment cancels when player moves away")
        T.equal(reasonMoved, "patient_moved_away", "cancel reason is patient_moved_away")
        T.truthy(finishedBumps >= 1, "Animation.FinishBump called when patient moves away")
        T.equal(medicBody.vars.LootPosition, "", "LootPosition cleared when patient moves away")
        T.truthy(#spoken >= 1 and string.find(spoken[#spoken], "patient_moved_away|Rick", 1, true) ~= nil,
            "medic tells player to stop moving via Dialogue")

        -- Verify requeue retry backoff on combat_active and patient_moved_away
        local sawCombatBackoff, sawMoveBackoff = false, false
        for _, entry in ipairs(cancelledTasks) do
            if type(entry) == "table" then
                if entry.reason == "combat_active" and (tonumber(entry.delayMs) or 0) >= 3000 then sawCombatBackoff = true end
                if entry.reason == "patient_moved_away" and (tonumber(entry.delayMs) or 0) >= 4000 then sawMoveBackoff = true end
            end
        end
        T.equal(sawCombatBackoff, true, "combat_active requeue applies retry backoff")
        T.equal(sawMoveBackoff, true, "patient_moved_away requeue applies retry backoff")

        -- 4) Snapshot preserves patientKind and TickOwnership holds patient still (while still yielding to ThreatGuard)
        activeTask = { id = "task_1", patientId = "player:Rick", patientKind = "player", status = "CLAIMED" }
        playerPatient.x, playerPatient.y = 10.5, 10
        Exec.Tick(lease)
        local snap = PNC.Treatment.BuildMedicalCareSnapshot(medic)
        T.truthy(snap ~= nil and snap.patientKind == "player", "BuildMedicalCareSnapshot includes patientKind")
        Exec.Cancel(lease, "test_cleanup")

        local selfTreatCalled = false
        local threatActive = false
        PNC.BehaviorSystem = {
            Internal = {
                TickOwnership = {
                    ThreatGuard = { Tick = function() return threatActive end },
                    Treatment = { Tick = function() selfTreatCalled = true return true end },
                    choreographyOwnsBehavior = function() return false end,
                },
            },
        }
        require "PNC/Core/Behaviors/PNC_BehaviorSystem_Tick_Ownership"
        local Ownership = PNC.BehaviorSystem.Internal.TickOwnership

        activeTask = { id = "task_1", patientId = npcPatient.id, patientKind = "npc", status = "CLAIMED" }
        treatablePart = "ForeArm_L"
        Exec.Tick(lease) -- medic begins treating npcPatient

        -- Patient ownership tick must hold patient still and block self-treatment
        selfTreatCalled = false
        threatActive = false
        T.equal(Ownership.Run(npcPatient, npcPatientBody, simNow), true, "TickOwnership holds NPC patient still while receiving medical care")
        T.equal(selfTreatCalled, false, "patient hold prevents concurrent self-treatment")

        -- Hostile threat preempts patient hold immediately
        threatActive = true
        T.equal(Ownership.Run(npcPatient, npcPatientBody, simNow), true, "ThreatGuard preempts patient hold")
        threatActive = false

        -- Expired hold auto-clears and falls through
        T.equal(Ownership.Run(npcPatient, npcPatientBody, simNow + 60000), true, "expired hold clears and allows normal Treatment.Tick")
        T.equal(npcPatient.runtime.receivingMedicalCareBy, nil, "expired patient hold self-clears")
        T.equal(selfTreatCalled, true, "normal behavior resumes after hold expires")

        print("pnc_medical_care_interrupt_and_cleanup_smoke: OK")
    end)

    T.test("medical_care_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        PNC = {
            ClientPresenceSync = { Internal = {} },
            Animation = {
                PlayBump = function() end,
                MaintainBump = function() end,
                FinishBump = function() end,
            },
        }

        T.load("ProjectHoomans", "client",
            "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Treatment.lua")

        local internal = PNC.ClientPresenceSync.Internal
        local presentation = internal.GetTreatmentPresentation({
            medicalCareState = {
                phase = "treating",
                taskId = "medical:1",
                patientId = "patient",
                partId = "Head",
                bump = "LootHigh",
                lootPosition = "High",
                startedAt = 100,
                finishAt = 200,
            },
        })
        T.truthy(presentation, "medical care has a client presentation")
        T.equal(presentation.source, "medical", "medical care is not self-treatment")
        T.equal(presentation.anim, "LootHigh",
            "medical care uses the player-to-NPC bedside bump")
        T.equal(presentation.lootPosition, "High",
            "medical care preserves the patient body-part pose")
    end)

    T.test("medical_care_repository", function()
        -- uses shared kernel T
        local repositoryPath = T.path(
            "ProjectHoomans",
            "server",
            "PNC/Medical/PNC_MedicalCareRepository.lua"
        )
        local servicePath = T.path(
            "ProjectHoomans",
            "server",
            "PNC/Medical/PNC_MedicalCareService.lua"
        )

        local now = 500
        local globalData = {}
        local eventNPCIDs = {}

        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, entry in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(entry, seen)
            end
            return output
        end

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }
        PNC = {
            Core = {
                Now = function() return now end,
                DeepCopy = deepCopy,
            },
            Tasking = { Events = {
                Emit = function(_, details)
                    eventNPCIDs[#eventNPCIDs + 1] = details and details.npcId
                end,
            } },
            Registry = {
                ForEach = function(callback)
                    callback({ id = "doctor-1", alive = true })
                end,
            },
            MedicalCareExecutor = {
                Internal = {
                    IsDoctor = function(record)
                        return record and record.id == "doctor-1"
                    end,
                },
            },
        }

        local repository = T.load(repositoryPath)
        local service = T.load(servicePath)

        local first, reason = service.CreateRequest({
            patientKind = "npc",
            patientId = "patient-1",
            factionId = "faction-1",
            communityId = "camp-1",
            woundParts = { "ForeArm_L" },
            incapacitated = true,
        })
        T.truthy(first, "medical request created")
        T.equal(reason, "created", "medical request creation reason")
        T.equal(first.operation, "MEDICAL_CARE", "medical operation")
        T.equal(first.status, "QUEUED", "medical request starts queued")
        T.equal(first.phase, "WAITING_FOR_DOCTOR", "medical request phase")
        T.equal(first.priority, 100, "incapacitated request priority")
        T.equal(first.woundParts[1], "ForeArm_L", "wound part persisted in request")
        local wokeDoctor = false
        for _, npcId in ipairs(eventNPCIDs) do
            if npcId == "doctor-1" then wokeDoctor = true end
        end
        T.truthy(wokeDoctor, "new patient request wakes medical-capable doctors")

        now = 550
        local coalesced, coalesceReason = service.CreateRequest({
            patientKind = "npc",
            patientId = "patient-1",
            woundParts = { "Hand_L" },
            severity = 80,
        })
        T.equal(coalesceReason, "coalesced", "duplicate request coalesced")
        T.equal(coalesced.id, first.id, "coalescing retained request ID")
        T.equal(#coalesced.woundParts, 2,
            "coalescing retained both wounds in one care episode")
        T.equal(coalesced.priority, 100, "coalescing retained emergency priority")

        local claimed = service.SetPhase(first.id, "CLAIMED", { actorId = "doctor-1" })
        T.truthy(claimed, "medical request claimed")
        T.equal(service.Get(first.id).actorId, "doctor-1",
            "doctor claim persisted")

        T.truthy(repository.Save(), "medical request saved")
        repository.Loaded = false
        repository.Load(true)
        local recovered = service.Get(first.id)
        T.equal(recovered.status, "WAITING_FOR_DOCTOR",
            "active medical claim recovered after reload")
        T.equal(recovered.actorId, nil,
            "runtime doctor claim was not persisted")
        T.equal(recovered.blockedReason, "RECOVERED_AFTER_LOAD",
            "medical reload explains claim recovery")

        local cancelled = service.Cancel(first.id, "operator_cancelled")
        T.truthy(cancelled, "medical request cancelled")
        T.equal(service.Get(first.id).status, "CANCELLED",
            "medical request terminal cancellation")
        T.falsy(service.Requeue(first.id),
            "terminal medical request cannot be silently requeued")
    end)

    T.test("medical_treatment_conflict", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local now = 1000
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }
        getWorld = function()
            return { getGameMode = function() return "Sandbox" end }
        end
        ZombieIdleState = { instance = function() return "idle_state" end }

        local finishBumpCalls = {}
        local cancelledNPCs = {}
        local requeuedTasks = {}

        local records = {}
        local bodies = {}

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return true end,
                LogWarn = function() end,
                DeepCopy = function(v) return v end,
            },
            Const = {
                BANDAGE_RANGE = 3,
                TACTICAL_CLASS_COLONIST = "colonist",
                TACTICAL_CLASS_HOSTILE = "hostile",
                PRESENCE_LIVE = "LIVE",
            },
            Types = {
                IsColonist = function() return true end,
            },
            WorkPolicy = {
                IsEnabled = function() return true end,
                GetPriority = function() return 5 end,
            },
            Registry = {
                Get = function(id) return records[tostring(id)] end,
                GetLiveZombie = function(id) return bodies[tostring(id)] end,
                FindRecordByZombie = function(z) return z and z._record or nil end,
            },
            BehaviorCommon = {
                HaltMovement = function() end,
                MoveRecord = function() return true, "moving" end,
                ClearCombatTarget = function() end,
            },
            NPCWounds = {
                GetTreatableWounds = function(rec)
                    return rec and rec._wounds or {}
                end,
                FindTreatableWound = function(rec)
                    local w = rec and rec._wounds and rec._wounds[1]
                    return w and w.partId or nil
                end,
            },
            Treatment = {
                GetNPCBandagePlan = function()
                    return { fullType = "Base.Bandage", displayName = "Bandage", requiresItem = true }
                end,
                GetNPCBandageDuration = function() return 3000 end,
                HasNPCBandage = function() return true end,
                RequiresNPCMedicalItem = function() return true end,
                TryNPCMedicalTreatment = function() return true, "bandaged" end,
            },
            MedicalCareRepository = {
                STATUS = {
                    QUEUED = "QUEUED",
                    CLAIMED = "CLAIMED",
                    TRAVELING = "TRAVELING",
                    AT_PATIENT = "AT_PATIENT",
                    TREATING = "TREATING",
                    WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
                    COMPLETED = "COMPLETED",
                    CANCELLED = "CANCELLED",
                },
                TERMINAL = { COMPLETED = true, CANCELLED = true },
            },
            MedicalCareService = {
                STATUS = {
                    QUEUED = "QUEUED",
                    CLAIMED = "CLAIMED",
                    TRAVELING = "TRAVELING",
                    AT_PATIENT = "AT_PATIENT",
                    TREATING = "TREATING",
                    WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
                    COMPLETED = "COMPLETED",
                    CANCELLED = "CANCELLED",
                },
                TERMINAL = { COMPLETED = true, CANCELLED = true },
                Get = function(id) return PNC._tasks and PNC._tasks[id] or nil end,
                SetPhase = function() return true end,
                MarkProgress = function() return true end,
                Complete = function() return true end,
                Cancel = function() return true end,
                Requeue = function(id, reason)
                    requeuedTasks[#requeuedTasks + 1] = { id = id, reason = reason }
                    return true
                end,
            },
            Tasking = {
                Commands = {
                    CancelForNPC = function(npcId, reason)
                        cancelledNPCs[#cancelledNPCs + 1] = { npcId = npcId, reason = reason }
                        return true
                    end,
                },
            },
            MedicalCareExecutor = { Internal = {} },
        }

        T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Visuals/PNC_Animation.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Treatment.lua")
        T.load("ProjectHoomans", "server", "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Core.lua")
        T.load("ProjectHoomans", "server", "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Actions.lua")

        local origFinishBump = PNC.Animation.FinishBump
        PNC.Animation.FinishBump = function(z, force, owner)
            finishBumpCalls[#finishBumpCalls + 1] = z
            return origFinishBump(z, force, owner)
        end

        local function makeBody(rec)
            local s = {
                modData = { PNC_UUID = rec.id },
                vars = {},
                bumpType = "",
                bumpDone = false,
                useless = true,
                actionState = "idle",
                legacyState = "idle_state",
                x = 10,
                y = 10,
                z = 0,
            }
            local b = {
                _s = s,
                _record = rec,
                getX = function() return s.x end,
                getY = function() return s.y end,
                getZ = function() return s.z end,
                getModData = function() return s.modData end,
                getActionStateName = function() return s.actionState end,
                getBumpType = function() return s.bumpType end,
                setBumpType = function(_, v) s.bumpType = tostring(v or "") end,
                setBumpDone = function(_, v) s.bumpDone = v == true end,
                setBumpFall = function() end,
                setVariable = function(_, k, v) s.vars[k] = v end,
                getVariableString = function(_, k) return tostring(s.vars[k] or "") end,
                clearVariable = function(_, k) s.vars[k] = nil end,
                reportEvent = function() end,
                changeState = function(_, st) s.legacyState = st end,
                setRunning = function() end,
                setMoving = function() end,
                setSneaking = function() end,
                setWalkType = function() end,
                setSpeedMod = function() end,
                setAnimatingBackwards = function() end,
                setUseless = function(_, v) s.useless = v == true end,
                isUseless = function() return s.useless end,
                setTarget = function() end,
                setTargetSeenTime = function() end,
                setEatBodyTarget = function() end,
                setThumpTarget = function() end,
                clearAggroList = function() end,
                setAttackedBy = function() end,
                setNoTeeth = function() end,
                setZombiesDontAttack = function() end,
                setReanimatedForGrappleOnly = function() end,
                faceThisObject = function() end,
            }
            function b:stepActionContext()
                if s.actionState == "bumped"
                    and s.useless == false
                    and s.vars.BumpAnimFinished == true
                then
                    s.actionState = "idle"
                    s.vars.BumpAnimFinished = nil
                end
                if s.actionState == "idle" and s.bumpType ~= "" then
                    s.actionState = "bumped"
                end
            end
            return b
        end

        local rory = {
            id = "npcRory",
            alive = true,
            presenceState = "LIVE",
            x = 10, y = 10, z = 0,
            _wounds = { { partId = "ForeArm_L" } },
            runtime = {
                selfTreatment = { phase = "bandaging", partId = "ForeArm_L", startedAt = 1000, finishAt = 4000 },
            },
        }
        local jarrod = {
            id = "npcJarrod",
            alive = true,
            presenceState = "LIVE",
            x = 10, y = 10, z = 0,
            runtime = {},
        }
        local meghan = {
            id = "npcMeghan",
            alive = true,
            presenceState = "LIVE",
            x = 10, y = 10, z = 0,
            runtime = {},
        }
        records.npcRory = rory
        records.npcJarrod = jarrod
        records.npcMeghan = meghan
        bodies.npcRory = makeBody(rory)
        bodies.npcJarrod = makeBody(jarrod)
        bodies.npcMeghan = makeBody(meghan)

        local task = {
            id = "med-1",
            patientKind = "npc",
            patientId = "npcRory",
            status = "TRAVELING",
            policy = { requireItem = true },
        }
        PNC._tasks = { ["med-1"] = task }

        -- 1. CanTreat rejects when patient is already self-bandaging.
        local ok, reason = PNC.MedicalCareExecutor.Internal.CanTreat(jarrod, task)
        T.equal(ok, false, "doctor must not treat an NPC already self-bandaging")
        T.equal(reason, "patient_self_bandaging", "rejection reason identifies self-bandaging")

        -- 2. In-flight doctor arriving while patient is self-bandaging yields & cancels cleanly.
        local ticked, tickReason = PNC.MedicalCareExecutor.Tick({
            leaseId = "lease-1",
            npcId = "npcJarrod",
            sourceRef = "med-1",
        })
        T.equal(ticked, false, "arriving medic yields when patient is already self-bandaging")
        T.equal(tickReason, "patient_self_bandaging", "tick cancellation reason")
        T.equal(cancelledNPCs[#cancelledNPCs].reason, "PATIENT_ALREADY_TREATING",
            "tasking lease cancelled cleanly")

        -- 3. Multi-medic conflict: if Jarrod is actively treating Rory, Meghan is rejected.
        rory.runtime.selfTreatment.phase = "idle"
        jarrod.runtime.medicalCare = { phase = "treating", patientId = "npcRory", finishAt = 5000 }
        rory.runtime.receivingMedicalCareBy = "npcJarrod"
        rory.runtime.receivingMedicalCareUntil = 5000
        local ok2, reason2 = PNC.MedicalCareExecutor.Internal.CanTreat(meghan, task)
        T.equal(ok2, false, "second medic cannot treat a patient already being treated")
        T.equal(reason2, "patient_treated_by_other_medic", "multi-medic rejection reason")

        -- 4. Self-treatment yields and finishes bump if a doctor is already actively treating the NPC.
        rory.runtime.selfTreatment = { phase = "bandaging", partId = "ForeArm_L", startedAt = 1000, finishAt = 4000 }
        local beforeFinish = #finishBumpCalls
        local selfTicked = PNC.BehaviorTreatment.Tick(rory, bodies.npcRory, 2000)
        T.equal(selfTicked, false, "self-treatment yields while receiving medical care")
        T.equal(rory.runtime.selfTreatment.phase, "idle", "self-treatment phase cleared on yield")
        T.equal(#finishBumpCalls, beforeFinish + 1, "self-treatment FinishBump called on yield")

        -- 5. Pending bump release keeps ActionContext useful even under stationary presentation (LivingRoom)
        --    and EnforceManagedSafety pumps the release to completion.
        local origStationary = PNC.LiveBodyControl.ResolveStationaryPresentation
        PNC.LiveBodyControl.ResolveStationaryPresentation = function()
            return "seat", "living_room"
        end
        local jBody = makeBody(jarrod)
        bodies.npcJarrod = jBody
        jBody._s.actionState = "bumped"
        jBody._s.bumpType = "PNC_Loot"
        jBody._s.modData.PNC_BumpActionLease = true
        jBody._s.modData.PNC_BumpActionLeaseUntil = 1500
        jBody._s.modData.PNC_BumpKeepUseless = true
        now = 2000
        -- Expired lease in ShouldKeepEngineMovementActive hands off to FinishBump and returns true.
        T.equal(PNC.LiveBodyControl.ShouldKeepEngineMovementActive(jarrod, jBody), true,
            "expired bump lease hands off to FinishBump and keeps body useful")
        T.equal(jBody._s.modData.PNC_BumpReleasePending, true, "release armed from Maintenance")
        T.equal(jBody._s.bumpType, "", "FinishBump immediately clears BumpType to prevent re-entry")
        T.equal(jBody._s.modData.PNC_BumpKeepUseless, false, "FinishBump clears KeepUseless")

        -- EnforceManagedSafety keeps body useful and pumps release while stationary presentation is active.
        PNC.LiveBodyControl.EnforceManagedSafety(jBody, "zombie_update", true)
        T.equal(jBody._s.useless, false, "body stays useful during bump release despite LivingRoom lock")
        jBody:stepActionContext()
        T.equal(jBody._s.actionState, "idle", "ActionContext transitions from bumped to idle")
        now = 2100
        PNC.LiveBodyControl.EnforceManagedSafety(jBody, "zombie_update", true)
        T.equal(jBody._s.modData.PNC_BumpReleasePending, nil, "EnforceManagedSafety completes bump release")
        PNC.LiveBodyControl.ResolveStationaryPresentation = origStationary
    end)

    T.test("medical_treatment_policy", function()
        -- uses shared kernel T
        local treatmentPath = T.path(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Health/PNC_Treatment.lua"
        )

        local now = 1000
        local consumed = 0
        local xpActor
        local applied = {}
        local treatmentDebugMessages = {}

        local function deepCopy(value, seen)
            if type(value) ~= "table" then return value end
            seen = seen or {}
            if seen[value] then return seen[value] end
            local output = {}
            seen[value] = output
            for key, entry in pairs(value) do
                output[deepCopy(key, seen)] = deepCopy(entry, seen)
            end
            return output
        end

        PNC = {
            Const = {
                BANDAGE_TYPE = "Base.Bandage",
                BANDAGE_TYPES = { "Base.Bandage" },
                ABSTRACT_MEDICAL_TREATMENT_TYPE = "PNC.AbstractMedical",
                ABSTRACT_MEDICAL_TREATMENT_NAME = "Abstract medical treatment",
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                DeepCopy = deepCopy,
                IsRecordDebugEnabled = function(record)
                    return record and record.runtime
                        and record.runtime.debug == true
                end,
                LogRecordDebug = function(_, message)
                    treatmentDebugMessages[#treatmentDebugMessages + 1] = message
                end,
            },
            Types = {
                IsColonist = function(record)
                    return record and record.tacticalClass == "colonist"
                end,
            },
            Inventory = {
                EnsureRecordInventory = function(record)
                    return record.inventory
                end,
            },
            Skills = {
                GetLevel = function() return 4 end,
                AddXP = function(record)
                    xpActor = record
                end,
            },
            Registry = {},
            NPCWounds = {
                Bandage = function(record, partId, _, options)
                    applied[#applied + 1] = {
                        actorTarget = record.id,
                        partId = partId,
                        bandageType = options.bandageType,
                        firstAidLevel = options.firstAidLevel,
                    }
                    return true, "bandaged"
                end,
            },
            SupplyInventory = {
                Consume = function(record, itemID)
                    local item = record.inventory.items[itemID]
                    if not item then return false end
                    local before = item.stack
                    item.stack = before - 1
                    consumed = consumed + 1
                    return true, nil, {
                        undo = function()
                            item.stack = before
                            consumed = consumed - 1
                            return true
                        end,
                    }
                end,
            },
        }

        T.load(treatmentPath)

        local colonist = {
            id = "colonist-doctor",
            tacticalClass = "colonist",
            alive = true,
            inventory = { items = {
                bandage = { id = "bandage", type = "Base.Bandage", stack = 1 },
            } },
            runtime = { debug = true },
        }
        local neutralDoctor = {
            id = "neutral-doctor",
            tacticalClass = "neutral",
            alive = true,
            inventory = { items = {} },
            runtime = {},
        }
        local abstract = {
            id = "abstract-doctor",
            tacticalClass = "hostile",
            alive = true,
            inventory = { items = {} },
            runtime = {},
        }
        local patient = {
            id = "patient",
            tacticalClass = "colonist",
            alive = true,
            inventory = { items = {} },
            runtime = {},
        }

        T.truthy(PNC.Treatment.RequiresNPCMedicalItem(colonist),
            "colonist medical care requires a real item")
        T.truthy(PNC.Treatment.RequiresNPCMedicalItem(neutralDoctor),
            "neutral NPCs now require a real medical item (no unlimited bandages)")
        T.falsy(PNC.Treatment.RequiresNPCMedicalItem(abstract),
            "hostile abstract medical care does not require an item")
        T.falsy(PNC.Treatment.RequiresNPCMedicalItem(neutralDoctor, { allowAbstract = true }),
            "explicit allowAbstract option permits abstract medical mode")
        T.equal(PNC.Treatment.GetNPCBandagePlan(abstract).mode,
            "abstract", "abstract treatment plan mode")

        local before = consumed
        T.equal(PNC.Treatment.TryNPCBandage(colonist, "ForeArm_L"), true,
            "colonist self-treatment")
        T.equal(consumed, before + 1,
            "colonist treatment consumed one actual bandage")
        T.equal(colonist.inventory.items.bandage.stack, 0,
            "colonist bandage stack decremented")
        T.equal(applied[1].bandageType, "Base.Bandage",
            "colonist wound retains actual bandage type")
        T.contains(treatmentDebugMessages[1],
            "health.treatment event=apply_bandage route=npc_self")
        T.contains(treatmentDebugMessages[2],
            "health.treatment event=complete route=npc_self")
        T.contains(treatmentDebugMessages[2],
            "status=applied reason=bandaged")

        local neutralApplied, neutralReason = PNC.Treatment.TryNPCBandage(neutralDoctor, "Hand_L")
        T.falsy(neutralApplied, "neutral NPC with 0 bandages cannot use unlimited abstract bandages")
        T.equal(neutralReason, "missing_bandage", "neutral empty inventory rejects with missing_bandage")

        before = consumed
        T.equal(PNC.Treatment.TryNPCBandage(abstract, "Hand_L"), true,
            "abstract self-treatment")
        T.equal(consumed, before,
            "abstract treatment consumed no item")
        T.equal(applied[2].bandageType, "PNC.AbstractMedical",
            "abstract wound records non-inventory treatment")

        colonist.inventory.items.bandage.stack = 1
        before = consumed
        patient.runtime.debug = true
        T.equal(PNC.Treatment.TryNPCMedicalTreatment(
            colonist, patient, "UpperArm_L"), true,
            "colonist doctor treats another NPC")
        T.equal(consumed, before + 1,
            "colonist doctor consumed its own bandage")
        T.equal(xpActor, colonist,
            "First Aid XP belongs to the doctor")
        T.equal(applied[3].actorTarget, "patient",
            "doctor treatment applied to the patient")
        T.contains(treatmentDebugMessages[#treatmentDebugMessages],
            "health.treatment event=complete route=npc_assist")
        T.contains(treatmentDebugMessages[#treatmentDebugMessages],
            "actor=colonist-doctor target=patient")

        before = consumed
        T.equal(PNC.Treatment.TryNPCMedicalTreatment(
            abstract, patient, "UpperArm_R"), true,
            "abstract doctor treats a colonist patient")
        T.equal(consumed, before,
            "abstract doctor did not consume the patient's item")
        T.equal(applied[4].bandageType, "PNC.AbstractMedical",
            "abstract doctor treatment remains item-free")

        local travelingSnapshot = PNC.Treatment.BuildMedicalCareSnapshot({
            runtime = {
                medicalCare = {
                    phase = "traveling",
                    taskId = "medical:travel",
                    patientId = "patient",
                },
            },
        })
        T.equal(travelingSnapshot.phase, "traveling",
            "medical-care snapshot exposes the traveling phase")
        T.equal(travelingSnapshot.patientId, "patient",
            "medical-care snapshot keeps its patient target")

        local appliedCount = #applied
        PNC.Core.IsAuthority = function() return false end
        local rejectedBandage, rejectedBandageReason = PNC.Treatment.ApplyBandage(
            patient, "ForeArm_R", {})
        T.equal(rejectedBandage, false,
            "direct bandage application rejects a non-authoritative caller")
        T.equal(rejectedBandageReason, "not_authority",
            "direct bandage rejection has an explicit reason")
        T.equal(#applied, appliedCount,
            "non-authoritative bandage does not mutate wound state")
        T.contains(treatmentDebugMessages[#treatmentDebugMessages],
            "route=direct")
        T.contains(treatmentDebugMessages[#treatmentDebugMessages],
            "status=rejected reason=not_authority")

        PNC.Treatment.Internal.LogDebug(
            patient,
            "complete\n" .. string.rep("e", 100),
            "player",
            "rejected",
            "bad\nreason",
            { unsafe = true },
            "patient",
            "UpperArm_L",
            "Base.Bandage",
            "policy",
            4
        )
        local boundedMessage = treatmentDebugMessages[#treatmentDebugMessages]
        T.contains(boundedMessage, "actor=unsupported")
        T.contains(boundedMessage, "reason=bad reason")
        T.truthy(not string.find(boundedMessage, "\n", 1, true),
            "treatment diagnostics strip control characters")
        T.truthy(#boundedMessage < 700,
            "treatment diagnostic fields are length bounded")

        do
            PNC.Core.IsAuthority = function() return true end
            local consumedKinds = {}
            local original = PNC.SupplyInventory.Consume
            PNC.SupplyInventory.Consume = function(actor, itemID, request)
                consumedKinds[#consumedKinds + 1] = request.treatment
                return original(actor, itemID, request)
            end
            local actor = {
                id = "fracture-patient", alive = true,
                health = { body = { wounds = { ForeArm_L = { type = "fracture" } } } },
                inventory = { items = {
                    stick = { id = "stick", type = "Base.WoodenStick2", stack = 1 },
                    rag = { id = "rag", type = "Base.RippedSheets", stack = 1 },
                } },
            }
            PNC.NPCWounds.Splint = function(_, part, _, options)
                T.equal(part, "ForeArm_L")
                T.equal(options.splintItem, "Base.WoodenStick2")
                T.equal(options.firstAidLevel, 4)
                return true, "splinted"
            end
            T.truthy(PNC.Treatment.TryNPCSplint(actor, "ForeArm_L"))
            T.equal(actor.inventory.items.stick.stack, 0)
            T.equal(actor.inventory.items.rag.stack, 0)
            T.equal(consumedKinds[1], "SPLINT")
            T.equal(consumedKinds[2], "SPLINT")
            PNC.SupplyInventory.Consume = original
        end

        do
            local received, broadcasts = {}, {}
            local position = 20
            patient.x, patient.y, patient.z = 0, 0, 0
            PNC.Registry.Get = function(id) return id == patient.id and patient or nil end
            PNC.Registry.GetLiveZombie = function() return nil end
            PNC.Core.DistanceSq = function(x1, y1, x2, y2)
                return (x1 - x2) ^ 2 + (y1 - y2) ^ 2
            end
            PNC.Network = { BroadcastRecord = function(_, event) broadcasts[#broadcasts + 1] = event end }
            local hasSplint = true
            PNC.NPCWounds.RemoveSplint = function(target, part)
                T.equal(target, patient)
                T.equal(part, "ForeArm_L")
                if not hasSplint then return false, "not_splinted" end
                hasSplint = false
                return true, "splint_removed", "Base.WoodenStick2", "Base.RippedSheets"
            end
            local inventory = { AddItem = function(_, fullType) received[#received + 1] = fullType end }
            local player = {
                getX = function() return position end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                getInventory = function() return inventory end,
            }
            local permitted, reason = PNC.Treatment.TryBandage(player, patient.id, "ForeArm_L", { removeSplint = true })
            T.falsy(permitted)
            T.equal(reason, "too_far")
            T.equal(#received, 0)
            position = 1
            T.truthy(PNC.Treatment.TryBandage(player, patient.id, "ForeArm_L", { removeSplint = true }))
            T.equal(received[1], "Base.WoodenStick2")
            T.equal(received[2], "Base.RippedSheets")
            T.equal(broadcasts[1], "splint_removed")
            T.falsy(PNC.Treatment.TryBandage(player, patient.id, "ForeArm_L", { removeSplint = true }))
            T.equal(#received, 2)
            T.equal(#broadcasts, 1)
        end
    end)

    T.test("needs_debug_unit_normalization", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        local lastValue
        local owner = { id = "npc-1" }
        PNC = {
            NeedsDebug = {
                Internal = { Copy = function(value) return value end },
                BuildSnapshot = function(_, _, action) return action end,
            },
            Registry = {
                Get = function(id) return id == owner.id and owner or nil end,
            },
            IndividualNeeds = {
                Set = function(_, _, value) lastValue = value; return value end,
                Modify = function(_, _, value) lastValue = value; return value end,
            },
        }

        T.load("ProjectHoomans", "server",
            "PNC/Needs/NeedsDebug/PNC_NeedsDebug_Actions.lua")

        PNC.NeedsDebug.PerformAction({
            target = "individual", ownerID = owner.id,
            operation = "set", needType = "hunger", value = 25,
        })
        T.equal(lastValue, 0.25, "legacy percentage set value is normalized")

        PNC.NeedsDebug.PerformAction({
            target = "individual", ownerID = owner.id,
            operation = "modify", needType = "thirst", amount = -10,
        })
        T.equal(lastValue, -0.10, "legacy percentage modify value is normalized")

        PNC.NeedsDebug.PerformAction({
            target = "individual", ownerID = owner.id,
            operation = "set", needType = "fatigue", value = 0.5,
        })
        T.equal(lastValue, 0.5, "normalized need values remain unchanged")
    end)
end)

return T.finish("health_medical.health_medical_bravo")
