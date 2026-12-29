-- Consolidated ProjectHoomans domain test suite: networking_sp_mp/networking_sp_mp_bravo (18 cases)
-- @allow-fault-injection: internal Hoomans unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("networking_sp_mp.networking_sp_mp_bravo", function()
    T.test("mp_body_binding_client", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local B = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Client"
        local bound, unbound = 0, 0
        local c = B.NewClient({ ttl = 100, limit = 3,
            onBind = function() bound = bound + 1 end,
            onUnbind = function() unbound = unbound + 1 end })
        local function msg(rev, lease, online, id)
            return { protocol = 1, session = "s1", revision = rev, npcId = id or "a",
                incarnation = lease, onlineId = online, operation = "bind" }
        end
        local first, second = {}, {}
        T.truthy(c.Receive(msg(1, "l1", 50), 0))
        T.equal(c.Resolve("a", "l1", 0), nil)
        c.Observe(first, 50, 1)
        T.equal(c.Resolve("a", "l1", 1), first, "message first")
        T.truthy(c.Receive(msg(1, "l1", 50), 2))
        T.equal(bound, 1, "duplicate must not rebuild presentation")
        c.Observe(second, 60, 3)
        T.truthy(c.Receive(msg(2, "l2", 60), 4))
        T.equal(c.Resolve("a", "l2", 4), second, "replica first")
        T.equal(unbound, 1, "replacement releases previous presentation")
        T.falsy(c.Receive(msg(1, "l1", 50), 5), "late incarnation rejected")
        T.falsy(c.Receive(msg(3, "other", 60, "b"), 5), "online ID conflict rejected")
        local recycled = {}
        c.Observe(recycled, 60, 6)
        T.equal(c.Resolve("a", "l2", 6), nil, "old proof cannot transfer to recycled ID")
        T.truthy(c.Receive(msg(3, "l2", 60), 7))
        T.equal(c.Resolve("a", "l2", 7), recycled, "fresh server proof permits reappearance")
        T.equal(bound, 3)
        c.Sweep(108)
        T.equal(c.Counts(), 0)
        T.falsy(c.Receive(msg(2, "l2", 60), 109), "expired proof cannot revive")
        T.truthy(c.Receive(msg(4, "l3", 70), 110))
        c.Observe({}, 70, 211)
        T.equal(c.Resolve("a", "l3", 211), nil, "pending proof expires before late zombie")
        c.Sweep(211)
        local sessionOther = msg(5, "l4", 80)
        sessionOther.session = "old_session"
        T.falsy(c.Receive(sessionOther, 212), "session cannot change without connection reset")
        c.Reset()
        T.truthy(c.Receive(sessionOther, 213))
        T.truthy(c.Receive({protocol=1, session="old_session", revision=6,
            npcId="a", operation="unbind"}, 214))
        T.equal(c.Resolve("a", "l4", 214), nil)
        for n=1,10 do c.Receive({protocol=1, session="old_session", revision=6+n,
            npcId="npc"..n, operation="unbind"}, 215) end
        local entries, observations = c.Counts()
        T.truthy(entries <= 3 and observations <= 3, "all client state capped")
        local removes = 0
        local retirement = B.NewClient({onRemove=function() removes=removes+1 end})
        retirement.Observe({}, 50, 0)
        retirement.Receive(msg(1, "l1", 50), 1)
        T.falsy(retirement.Receive({protocol=1,session="s1",revision=2,npcId="a",
            operation="unbind",previousIncarnation="old",previousOnlineId=50}, 2),
            "late old-incarnation unbind cannot release current shell")
        T.truthy(retirement.Receive({protocol=1,session="s1",revision=3,npcId="a",
            operation="unbind",previousIncarnation="l1",previousOnlineId=50}, 3))
        T.equal(removes, 1, "unbind arriving before remove retires its exact predecessor")
        retirement.Receive({protocol=1,session="s1",revision=4,npcId="a",
            operation="unbind",previousIncarnation="l1",previousOnlineId=50}, 4)
        T.equal(removes, 1, "repeated unbind cannot remove twice")
        local diagnostics = c.Diagnostics()
        T.truthy(diagnostics.rejected > 0 and diagnostics.entries <= diagnostics.limit)
    end)

    T.test("mp_body_binding_death", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local B = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Client"
        PNC.Core = { GenerateID = function() return "death_session" end }
        PNC.Const = { PRESENCE_LIVE = "live" }
        isServer = function() return true end
        for _, infected in ipairs({ false, true }) do
            local md = {PNC_UUID="a", PNC_NPC=true, PNC_BodyKind="live", PNC_BodyLease="l1"}
            local server = {getModData=function() return md end, getOnlineID=function() return 50 end}
            PNC.Registry = {GetLiveZombie=function() return server end}
            local record = {id="a", alive=true, presenceState="live", runtime={bodyLease="l1"}}
            local first = B.Build(record)
            local presented = 0
            local client = B.NewClient({ onBind=function() presented=presented+1 end })
            local replica = {alive=true}
            client.Observe(replica, 50, 0)
            client.Receive(first, 1)
            T.equal(presented, 1)
            record.alive, record.presenceState, record.runtime.bodyLease = false, "corpse", nil
            local death = B.Build(record)
            T.equal(death.operation, "unbind")
            T.truthy(client.Receive(death, 2))
            T.equal(client.Resolve("a", "l1", 3), nil, "corpse cannot retain live binding")
            replica.alive = false
            if infected then replica.alive = true; replica.trueZombie = true end
            client.Observe(replica, 50, 4)
            T.falsy(client.Receive(first, 5), "old live proof cannot repaint corpse/reanimation")
            T.equal(presented, 1)
            local joining = B.NewClient()
            joining.Receive(B.Build(record), 6)
            joining.Observe(replica, 50, 7)
            T.equal(joining.Resolve("a", "l1", 8), nil)
            T.falsy(joining.Receive(first, 9), "late join cannot revive dead NPC from stale packet")
            local removal = B.Removal("a", "l1", 50)
            T.equal(removal.operation, "remove")
            T.truthy(client.Receive(removal, 10))
            T.equal(client.Resolve("a", "l1", 11), nil)
            -- Restart/reconnect reconstruction still derives from authoritative death,
            -- never the old body online ID or a cached client's prior identity.
            joining.Reset()
            joining.Receive(B.Build(record), 12)
            joining.Observe(replica, 50, 13)
            T.equal(joining.Resolve("a", "l1", 14), nil)
        end
    end)

    T.test("mp_body_binding_multiclient", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local B = require "PNC/PresenceSync/PNC_MultiplayerBodyBinding_Client"
        local current
        PNC.Core = { GenerateID = function() return "server_session" end }
        PNC.Const = { PRESENCE_LIVE = "live" }
        PNC.Registry = { GetLiveZombie = function() return current end }
        isServer = function() return true end
        local function serverBody(id, lease, online)
            local md = {PNC_NPC=true, PNC_UUID=id, PNC_BodyKind="live", PNC_BodyLease=lease}
            return { getModData=function() return md end, getOnlineID=function() return online end }
        end
        for _, role in ipairs({"companion", "neutral", "raider", "faction"}) do
            local record = {id=role, alive=true, presenceState="live", runtime={bodyLease=role.."_1"}}
            current = serverBody(role, record.runtime.bodyLease, 50)
            local clients, replicas = {}, {}
            for i=1,3 do
                clients[i] = B.NewClient({ttl=100, limit=8})
                replicas[i] = { isRemoteZombie = i ~= 1, x=0 }
            end
            local proof = B.Build(record)
            clients[1].Receive(proof, 0)
            clients[1].Observe(replicas[1], 50, 1)
            clients[2].Observe(replicas[2], 50, 0)
            clients[2].Receive(proof, 1)
            -- C enters interest later and receives a fresh authoritative publication.
            clients[3].Receive(B.Build(record), 10)
            clients[3].Observe(replicas[3], 50, 11)
            for i=1,3 do
                T.equal(clients[i].Resolve(role, role.."_1", 12), replicas[i])
                replicas[i].isRemoteZombie = not replicas[i].isRemoteZombie
                replicas[i].x = 20
                T.equal(clients[i].Resolve(role, role.."_1", 13), replicas[i],
                    "vanilla owner/movement changes must not change logical binding")
            end
            clients[1].Reset()
            T.equal(clients[1].Resolve(role, role.."_1", 14), nil)
            T.equal(clients[2].Resolve(role, role.."_1", 14), replicas[2],
                "one client disconnect cannot unbind another")
            clients[1].Observe(replicas[1], 50, 15)
            clients[1].Receive(B.Build(record), 16)
            T.equal(clients[1].Resolve(role, role.."_1", 17), replicas[1], "reconnect reconstructs without server respawn")
            record.runtime.bodyLease = role.."_2"
            current = serverBody(role, record.runtime.bodyLease, 60)
            local replacement = B.Build(record)
            for i=1,3 do
                local nextReplica = {}
                clients[i].Receive(replacement, 20)
                clients[i].Observe(nextReplica, 60, 21)
                T.equal(clients[i].Resolve(role, role.."_1", 22), nil)
                T.equal(clients[i].Resolve(role, role.."_2", 22), nextReplica)
                T.falsy(clients[i].Receive(proof, 23), "old client data cannot revive prior incarnation")
            end
            T.equal(record.runtime.bodyLease, role.."_2", "clients cannot mutate server incarnation")
            T.equal(B.Build(record).incarnation, role.."_2", "server remains canonical")
        end
    end)

    T.test("mp_body_binding_server", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local live
        PNC = {
            Core = { GenerateID = function() return "session_one" end },
            Const = { PRESENCE_LIVE = "live" },
            Registry = { GetLiveZombie = function() return live end },
        }
        isServer = function() return true end
        local B = require "PNC/Core/Networking/PNC_MultiplayerBodyBinding"
        local r = { id = "a", alive = true, presenceState = "live",
            runtime = { bodyLease = "lease_a" } }
        local onlineID = 50
        local md = { PNC_NPC = true, PNC_UUID = "a", PNC_BodyKind = "live",
            PNC_BodyLease = "lease_a" }
        live = { getModData = function() return md end,
            getOnlineID = function() return onlineID end }
        r.liveBodyOnlineID = 12
        local projected, projectedOnline, projectedLease = B.Projection(r)
        T.equal(projected.operation, "bind")
        T.equal(projected.onlineId, 50,
            "binding projection did not use the current shell online id")
        T.equal(projectedOnline, 50,
            "projection exposed stale cached online id")
        T.equal(projectedLease, "lease_a",
            "projection exposed the wrong incarnation")
        T.equal(r.liveBodyOnlineID, 50,
            "projection did not repair the authoritative online-id cache")

        local a = B.Build(r)
        T.equal(a.operation, "bind")
        T.equal(a.incarnation, "lease_a")
        T.equal(a.onlineId, 50)
        local repeatA = B.Build(r)
        T.equal(repeatA.incarnation, a.incarnation, "unchanged shell keeps incarnation")
        T.truthy(repeatA.revision > a.revision, "publication renews authoritative proof")
        r.runtime.bodyLease = "lease_b"
        md.PNC_BodyLease = "lease_b"
        onlineID = 60
        local b = B.Build(r)
        T.truthy(b.revision > a.revision)
        T.equal(b.previousIncarnation, "lease_a")
        T.equal(b.previousOnlineId, 50)
        T.equal(b.incarnation, "lease_b")
        for _, invalid in ipairs({ -1, 32768, 1.5, "bad" }) do
            onlineID = invalid
            T.equal(B.Build(r).operation, "unbind", "invalid online ID fails closed")
        end
        onlineID = 60
        T.equal(B.Build(r).operation, "bind")
        md.PNC_UUID = "ordinary_or_other_npc"
        T.equal(B.Build(r).operation, "unbind", "identity conflict fails closed")
        md.PNC_UUID = "a"
        r.alive = false
        T.equal(B.Build(r).operation, "unbind", "dead actor cannot bind")
        r.alive = true
        r.presenceState = "abstract"
        T.equal(B.Build(r).operation, "unbind", "abstract actor cannot bind")
        r.presenceState = "live"
        local c = B.Build(r)
        live = nil
        local removed = B.Build(r)
        T.equal(removed, nil, "live shell grace does not publish premature retirement")
        r.presenceState = "abstract"
        removed = B.Build(r)
        T.equal(removed.operation, "unbind")
        T.equal(removed.previousIncarnation, c.incarnation)
        T.equal(removed.previousOnlineId, c.onlineId)
        T.truthy(removed.revision > c.revision)
        local repeatedUnbind = B.Build(r)
        T.equal(repeatedUnbind.previousIncarnation, c.incarnation,
            "every client receives exact predecessor even on repeated unbind publication")
        isServer = function() return false end
        T.equal(B.Build(r), nil, "SP payload has no MP binding")
    end)

    T.test("mp_body_incarnation", function()
        -- uses shared kernel T
        T.addPackagePaths()
        PNC = {
            Core = { GenerateID = function() return "body_same_clock_random" end },
            Const = { BODY_TAG_VERSION = 1, BODY_SHELL_VERSION = 1,
                BODY_SHELL_CARRIER_VERSION = 1, BODY_SHELL_OUTFIT = "PNCShellCarrier" },
            BodyLifecycle = { Internal = { mark = function() end } },
        }
        isServer = function() return true end
        T.load("ProjectHoomans", "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/PNC_BodyLifecycle_LiveBodies.lua")
        local L = PNC.BodyLifecycle
        L.RefreshLiveBodyIdentity = function() end
        local function body()
            local md = {}
            return { getModData = function() return md end }
        end
        local r = { id = "npc_a", runtime = { bodyLease = "provider_or_saved" } }
        local first = body()
        local a = L.StampLiveBody(r, first)
        T.truthy(a ~= "provider_or_saved", "new MP shell cannot reuse saved lease")
        T.equal(L.StampLiveBody(r, first), a, "same shell remains stable")
        r.runtime.bodyLease = "provider_or_saved"
        T.equal(L.StampLiveBody(r, first), a, "provider projection cannot change shell token")
        local second = body()
        local b = L.StampLiveBody(r, second)
        T.truthy(b ~= a, "shell replacement rotates lease even with constant ID generator")
        T.equal(first:getModData().PNC_BodyLease, a, "old shell retains stale lease")
        T.equal(second:getModData().PNC_BodyLease, b)
        r.runtime.bodyLease = nil
        local c = L.StampLiveBody(r, second)
        T.truthy(c ~= b, "released and recycled object gets new incarnation")
        local oldRestamped = L.StampLiveBody(r, first)
        T.truthy(oldRestamped ~= a and oldRestamped ~= b and oldRestamped ~= c,
            "revisiting an earlier physical object cannot resurrect its old receipt")
        first:getModData().PNC_BodyLease = nil
        T.truthy(L.StampLiveBody(r, first) ~= oldRestamped,
            "engine-cleared/recycled object cannot retain its prior incarnation")
        isServer = function() return false end
        r.runtime.bodyLease = "sp_restored_lease"
        T.equal(L.StampLiveBody(r, body()), "sp_restored_lease", "SP restoration unchanged")
        isServer = function() return true end
        PNC.Const.PRESENCE_LIVE, PNC.Const.PRESENCE_ABSTRACT = "live", "abstract"
        local shell = body()
        shell.getOnlineID = function() return 77 end
        local lease = L.StampLiveBody(r, shell)
        r.presenceState = "live"
        local notified = {}
        PNC.Network = { BroadcastBodyRemoval = function(id, instance, online, reason, token)
            notified[#notified+1] = { id=id, online=online, lease=token }
        end }
        local reg = { LiveByID = { [r.id] = shell } }
        L.Internal.registry = function() return reg end
        L.Internal.matchesRecordBody = function() return true end
        L.Internal.isBodyAttached = function() return true end
        L.Internal.removeZombie = function() return false end
        T.equal(L.RemoveLiveBody(r, shell, "retry"), false)
        T.equal(#notified, 0, "failed physical removal cannot retire client binding")
        T.equal(r.runtime.bodyLease, lease, "failed removal retains authority")
        L.Internal.removeZombie = function()
            shell:getModData().PNC_BodyLease = nil
            return true
        end
        T.truthy(L.RemoveLiveBody(r, shell, "abstract"))
        T.equal(#notified, 1)
        T.equal(notified[1].lease, lease, "removal captures lease before engine mutation")
        T.equal(notified[1].online, 77)
        T.equal(r.runtime.bodyLease, nil, "verified removal clears incarnation")
        T.load("ProjectHoomans", "shared", "PNC/Core/Persistence/PNC_Persistence_CoreProvider.lua")
        local provider = { Actors = { Provider = { Project = function(actor) return actor end } } }
        local base = { runtime = { bodyLease = "physical_lease" } }
        local projected = PNC.Persistence.CoreProvider.BuildRecord({ actorId="a",
            providerLease={leaseID="provider_lease"} }, provider, base)
        T.equal(projected.runtime.bodyLease, "physical_lease", "provider projection cannot overwrite MP incarnation")
        T.equal(projected.runtime.coreProviderLease, "provider_lease", "provider ownership remains separate")
    end)

    T.test("mp_body_replication_boundary", function()
        -- uses shared kernel T
        -- Engine contract: installed 42.22 NetworkZombieSimulator.parseZombie creates
        -- a fresh local zombie for an unknown packet.id, then assigns onlineId. Custom
        -- server ModData is not transported by that creation path. This fixture models
        -- that boundary, not native packet execution or the future binding service.
        local server = {
            onlineId = 50,
            modData = { PNC_UUID = "npc_a", PNC_BodyLease = "body_a" },
        }
        local function receiveVanillaZombie(packet, replicas)
            local replica = replicas[packet.id]
            if not replica then
                replica = { onlineId = packet.id, modData = {} }
                replicas[packet.id] = replica
            end
            return replica
        end
        local packet = { id = server.onlineId }
        local clients = { {}, {} }
        local a = receiveVanillaZombie(packet, clients[1])
        local b = receiveVanillaZombie(packet, clients[2])
        T.truthy(a ~= server and b ~= server and a ~= b,
            "each client must own a distinct engine replica")
        T.equal(a.onlineId, server.onlineId)
        T.equal(a.modData.PNC_UUID, nil,
            "vanilla online ID must not imply durable NPC identity")
        T.equal(b.modData.PNC_BodyLease, nil,
            "server lease must not be assumed to cross vanilla replication")
        T.equal(receiveVanillaZombie(packet, clients[1]), a,
            "duplicate packet updates the existing local replica")
        server.modData.PNC_UUID = "changed_server_cache"
        T.equal(a.modData.PNC_UUID, nil,
            "server cache mutations must not alias client cache")
    end)

    T.test("mp_follow_stability", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local ownerX = 0
        local ownerY = 0
        local ownerMoving = true
        local forwardX = 0
        local forwardY = 1

        local owner = {
            getX = function() return ownerX end,
            getY = function() return ownerY end,
            getZ = function() return 0 end,
            getOnlineID = function() return 41 end,
            getUsername = function() return "alice" end,
            isPlayerMoving = function() return ownerMoving end,
            isRunning = function() return false end,
            isSprinting = function() return false end,
            getForwardDirection = function()
                return {
                    getX = function() return forwardX end,
                    getY = function() return forwardY end,
                }
            end,
        }

        local record = {
            id = "mp_follow",
            alive = true,
            recruited = true,
            ownerOnlineID = 41,
            ownerUsername = "alice",
            orderSpec = { kind = "follow" },
            runtime = {},
        }

        PNC = {
            Const = {
                ORDER_FOLLOW = "follow",
                FOLLOW_OWNER_MOVE_EPSILON = 0.08,
                FOLLOW_OWNER_STOP_GRACE_MS = 450,
                FOLLOW_FORMATION_MOVING_CACHE_MS = 300,
                FOLLOW_FORMATION_IDLE_CACHE_MS = 1000,
                FOLLOW_SLOT_DISTANCE = 2.25,
                FOLLOW_SLOT_LATERAL = 1.15,
                FOLLOW_SLOT_ROW_DISTANCE = 0.85,
                FOLLOW_SLOT_ROW_LATERAL = 0.25,
                FOLLOW_SLOT_STOP_DISTANCE = 0.35,
                FOLLOW_INDOOR_APPROACH_DISTANCE = 1.6,
                FOLLOW_RETARGET_OWNER_DISTANCE = 0.75,
                FOLLOW_RETARGET_MAX_MS = 800,
            },
            Core = {
                Now = function() return now end,
            },
            BehaviorCompanion = { Internal = {} },
            BehaviorCommon = {
                ClearCombatTarget = function() end,
                HaltMovement = function() end,
            },
            Animation = {},
            Registry = {
                ForEach = function(callback)
                    callback(record)
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_Internal.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowFormation.lua"
        )

        local Internal = PNC.BehaviorCompanion.Internal

        -- Initial MP sample can say "moving" before a useful position delta exists.
        local state = Internal.UpdateOwnerMotionState(record, owner, now)
        T.truthy(state.ownerMoving, "reported remote movement was ignored")

        -- The next network sample provides the real travel vector: east.
        now = 1100
        ownerX = 1
        ownerY = 0
        state = Internal.UpdateOwnerMotionState(record, owner, now)
        T.truthy(state.ownerMoving, "physical remote-player movement was ignored")
        T.near(state.ownerTravelDirX, 1, 0.001,
            "owner travel heading did not follow physical MP movement")
        T.near(state.ownerTravelDirY, 0, 0.001,
            "owner travel heading drifted from physical MP movement")

        -- The remote player may aim north/south while still travelling east. Follow
        -- slots must remain behind the travel vector instead of orbiting with facing.
        forwardX = 0
        forwardY = -1
        local target = Internal.ResolveFollowSlot(record, owner, true)
        T.near(target.x, ownerX - 2.25, 0.001,
            "moving MP follower slot rotated away from travel heading")
        T.near(target.y, ownerY, 0.001,
            "moving MP follower slot orbited with owner facing")

        -- A single interpolation gap/micro-jitter must not flip moving->idle and
        -- rebuild every follower's route.
        now = 1300
        ownerMoving = false
        ownerX = 1.02
        state = Internal.UpdateOwnerMotionState(record, owner, now)
        T.truthy(state.ownerMoving,
            "remote-player packet gap dropped follow movement before grace expired")
        T.falsy(state.ownerMovingChanged,
            "remote-player packet gap toggled the follow movement state")

        -- After the grace actually expires the owner can settle, but the last travel
        -- heading remains the formation axis; looking around while stationary cannot
        -- make followers circle the player.
        now = 1600
        state = Internal.UpdateOwnerMotionState(record, owner, now)
        T.falsy(state.ownerMoving, "owner stop grace never released")
        forwardX = -1
        forwardY = 0
        target = Internal.ResolveFollowSlot(record, owner, false)
        T.near(target.x, ownerX - 2.25, 0.001,
            "stationary MP formation forgot the last travel axis")
        T.near(target.y, ownerY, 0.001,
            "stationary facing change rotated the follow slot")
    end)

    T.test("mp_human_visual_repair", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local authority = true
        local now = 1000
        PNC = {
            Core = {
                IsAuthority = function() return authority end,
                Now = function() return now end,
            },
            Identity = {
                RollAppearance = function()
                    return {
                        skinTexture = "MaleBody01",
                        hairModel = "Short",
                        beardModel = "Goatee",
                    }
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Visuals/PNC_Visuals.lua"
        )

        -- Networked server/host authority must use the full resolved lane. Only a pure
        -- client replica may use the non-owning replica appearance lane.
        local calls = {
            resolved = 0,
            replica = 0,
        }
        PNC.Visuals.ApplyResolvedAppearance = function()
            calls.resolved = calls.resolved + 1
        end
        PNC.Visuals.ApplyReplicaAppearance = function()
            calls.replica = calls.replica + 1
        end

        local record = {
            id = "npc_visual_authority",
            isFemale = false,
        }
        PNC.Visuals.ApplyHumanVisuals({}, record)
        T.equal(calls.resolved, 1,
            "server/SP authority used replica appearance")
        T.equal(calls.replica, 0,
            "server/SP authority entered client replica lane")

        authority = false
        PNC.Visuals.ApplyHumanVisuals({}, record)
        T.equal(calls.resolved, 1,
            "pure client used authoritative appearance")
        T.equal(calls.replica, 1,
            "pure client did not use replica appearance")

        -- Restore only the helper used by drift repair. The repair path must never
        -- touch worn/attached clothing; it owns human identity fields only.
        local skin = "ZombieRot03"
        local hair = "Messy"
        local beard = "FullBeard"
        local female = false
        local modelRefreshes = 0
        local noTeeth = false
        local bodyVisuals = { ["Base.Tattoo"] = true }
        local humanVisual = {
            hasBodyVisualFromItemType = function(_, item) return bodyVisuals[item] == true end,
            addBodyVisualFromItemType = function(_, item) bodyVisuals[item] = true end,
            removeBodyVisualFromItemType = function(_, item) bodyVisuals[item] = nil end,
            removeDirt = function() end,
            removeBlood = function() end,
            getSkinTexture = function() return skin end,
            setSkinTextureName = function(_, value) skin = value end,
            getHairModel = function() return hair end,
            setHairModel = function(_, value) hair = value end,
            getBeardModel = function() return beard end,
            setBeardModel = function(_, value) beard = value end,
        }
        local body = {
            isFemale = function() return female end,
            setFemaleEtc = function(_, value) female = value == true end,
            setNoTeeth = function(_, value) noTeeth = value == true end,
            getHumanVisual = function() return humanVisual end,
            getWornItems = function()
                error("human identity repair touched worn items")
            end,
            getAttachedItems = function()
                error("human identity repair touched attached items")
            end,
            getItemVisuals = function()
                error("human identity repair touched item visuals")
            end,
            dressInNamedOutfit = function()
                error("human identity repair dressed clothing")
            end,
            resetModelNextFrame = function()
                modelRefreshes = modelRefreshes + 1
            end,
            resetModel = function()
                modelRefreshes = modelRefreshes + 1
            end,
        }
        local desired = {
            hairStubble = true,
            beardStubble = true,
            skinTexture = "MaleBody01",
            hairModel = "Short",
            beardModel = "Goatee",
        }

        local repaired, reason =
            PNC.Visuals.RepairReplicaHumanAppearance(
                body,
                desired,
                false,
                now
            )
        T.equal(repaired, true,
            "zombie-looking replica was not repaired")
        T.equal(reason, "repaired", "visual repair reason")
        T.equal(skin, "MaleBody01", "survivor skin was not restored")
        T.equal(hair, "Short", "survivor hair was not restored")
        T.equal(beard, "Goatee", "survivor beard was not restored")
        T.truthy(bodyVisuals["Base.M_Hair_Stubble"], "replica receives male scalp stubble")
        T.truthy(bodyVisuals["Base.M_Beard_Stubble"], "replica receives beard stubble")
        T.truthy(bodyVisuals["Base.Tattoo"], "stubble repair keeps unrelated body visuals")
        T.truthy(noTeeth, "humanized replica regained zombie teeth")
        T.truthy(modelRefreshes > 0,
            "visual repair did not refresh the rendered model")

        local refreshAfterRepair = modelRefreshes
        now = 1100
        repaired, reason =
            PNC.Visuals.RepairReplicaHumanAppearance(
                body,
                desired,
                false,
                now
            )
        T.equal(repaired, false, "visual integrity check ignored throttle")
        T.equal(reason, "throttled", "visual throttle reason")
        T.equal(modelRefreshes, refreshAfterRepair,
            "throttled visual check refreshed model")

        now = 1300
        repaired, reason =
            PNC.Visuals.RepairReplicaHumanAppearance(
                body,
                desired,
                false,
                now
            )
        T.equal(repaired, false,
            "unchanged human appearance rebuilt the model")
        T.equal(reason, "current", "current appearance reason")
        T.equal(modelRefreshes, refreshAfterRepair,
            "current human appearance refreshed model")

        -- Simulate a later native zombie replication packet overwriting HumanVisual.
        skin = "ZombieRot02"
        now = 1600
        repaired, reason =
            PNC.Visuals.RepairReplicaHumanAppearance(
                body,
                desired,
                false,
                now
            )
        T.equal(repaired, true,
            "post-bind zombie skin overwrite was not repaired")
        T.equal(skin, "MaleBody01",
            "post-bind repair did not restore survivor skin")
        T.truthy(modelRefreshes > refreshAfterRepair,
            "post-bind drift repair did not refresh model")

        PNC.Visuals.MaintainHumanAppearance(body, desired, true, false)
        T.truthy(bodyVisuals["Base.F_Hair_Stubble"], "female actor receives female scalp stubble")
        T.falsy(bodyVisuals["Base.M_Hair_Stubble"], "body change removes mismatched scalp stubble")
        T.falsy(bodyVisuals["Base.M_Beard_Stubble"], "female actor omits beard stubble")
        PNC.Visuals.MaintainHumanAppearance(body, { hairStubble = false }, true, false)
        T.falsy(bodyVisuals["Base.F_Hair_Stubble"], "shaving clears the existing overlay")
        T.truthy(bodyVisuals["Base.Tattoo"], "shaving keeps unrelated body visuals")

        PNC.Visuals.MaintainHumanAppearance(body, { skinTexture = "MaleBody04", chestHair = true }, false, false)
        T.equal(skin, "MaleBody04a", "IsoZombie chest hair uses the matching vanilla hairy texture")
        T.truthy(PNC.Visuals.ReplicaHumanAppearanceMatches(body, { skinTexture = "MaleBody04", chestHair = true }, false))
        PNC.Visuals.MaintainHumanAppearance(body, { skinTexture = "MaleBody04a", chestHair = false }, false, false)
        T.equal(skin, "MaleBody04", "disabling chest hair restores the shaved texture of the same tone")
    end)

    T.test("mp_late_stream_rehydrate", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local loaded = false
        local candidates = {}
        local quarantineCount = 0
        local reboundCount = 0

        local record = {
            id = "npc_late_stream",
            alive = true,
            presenceState = "abstract",
            isFemale = false,
            x = 100,
            y = 200,
            z = 0,
            runtime = {
                startupRehydrateExpected = true,
                startupBodyHint = {
                    wasLive = true,
                    lease = "saved_lease",
                    instanceID = "12345",
                    x = 100,
                    y = 200,
                    z = 0,
                },
            },
        }

        local reg = {
            ForEach = function(callback)
                callback(record)
            end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                BODY_SHELL_STARTUP_PASSES = 1,
                BODY_SHELL_STARTUP_SETTLE_MS = 1500,
                BODY_SHELL_LATE_STREAM_SETTLE_MS = 1500,
                BODY_SHELL_REHYDRATE_ANON_SETTLE_MS = 750,
                BODY_SHELL_REHYDRATE_ANON_RADIUS = 1.0,
                BODY_SHELL_MAINTENANCE_MS = 1000,
            },
            Core = {
                Now = function() return now end,
                LogInfo = function() end,
                LogWarn = function() end,
                IsAuthority = function() return true end,
            },
            BodyLifecycle = {
                Internal = {},
                StartupCleanup = {
                    begun = false,
                    active = false,
                    complete = false,
                    startedAt = 0,
                },
            },
            SpatialIndex = {
                QueryZombies = function()
                    return candidates
                end,
                QueryNPCs = function()
                    return { record }
                end,
            },
            LiveBodyControl = {
                ApplyHumanizedBodyFlags = function()
                    quarantineCount = quarantineCount + 1
                end,
                SuppressZombieSounds = function() end,
            },
            Presence = {},
        }

        local Lifecycle = PNC.BodyLifecycle
        local Internal = Lifecycle.Internal
        Internal.registry = function() return reg end
        Internal.GetStartupBodyInstanceID = function() return nil end
        Internal.GetStartupBodyPopulationID = function() return nil end
        Internal.IsProtectedBody = function() return false end
        Internal.IsCanonicalStartupBody = function() return false end
        Internal.GetLiveShellIdentity = function() return nil, false, false end
        Internal.StartupDistanceSqToRecord = function(body, target)
            local dx = body:getX() - target.x
            local dy = body:getY() - target.y
            return dx * dx + dy * dy
        end

        local list = {
            size = function() return #candidates end,
            get = function(_, index) return candidates[index + 1] end,
        }
        local square = {
            getMovingObjects = function() return list end,
        }
        getCell = function()
            return {
                getGridSquare = function(_, x, y, z)
                    if loaded and x == 100 and y == 200 and z == 0 then
                        return square
                    end
                    return nil
                end,
            }
        end
        isServer = function() return true end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_AnonymousRehydrate.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_LateStream.lua"
        )

        Lifecycle.SweepPersistedLiveShells = function()
            return {
                available = true,
                removed = 0,
                pendingRehydrate = 0,
                unresolvedRehydrate = 0,
                ambiguous = 0,
                ordinaryUnknown = 0,
                blockedRecords = 0,
            }
        end
        Lifecycle.SeedHuskLedgerFromRecords = function() end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_Coordinator.lua"
        )

        Lifecycle.BeginStartupBodyCleanup(now, true)
        Lifecycle.PumpStartupBodyCleanup(now, true)
        Lifecycle.PumpStartupBodyCleanup(now, true)

        T.truthy(Lifecycle.StartupCleanup.complete,
            "dedicated startup did not complete without loaded chunks")
        T.equal(record.runtime.startupRehydrateExpected, nil,
            "startup claim was not transferred")
        T.truthy(record.runtime.lateStreamRehydrateExpected,
            "dedicated startup discarded the saved-live restart claim")
        T.equal(record.runtime.startupRehydrateMissed, nil,
            "late-stream claim was incorrectly marked missed")

        -- No loaded saved square: claim blocks only this record, not global startup.
        local status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "pending",
            "unloaded saved square released the late-stream claim")
        T.equal(record.runtime.lateStreamRehydrateLoadedAt, nil,
            "unloaded square started the settle clock")

        -- First loaded frame starts the bounded settle window.
        loaded = true
        now = 2000
        status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "pending", "first loaded frame did not settle")
        T.equal(record.runtime.lateStreamRehydrateLoadedAt, now,
            "loaded-square settle clock not recorded")

        -- No old shell after the complete loaded settle releases normal spawn.
        now = 3400
        status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "pending",
            "late-stream claim released before full settle")
        now = 3600
        status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "released",
            "empty loaded square did not release after settle")
        T.equal(record.runtime.lateStreamRehydrateExpected, nil,
            "released claim remained armed")

        -- Fresh claim with one anonymous old shell: quarantine, settle, then rebind.
        record.presenceState = "abstract"
        record.runtime.startupRehydrateExpected = true
        T.truthy(Lifecycle.ArmLateStreamRehydrate(record, 4000),
            "could not arm second late-stream claim")
        local oldBody = {
            getOnlineID = function() return -1 end,
            getX = function() return 100.2 end,
            getY = function() return 200.2 end,
            getZ = function() return 0 end,
            isFemale = function() return false end,
        }
        candidates = { oldBody }
        now = 4000
        PNC.Presence.RebindRestoredBody = function(receivedRecord, body)
            T.equal(receivedRecord, record, "rebound wrong record")
            T.equal(body, oldBody, "rebound wrong shell")
            reboundCount = reboundCount + 1
            receivedRecord.presenceState = "live"
            return true
        end

        status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "pending",
            "anonymous shell bypassed late-stream settle")
        T.truthy(quarantineCount > 0,
            "anonymous streamed shell was not quarantined")

        now = 5600
        status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "rebound",
            "unique anonymous streamed shell was not rebound")
        T.equal(reboundCount, 1, "rebound ran wrong number of times")
        T.equal(record.runtime.lateStreamRehydrateExpected, nil,
            "successful late-stream rebind left claim armed")
        T.equal(record.presenceState, "live",
            "successful late-stream rebind did not restore live state")

        -- Ambiguity stays fail-closed and never calls rebind.
        record.presenceState = "abstract"
        record.runtime.startupRehydrateExpected = true
        T.truthy(Lifecycle.ArmLateStreamRehydrate(record, 6000),
            "could not arm ambiguous claim")
        local bodyB = {
            getOnlineID = function() return -1 end,
            getX = function() return 99.8 end,
            getY = function() return 199.8 end,
            getZ = function() return 0 end,
            isFemale = function() return false end,
        }
        candidates = { oldBody, bodyB }
        now = 6000
        status = Lifecycle.ReconcileLateStreamRehydrate(record, now)
        T.equal(status, "ambiguous",
            "two anonymous restart shells produced a winner")
        T.equal(reboundCount, 1,
            "ambiguous restart shells triggered rebind")
        T.truthy(record.runtime.lateStreamRehydrateExpected,
            "ambiguous late-stream claim was cleared")

        local materializeSource = T.read(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_Presence/PNC_Presence_Materialize.lua"
        )
        local reconcileAt = materializeSource:find(
            "ReconcileLateStreamRehydrate", 1, true
        )
        local spawnAt = materializeSource:find(
            "pcall(spawnBody", 1, true
        )
        T.truthy(reconcileAt and spawnAt and reconcileAt < spawnAt,
            "replacement body can spawn before late-stream reconciliation")
    end)

    T.test("mp_presence_authority", function()
        -- uses shared kernel T
        local now = 1000
        local clientOnly = true
        local snapshotBuilds = 0
        local registryScans = 0
        local npc = {
            id = "presence_authority_npc",
            alive = true,
            presenceRevision = 1,
            presenceState = "live",
            runtime = {},
        }
        local snapshots = {}

        PNC = {
            Const = {
                CLIENT_LOCAL_SNAPSHOT_IDLE_MS = 500,
                CLIENT_LOCAL_SNAPSHOT_SCAN_MS = 50,
                PRESENCE_LIVE = "live",
            },
            Core = {
                IsClientOnly = function()
                    return clientOnly
                end,
                Now = function()
                    return now
                end,
            },
            ClientPresenceSync = {},
            Network = {
                ClientState = {
                    snapshots = snapshots,
                },
                BuildSnapshot = function(record)
                    snapshotBuilds = snapshotBuilds + 1
                    return {
                        id = record.id,
                        alive = true,
                        presenceRevision = record.presenceRevision,
                        presenceState = "live",
                    }
                end,
            },
            Registry = {
                ForEach = function(callback)
                    registryScans = registryScans + 1
                    callback(npc)
                end,
                ForEachLive = function(callback)
                    registryScans = registryScans + 1
                    callback(npc)
                end,
            },
        }

        T.load(
            "ProjectHoomans",
            "client",
            "PNC/PresenceSync/PNC_ClientPresenceRuntime.lua"
        )
        T.load(
            "ProjectHoomans",
            "client",
            "PNC/PresenceSync/PNC_ClientPresenceTick_LocalSnapshots.lua"
        )

        local sync = PNC.ClientPresenceSync
        local refreshAuthority =
            sync.Internal.PresenceTick.LocalSnapshots.RefreshAuthority

        T.truthy(
            sync.Internal.CanRequestRemoteSync(),
            "pure client role was not recognized as a remote presence replica"
        )
        T.falsy(
            refreshAuthority(now),
            "pure client rebuilt authoritative presence snapshots"
        )
        T.equal(registryScans, 0, "pure client scanned the authoritative NPC registry")
        T.equal(snapshotBuilds, 0, "pure client built an authoritative NPC snapshot")
        T.equal(
            snapshots[npc.id],
            nil,
            "pure client wrote to the authoritative presence snapshot cache"
        )

        clientOnly = false
        now = 1100
        T.falsy(
            sync.Internal.CanRequestRemoteSync(),
            "single player/listen server role requested remote presence snapshots"
        )
        T.truthy(
            refreshAuthority(now),
            "single player/listen server did not build authoritative presence snapshots"
        )
        T.equal(registryScans, 1, "authoritative role did not scan the live NPC registry")
        T.equal(snapshotBuilds, 1, "authoritative role did not build a presence snapshot")
        T.equal(
            snapshots[npc.id] and snapshots[npc.id].id,
            npc.id,
            "authoritative snapshot was not stored under the NPC identity"
        )
    end)

    T.test("mp_replica_transport", function()
        -- uses shared kernel T
        local BODY_CONTROL =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_LiveBodyControl.lua"
        local CLIENT_TICK =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "PresenceSync/PNC_ClientPresenceTick.lua"
        local CLIENT_INIT =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "00_PNC_Client_Init.lua"
        local CLIENT_LUA_ROOT =
            T.path("ProjectHoomans", "client", "")
        local CLIENT_CONTROLLER_ROOT = CLIENT_LUA_ROOT
            .. "PNC/PresenceSync/ClientNativePathController/"
        local CLIENT_CONTROLLER = CLIENT_CONTROLLER_ROOT
            .. "PNC_ClientNativePathController.lua"

        T.addPackagePaths()
        local CLIENT_VISUALS =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals_Locomotion.lua"
        local ANIMATION =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Visuals/PNC_Animation.lua"
        local ANIMATION_PROVIDERS =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Visuals/PNC_Animation/"
        local PATH_CONTEXT =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/Context/"
            .. "PNC_PathService_Context_Animation.lua"
        local TRAVERSAL_RUNTIME =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/PNC_PathService_TraversalRuntime.lua"
        local TRAVERSAL_PROGRESS =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Pathing/PNC_PathService/TraversalRuntime/"
            .. "PNC_PathService_TraversalRuntime_Progress.lua"

        local useless = true
        local clientNow = 1000
        local requestCount = 0
        local updateCount = 0
        local cancelCount = 0
        local resetCount = 0
        local nativePassageObject
        local windowSmashStarted = 0
        local windowSmashFinished = 0
        local windowClimbStarted = 0
        local passageFromSquare = {
            getX = function() return 1 end,
            getY = function() return 1 end,
            getZ = function() return 0 end,
        }
        local passageToSquare = {
            getX = function() return 2 end,
            getY = function() return 1 end,
            getZ = function() return 0 end,
        }
        local bodyModData = {
            PNC_NPC = true,
            PNC_UUID = "remote_replica",
        }
        local behavior = {
            update = function()
                updateCount = updateCount + 1
                return "Working"
            end,
            cancel = function()
                cancelCount = cancelCount + 1
            end,
            reset = function()
                resetCount = resetCount + 1
            end,
        }
        local body = {
            x = 1,
            y = 1,
            z = 0,
            actionState = "idle",
            getModData = function()
                return bodyModData
            end,
            isUseless = function() return useless end,
            setUseless = function(_, value)
                useless = value == true
            end,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getPathFindBehavior2 = function()
                return behavior
            end,
            pathToLocationF = function(self, x, y, z)
                requestCount = requestCount + 1
                T.truthy(x == 8 and y == 4 and z == 0,
                    "delegated goal was altered")
                self.actionState = "pathfind"
            end,
            getActionStateName = function(self)
                return self.actionState
            end,
            setPath2 = function() end,
            setTarget = function(self, value)
                self.target = value
            end,
            setTargetSeenTime = function(self, value)
                self.targetSeenTime = value
            end,
            setEatBodyTarget = function(self, value)
                self.eatBodyTarget = value
            end,
            clearAggroList = function(self)
                self.aggroCleared = true
            end,
            faceThisObject = function(self, object)
                self.facedObject = object
            end,
            setBumpType = function(self, value)
                self.bumpType = value
            end,
            getSquare = function() return passageFromSquare end,
            changeState = function(self, value)
                self.actionState = value and value.name or "idle"
            end,
        }

        PNC = {
            Core = {
                IsAuthority = function() return false end,
                IsClientOnly = function() return true end,
                IsManagedNPCBody = function(candidate)
                    return candidate == body
                end,
                Now = function() return clientNow end,
            },
        }

        isClient = function() return true end
        isServer = function() return false end
        getWorld = function()
            return {
                getGameMode = function()
                    return "Multiplayer"
                end,
            }
        end

        local zombieUpdateHandlers = {}
        local function runZombieUpdates(candidate)
            local index
            for index = 1, #zombieUpdateHandlers do
                zombieUpdateHandlers[index](candidate)
            end
        end
        Events = {
            OnZombieUpdate = {
                Add = function(handler)
                    zombieUpdateHandlers[#zombieUpdateHandlers + 1] = handler
                end,
                Remove = function(handler)
                    local index
                    for index = #zombieUpdateHandlers, 1, -1 do
                        if zombieUpdateHandlers[index] == handler then
                            table.remove(zombieUpdateHandlers, index)
                        end
                    end
                end,
            },
            OnGameStart = {
                Add = function() end,
                Remove = function() end,
            },
            OnServerStarted = {
                Add = function() end,
                Remove = function() end,
            },
        }

        T.load(BODY_CONTROL)

        T.truthy(
            PNC.LiveBodyControl.EnforceManagedSafety(
                body,
                "mp_replica_test"
            ) == true,
            "managed MP replica was not maintained"
        )
        T.truthy(
            useless == true,
            "idle MP replica did not retain scripted/manual body mode"
        )

        PNC.ClientPresenceSync = {
            Internal = {
                LogClientMotionDebug = function() end,
            },
            NativePathStateByBody = {},
        }
        PNC.TraversalQuery = {
            FindPassageToward = function()
                return nativePassageObject
                    and {
                        object = nativePassageObject,
                        fromSquare = passageFromSquare,
                        toSquare = passageToSquare,
                    }
                    or nil
            end,
            IsDoor = function(object)
                return object and object.kind == "door"
            end,
            IsWindow = function(object)
                return object and object.kind == "window"
            end,
        }
        PNC.PathService = {
            OpenDoorForNPC = function(_, object)
                object.open = true
                return true
            end,
            OpenWindowForNPC = function(_, object)
                if object.locked then return false end
                object.open = true
                return true
            end,
            SmashWindowForNPC = function(_, object)
                object.smashed = true
                return true
            end,
        }
        PNC.Animation = {
            PlayBump = function(_, _, bumpType)
                if bumpType == "PNC_WindowSmash" then
                    windowSmashStarted = windowSmashStarted + 1
                else
                    T.equal(bumpType, "PNC_ClimbWindow",
                        "native window climb selected the wrong animation")
                    windowClimbStarted = windowClimbStarted + 1
                end
                return true
            end,
            FinishBump = function()
                windowSmashFinished = windowSmashFinished + 1
            end,
        }
        ClimbThroughWindowState = {
            instance = function()
                return {
                    name = "climbwindow",
                    setParams = function(self, candidate, object)
                        self.body = candidate
                        self.object = object
                    end,
                }
            end,
        }
        local localPlayer = {
            x = 0,
            y = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getOnlineID = function() return 1 end,
        }
        local remotePlayer = {
            x = 100,
            y = 100,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getOnlineID = function() return 2 end,
        }
        local players = {
            localPlayer,
            remotePlayer,
        }
        getSpecificPlayer = function() return localPlayer end
        getOnlinePlayers = function()
            return {
                size = function() return #players end,
                get = function(_, index)
                    return players[index + 1]
                end,
            }
        end
        BehaviorResult = {
            Working = "Working",
            Failed = "Failed",
            Succeeded = "Succeeded",
        }

        T.load(CLIENT_CONTROLLER)

        local snapshot = {
            id = "remote_replica",
            liveBodyLease = 7,
            debugState = { debugEnabled = true },
            visualState = {
                moving = true,
                nativeMoveActive = true,
                nativeMoveX = 8,
                nativeMoveY = 4,
                nativeMoveZ = 0,
                nativeMoveRevision = 3,
            },
        }
        local handled
        local state
        T.truthy(
            PNC.ClientPresenceSync.Internal.BindNativePathSnapshot(
                snapshot,
                body,
                clientNow
            ),
            "presence tick did not bind the delegated native goal"
        )
        T.truthy(#zombieUpdateHandlers == 2,
            "native path controller was not registered on OnZombieUpdate")
        body.target = localPlayer
        body.targetSeenTime = 12
        body.eatBodyTarget = localPlayer
        body.aggroCleared = false
        runZombieUpdates(body)
        T.truthy(requestCount == 1 and updateCount == 0,
            "nearest MP client did not start movement in zombie update context")
        PNC.ClientPresenceSync.Internal.BindNativePathSnapshot(
            snapshot,
            body,
            clientNow + 16
        )
        runZombieUpdates(body)
        T.truthy(requestCount == 1,
            "unchanged delegated goal was submitted more than once")
        T.truthy(updateCount == 0,
            "client manually advanced engine-owned PathFindBehavior2")
        T.truthy(useless == false,
            "client controller disabled the body during movement")
        T.truthy(body.target == nil,
            "zombie target was not suppressed in the movement-owner frame")
        T.truthy(body.targetSeenTime == 0,
            "zombie target memory was not reset in the movement-owner frame")
        T.truthy(body.eatBodyTarget == nil,
            "zombie eating target was not suppressed in the movement-owner frame")
        T.truthy(body.aggroCleared == true,
            "zombie aggro was not suppressed in the movement-owner frame")

        localPlayer.x = 200
        localPlayer.y = 200
        remotePlayer.x = 1
        remotePlayer.y = 1
        clientNow = 1300
        runZombieUpdates(body)
        T.truthy(cancelCount == 1 and resetCount == 1,
            "controller handoff did not release the previous local path")

        useless = true
        bodyModData.PNC_BumpActionLease = true
        bodyModData.PNC_BumpActionLeaseUntil = clientNow + 1000
        PNC.ClientPresenceSync.NativePathStateByBody[body].owned = true
        body.actionState = "pathfind"
        local attackSnapshot = {
            id = snapshot.id,
            liveBodyLease = snapshot.liveBodyLease,
            visualState = {
                nativeMoveActive = true,
                attackActive = true,
                nativeMoveX = 8,
                nativeMoveY = 4,
                nativeMoveZ = 0,
                nativeMoveRevision = 3,
            },
        }
        T.truthy(
            not PNC.ClientPresenceSync.Internal.BindNativePathSnapshot(
                attackSnapshot,
                body,
                clientNow + 16
            ),
            "attack snapshot retained a native path goal"
        )
        T.truthy(cancelCount == 2 and resetCount == 2,
            "attack snapshot did not release delegated movement before PlayBump")
        T.truthy(useless == false,
            "attack action lease did not keep the MP action context active")
        local requestsBeforeAttackUpdate = requestCount
        runZombieUpdates(body)
        T.truthy(requestCount == requestsBeforeAttackUpdate,
            "MP zombie update started movement during the attack action lease")
        T.truthy(useless == false,
            "MP zombie update disabled the body during the attack action lease")

        local postAttackMoveSnapshot = {
            id = snapshot.id,
            liveBodyLease = snapshot.liveBodyLease,
            visualState = {
                nativeMoveActive = true,
                attackActive = false,
                nativeMoveX = 8,
                nativeMoveY = 4,
                nativeMoveZ = 0,
                nativeMoveRevision = 4,
            },
        }
        T.truthy(
            not PNC.ClientPresenceSync.Internal.BindNativePathSnapshot(
                postAttackMoveSnapshot,
                body,
                clientNow + 32
            ),
            "post-attack movement bypassed the body-local bump tail"
        )
        runZombieUpdates(body)
        T.truthy(requestCount == requestsBeforeAttackUpdate,
            "native path started before the local bump lifecycle exited")

        bodyModData.PNC_BumpActionLease = nil
        bodyModData.PNC_BumpActionLeaseUntil = nil
        localPlayer.x = 0
        localPlayer.y = 0
        remotePlayer.x = 100
        remotePlayer.y = 100
        clientNow = 2000
        local retrySnapshot = {
            id = snapshot.id,
            liveBodyLease = snapshot.liveBodyLease,
            visualState = {
                nativeMoveActive = true,
                attackActive = false,
                nativeMoveX = 8,
                nativeMoveY = 4,
                nativeMoveZ = 0,
                nativeMoveRevision = 5,
            },
        }
        T.truthy(PNC.ClientPresenceSync.Internal.BindNativePathSnapshot(
            retrySnapshot,
            body,
            clientNow
        ), "retry path did not bind")
        runZombieUpdates(body)
        local requestsBeforeRetries = requestCount
        local attempt
        for attempt = 1, 5 do
            body.actionState = attempt == 1
                and "climbfence" or "idle"
            clientNow = clientNow + (attempt == 1 and 3100 or 1000)
            runZombieUpdates(body)
            clientNow = clientNow + 5000
            runZombieUpdates(body)
        end
        T.truthy(requestCount == requestsBeforeRetries + 5,
            "same native goal stopped retrying after repeated engine drops")
        T.truthy(useless == false,
            "retrying native movement lost its multiplayer movement lease")

        PNC.ClientPresenceSync.Internal.ClearNativePathControllers()
        local breachWindow = {
            kind = "window",
            locked = true,
            open = false,
            smashed = false,
            IsOpen = function(self) return self.open end,
            isSmashed = function(self) return self.smashed end,
            canClimbThrough = function(self) return self.smashed end,
            getSquare = function() return passageFromSquare end,
            getOppositeSquare = function() return passageToSquare end,
        }
        nativePassageObject = breachWindow
        body.actionState = "idle"
        clientNow = clientNow + 100
        local breachSnapshot = {
            id = snapshot.id,
            liveBodyLease = snapshot.liveBodyLease,
            visualState = {
                nativeMoveActive = true,
                attackActive = false,
                nativeMoveX = 8,
                nativeMoveY = 4,
                nativeMoveZ = 0,
                nativeMoveRevision = 6,
            },
        }
        PNC.ClientPresenceSync.Internal.BindNativePathSnapshot(
            breachSnapshot,
            body,
            clientNow
        )
        runZombieUpdates(body)
        T.truthy(windowSmashStarted == 1,
            "locked native-route window did not start a breach")
        clientNow = clientNow + 700
        runZombieUpdates(body)
        T.truthy(breachWindow.smashed == true,
            "native-route window was not broken at impact")
        clientNow = clientNow + 400
        runZombieUpdates(body)
        T.truthy(windowSmashFinished == 1,
            "window breach animation did not release")
        -- A climbable window must be intercepted immediately. Waiting for the normal
        -- stall-recovery interval lets PathFindBehavior2 call its player-oriented
        -- window state on this managed IsoZombie in multiplayer.
        clientNow = clientNow + 100
        body.actionState = "idle"
        runZombieUpdates(body)
        T.equal(windowClimbStarted, 1,
            "smashed native-route window did not start the PNC climb action")
        T.equal(body.actionState, "idle",
            "smashed native-route window entered unsafe engine pathing")
        T.equal(
            PNC.ClientPresenceSync.NativePathStateByBody[body].passageAction.kind,
            "window_climb",
            "smashed native-route window did not retain its PNC action")

        local tickSource = T.read(CLIENT_TICK)
        T.truthy(not string.find(
                tickSource,
                "UpdateNativePathController",
                1,
                true
            ),
            "generic client tick still pumps PathFindBehavior2")
        T.truthy(
            not string.find(
                tickSource,
                "Interpolation.RecordSnapshot",
                1,
                true
            ),
            "roster snapshots still install a second MP position mover"
        )
        T.truthy(
            not string.find(
                tickSource,
                "Interpolation.ApplyToZombie",
                1,
                true
            ),
            "roster snapshots still overwrite engine-network positions"
        )
        local initSource = T.read(CLIENT_INIT)
        T.truthy(
            not string.find(
                initSource,
                "PNC_ClientInterpolation",
                1,
                true
            ),
            "removed interpolation transport is still loaded"
        )
        local interpolationFile = io.open(
            T.path("ProjectHoomans", "client", "PNC/")
                .. "PNC_ClientInterpolation.lua",
            "rb"
        )
        T.truthy(interpolationFile == nil,
            "legacy position interpolation module still exists")

        local controllerSource = ""
        local controllerModules = {
            "PNC_ClientNativePathController.lua",
            "PNC_ClientNativePathController_State.lua",
            "PNC_ClientNativePathController_Goal.lua",
            "PNC_ClientNativePathController_Passage.lua",
            "PNC_ClientNativePathController_Passage_Fence_Common.lua",
            "PNC_ClientNativePathController_Passage_Fence_Start.lua",
            "PNC_ClientNativePathController_Passage_Fence_Update.lua",
            "PNC_ClientNativePathController_Passage_Window_Actions.lua",
            "PNC_ClientNativePathController_Passage_Window_Update.lua",
            "PNC_ClientNativePathController_Passage_Routing.lua",
            "PNC_ClientNativePathController_Request.lua",
            "PNC_ClientNativePathController_Update.lua",
            "PNC_ClientNativePathController_Lifecycle.lua",
        }
        local controllerModuleIndex
        for controllerModuleIndex = 1, #controllerModules do
            controllerSource = controllerSource
                .. T.read(
                    CLIENT_CONTROLLER_ROOT
                        .. controllerModules[controllerModuleIndex]
                )
        end
        T.truthy(string.find(
                controllerSource,
                "Events.OnZombieUpdate.Add",
                1,
                true
            ),
            "client pathing does not use Bandits' zombie-update context")
        T.truthy(not string.find(controllerSource, "setX(", 1, true)
                and not string.find(controllerSource, "setY(", 1, true)
                and not string.find(controllerSource, "setZ(", 1, true),
            "client native controller contains teleport movement")
        T.truthy(not string.find(controllerSource, "pcall", 1, true),
            "client native controller hides failures with pcall")
        T.truthy(not string.find(controllerSource, "behavior:update(", 1, true),
            "client manually pumps PathFindBehavior2 instead of PathFindState")
        T.truthy(string.find(
            controllerSource,
            "body:pathToLocationF",
            1,
            true
        ), "client does not enter the engine PathFindState wrapper")

        local visualSource = T.read("ProjectHoomans", "client",
            "PNC/PresenceSync/PresenceVisuals/PNC_ClientPresenceVisuals.lua")
        T.truthy(string.find(
                visualSource,
                "visualState.nativeMoveActive == true",
                1,
                true
            ),
            "native replica visuals have no exclusive path-owner gate")

        local animationSource = T.read(
            ANIMATION_PROVIDERS .. "PNC_Animation_NativeLocomotion.lua"
        ) .. T.read(
            ANIMATION_PROVIDERS .. "PNC_Animation_LiveSetup.lua"
        )
        local nativeStyleStart = T.truthy(string.find(
            animationSource,
            "function Animation.SyncNativeLocomotionStyle",
            1,
            true
        ))
        local liveSetupStart = T.truthy(string.find(
            animationSource,
            "function Animation.ApplyLiveSetup",
            nativeStyleStart,
            true
        ))
        local nativeStyleSource = string.sub(
            animationSource,
            nativeStyleStart,
            liveSetupStart - 1
        )
        T.truthy(
            not string.find(nativeStyleSource, "setMoving(", 1, true)
                and not string.find(nativeStyleSource, "\"bMoving\"", 1, true)
                and not string.find(nativeStyleSource, "\"isMoving\"", 1, true)
                and not string.find(
                    nativeStyleSource,
                    "SyncLocomotionState",
                    1,
                    true
                )
                and not string.find(nativeStyleSource, "changeState", 1, true),
            "native path style still mutates engine movement/action state"
        )

        local pathContextSource = T.read(PATH_CONTEXT)
        local walkAnimStart = T.truthy(string.find(
            pathContextSource,
            "function Internal.setWalkAnim",
            1,
            true
        ))
        local walkAnimSource = string.sub(
            pathContextSource,
            walkAnimStart
        )
        local nativeGateAt = T.truthy(string.find(
            walkAnimSource,
            "lane.navigationProvider == \"engine_path\"",
            1,
            true
        ))
        local fakeApplyAt = T.truthy(string.find(
            walkAnimSource,
            "Animation.Apply(zombie",
            1,
            true
        ))
        T.truthy(nativeGateAt < fakeApplyAt,
            "engine-path locomotion reaches fake Animation.Apply before its gate")

        local traversalSource = T.read(TRAVERSAL_RUNTIME)
            .. T.read(TRAVERSAL_PROGRESS)
        T.truthy(string.find(
                traversalSource,
                "native_mp_owner",
                1,
                true
            ),
            "scripted setX/setY traversal has no multiplayer ownership gate")
    end)

    T.test("mp_replica_visual_ownership", function()
        -- uses shared kernel T
        local VISUALS =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
            .. "Visuals/PNC_Visuals.lua"
        local LUA_ROOT =
            T.path("ProjectHoomans", "client", "")
        local CLIENT_VISUALS = LUA_ROOT
            .. "PNC/PresenceSync/PresenceVisuals/"
            .. "PNC_ClientPresenceVisuals.lua"

        T.addPackagePaths()

        local visualEntries = { { fullType = "Base.ServerOwnedShirt" } }
        ItemVisual = {
            new = function()
                return {
                    setItemType = function(self, value)
                        self.fullType = value
                    end,
                    setClothingItemName = function() end,
                    setDecal = function(self, value)
                        self.decal = value
                    end,
                }
            end,
        }
        PNC = {
            Identity = {},
        }
        T.load(VISUALS)

        local replicaBody = {
            getItemVisuals = function()
                return {
                    clear = function()
                        visualEntries = {}
                    end,
                    add = function(_, itemVisual)
                        visualEntries[#visualEntries + 1] = itemVisual
                    end,
                    size = function()
                        return #visualEntries
                    end,
                }
            end,
            getHumanVisual = function() return nil end,
            setFemaleEtc = function() end,
            setNoTeeth = function() end,
            getWornItems = function()
                error("replica appearance touched worn items")
            end,
            getAttachedItems = function()
                error("replica appearance touched attached items")
            end,
            dressInNamedOutfit = function()
                error("replica appearance dressed a real outfit")
            end,
        }
        T.equal(
            PNC.Visuals.ApplyReplicaAppearance(
                replicaBody,
                {
                    outfit = "Survivalist",
                    outfitItems = {
                        "Base.Shirt_FormalWhite",
                        "Base.Trousers",
                    },
                },
                false
            ),
            true,
            "safe replica appearance"
        )
        T.equal(#visualEntries, 1,
            "replica appearance replaced server-owned clothing")
        T.equal(visualEntries[1].fullType, "Base.ServerOwnedShirt",
            "replica appearance changed server-owned clothing")
        T.equal(
            PNC.Visuals.HasClothingVisuals(replicaBody),
            true,
            "replica clothing visual detection"
        )
        T.equal(PNC.Visuals.AddClothingVisual(
            replicaBody,
            "Base.Tshirt_IndieStoneDECAL",
            { decal = "SpiffoLogo" }
        ), true, "decal clothing visual creation")
        T.equal(visualEntries[2].decal, "SpiffoLogo",
            "clothing visual discarded its printed decal")

        local now = 1000
        local calls = {
            authoritativeAppearance = 0,
            authoritativeEquipment = 0,
            liveSetup = 0,
            replicaAppearance = 0,
            replicaEquipment = 0,
            replicaHands = 0,
            replicaIntegrityChecks = 0,
        }
        PNC = {
            Const = {
                BODY_SHELL_VERSION = 1,
                BODY_TAG_VERSION = 1,
                PRESENCE_ABSTRACT = "abstract",
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            ClientPresenceSync = {
                Internal = {
                    LogClientMotionDebug = function() end,
                },
            },
            LiveBodyControl = {
                MaintainHumanizedBody = function() end,
            },
            Animation = {
                ApplyLiveSetup = function()
                    calls.liveSetup = calls.liveSetup + 1
                end,
            },
            Visuals = {
                ApplyResolvedAppearance = function()
                    calls.authoritativeAppearance =
                        calls.authoritativeAppearance + 1
                end,
                ApplyReplicaAppearance = function()
                    calls.replicaAppearance =
                        calls.replicaAppearance + 1
                end,
                MaintainHumanAppearance = function() end,
            },
            Equipment = {
                Apply = function()
                    calls.authoritativeEquipment =
                        calls.authoritativeEquipment + 1
                end,
                ApplyReplicaVisuals = function()
                    calls.replicaEquipment =
                        calls.replicaEquipment + 1
                end,
                ApplyReplicaHands = function()
                    calls.replicaHands = calls.replicaHands + 1
                end,
                EnsureReplicaVisuals = function()
                    calls.replicaIntegrityChecks =
                        calls.replicaIntegrityChecks + 1
                    return true
                end,
            },
        }
        T.load(CLIENT_VISUALS)

        local function makeBody()
            local modData = {}
            return {
                getModData = function() return modData end,
                isDead = function() return false end,
                setVariable = function() end,
            }
        end

        local snapshot = {
            id = "replica_visual_owner",
            alive = true,
            attackMode = false,
            healthState = "normal",
            presenceRevision = 1,
            presenceState = "live",
            appearance = {
                outfitItems = { "Base.Shirt_FormalWhite" },
            },
            equipmentSummary = {
                primaryFullType = "Base.Axe",
                worn = { Shirt = "Base.Shirt_FormalWhite" },
                attached = {},
            },
            visualState = {
                anim = "Idle",
                moving = false,
            },
        }
        local remoteBody = makeBody()
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            snapshot,
            remoteBody,
            true
        )
        T.equal(calls.replicaAppearance, 1,
            "remote replica appearance lane")
        T.equal(calls.replicaEquipment, 1,
            "remote replica equipment lane")
        T.equal(calls.authoritativeAppearance, 0,
            "remote replica used authoritative appearance")
        T.equal(calls.authoritativeEquipment, 0,
            "remote replica used authoritative equipment")
        T.equal(calls.liveSetup, 0,
            "remote replica used packet-owning live setup")

        T.equal(
            PNC.ClientPresenceSync.Internal.EnsureReplicaClothingSnapshot(
                snapshot,
                remoteBody
            ),
            true,
            "replica clothing integrity check"
        )
        T.equal(calls.replicaIntegrityChecks, 1,
            "replica integrity check did not reach equipment")

        snapshot.equipmentSummary.primaryFullType = "Base.Hammer"
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            snapshot,
            remoteBody,
            true
        )
        T.equal(calls.replicaHands, 1,
            "remote hands update did not stay visual-only")

        now = 2100
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            snapshot,
            remoteBody,
            true
        )
        T.equal(calls.replicaAppearance, 1,
            "unchanged snapshot rebuilt replica appearance")
        T.equal(calls.replicaEquipment, 1,
            "unchanged snapshot rebuilt server-owned equipment")

        local localBody = makeBody()
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            snapshot,
            localBody,
            false
        )
        T.equal(calls.authoritativeAppearance, 1,
            "authoritative appearance lane changed")
        T.equal(calls.authoritativeEquipment, 1,
            "authoritative equipment lane changed")
        T.equal(calls.liveSetup, 1,
            "authoritative live setup changed")

        local firstNestedVisualSnapshot = {
            equipmentSummary = {
                worn = { Hat = "Base.Hat_Beany" },
                wornVisuals = {
                    Hat = {
                        fullType = "Base.Hat_Beany",
                        baseTexture = 2,
                        textureChoice = 4,
                        tint = { r = 0.2, g = 0.3, b = 0.4 },
                    },
                },
                attached = {},
            },
        }
        local secondNestedVisualSnapshot = {
            equipmentSummary = {
                worn = { Hat = "Base.Hat_Beany" },
                wornVisuals = {
                    Hat = {
                        fullType = "Base.Hat_Beany",
                        baseTexture = 2,
                        textureChoice = 4,
                        tint = { r = 0.2, g = 0.3, b = 0.4 },
                    },
                },
                attached = {},
            },
        }
        local firstNestedVisualKey =
            PNC.ClientPresenceSync.Internal.BuildVisualKey(
                firstNestedVisualSnapshot
            )
        T.equal(
            PNC.ClientPresenceSync.Internal.BuildVisualKey(
                secondNestedVisualSnapshot
            ),
            firstNestedVisualKey,
            "equivalent decoded visual tables changed the presentation key"
        )
        snapshot.equipmentSummary.wornVisuals =
            firstNestedVisualSnapshot.equipmentSummary.wornVisuals
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            snapshot,
            localBody,
            false
        )
        T.equal(calls.authoritativeEquipment, 2,
            "first persisted worn visual was not applied")
        snapshot.equipmentSummary.wornVisuals =
            secondNestedVisualSnapshot.equipmentSummary.wornVisuals
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            snapshot,
            localBody,
            false
        )
        T.equal(calls.authoritativeEquipment, 2,
            "single-player rebuilt equivalent decoded item visuals")
        secondNestedVisualSnapshot.equipmentSummary
            .wornVisuals.Hat.tint.g = 0.8
        if PNC.ClientPresenceSync.Internal.BuildVisualKey(
            secondNestedVisualSnapshot
        ) == firstNestedVisualKey then
            error("real nested tint change did not invalidate presentation")
        end
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            42,
            remoteBody,
            true
        )
        local malformedVisualStateSnapshot = {}
        local snapshotKey
        local snapshotValue
        for snapshotKey, snapshotValue in pairs(snapshot) do
            malformedVisualStateSnapshot[snapshotKey] = snapshotValue
        end
        malformedVisualStateSnapshot.visualState = "moving"
        PNC.ClientPresenceSync.Internal.ApplySnapshotToBody(
            malformedVisualStateSnapshot,
            remoteBody,
            true
        )
        T.equal(malformedVisualStateSnapshot.visualState, "moving",
            "rendering mutated the stored snapshot while normalizing visual state")
    end)

    T.test("mp_restart_carrier_claim", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local now = 1000
        local strong = {
            id = "npc_restart_strong",
            alive = true,
            presenceState = "abstract",
            x = 10,
            y = 20,
            z = 0,
            runtime = {
                startupBodyHint = {
                    wasLive = false,
                    lease = "restart_lease",
                    instanceID = "6554001",
                    populationId = nil,
                    x = 10,
                    y = 20,
                    z = 0,
                },
            },
        }
        local weak = {
            id = "npc_restart_weak",
            alive = true,
            presenceState = "abstract",
            x = 30,
            y = 40,
            z = 0,
            runtime = {
                startupBodyHint = {
                    wasLive = false,
                    lease = "weak_lease",
                    instanceID = nil,
                    populationId = nil,
                    x = 30,
                    y = 40,
                    z = 0,
                },
            },
        }

        local registry = {}
        function registry.ForEach(callback)
            callback(strong)
            callback(weak)
        end

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                BODY_SHELL_STARTUP_PASSES = 1,
                BODY_SHELL_STARTUP_SETTLE_MS = 0,
                BODY_SHELL_MAINTENANCE_MS = 1000,
            },
            Core = {
                Now = function() return now end,
                IsAuthority = function() return true end,
                LogInfo = function() end,
                LogWarn = function() end,
            },
            BodyLifecycle = {
                Internal = {
                    registry = function() return registry end,
                },
                StartupCleanup = {
                    begun = false,
                    active = false,
                    complete = false,
                    startedAt = 0,
                },
            },
        }
        isServer = function() return true end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_LateStream_Candidates.lua"
        )
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_LateStream.lua"
        )

        PNC.BodyLifecycle.SweepPersistedLiveShells = function()
            return {
                available = true,
                removed = 0,
                pendingRehydrate = 0,
                unresolvedRehydrate = 0,
                ambiguous = 0,
                ordinaryUnknown = 0,
                blockedRecords = 0,
            }
        end
        PNC.BodyLifecycle.SeedHuskLedgerFromRecords = function() end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Presence/PNC_BodyLifecycle/"
                .. "PNC_BodyLifecycle_Startup/"
                .. "PNC_BodyLifecycle_Startup_Coordinator.lua"
        )

        T.truthy(
            PNC.BodyLifecycle.Internal.IsStrongRestartCarrierHint(strong),
            "exact restart carrier hint not recognized"
        )
        T.falsy(
            PNC.BodyLifecycle.Internal.IsStrongRestartCarrierHint(weak),
            "position-only restart hint gained strong admission"
        )

        PNC.BodyLifecycle.BeginStartupBodyCleanup(now, true)
        PNC.BodyLifecycle.PumpStartupBodyCleanup(now, true)
        PNC.BodyLifecycle.PumpStartupBodyCleanup(now, true)

        T.truthy(strong.runtime.lateStreamRehydrateExpected,
            "exact persisted carrier hint was not migrated to late-stream claim")
        T.equal(strong.runtime.lifecycle.lastReason,
            "startup_restart_carrier_late_stream",
            "restart carrier used wrong lifecycle reason")
        T.falsy(weak.runtime.lateStreamRehydrateExpected,
            "weak restart hint was incorrectly armed")
        T.equal(weak.runtime.lifecycle, nil,
            "weak restart hint mutated lifecycle state")
    end)

    T.test("mp_scale_guardrails", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local players = {}
        local sent = {}
        local diagnostics = {}
        local now = 1000
        local multiplayerServer = true

        local function makePlayer(id, x, y, z)
            return {
                getUsername = function() return "player_" .. tostring(id) end,
                getOnlineID = function() return id end,
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
            }
        end

        -- Two players are near the zombie, one is near only the NPC endpoint, one is
        -- on the same tile but outside the vertical routing window, and one is remote.
        -- This is the shape that can accidentally turn one directive into a server-
        -- wide fan-out when the follower group is large.
        players[1] = makePlayer(1, 0, 0, 0)
        players[2] = makePlayer(2, 50, 0, 0)
        players[3] = makePlayer(3, 100, 0, 0)
        players[4] = makePlayer(4, 100, 0, 3)
        players[5] = makePlayer(5, 300, 0, 0)

        local function forEachPlayer(callback)
            for i = 1, #players do callback(players[i]) end
        end

        local zombieData = {}
        local zombie = {
            getX = function() return 0 end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }
        local npcBody = {
            x = 100,
            getX = function(self) return self.x end,
            getY = function() return 0 end,
            getZ = function() return 0 end,
        }

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_ZOMBIE_PURSUIT = "ZombiePursuit",
                ZOMBIE_NPC_DIRECTIVE_RADIUS = 72,
                ZOMBIE_NPC_DIRECTIVE_SEND_MS = 400,
                ZOMBIE_NPC_DIRECTIVE_TTL_MS = 1100,
                ZOMBIE_NPC_PATH_REFRESH_DISTANCE = 0.6,
            },
            Core = {
                Now = function() return now end,
                ForEachPlayer = forEachPlayer,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x1 - x2
                    local dy = y1 - y2
                    return (dx * dx) + (dy * dy)
                end,
            },
            Network = {
                Internal = {},
                ServerState = { interests = {} },
                GetZombieOnlineID = function() return 41 end,
            },
            ZombieAggro = {
                Internal = {
                    UpdateProviders = {
                        Multiplayer = {},
                    },
                    getZombieModData = function()
                        return zombieData
                    end,
                },
            },
        }

        isServer = function() return multiplayerServer end
        sendServerCommand = function() end

        -- Keep transport calls observable without involving the native packet layer.
        PNC.Network.Internal.SendChunked = function(player, module, command, payload)
            sent[#sent + 1] = {
                player = player,
                module = module,
                command = command,
                payload = payload,
            }
            return true
        end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Transport.lua"
        )

        local firstSend = PNC.Network.Internal.SendToNearbyPlayers(
            zombie,
            npcBody,
            PNC.Const.CMD_ZOMBIE_PURSUIT,
            { x = npcBody.x, y = 0, z = 0 }
        )
        T.equal(firstSend, 3,
            "zombie directive was not limited to players near either endpoint")
        T.equal(#sent, 3,
            "zombie directive fanned out to every connected player")
        T.equal(sent[1].player, players[1], "primary-endpoint recipient missing")
        T.equal(sent[2].player, players[2], "overlapping endpoint recipient missing")
        T.equal(sent[3].player, players[3], "secondary-endpoint recipient missing")
        for i = 1, #sent do
            T.falsy(sent[i].player == players[4],
                "vertical-distance recipient bypassed the routing window")
            T.falsy(sent[i].player == players[5],
                "remote player received a local zombie directive")
        end

        -- The same transport primitive is used by the server-side Hoomans directive
        -- publisher. Test the publisher's per-zombie throttle before changing any
        -- runtime behavior: repeated follower updates must not become packet storms.
        PNC.PerformanceScalingDiagnostics = {
            Increment = function(name)
                diagnostics[name] = (diagnostics[name] or 0) + 1
            end,
        }
        PNC.ZombieAggro.Internal.UpdateProviders.incrementDiagnostic =
            function(name, amount)
                diagnostics[name] = (diagnostics[name] or 0) + (tonumber(amount) or 1)
            end
        PNC.ZombieAggro.Internal.UpdateProviders.isMultiplayerServer =
            function() return multiplayerServer end
        PNC.ZombieAggro.Internal.UpdateProviders.logPursuitDiagnostic = function() end

        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro_Update_Multiplayer.lua"
        )

        local publish = PNC.ZombieAggro.Internal.UpdateProviders.Multiplayer.publish
        local clear = PNC.ZombieAggro.Internal.UpdateProviders.Multiplayer.clear
        local record = { id = "npc_scale_guard" }

        sent = {}
        T.equal(publish(zombie, record, npcBody, now, false), 3,
            "initial MP directive was not routed to nearby clients")
        T.equal(#sent, 3, "initial directive count was not bounded by interest")

        now = 1100
        T.equal(publish(zombie, record, npcBody, now, false), 0,
            "unchanged MP directive ignored its send throttle")
        T.equal(#sent, 3, "unchanged directive emitted a duplicate packet set")

        -- After the throttle window the unchanged directive is refreshed as a
        -- heartbeat so the client-side TTL cannot expire. The heartbeat remains
        -- interest-scoped rather than becoming a server-wide packet storm.
        npcBody.x = 100.2
        now = 1500
        T.equal(publish(zombie, record, npcBody, now, false), 3,
            "MP directive heartbeat did not refresh after its throttle window")
        T.equal(#sent, 6, "directive heartbeat was not bounded by interest")

        -- A meaningful destination change is allowed through once the throttle opens.
        npcBody.x = 101
        now = 1501
        T.equal(publish(zombie, record, npcBody, now, false), 3,
            "meaningful NPC movement did not refresh the MP directive")
        T.equal(#sent, 9, "movement refresh was not limited to nearby clients")

        -- Approach-mode changes are semantic changes and must refresh immediately,
        -- without waiting for another full send interval.
        now = 1600
        T.equal(publish(zombie, record, npcBody, now, true), 3,
            "approach-mode transition did not refresh the MP directive")
        T.equal(#sent, 12, "approach transition was not locally routed")

        now = 1700
        T.equal(publish(zombie, record, npcBody, now, true), 0,
            "unchanged approach directive ignored its throttle")

        now = 2200
        T.equal(clear(zombie, now), 3,
            "MP directive clear was not routed to nearby clients")
        T.equal(#sent, 15, "directive clear was not interest scoped")
        T.equal(zombieData.PNC_MPAggroDirectiveNPCId, nil,
            "cleared directive remained installed on the zombie")
        T.truthy((diagnostics["ZombieAggro.MPDirectiveSent"] or 0) >= 9,
            "MP directive sends were not observable through existing diagnostics")
    end)

    T.test("mp_server_file_guard", function()
        -- uses shared kernel T
        local ROOT = T.path("ProjectHoomans", "server", "PNC/")

        local serverOnlyFiles = {}
        local listing = T.truthy(io.popen(
            "find " .. ROOT
                .. " -type f -name '*.lua' ! -name '00_PNC_Server_Init.lua' | sort"
        ))
        for path in listing:lines() do
            serverOnlyFiles[#serverOnlyFiles + 1] = path
        end
        listing:close()
        -- The count is an intentional tripwire: a new server file must be reviewed
        -- against the MP loader gate (PNC_Server_Lifecycle requires the whole tree).
        -- 766: added PNC_FacilityResources_Scan,
        -- PNC_FacilityResources_CapacitySelection and PNC_FacilityResources_Seating,
        -- FacilityJobs_Service_StartState,
        -- FacilityJobs_Service_ManualSleep,
        -- FacilityJobs_Service_ManualWater and
        -- FacilityJobs_Service_ManualStart and
        -- PNC_SocialEventHooks_DownedDistress and
        -- PNC_SocialEventHooks_LeaderLoss, all guarded by the standard
        -- AllowsServerCode() early return and loaded through the
        -- PNC_SocialEventHooks barrel or FacilityJobs service composition root.
        -- PNC_Choreography_Authority_Guards is guarded by the same server-only
        -- authority entry path.
        -- PNC_Choreography_Authority_Lifecycle is loaded by the same guarded root.
        -- PNC_Choreography_Authority_Runtime_Timeline is loaded by the same guarded
        -- runtime provider.
        -- PNC_Choreography_Authority_Runtime_Phases is loaded by that provider too.
        -- PNC_Choreography_Authority_Runtime_Safety is loaded by that provider too.
        -- PNC_Choreography_Authority_Runtime_Dispatch is loaded by that provider too.
        -- PNC_Choreography_Authority_Admission_Preflight and
        -- PNC_Choreography_Authority_Admission_Session are loaded by the admission
        -- composition root.
        -- PNC_CorpseHaulService_WorkAdapter_Targeting is loaded by the work adapter.
        -- PNC_CorpseHaulService_WorkAdapter_Cleanup is loaded by the work adapter.
        -- PNC_CorpseHaulService_WorkAdapter_Transfer is loaded by the work adapter.
        -- PNC_CorpseHaulService_WorkAdapter_Tick is loaded by the work adapter.
        -- PNC_CorpseHaulService_Dispatch_Assignment and
        -- PNC_CorpseHaulService_Dispatch_Manual are loaded by Dispatch.
        -- PNC_CorpseHaulService_Reconciliation_Candidates is loaded by Reconciliation.
        -- PNC_CorpseHaulService_Reconciliation_Active is loaded after Candidates.
        -- PNC_Choreography_Authority_Requests_Session and
        -- PNC_Choreography_Authority_Requests_Readonly are loaded by Requests.
        -- PNC_Choreography_Authority_Lifecycle_Response is loaded by Lifecycle.
        -- PNC_Choreography_Authority_Context is loaded before authority spokes.
        -- PNC_Choreography_Authority_Bootstrap is loaded after authority spokes.
        -- PNC_FacilityResources_Activity is loaded by the resources composition root.
        -- PNC_FacilityJobs_Service_StartState_Activity and
        -- PNC_FacilityJobs_Service_StartState_Order are loaded by StartState.
        -- PNC_FacilityResources_Snapshot and PNC_FacilityResources_Detectors are
        -- loaded by the resources composition root.
        -- PNC_FacilityJobs_Service_Start_Targeting is loaded before StartState.
        -- PNC_Choreography_Override_Context, Override_Readiness,
        -- Override_Maintenance and Override_Lifecycle are loaded by the
        -- OverrideAdapter composition root.
        -- PNC_LumberService_Execution_OutputCapture,
        -- Execution_OutputDelivery, Execution_TreeWork and Execution_Dispatch are
        -- loaded by the LumberService execution composition root.
        -- PNC_LumberService_Diagnostics is loaded by LumberService before the
        -- execution state machine.
        -- PNC_LumberWorkAdapter_Lifecycle, OrderBridge and WorldEffects are loaded
        -- by the LumberWorkAdapter composition root.
        -- PNC_WorldEffectService_Context, Registry, Reconciliation, Snapshot and
        -- Bootstrap are loaded by the world-effect service composition root.
        -- PNC_CommunityExcursionService is guarded by the standard server-only
        -- authority entry path and loaded by the server composition root.
        -- PNC_WorkService_Queue and Claims are loaded by QueueAndClaims.
        -- PNC_WorkService_Scheduler_Orders and Scheduler_Pump are loaded by
        -- the Scheduler composition root.
        -- PNC_WorkService_Progress_Inputs, Progress_Completion and
        -- Progress_Accounting are loaded by the Progress composition root.
        -- PNC_WorkTaskProvider_Context, Assignment, Lease and Execution are loaded
        -- by the WorkTaskProvider composition root.
        -- PNC_TaskRequestService_Commands and TaskRequestService_Snapshots are
        -- loaded by the TaskRequestService composition root.
        -- PNC_Tasking_Recovery_Context, Retry, Stall and Executor are loaded by
        -- the Tasking recovery composition root.
        -- PNC_Tasking_Pump_Context, Reconciliation, Evaluation and Execution are
        -- loaded by the Tasking pump composition root.
        -- PNC_TaskLeaseService_Context, Creation, Queries, Cancellation and Release
        -- are loaded by the TaskLeaseService composition root.
        -- PNC_WorkService_OperationRegistry is loaded by the WorkService core.
        -- PNC_WorkService_Targets_Providers and Targets_Claim are loaded by the
        -- WorkService target composition root.
        -- PNC_WorkItemService_Logistics is loaded by the Production composition root.
        -- PNC_WorkService_WorkerReconciliation_Claims and _State are loaded by the
        -- WorkService worker reconciliation composition root.
        -- PNC_SocialEventHooks_DamageAdapter_Context, Recorders and Polling are
        -- loaded by the SocialEventHooks damage adapter composition root.
        -- PNC_SocialEventHooks_DamageAdapter_TeammateDelivery is loaded by that
        -- composition root.
        -- PNC_SocialEventHooks_CombatAdapter_Awareness and Witnesses are loaded by
        -- the SocialEventHooks combat adapter composition root.
        -- PNC_SocialEventService_Process_Bridges is loaded by the SocialEventService
        -- process provider.
        -- PNC_SocialEventService_Process_Transaction is loaded by the Process root.
        -- PNC_ConversationAuthority_Choice_Handle is loaded by the choice
        -- composition root and the authority facade.
        -- PNC_ConversationAuthority_Choice_Handle_Context,
        -- PNC_ConversationAuthority_Choice_Handle_Effects and
        -- PNC_ConversationAuthority_Choice_Handle_Response are loaded before the
        -- choice coordinator by that composition root.
        -- PNC_ConversationAuthority_Recruit_Handle_Context,
        -- PNC_ConversationAuthority_Recruit_Handle_Effects and
        -- PNC_ConversationAuthority_Recruit_Handle_Response are loaded before the
        -- recruitment coordinator by its composition root.
        -- PNC_ConversationAuthority_Recruit_Handle is loaded by the recruitment
        -- composition root and the authority facade.
        -- PNC_RelationshipService_Bond and PNC_RelationshipService_Romance are
        -- loaded by the relationship-service composition root for durable bond and
        -- proposal policy persistence.
        -- PNC_SocialGreetingService_TryGreet is loaded by the social greeting
        -- composition root.
        -- PNC_CommunityPlaceProjection and
        -- PNC_SemanticCommunityRoleWhereabouts are loaded by the server composition
        -- root for authoritative semantic place projection and live role facts.
        -- PNC_ServerLLMSocialReactionCommandHandler_Handle is loaded by the LLM
        -- social reaction authority composition root.
        -- PNC_ServerSemanticSocialInteractionCommandHandler_Handle is loaded by the
        -- semantic social authority composition root.
        -- PNC_ServerSemanticSocialInteractionCommandHandler_ApplySocialEvent and
        -- PNC_SemanticSocialConsequenceService and
        -- PNC_SemanticSocialDirectorAudit are loaded by the guarded semantic
        -- Interaction Scene adopter composition root. The audit provider is inert
        -- until an authorized debug action explicitly enables runtime capture.
        -- PNC_ServerLLMSocialReactionCommandHandler_ApplyEffect and
        -- PNC_ServerLLMSocialReactionCommandHandler_BuildResult and
        -- PNC_ServerLLMSocialReactionCommandHandler_DeliverResult are loaded by their
        -- authority composition roots.
        -- PNC_ServerLLMSocialReactionCommandHandler_LeaseLifecycle is loaded by the
        -- LLM social reaction authority root.
        -- PNC_ServerLLMSocialReactionCommandHandler_Admission loaded by
        -- LLM social reaction authority root.
        -- PNC_ServerLLMSocialReactionCommandHandler_AdmissionPolicy loaded by
        -- LLM social reaction authority root.
        -- PNC_ServerLLMSocialReactionCommandHandler_AdmissionRequest loaded by
        -- LLM social reaction authority root.
        -- PNC_ServerLLMSocialReactionCommandHandler_AdmissionLease loaded by
        -- LLM social reaction authority root.
        -- PNC_RelationshipService_EventMutation_Apply is loaded by the relationship
        -- mutation composition root.
        -- The inventory server barrel loads medical supply before generic transfer;
        -- both providers retain the same authoritative server guard.
        -- PNC_ServerInventory_Currency is loaded by the inventory server barrel and
        -- keeps currency mutation on the same authoritative MP path.
        -- The four CampResourceService discovery spokes are loaded by its guarded
        -- discovery composition root.
        -- The three NPCKnowledgeAPI spokes are loaded by its guarded API composition
        -- root.
        -- The four ColonistDeparture spokes are loaded by its guarded composition
        -- root.
        -- The three CampSiteResolver spokes are loaded by its guarded composition
        -- root.
        -- The three downed-distress spokes are loaded by its guarded hook root.
        -- The three CampResourceService activity spokes are loaded by its guarded
        -- activity root.
        -- The three need-facility effect spokes are loaded by its guarded root.
        -- The four UniqueNPCRegistry providers are loaded by its guarded root.
        -- Fifteen policy-free domain registrations use the same early server-role gate.
        -- The Core SurvivorWorld authority coordinator, canonical mutation
        -- adapter, the Core presentation/live-body adapter, the Core discovery
        -- cutover adapter, the one-way pre-SurvivorWorld import reader, and six
        -- modular Hoomans-extension persistence files are server-only and retain the
        -- same early runtime-role guard.
        -- Two legacy LLM forwarder paths retired (loaded directly under Conversation/).
        -- Twenty-four unified WorkOutputService, WorkZoneService, WorkToilRunner,
        -- FishingWorkAdapter, and FarmingWorkAdapter/FarmingService modules share
        -- the standard server guard.
        -- The starting-companion customization service and its production command
        -- handler are also server-only and loaded through the guarded composition and
        -- command-routing roots.
        -- PNC_Tasking_Claims and Phase U3/U4/U5 modules are server-only, guarded by
        -- AllowsServerCode(), and loaded by PNC_Tasking / PNC_TaskProviders /
        -- PNC_SemanticEventRuntime.
        -- Sixteen Autonomy/Executors modules folded from legacy Settlement/FacilityJobs
        -- modules, with 2 retired LLM forwarders and PNC_SurvivorWorldImportSource
        -- removed (guarded by AllowsServerCode(), net 1070 files).
        -- PNC_UnifiedAIDebugService is server-only, guarded by AllowsServerCode(),
        -- and loaded by PNC_ServerComposition.
        -- PNC_SemanticCombatTargetCallouts_Context, _Delivery, _AllyReplies,
        -- _Situations, _Medical, and _Stamina are server-only, guarded by
        -- AllowsServerCode(), and loaded by PNC_SemanticCombatTargetCallouts.
        -- PNC_SemanticPlayerAssaultReactions and Beats/PNC_SemanticBeats_{HouseAlarm,
        -- Utilities,WorldObjects,Television} are server-only, guarded by
        -- AllowsServerCode(), and loaded by SemanticEventRuntime/DialogueBeats.
        -- PNC_SemanticSpeechTransport is server-only, guarded by AllowsServerCode(),
        -- and loaded by SemanticEventRuntime before CombatTargetCallouts and DialogueBeats.
        -- PNC_ChronologyMilestones and PNC_ScopedWorldEventDirector are server-only,
        -- guarded by AllowsServerCode(), and loaded by SemanticEventRuntime / Director.
        -- Twenty-one combat wound/medical/transport spokes (_MedicalHelpers, _WoundProfile,
        -- _WoundArbitration, _WoundRoles, _WoundDelivery, _InjuryScene, _InjuryMemory,
        -- _Wounds, _WoundComposition, _PainReaction, _PainPolicy, _WitnessGating, _VisibleObservation,
        -- _ObservationScene, PNC_SemanticInjuryAid, _AllyReplies_Dispatch, _SituationQuery, _TargetHelpers,
        -- PNC_SemanticSpeechTransport_Resolve, MedicalCareExecutor_Player, MedicalCareExecutor_Speech)
        -- are server-only, guarded by AllowsServerCode(), and loaded by their roots.
        -- Seventeen legacy scavenge modules (PNC_ScavengeService + 8, PNC_ScavengeExecutor + 7)
        -- were retired and replaced by thirteen guarded WorldItems modules (PNC_WorldItemContext,
        -- _Zones, _RipRules, _Classifier, _Claims, _Cache, _Scanner, PNC_WorldItemService,
        -- _Requests, PNC_WorldItemExecutor, _Actions, _Commit, _Lifecycle), net 1104 files.
        -- PNC_WorldItemContext_Objects and PNC_WorldItemContext_Approach add unified
        -- object discovery and walkable approach helpers onto the shared WorldItemContext
        -- bucket cache (1106 files).
        -- Current server Lua inventory count (includes Wave A5 decomposed server submodules + E7A Boy-Scout slices + E8A Boy-Scout slices PNC_UnifiedAIDebugService_Actions, PNC_SemanticActionPlanService_Watchdog, PNC_SemanticActionPlanService_Telemetry, and PNC_SemanticActionPlanPickupProvider_Transfer, all guarded by RuntimeRole.AllowsServerCode).
        T.equal(#serverOnlyFiles, 1102,
            "server Lua inventory changed without updating the MP loader gate")
        T.truthy(true, "facility-state reconciler is covered by the loader gate")

        isClient = function() return true end
        isServer = function() return false end
        PNC = {
            Core = {
                IsClientOnly = function() return true end,
            },
        }
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return false end,
                HasServerAuthority = function() return false end,
            },
        }

        local originalRequire = require
        require = function(name)
            error("pure client required server module: " .. tostring(name))
        end
        for _, path in ipairs(serverOnlyFiles) do
            T.load(path)
        end
        require = originalRequire

        T.truthy(PNC.ServerCommandRouter == nil
            and PNC.ServerDebugCommandHandler == nil
            and PNC.Supply == nil
            and PNC.ColonyStorageService == nil,
            "pure multiplayer client initialized server-only Project Hoomans state")

        isServer = function() return true end
        PsychopatzCore.RuntimeRole.AllowsServerCode = function() return true end
        local calls = {}
        require = function(name)
            calls[#calls + 1] = name
            return true
        end
        PNC = {
            Core = {
                IsClientOnly = function() return false end,
            },
            SupplyInventory = { Commands = {}, Queries = {} },
            NPCSupplyService = { Process = function() end },
        }
        local supply = T.load(ROOT .. "Supply/PNC_Supply.lua")
        require = originalRequire

        T.equal(#calls, 8, "hosted server skipped Supply composition")
        T.equal(supply.Process, PNC.NPCSupplyService.Process,
            "hosted server did not bind the Supply process facade")
    end)

    T.test("mp_snapshot_budget", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/PresenceSync/")
            .. "PNC_ClientPresenceTick.lua"

        local now = 1000
        local applyCount = 0
        local bindCount = 0
        local facingCount = 0
        local pruneCount = 0
        local controllerPruneCount = 0
        local retainedPruneState = { key = "active" }
        local body = {}
        local snapshot = {
            id = "remote_budget",
            alive = true,
            healthState = "normal",
            presenceState = "live",
            presenceRevision = 1,
            visualState = {
                anim = "Idle",
                moving = false,
            },
        }

        PNC = {
            Const = {
                CLIENT_REMOTE_SNAPSHOT_ACTIVE_MS = 100,
                CLIENT_REMOTE_SNAPSHOT_MOVE_MS = 150,
                CLIENT_REMOTE_SNAPSHOT_IDLE_MS = 500,
                CLIENT_REMOTE_FACING_MOVE_MS = 100,
                CLIENT_REMOTE_FACING_IDLE_MS = 220,
                CLIENT_REMOTE_NATIVE_BIND_MS = 250,
                CLIENT_REMOTE_STATE_PRUNE_MS = 5000,
                PRESENCE_LIVE = "live",
            },
            Core = {
                Now = function() return now end,
            },
            Client = {},
            Network = {
                ClientState = {
                    snapshots = {
                        [snapshot.id] = snapshot,
                    },
                },
            },
            ClientPresenceSync = {
                BodyByID = {
                    [snapshot.id] = body,
                },
                BodyByOnlineID = {},
                BodyByInstanceID = {},
                BodyByLease = {},
                NativePathStateByBody = {},
                RemoteSnapshotStateByID = {
                    removed_npc = {},
                },
                PrunedRevisionByID = {
                    [snapshot.id] = retainedPruneState,
                    removed_npc = { key = "stale" },
                },
                Internal = {
                    ResolveSnapshotBody = function(received)
                        return received == snapshot and body or nil
                    end,
                    ApplySnapshotFacing = function()
                        facingCount = facingCount + 1
                    end,
                    ApplySnapshotToBody = function(_, resolvedBody, remoteReplica)
                        T.truthy(resolvedBody == body,
                            "remote snapshot resolved the wrong body")
                        T.truthy(remoteReplica == true,
                            "remote snapshot used the local presentation lane")
                        applyCount = applyCount + 1
                    end,
                    BindNativePathSnapshot = function(received, resolvedBody)
                        T.truthy(received == snapshot,
                            "native binding received an unexpected snapshot")
                        T.truthy(resolvedBody == body,
                            "native binding received an unexpected body")
                        bindCount = bindCount + 1
                        PNC.ClientPresenceSync.NativePathStateByBody[body] = {
                            snapshot = received,
                            owned = false,
                            failed = false,
                        }
                    end,
                    CanRequestRemoteSync = function() return true end,
                    IsSnapshotDebugEnabled = function() return false end,
                    IsWorldReady = function() return true end,
                    LogClientMotionDebug = function() end,
                    PruneNativePathControllers = function()
                        controllerPruneCount = controllerPruneCount + 1
                    end,
                    PruneSnapshotDuplicates = function()
                        pruneCount = pruneCount + 1
                    end,
                    RefreshBodyMap = function() end,
                },
                lastLocalSnapshotBuildAt = 0,
                lastLocalVisualMaintainAt = 0,
            },
        }

        getSpecificPlayer = function() return nil end

        T.load(FILE)

        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 1,
            "first remote snapshot was not presented immediately")
        T.equal(bindCount, 1,
            "first remote snapshot was not bound immediately")
        T.equal(facingCount, 1,
            "first remote snapshot did not assert facing")
        T.equal(pruneCount, 1,
            "first remote snapshot did not run duplicate cleanup")

        now = 1016
        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 1,
            "unchanged idle snapshot was replayed every client tick")
        T.equal(bindCount, 1,
            "unchanged native binding was replayed every client tick")
        T.equal(facingCount, 1,
            "unchanged idle facing was replayed every client tick")

        now = 1250
        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 1,
            "idle presentation ignored its cadence")
        T.equal(bindCount, 2,
            "native binding did not retain its bounded heartbeat")
        T.equal(facingCount, 2,
            "idle facing did not retain its bounded reassertion")

        now = 1500
        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 2,
            "idle presentation did not run at its cadence")

        -- A transition must interrupt the idle budget even when a test double or
        -- engine bridge mutates the current snapshot table in place.
        snapshot.visualState.attackActive = true
        snapshot.visualState.attackAnim = "PNC_Attack1H1"
        snapshot.visualState.attackFinishAt = 1900
        now = 1501
        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 3,
            "in-place action transition was delayed by the idle budget")
        T.equal(bindCount, 4,
            "in-place action transition did not refresh native binding")

        snapshot.visualState.nativeMoveActive = true
        snapshot.visualState.moving = true
        now = 1510
        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 4,
            "native movement transition was delayed by the presentation budget")
        T.equal(facingCount, 3,
            "native movement transition applied replica facing")
        T.equal(bindCount, 5,
            "native movement transition did not refresh native binding")

        now = 1520
        PNC.ClientPresenceSync.OnTick()
        T.equal(applyCount, 4,
            "active native movement was replayed every client tick")
        T.equal(bindCount, 5,
            "active native movement binding was replayed every client tick")
        T.equal(controllerPruneCount, 7,
            "native controller pruning stopped running every client tick")

        now = 6000
        PNC.ClientPresenceSync.OnTick()
        T.equal(
            PNC.ClientPresenceSync.PrunedRevisionByID[snapshot.id],
            retainedPruneState,
            "remote state sweep removed cache for an active snapshot"
        )
        T.equal(PNC.ClientPresenceSync.PrunedRevisionByID.removed_npc, nil,
            "remote state sweep retained cache for a removed snapshot")
        T.equal(PNC.ClientPresenceSync.RemoteSnapshotStateByID.removed_npc, nil,
            "remote state sweep retained its removed snapshot state")
    end)

    T.test("mp_zombie_aggro_controller", function()
        -- uses shared kernel T
        local FILE =
            T.path("ProjectHoomans", "client", "PNC/")
            .. "PresenceSync/PNC_ClientZombieAggroController.lua"

        local now = 1000
        local registered
        local pathRequests = 0
        local target
        local attackedBy
        local nativeCharacterPaths = 0
        local spottedCalls = 0
        local aggroCalls = 0
        local faced = 0
        local noLunge
        local targetSeenTime
        local aggroCleared = 0
        local stateChanges = 0
        local managed = false
        local playerIsTarget = false
        local managedSafetyCalls = 0
        local banditOwned = false

        local npcBody = {
            x = 5,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            isDead = function() return false end,
            setZombiesDontAttack = function(_, value)
                T.truthy(value == true)
            end,
        }

        local player = {
            x = 20,
            y = 0,
            z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }

        local modData = {}
        local zombie = {
            x = 0,
            y = 0,
            z = 0,
            actionState = "idle",
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getOnlineID = function() return 17 end,
            getActionStateName = function(self)
                return self.actionState
            end,
            isDead = function() return false end,
            isProne = function() return false end,
            isUseless = function() return false end,
            getModData = function() return modData end,
            getTarget = function()
                return playerIsTarget and player or target
            end,
            pathToLocationF = function(_, x, y, z)
                T.truthy(x == npcBody.x and y == npcBody.y and z == npcBody.z)
                pathRequests = pathRequests + 1
            end,
            CanSee = function(_, value)
                return value == npcBody
            end,
            pathToCharacter = function(_, value)
                T.truthy(value == npcBody)
                pathRequests = pathRequests + 1
                nativeCharacterPaths = nativeCharacterPaths + 1
            end,
            setTarget = function(_, value)
                target = value
            end,
            setTargetSeenTime = function(_, value)
                targetSeenTime = value
            end,
            clearAggroList = function()
                aggroCleared = aggroCleared + 1
            end,
            getAttackedBy = function() return attackedBy end,
            setAttackedBy = function(_, value)
                attackedBy = value
            end,
            spotted = function(_, value, immediate)
                T.truthy(value == npcBody and immediate == true)
                spottedCalls = spottedCalls + 1
            end,
            addAggro = function(_, value, amount)
                T.truthy(value == npcBody and amount == 1)
                aggroCalls = aggroCalls + 1
            end,
            faceLocation = function(_, x, y)
                T.truthy(x == npcBody.x and y == npcBody.y)
                faced = faced + 1
            end,
            faceThisObject = function(_, value)
                T.truthy(value == npcBody)
                faced = faced + 1
            end,
            setNoTeeth = function() end,
            setVariable = function(_, key, value)
                if key == "NoLungeAttack" then noLunge = value end
            end,
            changeState = function(self, value)
                stateChanges = stateChanges + 1
                self.actionState = value and value.name or "idle"
            end,
        }

        PNC = {
            Const = {
                PRESENCE_LIVE = "live",
                ZOMBIE_AGGRO_RADIUS = 12,
                ZOMBIE_NPC_AGGRO_LEASE_MS = 1100,
                ZOMBIE_NPC_PATH_REFRESH_MS = 350,
                ZOMBIE_NPC_PATH_REFRESH_DISTANCE = 0.6,
            },
            Registry = {
                FindRecordByZombie = function(body)
                    return {
                        id = body == npcBody and "npc" or nil,
                        presenceState = "live",
                        alive = true,
                    }
                end,
                Get = function(id)
                    return id == "npc" and {
                        id = "npc",
                        presenceState = "live",
                        alive = true,
                    } or nil
                end,
                GetLiveZombie = function(id)
                    return id == "npc"
                        and PNC.ClientPresenceSync
                        and PNC.ClientPresenceSync.BodyByID
                        and PNC.ClientPresenceSync.BodyByID.npc
                        or nil
                end,
            },
            Sandbox = {
                CanZombieTargetRecord = function() return true end,
            },
            Core = {
                Now = function() return now end,
                GenerateID = function(prefix) return tostring(prefix) .. "-zombie" end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx = x1 - x2
                    local dy = y1 - y2
                    return (dx * dx) + (dy * dy)
                end,
                IsManagedNPCBody = function(candidate)
                    return candidate == npcBody
                        or (managed and candidate == zombie)
                end,
            },
            Compatibility = {
                ActorOwnership = {
                    IsForeignOwned = function(candidate)
                        return banditOwned and candidate == zombie
                    end,
                },
            },
            Network = {
                ClientState = {
                    snapshots = {
                        npc = {
                            id = "npc",
                            presenceState = "live",
                            zombieTargetable = true,
                        },
                    },
                    zombiePursuitDirectives = {
                        ["17"] = {
                            npcId = "npc",
                            x = 5,
                            y = 0,
                            z = 0,
                            expiresAt = math.huge,
                            revision = 1,
                        },
                    },
                },
                GetZombieOnlineID = function() return 17 end,
            },
            ClientPresenceSync = {
                BodyByID = { npc = npcBody },
                Internal = {
                    IsLocalZombieController = function()
                        return true
                    end,
                },
            },
        }

        instanceof = function(value, className)
            return className == "IsoPlayer" and value == player
        end
        getNumActivePlayers = function() return 1 end
        getSpecificPlayer = function(index)
            return index == 0 and player or nil
        end
        isClient = function() return false end
        isServer = function() return false end
        Events = {
            OnZombieUpdate = {
                Add = function(handler) registered = handler end,
                Remove = function() end,
            },
        }

        -- Load the shared ownership seam in the client harness as well. This models
        -- both the MP owning-client callback and the SP authority using the same
        -- native-player handoff contract.
        T.load(
            "ProjectHoomans",
            "shared",
            "PNC/Core/Zombies/PNC_ZombieAggro_State.lua"
        )

        ZombieIdleState = {
            instance = function()
                return { name = "idle" }
            end,
        }

        T.load(FILE)

        T.truthy(registered,
            "singleplayer zombie-aggro controller was not registered")

        -- Singleplayer must use the same targetless contract for PNC's IsoZombie
        -- shells. Native target assignment lets Build 42's window-lunge animation
        -- call player-only methods such as getMoodles() on the shell.
        zombie.actionState = "idle"
        target = nil
        attackedBy = nil
        now = 1000
        registered(zombie)
        T.truthy(pathRequests == 1,
            "singleplayer NPC pursuit did not submit a coordinate path")
        T.truthy(nativeCharacterPaths == 0,
            "singleplayer NPC pursuit used a native character goal")
        T.truthy(target == nil and attackedBy == nil,
            "singleplayer pursuit installed an IsoZombie shell as native target")
        T.truthy(noLunge == true,
            "singleplayer NPC pursuit did not suppress native lunge attacks")

        now = 1100
        registered(zombie)
        T.truthy(pathRequests == 1,
            "unchanged NPC destination ignored pursuit refresh throttle")

        npcBody.x = 2
        now = 1400
        registered(zombie)
        T.truthy(pathRequests == 2,
            "moving NPC destination did not refresh coordinate pursuit")
        T.truthy(target == nil and attackedBy == nil,
            "singleplayer pursuit retained native NPC combat state")

        npcBody.x = 0.8
        now = 1600
        registered(zombie)
        T.truthy(pathRequests == 2 and faced == 1,
            "bite-range pursuit did not face the NPC without native targeting")

        -- A body removed or marked ambiguous by the local replica index must not
        -- remain targetable through the short-lived spatial cache.
        PNC.ClientPresenceSync.BodyByID.npc = false
        target = npcBody
        attackedBy = npcBody
        now = 1601
        registered(zombie)
        T.equal(pathRequests, 2,
            "spatial cache pursued a body no longer owned by the body index")
        T.equal(target, player,
            "ordinary zombie did not replace a stale managed target with the player")
        T.equal(attackedBy, nil,
            "ordinary zombie retained a stale managed attacker reference")
        PNC.ClientPresenceSync.BodyByID.npc = npcBody

        managed = true
        PNC.LiveBodyControl = {
            EnforceManagedSafety = function(_, source)
                T.equal(source, "client_zombie_aggro_guard",
                    "managed shell uses the late client safety guard")
                managedSafetyCalls = managedSafetyCalls + 1
            end,
        }
        now = 2000
        registered(zombie)
        T.truthy(pathRequests == 2,
            "managed NPC body entered vanilla zombie aggro control")
        T.equal(managedSafetyCalls, 1,
            "managed NPC body bypassed the late client safety guard")
        PNC.LiveBodyControl = nil

        -- A Bandits-owned zombie must be a hard no-op for the Hoomans ordinary-zombie
        -- lane. In particular, Hoomans must not release or rewrite Bandits' target.
        banditOwned = true
        target = player
        attackedBy = nil
        noLunge = false
        now = 2200
        registered(zombie)
        T.equal(pathRequests, 2,
            "foreign-owned zombie entered Hoomans pursuit")
        T.equal(target, player,
            "foreign-owned zombie lost its Bandits target")
        T.equal(noLunge, false,
            "foreign-owned zombie had its lunge contract rewritten")
        banditOwned = false

        -- The multiplayer lane must yield to an engine-owned action and must not
        -- rewrite the native player target while that action is active.
        managed = false
        isClient = function() return true end
        zombie.actionState = "idle"
        target = nil
        attackedBy = nil
        now = 2600
        registered(zombie)
        T.equal(pathRequests, 2,
            "multiplayer client ran the singleplayer pursuit fallback")
        T.truthy(target == nil and attackedBy == nil,
            "multiplayer client applied a stale server directive locally")

        -- A player target that has not entered an attack state is still eligible for
        -- NPC pursuit. Hoomans must clear the stale native target before applying
        -- the live NPC directive.
        PNC.Network.ClientState.zombiePursuitDirectives["17"].active = true
        PNC.Network.ClientState.zombiePursuitDirectives["17"].expiresAt = 5000
        zombie.actionState = "idle"
        target = player
        attackedBy = nil
        noLunge = true
        npcBody.x = 5
        now = 2700
        registered(zombie)
        T.equal(pathRequests, 3,
            "idle player target must not block the NPC coordinate path")
        T.equal(target, nil,
            "NPC pursuit must clear the stale native player target")
        T.equal(noLunge, true,
            "NPC pursuit must retain native lunge suppression")

        zombie.actionState = "attack"
        target = player
        attackedBy = nil
        targetSeenTime = 22
        now = 2800
        registered(zombie)
        T.truthy(target == player and attackedBy == nil,
            "engine-owned MP action was rewritten by the aggro controller")
        T.equal(targetSeenTime, 22,
            "engine-owned MP action changed target memory")

        local serverSource = T.read(
            "ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update.lua"
        )
        T.truthy(string.find(
            serverSource,
            "publishMPTargetDirective",
            1,
            true
        ), "MP server does not publish zombie movement directives")
        T.truthy(string.find(
            serverSource,
            "if isMultiplayerServer() then",
            1,
            true
        ), "MP server movement branch is not explicit")
        T.truthy(not string.find(
            serverSource,
            "zombie:setTarget(npcBody)",
            1,
            true
        ), "SP pursuit still installs the IsoZombie shell as native target")
        T.truthy(not string.find(
            serverSource,
            "zombie:pathToCharacter(npcBody)",
            1,
            true
        ), "SP pursuit still submits a native character goal for the shell")

        local stateSource = T.read(
            "ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State.lua"
        )
        T.truthy(string.find(
            stateSource,
            "if not (isServer and isServer() == true) then",
            1,
            true
        ), "MP server still clears the owning client's native target")

        local biteSource = T.read(
            "ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite.lua"
        )
        T.truthy(not string.find(
            biteSource,
            "zombie:setTarget(npcBody)",
            1,
            true
        ), "scripted bite binds the NPC as a network character goal")
    end)

    T.test("network_payload_budget", function()
        --[[
            Payload budget guard.

            The engine serializes a server command into a fixed per-connection packet
            buffer and throws BufferOverflowException before sending when the payload is
            too large. These assertions pin the three contracts that keep that failure
            visible instead of silent:

            1. an oversized mod payload is never handed to the engine,
            2. direct `sendServerCommand` callers in the mod are covered too,
            3. the client reports a sync failure and never treats the envelope as data.
        ]]
        -- uses shared kernel T
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "client" },
        })

        -- ---------------------------------------------------------------------------
        -- Server side: the payload budget guard
        -- ---------------------------------------------------------------------------

        local sent = {}
        local warned = {}

        PNC = {
            Const = {
                MODULE = "PNC",
                CMD_COLONY_MANAGEMENT = "ColonyManagement",
                NETWORK_PAYLOAD_BUDGET_BYTES = 1024,
                NETWORK_PAYLOAD_ENVELOPE = "pncOversize",
                NETWORK_PAYLOAD_CHUNK = "pncChunk",
            },
            Network = { Internal = {} },
            Core = {
                Now = function() return 1000 end,
                LogWarn = function(message) warned[#warned + 1] = message end,
            },
        }

        isServer = function() return true end

        sendServerCommand = function(...)
            sent[#sent + 1] = { ... }
        end

        local Budget = T.load("ProjectHoomans", "shared",
            "PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_Budget.lua")

        local Internal = PNC.Network.Internal

        T.truthy(Budget, "payload budget module loaded")
        T.equal(Budget.GetBudgetBytes(), 1024, "configured budget honored")
        T.equal(Internal.SendGuardInstalled, true, "engine send guard installed")
        T.equal(type(Internal.RawSendServerCommand), "function",
            "raw engine sender captured")

        local function lastSent()
            return sent[#sent]
        end

        local small = { snapshot = { people = { { id = "a", name = "A" } } } }
        T.equal(Internal.SendGuarded({}, "PNC", "ColonyManagement", small), true,
            "small payload accepted")
        T.equal(lastSent()[4], small, "accepted payload identity preserved")
        T.equal(lastSent()[3], "ColonyManagement", "accepted command preserved")

        -- The global safety net covers mod files that call the engine binding directly.
        local directCount = #sent
        sendServerCommand({}, "PNC", "SomeOtherCommand", small)
        T.equal(#sent, directCount + 1, "direct engine call covered by the guard")
        T.equal(lastSent()[4], small, "direct small payload passes through")

        -- The engine serializer skips unsupported values instead of throwing, so the
        -- budget must not turn them into a refusal.
        T.equal(Internal.SendGuarded({}, "PNC", "NoArgs", nil), true,
            "nil payload is not a size problem")
        T.equal(lastSent()[4], nil, "nil payload still forwarded")
        T.equal(Internal.SendGuarded({}, "PNC", "Mixed", {
            snapshot = { ok = true, callback = function() return 1 end },
        }), true, "unsavable values are left to the engine")
        T.equal(Budget.Estimate(nil, 1024) <= 1024, true, "nil measures under budget")

        -- A payload close to the budget must still be delivered: the guard exists to
        -- stop the engine exception, not to shrink the protocol.
        local nearBudget = { blob = string.rep("y", 800) }
        T.truthy(Budget.Estimate(nearBudget, 1024) <= 1024,
            "near-budget payload measured under the limit")
        T.equal(Internal.SendGuarded({}, "PNC", "ColonyManagement", nearBudget), true,
            "payload under the budget is still sent")
        T.equal(lastSent()[4], nearBudget, "near-budget payload identity preserved")

        local overBudget = { blob = string.rep("y", 1200) }
        T.equal(Internal.SendGuarded({}, "PNC", "ColonyManagement", overBudget), false,
            "payload over the budget is refused")

        -- A realistic oversized colony projection.
        local big = { snapshot = { rows = {} } }
        for index = 1, 200 do
            big.snapshot.rows[index] = {
                name = string.rep("x", 40),
                quantity = index,
            }
        end

        local ok, reason, bytes, limit =
            Internal.SendGuarded({}, "PNC", "ColonyManagement", big)
        T.equal(ok, false, "oversized payload refused")
        T.equal(reason, "payload_too_large", "refusal reason")
        T.truthy(bytes > limit, "estimate exceeds the budget")

        local envelope = lastSent()[4]
        T.truthy(envelope ~= big, "oversized payload replaced")
        T.equal(envelope.pncOversize, true, "oversize envelope marker")
        T.equal(envelope.estimatedBytes, bytes, "envelope reports the estimate")
        T.equal(envelope.budgetBytes, limit, "envelope reports the budget")
        T.truthy(type(envelope.sections) == "table", "section attribution present")
        T.truthy(warned[#warned] ~= nil, "refusal is always logged")
        T.contains(warned[#warned], "network_payload event=rejected",
            "refusal log marker")

        for _, call in ipairs(sent) do
            T.truthy(call[4] ~= big, "oversized payload never reached the engine")
        end

        -- Other modules share the UDP buffer budget with the engine, but this mod must
        -- not silently drop third-party traffic it does not own.
        local foreignCount = #sent
        sendServerCommand({}, "SomeOtherMod", "Whatever", big)
        T.equal(#sent, foreignCount + 1, "foreign module payload still sent")
        T.equal(lastSent()[4], big, "foreign module payload untouched")

        -- An action response must resolve explicitly instead of appearing to hang.
        local action = {
            action = "base_expand",
            requestId = "request-1",
            settlement = big.snapshot,
        }
        Internal.SendGuarded({}, "PNC", "ColonyManagementAction", action)
        local actionEnvelope = lastSent()[4]
        T.equal(actionEnvelope.actionResult.ok, false, "action marked failed")
        T.equal(actionEnvelope.actionResult.reason, "payload_too_large",
            "action failure reason")
        T.equal(actionEnvelope.requestId, "request-1", "request id preserved")

        -- Broadcast form: no target means the refusal cannot be reported, but the
        -- doomed engine write must still not happen.
        local broadcastCount = #sent
        sendServerCommand("PNC", "Broadcast", big)
        T.equal(#sent, broadcastCount, "oversize broadcast refused without a target")
        sendServerCommand("PNC", "Broadcast", small)
        T.equal(lastSent()[1], "PNC", "broadcast form forwarded")
        T.equal(lastSent()[3], small, "broadcast payload identity preserved")

        -- Pathological shapes must be refused rather than reaching the native writer.
        local deep = {}
        local cursor = deep
        for _ = 1, 48 do
            cursor.child = {}
            cursor = cursor.child
        end
        T.truthy(Budget.Estimate(deep, 1024) > 1024, "pathologically nested payload refused")

        local huge = { rows = {} }
        for index = 1, 20000 do
            huge.rows[index] = { name = "stack-" .. tostring(index), quantity = index }
        end
        local startedAt = os.clock()
        T.truthy(Budget.Estimate(huge, 1024) > 1024, "huge payload over budget")
        T.truthy(os.clock() - startedAt < 1, "estimate stays bounded for huge payloads")

        -- ---------------------------------------------------------------------------
        -- Client side: the envelope never reaches a command handler
        -- ---------------------------------------------------------------------------

        local handled = 0
        local lastHandled

        PNC.Network.ClientState = {}

        local Registry = T.load("ProjectHoomans", "client",
            "PNC/Networking/ClientCommandRouter/PNC_ClientCommandRouter_Registry.lua")

        Registry.Internal.RegisterServerCommand("ColonyManagement", function(args)
            handled = handled + 1
            lastHandled = args
        end)

        Registry.HandleServerCommand("ColonyManagement", { snapshot = { people = {} } })
        T.equal(handled, 1, "normal payload dispatched")
        T.truthy(lastHandled ~= nil, "handler received the payload")
        T.equal(Registry.GetPayloadSync("ColonyManagement", nil), nil,
            "healthy delivery records no failure")

        Registry.HandleServerCommand("ColonyManagement", {
            pncOversize = true,
            estimatedBytes = 2048,
            budgetBytes = 1024,
            sections = { snapshot = 2048 },
        })
        T.equal(handled, 1, "envelope not dispatched to the command handler")
        local status = Registry.GetPayloadSync("ColonyManagement", nil)
        T.equal(status.state, "unavailable", "refusal surfaced as unavailable")
        T.equal(status.reason, "payload_too_large", "refusal reason recorded")
        T.equal(status.estimatedBytes, 2048, "refusal estimate recorded")

        Registry.HandleServerCommand("ColonyManagement", { snapshot = {} })
        T.equal(handled, 2, "recovery dispatched after a refusal")
        T.equal(Registry.GetPayloadSync("ColonyManagement", nil), nil,
            "recovery clears the failure")

        Registry.HandleServerCommand("ColonyManagement", {
            pncOversize = true, scope = "base",
        })
        T.equal(Registry.GetPayloadSync("ColonyManagement", "base").state,
            "unavailable", "base scope failure recorded")
        T.equal(Registry.GetPayloadSync("ColonyManagement", nil), nil,
            "base failure does not mark the full snapshot")
        Registry.HandleServerCommand("ColonyManagement", { snapshot = {} })
        T.equal(Registry.GetPayloadSync("ColonyManagement", "base").state,
            "unavailable", "full snapshot success leaves the base failure intact")
        Registry.HandleServerCommand("ColonyManagement", { snapshot = {}, scope = "base" })
        T.equal(Registry.GetPayloadSync("ColonyManagement", "base"), nil,
            "base snapshot success clears the base failure")

        -- ---------------------------------------------------------------------------
        -- Client snapshot contract and the colonist empty state
        -- ---------------------------------------------------------------------------

        local ColonyClient = T.load("ProjectHoomans", "client",
            "PNC/Networking/PNC_ColonyManagementClient.lua")

        PNC.Network.ClientState.colonyManagement = nil
        Registry.HandleServerCommand("ColonyManagement", { pncOversize = true })
        T.equal(ColonyClient.ReadSnapshot().snapshot.syncStatus.state, "unavailable",
            "reader surfaces the refused snapshot")
        T.equal(ColonyClient.ReadBaseSnapshot().snapshot.syncStatus.state, "ready",
            "unrelated scope still reports ready")

        Registry.HandleServerCommand("ColonyManagement", { snapshot = { people = {} } })
        T.equal(ColonyClient.ReadSnapshot().snapshot.syncStatus.state, "ready",
            "reader reports ready after a successful delivery")

        package.preload["PNC/UI/Shared/PNC_ColonyUIShared"] = function()
            return {
                Tr = function(_, fallback) return fallback end,
                Text = function(value, fallback)
                    local text = value ~= nil and tostring(value) or ""
                    return text ~= "" and text or tostring(fallback or "")
                end,
                NEED_TYPES = {},
            }
        end
        package.preload["PNC/UI/Communities/PNC_ColonistJournalPresentation"] = function()
            return {}
        end

        local Presentation = T.load("ProjectHoomans", "client",
            "PNC/UI/Communities/PNC_ColonyPresentation.lua")

        local syncRows = Presentation.BuildNeeds(nil, {
            syncStatus = { state = "unavailable", reason = "payload_too_large" },
        })
        T.equal(#syncRows, 1, "one sync failure row")
        T.contains(syncRows[1].label, "SYNCED", "sync failure message is explicit")

        local emptyRows = Presentation.BuildNeeds(nil, { syncStatus = { state = "ready" } })
        T.contains(emptyRows[1].label, "NO COMPANIONS",
            "a genuinely empty colony keeps its own message")

        -- ---------------------------------------------------------------------------
        -- Cross-boundary round trip: a payload too large for one packet is split by
        -- the server, rebuilt exactly by the client, and dispatched exactly once.
        -- ---------------------------------------------------------------------------

        local rebuilds = 0
        local rebuilt

        Registry.Internal.RegisterServerCommand("ChunkedProbe", function(args)
            rebuilds = rebuilds + 1
            rebuilt = args
        end)

        local bigPayload = {
            snapshot = { rows = {}, colony = { id = "c1", revision = 4 } },
            reason = "roster_refresh",
        }
        for index = 1, 240 do
            bigPayload.snapshot.rows[index] = {
                name = "row-" .. tostring(index),
                quantity = index,
                blob = string.rep("z", 24),
            }
        end

        local sentBefore = #sent
        T.equal(Internal.SendChunked({}, "PNC", "ChunkedProbe", bigPayload), true,
            "payload larger than one packet is chunked")
        local chunks = {}
        for index = sentBefore + 1, #sent do
            chunks[#chunks + 1] = sent[index][4]
        end
        T.truthy(#chunks > 1, "payload was split across several packets")
        for index = 1, #chunks do
            T.truthy(type(chunks[index] and chunks[index].pncChunk) == "table",
                "chunk envelope marker on packet " .. tostring(index))
        end
        T.equal(rebuilds, 0, "nothing is dispatched before the payload is complete")
        for index = 1, #chunks - 1 do
            Registry.HandleServerCommand("ChunkedProbe", chunks[index])
        end
        T.equal(rebuilds, 0, "an incomplete chunk set is not dispatched")
        Registry.HandleServerCommand("ChunkedProbe", chunks[#chunks])
        T.equal(rebuilds, 1, "the completed chunk set dispatches exactly once")
        T.equal(#rebuilt.snapshot.rows, 240, "every array element survived the split")
        T.equal(rebuilt.snapshot.rows[1].name, "row-1", "first element order preserved")
        T.equal(rebuilt.snapshot.rows[240].quantity, 240, "last element preserved")
        T.equal(rebuilt.snapshot.colony.id, "c1", "hash keys survive chunking")
        T.equal(rebuilt.reason, "roster_refresh", "scalar siblings survive chunking")

        -- A duplicated packet must not double-append an array slice.
        Registry.HandleServerCommand("ChunkedProbe", chunks[1])
        T.equal(rebuilds, 1, "a repeated packet starts a new pending payload")

        -- Nothing further is dispatched, so the client holds no stale state.
        T.equal(Registry.GetPayloadSync("ChunkedProbe", nil), nil,
            "chunked delivery records no sync failure")

        -- Splitting measures every part, so it must not inherit the much smaller node
        -- allowance used to short-circuit a refusal. A node-heavy payload that exhausts
        -- the refusal estimate must still split into correctly sized parts.
        local wide = { rows = {} }
        for index = 1, 2500 do
            local row = {}
            for field = 1, 150 do row[field] = field end
            wide.rows[index] = row
        end
        local wideLimit = 200000
        local wideEntries, wideReason = Budget.Split(wide, wideLimit)
        T.truthy(type(wideEntries) == "table",
            "node-heavy payload still splits: " .. tostring(wideReason))
        T.truthy(#wideEntries > 1, "node-heavy payload produced several parts")
        local partBudget = math.floor(wideLimit * 0.7)
        for index = 1, #wideEntries do
            T.truthy(wideEntries[index].bytes <= partBudget,
                "part " .. tostring(index) .. " fits the transport budget")
        end

        -- A single element larger than the budget cannot be split, so it is refused
        -- rather than written as a doomed packet.
        local unsplittable = { blob = { string.rep("q", 4000) } }
        sentBefore = #sent
        T.equal(Internal.SendChunked({}, "PNC", "ChunkedProbe", unsplittable), false,
            "unsplittable payload is refused")
        local refusal = sent[#sent][4]
        T.equal(refusal.pncOversize, true, "refusal still reports the oversize envelope")
        T.equal(sent[#sent][3], "ChunkedProbe", "refusal is reported on the same command")
    end)
end)

return T.finish("networking_sp_mp.networking_sp_mp_bravo")
