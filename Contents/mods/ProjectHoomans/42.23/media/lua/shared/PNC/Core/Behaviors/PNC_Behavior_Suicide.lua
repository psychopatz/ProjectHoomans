-- Cause-agnostic NPC firearm suicide behavior pipeline.
-- Integrates directly into PNC.BehaviorSystem ownership (no split tick loop):
--   * O(1) fast-path per live NPC tick when idle (single timestamp check).
--   * Cause registry (`RegisterCause`) + event-driven trigger (`TryTrigger`)
--     so Knox virus, family-loss grief, extreme trauma, or story causes all
--     share one unified firearm/trait/dialogue/animation/mourning pipeline.
--   * Native witness ownership (`record.runtime.suicideWitness`) so nearby
--     witnesses halt, intervene, reluctantly comply, and mourn even after the
--     victim's record is retired at death.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.BehaviorSuicide = PNC.BehaviorSuicide or {}

local Suicide = PNC.BehaviorSuicide

local EVAL_COOLDOWN_MS = 45000
local WITNESS_RADIUS_SQ = 12 * 12

-- Phase timings (milliseconds relative to previous milestone)
local DELAY_INTERVENE_MS = 2200
local DELAY_INSIST_MS = 2200
local DELAY_COMPLY_MS = 2000
local DELAY_EXECUTE_AFTER_COMPLY_MS = 1800
local DELAY_EXECUTE_SOLO_MS = 2400
local DELAY_SHOT_HANDGUN_MS = 750
local DELAY_SHOT_RIFLE_MS = 1350
local DELAY_MOURN_MS = 1800
local DELAY_MOURN_CHIME_MS = 3400
local RAGDOLL_MIN_SETTLE_MS = 450
local RAGDOLL_MAX_SETTLE_MS = 1400
local WITNESS_HARD_TIMEOUT_MS = 18000

local HANDGUN_SCENES = {
    "suicide.handgun",
    "suicide.handgun_02",
    "suicide.handgun_03",
}

local DEFAULT_ROLES = {
    resolve = "suicide_resolve",
    resolveSolo = "suicide_resolve_solo",
    intervene = "suicide_intervene",
    insist = "suicide_insist",
    comply = "suicide_comply",
    mourn = "suicide_mourn",
    mournChime = "suicide_mourn_chime",
}

Suicide.Causes = Suicide.Causes or {}
Suicide.Internal = Suicide.Internal or {}
local Internal = Suicide.Internal
Internal.SortedCauseIds = Internal.SortedCauseIds or {}

local function _sortCmp1(a, b)
    local ca, cb = Suicide.Causes[a], Suicide.Causes[b]
    local pa = tonumber(ca and ca.priority) or 50
    local pb = tonumber(cb and cb.priority) or 50
    if pa ~= pb then return pa > pb end
    return a < b
end

local function rebuildCauseOrder()
    local ids = {}
    for id in pairs(Suicide.Causes) do
        ids[#ids + 1] = id
    end
    PC_Util.sort(ids, _sortCmp1)
    Internal.SortedCauseIds = ids
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    return 0
end

local function safeCall(obj, methodName, ...)
    local fn = obj and obj[methodName]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj, ...)
    if ok then return val end
    return nil
end

local function clamp(val, lo, hi)
    if val < lo then return lo end
    if val > hi then return hi end
    return val
end

local function distanceSq(ax, ay, bx, by)
    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
    return dx * dx + dy * dy
end

local function isAuditEnabled()
    local diag = PNC.PerformanceScalingDiagnostics
    return diag ~= nil and diag.SuicideAuditEnabled == true
end

local function logAudit(eventName, fields)
    local diag = PNC.PerformanceScalingDiagnostics
    if not diag or diag.SuicideAuditEnabled ~= true then return false end
    if type(diag.LogSuicideAudit) == "function" then
        return diag.LogSuicideAudit(eventName, fields)
    end
    return false
end

