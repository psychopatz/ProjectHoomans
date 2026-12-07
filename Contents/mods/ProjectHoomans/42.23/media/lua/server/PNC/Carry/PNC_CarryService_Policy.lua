-- Policy layer for Incapacitated Carry & Emergent Flee-Rescue.
--
-- Owns the locked 3-style incapacitated carry pool, eligibility predicates,
-- companion order preservation policy, and numeric flee-rescue/cowardice
-- scoring helpers.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CarryService = PNC.CarryService or {}

local CarryService = PNC.CarryService
local Policy = CarryService.Policy or {}
CarryService.Policy = Policy

local Const = PNC.Const or {}

-- Locked incapacitated carry pool (Player & NPC identical). `drag` is
-- intentionally excluded (remains available for Corpse Hauling / Studio).
Policy.INCAPACITATED_CARRY_STYLES = {
    "shoulder",
    "princess",
    "piggyback",
}

Policy.STYLE_SET = {
    shoulder = true,
    princess = true,
    piggyback = true,
}

Policy.DEFAULT_COMPANION_COMMAND_RANGE = 20
Policy.DEFAULT_PLAYER_CARRY_RANGE = 12
Policy.RESOLVE_CHECK_INTERVAL_MS = 2500

local function clamp(value, low, high)
    value = tonumber(value) or 0
    if value < low then return low end
    if value > high then return high end
    return value
end

local function randomIndex(count)
    if count <= 1 then return 1 end
    if type(ZombRand) == "function" then
        return (tonumber(ZombRand(count)) or 0) + 1
    end
    return math.random(1, count)
end

function Policy.IsAllowedStyle(style)
    return type(style) == "string" and Policy.STYLE_SET[style] == true
end

