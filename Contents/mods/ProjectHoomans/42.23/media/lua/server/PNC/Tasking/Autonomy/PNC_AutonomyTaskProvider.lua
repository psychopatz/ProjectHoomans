-- Band-gated OPTIONAL/IDLE Tasking provider unifying ambient facility seats, roaming seats, and roam ambience.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.AutonomyTaskProvider = PNC.AutonomyTaskProvider or {}

local Provider = PNC.AutonomyTaskProvider
local Scorer = PNC.AutonomyScorer or require "PNC/Tasking/Autonomy/PNC_AutonomyScorer"
local CoPresence = PNC.CoPresenceService
    or require "PNC/Tasking/Autonomy/PNC_CoPresenceService"
local Executors = PNC.AutonomyExecutors
    or require "PNC/Tasking/Autonomy/Executors/PNC_AutonomyExecutors"
local FollowSeatPolicy = PNC.Autonomy and PNC.Autonomy.FollowSeatPolicy
    or require "PNC/Tasking/Autonomy/PNC_FollowSeatPolicy"

local function executors()
    return PNC.AutonomyExecutors or Executors or {}
end

Provider.DOMAIN = "autonomy"
Provider.DEFAULT_CLAIM_TTL_MS = 30000
Provider.CLAIM_RENEW_INTERVAL_MS = 10000
Provider.RegistryByLease = Provider.RegistryByLease or {}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function liveZombie(npcId)
    if PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function" then
        return PNC.Registry.GetLiveZombie(npcId)
    end
    return nil
end

local function resolveRecord(npcId)
    if PNC.Registry and type(PNC.Registry.Get) == "function" then
        return PNC.Registry.Get(npcId)
    end
    return nil
end

local AUTONOMY_CONTEXT_CACHE_MS = 1500