local function liveBodyFor(record)
    if type(record) ~= "table" then return nil end
    if record.zombie ~= nil then return record.zombie end
    if record.body ~= nil then return record.body end
    local reg = PNC.Registry
    if reg and type(reg.GetLiveZombie) == "function" and record.id ~= nil then
        return reg.GetLiveZombie(record.id)
    end
    return nil
end

local function isFemaleRecord(record, liveZombie)
    if type(record) == "table" then
        if record.isFemale == true or record.female == true then return true end
        if record.isFemale == false or record.female == false then return false end
        local g = string.lower(tostring(record.gender or ""))
        if g == "female" or g == "woman" or g == "f" then return true end
        if g == "male" or g == "man" or g == "m" then return false end
    end
    local body = liveZombie or liveBodyFor(record)
    if body then
        local f = safeCall(body, "isFemale")
        if type(f) == "boolean" then return f end
    end
    return false
end

function Suicide.BuildPronounTokens(record, liveZombie, observer)
    local ref = PNC.ActorReference or (PNC.ConvoEngine and PNC.ConvoEngine.ActorReference)
    if ref and type(ref.BuildTokens) == "function" then
        -- When no explicit observer is passed (e.g. unit test inspecting raw pronouns),
        -- pass record itself as observer so pronouns + own name resolve cleanly.
        return ref.BuildTokens(observer or record, record, "target", {
            liveBody = liveZombie,
            role = "reference",
            unknownReference = "stranger",
        })
    end
    local female = isFemaleRecord(record, liveZombie)
    local name = tostring(
        (type(record) == "table" and (record.name or record.fullName or record.displayName))
            or "stranger"
    )
    return {
        ["target.name"] = name,
        ["target.he_she"] = female and "she" or "he",
        ["target.him_her"] = female and "her" or "him",
        ["target.his_her"] = female and "her" or "his",
        ["target.himself_herself"] = female and "herself" or "himself",
        ["target.gender"] = female and "female" or "male",
    }
end

local function buildSpeakerTokens(speaker, addressee, victimSnapshot, firearmLabel, extraTokens)
    local ref = PNC.ActorReference or (PNC.ConvoEngine and PNC.ConvoEngine.ActorReference)
    local tokens = Suicide.BuildPronounTokens(victimSnapshot, nil, speaker)
    tokens["slot.weapon"] = firearmLabel or "gun"
    if addressee then
        if ref and type(ref.NameFor) == "function" then
            tokens["listener.name"] = ref.NameFor(speaker, addressee, {
                role = "vocative",
                unknownAddress = "friend",
            })
        else
            tokens["listener.name"] = tostring(addressee.name or addressee.fullName or "friend")
        end
    else
        tokens["listener.name"] = "everyone"
    end
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do
            tokens[k] = v
        end
    end
    return tokens
end

