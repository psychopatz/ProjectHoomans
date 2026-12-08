if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.CombatTargetCalloutsInternal = PNC.ConvoEngine.CombatTargetCalloutsInternal or {}

require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Situations"

local S = PNC.ConvoEngine.CombatTargetCallouts or {}
local I = PNC.ConvoEngine.CombatTargetCalloutsInternal
PNC.ConvoEngine.CombatTargetCallouts = S

local teamTacticalCalloutAt = {}

local MANEUVER_META = {
    swarm_peel = {
        role = "swarm_peel",
        replyRole = "tactical_cover_reply",
        cooldownMs = 11000,
        teamCooldownMs = 5500,
    },
    damage_disengage = {
        role = "damage_disengage",
        replyRole = "tactical_cover_reply",
        cooldownMs = 12000,
        teamCooldownMs = 6000,
    },
    ranged_strafe = {
        role = "ranged_strafe",
        replyRole = "tactical_cover_reply",
        cooldownMs = 12000,
        teamCooldownMs = 6000,
    },
    ranged_low_hp_fallback = {
        role = "ranged_low_hp_fallback",
        replyRole = "tactical_fallback_reply",
        cooldownMs = 10000,
        teamCooldownMs = 5000,
    },
}

-- Zero-allocation reusable descriptor table for tactical callout emission.
local TACTICAL_DESC = {
    semanticClass = "zombie",
    enemyType = "zombie",
    enemyCount = 1,
    x = 0,
    y = 0,
    z = 0,
}

local function findNearbyPlayerAddressee(rec, radius)
    return type(I.FindNearbyPlayerAddressee) == "function"
        and I.FindNearbyPlayerAddressee(rec, radius)
        or nil
end

--- Emit an organic tactical maneuver callout (swarm peel, damage disengage,
--- ranged evasive strafe, or low-HP fallback) with optional squadmate cover reply.
function S.OnTacticalManeuver(record, maneuverKind, target, now, opts)
    if type(record) ~= "table" or record.alive == false or record.id == nil then
        return false
    end
    if type(record.health) == "table" and record.health.state == "incapacitated" then
        return false
    end
    local meta = MANEUVER_META[tostring(maneuverKind or "")]
    if not meta then return false end
    now = I.SituationNow(now)
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    local lastAt = tonumber(record.runtime.lastTacticalManeuverCalloutAt) or -99999
    if now >= lastAt and (now - lastAt) < meta.cooldownMs then
        return false
    end
    local perc = PNC.Perception
    local teamKey = tostring(perc and perc.GetTeamKey and perc.GetTeamKey(record) or "__default__")
    local lastTeamAt = tonumber(teamTacticalCalloutAt[teamKey]) or -99999
    if now >= lastTeamAt and (now - lastTeamAt) < meta.teamCooldownMs then
        return false
    end

    local mates = I.FindSquadmates and I.FindSquadmates(record, 14) or {}
    local coverAlly = nil
    for i = 1, #mates do
        if tostring(mates[i].attackType or "auto") ~= "none" then
            coverAlly = mates[i]
            break
        end
    end
    local addressee = coverAlly or mates[1] or findNearbyPlayerAddressee(record, 14)
    if not addressee then return false end

    local isHuman = type(target) == "table"
        and tostring(target.kind or "") ~= "zombie"
        and tostring(target.threatClass or "") ~= "zombie"
    TACTICAL_DESC.semanticClass = isHuman and "human_hostile" or "zombie"
    TACTICAL_DESC.enemyType = isHuman and "hostile" or "zombie"
    TACTICAL_DESC.enemyCount = math.max(1, tonumber(opts and opts.enemyCount) or 1)
    TACTICAL_DESC.x = (type(target) == "table" and tonumber(target.x)) or tonumber(record.x) or 0
    TACTICAL_DESC.y = (type(target) == "table" and tonumber(target.y)) or tonumber(record.y) or 0
    TACTICAL_DESC.z = (type(target) == "table" and tonumber(target.z)) or tonumber(record.z) or 0

    local ref = "tactic:" .. tostring(maneuverKind) .. ":" .. tostring(record.id) .. ":" .. tostring(math.floor(now))
    local spoke = I.EmitSituationCallout(record, addressee, TACTICAL_DESC, meta.role, now, ref)
    if not spoke then return false end

    record.runtime.lastTacticalManeuverCalloutAt = now
    teamTacticalCalloutAt[teamKey] = now

    local allyResponder = coverAlly or mates[1]
    if allyResponder and meta.replyRole and S.EnqueueCustomReply then
        S.EnqueueCustomReply({
            speaker = allyResponder,
            addressee = record,
            desc = {
                semanticClass = TACTICAL_DESC.semanticClass,
                enemyType = TACTICAL_DESC.enemyType,
                enemyCount = TACTICAL_DESC.enemyCount,
                x = TACTICAL_DESC.x,
                y = TACTICAL_DESC.y,
                z = TACTICAL_DESC.z,
            },
            role = meta.replyRole,
            eventType = "combat_ally_warn_reply_defensive",
            canEngage = tostring(allyResponder.attackType or "auto") ~= "none",
            now = now,
            delayMs = 580,
            eventRef = ref .. ":reply",
            threadID = ref,
            barkOpts = I.SituationBarkOpts,
        })
    end
    return true
end

function S.ResetTacticalManeuverCallouts()
    teamTacticalCalloutAt = {}
end

return S