local function buildContextMap(record, at)
    local now = nowMs(at)
    local rt = record and record.runtime or nil
    local cellX = math.floor((tonumber(record and record.x) or 0) / 16)
    local cellY = math.floor((tonumber(record and record.y) or 0) / 16)
    local cellZ = math.floor(tonumber(record and record.z) or 0)
    local orderKind = tostring(record and record.orderSpec and record.orderSpec.kind or "")
    local ambientVisit = record and record.orderSpec and record.orderSpec.ambientVisit == true and "1" or "0"
    local ctxKey = tostring(cellX) .. ":" .. tostring(cellY) .. ":" .. tostring(cellZ)
        .. "|" .. orderKind .. "|" .. ambientVisit
    local cache = rt and rt._autonomyContextCache or nil
    if cache and cache.key == ctxKey and now >= cache.at
        and (now - cache.at) < AUTONOMY_CONTEXT_CACHE_MS
        and type(cache.contexts) == "table"
    then
        return cache.contexts
    end
    local contexts = {}
    local live = liveZombie(record.id)
    local exec = executors()
    local ambient = exec.FacilitySeat
    local roamingSeat = exec.RoamingSeat
    local roamAmbient = exec.RoamAmbient

    if ambient and type(ambient.IsEligible) == "function"
        and type(ambient.PreviewSeat) == "function"
    then
        local allowed, camp, base = ambient.IsEligible(record)
        if allowed then
            local preview = ambient.PreviewSeat(record, live, camp, base)
            if preview then
                local ctx = {
                    kind = "facility_seat",
                    camp = camp,
                    base = base,
                    preview = preview,
                    x = tonumber(preview.x) or record.x,
                    y = tonumber(preview.y) or record.y,
                    claimKey = "facility_seat:"
                        .. tostring(preview.facilityId or (base and base.id) or "ambient")
                        .. ":" .. tostring(preview.resourceKey or record.id),
                    situationId = camp and "situation.camp_chat" or "situation.lounge_hangout",
                }
                contexts["ad.social_lounge"] = ctx
                contexts["ad.rest_seat"] = ctx
            end
        end
    end

    if not contexts["ad.rest_seat"] and roamingSeat
        and type(roamingSeat.CanAttempt) == "function"
        and type(roamingSeat.FindCandidate) == "function"
    then
        local roaming = record.runtime and record.runtime.roaming or nil
        if roamingSeat.CanAttempt(record, live, roaming, at) then
            local seat = roamingSeat.FindCandidate(record, live)
            if seat and seat.resource and seat.target then
                contexts["ad.rest_seat"] = {
                    kind = "roaming_seat",
                    ownerKind = "roam",
                    candidate = seat,
                    x = tonumber(seat.target.x) or record.x,
                    y = tonumber(seat.target.y) or record.y,
                    claimKey = "roaming_seat:" .. tostring(seat.resource.resourceKey or record.id),
                    situationId = "situation.camp_chat",
                }
            end
        elseif type(roamingSeat.CanAttemptGuard) == "function"
            and roamingSeat.CanAttemptGuard(record, live, record.orderSpec, at)
        then
            local seat = roamingSeat.FindCandidate(record, live)
            if seat and seat.resource and seat.target then
                contexts["ad.rest_seat"] = {
                    kind = "roaming_seat",
                    ownerKind = "guard",
                    candidate = seat,
                    x = tonumber(seat.target.x) or record.x,
                    y = tonumber(seat.target.y) or record.y,
                    claimKey = "roaming_seat:" .. tostring(seat.resource.resourceKey or record.id),
                    situationId = "situation.camp_chat",
                }
            end
        elseif type(roamingSeat.CanAttemptFollow) == "function"
            and roamingSeat.CanAttemptFollow(record, live, at)
        then
            if FollowSeatPolicy and type(FollowSeatPolicy.MarkScanAttempt) == "function" then
                FollowSeatPolicy.MarkScanAttempt(record, at)
            end
            local seat = roamingSeat.FindCandidate(record, live, {
                radius = FollowSeatPolicy and FollowSeatPolicy.SEARCH_RADIUS or 4,
                furnitureOnly = true,
            })
            if seat and seat.resource and seat.target then
                contexts["ad.rest_seat"] = {
                    kind = "roaming_seat",
                    ownerKind = "follow",
                    candidate = seat,
                    x = tonumber(seat.target.x) or record.x,
                    y = tonumber(seat.target.y) or record.y,
                    claimKey = "roaming_seat:" .. tostring(seat.resource.resourceKey or record.id),
                    situationId = "situation.camp_chat",
                }
            end
        end
    end

    if roamAmbient and type(roamAmbient.CanAttempt) == "function"
        and type(roamAmbient.GetActionPlan) == "function"
    then
        local orderKind = tostring(record.orderSpec and record.orderSpec.kind or "")
        local roaming = record.runtime and record.runtime.roaming or nil
        local noShelterHold = (record.runtime
            and record.runtime.mobileNoShelterHold == true)
            or (roamAmbient.IsParkedMobileHold and roamAmbient.IsParkedMobileHold(record) == true)
        local eligibleAmbient = false
        if (roaming or noShelterHold)
            and roamAmbient.CanAttempt(record, live, roaming, at)
        then
            eligibleAmbient = true
        elseif orderKind == "camp" and record.orderSpec and record.orderSpec.ambientVisit == true then
            eligibleAmbient = PNC.AmbientVisitService
                and PNC.AmbientVisitService.CanUseAmbient
                and PNC.AmbientVisitService.CanUseAmbient(record) == true
        end
        if eligibleAmbient then
            local hours = roamAmbient.GetWorldAgeHours and roamAmbient.GetWorldAgeHours() or 0
            local plan = roamAmbient.GetActionPlan(record, hours)
            if plan then
                local sleepCandidate = nil
                if plan.action == "sleep" then
                    if PNC.NightCampService
                        and type(PNC.NightCampService.ResolveNightCandidate) == "function"
                    then
                        sleepCandidate = PNC.NightCampService.ResolveNightCandidate(
                            record, live, plan, at)
                    elseif roamAmbient.FindSleepSurface then
                        sleepCandidate = roamAmbient.FindSleepSurface(live)
                    end
                end
                if plan.action ~= "sleep" or sleepCandidate then
                    contexts["ad.roam_patrol"] = {
                        kind = "roam_ambient",
                        plan = plan,
                        sleepCandidate = sleepCandidate,
                        x = sleepCandidate and sleepCandidate.target and sleepCandidate.target.x or record.x,
                        y = sleepCandidate and sleepCandidate.target and sleepCandidate.target.y or record.y,
                        claimKey = sleepCandidate and sleepCandidate.resource
                            and ("ambient_sleep:" .. tostring(sleepCandidate.resource.resourceKey))
                            or ("autonomy:ambient:" .. tostring(record.id)),
                        situationId = "situation.camp_chat",
                    }
                end
            end
        end
    end

    if record then
        record.runtime = record.runtime or {}
        record.runtime._autonomyContextCache = {
            key = ctxKey,
            at = now,
            contexts = contexts,
        }
    end
    return contexts
end

