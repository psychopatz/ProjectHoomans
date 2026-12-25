-- Ally reaction role selection, bite conflict fact recording, and bounded responder arbitration.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.CombatTargetCalloutsInternal = PNC.ConvoEngine.CombatTargetCalloutsInternal or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WoundProfile"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WoundArbitration"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_InjuryMemory"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_WitnessGating"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_VisibleObservation"

local S = PNC.ConvoEngine.CombatTargetCallouts or {}
local I = PNC.ConvoEngine.CombatTargetCalloutsInternal
PNC.ConvoEngine.CombatTargetCallouts = S

local function recordBiteConflictFacts(injured, scored, profile, now)
    if type(injured) ~= "table" or type(scored) ~= "table" or type(scored.ally) ~= "table" then return end
    local ally = scored.ally
    injured.runtime = type(injured.runtime) == "table" and injured.runtime or {}
    local stance = scored.isThreat and "hostile_suspect"
        or (scored.isBond and "protective_defender" or "quarantine_caution")
    local facts = {
        challengerId = tostring(ally.id),
        injuredId = tostring(injured.id),
        reactorId = tostring(ally.id),
        targetId = tostring(injured.id),
        kind = scored.isPsycho and "psychopath" or (scored.isThreat and "low_relationship" or stance),
        challengerStance = stance,
        isBitten = true,
        knoxExposure = profile and profile.knoxExposure or (profile and profile.salivaTransmissible == false and "impossible" or "possible"),
        knoxStage = profile and profile.knoxStage or "none",
        salivaTransmissible = not (profile and profile.salivaTransmissible == false),
        challengerDispositions = {
            aggression = scored.aggression,
            compassion = scored.compassion,
            loyalty = scored.loyalty,
            bravery = scored.bravery,
            confidence = scored.confidence,
        },
        relationshipApproval = scored.rel and scored.rel.approval or 0,
        relationshipState = scored.rel and scored.rel.state or "neutral",
        at = now or 0,
        timestamp = now or 0,
    }
    injured.runtime.lastBiteThreatReactorId = tostring(ally.id)
    injured.runtime.biteConflictFacts = facts
    injured.runtime.biteExecutionThreat = facts
    if type(S.RecordHighSalienceInjuryMemory) == "function" then
        S.RecordHighSalienceInjuryMemory(injured, {
            kind = "bite_conflict",
            profile = profile,
            actorId = tostring(ally.id),
            challengerStance = stance,
            provenance = "experienced",
            now = now,
        })
        S.RecordHighSalienceInjuryMemory(ally, {
            kind = "bite_conflict",
            profile = profile,
            actorId = tostring(injured.id),
            challengerStance = stance,
            provenance = "witnessed",
            now = now,
        })
    end
end

function S.ResolveAllyWoundReactionRole(ally, injured, profile, waveIndex, now)
    if type(ally) ~= "table" or type(profile) ~= "table" then return "tactical_cover_wounded" end
    local scored = I.ScoreWoundResponderCandidate(ally, injured, profile, tonumber(now) or 0)
    if scored.isThreat then
        recordBiteConflictFacts(injured, scored, profile, now)
    elseif (tonumber(waveIndex) or 1) >= 2 and not scored.isBond and not scored.isMedic then
        return "squad_crossfire_wingman"
    end
    return scored.role
end

local function shouldAddSecondResponder(first, second, profile)
    if not first or not second then return false end
    local tier = tostring(profile.effectiveWoundTier or "")
    local isBiteConflict = (tier == "bite_lethal" or tier == "bite_possible_exposure" or tier == "bite_confirmed_symptomatic")
        and ((first.isThreat and not second.isThreat) or (second.isThreat and not first.isThreat))
    if isBiteConflict then return true end
    local sev = profile.physicalSeverityBand or profile.severityBand
    return (sev == "critical" or sev == "severe")
        and ((first.isBond and second.isMedic) or (second.isBond and first.isMedic))
end

local function compareStringAsc(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return tostring(a.ally.id or "") < tostring(b.ally.id or "")
end

function I.SelectWoundResponders(mates, record, profile, now, opts)
    now = tonumber(now) or 0
    if type(mates) ~= "table" or #mates == 0 then return {} end
    local candidates = {}
    for i = 1, #mates do
        local ally = mates[i]
        local gateOk, gateReason, delta = S.EvaluateWitnessObservationGate(ally, record, profile, now, opts)
        if gateOk then
            local scored = I.ScoreWoundResponderCandidate(ally, record, profile, now)
            scored.gateReason, scored.deltaFacts = gateReason, delta
            candidates[#candidates + 1] = scored
        end
    end
    PC_Util.sort(candidates, compareStringAsc)
    local selected = {}
    local first = candidates[1]
    if not first or first.score < 0 then return selected end
    if first.isThreat then
        recordBiteConflictFacts(record, first, profile, now)
    end
    selected[1] = { ally = first.ally, role = first.role, score = first.score, gateReason = first.gateReason, deltaFacts = first.deltaFacts }
    for i = 2, #candidates do
        local cand = candidates[i]
        if cand.score >= 10 and shouldAddSecondResponder(first, cand, profile) then
            if cand.isThreat then
                recordBiteConflictFacts(record, cand, profile, now)
            end
            local role = (not cand.isThreat and not cand.isMedic and not cand.isBond) and "squad_crossfire_wingman" or cand.role
            selected[2] = { ally = cand.ally, role = role, score = cand.score, gateReason = cand.gateReason, deltaFacts = cand.deltaFacts }
            break
        end
    end
    return selected
end

return S
