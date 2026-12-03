-- Tier 3 MPCluster-backed full-stack benchmark for ProjectHoomans:
-- 1) hoomans_topology_parity: SP vs LISTEN_HOST vs MP_DEDICATED parity over
--    ServerCommandRouter, FacilityCostService, WorldLoot scanner, PlayerProximity, and sync.
-- 2) hoomans_npc_scaling_50_200_500: MP_DEDICATED 4-client scaling sweep (50 -> 200 -> 500 NPCs)
--    with chunk streaming, variable sync, transmitModData, and proximity queries.
package.path = (os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore") .. "/?.lua;" .. package.path
local Bench = require("tools.test_kernel.lua.bench_harness")

local function bootHoomansCluster(cluster, npcCount)
    cluster.server:require("PsychopatzCore/00_PsychopatzCore_Init")
    cluster.server:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    cluster.server:require("PsychopatzCore/Runtime/PC_Players")
    cluster.server:require("PsychopatzCore/Runtime/PC_WorldReadiness")
    cluster.server:require("PsychopatzCore/Runtime/PC_Transport")
    cluster.server:require("PsychopatzCore/Events/PC_TickBus")
    cluster.server:require("PsychopatzCore/World/PC_PlayerProximity")
    cluster.server:require("PsychopatzCore/Inventory/PsychopatzInventory")
    cluster.server:require("PNC/Networking/PNC_ServerCommandRouter")
    cluster.server:require("PNC/Settlement/PNC_FacilityCostService")
    cluster.server:require("PNC/Core/WorldItems/PNC_WorldItemCategories")
    cluster.server:require("PNC/Core/Production/WorkDefinition/PNC_WorkPolicy")
    cluster.server:require("PNC/Scavenge/PNC_WorldLoot_Policy")
    cluster.server:require("PNC/Scavenge/PNC_WorldLoot_Scanner")

    cluster.server:exec(function()
        addVariableToSyncList("PNC_AnimState")
        PNC.Core = PNC.Core or {}
        PNC.Core.Now = function() return getTimestampMs() end
        PNC.Core.NowWorldAgeHours = function() return 48 end
        PNC.Core.IsAuthority = function() return true end
        local Router = PNC.ServerCommandRouter
        Router.Register("BenchPing", function(player, args)
            sendServerCommand(player, "PNC", "BenchPong", { seq = args and args.seq or 0 })
        end)
        Events.OnClientCommand.Add(function(modId, cmd, player, args)
            if modId == "PNC" then
                Router.Handle(cmd, player, args)
            end
        end)
        _G.BenchZombies = {}
    end)

    cluster:boot({ idleTicks = 0 })

    local zList = {}
    for i = 1, npcCount do
        local cx = 1000 + ((i - 1) % 10) * 12
        local cy = 1000 + math.floor((i - 1) / 10) * 4
        local sz = cluster:spawnZombie({
            x = cx,
            y = cy,
            z = 0,
            modData = { PNC_UUID = "npc_bench_" .. tostring(i), work = "scavenge" },
        })
        zList[i] = {
            id = "npc_bench_" .. tostring(i),
            zombie = sz,
            x = cx,
            y = cy,
            z = 0,
            hunger = 25,
            presenceState = "live",
        }
    end
    cluster._benchRecords = zList
end

local function loadHoomansClient(client)
    client:require("PsychopatzCore/00_PsychopatzCore_Init")
    client:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    client:require("PsychopatzCore/Runtime/PC_Transport")
    client:exec(function()
        addVariableToSyncList("PNC_AnimState")
    end)
end

local function makeTickFn(scanBudgetPerTick)
    return function(cluster, tick)
        local records = cluster._benchRecords or {}
        local n = #records
        if n == 0 then return end
        local batch = math.min(n, scanBudgetPerTick or 16)
        local startIdx = ((math.abs(tick) * batch) % n) + 1
        cluster.server:exec(function(idx, count)
            local prox = PsychopatzCore.PlayerProximity
            prox.FindNearestPlayer(1010, 1010)
            local _ = idx + count
        end, startIdx, batch)

        for k = 0, batch - 1 do
            local rec = records[((startIdx + k - 1) % n) + 1]
            local sq = cluster.server.cell:getGridSquare(rec.x, rec.y, 0)
            if sq then
                cluster.server.env.PNC.WorldLoot.CanLootAt(rec, rec.x, rec.y, 0, {})
            end
            if tick > 0 and tick % 10 == 0 and k == 0 then
                rec.zombie:setVariable("PNC_AnimState", tick % 2 == 0 and "walk" or "idle")
                rec.zombie:getModData().hunger = 25 + (tick % 50)
                rec.zombie:transmitModData()
            end
        end

        if tick > 0 and tick % 15 == 0 and #cluster.clients > 0 then
            local cli = cluster.clients[(tick % #cluster.clients) + 1]
            cli:exec(function(seq)
                sendClientCommand(getPlayer(), "PNC", "BenchPing", { seq = seq })
            end, tick)
        end
    end
end

local paritySP = Bench.RunScenario({
    name = "hoomans_parity_sp",
    profile = "SP",
    defaultMod = "ProjectHoomans",
    clients = 0,
    chunkStreaming = true,
    warmupTicks = 5,
    ticks = 40,
    setup = function(cluster) bootHoomansCluster(cluster, 50) end,
    onTick = makeTickFn(10),
})

local parityListen = Bench.RunScenario({
    name = "hoomans_parity_listen_host",
    profile = "LISTEN_HOST",
    defaultMod = "ProjectHoomans",
    clients = 2,
    chunkStreaming = true,
    warmupTicks = 5,
    ticks = 40,
    setup = function(cluster) bootHoomansCluster(cluster, 50) end,
    onClientConnected = function(_, client) loadHoomansClient(client) end,
    onTick = makeTickFn(10),
})

local parityDedicated = Bench.RunScenario({
    name = "hoomans_parity_mp_dedicated",
    profile = "MP_DEDICATED",
    defaultMod = "ProjectHoomans",
    clients = 4,
    chunkStreaming = true,
    warmupTicks = 5,
    ticks = 40,
    setup = function(cluster) bootHoomansCluster(cluster, 50) end,
    onClientConnected = function(_, client) loadHoomansClient(client) end,
    onTick = makeTickFn(10),
})

-- Scaling sweep across 50 -> 200 -> 500 NPCs evaluating proportional scan batch (10 -> 40 -> 100 / tick)
-- to confirm O(1) per-NPC cost (no O(N^2) blowups as population grows 10x).
local npcScaling = Bench.RunScaling({
    name = "hoomans_npc_scaling_50_200_500",
    scales = { { count = 50 }, { count = 200 }, { count = 500 } },
    maxLinearityFactor = 1.8,
    base = {
        profile = "MP_DEDICATED",
        defaultMod = "ProjectHoomans",
        clients = 4,
        chunkStreaming = true,
        warmupTicks = 4,
        ticks = 30,
        minuteEvery = 30,
        tenMinuteEvery = 30,
        hourEvery = 30,
        onClientConnected = function(_, client) loadHoomansClient(client) end,
    },
    makeSpec = function(sc)
        local batch = math.floor(sc.count / 5)
        return {
            name = "hoomans_npc_scale_" .. tostring(sc.count),
            setup = function(cluster) bootHoomansCluster(cluster, sc.count) end,
            onTick = makeTickFn(batch),
        }
    end,
})

local scenarios = { paritySP, parityListen, parityDedicated }
for _, run in ipairs(npcScaling.runs) do
    scenarios[#scenarios + 1] = run
end

Bench.EmitReport("mp_cluster_hoomans_scale", scenarios, {
    {
        name = npcScaling.name,
        scaling = npcScaling.scaling,
    },
})
