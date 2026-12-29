-- Server-authoritative Unified AI Debug Lab snapshot & interactive trigger service.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.UnifiedAIDebugService = PNC.UnifiedAIDebugService or {}

local Service = PNC.UnifiedAIDebugService
Service.Internal = Service.Internal or {}
Service.MAX_LISTED_NPCS = 48

local function nowMs()
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function resolveShockBus()
    if PsychopatzCore and PsychopatzCore.ShockingEventBus then
        return PsychopatzCore.ShockingEventBus
    end
    if PsychopatzCore and type(PsychopatzCore.Require) == "function" then
        local ok, facade = PsychopatzCore.Require("core.shocking_events", "PNC_UnifiedAIDebugService")
        if ok and type(facade) == "table" then
            return facade
        end
    end
    return nil
end

local function compareByDistSqAsc(a, b)
    if a.distSq ~= b.distSq then return a.distSq < b.distSq end
    return a.id < b.id
end

local function compareStringAsc(a, b)
    return tostring(a or "") < tostring(b or "")
end

local function collectLiveNPCs(player)
    local out = {}
    local registry = PNC.Registry
    if not registry or type(registry.Data) ~= "table" then return out end
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    for id, rec in pairs(registry.Data) do
        if type(rec) == "table"
            and rec.alive ~= false
            and (rec.presenceState == nil or rec.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live"))
        then
            local distSq = math.huge
            if px and py and rec.x ~= nil and rec.y ~= nil then
                local dx = tonumber(rec.x) - px
                local dy = tonumber(rec.y) - py
                distSq = dx * dx + dy * dy
            end
            out[#out + 1] = {
                record = rec,
                id = tostring(rec.id or id),
                distSq = distSq,
            }
        end
    end
    PC_Util.sort(out, compareByDistSqAsc)
    return out
end

local function findNearbyNPCs(targetRecord, radius)
    if type(targetRecord) ~= "table" or targetRecord.x == nil or targetRecord.y == nil then
        return {}
    end
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        local near = PNC.SpatialIndex.QueryNPCs(tonumber(targetRecord.x), tonumber(targetRecord.y), radius or 16)
        if type(near) == "table" then return near end
    end
    return {}
end

local function buildSelectedDetail(record, now)
    if type(record) ~= "table" or record.id == nil then return nil end
    local npcId = tostring(record.id)
    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local brain = PNC.Tasking and PNC.Tasking.Queries
        and type(PNC.Tasking.Queries.BuildBrain) == "function"
        and PNC.Tasking.Queries.BuildBrain(npcId, { includeAutonomyDetails = true }) or {}

    local pSvc = PNC.PerceptionService
    local profile = pSvc and type(pSvc.GetProfile) == "function" and pSvc.GetProfile(record) or nil
    local halfDeg = profile and pSvc and type(pSvc.GetHalfFovDegrees) == "function"
        and pSvc.GetHalfFovDegrees(profile) or nil
    local clues = pSvc and type(pSvc.GetClues) == "function" and pSvc.GetClues(record, now) or {}
    local recentClue = clues[#clues]
    local frame = type(runtime.perceptionFrame) == "table" and runtime.perceptionFrame or nil

    local ag = PNC.AgitationService and type(PNC.AgitationService.GetState) == "function"
        and PNC.AgitationService.GetState(npcId, now) or nil
    local sc = type(runtime.secondaryChannel) == "table" and runtime.secondaryChannel or nil
    local joint = PNC.JointSceneLease and type(PNC.JointSceneLease.GetForNPC) == "function"
        and PNC.JointSceneLease.GetForNPC(npcId) or nil
    local scorer = PNC.AutonomyScorer
    local rejections = scorer and type(scorer.LastRejections) == "table" and scorer.LastRejections[npcId] or nil
    local topRejection = type(rejections) == "table" and rejections[1] or nil
    local memBank = type(record.social) == "table" and type(record.social.memoryBank) == "table"
        and record.social.memoryBank or nil
    local alert = type(runtime.allyThreatAlert) == "table" and runtime.allyThreatAlert or nil
    local cStyle = type(runtime.combatStyle) == "table" and runtime.combatStyle or nil
    local cTactical = type(runtime.combatTactical) == "table" and runtime.combatTactical or nil
    local cProg = type(runtime.combatProgress) == "table" and runtime.combatProgress or nil
    local cConstraint = type(runtime.activeCombatConstraint) == "table" and runtime.activeCombatConstraint or nil
    local vDebug = PNC.Health and type(PNC.Health.BuildVitalityDebugSnapshot) == "function"
        and PNC.Health.BuildVitalityDebugSnapshot(record, now) or nil
    local planSnap = type(runtime.activeActionPlan) == "table" and runtime.activeActionPlan or nil

    return {
        id = npcId,
        name = tostring(record.name or record.fullName or npcId),
        x = record.x and math.floor(tonumber(record.x) * 10 + 0.5) / 10 or nil,
        y = record.y and math.floor(tonumber(record.y) * 10 + 0.5) / 10 or nil,
        z = tonumber(record.z) or 0,
        presenceState = tostring(record.presenceState or "live"),
        activeTaskKind = brain.activeTaskKind,
        activeBand = brain.activeBand,
        activeSourceDomain = brain.activeSourceDomain,
        claimsCount = type(brain.claims) == "table" and #brain.claims or 0,
        perceptionProfileId = profile and profile.id or "default",
        visionRange = profile and tonumber(profile.visionRange) or nil,
        fovDegrees = halfDeg and math.floor(halfDeg * 2 + 0.5) or nil,
        hearingRange = profile and tonumber(profile.hearingRange) or nil,
        clueCount = #clues,
        latestClueKind = recentClue and recentClue.kind or nil,
        coneRejectedCount = frame and tonumber(frame.coneRejectedCount) or 0,
        agitationStage = ag and ag.stage or "calm",
        agitationScore = ag and math.floor((tonumber(ag.score) or 0) + 0.5) or 0,
        lastTrigger = ag and ag.lastTrigger or nil,
        secondaryAlertLevel = sc and sc.alertLevel or "calm",
        secondaryPosture = sc and sc.posture or "relaxed",
        secondaryState = sc and sc.secondaryState or nil,
        lastBarkId = sc and sc.lastBarkId or nil,
        scenarioId = brain.scenarioId,
        autonomyAdId = brain.autonomyAdId,
        autonomyTopRejection = topRejection and (tostring(topRejection.adId) .. ":" .. tostring(topRejection.reason)) or nil,
        jointSceneId = joint and joint.sceneId or nil,
        activeActionPlanId = planSnap and planSnap.planID or nil,
        activeActionPlanStatus = planSnap and planSnap.status or nil,
        allyWarnedBy = alert and alert.callerId or nil,
        allyWarnedKind = alert and alert.kind or nil,
        allyWarnExpiresInMs = (alert and alert.expiresAt and tonumber(alert.expiresAt) > now)
            and math.floor(tonumber(alert.expiresAt) - now) or 0,
        combatStyle = cStyle and cStyle.archetype or "-",
        combatPivot = cTactical and cTactical.pivotReason or "-",
        combatNoProgressMs = cProg and math.floor(tonumber(cProg.noProgressMs) or 0) or 0,
        combatConstraintMode = cConstraint and cConstraint.mode or nil,
        combatConstraintReason = cConstraint and cConstraint.reason or nil,
        combatConstraintRemainingMs = cConstraint and cConstraint.untilAt
            and math.max(0, math.floor((tonumber(cConstraint.untilAt) or 0) - now)) or 0,
        vitalityActive = vDebug and vDebug.active == true or false,
        vitality = vDebug and vDebug.vitality or nil,
        vitalityMax = vDebug and vDebug.vitalityMax or nil,
        vitalityPhase = vDebug and vDebug.phase or nil,
        vitalityDownCount = vDebug and vDebug.downCount or 0,
        vitalityEaterCount = vDebug and vDebug.eaterCount or 0,
        vitalityDrainPerSec = vDebug and vDebug.drainPerSec or 0,
        socialMemoryCount = memBank and #memBank or 0,
    }
end

local function listWorkReconcilers()
    local work = PNC.WorkService
    if not work or type(work.ReconcileHandlers) ~= "table" then return "none" end
    local names = {}
    for op in pairs(work.ReconcileHandlers) do
        names[#names + 1] = tostring(op)
    end
    PC_Util.sort(names, compareStringAsc)
    return #names > 0 and table.concat(names, ", ") or "none"
end

function Service.BuildSnapshot(selectedNpcId, player, statusMessage)
    local now = nowMs()
    local live = collectLiveNPCs(player)
    local npcs = {}
    local selectedRecord = nil
    local targetIdStr = selectedNpcId ~= nil and tostring(selectedNpcId) or ""

    local cap = math.min(Service.MAX_LISTED_NPCS, #live)
    for i = 1, cap do
        local entry = live[i]
        local rec = entry.record
        local ag = PNC.AgitationService and type(PNC.AgitationService.GetState) == "function"
            and PNC.AgitationService.GetState(entry.id, now) or nil
        if targetIdStr == entry.id or (selectedRecord == nil and i == 1) then
            selectedRecord = rec
            targetIdStr = entry.id
        end
        npcs[#npcs + 1] = {
            id = entry.id,
            name = tostring(rec.name or rec.fullName or entry.id),
            orderKind = tostring(rec.orderSpec and rec.orderSpec.kind or rec.activeBehavior or "-"),
            agitationStage = ag and ag.stage or "calm",
            distSq = entry.distSq ~= math.huge and math.floor(entry.distSq + 0.5) or nil,
        }
    end
    if selectedRecord == nil and targetIdStr ~= "" and PNC.Registry and PNC.Registry.Get then
        selectedRecord = PNC.Registry.Get(targetIdStr)
    end

    local pStats = PNC.PerceptionService and type(PNC.PerceptionService.GetStats) == "function"
        and PNC.PerceptionService.GetStats() or {}
    local bus = resolveShockBus()
    local bStats = bus and type(bus.GetStats) == "function" and bus.GetStats() or {}
    local cStats = PNC.Tasking and PNC.Tasking.Claims
        and type(PNC.Tasking.Claims.GetDiagnostics) == "function"
        and PNC.Tasking.Claims.GetDiagnostics() or {}
    local dStats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats
        and PNC.ConvoEngine.DialogueBeats.Stats or {}
    local lStats = PNC.JointSceneLease and PNC.JointSceneLease.Stats or {}

    return {
        serverTime = now,
        selectedId = selectedRecord and tostring(selectedRecord.id) or nil,
        npcs = npcs,
        selected = buildSelectedDetail(selectedRecord, now),
        globals = {
            liveNpcCount = #live,
            perceptionStats = pStats,
            shockBusStats = bStats,
            activeClaims = tonumber(cStats.activeCount) or 0,
            agitationActiveCount = PNC.AgitationService
                and type(PNC.AgitationService.GetActiveCount) == "function"
                and PNC.AgitationService.GetActiveCount() or 0,
            dialogueStats = dStats,
            jointLeaseStats = lStats,
            workReconcilers = listWorkReconcilers(),
            allyWarningStats = PNC.Perception and PNC.Perception.AllyWarningStats or {},
            pendingAllyReplies = PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts
                and tonumber(PNC.ConvoEngine.CombatTargetCallouts.PendingReplyCount) or 0,
        },
        lastActionStatus = statusMessage or Service._lastActionStatus,
    }
end

Service.Internal.NowMs = nowMs
Service.Internal.ResolveShockBus = resolveShockBus
Service.Internal.FindNearbyNPCs = findNearbyNPCs

require "PNC/Tasking/PNC_UnifiedAIDebugService_Actions"

return Service
