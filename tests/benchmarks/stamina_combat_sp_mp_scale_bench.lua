-- Tier 3 MPCluster-backed SP / LISTEN_HOST / MP_DEDICATED stamina & combat scale benchmark.
-- Simulates many NPCs (50 -> 200 -> 500) across SP, Listen-Host (2 clients), and
-- Dedicated MP (4 clients) through the single authoritative PNC.Stamina +
-- PNC.CombatDefense + PNC.Exercise + PNC.Network domain-delta pipeline:
--   1) stamina_parity_sp / listen_host / mp_dedicated (50 NPCs):
--      verifies identical deterministic stamina totals, swarm shield erosion
--      (>=30% immune -> <30% deterministic wound), Exercise.PerformRep unified
--      spend, 0 idle sync packets, and 100% MP client delta convergence.
--   2) stamina_npc_scaling_50_200_500 (MP_DEDICATED, 4 clients):
--      verifies linear O(N) scaling across 50 -> 200 -> 500 NPCs with real
--      health_wounds & combat_damage wire replication.
--
-- Usage:
--   LUA_PATH="../psychopatzCore/?.lua;;" lua5.1 tests/benchmarks/stamina_combat_sp_mp_scale_bench.lua

package.path = (os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore") .. "/?.lua;" .. package.path
local Bench = require("tools.test_kernel.lua.bench_harness")

local function bootStaminaCluster(cluster, npcCount)
    cluster.server:require("PsychopatzCore/00_PsychopatzCore_Init")
    cluster.server:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    cluster.server:require("PsychopatzCore/Runtime/PC_Players")
    cluster.server:require("PsychopatzCore/Runtime/PC_Transport")

    cluster.server:exec(function()
        _G.PNC = {
            Const = {},
            Core = {
                _simNowMs = 100000,
                _idSerial = 0,
                Now = function() return PNC.Core._simNowMs end,
                GenerateID = function(prefix)
                    PNC.Core._idSerial = PNC.Core._idSerial + 1
                    return tostring(prefix or "id") .. "_" .. tostring(PNC.Core._idSerial)
                end,
                ForEachPlayer = function(fn)
                    local players = getOnlinePlayers and getOnlinePlayers() or nil
                    if not players then return end
                    for p = 0, players:size() - 1 do
                        local pl = players:get(p)
                        if pl then fn(pl) end
                    end
                end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function(z)
                    return z and z.getModData and z:getModData().PNC_UUID ~= nil or false
                end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                    return dx * dx + dy * dy
                end,
                LogWarn = function() end,
                Log = function() end,
            },
            Skills = {
                CanLearn = function() return true end,
                AddXPBatch = function() end,
                GetLevel = function(rec, skill)
                    return rec and rec.skills and tonumber(rec.skills[skill]) or 0
                end,
                GetAverage = function(rec, list)
                    local sum = 0
                    for i = 1, #list do
                        sum = sum + (rec and rec.skills and tonumber(rec.skills[list[i]]) or 0)
                    end
                    return #list > 0 and (sum / #list) or 0
                end,
            },
            Registry = {
                MarkDirty = function() end,
            },
            Sandbox = {
                NPCZombieDamageModelEnabled = function() return true end,
                NPCZombieDamageStaminaStartRatio = function() return 0.30 end,
                NPCZombieDamageBaseChance = function() return 0 end,
                NPCZombieDamageHitRadius = function() return 2.2 end,
                NPCZombieDamageCrowdChancePerExtra = function() return 15 end,
                NPCZombieDamageCrowdEscalation = function() return 4 end,
                NPCZombieDamageCrowdChanceCap = function() return 100 end,
                NPCZombieDamageMinimumSkillMitigation = function() return 15 end,
                NPCZombieDamageFitnessMitigationScale = function() return 45 end,
                NPCZombieDamageMaximumSkillMitigation = function() return 60 end,
                NPCDamageDealtMultiplier = function() return 1.0 end,
                NPCWeaponDamageEnabled = function() return true end,
            },
            NPCWounds = {
                ChooseZombieAttackPart = function() return { id = "ForeArm_L" } end,
                RollZombieAttackType = function() return "scratch" end,
                BuildSnapshot = function() return { parts = {}, wounds = {} } end,
            },
            CombatZombieReaction = {
                Start = function() return true end,
            },
            CombatTactics = {
                MarkZombieNearMiss = function() end,
            },
            Perception = {
                CountZombiesInFrame = function(rec)
                    return rec and rec._swarmCount or 0
                end,
            },
            Equipment = {
                IsUsingTwoHandedOneHanded = function() return false end,
            },
            CombatResolution = {
                IsWeaponDamageEnabled = function() return true end,
            },
            Network = {
                ServerState = {
                    interests = {},
                    rosterDeltas = {},
                    hasRosterDeltas = false,
                    staminaDeltas = {},
                    hasStaminaDeltas = false,
                    rosterRevision = 0,
                },
                Internal = {
                    SnapshotParts = {},
                    PresencePayload = {},
                    SendToPlayer = function(player, cmd, payload)
                        if player then
                            sendServerCommand(player, "PNC", cmd, payload)
                        end
                    end,
                },
            },
        }
        -- Deterministic PRNG so SP, LISTEN_HOST, and MP_DEDICATED execute identical rolls.
        local rngState = 1337
        _G.ZombRand = function(n)
            rngState = (rngState * 1103515245 + 12345) % 2147483648
            local bound = math.max(1, math.floor(tonumber(n) or 10000))
            return math.floor((rngState / 2147483648) * bound)
        end
        _G.ZombRandFloat = function(lo, hi)
            rngState = (rngState * 1103515245 + 12345) % 2147483648
            local u = rngState / 2147483648
            return (tonumber(lo) or 0) + u * ((tonumber(hi) or 1) - (tonumber(lo) or 0))
        end
    end)

    cluster.server:require("PNC/Core/Base/PNC_Constants")
    cluster.server:require("PNC/Core/Stamina/PNC_Stamina")
    cluster.server:require("PNC/Core/Combat/PNC_Combat_Defense")
    cluster.server:require("PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Weapon")
    cluster.server:require("PNC/Core/Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome")
    cluster.server:require("PNC/Core/Skills/PNC_Exercise")
    cluster.server:require("PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DomainDeltas")
    cluster.server:exec(function()
        PNC.Network.Internal.PresencePayload.Stamina = PNC.Stamina
        PNC.Network.Internal.PresencePayload.Core = PNC.Core
        PNC.Network.Internal.PresencePayload.Const = PNC.Const
    end)
    cluster.server:require("PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_PresencePayload_Build")
    cluster.server:require("PNC/Core/Networking/PNC_Network_Server/PNC_Network_Server_RosterInterest")

    cluster:boot({ idleTicks = 0 })

    -- Spawn a wild zombie body used as attacker reference for swarmed NPCs
    local wildAttacker = cluster:spawnZombie({
        x = 1002,
        y = 1000,
        z = 0,
        modData = { PNC_ZombieID = "bench_wild_attacker" },
    })

    local records = {}
    local swarmedCount = math.max(1, math.floor(npcCount * 0.10))
    local runnerEnd = swarmedCount + math.max(1, math.floor(npcCount * 0.10))
    local immersionEnd = runnerEnd + math.max(4, math.floor(npcCount * 0.10))

    for i = 1, npcCount do
        local cx = 1000 + ((i - 1) % 10) * 4
        local cy = 1000 + math.floor((i - 1) / 10) * 4
        local sz = cluster:spawnZombie({
            x = cx,
            y = cy,
            z = 0,
            modData = { PNC_UUID = "npc_stam_" .. tostring(i) },
        })
        if sz.setRunning == nil then
            local runningFlag = false
            sz.setRunning = function(_, v) runningFlag = v == true end
            sz.isRunning = function() return runningFlag end
        end
        local role
        local rt = {}
        local needs = nil
        local bodyHealth = nil
        local swarmCount = 0

        if i <= swarmedCount then
            role = "swarmed"
            swarmCount = 5
            rt.target = { kind = "zombie", zombieId = "bench_wild_attacker" }
        elseif i <= runnerEnd then
            role = "runner"
            rt.pathing = { phase = "active", mode = "run", lastPhysicalMoveAt = 100000 }
            sz:setRunning(true)
        elseif i <= immersionEnd then
            local sub = (i - runnerEnd) % 4
            if sub == 1 then
                role = "walker"
                rt.pathing = { phase = "active", mode = "walk", lastPhysicalMoveAt = 100000 }
            elseif sub == 2 then
                role = "sitter"
                rt.roamingSeat = { phase = "SEATED", seatEntered = true }
            elseif sub == 3 then
                role = "sleeper_exerciser"
                rt.facilityActivity = { phase = "SLEEPING", sleepSurfaceEntered = true }
            else
                role = "torso_wounded"
                needs = { fatigue = 0.7 }
                bodyHealth = {
                    wounds = {
                        Torso_Upper = { type = "laceration", damage = 12, bandaged = false },
                    },
                }
            end
        else
            role = "idle_full"
        end

        records[i] = {
            id = "npc_stam_" .. tostring(i),
            role = role,
            zombie = sz,
            x = cx,
            y = cy,
            z = 0,
            alive = true,
            presenceState = "live",
            presenceRevision = 1,
            skills = { Fitness = (i % 5) + 1, Strength = (i % 5) + 1, LongBlunt = 2 },
            health = { current = 100, max = 100, state = "normal" },
            needs = needs,
            bodyHealth = bodyHealth,
            _swarmCount = swarmCount,
            runtime = rt,
        }
    end

    cluster.server.env._BenchState = {
        records = records,
        wildAttacker = wildAttacker,
        swarmedCount = swarmedCount,
        runnerEnd = runnerEnd,
        immersionEnd = immersionEnd,
        stats = {
            totalSwarmRolls = 0,
            shieldSafeRolls = 0,
            shieldBreaks = 0,
            shieldViolations = 0,
            exerciseSpends = 0,
            idleSyncs = 0,
            deltaBroadcasts = 0,
        },
    }

    -- Prime initial stamina state at t=100000 and set active cohorts below full so
    -- recovery/drain/immersion paths are exercised cleanly from tick 1.
    cluster.server:exec(function()
        local st = _BenchState
        local now = PNC.Core._simNowMs
        for i = 1, #st.records do
            local rec = st.records[i]
            PNC.Stamina.Update(rec, rec.zombie, now)
            if rec.role == "walker" or rec.role == "sitter"
                or rec.role == "sleeper_exerciser" or rec.role == "torso_wounded"
            then
                rec.stamina.current = math.floor(rec.stamina.max * 0.45)
                rec.stamina.state = "working"
            end
            rec.runtime.forceSyncEvent = nil
            rec.runtime._lastSyncedStaminaBucket = nil
        end
    end)
end

local function loadStaminaClient(client)
    client:require("PsychopatzCore/00_PsychopatzCore_Init")
    client:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    client:require("PsychopatzCore/Runtime/PC_Transport")
    client:exec(function()
        _G.ClientBenchSnapshots = {}
        _G.ClientBenchStats = {
            deltasReceived = 0,
            missingVisibleUntil = 0,
        }
        Events.OnServerCommand.Add(function(modId, cmd, args)
            if modId ~= "PNC" then return end
            if cmd == "StaminaBatch" then
                local entries = type(args) == "table" and args.entries or nil
                if type(entries) ~= "table" then return end
                for i = 1, #entries do
                    local row = entries[i]
                    if type(row) == "table" and row.id ~= nil then
                        local id = tostring(row.id)
                        local cur = _G.ClientBenchSnapshots[id]
                        if type(cur) ~= "table" then
                            cur = {}
                            _G.ClientBenchSnapshots[id] = cur
                        end
                        cur.staminaCurrent = tonumber(row.c)
                        cur.staminaMax = tonumber(row.m)
                        cur.staminaState = row.s
                        cur.staminaVisibleUntil = tonumber(row.v)
                        if row.c ~= nil and row.v == nil then
                            _G.ClientBenchStats.missingVisibleUntil =
                                _G.ClientBenchStats.missingVisibleUntil + 1
                        end
                    end
                end
                _G.ClientBenchStats.deltasReceived = _G.ClientBenchStats.deltasReceived + 1
                return
            end
            if cmd ~= "SyncRecord" then return end
            local snap = type(args) == "table" and args.snapshot or nil
            if type(snap) ~= "table" or not snap.id then return end
            local id = tostring(snap.id)
            local cur = _G.ClientBenchSnapshots[id]
            if type(cur) ~= "table" then
                cur = {}
                _G.ClientBenchSnapshots[id] = cur
            end
            for k, v in pairs(snap) do
                cur[k] = v
            end
            _G.ClientBenchStats.deltasReceived = _G.ClientBenchStats.deltasReceived + 1
            if snap.staminaCurrent ~= nil and snap.staminaVisibleUntil == nil then
                _G.ClientBenchStats.missingVisibleUntil = _G.ClientBenchStats.missingVisibleUntil + 1
            end
        end)
    end)
end

local function makeStaminaTickFn()
    return function(cluster, tick)
        local isMeasured = tick > 0
        cluster.server:exec(function(t, measured)
            local st = _BenchState
            local now = PNC.Core._simNowMs + 250
            PNC.Core._simNowMs = now
            local records = st.records
            local stats = st.stats
            local wild = st.wildAttacker
            local players = getOnlinePlayers and getOnlinePlayers() or nil
            local pCount = players and players:size() or 0

            for i = 1, #records do
                local rec = records[i]
                local role = rec.role
                local body = rec.zombie
                if role == "runner" or role == "walker" then
                    rec.runtime.pathing.lastPhysicalMoveAt = now
                end

                -- Measured phase: trigger per-damage-roll swarm attacks every 2 ticks (500ms)
                if measured and role == "swarmed" and (t % 2 == 0) then
                    local ratioBefore = PNC.Stamina.GetRatio(rec)
                    local avoided, defense = PNC.CombatDefense.ResolveZombieAttack(
                        rec,
                        body,
                        wild,
                        now,
                        { attackSide = (t % 6 == 0) and "behind" or "front" }
                    )
                    stats.totalSwarmRolls = stats.totalSwarmRolls + 1
                    if ratioBefore >= 0.30 then
                        if avoided and defense and defense.outcome == "stamina_safe" then
                            stats.shieldSafeRolls = stats.shieldSafeRolls + 1
                        else
                            stats.shieldViolations = stats.shieldViolations + 1
                        end
                    elseif not avoided then
                        stats.shieldBreaks = stats.shieldBreaks + 1
                        rec.runtime.forceSyncEvent = "combat_damage"
                    end
                elseif measured and role == "sleeper_exerciser" and (t == 10 or t == 20) then
                    -- Exercise.PerformRep must route through PNC.Stamina.SpendAction
                    local beforeCur = rec.stamina.current
                    local okEx = PNC.Exercise.PerformRep(rec, "squats", 2)
                    if okEx and rec.stamina.current < beforeCur then
                        stats.exerciseSpends = stats.exerciseSpends + 1
                    end
                end

                PNC.Stamina.Update(rec, body, now)

                local ev = rec.runtime.forceSyncEvent
                if ev ~= nil then
                    rec.runtime.forceSyncEvent = nil
                    if measured then
                        if role == "idle_full" then
                            stats.idleSyncs = stats.idleSyncs + 1
                        elseif ev == "combat_damage" then
                            local delta = PNC.Network.BuildDomainDelta(rec, "combat_damage")
                            stats.deltaBroadcasts = stats.deltaBroadcasts + 1
                            if pCount > 0 then
                                for p = 0, pCount - 1 do
                                    sendServerCommand(players:get(p), "PNC", "SyncRecord", { snapshot = delta })
                                end
                            end
                        end
                    end
                end
            end

            -- Verify zero stationary full-stamina NPCs were queued into StaminaBatch
            if measured and PNC.Network.ServerState.hasStaminaDeltas == true then
                local pending = PNC.Network.ServerState.staminaDeltas
                for i = st.immersionEnd + 1, #records do
                    if pending[records[i].id] ~= nil then
                        stats.idleSyncs = stats.idleSyncs + 1
                    end
                end
            end
            if measured then
                local flushedPkts = PNC.Network.FlushStaminaDeltas(now)
                stats.deltaBroadcasts = stats.deltaBroadcasts + (tonumber(flushedPkts) or 0)
            else
                PNC.Network.ServerState.staminaDeltas = {}
                PNC.Network.ServerState.hasStaminaDeltas = false
            end
        end, tick, isMeasured)
    end
end

local function collectAndAssertTeardown(cluster)
    local summary = cluster.server:exec(function()
        local st = _BenchState
        local checksum = 0
        local finalById = {}
        for i = 1, #st.records do
            local rec = st.records[i]
            local cur = math.floor(((rec.stamina and rec.stamina.current) or 0) * 100 + 0.5)
            checksum = checksum + cur
            finalById[rec.id] = {
                current = rec.stamina and rec.stamina.current or 0,
                state = rec.stamina and rec.stamina.state or "fresh",
            }
        end
        return {
            totalSwarmRolls = st.stats.totalSwarmRolls,
            shieldSafeRolls = st.stats.shieldSafeRolls,
            shieldBreaks = st.stats.shieldBreaks,
            shieldViolations = st.stats.shieldViolations,
            exerciseSpends = st.stats.exerciseSpends,
            idleSyncs = st.stats.idleSyncs,
            deltaBroadcasts = st.stats.deltaBroadcasts,
            staminaChecksum = checksum,
            finalById = finalById,
        }
    end)

    assert(summary.shieldViolations == 0,
        "deterministic stamina shield violated while >= 30%: " .. tostring(summary.shieldViolations))
    assert(summary.shieldSafeRolls > 0, "expected >= 1 stamina_safe deflected swarm roll")
    assert(summary.shieldBreaks > 0, "expected swarm rolls to break deterministic stamina shield below 30%")
    assert(summary.exerciseSpends > 0, "expected Exercise.PerformRep to drain stamina via unified SpendAction")
    assert(summary.idleSyncs == 0,
        "stationary full-stamina NPCs emitted " .. tostring(summary.idleSyncs) .. " spurious sync packets")

    -- Verify every connected MP client received stamina deltas with visibleUntil
    -- and converged cleanly on swarmed/active NPCs.
    local clientDeltasTotal = 0
    local clientMissingVisible = 0
    local clientMismatches = 0
    for cIdx = 1, #(cluster.clients or {}) do
        local cli = cluster.clients[cIdx]
        local cRes = cli:exec(function()
            return {
                deltasReceived = _G.ClientBenchStats.deltasReceived,
                missingVisibleUntil = _G.ClientBenchStats.missingVisibleUntil,
                snapshots = _G.ClientBenchSnapshots,
            }
        end)
        clientDeltasTotal = clientDeltasTotal + (cRes.deltasReceived or 0)
        clientMissingVisible = clientMissingVisible + (cRes.missingVisibleUntil or 0)
        for id, snap in pairs(cRes.snapshots or {}) do
            local srv = summary.finalById[id]
            if srv and snap.staminaState ~= nil and snap.staminaCurrent ~= nil then
                -- Allow up to 1 quantized 5% bucket difference from the last synced step
                local maxExpectedDrift = 12.0
                if math.abs((tonumber(snap.staminaCurrent) or 0) - srv.current) > maxExpectedDrift then
                    clientMismatches = clientMismatches + 1
                end
            end
        end
    end

    if #(cluster.clients or {}) > 0 then
        assert(clientDeltasTotal > 0, "MP clients must receive stamina domain deltas")
        assert(clientMissingVisible == 0,
            "MP stamina deltas missing staminaVisibleUntil: " .. tostring(clientMissingVisible))
        assert(clientMismatches == 0,
            "MP client stamina snapshots drifted from server authority: " .. tostring(clientMismatches))
    end

    return {
        totalSwarmRolls = summary.totalSwarmRolls,
        shieldSafeRolls = summary.shieldSafeRolls,
        shieldBreaks = summary.shieldBreaks,
        exerciseSpends = summary.exerciseSpends,
        idleSyncs = summary.idleSyncs,
        deltaBroadcasts = summary.deltaBroadcasts,
        staminaChecksum = summary.staminaChecksum,
        clientDeltasTotal = clientDeltasTotal,
    }
end

-- 1) Topology parity: SP vs LISTEN_HOST (2 clients) vs MP_DEDICATED (4 clients) at 50 NPCs
local paritySP = Bench.RunScenario({
    name = "stamina_parity_sp",
    profile = "SP",
    defaultMod = "ProjectHoomans",
    clients = 0,
    chunkStreaming = true,
    warmupTicks = 4,
    ticks = 30,
    setup = function(cluster) bootStaminaCluster(cluster, 50) end,
    onTick = makeStaminaTickFn(),
    onTeardown = collectAndAssertTeardown,
})

