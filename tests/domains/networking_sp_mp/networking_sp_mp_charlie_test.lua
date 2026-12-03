-- Consolidated ProjectHoomans domain test suite: networking_sp_mp/networking_sp_mp_charlie (12 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("networking_sp_mp.networking_sp_mp_charlie", function()
    T.test("network_scale", function()
        -- uses shared kernel T
        local SHARED_ROOT = T.path("ProjectHoomans", "shared", "")
        T.addPackagePaths()

        local FILE = T.path("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_Network.lua")

        local players = {}
        for i = 1, 16 do
            local x = i <= 8 and 0 or 100
            players[i] = {
                getUsername = function() return "player_" .. tostring(i) end,
                getOnlineID = function() return i end,
                getAccessLevel = function() return "" end,
                getX = function() return x end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
            }
        end

        local sent = {}
        local debugVisibleZombieEntries = {}
        local firstReplicaSequence
        sendServerCommand = function(player, module, command, payload)
            sent[#sent + 1] = { player = player, module = module, command = command, payload = payload }
        end
        isServer = function() return true end

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_ROSTER_SYNC_BEGIN = "RosterSyncBegin",
                CMD_ROSTER_SYNC_CHUNK = "RosterSyncChunk",
                CMD_ROSTER_SYNC_END = "RosterSyncEnd",
                CMD_ROSTER_DELTA = "RosterDelta",
                CMD_SYNC_RECORD = "SyncRecord",
                CMD_REMOVE_RECORD = "RemoveRecord",
                CMD_REMOVE_BODY = "RemoveBody",
                CMD_CHARACTER_PAYLOAD = "CharacterPayload",
                CMD_INVENTORY_DELTA = "InventoryDelta",
                CMD_FIREARM_SHOT = "FirearmShot",
                ROSTER_CHUNK_SIZE = 50,
                ROSTER_DELTA_INTERVAL_MS = 10000,
                INTEREST_REFRESH_MS = 1000,
                INTEREST_ENTER_DISTANCE = 48,
                INTEREST_LEAVE_DISTANCE = 56,
                CHARACTER_DETAIL_DISTANCE = 5,
                PRESENCE_LIVE = "live",
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_CORPSE = "corpse",
                MELEE_RANGE = 1.3,
                RANGED_MIN_STANDOFF = 2.2,
                RANGED_PREFERRED_MIN_DISTANCE = 5,
                RANGED_RANGE = 8.5,
                COMBAT_PRESSURE_RADIUS = 3,
                COMBAT_HORDE_RADIUS = 5.5,
                COMBAT_DEBUG_CONE_RADIUS = 8.5,
                COMBAT_DEBUG_CONE_HALF_ANGLE_DEGREES = 55,
            },
            Core = {
                GenerateID = function(prefix) return prefix .. "_scale_session" end,
                Now = function() return 2000 end,
                IsAuthority = function() return true end,
                Distance = function(x1, y1, x2, y2)
                    local dx = x2 - x1
                    local dy = y2 - y1
                    return math.sqrt(dx * dx + dy * dy)
                end,
                DeepCopy = function(value)
                    if type(value) ~= "table" then return value end
                    local output = {}
                    for key, item in pairs(value) do output[key] = PNC.Core.DeepCopy(item) end
                    return output
                end,
                ForEachPlayer = function(callback)
                    for i = 1, #players do callback(players[i]) end
                end,
            },
            Identity = {
                GetCharacterSummary = function(record)
                    return {
                        displayName = record.name,
                        archetypeID = "Foreman",
                        archetypeLabel = "Foreman",
                        identitySeed = record.identitySeed,
                        isFemale = false,
                        survivor = {},
                    }
                end,
                BuildPortraitSummary = function(record)
                    return {
                        identitySeed = record.identitySeed,
                        isFemale = false,
                        faceOnly = true,
                        appearance = { hairModel = "Short" },
                        equipment = { worn = { Hat = "Base.Hat_HardHat" } },
                    }
                end,
            RollAppearance = function() return {} end,
            },
            Equipment = {
                Describe = function()
                    return {
                        combatModeResolved = "melee",
                        weaponStatus = "ready",
                    }
                end,
                RadioGear = {
                    Describe = function(record)
                        return { equipped = record.radioEquipped == true }
                    end,
                },
                BuildWornVisualSummary = function()
                    return {
                        Shirt = {
                            fullType = "Base.Shirt_FormalWhite",
                            textureChoice = 3,
                        },
                    }
                end,
            },
            Inventory = {
                BuildSummaryPayload = function() return { revision = 0, itemCount = 3 } end,
                BuildFullPayload = function() return { summary = { revision = 0 }, items = {}, containers = {} } end,
                BuildDeltaPayload = function() return nil end,
            },
            Skills = {
                BuildSnapshot = function(record)
                    T.equal(type(record), "table", "skills snapshot received non-record")
                    return {}
                end,
            },
            Stamina = {
                BuildSnapshot = function(record)
                    T.equal(type(record), "table", "stamina snapshot received non-record")
                    return { current = 100, max = 100, state = "fresh" }
                end,
            },
            Sandbox = {
                CanZombieTargetRecord = function(record)
                    return record.zombieTargetable ~= false
                end,
            },
            Registry = {
                Get = function(id)
                    if id == "npc_near" then
                        return { id = id, name = "Nearby" }
                    end
                    return nil
                end,
            },
            Perception = {
                GetZombieFrame = function()
                    return { entries = debugVisibleZombieEntries }
                end,
                GetVisibleZombieEntries = function()
                    return debugVisibleZombieEntries
                end,
            },
            MotionHints = {},
            Health = { CanRevive = function() return false end },
            NPCWounds = {
                BuildSnapshot = function(record)
                    return record.health and record.health.body or { wounds = {} }
                end,
            },
            NeedsRepository = {
                Get = function(record)
                    return record and record.needsState or nil
                end,
            },
            Travel = {
                Model = {
                    BuildSummary = function(journey, includeRoute)
                        if not journey then return nil end
                        return {
                            journeyId = journey.journeyId,
                            state = journey.state,
                            revision = journey.revision,
                            route = includeRoute ~= false and {
                                points = PNC.Core.DeepCopy(journey.route.points),
                            } or nil,
                        }
                    end,
                },
            },
            MapPresentation = {
                BuildSummary = function(value)
                    return PNC.Core.DeepCopy(value or {
                        visibility = "all",
                        knownBy = {},
                        revision = 0,
                    })
                end,
            },
            Factions = {
                Get = function(id)
                    if id == "faction_crossroads" then
                        return {
                            id = id,
                            name = "Crossroads Exchange",
                            archetypeID = "trader",
                        }
                    end
                    return nil
                end,
            },
        }

        local nearbyRecord = {
            id = "npc_near",
            name = "Nearby",
            identitySeed = 123,
            tacticalClass = "colonist",
            hostility = {
                mode = "faction_war",
                attackPlayers = false,
                attackNPCs = true,
                attackZombies = true,
            },
            presenceState = "live",
            alive = true,
            recruited = false,
            persist = true,
            x = 1,
            y = 0,
            z = 0,
            health = {
                current = 100, max = 100, state = "normal",
                body = {
                    wholeBodyAilments = {
                        starvation = { severity = 0.65 },
                        dehydration = { severity = 1 },
                    },
                },
            },
            needsState = {
                needs = { hunger = 0.90, thirst = 0.91, fatigue = 0.10 },
            },
            equipment = { worn = {}, attached = {} },
            radioEquipped = true,
            runtime = {},
            generation = {
                source = "starting_companion_trait",
                traitID = "PNC_HasBrother",
                relationshipKind = "brother",
                relationshipSince = "before_outbreak",
                playerCharacterUUID = "char_network_player",
            },
            presenceRevision = 1,
            affiliation = {
                factionID = "faction_crossroads",
                membershipStatus = "member",
                role = "trader",
                rank = "member",
            },
            travel = {
                journeyId = "journey:network",
                state = "en_route",
                revision = 1,
                route = {
                    points = {
                        { x = 1, y = 0, z = 0 },
                        { x = 101, y = 0, z = 0 },
                    },
                },
            },
            mapPresentation = {
                visibility = "known",
                knownBy = { player_1 = true },
                roleTag = "trader",
                iconID = "trader",
                revision = 2,
            },
        }

        PNC.SpatialIndex = {
            QueryNPCs = function() return { nearbyRecord } end,
        }
        local activeDeathMarker
        PNC.Registry = {
            Get = function() return nearbyRecord end,
            GetDeathMarker = function(id)
                if activeDeathMarker
                    and tostring(activeDeathMarker.id) == tostring(id)
                then
                    return activeDeathMarker
                end
                return nil
            end,
        }

        T.load(FILE)

        local recoveryPayload = {
            active = true,
            sessionId = 4,
            emoteKey = "UI_PNC_Recovery_Gasping",
        }
        PNC.CombatTactics = {
            BuildStaminaRecoverySnapshot = function()
                return recoveryPayload
            end,
        }

        PNC.Network.ClientState.snapshots = {
            live = {
                id = "live",
                presenceState = "live",
                alive = true,
                liveBodyOnlineID = 73,
            },
            abstract = {
                id = "abstract",
                presenceState = "abstract",
                alive = true,
                liveBodyOnlineID = 74,
            },
            dead = {
                id = "dead",
                presenceState = "live",
                alive = false,
                liveBodyOnlineID = 75,
            },
        }
        local bodyIdentityIndex = PNC.Network.RefreshClientBodyIdentityIndex()
        T.equal(bodyIdentityIndex["73"], nil,
            "roster hints do not establish managed identity")
        T.equal(bodyIdentityIndex["74"], nil,
            "client body identity index excludes abstract carrier")
        T.equal(bodyIdentityIndex["75"], nil,
            "client body identity index excludes dead carrier")

        nearbyRecord.ownerUsername = "player_1"
        nearbyRecord.activeBehavior = "FollowOwner:idle"
        local relationshipSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        local relationshipRoster = PNC.Network.BuildRosterSnapshot(nearbyRecord)
        T.equal(relationshipSnapshot.startingRelationship.kind, "brother",
            "detailed snapshot carries starting relationship kind")
        T.equal(relationshipRoster.startingRelationship.since, "before_outbreak",
            "roster snapshot carries starting relationship age")
        T.equal(relationshipRoster.radioGear.equipped, true,
            "roster snapshot carries NPC radio gear state")
        T.equal(relationshipSnapshot.startingRelationship.traitID, nil,
            "detailed snapshot does not leak trait ID")
        T.equal(relationshipSnapshot.startingRelationship.playerCharacterUUID, nil,
            "detailed snapshot does not leak player UUID")
        T.equal(relationshipSnapshot.displayName, "Nearby",
            "detailed snapshot uses canonical display name")
        T.equal(relationshipSnapshot.name, nil,
            "detailed snapshot has no duplicate name field")
        local followDelta = PNC.Network.BuildPresenceDelta(nearbyRecord)
        T.equal(followDelta.activeBehavior, "FollowOwner:idle",
            "presence delta carries the current behavior for nameplate debug")
        T.equal(followDelta.radioGear.equipped, true,
            "presence delta carries NPC radio gear state")
        T.equal(followDelta.staminaRecovery.sessionId, 4,
            "presence delta omitted stamina recovery session")
        T.equal(PNC.Network.BuildSnapshot(nearbyRecord)
            .staminaRecovery.emoteKey,
            "UI_PNC_Recovery_Gasping",
            "detailed snapshot omitted stamina recovery emote")
        T.equal(PNC.Network.BuildRosterSnapshot(nearbyRecord)
            .staminaRecovery.active,
            true,
            "roster snapshot omitted stamina recovery status")
        nearbyRecord.activeBehavior = nil
        T.equal(
            PNC.Network.BuildRosterSnapshot(nearbyRecord).zombieTargetable,
            true,
            "roster omitted zombie targetability"
        )
        T.equal(
            PNC.Network.BuildSnapshot(nearbyRecord).zombieTargetable,
            true,
            "detailed snapshot omitted zombie targetability"
        )
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).zombieTargetable,
            true,
            "presence delta omitted zombie targetability"
        )
        T.equal(
            PNC.Network.BuildRosterSnapshot(nearbyRecord).ownerUsername,
            "player_1",
            "roster snapshot owner identity"
        )
        T.equal(
            PNC.Network.BuildSnapshot(nearbyRecord).ownerUsername,
            "player_1",
            "detailed snapshot owner identity"
        )
        T.equal(
            PNC.Network.BuildSnapshot(nearbyRecord).hostility.attackPlayers,
            false,
            "detailed snapshot omitted explicit player hostility"
        )
        local needsSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.near(needsSnapshot.needs.hunger, 0.90, 0.000001,
            "detailed snapshot omitted hunger state")
        T.near(needsSnapshot.needs.thirst, 0.91, 0.000001,
            "detailed snapshot omitted thirst state")
        T.near(needsSnapshot.bodyHealth.wholeBodyAilments.starvation.severity,
            0.65, 0.000001, "detailed snapshot omitted starvation ailment")
        T.near(needsSnapshot.bodyHealth.wholeBodyAilments.dehydration.severity,
            1, 0.000001, "detailed snapshot omitted dehydration ailment")
        T.equal(
            PNC.Network.BuildRosterSnapshot(nearbyRecord)
                .organizationalFaction.name,
            "Crossroads Exchange",
            "roster faction presentation"
        )
        T.equal(
            PNC.Network.BuildSnapshot(nearbyRecord)
                .organizationalFaction.role,
            "trader",
            "detailed faction role"
        )
        nearbyRecord.orderSpec = {
            kind = "camp",
            campId = "camp:trailhead",
            x = 1,
            y = 0,
            z = 0,
            resourceRadius = 12,
        }
        nearbyRecord.campState = {
            campId = "camp:trailhead",
            anchorX = 1,
            anchorY = 0,
            anchorZ = 0,
            resourceRadius = 12,
            capturedAtWorldHour = 42,
            resources = {
                {
                    detectorId = "bed",
                    resourceKind = "sleep_surface",
                    role = "sleep.bed",
                    resourceKey = "bed:1:2:0",
                    x = 1.5, y = 2.5, z = 0,
                },
                {
                    detectorId = "faucet",
                    resourceKind = "water_source",
                    role = "survival.world_water",
                    resourceKey = "faucet:2:2:0:1",
                    x = 2.5, y = 2.5, z = 0,
                },
            },
        }
        local campSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(campSnapshot.name, nil, "detailed snapshot retained name alias")
        T.equal(campSnapshot.identity.displayName, nil,
            "detailed snapshot duplicated display name")
        T.equal(campSnapshot.identity.identitySeed, nil,
            "detailed snapshot duplicated identity seed")
        T.equal(campSnapshot.debugState.campResourceDebug.bedCount, 1,
            "detailed camp debug bed count")
        T.equal(campSnapshot.debugState.campResourceDebug.waterCount, 1,
            "detailed camp debug water count")
        T.equal(campSnapshot.debugState.campResourceDebug.facilities[1].resourceKey,
            "bed:1:2:0", "detailed camp debug facility key")
        T.equal(PNC.Network.BuildPresenceDelta(nearbyRecord)
            .campResourceDebug.resourceCount, 2,
            "presence camp debug resource count")
        nearbyRecord.orderSpec = nil
        nearbyRecord.campState = nil
        local compactRoster = PNC.Network.BuildRosterSnapshot(nearbyRecord)
        T.equal(compactRoster.name, nil, "roster snapshot retained name alias")
        T.equal(
            #compactRoster.travel.route.points,
            2,
            "initial roster omitted travel route"
        )
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).travel.route,
            nil,
            "high-frequency presence delta repeated travel route"
        )
        T.equal(
            compactRoster.mapPresentation.roleTag,
            "trader",
            "roster omitted map presentation"
        )
        T.equal(
            compactRoster.portrait.equipment.worn.Hat,
            "Base.Hat_HardHat",
            "roster omitted compact portrait metadata"
        )
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).mapPresentation,
            nil,
            "high-frequency presence delta repeated map presentation"
        )
        nearbyRecord.ownerUsername = nil

        local deathSnapshot = PNC.Network.BuildDeathMarkerSnapshot({
            id = "dead_colonist",
            name = "Dead Colonist",
            x = 12,
            y = 34,
            z = 0,
            corpseToken = "corpse:12",
            colonyOwned = true,
            colonist = true,
            infected = false,
            portrait = {
                identitySeed = 88,
                faceOnly = true,
                appearance = { hairModel = "Short" },
                equipment = { worn = {} },
            },
        })
        T.equal(deathSnapshot.name, nil, "death marker retained name alias")
        T.equal(deathSnapshot.deathMarker, true, "death marker roster flag")
        T.equal(deathSnapshot.colonist, true, "death marker colonist flag")
        T.equal(deathSnapshot.presenceState, "corpse",
            "death marker roster presence")
        T.equal(deathSnapshot.inventory, nil,
            "death marker snapshot leaked heavyweight inventory")
        T.equal(deathSnapshot.portrait.identitySeed, 88,
            "death marker snapshot omitted compact portrait")

        T.equal(PNC.Network.BuildSnapshot(nearbyRecord).attackMode, false, "idle snapshot attack mode")
        nearbyRecord.runtime.animationScene = {
            id = "social.surrender",
            bump = "Surrender",
            revision = 4,
            playbackRevision = 2,
            stepId = "surrender",
            stepPosition = 1,
            sequenceLength = 1,
            sequenceIteration = 1,
            repeatMode = "loop",
            stepStartedAt = 1900,
            startedAt = 1900,
            finishAt = 0,
            loop = true,
            blocking = true,
            priority = 80,
        }
        local sceneSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(sceneSnapshot.visualState.sceneActive, true,
            "animation scene omitted from visual snapshot")
        T.equal(sceneSnapshot.visualState.sceneId, "social.surrender",
            "animation scene ID snapshot")
        T.equal(sceneSnapshot.visualState.sceneBump, "Surrender",
            "animation scene selector snapshot")
        T.equal(sceneSnapshot.visualState.scenePlaybackRevision, 2,
            "animation primitive revision snapshot")
        T.equal(sceneSnapshot.visualState.sceneStepPosition, 1,
            "animation scene step position snapshot")
        T.equal(sceneSnapshot.visualState.sceneRepeatMode, "loop",
            "animation scene repeat policy snapshot")
        T.equal(sceneSnapshot.visualState.sceneLoop, true,
            "animation scene loop policy snapshot")
        nearbyRecord.runtime.animationScene = nil
        nearbyRecord.runtime.target = {
            kind = "zombie",
            zombieId = "z1",
            x = 4,
            y = 0,
            z = 0,
            distSq = 9,
            visible = true,
        }
        debugVisibleZombieEntries[1] = {
            zombie = {
                getModData = function()
                    return {
                        PNC_ZombieID = "z1",
                        PNC_AggroNPCId = "npc_near",
                        PNC_AggroNPCUntil = 3000,
                    }
                end,
                getX = function() return 4 end,
                getY = function() return 0 end,
                getZ = function() return 0 end,
                getActionStateName = function() return "walktoward" end,
                getBumpType = function() return nil end,
                getPath2 = function() return nil end,
            },
            distSq = 9,
            visibilityKind = "clear",
        }
        nearbyRecord.runtime.combatTactical = {
            decision = "melee_pressure_retreat",
            pressure = 4,
            visiblePressure = 3,
            horde = 7,
            visibleHorde = 5,
            pressureTolerance = 2,
        }
        nearbyRecord.runtime.combatRetreat = {
            phase = "retreat",
            reason = "melee_pressure_retreat",
            goalX = -2,
            goalY = 0,
            goalZ = 0,
            goalMode = "run",
            lockUntil = 2300,
        }
        nearbyRecord.runtime.zombieAttacker = {
            zombieId = "z1",
            observedAt = 1950,
            phase = "pursuit",
            x = 4,
            y = 0,
            z = 0,
            distSq = 9,
        }
        local combatSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(combatSnapshot.attackMode, true, "combat snapshot attack mode")
        T.equal(
            combatSnapshot.equipmentSummary.wornVisuals.Shirt.textureChoice,
            3,
            "worn inventory visual metadata snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.decision,
            "melee_pressure_retreat",
            "combat tactical decision snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.visiblePressureCount,
            3,
            "combat visible pressure snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.target.x,
            4,
            "combat target position snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.tacticalMove.x,
            -2,
            "combat movement goal snapshot"
        )
        nearbyRecord.runtime.localNavigation = {
            nativeTraversalState = "ClimbWindow",
        }
        local traversalCombatSnapshot =
            PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(
            traversalCombatSnapshot.visualState.attackActive,
            false,
            "native traversal published an overlapping attack"
        )
        nearbyRecord.runtime.localNavigation = nil
        T.equal(
            combatSnapshot.combatDebugState.coneHalfAngleDegrees,
            55,
            "combat cone snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.visibleZombieCount,
            1,
            "combat visible zombie count snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.nearbyZombieCount,
            1,
            "combat nearby zombie count snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.viewZombies[1].intent,
            "selected",
            "combat visible zombie intent snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.viewZombies[1].targetKind,
            "npc",
            "combat zombie target kind snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.viewZombies[1].targetId,
            "npc_near",
            "combat zombie target ID snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.viewZombies[1].targetName,
            "Nearby",
            "combat zombie target name snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.zombieAttacker.targetName,
            "Nearby",
            "zombie attacker NPC display name snapshot"
        )
        T.equal(
            combatSnapshot.combatDebugState.zombieAttacker.targetId,
            "npc_near",
            "zombie attacker NPC ID snapshot"
        )
        nearbyRecord.runtime.pathing = {
            phase = "active",
            ownerMode = "fake_locomotion",
            resolvedMode = "run",
            mode = "run",
            moveAnim = "Run",
            isRunning = true,
            visualMovingUntil = 0,
        }
        local stalledMotionSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(stalledMotionSnapshot.visualState.moving, false,
            "fake movement intent was published as physical movement")
        nearbyRecord.runtime.pathing.visualMovingUntil = 2100
        local progressedMotionSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(progressedMotionSnapshot.visualState.moving, true,
            "recent fake physical movement lost its visual continuity lease")
        nearbyRecord.runtime.pathing = nil
        nearbyRecord.runtime.combatDebugReplicatedAt = nil
        local combatDelta = PNC.Network.BuildPresenceDelta(nearbyRecord)
        T.equal(combatDelta.attackMode, true, "combat delta attack mode")
        T.equal(
            combatDelta.combatDebugState.decision,
            "melee_pressure_retreat",
            "combat decision presence delta"
        )
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).combatDebugState,
            nil,
            "combat debug presence delta throttle"
        )
        nearbyRecord.runtime.target = nil
        debugVisibleZombieEntries[1] = nil
        nearbyRecord.runtime.combatTactical = nil
        nearbyRecord.runtime.combatRetreat = nil
        local idleCombatDelta = PNC.Network.BuildPresenceDelta(nearbyRecord)
        T.equal(
            idleCombatDelta.combatDebugState.target,
            nil,
            "combat debug sends terminal idle transition"
        )
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).combatDebugState,
            nil,
            "idle combat debug does not repeat"
        )

        nearbyRecord.runtime.bandageCompletionRevision = 3
        nearbyRecord.runtime.bandageCompletionAt = 1999
        nearbyRecord.runtime.bandageCompletionPartId = "ForeArm_L"
        local bandageSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(bandageSnapshot.bandageFeedback.revision, 3,
            "bandage completion revision snapshot")
        T.equal(bandageSnapshot.bandageFeedback.partId, "ForeArm_L",
            "bandage completion part snapshot")
        T.equal(bandageSnapshot.bandageFeedback.sound, "PNC_BandageComplete",
            "bandage completion sound snapshot")
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).bandageFeedback.revision,
            3,
            "bandage completion presence delta"
        )
        nearbyRecord.runtime.bandageCompletionRevision = nil
        nearbyRecord.runtime.bandageCompletionAt = nil
        nearbyRecord.runtime.bandageCompletionPartId = nil

        nearbyRecord.runtime.vehiclePassenger = {
            active = true,
            vehicleId = "vehicle:7",
            seat = 1,
            ownerOnlineID = 42,
            boardedAt = 1500,
        }
        local passengerSnapshot = PNC.Network.BuildSnapshot(nearbyRecord)
        T.equal(passengerSnapshot.aiState, "VehiclePassenger", "vehicle passenger AI state")
        T.equal(passengerSnapshot.vehiclePassenger.seat, 1, "vehicle seat snapshot")
        T.equal(
            PNC.Network.BuildPresenceDelta(nearbyRecord).vehiclePassenger.vehicleId,
            "vehicle:7",
            "vehicle passenger delta"
        )
        nearbyRecord.runtime.vehiclePassenger = nil

        local roster = {}
        for i = 1, 500 do
            roster[i] = { id = "npc_" .. tostring(i), displayName = "NPC " .. tostring(i) }
        end
        PNC.Network.BroadcastFullSync(players[1], roster)
        T.equal(#sent, 12, "500-record roster packet count")
        T.equal(sent[1].command, "RosterSyncBegin", "roster begin")
        T.equal(sent[12].command, "RosterSyncEnd", "roster end")
        for i = 2, 11 do
            T.equal(#sent[i].payload.snapshots, 50, "roster chunk size")
            T.equal(sent[i].payload.snapshots[1].inventory, nil, "roster leaked inventory")
        end

        sent = {}
        PNC.Network.RefreshInterestSets(2000)
        T.equal(#sent, 8, "interest-enter recipient count")
        sent = {}
        PNC.Network.BroadcastRecord(nearbyRecord, "tick")
        T.equal(#sent, 8, "targeted live snapshot recipient count")
        T.equal(sent[1].payload.snapshot.skillLevels, nil, "tick snapshot leaked detailed skills")
        firstReplicaSequence = sent[1].payload.snapshot.replicaSequence
        T.truthy(type(firstReplicaSequence) == "number",
            "tick snapshot did not carry replica sequence")
        T.equal(PNC.Network.BuildRosterSnapshot(nearbyRecord).replicaSequence,
            firstReplicaSequence,
            "roster snapshot did not carry the current replica sequence")

        sent = {}
        PNC.Network.BroadcastRecord(nearbyRecord, "combat_damage")
        T.equal(#sent, 8, "combat damage recipient count")
        T.truthy(sent[1].payload.snapshot.bodyHealth ~= nil,
            "combat damage omitted wound state")
        T.equal(sent[1].payload.snapshot.skillLevels, nil,
            "combat damage rebuilt detailed skill state")
        T.equal(sent[1].payload.snapshot.inventorySummary, nil,
            "combat damage rebuilt inventory state")

        nearbyRecord.x = 100
        sent = {}
        PNC.Network.RefreshInterestSets(4000)
        T.equal(#sent, 16, "interest enter/exit transition count")
        sent = {}
        PNC.Network.BroadcastRecord(nearbyRecord, "tick")
        T.equal(#sent, 8, "interest recipients did not switch")
        T.truthy(
            sent[1].payload.snapshot.replicaSequence > firstReplicaSequence,
            "replica sequence did not advance between server broadcasts"
        )

        -- Periodic roster entries are coalesced by id. Snapshot construction waits
        -- until flush so movement before delivery is represented by the latest state.
        sent = {}
        nearbyRecord.runtime.rosterSignature = nil
        nearbyRecord.runtime.lastRosterQueuedAt = nil
        nearbyRecord.x = 101
        T.equal(PNC.Network.QueuePeriodicRoster(nearbyRecord, 20000), true,
            "periodic roster entry was not queued")
        local deferredRosterEntry = PNC.Network.ServerState.rosterDeltas[nearbyRecord.id]
        T.equal(deferredRosterEntry.snapshot, nil,
            "periodic roster snapshot was built before flush")
        T.equal(deferredRosterEntry.record, nearbyRecord,
            "periodic roster did not retain the authoritative record")
        nearbyRecord.x = 103
        T.equal(PNC.Network.FlushRosterDeltas(21000, true), 1,
            "periodic roster delta count")
        T.equal(sent[1].payload.entries[1].snapshot.x, nearbyRecord.x,
            "periodic roster did not materialize the latest position")
        T.equal(sent[1].payload.entries[1].record, nil,
            "periodic roster leaked its server-only record reference")

        sent = {}
        T.equal(PNC.Network.Internal.QueueBroadcastRoster(nearbyRecord, "explicit_test"), true,
            "explicit broadcast roster entry was not queued")
        local deferredBroadcastRosterEntry =
            PNC.Network.ServerState.rosterDeltas[nearbyRecord.id]
        T.equal(deferredBroadcastRosterEntry.snapshot, nil,
            "explicit broadcast built a duplicate roster snapshot")
        T.equal(PNC.Network.FlushRosterDeltas(22000, true), 1,
            "explicit broadcast roster delta count")

        local loopbackEvents = 0
        triggerEvent = function()
            loopbackEvents = loopbackEvents + 1
        end
        isServer = function() return false end
        PNC.Network.BroadcastRecord(nearbyRecord, "tick")
        T.equal(loopbackEvents, 0,
            "single-player rebuilt a periodic network tick payload")
        PNC.Network.BroadcastRecord(nearbyRecord, "materialize")
        T.equal(loopbackEvents, 1,
            "single-player explicit mutation event lost its local notification")
        isServer = function() return true end

        nearbyRecord.ownerUsername = "player_16"
        nearbyRecord.x = 1
        T.equal(PNC.Network.CanViewCharacter(players[1], nearbyRecord), true, "nearby detail access")
        T.equal(PNC.Network.CanViewCharacter(players[16], nearbyRecord), true, "owner detail access")
        nearbyRecord.ownerUsername = nil
        T.equal(PNC.Network.CanViewCharacter(players[16], nearbyRecord), false, "remote detail rejection")

        -- Removal deltas carry only an id. The old `true and nil or snapshot()` idiom
        -- evaluated snapshot() anyway and sent that id string through stamina/skills.
        sent = {}
        PNC.Network.BroadcastRemoval("npc_removed", "range_exit")
        T.equal(PNC.Network.FlushRosterDeltas(6000, true), 1, "removal roster delta count")
        T.equal(#sent, 16, "removal roster delta recipients")
        T.equal(sent[1].command, "RosterDelta", "removal roster delta command")
        T.equal(sent[1].payload.entries[1].id, "npc_removed", "removal roster id")
        T.equal(sent[1].payload.entries[1].removed, true, "removal roster marker")
        T.equal(sent[1].payload.entries[1].snapshot, nil, "removal roster leaked snapshot")
        T.equal(PNC.Network.QueueRosterDelta("npc_invalid", false, "invalid"), false, "non-removal accepted id-only record")

        activeDeathMarker = {
            id = nearbyRecord.id,
            name = "Nearby Corpse",
            x = nearbyRecord.x,
            y = nearbyRecord.y,
            z = nearbyRecord.z,
            corpseToken = "corpse:nearby",
            colonist = true,
            infected = false,
        }
        sent = {}
        PNC.Network.BroadcastRemoval(nearbyRecord.id, "death")
        T.equal(#sent, 8, "death snapshot interest recipient count")
        T.equal(sent[1].command, "SyncRecord", "death snapshot command")
        T.equal(sent[1].payload.snapshot.deathMarker, true,
            "death event did not use compact marker snapshot")
        T.equal(sent[1].payload.snapshot.inventory, nil,
            "death event leaked heavyweight record data")
        sent = {}
        T.equal(PNC.Network.FlushRosterDeltas(7000, true), 1,
            "death marker roster delta count")
        T.equal(#sent, 16, "death marker roster delta recipients")
        T.equal(sent[1].payload.entries[1].removed, false,
            "death marker was sent as a removal")
        T.equal(sent[1].payload.entries[1].snapshot.deathMarker, true,
            "death marker roster delta lost marker metadata")
        activeDeathMarker = nil

        sent = {}
        T.equal(
            PNC.Network.BroadcastDeathMarkerRemoval(
                nearbyRecord.id,
                "corpse_collected"
            ),
            true,
            "death marker removal broadcast"
        )
        T.equal(#sent, 16, "death marker removal was not immediate for all players")
        T.equal(sent[1].command, "RemoveRecord",
            "death marker removal command")
        T.equal(sent[1].payload.reason, "corpse_collected",
            "death marker removal reason")
        sent = {}
        T.equal(PNC.Network.FlushRosterDeltas(8000, true), 1,
            "death marker removal roster delta count")
        T.equal(#sent, 16, "death marker removal delta recipients")
        T.equal(sent[1].payload.entries[1].removed, true,
            "death marker removal delta was not terminal")

        sent = {}
        T.equal(PNC.Network.BroadcastBodyRemoval("npc_near", 707, 77, "legacy"), false,
            "legacy removal without incarnation fails closed")
        T.equal(#sent, 0, "legacy removal cannot broadcast")
        local savedInterests = PNC.Network.ServerState.interests
        PNC.Network.ServerState.interests = {}
        for i = 1, 8 do
            PNC.Network.ServerState.interests[i] = { player = players[i], ids = { npc_near = true } }
        end
        T.equal(PNC.Network.BroadcastBodyRemoval("npc_near", 707, 77, "release", "lease_exact"), true)
        T.equal(#sent, 8, "exact body removal stays within interest routing")
        T.equal(sent[1].command, "RemoveBody")
        T.equal(sent[1].payload.bodyBinding.npcId, "npc_near")
        T.equal(sent[1].payload.bodyBinding.incarnation, "lease_exact")
        T.equal(sent[1].payload.bodyBinding.onlineId, 77)
        T.equal(sent[1].payload.bodyBinding.operation, "remove")
        PNC.Network.ServerState.interests = savedInterests

        sent = {}
        T.equal(PNC.Network.BroadcastFirearmShot({
            shotId = "npc_near:1",
            npcId = "npc_near",
            sx = 0,
            sy = 0,
            sz = 0,
            soundRadius = 60,
        }), true, "firearm shot event broadcast")
        T.equal(#sent, 8, "firearm shot distance recipient count")
        T.equal(sent[1].command, "FirearmShot", "firearm shot command")
        T.equal(sent[1].payload.shotId, "npc_near:1", "firearm shot id")
    end)

    T.test("npc_context_snapshot", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
        })

        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return true end },
        }

        local liveLookups = 0
        local sleepLookups = 0
        local companionLookups = 0
        local isTired = false

        PNC = {
            Const = { ORDER_CAMP = "camp" },
            Core = { Now = function() return 2000 end },
            Registry = {
                GetLiveZombie = function()
                    liveLookups = liveLookups + 1
                    return { live = true }
                end,
            },
            CompanionCommands = {
                IsCompanion = function()
                    companionLookups = companionLookups + 1
                    return true
                end,
            },
            ActorControl = {
                IsPuppetOwned = function() return false end,
            },
            IndividualNeeds = {
                Queries = {
                    GetSleepIntent = function()
                        sleepLookups = sleepLookups + 1
                        return isTired and { kind = "sleep" } or nil
                    end,
                },
            },
            TaskLeaseService = {
                ForNPC = function() return nil end,
            },
        }

        local NPCContext = T.load("ProjectHoomans", "server",
            "PNC/Tasking/PNC_NPCContext.lua")
        local FacilitySeat = T.load("ProjectHoomans", "server",
            "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutor_FacilitySeat.lua")

        local record = {
            id = "npc-ctx-1",
            alive = true,
            runtime = {},
            orderSpec = {
                kind = "camp",
                campId = "camp:1",
                placementState = "arrived",
            },
        }

        -- 1. One BeginEvaluation snapshot is reused across multiple consumers.
        liveLookups = 0
        sleepLookups = 0
        companionLookups = 0
        local active = NPCContext.BeginEvaluation(record, 2000)
        T.truthy(active, "BeginEvaluation builds active snapshot")
        T.equal(active.scope, "camp", "snapshot detects camp scope")
        T.equal(active.campPlacementLocked, false, "arrived camp is not locked")

        local ctxA = NPCContext.For(record)
        local eligible, isCamp = FacilitySeat.IsEligible(record)
        T.equal(ctxA, active, "NPCContext.For returns the exact active snapshot")
        T.equal(eligible, true, "FacilitySeat accepts arrived camping companion")
        T.equal(isCamp, true, "FacilitySeat reports camp scope from shared context")
        T.equal(liveLookups, 1, "GetLiveZombie called once across consumers")
        T.equal(sleepLookups, 1, "GetSleepIntent called once across consumers")
        T.equal(companionLookups, 1, "IsCompanion called once across consumers")

        NPCContext.EndEvaluation(record)
        T.equal(NPCContext.GetActive(record), nil,
            "EndEvaluation clears active snapshot")

        -- 2. Camp placement lock & sleep priority block FacilitySeat cleanly.
        record.orderSpec.placementState = "moving"
        T.equal(FacilitySeat.IsEligible(record), false,
            "moving camp placement blocks FacilitySeat via NPCContext")

        record.orderSpec.placementState = "arrived"
        isTired = true
        T.equal(FacilitySeat.IsEligible(record), false,
            "actionable sleep need blocks FacilitySeat via NPCContext")
    end)

    T.test("presence_core_lease_sync", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.load("tests/support/npc_foundation_fixture.lua")

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local SurvivorWorldPresentation = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresentation"
        local registry = Actors.NewRegistry()

        local dirtyReasons = {}
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.Actors.DefaultRegistry = registry
        PsychopatzCore.ActorProjectionSync = {
            MarkDirty = function(reason)
                dirtyReasons[#dirtyReasons + 1] = tostring(reason or "")
                return true
            end,
        }

        local liveBodies = {}
        PNC = PNC or {}
        PNC.Core = PNC.Core or {}
        PNC.Core.IsAuthority = function() return true end
        PNC.Core.Now = function() return 1000 end
        PNC.Registry = {
            Data = {},
            MarkDirty = function() end,
            GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
            Get = function(id) return PNC.Registry.Data[tostring(id)] end,
            AddRecord = function(rec)
                PNC.Registry.Data[tostring(rec.id)] = rec
                return true
            end,
        }
        PNC.Persistence = PNC.Persistence or {}

        T.load("ProjectHoomans", "shared",
            "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")

        local Adapter = PNC.Persistence.CoreProvider
        local worldRegistry = {
            ListGroups = function() return {} end,
        }

        -- 1. Adopted ProjectHoomans actor starts abstract, then transitions to
        --    materialized when live and back to abstract when dematerialized.
        local record = {
            id = "npc:live-badge:1",
            name = "Myrna Patz",
            displayName = "Myrna Patz",
            identitySeed = "myrna-patz-seed",
            archetypeID = "core.survivor",
            x = 100,
            y = 200,
            z = 0,
            runtime = {},
        }
        local adopted, adoptReason = Adapter.EnsureActor(record, PsychopatzCore)
        T.truthy(adopted, adoptReason)
        PNC.Registry.Data[record.id] = record

        local canonical = registry:Get(record.id)
        T.equal(canonical.providerLease.state, "abstract",
            "adopted actor starts abstract before materialization")

        local liveBody = {
            getPersistentOutfitID = function() return 424242 end,
            getOnlineID = function() return -1 end,
        }
        record.presenceState = PNC.Const.PRESENCE_LIVE
        liveBodies[record.id] = liveBody

        local synced, syncReason = Adapter.SyncPresenceLease(
            record, liveBody, PsychopatzCore, { now = 12 }
        )
        T.truthy(synced, syncReason)
        T.equal(syncReason, "materialized",
            "live transition commits materialized providerLease")

        canonical = registry:Get(record.id)
        T.equal(canonical.providerLease.state, "materialized",
            "Core actor lease state is materialized while NPC is live")
        T.equal(canonical.providerLease.bodyID, "424242",
            "Core actor lease records the live bodyID")
        T.equal(dirtyReasons[#dirtyReasons], "presence_materialize",
            "materialization marks ActorProjectionSync dirty")

        local entry, entryErr = SurvivorWorldPresentation.BuildActorEntry(
            worldRegistry, canonical, nil, 12, {}
        )
        T.truthy(entry, entryErr)
        T.equal(entry.providerState, "materialized",
            "SurvivorWorld map projection emits materialized providerState")
        T.equal(entry.presenceState, "materialized",
            "SurvivorWorld map projection emits materialized presenceState")

        -- 2. Idempotent repeat sync with same bodyID does not fail.
        local repeatOk, repeatReason = Adapter.SyncPresenceLease(
            record, liveBody, PsychopatzCore, { now = 13 }
        )
        T.truthy(repeatOk, repeatReason)
        T.equal(repeatReason, "already_materialized",
            "repeat sync with same bodyID is idempotent")

        -- 3. AnnotateExistingCoreRecord never downgrades a live record to abstract
        --    even if Core lease hasn't been synced yet.
        local drifted = {
            id = "npc:live-badge:drifted",
            name = "Drifted Live",
            identitySeed = "drifted-live-seed",
            archetypeID = "core.survivor",
            x = 120,
            y = 220,
            z = 0,
            runtime = {},
        }
        T.truthy(Adapter.EnsureActor(drifted, PsychopatzCore))
        PNC.Registry.Data[drifted.id] = drifted
        drifted.presenceState = PNC.Const.PRESENCE_LIVE
        liveBodies[drifted.id] = {
            getPersistentOutfitID = function() return 777777 end,
        }
        local annOk, annReason = Adapter.AnnotateExistingCoreRecord(
            drifted, PsychopatzCore
        )
        T.truthy(annOk, annReason)
        T.equal(drifted.presenceState, PNC.Const.PRESENCE_LIVE,
            "AnnotateExistingCoreRecord preserves live presenceState")

        -- 4. SyncPromotedCoreActorToCore self-heals a drifted live record's lease.
        local healOk, healRes = Adapter.SyncPromotedCoreActorToCore(
            drifted, PsychopatzCore
        )
        T.truthy(healOk, tostring(healRes))
        local healedActor = registry:Get(drifted.id)
        T.equal(healedActor.providerLease.state, "materialized",
            "SyncPromotedCoreActorToCore self-heals drifted live lease to materialized")
        T.equal(healedActor.providerLease.bodyID, "777777",
            "SyncPromotedCoreActorToCore records healed bodyID")

        -- 5. Abstract transition dematerializes the Core providerLease.
        record.presenceState = PNC.Const.PRESENCE_ABSTRACT
        liveBodies[record.id] = nil
        local absOk, absReason = Adapter.SyncPresenceLease(
            record, nil, PsychopatzCore, { now = 15 }
        )
        T.truthy(absOk, absReason)
        T.equal(absReason, "abstract",
            "abstract transition dematerializes Core providerLease")
        canonical = registry:Get(record.id)
        T.equal(canonical.providerLease.state, "abstract",
            "Core actor lease returns to abstract when NPC is abstracted")
        T.equal(canonical.providerLease.bodyID, nil,
            "Core actor lease clears bodyID when abstracted")

        -- 6. Non-Hoomans abstract actor (e.g. PsychopatzCore) switches cleanly to
        --    ProjectHoomans materialized when Hoomans materializes it.
        local coreActor, coreCreateErr = registry:Ensure({
            actorId = "npc:core-world:1",
            ownerMod = "PsychopatzCore",
            displayName = "Core World Survivor",
            archetypeID = "core.survivor",
            world = { location = { position = { x = 50, y = 60, z = 0 } } },
        })
        T.truthy(coreActor, coreCreateErr)
        local acqActor, acqErr = registry:AcquireProvider("npc:core-world:1", {
            provider = "PsychopatzCore",
            owner = "PsychopatzCore:world",
            authority = "server",
            now = 1,
        })
        T.truthy(acqActor, acqErr)
        local promotedRecord = {
            id = "npc:core-world:1",
            coreActorID = "npc:core-world:1",
            coreBacked = true,
            presenceState = PNC.Const.PRESENCE_LIVE,
            runtime = { coreActorID = "npc:core-world:1" },
        }
        local swBody = { getPersistentOutfitID = function() return 999999 end }
        local swOk, swReason = Adapter.SyncPresenceLease(
            promotedRecord, swBody, PsychopatzCore, { now = 16 }
        )
        T.truthy(swOk, swReason)
        local switched = registry:Get("npc:core-world:1")
        T.equal(switched.providerLease.provider, "ProjectHoomans",
            "live materialization switches abstract Core actor to ProjectHoomans")
        T.equal(switched.providerLease.state, "materialized",
            "switched Core actor lease is materialized")
        T.equal(switched.providerLease.bodyID, "999999",
            "switched Core actor lease records bodyID")
    end)

    T.test("server_character_replication_command_handler", function()
        -- uses shared kernel T
        local SERVER_ROOT = T.path("ProjectHoomans", "server", "")
        T.addPackagePaths()

        local records = {
            { id = "npc-1" },
            { id = "npc-2" },
        }
        local player = { getUsername = function() return "Tester" end }
        local fullSync
        local detail
        local delta
        local warning
        local canView = true

        PNC = {
            Const = {
                CMD_FULL_SYNC_REQUEST = "FullSyncRequest",
                CMD_REQUEST_CHARACTER = "RequestCharacter",
            },
            Registry = {
                ForEach = function(callback)
                    for _, record in ipairs(records) do callback(record) end
                end,
                ForEachDeathMarker = function(callback)
                    callback({ id = "dead-1" })
                end,
                Get = function(id)
                    for _, record in ipairs(records) do
                        if record.id == id then return record end
                    end
                    return nil
                end,
            },
            Network = {
                BuildRosterSnapshot = function(record)
                    return { id = record.id, kind = "record" }
                end,
                BuildDeathMarkerSnapshot = function(marker)
                    return { id = marker.id, kind = "death" }
                end,
                BroadcastFullSync = function(receivedPlayer, snapshots)
                    fullSync = { player = receivedPlayer, snapshots = snapshots }
                end,
                CanViewCharacter = function()
                    return canView
                end,
                SendInventoryDelta = function(receivedPlayer, record, revision)
                    delta = { player = receivedPlayer, record = record,
                        revision = revision }
                end,
                SendCharacterPayload = function(receivedPlayer, record)
                    detail = { player = receivedPlayer, record = record }
                end,
            },
            Core = {
                LogWarn = function(message) warning = message end,
            },
        }

        local Router = require "PNC/Networking/PNC_ServerCommandRouter"
        require "PNC/Networking/Handlers/PNC_ServerCharacterReplicationCommandHandler"

        T.equal(Router.Handle("FullSyncRequest", player, nil), true,
            "full sync handled")
        T.equal(fullSync.player, player, "full-sync player")
        T.equal(#fullSync.snapshots, 3, "full-sync snapshot count")
        T.equal(fullSync.snapshots[1].id, "npc-1", "first roster snapshot")
        T.equal(fullSync.snapshots[3].kind, "death", "death marker appended")

        local detailArgs = { id = "npc-1" }
        T.equal(Router.Handle("RequestCharacter", player, detailArgs), true,
            "character detail handled")
        T.equal(detail.record, records[1], "character detail record")

        local deltaArgs = { id = "npc-2", inventoryRevision = "5" }
        T.equal(Router.Handle("RequestCharacter", player, deltaArgs), true,
            "inventory detail handled")
        T.equal(delta.record, records[2], "inventory delta record")
        T.equal(delta.revision, "5", "original inventory revision preserved")

        canView = false
        T.equal(Router.Handle("RequestCharacter", player, detailArgs), true,
            "unauthorized detail consumed")
        T.truthy(string.find(warning, "player=Tester", 1, true),
            "unauthorized warning omitted player")
        T.truthy(string.find(warning, "npc=npc-1", 1, true),
            "unauthorized warning omitted NPC")

        warning = nil
        T.equal(Router.Handle("RequestCharacter", player, nil), true,
            "malformed detail consumed")
        T.equal(warning, nil, "malformed detail unexpectedly warned")
    end)

    T.test("server_command_router", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "common_lua" },
            { "PsychopatzCore", "common" },
        })

        local transferArgs
        local actionArgs
        local player = {}

        PNC = {
            Const = {
                CMD_INVENTORY_TRANSFER = "InventoryTransfer",
                CMD_INVENTORY_ACTION = "InventoryAction",
            },
            ServerInventory = {
                Transfer = function(receivedPlayer, args)
                    T.equal(receivedPlayer, player, "transfer player")
                    transferArgs = args
                end,
                Action = function(receivedPlayer, args)
                    T.equal(receivedPlayer, player, "action player")
                    actionArgs = args
                end,
            },
        }

        local Router = require "PNC/Networking/PNC_ServerCommandRouting"
        local transferPayload = { id = "npc-1", direction = "player_to_npc" }
        local actionPayload = { id = "npc-1", actionID = "favorite" }

        T.equal(Router.Handle("InventoryTransfer", player, transferPayload), true,
            "transfer command handled")
        T.equal(transferArgs, transferPayload, "transfer payload identity")
        T.equal(Router.Handle("InventoryAction", player, actionPayload), true,
            "action command handled")
        T.equal(actionArgs, actionPayload, "action payload identity")
        T.equal(Router.Handle("UnknownCommand", player, {}), false,
            "unknown command fallthrough")

        local source = T.read("ProjectHoomans", "server", "PNC/Server/PNC_Server.lua")
            .. T.read(
                "ProjectHoomans",
                "server",
                "PNC/Server/Server/PNC_Server_Lifecycle.lua"
            )
        local moduleGate = T.truthy(string.find(source, "module ~= Const.MODULE", 1, true))
        local routerCall = T.truthy(string.find(
            source,
            "CommandRouter.Handle(command, player, args)",
            1,
            true
        ))
        T.truthy(moduleGate < routerCall,
            "module namespace must be validated before domain routing")
    end)

    T.test("sp_attack_snapshot_render", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/PresenceSync/")
            .. "PNC_ClientPresenceTick.lua"

        local now = 100
        local builds = 0
        local renders = 0
        local renderedAsRemote
        local record = {
            id = "sp_attacker",
            alive = true,
            health = { state = "normal" },
            presenceRevision = 1,
            presenceState = "live",
            runtime = {
                attackAction = {
                    anim = "PNC_Attack1H1",
                    finishAt = 800,
                },
            },
        }
        local snapshot = {
            id = record.id,
            alive = true,
            attackMode = true,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            visualState = {
                anim = "PNC_Attack1H1",
                attackActive = true,
                attackAnim = "PNC_Attack1H1",
                attackFinishAt = 800,
                moving = false,
            },
        }
        local bodyData = { PNC_UUID = record.id, PNC_NPC = true }
        local body = { getModData = function() return bodyData end }

        PNC = {
            Const = {
                CLIENT_LOCAL_SNAPSHOT_ATTACK_MS = 50,
                CLIENT_LOCAL_SNAPSHOT_SCAN_MS = 50,
                CLIENT_LOCAL_VISUAL_MAINTAIN_MS = 250,
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            Client = {},
            ClientPresenceSync = {
                BodyByID = {
                    [record.id] = body,
                },
                BodyByInstanceID = {},
                BodyByLease = {},
                BodyByOnlineID = {},
                Internal = {
                    ApplySnapshotFacing = function() end,
                    ApplySnapshotToBody = function(_, resolvedBody, remoteReplica)
                        T.truthy(resolvedBody == body, "single-player body was not resolved")
                        renders = renders + 1
                        renderedAsRemote = remoteReplica
                    end,
                    CanRequestRemoteSync = function() return false end,
                    IsSnapshotDebugEnabled = function() return false end,
                    IsWorldReady = function() return true end,
                    LogClientMotionDebug = function() end,
                    PruneSnapshotDuplicates = function() end,
                    RefreshBodyMap = function() end,
                },
                LocalSnapshotAtByID = {},
                UnresolvedLogAtByID = {},
                lastLocalSnapshotBuildAt = 0,
                lastLocalVisualMaintainAt = 0,
            },
            Network = {
                BuildSnapshot = function()
                    builds = builds + 1
                    return snapshot
                end,
                ClientState = {
                    snapshots = {},
                },
            },
            Registry = {
                ForEach = function()
                    error("local presentation must not scan the abstract registry")
                end,
                ForEachLive = function(callback)
                    callback(record)
                end,
            },
        }

        T.load(FILE)
        PNC.ClientPresenceSync.OnTick()

        T.truthy(builds == 1, "single-player attack snapshot was not built")
        T.truthy(renders == 1, "single-player attack snapshot was not rendered")
        T.truthy(
            renderedAsRemote == false,
            "single-player attack was routed through remote interpolation"
        )
    end)

    T.test("sp_local_snapshot_dirty_budget", function()
        -- uses shared kernel T
        local now = 1000
        local builds = 0
        local bootstrapPumps = 0
        local renderCountByID = {}

        local attacker = {
            id = "local_attacker",
            alive = true,
            health = { state = "normal" },
            presenceRevision = 1,
            presenceState = "live",
            runtime = {
                attackAction = {
                    anim = "PNC_Attack1H1",
                    finishAt = 1800,
                },
            },
        }
        local idle = {
            id = "local_idle",
            alive = true,
            health = { state = "normal" },
            presenceRevision = 1,
            presenceState = "live",
            runtime = {},
        }

        local function buildSnapshot(record)
            builds = builds + 1
            local attackAction = record.runtime and record.runtime.attackAction
            local attackActive = attackAction ~= nil
            return {
                id = record.id,
                alive = true,
                attackMode = attackActive,
                healthState = "normal",
                presenceRevision = record.presenceRevision,
                presenceState = "live",
                visualState = {
                    anim = attackActive and attackAction.anim or "Idle",
                    attackActive = attackActive,
                    attackAnim = attackActive and attackAction.anim or "",
                    attackFinishAt = attackActive and attackAction.finishAt or 0,
                    moving = false,
                },
            }
        end

        local function makeBody(id)
            local md = { PNC_UUID = id, PNC_NPC = true }
            return { getModData = function() return md end }
        end
        local bodyByID = {
            [attacker.id] = makeBody(attacker.id),
            [idle.id] = makeBody(idle.id),
        }

        PNC = {
            Const = {
                CLIENT_LOCAL_SNAPSHOT_ATTACK_MS = 50,
                CLIENT_LOCAL_SNAPSHOT_IDLE_MS = 500,
                CLIENT_LOCAL_SNAPSHOT_SCAN_MS = 50,
                CLIENT_LOCAL_VISUAL_MAINTAIN_MS = 250,
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            Client = {
                Internal = {
                    IsWorldReady = function() return true end,
                },
                EnsurePlayerBootstrap = function(tickNow, forceKnowledge)
                    T.equal(tickNow, now, "player bootstrap did not share the presence tick time")
                    T.falsy(forceKnowledge, "unexpected knowledge flush was forced")
                    bootstrapPumps = bootstrapPumps + 1
                end,
                EnsureWorldDiscovery = function(tickNow, force)
                    T.equal(tickNow, now, "world discovery did not share the presence tick time")
                    T.falsy(force, "world discovery unexpectedly bypassed its retry gate")
                    bootstrapPumps = bootstrapPumps + 1
                end,
            },
            KnowledgeInterest = {
                ConsumeFlush = function() return false end,
            },
            ClientPresenceSync = {
                BodyByID = bodyByID,
                BodyByInstanceID = {},
                BodyByLease = {},
                BodyByOnlineID = {},
                Internal = {
                    ApplySnapshotFacing = function() end,
                    ApplySnapshotToBody = function(snapshot, body, remoteReplica)
                        T.falsy(remoteReplica, "local snapshot used remote rendering")
                        T.truthy(body == bodyByID[snapshot.id], "wrong local body rendered")
                        renderCountByID[snapshot.id] =
                            (renderCountByID[snapshot.id] or 0) + 1
                    end,
                    CanRequestRemoteSync = function() return false end,
                    IsSnapshotDebugEnabled = function() return false end,
                    IsWorldReady = function() return true end,
                    LogClientMotionDebug = function() end,
                    PruneSnapshotDuplicates = function() end,
                    RefreshBodyMap = function() end,
                },
                LocalSnapshotAtByID = {},
                UnresolvedLogAtByID = {},
                lastLocalSnapshotBuildAt = 0,
                lastLocalVisualMaintainAt = 0,
            },
            Network = {
                BuildSnapshot = buildSnapshot,
                ClientState = {
                    snapshots = {},
                },
            },
            Registry = {
                ForEach = function() end,
                ForEachLive = function(callback)
                    callback(attacker)
                    callback(idle)
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Networking/ClientRequests/PNC_ClientRequests_InitialStateTick.lua"
        )
        T.load("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientPresenceTick.lua")
        local sync = PNC.ClientPresenceSync

        sync.OnTick()
        T.equal(bootstrapPumps, 2, "initial-state request pump did not run before local snapshots")
        T.equal(builds, 2, "initial local snapshots were not built")
        T.equal(renderCountByID[attacker.id], 1, "initial attacker was not rendered")
        T.equal(renderCountByID[idle.id], 1, "initial idle NPC was not rendered")

        now = 1100
        sync.OnTick()
        T.equal(bootstrapPumps, 4, "initial-state request pump did not run on the next tick")
        T.equal(builds, 3, "only the due local combat snapshot should rebuild")
        T.equal(renderCountByID[attacker.id], 2, "due attacker was not rendered")
        T.equal(
            renderCountByID[idle.id],
            1,
            "unchanged local NPC rendered during another NPC's combat refresh"
        )
    end)

    T.test("sp_local_snapshot_presence_delta", function()
        -- uses shared kernel T
        local now = 1000
        local fullBuilds = 0
        local deltaBuilds = 0
        local returnNilDelta = false

        local localRecord = {
            id = "local_presence_delta",
            alive = true,
            health = { state = "normal" },
            presenceRevision = 1,
            presenceState = "live",
            x = 10,
            y = 20,
            runtime = {
                pathing = {
                    phase = "active",
                },
            },
        }

        local bodyData = { PNC_UUID = localRecord.id, PNC_NPC = true }
        local body = { getModData = function() return bodyData end }

        local function buildSnapshot(record)
            fullBuilds = fullBuilds + 1
            return {
                id = record.id,
                alive = true,
                detailMarker = "retained-full-detail",
                healthState = "normal",
                interestDetailed = true,
                presenceRevision = record.presenceRevision,
                presenceState = "live",
                travel = {
                    route = {
                        { x = 10, y = 20, z = 0 },
                    },
                },
                x = record.x,
                y = record.y,
                visualState = {
                    anim = "Idle",
                    moving = false,
                },
            }
        end

        local function buildPresenceDelta(record)
            deltaBuilds = deltaBuilds + 1
            if returnNilDelta then
                return nil
            end
            return {
                id = record.id,
                alive = true,
                healthState = "normal",
                interestDetailed = true,
                presenceRevision = record.presenceRevision,
                presenceState = "live",
                travel = {
                    phase = "active",
                },
                x = record.x,
                y = record.y,
                visualState = {
                    anim = "Walk",
                    moving = true,
                },
            }
        end

        PNC = {
            Const = {
                CLIENT_LOCAL_SNAPSHOT_ATTACK_MS = 50,
                CLIENT_LOCAL_SNAPSHOT_IDLE_MS = 500,
                CLIENT_LOCAL_SNAPSHOT_MOVE_MS = 150,
                CLIENT_LOCAL_SNAPSHOT_SCAN_MS = 50,
                CLIENT_LOCAL_VISUAL_MAINTAIN_MS = 250,
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            Client = {},
            ClientPresenceSync = {
                BodyByID = {
                    [localRecord.id] = body,
                },
                BodyByInstanceID = {},
                BodyByLease = {},
                BodyByOnlineID = {},
                Internal = {
                    ApplySnapshotFacing = function() end,
                    ApplySnapshotToBody = function(snapshot, snapshotBody, remoteReplica)
                        T.falsy(remoteReplica, "local snapshot used remote rendering")
                        T.equal(snapshotBody, body, "wrong local body rendered")
                    end,
                    CanRequestRemoteSync = function() return false end,
                    IsSnapshotDebugEnabled = function() return false end,
                    IsWorldReady = function() return true end,
                    LogClientMotionDebug = function() end,
                    PruneSnapshotDuplicates = function() end,
                    RefreshBodyMap = function() end,
                },
                LocalSnapshotAtByID = {},
                UnresolvedLogAtByID = {},
                lastLocalSnapshotBuildAt = 0,
                lastLocalVisualMaintainAt = 0,
            },
            Network = {
                BuildPresenceDelta = buildPresenceDelta,
                BuildSnapshot = buildSnapshot,
                ClientState = {
                    snapshots = {},
                },
            },
            Registry = {
                ForEach = function() end,
                ForEachLive = function(callback)
                    callback(localRecord)
                end,
            },
        }

        local loadScript = T["load"]
        loadScript("ProjectHoomans", "client", "PNC/PresenceSync/PNC_ClientPresenceTick.lua")
        local sync = PNC.ClientPresenceSync

        sync.OnTick()
        T.equal(fullBuilds, 1, "initial local detail snapshot was not built")
        T.equal(deltaBuilds, 0, "initial local snapshot used the compact payload")

        localRecord.x = 14
        localRecord.y = 24
        now = 1200
        sync.OnTick()
        T.equal(fullBuilds, 1, "movement rebuilt the full local detail snapshot")
        T.equal(deltaBuilds, 1, "movement did not use the compact local presence payload")
        T.equal(
            PNC.Network.ClientState.snapshots[localRecord.id].detailMarker,
            "retained-full-detail",
            "compact local refresh discarded detailed snapshot fields"
        )
        T.equal(
            PNC.Network.ClientState.snapshots[localRecord.id].x,
            localRecord.x,
            "compact local refresh did not update position"
        )
        T.equal(
            PNC.Network.ClientState.snapshots[localRecord.id].visualState.anim,
            "Walk",
            "compact local refresh did not update visual state"
        )
        T.equal(
            #PNC.Network.ClientState.snapshots[localRecord.id].travel.route,
            1,
            "compact local refresh discarded the detailed travel route"
        )

        returnNilDelta = true
        localRecord.x = 15
        now = 1400
        sync.OnTick()
        T.equal(deltaBuilds, 2, "invalid compact payload was not attempted")
        T.equal(fullBuilds, 2, "invalid compact payload did not fall back to detail")
    end)

    T.test("stealth_discovery_transport", function()
        -- uses shared kernel T
        T.addPackagePaths({ { "ProjectHoomans", "client" } })

        local commandHandler
        local now = 1000
        PNC = {
            Const = {
                CMD_STEALTH_DISCOVERY = "StealthDiscovery",
                STEALTH_INDICATOR_TIMEOUT_MS = 1500,
            },
            Core = { Now = function() return now end },
            Network = { ClientState = {} },
            Client = {
                Internal = {
                    RegisterServerCommand = function(command, handler)
                        T.equal(command, "StealthDiscovery", "registered command")
                        commandHandler = handler
                    end,
                },
            },
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/Networking/PNC_ClientStealthDiscovery.lua"
        )

        T.truthy(commandHandler, "stealth command handler")
        T.truthy(commandHandler({
            sneaking = true,
            hasFollowingColonist = true,
            discovered = false,
            reason = "owner_hidden",
            revision = 2,
            ttlMs = 250,
        }), "initial payload accepted")
        T.equal(PNC.Network.ClientState.stealthDiscovery.discovered, false,
            "hidden payload")
        T.equal(PNC.Network.ClientState.stealthDiscovery.hasFollowingColonist, true,
            "follower gate payload")
        T.equal(PNC.Network.ClientState.stealthDiscovery.expiresAt, 1250,
            "client-relative stealth lease")

        T.falsy(commandHandler({
            sneaking = true,
            hasFollowingColonist = true,
            discovered = true,
            reason = "owner_seen",
            revision = 1,
            ttlMs = 250,
        }), "stale payload accepted")
        T.equal(PNC.Network.ClientState.stealthDiscovery.revision, 2,
            "stale payload replaced state")

        T.truthy(commandHandler({
            sneaking = true,
            hasFollowingColonist = true,
            discovered = true,
            reason = "owner_seen",
            revision = 3,
            ttlMs = 300,
        }), "new payload rejected")
        T.equal(PNC.Network.ClientState.stealthDiscovery.discovered, true,
            "discovery transition")

        PNC.Client.Internal.ResetStealthDiscovery()
        T.equal(PNC.Network.ClientState.stealthDiscovery, nil,
            "stealth state reset")
    end)

    T.test("world_discovery_multiplayer_client_guard", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/WorldDiscovery/")

        isClient = function() return true end
        isServer = function() return false end
        PNC = nil
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return false end,
            },
        }

        local files = {
            "PNC_WorldDiscovery.lua",
            "PNC_WorldDiscovery_Actions.lua",
            "PNC_WorldDiscovery_Entities.lua",
            "PNC_WorldDiscovery_Proximity.lua",
            "PNC_WorldDiscovery_Storage.lua",
            "WorldDiscoveryRadioBroadcasts/PNC_WorldDiscoveryRadioBroadcasts.lua",
            "WorldDiscoveryRadioBroadcasts/PNC_WorldDiscoveryRadioBroadcasts_Api.lua",
            "WorldDiscoveryRadioBroadcasts/PNC_WorldDiscoveryRadioBroadcasts_Context.lua",
            "WorldDiscoveryRadioBroadcasts/PNC_WorldDiscoveryRadioBroadcasts_MessagePacks.lua",
        }

        for index = 1, #files do
            local ok, reason = pcall(dofile, ROOT .. files[index])
            if not ok then
                error("pure multiplayer client loaded " .. files[index] .. ": " .. tostring(reason))
            end
        end

        if rawget(_G, "PNC") ~= nil then
            error("server-only discovery files mutated client PNC state")
        end
    end)

    T.test("world_generation_sp_mp_parity", function()
        -- Dual-topology SP + Delayed-Connect Dedicated MP World Generation Parity smoke.
        -- Proves that both SP (immediate local player) and Dedicated MP (OnServerStarted
        -- with 0 players -> 50 idle ticks -> delayed remote player connect) bootstrap
        -- PsychopatzCore SurvivorWorld, commit AI factions/settlements/groups/actors
        -- with ZERO CORE_GENERATION_REQUIRED failures, and emit replayable
        -- PNC.WorldPopulation.Events.WorldSeedCommitted exactly once.
        -- uses shared kernel T
        local function runTopologyScenario(mode)
            -- Fresh module cache per scenario so SP and Dedicated MP run completely independently.
            for k in pairs(package.loaded) do
                if string.find(k, "^PsychopatzCore/") or string.find(k, "^PNC/") then
                    package.loaded[k] = nil
                end
            end

            local CORE_COMMON = T.path("PsychopatzCore", "common", "")
            local CORE_SHARED = T.path("PsychopatzCore", "shared", "")
            local CORE_SERVER = T.path("PsychopatzCore", "server", "")
            local PNC_SHARED = T.path("ProjectHoomans", "shared", "")
            local PNC_SERVER = T.path("ProjectHoomans", "server", "")
            package.path = table.concat({
                CORE_COMMON .. "?.lua",
                CORE_SHARED .. "?.lua",
                CORE_SERVER .. "?.lua",
                PNC_SHARED .. "?.lua",
                PNC_SERVER .. "?.lua",
                package.path,
            }, ";")

            local eventCallbacks = {}
            local function makeEvent(name)
                eventCallbacks[name] = {}
                return {
                    Add = function(fn) eventCallbacks[name][#eventCallbacks[name] + 1] = fn end,
                    Remove = function(fn)
                        local list = eventCallbacks[name]
                        for i = #list, 1, -1 do
                            if list[i] == fn then table.remove(list, i) end
                        end
                    end,
                    Fire = function(...)
                        local copy = {}
                        for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
                        for i = 1, #copy do copy[i](...) end
                    end,
                }
            end

            Events = {
                OnInitGlobalModData = makeEvent("OnInitGlobalModData"),
                OnServerStarted = makeEvent("OnServerStarted"),
                OnGameStart = makeEvent("OnGameStart"),
                OnCreatePlayer = makeEvent("OnCreatePlayer"),
                OnClientCommand = makeEvent("OnClientCommand"),
                OnServerCommand = makeEvent("OnServerCommand"),
                OnResetLua = makeEvent("OnResetLua"),
                OnSave = makeEvent("OnSave"),
                OnTick = makeEvent("OnTick"),
                OnPreUIDraw = makeEvent("OnPreUIDraw"),
            }

            local modData = {}
            ModData = {
                getOrCreate = function(key)
                    modData[key] = modData[key] or {}
                    return modData[key]
                end,
                get = function(key) return modData[key] end,
            }

            local worldHour = 10
            getGameTime = function()
                return { getWorldAgeHours = function() return worldHour end }
            end
            getCell = function() return nil end
            WorldGenParams = { INSTANCE = { getSeedString = function() return "UNIFIED-PARITY-SEED" end } }
            SandboxVars = { ProjectHoomans = {
                NPCPopulation = 4, SettlementDensity = 4, RoamingGroupDensity = 4,
                PopulationRegeneration = 4, SettlementRegeneration = 4,
                MultiplayerPopulationScaling = 4, PopulationGenerationDistance = 4,
            } }

            local isDedicated = (mode == "DEDICATED_MP")
            isClient = function() return false end
            isServer = function() return isDedicated end

            local hero = {
                id = mode .. "_player",
                getX = function() return 10500 end,
                getY = function() return 9800 end,
                getZ = function() return 0 end,
            }
            local localPlayers = isDedicated and {} or { [0] = hero }
            local onlinePlayers = {}
            getNumActivePlayers = function() return isDedicated and 0 or 1 end
            getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
            getOnlinePlayers = function()
                return {
                    size = function() return #onlinePlayers end,
                    get = function(_, i) return onlinePlayers[i + 1] end,
                }
            end

            -- Minimal in-memory Core storage backend
            PsychopatzCore = nil
            require "PsychopatzCore/00_PsychopatzCore_Init"
            local WorldReadiness = PsychopatzCore.WorldReadiness
            local TickBus = PsychopatzCore.TickBus
            local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
            PsychopatzCore.Actors = CoreActors
            local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
            PsychopatzCore.SurvivorWorld = SurvivorWorld
            local BootstrapServer = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"

            -- Wire clean in-memory Core commit stubs matching CoreSurvivorWorldAdapter contract
            local committedCommunities = {}
            local committedGroups = {}
            local committedFactions = {}
            local committedActors = {}

            local logs = {}
            PNC = {
                Const = { MODULE = "PNC", PRESENCE_LIVE = "live", PRESENCE_ABSTRACT = "abstract" },
                Core = {
                    Now = function() return worldHour * 3600000 end,
                    IsAuthority = function() return true end,
                    DeepCopy = function(v)
                        if type(v) ~= "table" then return v end
                        local out = {}
                        for k, x in pairs(v) do out[k] = PNC.Core.DeepCopy(x) end
                        return out
                    end,
                    Distance = function(x1, y1, x2, y2)
                        local dx, dy = x2 - x1, y2 - y1
                        return math.sqrt(dx * dx + dy * dy)
                    end,
                    ForEachPlayer = function(cb)
                        PsychopatzCore.Players.ForEachAuthorityPlayer(cb)
                    end,
                    LogInfo = function(msg) logs[#logs + 1] = tostring(msg) end,
                    LogWarn = function(msg) logs[#logs + 1] = tostring(msg) end,
                },
                Registry = { Data = {}, Load = function() end, Get = function(id) return committedActors[id] end, MarkDirty = function() end },
                SpatialIndex = { UpdateNPC = function() end },
                GroupNeeds = { Ensure = function() return { hunger = 80, hydration = 80, fatigue = 80 } end },
                FactionArchetypes = {
                    Get = function(id) return ({ settler = true, trader = true, refugee = true, looter = true })[id] and { id = id } or nil end,
                    GetDefaultRole = function() return "resident" end,
                },
                Factions = {
                    Load = function() end,
                    EnsureLoaded = function() return true end,
                    Create = function(spec)
                        local id = spec.id or ("POP_FACTION_" .. tostring(#committedFactions + 1))
                        local f = { id = id, name = spec.name or id, archetypeID = spec.archetypeID or "settler", status = "active", memberIDs = {} }
                        committedFactions[id] = f
                        return true, "created", f
                    end,
                    Get = function(id) return committedFactions[id] end,
                    List = function()
                        local out = {}
                        for _, v in pairs(committedFactions) do out[#out + 1] = v end
                        return out
                    end,
                    IsMobileGroup = function() return false end,
                    GetByArchetype = function() return {} end,
                },
                Communities = {
                    Load = function() end,
                    EnsureLoaded = function() return true end,
                    Get = function(id) return committedCommunities[id] end,
                    List = function()
                        local out = {}
                        for _, v in pairs(committedCommunities) do out[#out + 1] = v end
                        return out
                    end,
                    GetForFaction = function() return {} end,
                },
                AbstractGroups = {
                    Get = function(id) return committedGroups[id] end,
                    List = function()
                        local out = {}
                        for _, v in pairs(committedGroups) do out[#out + 1] = v end
                        return out
                    end,
                },
                AbstractLocations = {
                    _locs = {
                        loc_starter_1 = {
                            id = "loc_starter_1", type = "BUILDING", status = "discovered",
                            x = 10540, y = 9840, z = 0, capacity = 6,
                            tags = { BUILDING = true },
                        },
                    },
                    Get = function(id) return PNC.AbstractLocations._locs[id] end,
                    List = function()
                        local out = {}
                        for _, v in pairs(PNC.AbstractLocations._locs) do out[#out + 1] = v end
                        return out
                    end,
                    DiscoverLoadedNear = function() return 0 end,
                },
                HoomansWorldView = {
                    Registry = { population = { sectors = {}, provenance = {}, siteHistory = {}, history = {} } },
                    Load = function() end,
                    EnsureLoaded = function() return true end,
                    Touch = function() end,
                    Emit = function() end,
                    RegisterListener = function() end,
                    WorldAgeHours = function() return worldHour end,
                },
                DirectorConfig = {
                    Population = {
                        SECTOR_SIZE = 300,
                        ACTIVE_NEIGHBOR_RADIUS = 1,
                        STARTUP_GRACE_HOURS = 1,
                        BOOTSTRAP_RECONCILE_DELAY_HOURS = 0.25,
                        ACTIVE_SECTOR_REFRESH_HOURS = 0.25,
                        GROUP_RECONCILE_HOURS = 0.5,
                        SETTLEMENT_RECONCILE_HOURS = 1.0,
                        GENERATION_QUEUE_HOURS = 0.1,
                        STARTER_RETRY_HOURS = 0.25,
                        INDEX_REPAIR_HOURS = 2.0,
                        COMMUNITY_GROUP_RECONCILE_HOURS = 1.0,
                        RECONCILE_SECTOR_BUDGET = 4,
                        INDEX_REPAIR_BUDGET = 8,
                        CANDIDATE_EVALUATION_BUDGET = 8,
                        HARD_MAX_GENERATION_QUEUE = 32,
                        QUEUE_EXPIRY_HOURS = 12,
                        QUEUE_MAX_ATTEMPTS = 5,
                        QUEUE_RETRY_DELAY_HOURS = 0.25,
                        HARD_MAX_NPC_RECORDS_PER_PUMP = 24,
                        HARD_MAX_SETTLEMENT_CREATIONS_PER_PUMP = 2,
                        HARD_MAX_GROUP_CREATIONS_PER_PUMP = 2,
                        HARD_MAX_SETTLEMENT_CREATIONS_PER_DAY = 8,
                        HARD_MAX_GROUP_CREATIONS_PER_HOUR = 8,
                        STARTER_NPC_RECORD_BUDGET = 16,
                        STARTER_RUNTIME_RETRY_MS = 0,
                        SETTLEMENT_INITIAL_COOLDOWN_HOURS = 4,
                        GROUP_INITIAL_COOLDOWN_HOURS = 2,
                    },
                },
                Scheduler = {
                    RegisterJob = function() end,
                    SetJobEnabled = function() end,
                },
                PopulationSandbox = {
                    Resolve = function()
                        return {
                            enabled = true,
                            populationOption = 4, settlementOption = 4, roamingGroupOption = 4,
                            regenerationOption = 4, settlementRegenerationOption = 4,
                            multiplayerOption = 4, generationDistanceOption = 4,
                            minPlayerGenerationDistance = 10,
                            settlementRegenerationMultiplier = 1,
                            groupRegenerationMultiplier = 1,
                        }
                    end,
                },
                PopulationSectors = {
                    Runtime = {},
                    PlayerPositions = {},
                    Metrics = { mismatches = 0 },
                    RebuildIndexes = function() end,
                    RefreshPlayers = function()
                        PNC.PopulationSectors.PlayerPositions = {}
                        PNC.Core.ForEachPlayer(function(p)
                            PNC.PopulationSectors.PlayerPositions[#PNC.PopulationSectors.PlayerPositions + 1] = {
                                x = p:getX(), y = p:getY(), z = p:getZ(),
                            }
                        end)
                        return #PNC.PopulationSectors.PlayerPositions
                    end,
                    Ensure = function(id)
                        local r = PNC.PopulationSectors.Runtime[id]
                        if not r then
                            r = { id = id, active = true, relevant = true, groupCount = 0, settlementCount = 0 }
                            PNC.PopulationSectors.Runtime[id] = r
                        end
                        return r, r
                    end,
                    ListRelevant = function()
                        local out = {}
                        for _, v in pairs(PNC.PopulationSectors.Runtime) do out[#out + 1] = v end
                        return out
                    end,
                    SetSuppression = function() end,
                    ClearSuppression = function() end,
                    RegisterCommunity = function() end,
                    RegisterGroup = function() end,
                    SetProvenance = function() end,
                    MarkCommitted = function() end,
                    AddHistory = function() end,
                    WorldSeed = function() return 12345, "UNIFIED-PARITY-SEED" end,
                },
                SettlementCandidates = {
                    Metrics = { evaluated = 0 },
                    Rebuild = function() end,
                    Expire = function() end,
                    Release = function() end,
                },
                StarterPopulation = {
                    _pending = true,
                    Initialize = function() end,
                    IsPending = function() return PNC.StarterPopulation._pending end,
                    MarkCommitted = function() PNC.StarterPopulation._pending = false end,
                    Run = function(now)
                        PNC.GenerationQueue.Enqueue("SETTLEMENT", {
                            sectorId = "psector_35_32",
                            priority = 100,
                            qualifier = "STARTER",
                        }, now)
                        PNC.GenerationQueue.Enqueue("GROUP", {
                            sectorId = "psector_35_32",
                            priority = 90,
                            qualifier = "STARTER_GRP",
                        }, now)
                        return true, "starter_queued"
                    end,
                },
                PopulationLog = {
                    Info = function(evt, fields)
                        logs[#logs + 1] = tostring(evt) .. ":" .. tostring(fields and fields.reason or "")
                    end,
                    Warn = function(evt, fields)
                        logs[#logs + 1] = "WARN:" .. tostring(evt) .. ":" .. tostring(fields and fields.reason or "")
                    end,
                },
                PopulationReconciler = {
                    Cursors = { GROUP = 1, SETTLEMENT = 1 },
                    Reconcile = function() return 0 end,
                },
                SurvivorWorldExtensions = {
                    Active = false,
                    ActivateCutover = function()
                        if not BootstrapServer.Completed then
                            return false, "core_survivor_world_not_bootstrapped"
                        end
                        PNC.SurvivorWorldExtensions.Active = true
                        return true, "cutover_active"
                    end,
                    RefreshFromCore = function() return true end,
                },
                CoreSurvivorWorldAdapter = {
                    ReconcileExistingWorld = function() return { failures = {} } end,
                    CanCommitGeneratedPlans = function()
                        if not BootstrapServer.Completed then
                            return false, "core_survivor_world_not_bootstrapped"
                        end
                        if not PNC.SurvivorWorldExtensions.Active then
                            local ok, reason = PNC.SurvivorWorldExtensions.ActivateCutover()
                            if not ok then return false, reason end
                        end
                        CoreActors.DefaultRegistry = CoreActors.DefaultRegistry or CoreActors.NewRegistry()
                        return true, "ready"
                    end,
                    CommitGeneratedCommunityPlan = function(plan)
                        local comm = { id = plan.communityID, factionID = plan.factionID, locationID = plan.locationID }
                        committedCommunities[comm.id] = comm
                        committedFactions[plan.factionID] = committedFactions[plan.factionID] or { id = plan.factionID, status = "active" }
                        for _, aid in ipairs(plan.memberActorIDs or {}) do
                            committedActors[aid] = { id = aid, factionID = plan.factionID }
                        end
                        return comm
                    end,
                    CommitGeneratedGroupPlan = function(plan)
                        local grp = { id = plan.groupID, factionID = plan.factionID }
                        committedGroups[grp.id] = grp
                        committedFactions[plan.factionID] = committedFactions[plan.factionID] or { id = plan.factionID, status = "active" }
                        for _, aid in ipairs(plan.memberActorIDs or {}) do
                            committedActors[aid] = { id = aid, factionID = plan.factionID }
                        end
                        return grp
                    end,
                },
                SettlementGenerator = {
                    Metrics = { attempts = 0, successes = 0, failures = 0, npcRecordsCreated = 0 },
                    Validate = function() return true end,
                    BuildPlan = function(req)
                        return {
                            generationID = "POP_COMMUNITY_0000001",
                            communityID = "POP_COMMUNITY_0000001",
                            factionID = "POP_FACTION_0000001",
                            locationID = "loc_starter_1",
                            sectorID = req.sectorId,
                            initialPopulation = 3,
                            memberActorIDs = { "actor_s1", "actor_s2", "actor_s3" },
                            seed = 101,
                            source = "WORLD_POPULATION",
                        }
                    end,
                },
                GroupGenerator = {
                    Metrics = { attempts = 0, successes = 0, failures = 0, npcRecordsCreated = 0 },
                    Validate = function() return true end,
                    BuildPlan = function(req)
                        return {
                            generationID = "POP_GROUP_0000001",
                            groupID = "POP_GROUP_0000001",
                            factionID = "POP_FACTION_0000002",
                            sectorID = req.sectorId,
                            groupType = "scavenger",
                            memberCount = 2,
                            memberActorIDs = { "actor_g1", "actor_g2" },
                            seed = 202,
                            source = "WORLD_POPULATION",
                        }
                    end,
                },
                Server = { Internal = {}, OnTick = function() end },
                WorldDirector = {
                    Initialize = function(force)
                        return PNC.PopulationDirector.Initialize(force)
                    end,
                },
            }

            require "PNC/Director/Population/PNC_GenerationQueue"
            require "PNC/Director/Population/SettlementGenerator/PNC_SettlementGenerator_Commit"
            require "PNC/Director/Population/GroupGenerator/PNC_GroupGenerator_Commit"
            require "PNC/Director/Population/PNC_PopulationDirector"
            require "PNC/Server/Server/PNC_Server_Lifecycle"

            local seedEvents = {}
            PNC.WorldPopulation.Events.WorldSeedCommitted.Subscribe("test.observer", function(summary)
                seedEvents[#seedEvents + 1] = summary
            end, 10)

            -- Boot server!
            Events.OnServerStarted.Fire()

            if isDedicated then
                -- Must hold cleanly at PERSISTENCE_LOADED with 0 failures during 50 idle ticks!
                T.equal(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
                    "Dedicated MP with 0 players stays at PERSISTENCE_LOADED")
                T.equal(PNC.PopulationDirector.Metrics.queueFailures, 0,
                    "Dedicated MP 0-player startup has 0 queue failures")

                -- Even if a request is explicitly queued before anchor, ReadinessGate holds it cleanly
                PNC.GenerationQueue.Enqueue("GROUP", { sectorId = "psector_35_32", priority = 50, qualifier = "EARLY" }, worldHour)
                PNC.PopulationDirector.ProcessQueues(worldHour)
                T.equal(PNC.PopulationDirector.Metrics.queueFailures, 0,
                    "Pre-anchor queue processing holds request without failing")
                T.equal(PNC.PopulationDirector.Internal.ReadinessGate.HeldCount, 1,
                    "Pre-anchor request held cleanly in WAITING_WORLD_ANCHOR")

                for _ = 1, 50 do
                    TickBus.Pump()
                end
                T.equal(WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
                    "50 idle MP ticks remain cleanly in PERSISTENCE_LOADED")

                -- Remote player joins -> anchor probe fires WORLD_ANCHORED -> SIMULATION_ACTIVE
                onlinePlayers = { hero }
                for _ = 1, 20 do
                    TickBus.Pump()
                end
            end

            T.equal(WorldReadiness.GetStage(), "SIMULATION_ACTIVE", mode .. ": reaches SIMULATION_ACTIVE")
            T.equal(BootstrapServer.Completed, true, mode .. ": Core SurvivorWorld bootstrapped")
            T.equal(PNC.SurvivorWorldExtensions.Active, true, mode .. ": SurvivorWorldExtensions cutover active")

            -- Pump population queues after startup grace
            worldHour = worldHour + 2
            PNC.PopulationDirector.ProcessQueues(worldHour)

            local commCount, grpCount, facCount, actCount = 0, 0, 0, 0
            for _ in pairs(committedCommunities) do commCount = commCount + 1 end
            for _ in pairs(committedGroups) do grpCount = grpCount + 1 end
            for _ in pairs(committedFactions) do facCount = facCount + 1 end
            for _ in pairs(committedActors) do actCount = actCount + 1 end

            T.equal(commCount, 1, mode .. ": starter AI settlement committed")
            T.equal(grpCount, 1, mode .. ": starter AI group committed")
            T.equal(facCount, 2, mode .. ": AI factions committed")
            T.equal(actCount, 5, mode .. ": Core actor records committed")
            T.equal(PNC.PopulationDirector.Metrics.queueFailures, 0, mode .. ": 0 generation failures")
            for i = 1, #logs do
                T.truthy(not string.find(logs[i], "CORE_GENERATION_REQUIRED", 1, true),
                    mode .. ": zero CORE_GENERATION_REQUIRED errors")
            end

            -- Verify WorldSeedCommitted fired exactly once and replays to late subscribers
            T.equal(#seedEvents, 1, mode .. ": WorldSeedCommitted fired exactly once")
            local lateReplay = nil
            PNC.WorldPopulation.Events.WorldSeedCommitted.Subscribe("test.late_dthoomans", function(summary)
                lateReplay = summary
            end, 50)
            T.truthy(lateReplay ~= nil and lateReplay.communityCount == 1,
                mode .. ": WorldSeedCommitted replays immediately to late subscribers")

            return {
                commCount = commCount,
                grpCount = grpCount,
                facCount = facCount,
                actCount = actCount,
                seedCount = #seedEvents,
            }
        end

        local sp = runTopologyScenario("SINGLEPLAYER")
        local mp = runTopologyScenario("DEDICATED_MP")

        T.equal(sp.commCount, mp.commCount, "SP vs MP settlement count parity")
        T.equal(sp.grpCount, mp.grpCount, "SP vs MP group count parity")
        T.equal(sp.facCount, mp.facCount, "SP vs MP faction count parity")
        T.equal(sp.actCount, mp.actCount, "SP vs MP actor count parity")
        T.equal(sp.seedCount, mp.seedCount, "SP vs MP WorldSeedCommitted parity")
    end)

    T.test("world_knowledge_debug_snapshot", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 240
        PNC = { Core = { Now = function() return now end } }
        PsychopatzCore = nil

        T.load("ProjectHoomans", "shared",
            "PNC/WorldKnowledge/PNC_WorldKnowledge.lua")

        local worldKnowledge = PNC.WorldKnowledge
        worldKnowledge.Core.Reset({ maxFacts = 8, maxActors = 8, maxRefs = 4 })
        local fact = worldKnowledge.Publish({
            producer = "test:faction",
            kind = "faction.status",
            subject = { id = "faction-a", kind = "faction" },
            eventID = "collapse-1",
            occurredAt = 220,
            observedAt = 221,
            severity = 1,
            retention = "historical",
            payload = { status = "destroyed", reason = "test" },
        })
        T.truthy(fact, "test fact was not published")
        local aliceRef = worldKnowledge.Core.Acquire("alice", fact.factID, {
            authorized = true,
            provenance = "faction",
            source = "faction_commit",
            acquisitionPath = "faction",
            confidence = 0.95,
            learnedAt = 222,
        })
        T.truthy(aliceRef, "Alice did not acquire the fact")
        local transferred = worldKnowledge.Core.Share("alice", "bob", {
            authorized = true,
            provenance = "told",
            source = "conversation",
            acquisitionPath = "conversation",
            confidence = 0.85,
            now = now,
            max = 1,
        })
        T.equal(#transferred, 1, "authorized share did not transfer one fact")

        T.load("ProjectHoomans", "server",
            "PNC/WorldKnowledge/PNC_WorldKnowledge_Debug.lua")
        local service = PNC.WorldKnowledgeDebug

        local alice = service.BuildSnapshotForPlayer(nil, {
            actorID = "alice", factID = fact.factID, factLimit = 999,
            referenceLimit = 999, candidateLimit = 999, traceLimit = 999,
        })
        T.equal(alice.schema, "PNC.WorldKnowledgeDebug", "debug schema")
        T.equal(alice.limits.facts, 64, "fact limit contract")
        T.equal(alice.metrics.factCount, 1, "ledger metric fact count")
        T.equal(alice.metrics.knownActorCount, 2, "knowledge metric actor count")
        T.truthy(alice.metrics.consumerEvidenceCount > 0,
            "consumer evidence was not projected")
        T.equal(alice.persistence.modDataKey, "PNC.WorldKnowledge",
            "persistence contract key")
        T.falsy(alice.worldState.observed, "unobserved world state was reported")
        T.equal(alice.facts[1].factID, fact.factID, "fact projection")
        T.truthy(alice.actor.known, "Alice knowledge was not reported")
        T.equal(alice.actor.references[1].provenance, "faction",
            "Alice provenance changed")
        T.equal(alice.explanation.provenance, "faction",
            "Alice explanation provenance changed")
        T.equal(alice.context.npcGossip.factRefs[1], fact.factID,
            "Alice gossip fact reference")
        T.truthy(alice.context.npcGossip.statements[1],
            "Alice gossip projection was empty")
        local producerEvidence
        local acquiredEvidence
        for _, evidence in ipairs(alice.consumerEvidence or {}) do
            if evidence.factID == fact.factID
                and evidence.role == "producer"
            then
                producerEvidence = evidence
            elseif evidence.factID == fact.factID
                and evidence.role == "actor_knowledge"
            then
                acquiredEvidence = evidence
            end
        end
        T.equal(producerEvidence.status, "published",
            "producer evidence status")
        T.equal(acquiredEvidence.status, "acquired",
            "actor knowledge consumer evidence status")
        T.equal(#alice.trace, 1, "propagation trace was not bounded and returned")

        local bob = service.BuildSnapshotForPlayer(nil, { actorID = "bob" })
        T.truthy(bob.actor.known, "Bob knowledge was not reported after sharing")
        T.equal(bob.actor.references[1].provenance, "told",
            "Bob was made to appear as a witness")
        T.equal(bob.context.npcGossip.factRefs[1], fact.factID,
            "Bob gossip did not retain the same fact")
        T.equal(bob.explanation, nil,
            "Bob explanation was unexpectedly selected without a fact request")

        local unknown = service.BuildSnapshotForPlayer(nil, { actorID = "charlie" })
        T.falsy(unknown.actor.known, "unknown actor became omniscient")
        T.equal(#unknown.context.npcGossip.statements, 0,
            "unknown actor received baseless gossip")
    end)
end)

return T.finish("networking_sp_mp.networking_sp_mp_charlie")