local function makeCandidate(record, entry)
    local ad = entry.ad
    local ctx = entry.context
    local band = entry.band == "OPTIONAL" and "OPTIONAL" or "IDLE"
    local urgency = tonumber(entry.urgency) or 0
    if PNC.ScenarioScheduler
        and type(PNC.ScenarioScheduler.GetScenarioBoostForAd) == "function"
    then
        local boost = PNC.ScenarioScheduler.GetScenarioBoostForAd(record, ad.id)
        if tonumber(boost) and boost > 0 then
            urgency = math.min(1.0, urgency + boost)
        end
    end
    return {
        taskId = "autonomy:" .. tostring(ad.id) .. ":" .. tostring(record.id),
        npcId = tostring(record.id),
        kind = ctx and ctx.kind or tostring(ad.capability or "autonomy"),
        operation = tostring(ad.id),
        sourceDomain = Provider.DOMAIN,
        sourceRef = tostring(ad.id),
        precedence = band,
        urgency = urgency,
        capability = tostring(ad.capability or "facility.idle"),
        interruptPolicy = "NORMAL",
        adId = tostring(ad.id),
        autonomyContext = ctx,
        claimKey = ctx and ctx.claimKey or ("autonomy:" .. tostring(ad.id) .. ":" .. tostring(record.id)),
    }
end

Provider.EMPTY_DISCOVERY_COOLDOWN_MS = 1500
Provider.CONTEXT_CACHE_TTL_MS = 3000

local function isInActiveCombatOrFollowing(record)
    local rt = record and record.runtime or nil
    if rt and (rt.target ~= nil or rt.attackAction ~= nil) then
        return true
    end
    local orderKind = record and record.orderSpec and record.orderSpec.kind or nil
    local followKind = PNC.Const and PNC.Const.ORDER_FOLLOW or "follow"
    if orderKind ~= nil and tostring(orderKind) == tostring(followKind) then
        return true
    end
    return false
end

