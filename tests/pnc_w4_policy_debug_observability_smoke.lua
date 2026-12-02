local T = require "tests/support/test"

T.addPackagePaths()
T.addPackagePaths({
    { "ProjectHoomans", "client" },
})

local clock = 5000
local serial = 0
local squares = {}
local cancelledNpcs = {}

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

local function sqKey(x, y, z)
    return tostring(math.floor(tonumber(x) or 0)) .. ":"
        .. tostring(math.floor(tonumber(y) or 0)) .. ":"
        .. tostring(math.floor(tonumber(z) or 0))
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

_G.getText = function(key) return key end
_G.getCell = function()
    return {
        getGridSquare = function(_, x, y, z)
            return squares[sqKey(x, y, z)]
        end,
    }
end

local records = {
    ["npc-1"] = {
        id = "npc-1",
        name = "Doctor One",
        alive = true,
        homeBaseId = "base-1",
        inventory = { revision = 1 },
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        jobPriorities = {
            MedicalCare = 0, -- starts disabled
            Scavenge = 3,
            CorpseHaul = 0,
            Farmer = 0,
            Lumber = 0,
            Fishing = 0,
            Constructor = 0,
            Researcher = 0,
            WorkshopWorker = 0,
            Provisioner = 0,
        },
        runtime = {},
    },
}

local activeWorldItemIntent = nil
local medicalTasks = {}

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
    Registry = {
        Get = function(id) return records[tostring(id or "")] end,
        ForEach = function(cb)
            for _, r in pairs(records) do cb(r) end
        end,
    },
    WorldItemService = {
        GetActiveIntent = function(npcId)
            return tostring(npcId) == "npc-1" and activeWorldItemIntent or nil
        end,
    },
    BehaviorCommon = {},
}

package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
    return {
        Read = function() return nil end,
        Check = function() return "empty_state" end,
        Mark = function() end,
        Write = function() return true end,
    }
end
package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
    return { Check = function() return true end }
end
package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end
package.preload["PNC/UI/Factions/PNC_FactionMemberModal"] = function()
    return { Open = function() end }
end

