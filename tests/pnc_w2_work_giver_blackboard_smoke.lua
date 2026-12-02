local T = require "tests/support/test"

T.addPackagePaths()

local clock = 5000
local serial = 0
local idleSkipCount = 0

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

PsychopatzCore = {
    RuntimeRole = { AllowsServerCode = function() return true end },
    Events = { emit = function() end },
    Util = require "PsychopatzCore/Collections/PC_Util",
}

Events = {
    OnTick = { Add = function() end },
    LoadGridsquare = { Add = function() end },
    OnInitGlobalModData = { Add = function() end },
}

local records = {
    ["npc-1"] = {
        id = "npc-1",
        alive = true,
        homeBaseId = "base-1",
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        jobPriorities = {
            CorpseHaul = 1,
            Farmer = 2,
            Lumber = 3,
            Fishing = 4,
            Constructor = 3,
        },
        runtime = {},
    },
    ["npc-2"] = {
        id = "npc-2",
        alive = true,
        homeBaseId = "base-1",
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        jobPriorities = {
            CorpseHaul = 1,
            Farmer = 2,
            Lumber = 3,
            Fishing = 4,
            Constructor = 3,
        },
        runtime = {},
    },
}

PNC = {
    Core = {
        Now = function() return clock end,
        DeepCopy = copy,
        GenerateID = function(prefix)
            serial = serial + 1
            return tostring(prefix or "id") .. ":" .. tostring(serial)
        end,
        Log = function() end,
        LogInfo = function() end,
        LogWarn = function() end,
    },
    EventTypes = {},
    PerformanceScalingDiagnostics = {
        Increment = function(metric)
            if metric == "WorkService.IdleSkips" then
                idleSkipCount = idleSkipCount + 1
            end
        end,
        BeginTiming = function() return nil, 0 end,
        EndTiming = function() end,
        SetGauge = function() end,
    },
    Registry = {
        Get = function(id) return records[tostring(id or "")] end,
        ForEach = function(cb)
            for _, r in pairs(records) do cb(r) end
        end,
    },
    SettlementRepository = {
        Load = function() end,
        State = { bases = { ["base-1"] = { id = "base-1" } }, facilities = {} },
    },
}

package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
    return {
        Read = function() return nil end,
        Check = function() return "empty_state" end,
        Mark = function() end,
        Write = function() return true end,
    }
end
package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
    return { Check = function() return true end }
end

T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
local Policy = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
WorkRepository.Import(nil)
local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
local WorkZone = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkZoneService.lua")
local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")

-- ---------------------------------------------------------------------------
-- 1. WorkZoneService_Dispatch + WorkPolicy.WorkServicePriority + Definitions.PRIORITY
-- ---------------------------------------------------------------------------
T.equal(PNC.WorkDefinitions.PRIORITY.NORMAL_WORK, 40, "WorkDefinitions.PRIORITY.NORMAL_WORK exists")
T.equal(PNC.WorkDefinitions.PRIORITY.FORCED_ORDER, 90, "WorkDefinitions.PRIORITY.FORCED_ORDER exists")
T.equal(PNC.WorkDefinitions.JobForOperation("FARMING"), "Farmer", "JobForOperation maps FARMING -> Farmer")
T.equal(Policy.WorkServicePriority(records["npc-1"], "CorpseHaul"), 70, "P1 maps to WorkServicePriority 70")
T.equal(Policy.WorkServicePriority(records["npc-1"], "Fishing"), 30, "P4 maps to WorkServicePriority 30")

-- Register a 19x19 = 361-tile farming zone on WorkZoneService
local bigZone = WorkZone.CreateZone({
    id = "zone:farm:big",
    operation = "FARMING",
    baseId = "base-1",
    colonyId = "col-1",
    bounds = { minX = 0, maxX = 18, minY = 0, maxY = 18, z = 0 },
})
T.truthy(bigZone, "361-tile farming zone created")
local mode1, prio1, tier1 = WorkZone.ResolveDispatchMode(bigZone, records["npc-1"])
T.equal(mode1, "NORMAL_WORK", "ResolveDispatchMode returns NORMAL_WORK for enabled Farmer")
T.equal(prio1, 60, "P2 Farmer maps to priority 60 via real WorkPolicy.WorkServicePriority")
T.equal(tier1, 2, "ResolveDispatchMode returns P2 workPriority tier")

-- ---------------------------------------------------------------------------
-- 2. WorkBlackboard <= 64 tiles/slice on a 361-tile zone + 0 idle scans
-- ---------------------------------------------------------------------------
T.equal(Blackboard.IsDirty("base-1", "FARMING"), true,
    "CreateZone automatically marks base-1 FARMING dirty")