local parityListen = Bench.RunScenario({
    name = "stamina_parity_listen_host",
    profile = "LISTEN_HOST",
    defaultMod = "ProjectHoomans",
    clients = 2,
    chunkStreaming = true,
    warmupTicks = 4,
    ticks = 30,
    setup = function(cluster) bootStaminaCluster(cluster, 50) end,
    onClientConnected = function(_, client) loadStaminaClient(client) end,
    onTick = makeStaminaTickFn(),
    onTeardown = collectAndAssertTeardown,
})

local parityDedicated = Bench.RunScenario({
    name = "stamina_parity_mp_dedicated",
    profile = "MP_DEDICATED",
    defaultMod = "ProjectHoomans",
    clients = 4,
    chunkStreaming = true,
    warmupTicks = 4,
    ticks = 30,
    setup = function(cluster) bootStaminaCluster(cluster, 50) end,
    onClientConnected = function(_, client) loadStaminaClient(client) end,
    onTick = makeStaminaTickFn(),
    onTeardown = collectAndAssertTeardown,
})

-- Strict zero-split-system parity assertions across SP, Listen-Host, and Dedicated MP
assert(paritySP.custom.staminaChecksum == parityListen.custom.staminaChecksum,
    string.format("SP vs LISTEN_HOST stamina checksum mismatch (%d vs %d)",
        paritySP.custom.staminaChecksum, parityListen.custom.staminaChecksum))