T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
local Policy = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
WorkRepository.Import(nil)
local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
local origCancelForNPC = Tasking.Commands.CancelForNPC
Tasking.Commands.CancelForNPC = function(npcId, reason)
    cancelledNpcs[#cancelledNpcs + 1] = { npcId = npcId, reason = reason }
    if origCancelForNPC then return origCancelForNPC(npcId, reason) end
    return true
end

-- ---------------------------------------------------------------------------
-- 1. MedicalCare WORK_POLICY_CHANGED wakeup + CRITICAL_NEED / HIGH_WORK bands
-- ---------------------------------------------------------------------------
PNC.MedicalCareExecutor = {
    Internal = {
        Service = {
            Revision = 1,
            List = function() return medicalTasks end,
            Get = function(id)
                for _, t in ipairs(medicalTasks) do
                    if t.id == id then return t end
                end
                return nil
            end,
            TERMINAL = { COMPLETED = true, CANCELLED = true },
        },
        Status = {
            QUEUED = "QUEUED",
            WAITING_FOR_DOCTOR = "WAITING_FOR_DOCTOR",
            WAITING_FOR_SUPPLY = "WAITING_FOR_SUPPLY",
        },
        Registry = PNC.Registry,
        WorkPolicy = Policy,
        Recovery = Tasking.Commands,
        preflightMissingSupply = function() return nil end,
        hasTaskBandage = function() return true end,
        CanTreat = function() return true end,
    },
    RequestBandageSupport = function() end,
}
T.load("ProjectHoomans", "server",
    "PNC/Medical/MedicalCareExecutor/PNC_MedicalCareExecutor_Lifecycle.lua")

-- Critical medical emergency (priority 100) + urgent medical (priority 70)
medicalTasks = {
    { id = "med:crit", status = "QUEUED", priority = 100, revision = 1, createdAt = clock },
}
-- Disabled MedicalCare returns 0 candidates
T.equal(#PNC.MedicalCareExecutor.GetCandidates("npc-1"), 0,
    "disabled MedicalCare produces no candidates")

-- Enable MedicalCare at P1 and emit WORK_POLICY_CHANGED -> immediately wakes up!
Policy.SetPriority(records["npc-1"], "MedicalCare", 1)
Tasking.Events.Emit("WORK_POLICY_CHANGED", {
    npcId = "npc-1", entityId = "MedicalCare",
    payload = { job = "MedicalCare", priority = 1 },
})
local medCandsCrit = PNC.MedicalCareExecutor.GetCandidates("npc-1")
T.equal(#medCandsCrit, 1, "WORK_POLICY_CHANGED wakes MedicalCare immediately")
T.equal(medCandsCrit[1].precedence, "CRITICAL_NEED",
    "critical medical emergency stays in CRITICAL_NEED band")
T.equal(medCandsCrit[1].workPriority, 1, "medical candidate carries workPriority")

medicalTasks = {
    { id = "med:urgent", status = "QUEUED", priority = 70, revision = 1, createdAt = clock },
}
PNC.MedicalCareExecutor.Internal.Service.Revision = 2
local medCandsHigh = PNC.MedicalCareExecutor.GetCandidates("npc-1")
T.equal(medCandsHigh[1].precedence, "HIGH_WORK",
    "urgent non-critical medical care uses HIGH_WORK band")

-- ---------------------------------------------------------------------------
-- 2. Scavenge (WorldItemExecutor) WORK_POLICY_CHANGED alignment
-- ---------------------------------------------------------------------------
T.load("ProjectHoomans", "server",
    "PNC/WorldItems/PNC_WorldItemExecutor_Lifecycle.lua")
activeWorldItemIntent = {
    id = "wi:1", action = "scavenge_item", purpose = "autonomous_scavenge",
    precedence = "NORMAL_WORK", urgency = 0.5, revision = 1, createdAt = clock,
}
local scavCands = PNC.WorldItemExecutor.GetCandidates("npc-1")
T.equal(#scavCands, 1, "enabled Scavenge returns candidate")
T.equal(scavCands[1].workPriority, 3, "Scavenge candidate carries P3 workPriority")

-- Disable Scavenge -> cancels active autonomous scavenge & blocks candidates
Policy.SetPriority(records["npc-1"], "Scavenge", 0)
Tasking.Events.Emit("WORK_POLICY_CHANGED", {
    npcId = "npc-1", entityId = "Scavenge",
    payload = { job = "Scavenge", priority = 0 },
})
T.equal(#PNC.WorldItemExecutor.GetCandidates("npc-1"), 0,
    "disabled Scavenge produces no autonomous scavenge candidates")
T.truthy(#cancelledNpcs >= 1 and cancelledNpcs[#cancelledNpcs].reason == "scavenge_policy_disabled",
    "WORK_POLICY_CHANGED cancels active autonomous scavenge when disabled")

-- Urgent rip_bandage medical self-aid is NEVER blocked by Scavenge=0!
activeWorldItemIntent = {
    id = "wi:rip", action = "rip_bandage", purpose = "medical_self_aid",
    precedence = "CRITICAL_NEED", urgency = 0.9, revision = 1, createdAt = clock,
}
T.equal(#PNC.WorldItemExecutor.GetCandidates("npc-1"), 1,
    "urgent rip_bandage medical self-aid bypasses Scavenge disable")

-- ---------------------------------------------------------------------------
-- 3. "Why Not Working?" Diagnostics + Colonist Task UI Projection (Zero Cost When Closed)
-- ---------------------------------------------------------------------------
local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")

-- Hot path: GetCandidates returns NO diagnostic table when closed/not requested
local hotCands, hotDiag = Givers.PullBestCandidates("npc-1")
T.equal(hotDiag, nil, "hot PullBestCandidates allocates zero diagnostic tables when closed")

-- On-demand GetDiagnostics builds "whyNotWorking" summary + blackboard snapshot
Blackboard.RecordCorpseObserved("base-1", { key = "c:1", x = 1, y = 1, z = 0 })
local diag = WorkProvider.GetDiagnostics("npc-1")
T.truthy(type(diag.whyNotWorking) == "table", "GetDiagnostics exposes whyNotWorking")
T.truthy(#diag.whyNotWorking.skippedDisabledJobs > 0,
    "whyNotWorking lists disabled P0 jobs")
T.equal(diag.whyNotWorking.blackboard.knownCorpseCount, 1,
    "whyNotWorking embeds WorkBlackboard known corpse count")

local ColonistTask = T.load("ProjectHoomans", "client",
    "PNC/UI/Colonist/PNC_ColonistTask.lua")
local rows = ColonistTask.BuildRows({
    selectedPerson = {
        id = "npc-1", name = "Doctor One", role = "colonist",
        taskBrain = {
            freshness = "FRESH", decision = "NO_CANDIDATE",
            candidates = {}, candidateCount = 0,
            providerDiagnostics = { work = diag },
        },
    },
    window = { pendingTaskBrainCancellations = {}, snapshot = {} },
})
local foundWhyRow = nil
for _, r in ipairs(rows) do
    if r.key == "task_brain_why_not_working:work" then foundWhyRow = r end
end
T.truthy(foundWhyRow ~= nil, "Colonist Task UI projects WHY NOT WORKING row")
T.contains(foundWhyRow.detail, "CORPSES 1",
    "WHY NOT WORKING row exposes blackboard corpse count")

-- ---------------------------------------------------------------------------
-- 4. Chunk-Grouped WorldEffectJournal Snapshot + ForceReconcileLoaded
-- ---------------------------------------------------------------------------
local Effects = T.load("ProjectHoomans", "server",
    "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")

local appliedIds = {}
Effects.Register("W4_TEST", {
    Apply = function(order, effect)
        if not squares[sqKey(effect.x, effect.y, effect.z)] then
            return { status = "RETRY_WAIT", reason = "CHUNK_UNLOADED" }
        end
        appliedIds[#appliedIds + 1] = order.id
        order.status = "COMPLETED"
        return { status = "APPLIED", reason = "FORCE_APPLIED" }
    end,
})

-- Two pending effects in chunk 2:2 (loaded) and one in chunk 10:10 (unloaded)
for _, spec in ipairs({
    { id = "work:w4-1", x = 16, y = 16, z = 0 },
    { id = "work:w4-2", x = 17, y = 17, z = 0 },
    { id = "work:w4-3", x = 80, y = 80, z = 0 },
}) do
    WorkRepository.Put({
        id = spec.id, operation = "CORPSE_HAUL", status = "WORLD_EFFECT_PENDING",
        worldEffect = {
            id = "eff:" .. spec.id, kind = "W4_TEST", state = "PENDING",
            x = spec.x, y = spec.y, z = spec.z,
            nextRetryAt = clock + 999999, -- far in future (backoff active!)
        },
    })
end
Effects.RebuildIndex()

local snapBefore = Effects.BuildSnapshot({ state = "PENDING", limit = 50 })
T.equal(#snapBefore.chunkGroups, 2, "BuildSnapshot groups pending effects into 2 8x8 chunks")
T.equal(snapBefore.chunkGroups[1].chunkKey, "2:2", "chunk with highest count sorted first")
T.equal(snapBefore.chunkGroups[1].pendingCount, 2, "chunk 2:2 reports 2 pending effects")
T.equal(snapBefore.chunkGroups[2].chunkKey, "10:10", "chunk 10:10 reported second")
T.equal(snapBefore.chunkGroups[2].pendingCount, 1, "chunk 10:10 reports 1 pending effect")

-- Load only chunk 2:2 tiles and run ForceReconcileLoaded (must bypass backoff!)
squares[sqKey(16, 16, 0)] = { x = 16, y = 16, z = 0 }
squares[sqKey(17, 17, 0)] = { x = 17, y = 17, z = 0 }
local forceRes = Effects.ForceReconcileLoaded(clock, 32)
T.equal(forceRes.applied, 2, "ForceReconcileLoaded applies both loaded effects despite future backoff")
T.equal(forceRes.visited, 2, "ForceReconcileLoaded skips unloaded chunk 10:10")
T.equal(forceRes.remainingPending, 1, "unloaded effect remains pending")

T.finish("pnc_w4_policy_debug_observability_smoke")