local totalVisited = 0
local sliceCounts = {}
for slice = 1, 10 do
    local scanned, done = Blackboard.ScanZoneSlice("base-1", "FARMING", "zone:farm:big",
        function() return nil end, 128) -- even requesting 128 must clamp to 64!
    sliceCounts[slice] = scanned
    totalVisited = totalVisited + scanned
    T.truthy(scanned <= 64, "slice " .. slice .. " never exceeds 64 tiles (got " .. scanned .. ")")
    if done then break end
end
T.equal(#sliceCounts, 6, "361-tile zone finishes in 6 slices (5x64 + 41)")
T.equal(sliceCounts[1], 64, "slice 1 scans 64 tiles")
T.equal(sliceCounts[6], 41, "slice 6 scans remaining 41 tiles")
T.equal(totalVisited, 361, "all 361 tiles covered across slices")
T.equal(Blackboard.IsDirty("base-1", "FARMING"), false,
    "FARMING board clears dirty once full scan pass completes")

-- Idle scan must visit 0 tiles!
local idleScanned, idleDone = Blackboard.ScanZoneSlice("base-1", "FARMING", "zone:farm:big",
    function() error("idle board must never invoke visitor") end, 64)
T.equal(idleScanned, 0, "clean board performs 0 tile scans")
T.equal(idleDone, true, "clean board immediately returns complete")

-- ---------------------------------------------------------------------------
-- 3. Bounded 128-entry Known-Corpse Ledger per base
-- ---------------------------------------------------------------------------
for i = 1, 140 do
    Blackboard.RecordCorpseObserved("base-1", {
        key = string.format("corpse:%03d", i),
        x = i, y = 10, z = 0,
        haulToken = "tok-" .. i,
    })
end
local knownCorpses = Blackboard.GetKnownCorpses("base-1")
T.equal(#knownCorpses, 128, "Known-Corpse ledger caps strictly at 128 entries per base")
-- Oldest 12 (001..012) evicted; 013..140 retained
T.equal(knownCorpses[1].key, "corpse:013", "FIFO eviction keeps newest 128 corpses")

-- Clear dirty before testing O(1) idle WorkService.Tick
Blackboard.ClearDirty("base-1", "CORPSE_HAUL")
T.equal(Blackboard.HasAnyDirty(), false, "all boards clean")

-- ---------------------------------------------------------------------------
-- 4. O(1) Idle WorkService.Tick (0 active orders + 0 dirty boards)
-- ---------------------------------------------------------------------------
local reconcilerCalls = 0
Work.ReconcileHandlers.TEST_IDLE = function()
    reconcilerCalls = reconcilerCalls + 1
end
Work.NextPassAt = 1000 -- non-zero so not forcedReset
idleSkipCount = 0
local processedIdle = Work.Tick(clock)
T.equal(processedIdle, 0, "idle WorkService.Tick processes 0 orders")
T.equal(reconcilerCalls, 0, "idle WorkService.Tick skips reconcilers when 0 active orders & 0 dirty boards")
T.equal(idleSkipCount, 1, "idle WorkService.Tick records WorkService.IdleSkips")
Work.ReconcileHandlers.TEST_IDLE = nil

-- ---------------------------------------------------------------------------
-- 5. Strict P1 -> P2 -> P3 -> P4 Pull Dispatch with Early Short-Circuit
-- ---------------------------------------------------------------------------
-- Populate work at all 4 priority tiers:
-- P1: CorpseHaul (known corpses), P2: Farming target, P3: Lumber + Construct order, P4: Fishing target
Blackboard.SetTargets("base-1", "FARMING", {
    { key = "farm:1:1:0", zoneId = "zone:farm:big", x = 1, y = 1, z = 0, action = "WATER" },
})
Blackboard.SetTargets("base-1", "LUMBER", {
    { key = "tree:5:5:0", x = 5, y = 5, z = 0 },
})
Blackboard.SetTargets("base-1", "FISHING", {
    { key = "fish:9:9:0", x = 9, y = 9, z = 0 },
})
WorkRepository.Put({
    id = "work:construct-p3",
    baseId = "base-1",
    colonyId = "col-1",
    factionId = "fac-1",
    operation = "CONSTRUCT",
    status = "WAITING_FOR_WORKER",
    priority = 70,
    requiredWork = 100,
    createdAt = clock,
})

-- Instrument P2 Farming giver to prove short-circuit skips P2..P4 when P1 has work!
local farmingPullCalls = 0
local origFarmingPull = Givers.Get("Farming").PullTicket
Givers.Get("Farming").PullTicket = function(...)
    farmingPullCalls = farmingPullCalls + 1
    return origFarmingPull(...)
end

local candsP1 = WorkProvider.GetCandidates("npc-1")
T.equal(#candsP1, 1, "P1 short-circuits and returns only P1 tier work")
T.equal(candsP1[1].kind, "CORPSE_HAUL", "P1 CorpseHaul wins over P2/P3/P4")
T.equal(candsP1[1].workPriority, 1, "candidate carries P1 workPriority")
T.equal(farmingPullCalls, 0, "early short-circuit did NOT even query P2 Farming giver")

-- Disable CorpseHaul (P0) -> must pull P2 Farming and short-circuit before P3/P4!
Policy.SetPriority(records["npc-1"], "CorpseHaul", 0)
local candsP2 = WorkProvider.GetCandidates("npc-1")
T.equal(#candsP2, 1, "P2 short-circuits after CorpseHaul disabled")
T.equal(candsP2[1].kind, "FARMING", "P2 Farming wins over P3 Construct/Lumber and P4 Fishing")
T.equal(candsP2[1].workPriority, 2, "candidate carries P2 workPriority")
T.equal(farmingPullCalls, 1, "P2 Farming giver queried once")

-- Disable Farmer (P0) -> must pull P3 (Lumber + durable Construct order) and skip P4 Fishing!
Policy.SetPriority(records["npc-1"], "Farmer", 0)
local candsP3 = WorkProvider.GetCandidates("npc-1")
local sawLumber, sawConstruct, sawFishing = false, false, false
for _, c in ipairs(candsP3) do
    if c.kind == "LUMBER" then sawLumber = true end
    if c.kind == "CONSTRUCT" then sawConstruct = true end
    if c.kind == "FISHING" then sawFishing = true end
end
T.equal(sawLumber, true, "P3 includes Lumber pull ticket")
T.equal(sawConstruct, true, "P3 includes durable Construct order")
T.equal(sawFishing, false, "P3 short-circuits before P4 Fishing")

-- Disable Lumber & Constructor -> must pull P4 Fishing!
Policy.SetPriority(records["npc-1"], "Lumber", 0)
Policy.SetPriority(records["npc-1"], "Constructor", 0)
local candsP4 = WorkProvider.GetCandidates("npc-1")
T.equal(#candsP4, 1, "P4 pulls Fishing when P1..P3 disabled")
T.equal(candsP4[1].kind, "FISHING", "P4 Fishing ticket returned")
T.equal(candsP4[1].workPriority, 4, "candidate carries P4 workPriority")

-- ---------------------------------------------------------------------------
-- 6. Atomic Tasking.Claims Multi-Worker Contention Safety
-- ---------------------------------------------------------------------------
Claims.Reset()
Policy.SetPriority(records["npc-1"], "CorpseHaul", 1)
Policy.SetPriority(records["npc-2"], "CorpseHaul", 1)

local w1Cands = WorkProvider.GetCandidates("npc-1")
local w2Cands = WorkProvider.GetCandidates("npc-2")
T.equal(w1Cands[1].claimKey, w2Cands[1].claimKey,
    "both workers initially see the same top unclaimed corpse ticket")

-- Worker 1 assigns atomically
local assign1, err1 = WorkProvider.Assign(w1Cands[1])
T.truthy(assign1, "Worker 1 atomically claims top corpse ticket (" .. tostring(err1) .. ")")

-- Worker 2 attempting to validate or assign the exact same ticket MUST fail atomically!
T.equal(WorkProvider.Validate(w2Cands[1]), false,
    "Worker 2 Validate rejects already-claimed ticket")
local assign2, err2 = WorkProvider.Assign(w2Cands[1])
T.equal(assign2, nil, "Worker 2 Assign fails on contended claim")
T.equal(err2, "RESOURCE_CLAIMED", "contention returns RESOURCE_CLAIMED")

-- Worker 2 re-pulls and seamlessly gets the next unclaimed corpse (corpse:014)!
local w2Next = WorkProvider.GetCandidates("npc-2")
T.truthy(w2Next[1] and w2Next[1].claimKey ~= w1Cands[1].claimKey,
    "Worker 2 pulls next unclaimed corpse without conflict")
local assign2Next = WorkProvider.Assign(w2Next[1])
T.truthy(assign2Next, "Worker 2 atomically claims second corpse")

-- Rollback releases claim cleanly
WorkProvider.RollbackAssignment(w1Cands[1], assign1, "test_release")
T.equal(Claims.IsClaimed(w1Cands[1].claimKey, "npc-2", clock), false,
    "RollbackAssignment releases pull-ticket claim")

T.finish("pnc_w2_work_giver_blackboard_smoke")