local function isCalmNPC(rec, now)
    if type(rec) ~= "table" or rec.id == nil or rec.alive == false then return false end
    local live = tostring(PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
    if rec.presenceState ~= nil and tostring(rec.presenceState) ~= live then return false end
    local hState = rec.health and string.lower(tostring(rec.health.state or "normal")) or "normal"
    if hState == "downed" or hState == "unconscious" or hState == "dead" or hState == "incapacitated" then
        return false
    end
    local rt = type(rec.runtime) == "table" and rec.runtime or nil
    if rt and (rt.target ~= nil or rt.attackAction ~= nil or rt.combatTarget ~= nil
        or now < (tonumber(rt.inCombatUntil) or 0))
    then
        return false
    end
    return true
end

local function isHostilePair(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local h = PNC.Hostility
    if h and type(h.IsHostile) == "function" then
        local ok, res = pcall(h.IsHostile, a, b)
        if ok and res == true then return true end
    end
    local modeA = string.lower(tostring(a.hostility and a.hostility.mode or ""))
    local modeB = string.lower(tostring(b.hostility and b.hostility.mode or ""))
    return modeA == "hostile" or modeB == "hostile"
end

local function isSameTeam(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.groupId ~= nil and a.groupId == b.groupId then return true end
    local fa = a.affiliation and a.affiliation.factionID or a.factionID
    local fb = b.affiliation and b.affiliation.factionID or b.factionID
    return fa ~= nil and fa == fb
end

local function haltActor(record, zombie)
    local common = PNC.BehaviorCommon
    if common and type(common.HaltMovement) == "function" then
        pcall(common.HaltMovement, record, zombie, "suicide_behavior")
    elseif common and type(common.StopMoving) == "function" then
        pcall(common.StopMoving, record, zombie)
    end
end

local function findNearbyWitnesses(rec, now)
    local reg = PNC.Registry
    if not reg or type(reg.ForEach) ~= "function" then return nil, nil end
    local primary, primaryScore = nil, -1
    local secondary, secondaryScore = nil, -1
    local rz = tonumber(rec.z) or 0
    reg.ForEach(function(other)
        if type(other) ~= "table" or other.id == nil or tostring(other.id) == tostring(rec.id) then
            return
        end
        if not isCalmNPC(other, now) or isHostilePair(rec, other) then return end
        local ort = other.runtime
        if ort and (ort.suicideState ~= nil or ort.suicideWitness ~= nil) then return end
        if math.abs((tonumber(other.z) or 0) - rz) >= 1 then return end
        local dSq = distanceSq(rec.x, rec.y, other.x, other.y)
        if dSq > WITNESS_RADIUS_SQ then return end
        local score = (isSameTeam(rec, other) and 1000 or 100) - dSq
        if score > primaryScore then
            secondary, secondaryScore = primary, primaryScore
            primary, primaryScore = other, score
        elseif score > secondaryScore then
            secondary, secondaryScore = other, score
        end
    end)
    return primary, secondary
end


Internal.Const = {
    EVAL_COOLDOWN_MS = EVAL_COOLDOWN_MS,
    WITNESS_RADIUS_SQ = WITNESS_RADIUS_SQ,
    DELAY_INTERVENE_MS = DELAY_INTERVENE_MS,
    DELAY_INSIST_MS = DELAY_INSIST_MS,
    DELAY_COMPLY_MS = DELAY_COMPLY_MS,
    DELAY_EXECUTE_AFTER_COMPLY_MS = DELAY_EXECUTE_AFTER_COMPLY_MS,
    DELAY_EXECUTE_SOLO_MS = DELAY_EXECUTE_SOLO_MS,
    DELAY_SHOT_HANDGUN_MS = DELAY_SHOT_HANDGUN_MS,
    DELAY_SHOT_RIFLE_MS = DELAY_SHOT_RIFLE_MS,
    DELAY_MOURN_MS = DELAY_MOURN_MS,
    DELAY_MOURN_CHIME_MS = DELAY_MOURN_CHIME_MS,
    RAGDOLL_MIN_SETTLE_MS = RAGDOLL_MIN_SETTLE_MS,
    RAGDOLL_MAX_SETTLE_MS = RAGDOLL_MAX_SETTLE_MS,
    WITNESS_HARD_TIMEOUT_MS = WITNESS_HARD_TIMEOUT_MS,
    HANDGUN_SCENES = HANDGUN_SCENES,
    DEFAULT_ROLES = DEFAULT_ROLES,
}
Internal.RebuildCauseOrder = rebuildCauseOrder
Internal.NowMs = nowMs
Internal.SafeCall = safeCall
Internal.Clamp = clamp
Internal.DistanceSq = distanceSq
Internal.IsAuditEnabled = isAuditEnabled
Internal.LogAudit = logAudit
Internal.LiveBodyFor = liveBodyFor
Internal.IsFemaleRecord = isFemaleRecord
Internal.BuildSpeakerTokens = buildSpeakerTokens
Internal.IsCalmNPC = isCalmNPC
Internal.IsHostilePair = isHostilePair
Internal.IsSameTeam = isSameTeam
Internal.HaltActor = haltActor
Internal.FindNearbyWitnesses = findNearbyWitnesses

require "PNC/Core/Behaviors/PNC_Behavior_Suicide_Evaluation"
require "PNC/Core/Behaviors/PNC_Behavior_Suicide_Execution"
require "PNC/Core/Behaviors/PNC_Behavior_Suicide_Lifecycle"

return Suicide