assert(paritySP.custom.staminaChecksum == parityDedicated.custom.staminaChecksum,
    string.format("SP vs MP_DEDICATED stamina checksum mismatch (%d vs %d)",
        paritySP.custom.staminaChecksum, parityDedicated.custom.staminaChecksum))
assert(paritySP.custom.shieldBreaks == parityDedicated.custom.shieldBreaks,
    string.format("SP vs MP_DEDICATED shield break count mismatch (%d vs %d)",
        paritySP.custom.shieldBreaks, parityDedicated.custom.shieldBreaks))

-- 2) Multi-NPC scaling sweep (50 -> 200 -> 500 NPCs) on MP_DEDICATED with 4 clients
local npcScaling = Bench.RunScaling({
    name = "stamina_npc_scaling_50_200_500",
    scales = { { count = 50 }, { count = 200 }, { count = 500 } },
    maxLinearityFactor = 1.8,
    base = {
        profile = "MP_DEDICATED",
        defaultMod = "ProjectHoomans",
        clients = 4,
        chunkStreaming = true,
        warmupTicks = 4,
        ticks = 24,
        minuteEvery = 30,
        tenMinuteEvery = 30,
        hourEvery = 30,
        onClientConnected = function(_, client) loadStaminaClient(client) end,
        onTick = makeStaminaTickFn(),
        onTeardown = collectAndAssertTeardown,
    },
    makeSpec = function(sc)
        return {
            name = "stamina_npc_scale_" .. tostring(sc.count),
            setup = function(cluster) bootStaminaCluster(cluster, sc.count) end,
        }
    end,
})

local scenarios = { paritySP, parityListen, parityDedicated }
for _, run in ipairs(npcScaling.runs) do
    scenarios[#scenarios + 1] = run
end

Bench.EmitReport("stamina_combat_sp_mp_scale", scenarios, {
    {
        name = npcScaling.name,
        scaling = npcScaling.scaling,
    },
})
