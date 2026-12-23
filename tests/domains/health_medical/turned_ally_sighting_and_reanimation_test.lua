-- @allow-fault-injection: isolated unit seam stubs for Phase H5 (3x3 shifted corpse audit recovery, deathMarker bond fields + pre-removal reanimation beat emit, distance/LOS witness selection + multi-witness fallback, and ongoing ZombieObservation visual sighting with PNC_IDCard fallback)
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("health_medical.turned_ally_sighting_and_reanimation", function()
    T.test("H5 3x3 shifted corpse recovery: finds ragdolled corpse 1 tile away and triggers reanimation instead of losing marker", function()
        local now = 10000
        local reanimatedTarget = nil
        local removedMarkers = 0
        local shiftedCorpse = {
            getModData = function()
                return { PNC_DeathMarkerID = "npc_bob", PNC_CorpseToken = "tok_1" }
            end,
            getX = function() return 101.4 end,
            getY = function() return 200.6 end,
            getZ = function() return 0 end,
        }
        local squares = {
            ["100:200:0"] = { corpses = {} },
            ["101:200:0"] = { corpses = { shiftedCorpse } },
        }
        _G.getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    return squares[tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)]
                end,
            }
        end

        local marker = {
            id = "npc_bob",
            name = "Bob Vance",
            x = 100.5, y = 200.5, z = 0,
            corpseToken = "tok_1",
            infected = true,
            ownerOnlineID = 1,
        }
        local markerState = { corpseState = "unresolved", missingSinceAt = 0 }

        PNC = {
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
            },
            Const = { DEATH_MARKER_MISSING_GRACE_MS = 5000, CORPSE_AUDIT_BATCH_SIZE = 12 },
            BodyLifecycle = {
                IsReanimationDue = function() return true end,
                SpawnReanimatedZombie = function(rec, corpse)
                    reanimatedTarget = { rec = rec, corpse = corpse }
                    return true
                end,
                Internal = {
                    registry = function()
                        return {
                            GetDeathMarkerRuntime = function() return markerState end,
                            RemoveDeathMarker = function() removedMarkers = removedMarkers + 1 end,
                        }
                    end,
                    ensureRuntime = function() return markerState end,
                    forEachCorpse = function(sq, fn)
                        for i = 1, #(sq.corpses or {}) do fn(sq.corpses[i]) end
                    end,
                    stampCorpse = function() end,
                    removeCorpse = function() end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_CorpseAudit.lua")

        PNC.BodyLifecycle.Internal.auditCorpseRecord(marker)
        T.truthy(reanimatedTarget ~= nil and reanimatedTarget.corpse == shiftedCorpse,
            "3x3 corpse audit recovers shifted corpse 1 tile away and spawns reanimated zombie")
        T.equal(removedMarkers, 0, "does not falsely mark shifted corpse missing or drop death marker")
        T.equal(marker.x, 101.4, "syncs marker X to recovered corpse tile")
        T.equal(marker.y, 200.6, "syncs marker Y to recovered corpse tile")
    end)

    T.test("H5 witness selection with distance+LOS+fallback and ongoing ZombieObservation sighting (PNC_ReanimatedFrom + PNC_IDCard fallback)", function()
        local now = 25000
        local emittedPayloads = {}

        local victim = {
            id = "npc_sarah",
            name = "Sarah Patz",
            x = 50, y = 50, z = 0,
            factionID = "fac_camp",
            ownerOnlineID = 1,
        }
        -- Witness 1 is incapacitated (must be skipped); Witness 2 is close with LOS but fails first Emit;
        -- Witness 3 is close fallback squadmate who succeeds; Witness 4 is 30 tiles away (too far).
        local wIncap = { id = "npc_incap", name = "Incap", alive = true, x = 51, y = 50, z = 0, factionID = "fac_camp", health = { state = "incapacitated" } }
        local wFail = { id = "npc_locked", name = "Locked", alive = true, x = 52, y = 50, z = 0, factionID = "fac_camp", health = { state = "normal" } }
        local wOk = { id = "npc_wally", name = "Wally", alive = true, x = 54, y = 50, z = 0, factionID = "fac_camp", ownerOnlineID = 1, health = { state = "normal" } }
        local wFar = { id = "npc_far", name = "Far", alive = true, x = 85, y = 50, z = 0, factionID = "fac_camp", health = { state = "normal" } }

        local emitCalls = 0
        PNC = {
            Core = { Now = function() return now end },
            SpatialIndex = {
                QueryNPCs = function() return { wIncap, wFail, wOk, wFar } end,
            },
            Perception = {
                CanSeeWorldObject = function(rec) return rec.id == "npc_locked" or rec.id == "npc_wally" end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    RegisterHook = function() end,
                    IsNearAnyPlayer = function() return true end,
                    Emit = function(eventName, payload)
                        emitCalls = emitCalls + 1
                        if payload.anchor.id == "npc_locked" then
                            return false, "scene_locked"
                        end
                        emittedPayloads[#emittedPayloads + 1] = { event = eventName, payload = payload }
                        return true, "delivered"
                    end,
                },
            },
        }
        T.load("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_TragedyAndReanimation.lua")

        local ok, res = PNC.ConvoEngine.DialogueBeats.OnNPCReanimated(victim, { id = "z_sarah" }, now)
        T.equal(ok, true, "OnNPCReanimated succeeds via multi-witness fallback")
        T.equal(#emittedPayloads, 1, "emits one reanimation beat")
        T.equal(emittedPayloads[1].payload.anchor.id, "npc_wally",
            "skips incapacitated witness and falls back past scene-locked witness to Wally")
        T.equal(emittedPayloads[1].payload.bondTier, "squad",
            "resolves squad bondTier via preserved factionID/ownerOnlineID")

        -- Now test ongoing visual sighting via PNC_ZombieObservation with PNC_IDCard fallback (ModData stripped on chunk reload).
        local cardOnlyModData = {}
        local idCardItem = {
            getModData = function()
                return {
                    PNC_IDCard = true,
                    PNC_IDCardNPCId = "npc_carroll",
                    PNC_IDCardNPCName = "Carroll Patz",
                    PNC_IDCardFactionId = "fac_camp",
                }
            end,
        }
        local turnedZombie = {
            getModData = function() return cardOnlyModData end,
            getX = function() return 55 end,
            getY = function() return 51 end,
            getZ = function() return 0 end,
            getInventory = function()
                return {
                    getItems = function()
                        return {
                            size = function() return 1 end,
                            get = function(_, idx) return idx == 0 and idCardItem or nil end,
                        }
                    end,
                }
            end,
        }
        local sightedCalls = {}
        PNC = {
            Core = { Now = function() return now end },
            Const = { PRESENCE_LIVE = "live", ZOMBIE_TARGET_RADIUS = 12, COMBAT_HORDE_RADIUS = 5.5, COMBAT_HORDE_COUNT = 4 },
            Perception = {
                CountZombiesInFrame = function() return 1 end,
                GetVisibleZombieEntries = function()
                    return { { zombie = turnedZombie, visible = true, distSq = 4 } }
                end,
            },
            ConvoEngine = {
                DialogueBeats = {
                    OnNPCReanimated = function(vic, zObj, at, opts)
                        sightedCalls[#sightedCalls + 1] = { victim = vic, zombie = zObj, at = at, opts = opts }
                        return true
                    end,
                },
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_ZombieObservation.lua")

        local observer = {
            id = "npc_wally",
            alive = true,
            presenceState = "live",
            x = 54, y = 50, z = 0,
            factionID = "fac_camp",
            health = { state = "normal" },
            runtime = {},
        }
        PNC.ZombieObservation.ObserveRecord(observer, now)
        T.equal(#sightedCalls, 1, "ZombieObservation spots turned ally via PNC_IDCard fallback and triggers OnNPCReanimated")
        T.equal(sightedCalls[1].victim.id, "npc_carroll", "recovers turned ally ID from persistent PNC_IDCard")
        T.equal(sightedCalls[1].victim.name, "Carroll Patz", "recovers turned ally name from persistent PNC_IDCard")
        T.equal(sightedCalls[1].opts.forcedSpeaker, observer, "passes spotting NPC as forcedSpeaker")
        T.equal(cardOnlyModData.PNC_ReanimatedFrom, "npc_carroll", "caches resolved identity back onto zombie ModData")

        -- Repeating observation does not re-trigger duplicate beat for the same seen turned ally.
        observer.runtime.zombieObservation.expiresAt = 0
        PNC.ZombieObservation.ObserveRecord(observer, now + 1000)
        T.equal(#sightedCalls, 1, "per-NPC seenReanimatedIds prevents repeat spam for already-spotted turned ally")
    end)
end)

T.finish("health_medical.turned_ally_sighting_and_reanimation")