function Provider.GetCandidates(npcId, options)
    local record = resolveRecord(npcId)
    if not record or record.alive == false then return {} end
    if record.runtime and (record.runtime.workOrderId or record.runtime.medicalCare or record.runtime.treatment) then
        return {}
    end
    if isInActiveCombatOrFollowing(record) then
        return {}
    end
    local at = nowMs(type(options) == "table" and options.at or nil)
    local rt = record.runtime
    if rt and rt._autonomyEmptyAt and (not options or options.force ~= true) then
        local elapsed = at - (tonumber(rt._autonomyEmptyAt) or 0)
        if elapsed >= 0 and elapsed < Provider.EMPTY_DISCOVERY_COOLDOWN_MS then
            local dx = (tonumber(record.x) or 0) - (tonumber(rt._autonomyEmptyX) or 0)
            local dy = (tonumber(record.y) or 0) - (tonumber(rt._autonomyEmptyY) or 0)
            if (dx * dx + dy * dy) <= 4.0 then
                return {}
            end
        end
    end
    local contexts = nil
    local evalCache = rt and rt._autonomyEvalCache or nil
    if evalCache and (not options or options.force ~= true)
        and type(evalCache.contexts) == "table"
    then
        local elapsed = at - (tonumber(evalCache.at) or 0)
        if elapsed >= 0 and elapsed < Provider.CONTEXT_CACHE_TTL_MS then
            local dx = (tonumber(record.x) or 0) - (tonumber(evalCache.x) or 0)
            local dy = (tonumber(record.y) or 0) - (tonumber(evalCache.y) or 0)
            if (dx * dx + dy * dy) <= 9.0 then
                contexts = evalCache.contexts
            end
        end
    end
    if not contexts then
        contexts = buildContextMap(record, at)
    end
    local hasAny = false
    for _ in pairs(contexts) do
        hasAny = true
        break
    end
    if not hasAny then
        record.runtime = record.runtime or {}
        record.runtime._autonomyEmptyAt = at
        record.runtime._autonomyEmptyX = tonumber(record.x) or 0
        record.runtime._autonomyEmptyY = tonumber(record.y) or 0
        record.runtime._autonomyEvalCache = nil
        return {}
    end
    if record.runtime then
        record.runtime._autonomyEmptyAt = nil
    end

    local scored = Scorer.EvaluateAll(record, function(adSpec)
        local ctx = contexts[adSpec.id]
        if not ctx then return false end
        return ctx
    end, at, options)

    local candidates = {}
    local byTaskId = {}
    for i = 1, #scored do
        local cand = makeCandidate(record, scored[i])
        candidates[#candidates + 1] = cand
        byTaskId[cand.taskId] = true
    end
    record.runtime = record.runtime or {}
    record.runtime._autonomyEvalCache = {
        at = at,
        x = tonumber(record.x) or 0,
        y = tonumber(record.y) or 0,
        contexts = contexts,
        byTaskId = byTaskId,
    }
    return candidates
end

function Provider.Validate(intent)
    if type(intent) ~= "table" or not intent.npcId then return false end
    local record = resolveRecord(intent.npcId)
    if not record or record.alive == false then return false end
    if record.runtime and (record.runtime.workOrderId or record.runtime.medicalCare or record.runtime.treatment) then
        return false
    end
    if isInActiveCombatOrFollowing(record) then
        return false
    end
    local cache = record.runtime and record.runtime._autonomyEvalCache or nil
    if cache and cache.at == nowMs() and type(cache.byTaskId) == "table" then
        return cache.byTaskId[intent.taskId] == true
    end
    local candidates = Provider.GetCandidates(intent.npcId)
    for i = 1, #candidates do
        if candidates[i].taskId == intent.taskId then
            return true
        end
    end
    return false
end


local I = Provider.Internal or {}
Provider.Internal = I
I.Scorer = Scorer
I.CoPresence = CoPresence
I.executors = executors
I.nowMs = nowMs
I.liveZombie = liveZombie
I.resolveRecord = resolveRecord
I.buildContextMap = buildContextMap

require "PNC/Tasking/Autonomy/PNC_AutonomyTaskProvider_Lifecycle"

function Provider.GetRecoveryState(lease)
    if type(lease) ~= "table" then return { terminal = true } end
    local record = resolveRecord(lease.npcId)
    if not record or record.alive == false then return { terminal = true } end
    local ok = Provider.CanContinue(lease)
    if not ok then return { terminal = true } end
    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local activePose = runtime.animationScene ~= nil
        or (runtime.facilityActivity and (
            runtime.facilityActivity.seatEntered == true
            or runtime.facilityActivity.phase == "SEATED"
            or runtime.facilityActivity.sleepSceneActive == true
        ))
        or (runtime.roamingSeat and (
            runtime.roamingSeat.seatEntered == true
            or runtime.roamingSeat.phase == "SEATED"
        ))
        or (runtime.roamAmbient and (
            runtime.roamAmbient.phase == "SLEEPING"
            or runtime.roamAmbient.phase == "ACTIVE"
        ))
    if activePose then
        -- Poses (seated, sleeping, ambient scenes) do not advance a work
        -- output clock, but still require a bounded ceiling so a wedged pose
        -- cannot hold the autonomy lease indefinitely.
        return {
            lastProgressAt = tonumber(lease.startedAt) or nowMs(),
            phase = tostring(lease.phase or "WORKING"),
            watchable = true,
            timeoutMs = 180000,
            recoveryReason = "autonomy_pose_timeout",
        }
    end
    return {
        lastProgressAt = tonumber(lease.lastProgressAt) or nowMs(),
        phase = tostring(lease.phase or "WORKING"),
        watchable = true,
    }
end

function Provider.GetDiagnostics(npcId)
    local record = resolveRecord(npcId)
    if not record then
        return { unavailable = "NPC_NOT_FOUND" }
    end
    local at = nowMs()
    local contexts = buildContextMap(record, at)
    local scored, rejected = Scorer.EvaluateAll(record, function(adSpec)
        local ctx = contexts[adSpec.id]
        if not ctx then return false end
        return ctx
    end, at, { includeDiagnostics = true })

    local top = {}
    for i = 1, math.min(6, #scored) do
        local item = scored[i]
        local d = item.diagnostics or {}
        top[#top + 1] = {
            adId = item.adId,
            band = item.band,
            score = item.urgency,
            rawNeed = d.rawNeed,
            baseCurve = d.baseCurve,
            traitDelta = d.traitDelta,
            moodDelta = d.moodDelta,
            distancePenalty = d.distancePenalty,
            traits = d.traits,
            moods = d.moods,
            kind = item.context and item.context.kind or nil,
        }
    end
    return {
        activeAdId = record.runtime and record.runtime.autonomyAdId or nil,
        candidates = top,
        rejections = rejected or {},
        coPresence = CoPresence.GetDiagnostics(npcId),
        hydrated = record.runtime and record.runtime.autonomyHydration or nil,
    }
end

if PNC.Tasking and PNC.Tasking.Commands
    and type(PNC.Tasking.Commands.RegisterProvider) == "function"
then
    PNC.Tasking.Commands.RegisterProvider(Provider.DOMAIN, Provider)
end

return Provider