function Policy.SelectCarryStyle(carrierRef, targetRecord, opts)
    opts = type(opts) == "table" and opts or nil
    if opts and Policy.IsAllowedStyle(opts.style) then
        return opts.style
    end
    local pool = Policy.INCAPACITATED_CARRY_STYLES
    local idx = randomIndex(#pool)
    return pool[idx] or "shoulder"
end

function Policy.ResolveBlueprintId(carrierKind, style)
    if not Policy.IsAllowedStyle(style) then
        return nil, "carry_style_invalid"
    end
    if carrierKind == "player" then
        return "carry." .. style
    end
    if carrierKind == "npc" then
        return "carry_npc." .. style
    end
    return nil, "carry_carrier_kind_invalid"
end

local function distanceSqBodies(a, b)
    if not a or not b or not a.getX or not a.getY
        or not b.getX or not b.getY
    then
        return nil
    end
    local dx = (tonumber(a:getX()) or 0) - (tonumber(b:getX()) or 0)
    local dy = (tonumber(a:getY()) or 0) - (tonumber(b:getY()) or 0)
    local dz = (a.getZ and tonumber(a:getZ()) or 0)
        - (b.getZ and tonumber(b:getZ()) or 0)
    if math.abs(dz) >= 1 then return nil end
    return dx * dx + dy * dy
end

local function isBodyInVehicle(body)
    if not body then return false end
    if body.getVehicle and body:getVehicle() then return true end
    if body.isSeatedInVehicle and body:isSeatedInVehicle() then return true end
    return false
end

function Policy.IsTargetIncapacitated(record)
    return type(record) == "table"
        and record.alive ~= false
        and type(record.health) == "table"
        and tostring(record.health.state or "") == "incapacitated"
end

function Policy.IsCarrierStanding(record, body)
    if type(record) ~= "table" or record.alive == false then return false end
    if record.health and tostring(record.health.state or "") == "incapacitated" then
        return false
    end
    if not body then return false end
    if body.isDead and body:isDead() then return false end
    if isBodyInVehicle(body) then return false end
    return true
end

function Policy.IsCommandableCompanion(player, record)
    if not player or type(record) ~= "table" or record.alive == false then
        return false
    end
    if PNC.Treatment and type(PNC.Treatment.IsPlayerOwnedNPC) == "function" then
        if PNC.Treatment.IsPlayerOwnedNPC(record) == true then
            local oid = player.getOnlineID and tostring(player:getOnlineID()) or nil
            local uname = player.getUsername and tostring(player:getUsername() or "") or nil
            local recOwnerOid = record.ownerOnlineID and tostring(record.ownerOnlineID) or nil
            local recOwnerName = record.ownerUsername and tostring(record.ownerUsername) or nil
            if recOwnerOid and oid and recOwnerOid == oid then return true end
            if recOwnerName and uname and uname ~= "" and recOwnerName == uname then
                return true
            end
            if not recOwnerOid and not recOwnerName and record.recruited == true then
                return true
            end
        end
    end
    if record.recruited == true then
        local oid = player.getOnlineID and tostring(player:getOnlineID()) or nil
        local uname = player.getUsername and tostring(player:getUsername() or "") or nil
        local recOwnerOid = record.ownerOnlineID and tostring(record.ownerOnlineID) or nil
        local recOwnerName = record.ownerUsername and tostring(record.ownerUsername) or nil
        if (not recOwnerOid and not recOwnerName)
            or (recOwnerOid and oid and recOwnerOid == oid)
            or (recOwnerName and uname and uname ~= "" and recOwnerName == uname)
        then
            return true
        end
    end
    if PNC.Types and type(PNC.Types.IsColonist) == "function"
        and PNC.Types.IsColonist(record) == true
    then
        return true
    end
    return false
end

function Policy.CanPlayerCarryTarget(player, targetRecord, targetBody)
    if not player then return false, "player_missing" end
    if player.isDead and player:isDead() then return false, "player_dead" end
    if isBodyInVehicle(player) then return false, "player_in_vehicle" end
    if not Policy.IsTargetIncapacitated(targetRecord) then
        return false, "target_not_incapacitated"
    end
    if not targetBody then return false, "target_not_live" end
    if targetBody.isDead and targetBody:isDead() then
        return false, "target_dead"
    end
    if isBodyInVehicle(targetBody) then return false, "target_in_vehicle" end
    local dSq = distanceSqBodies(player, targetBody)
    local maxRange = Policy.DEFAULT_PLAYER_CARRY_RANGE
    if dSq == nil or dSq > maxRange * maxRange then
        return false, "target_out_of_range"
    end
    return true
end

function Policy.CanNPCCarryTarget(carrierRecord, carrierBody, targetRecord, targetBody)
    if not Policy.IsCarrierStanding(carrierRecord, carrierBody) then
        return false, "carrier_unavailable"
    end
    if not Policy.IsTargetIncapacitated(targetRecord) then
        return false, "target_not_incapacitated"
    end
    if not targetBody then return false, "target_not_live" end
    if targetBody.isDead and targetBody:isDead() then
        return false, "target_dead"
    end
    if isBodyInVehicle(targetBody) then return false, "target_in_vehicle" end
    if tostring(carrierRecord.id) == tostring(targetRecord.id) then
        return false, "cannot_carry_self"
    end
    return true
end

function Policy.CanCompanionCarryTarget(
    player,
    carrierRecord,
    carrierBody,
    targetRecord,
    targetBody
)
    if not player then return false, "player_missing" end
    if player.isDead and player:isDead() then return false, "player_dead" end
    if not Policy.IsCommandableCompanion(player, carrierRecord) then
        return false, "carrier_not_commandable_companion"
    end
    local ok, reason = Policy.CanNPCCarryTarget(
        carrierRecord,
        carrierBody,
        targetRecord,
        targetBody
    )
    if not ok then return false, reason end
    local dSq = distanceSqBodies(player, carrierBody)
    local maxRange = Policy.DEFAULT_COMPANION_COMMAND_RANGE
    if dSq == nil or dSq > maxRange * maxRange then
        return false, "companion_out_of_command_range"
    end
    return true
end

function Policy.IsAlliedPair(carrierRecord, targetRecord)
    if type(carrierRecord) ~= "table" or type(targetRecord) ~= "table" then
        return false
    end
    if tostring(carrierRecord.id) == tostring(targetRecord.id) then
        return false
    end
    if PNC.MedicalCareExecutor
        and type(PNC.MedicalCareExecutor.SameCareGroup) == "function"
    then
        return PNC.MedicalCareExecutor.SameCareGroup(carrierRecord, targetRecord) == true
    end
    if PNC.Relationships and type(PNC.Relationships.AreNPCsEnemies) == "function" then
        if PNC.Relationships.AreNPCsEnemies(carrierRecord, targetRecord, { ignoreAttackNPCPolicy = true })
            or PNC.Relationships.AreNPCsEnemies(targetRecord, carrierRecord, { ignoreAttackNPCPolicy = true })
        then
            return false
        end
    end
    local cFac = carrierRecord.factionID or carrierRecord.factionId
        or (carrierRecord.affiliation and (carrierRecord.affiliation.factionID or carrierRecord.affiliation.factionId))
    local tFac = targetRecord.factionID or targetRecord.factionId
        or (targetRecord.affiliation and (targetRecord.affiliation.factionID or targetRecord.affiliation.factionId))
    if cFac and tFac and tostring(cFac) ~= "" and tostring(cFac) == tostring(tFac) then
        return true
    end
    local cGrp = carrierRecord.groupId or carrierRecord.groupID
        or carrierRecord.squadId or carrierRecord.squadID
        or carrierRecord.mobileGroupId or carrierRecord.mobileGroupID
    local tGrp = targetRecord.groupId or targetRecord.groupID
        or targetRecord.squadId or targetRecord.squadID
        or targetRecord.mobileGroupId or targetRecord.mobileGroupID
    if cGrp and tGrp and tostring(cGrp) ~= "" and tostring(cGrp) == tostring(tGrp) then
        return true
    end
    if carrierRecord.recruited == true and targetRecord.recruited == true then
        return true
    end
    if PNC.Types and type(PNC.Types.IsColonist) == "function"
        and PNC.Types.IsColonist(carrierRecord) == true
        and PNC.Types.IsColonist(targetRecord) == true
    then
        return true
    end
    return false
end

function Policy.GetCompanionCarryMode(carrierRecord)
    if type(carrierRecord) ~= "table" then return "hold" end
    if PNC.HomeDutyService and type(PNC.HomeDutyService.IsFollowing) == "function" then
        if PNC.HomeDutyService.IsFollowing(carrierRecord) == true then
            return "follow"
        end
    end
    local orderKind = tostring(carrierRecord.orderSpec
        and carrierRecord.orderSpec.kind or "")
    local followOrder = tostring(Const.ORDER_FOLLOW or "follow")
    if orderKind == followOrder then
        return "follow"
    end
    if orderKind == "colony_home"
        or orderKind == tostring(Const.ORDER_COLONY_HOME or "colony_home")
        or orderKind == "base_duty"
        or (carrierRecord.homeZoneId ~= nil and tostring(carrierRecord.homeZoneId) ~= "")
        or (carrierRecord.colonyId ~= nil and tostring(carrierRecord.colonyId) ~= "")
    then
        return "base_return"
    end
    return "hold"
end

local function readTrait(record, name, defaultValue)
    if type(record) ~= "table" then return defaultValue end
    local personality = record.personality
    if type(personality) == "table" and personality[name] ~= nil then
        return clamp(personality[name], 0, 1)
    end
    local traits = record.traits
    if type(traits) == "table" and traits[name] ~= nil then
        return clamp(traits[name], 0, 1)
    end
    return defaultValue
end

local function readEmotion(record, name, defaultValue)
    if type(record) ~= "table" then return defaultValue end
    local emotions = record.emotions
        or (record.runtime and record.runtime.emotions)
        or (record.needs)
    if type(emotions) == "table" and emotions[name] ~= nil then
        local val = tonumber(emotions[name]) or defaultValue
        if val > 1 then val = val / 100 end
        return clamp(val, 0, 1)
    end
    return defaultValue
end

local function readRelationshipApproval(carrierRecord, targetRecord)
    if not carrierRecord or not targetRecord then return 0 end
    local targetKey = "npc:" .. tostring(targetRecord.id)
    local rel = nil
    if PNC.Relationships and type(PNC.Relationships.Get) == "function" then
        rel = PNC.Relationships.Get(carrierRecord.id, targetKey)
            or PNC.Relationships.Get(carrierRecord.id, tostring(targetRecord.id))
    end
    if not rel and carrierRecord.social
        and type(carrierRecord.social.relationships) == "table"
    then
        rel = carrierRecord.social.relationships[targetKey]
            or carrierRecord.social.relationships[tostring(targetRecord.id)]
    end
    if type(rel) == "table" then
        return clamp((tonumber(rel.approval) or 0) / 100, -1, 1)
    end
    return 0
end

---Evaluates whether an autonomous AI ally is willing to stop and rescue a
---downed teammate during flee/retreat. Returns (willing, score).
function Policy.EvaluateRescueWillingness(carrierRecord, targetRecord, threatContext)
    threatContext = type(threatContext) == "table" and threatContext or {}
    local bravery = readTrait(carrierRecord, "bravery", 0.5)
    local loyalty = readTrait(carrierRecord, "loyalty", 0.5)
    local compassion = readTrait(carrierRecord, "compassion", 0.5)
    local approval = readRelationshipApproval(carrierRecord, targetRecord)
    local panic = tonumber(threatContext.panic)
        or readEmotion(carrierRecord, "panic", 0.2)
    local stress = tonumber(threatContext.stress)
        or readEmotion(carrierRecord, "stress", 0.2)
    local threatCount = math.max(0, tonumber(threatContext.threatCount) or 0)
    local nearestDist = tonumber(threatContext.nearestThreatDist) or 12

    local proximityPressure = 0
    if nearestDist < 8 then
        proximityPressure = clamp((8 - nearestDist) / 8, 0, 1) * 0.45
    end
    local crowdPressure = clamp(threatCount / 10, 0, 1) * 0.35
    local resolve = (bravery * 0.40)
        + (loyalty * 0.30)
        + (compassion * 0.20)
        + (approval * 0.25)
    local fear = (panic * 0.45) + (stress * 0.20)
        + proximityPressure + crowdPressure
    local score = resolve - fear
    local threshold = tonumber(threatContext.threshold) or 0.05
    return score >= threshold, score
end

---Evaluates whether an unforced (`forced == false`) AI carrier breaks resolve
---under heavy threat pressure/panic and performs a cowardice drop.
---Never call for `forced == true` carries (enforced in Runtime as well).
function Policy.ShouldCowardiceAbandon(carrierRecord, targetRecord, threatContext)
    threatContext = type(threatContext) == "table" and threatContext or {}
    local bravery = readTrait(carrierRecord, "bravery", 0.5)
    local loyalty = readTrait(carrierRecord, "loyalty", 0.5)
    local approval = readRelationshipApproval(carrierRecord, targetRecord)
    local panic = tonumber(threatContext.panic)
        or readEmotion(carrierRecord, "panic", 0.2)
    local stress = tonumber(threatContext.stress)
        or readEmotion(carrierRecord, "stress", 0.2)
    local threatCount = math.max(0, tonumber(threatContext.threatCount) or 0)
    local nearestDist = tonumber(threatContext.nearestThreatDist) or 12

    local immediateDanger = 0
    if nearestDist < 6 then
        immediateDanger = clamp((6 - nearestDist) / 6, 0, 1) * 0.55
    end
    local swarmDanger = clamp(threatCount / 8, 0, 1) * 0.35
    local resolve = (bravery * 0.45)
        + (loyalty * 0.35)
        + (approval * 0.20)
    local pressure = (panic * 0.50) + (stress * 0.20)
        + immediateDanger + swarmDanger
    local margin = pressure - resolve
    local breakThreshold = tonumber(threatContext.breakThreshold) or 0.35
    return margin >= breakThreshold, margin
end

return Policy
