-- Thin zero-state delegating facade for combat banter arbitration.
-- All combat stream coalescing, speaker/family/team budgets, and BeatsAudit
-- trace capture live in PNC.Semantics.ConversationDirector (single admission brain).
PNC = PNC or {}
PNC.Semantics = PNC.Semantics or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Arbiter = PNC.ConvoEngine.CombatBanterArbiter or {}
PNC.ConvoEngine.CombatBanterArbiter = Arbiter

Arbiter.VERSION = 2
Arbiter.DECISION_LIMIT = 64
Arbiter.STATE_LIMIT = 256
Arbiter.PRIORITY_HOLD_MS = 2500

local function resolveDirector()
    local dir = PNC.Semantics and PNC.Semantics.ConversationDirector or nil
    if dir and type(dir.BeginCombatStream) == "function" then
        return dir
    end
    if not (PsychopatzCore and PsychopatzCore.RuntimeRole
        and not PsychopatzCore.RuntimeRole.AllowsServerCode())
    then
        local ok, mod = pcall(require, "PNC/Semantics/PNC_ConversationDirector_CombatArbiter")
        if ok and type(mod) == "table" and type(mod.BeginCombatStream) == "function" then
            return mod
        end
    end
    return PNC.Semantics and PNC.Semantics.ConversationDirector or nil
end

local function syncDecisionsView(dir)
    if dir and type(dir.GetCombatArbiterDecisions) == "function" then
        Arbiter.Decisions = dir.GetCombatArbiterDecisions()
    else
        Arbiter.Decisions = {}
    end
end

function Arbiter.Begin(spec)
    local dir = resolveDirector()
    if dir and type(dir.BeginCombatStream) == "function" then
        local gate, reason, burst = dir.BeginCombatStream(spec)
        syncDecisionsView(dir)
        return gate, reason, burst
    end
    return nil, "director_unavailable"
end

function Arbiter.Consider(gate, spec)
    local dir = resolveDirector()
    if dir and type(dir.ConsiderCombatSpeaker) == "function" then
        local ok, reason = dir.ConsiderCombatSpeaker(gate, spec)
        syncDecisionsView(dir)
        return ok, reason
    end
    return false, "director_unavailable"
end

function Arbiter.Reserve(spec)
    local dir = resolveDirector()
    if dir and type(dir.ReserveCombatSlot) == "function" then
        local ok, reason, burst, gate = dir.ReserveCombatSlot(spec)
        syncDecisionsView(dir)
        return ok, reason, burst, gate
    end
    return false, "director_unavailable"
end

function Arbiter.RecordPresentation(spec)
    local dir = resolveDirector()
    if dir and type(dir.RecordCombatPresentation) == "function" then
        local row = dir.RecordCombatPresentation(spec)
        syncDecisionsView(dir)
        return row
    end
    return nil
end

function Arbiter.Snapshot(limit)
    local dir = resolveDirector()
    if dir and type(dir.CombatArbiterSnapshot) == "function" then
        syncDecisionsView(dir)
        return dir.CombatArbiterSnapshot(limit)
    end
    return {
        schema = "semantic.combat.banter_arbiter.v1",
        decisionSequence = 0,
        decisions = {},
    }
end

function Arbiter.ResetRuntime()
    local dir = resolveDirector()
    if dir and type(dir.ResetCombatArbiterRuntime) == "function" then
        dir.ResetCombatArbiterRuntime()
        syncDecisionsView(dir)
    end
end

syncDecisionsView(resolveDirector())

return Arbiter
