-- Multi-peer MP Cluster integration suite verifying ProjectHoomans server/client
-- authority guards, ServerCommandRouter wiring, VariableSync, transmitModData,
-- interest-radius streaming, and disconnect/reconnect recovery.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")
local MPCluster = require("tools.test_kernel.lua.mp_cluster")
local BootMatrix = require("tools.test_kernel.lua.boot_matrix")

local function loadCore(peer)
    peer:require("PsychopatzCore/Collections/PC_Util")
    peer:require("PsychopatzCore/Events/PC_TickBus")
    peer:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    peer:require("PsychopatzCore/Runtime/PC_Players")
    peer:require("PsychopatzCore/Runtime/PC_WorldReadiness")
    peer:require("PsychopatzCore/Runtime/PC_Transport")
end

T.suite("mp_cluster.mp_cluster_authority_sync", function()
    T.test("server_client_authority_isolation_streaming_sync_and_reconnect", function()
        local cluster = MPCluster.New({ profile = "MP_DEDICATED", interestRadius = 30 })
        loadCore(cluster.server)
        cluster.server:load("ProjectHoomans", "server", "PNC/Networking/PNC_ServerCommandRouter.lua")

        cluster.server:exec(function()
            local Router = PNC.ServerCommandRouter
            Router.Register("ClusterOrder", function(player, args)
                _G.LastOrder = {
                    who = player and player:getUsername() or "nil",
                    npcID = args and args.npcID,
                    order = args and args.order,
                }
                sendServerCommand(player, "PNC", "OrderAck", {
                    npcID = args and args.npcID,
                    accepted = true,
                })
            end)
            Events.OnClientCommand.Add(function(modId, cmd, player, args)
                if modId == "PNC" then
                    Router.Handle(cmd, player, args)
                end
            end)
        end)

        cluster:boot({ idleTicks = 2 })
        local c1 = cluster:connectClient({ username = "NearPlayer", x = 1000, y = 1000 })
        local c2 = cluster:connectClient({ username = "FarPlayer", x = 5000, y = 5000 })
        loadCore(c1)
        loadCore(c2)

        -- Pure MP client must silently guard off server-only WorldDiscovery files without creating server state
        c1:load("ProjectHoomans", "server", "PNC/WorldDiscovery/PNC_WorldDiscovery.lua")
        T.equal(c1:exec(function() return PNC end), nil, "pure MP client must not mutate PNC from server-only files")

        -- Server NPC spawns near Client 1; Client 2 is out of streaming radius
        c1:exec(function()
            addVariableToSyncList("PNC_AnimState")
            _G.OrderAcks = {}
            Events.OnServerCommand.Add(function(modId, cmd, args)
                if modId == "PNC" and cmd == "OrderAck" then
                    _G.OrderAcks[#_G.OrderAcks + 1] = args
                end
            end)
        end)
        c2:exec(function()
            _G.OrderAcks = {}
            Events.OnServerCommand.Add(function(modId, cmd, args)
                if modId == "PNC" and cmd == "OrderAck" then
                    _G.OrderAcks[#_G.OrderAcks + 1] = args
                end
            end)
        end)

        local sz, zid = cluster:spawnZombie({
            x = 1010,
            y = 1010,
            modData = { PNC_UUID = "npc-cluster-1", PNC_Order = "idle" },
        })
        sz:setVariable("PNC_AnimState", "patrol")
        sz:setVariable("PNC_InternalDebug", "server_only")
        cluster:step(1)

        local m1 = c1:getMirror(zid)
        T.truthy(m1 ~= nil, "NearPlayer sees materialized NPC mirror")
        T.equal(m1:getVariableString("PNC_AnimState"), "patrol", "synced variable replicated")
        T.equal(m1:getVariableString("PNC_InternalDebug"), "", "unsynced variable withheld")
        T.equal(c2:getMirror(zid), nil, "FarPlayer outside 30-tile radius gets nil mirror")

        -- Server modData mutation stays un-replicated until transmitModData()
        sz:getModData().PNC_Order = "follow"
        cluster:step(1)
        T.equal(m1:getModData().PNC_Order, "idle", "stale modData without transmitModData()")
        sz:transmitModData()
        cluster:step(1)
        T.equal(m1:getModData().PNC_Order, "follow", "transmitModData() replicates updated field")

        -- C2S command -> ServerCommandRouter -> targeted S2C ack
        c1:exec(function()
            sendClientCommand(getPlayer(), "PNC", "ClusterOrder", {
                npcID = "npc-cluster-1",
                order = "follow",
            })
        end)
        cluster:flush()
        T.equal(cluster.server:exec(function() return _G.LastOrder.who end), "NearPlayer")
        T.equal(c1:exec(function() return #_G.OrderAcks end), 1)
        T.equal(c1:exec(function() return _G.OrderAcks[1].accepted end), true)
        T.equal(c2:exec(function() return #_G.OrderAcks end), 0)

        -- FarPlayer moves into interest radius -> mirror materializes on next tick
        c2.players[1]:setX(1015)
        c2.players[1]:setY(1015)
        cluster:step(1)
        local m2 = c2:getMirror(zid)
        T.truthy(m2 ~= nil, "FarPlayer materializes NPC mirror upon entering interest radius")
        T.equal(m2:getModData().PNC_Order, "follow")

        -- Reconnect restores synced state cleanly
        cluster:disconnectClient(c1.onlineID)
        local c1Re = cluster:reconnectClient(c1.onlineID, { x = 1000, y = 1000 })
        T.truthy(c1Re:getMirror(zid) ~= nil, "reconnected NearPlayer re-syncs NPC mirror")
        cluster:teardown()
    end)

    T.test("kahlua2_relationship_sort_dedicated_exit_vehicle_and_listen_host_player_isolation", function()
        -- 1. Strict weak ordering in PNC_RelationshipGraph.ListRequirements with "inspect"
        local cluster = MPCluster.New({ profile = "MP_DEDICATED" })
        loadCore(cluster.server)
        cluster.server:load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_RelationshipGraph.lua")
        local reqCount, firstId = cluster.server:exec(function()
            PNC.RelationshipGraph.RegisterRequirement({ id = "trade", label = "Trade" })
            PNC.RelationshipGraph.RegisterRequirement({ id = "inspect", label = "Inspect" })
            PNC.RelationshipGraph.RegisterRequirement({ id = "ally", label = "Ally" })
            local listed = PNC.RelationshipGraph.ListRequirements()
            return #listed, listed[1] and listed[1].id
        end)
        T.truthy(reqCount >= 3, "requirements listed without strict weak ordering error")
        T.equal(firstId, "inspect", "inspect stays pinned first without violating strict weak ordering")

        -- 2. Dedicated MP server creates and hooks Events.OnExitVehicle via LuaEventManager.AddEvent
        cluster.server:exec(function()
            rawset(_G.Events, "OnExitVehicle", nil)
        end)
        local origAdd = cluster.server.env.LuaEventManager.AddEvent
        local createdExitEvent = false
        cluster.server.env.LuaEventManager.AddEvent = function(name)
            if name == "OnExitVehicle" then createdExitEvent = true end
            return origAdd(name)
        end
        cluster.server:load("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_SemanticDialogueBeats.lua")
        cluster.server:load("ProjectHoomans", "server", "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Vehicles.lua")
        T.truthy(createdExitEvent, "Dedicated MP server must register OnExitVehicle via LuaEventManager.AddEvent")
        T.truthy(cluster.server.events.OnExitVehicle.Count() >= 1, "OnExitVehicle hook attached on Dedicated MP")
        cluster:teardown()

        -- 3. Listen-Host BuildingService.H.BuilderFor must not leak Host Player 0 for unresolved remote requesterOnlineID
        local hostCluster = MPCluster.New({ profile = "LISTEN_HOST" })
        loadCore(hostCluster.server)
        hostCluster.server:load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Placement.lua")
        hostCluster:boot({ idleTicks = 1 })
        local resolvedBuilder = hostCluster.server:exec(function()
            return PNC.BuildingServiceInternal.BuilderFor({
                payload = { requesterOnlineID = 99999 },
            })
        end)
        T.equal(resolvedBuilder, nil, "unresolved remote requesterOnlineID must not fall back to Host Player 0")
        hostCluster:teardown()
    end)

    T.test("boot_matrix_chunks_item_sync_zombie_recycle_reload_and_chaos", function()
        T.truthy(BootMatrix.VerifyServerClientIsolation({
            profile = "MP_DEDICATED",
            modName = "ProjectHoomans",
            preludeModules = {
                "PsychopatzCore/00_PsychopatzCore_Init",
                "PsychopatzCore/Runtime/PC_RuntimeRole",
                "PsychopatzCore/Runtime/PC_Players",
                "PsychopatzCore/Runtime/PC_WorldReadiness",
                "PsychopatzCore/Runtime/PC_Transport",
            },
            serverFiles = {
                "PNC/Networking/PNC_ServerCommandRouter.lua",
                "PNC/ConvoEngine/PNC_SemanticDialogueBeats.lua",
                "PNC/ConvoEngine/Beats/PNC_SemanticBeats_Vehicles.lua",
            },
        }))

        local cluster = MPCluster.New({
            profile = "MP_DEDICATED",
            interestRadius = 30,
            chunkStreaming = true,
            chunkSize = 10,
            chunkRadius = 1,
        })
        loadCore(cluster.server)
        cluster:boot({ idleTicks = 1 })
        local c1 = cluster:connectClient({ username = "ChunkPlayer", x = 505, y = 505 })
        loadCore(c1)

        -- Out-of-chunk square returns nil; in-chunk square loads cleanly
        T.truthy(c1:exec(function() return getSquare(505, 505, 0) ~= nil end))
        T.equal(c1:exec(function() return getSquare(1505, 1505, 0) end), nil)

        -- Container syncItemFields() gate
        local box, cid = cluster:spawnContainer({
            x = 506,
            y = 506,
            items = { { fullType = "Base.Crowbar", condition = 10 } },
        })
        cluster:syncEntities()
        local srvBar = box:getItems():get(0)
        srvBar:setCondition(4)
        cluster:syncEntities()
        T.equal(cluster:getClientContainer(c1.onlineID, cid):getItems():get(0):getCondition(), 10)
        srvBar:syncItemFields()
        cluster:syncEntities()
        T.equal(cluster:getClientContainer(c1.onlineID, cid):getItems():get(0):getCondition(), 4)

        -- Zombie pool recycling + cold save/reload + chaos fuzz
        local _, zid = cluster:spawnZombie({ x = 508, y = 508, modData = { PNC_UUID = "recycled-1" } })
        cluster:syncEntities()
        cluster:recycleZombie(zid, { x = 509, y = 509, preserveStaleModData = false, modData = { PNC_UUID = "fresh-2" } })
        T.equal(c1:getMirror(zid):getModData().PNC_UUID, "fresh-2")

        cluster:saveAndReload(function(srv) loadCore(srv) end, function(cli) loadCore(cli) end)
        T.equal(cluster.clients[1]:getMirror(zid):getModData().PNC_UUID, "fresh-2")

        cluster:runChaos({
            seed = 9001,
            ticks = 15,
            maxLatency = 2,
            assertInvariants = function(cl)
                T.truthy(cl.clients[1]:getMirror(zid) ~= nil)
            end,
        })
        cluster:teardown()
    end)

    T.test("facility_cost_named_refund_mp_isolation_and_consumption_item_sync", function()
        local cluster = MPCluster.New({ profile = "MP_DEDICATED", interestRadius = 30 })
        cluster.server:require("PsychopatzCore/00_PsychopatzCore_Init")
        loadCore(cluster.server)
        cluster.server:require("PNC/Settlement/PNC_FacilityCostService")
        cluster.server:exec(function()
            PNC.SupplyInventory = PNC.SupplyInventory or {}
            PNC.SupplyInventoryInternal = PNC.SupplyInventoryInternal or {}
            PNC.ItemUtility = PNC.ItemUtility or {}
            PNC.SupplySelector = PNC.SupplySelector or {}
            PNC.SupplyMetrics = PNC.SupplyMetrics or {}
            PNC.Inventory = PNC.Inventory or {}
        end)
        cluster.server:require("PNC/Supply/SupplyInventory/PNC_SupplyInventory_Consumption_Core")
        cluster:boot({ idleTicks = 1 })

        local bob = cluster:connectClient({ username = "bob", x = 1000, y = 1000 })
        local bobOnlineID = bob.onlineID

        -- Single unrelated connected player ("bob") must NEVER receive offline_alice's named refund
        local missingByName = cluster.server:exec(function()
            return PNC.FacilityCostService.ResolvePlayer({
                onlineID = 99999,
                username = "offline_alice",
            })
        end)
        T.equal(missingByName, nil, "offline named refund must return nil rather than sole unrelated online player")

        local resolvedByID = cluster.server:exec(function(id)
            return PNC.FacilityCostService.ResolvePlayer({ onlineID = id, username = "wrong_name" })
        end, bobOnlineID)
        T.truthy(resolvedByID ~= nil, "matching onlineID resolves bob")
        T.equal(resolvedByID:getUsername(), "bob")

        local resolvedByName = cluster.server:exec(function()
            return PNC.FacilityCostService.ResolvePlayer({ onlineID = 99999, username = "bob" })
        end)
        T.truthy(resolvedByName ~= nil, "matching username resolves bob")
        T.equal(resolvedByName:getUsername(), "bob")

        -- Stacked physical removal calls syncItemFields() on forward setCount AND undo
        local syncCounts = cluster.server:exec(function()
            local calls = 0
            local currentCount = 3
            local fakeItem = {
                getCount = function() return currentCount end,
                setCount = function(_, nextCount) currentCount = nextCount end,
                syncItemFields = function() calls = calls + 1 end,
            }
            local ok, reason, undo = PNC.SupplyInventoryInternal.Consumption.RemovePhysicalUnit({}, fakeItem)
            local afterForward = calls
            if ok and type(undo) == "function" then
                undo()
            end
            return {
                ok = ok,
                reason = reason,
                afterForward = afterForward,
                afterUndo = calls,
                count = currentCount,
            }
        end)
        T.equal(syncCounts.ok, true)
        T.equal(syncCounts.afterForward, 1, "RemovePhysicalUnit stacked decrement must sync item fields")
        T.equal(syncCounts.afterUndo, 2, "RemovePhysicalUnit undo must re-sync item fields")
        T.equal(syncCounts.count, 3, "undo restores original stack count")

        cluster:teardown()
    end)
end)

T.finish("mp_cluster.mp_cluster_authority_sync")
