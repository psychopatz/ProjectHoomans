-- Leader/companion need inspection, moodle classification, and listener discovery.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Inspect = {}

local INTENSITY_RANK = {
    light = 1,
    medium = 2,
    critical = 3,
}
Inspect.INTENSITY_RANK = INTENSITY_RANK

local function safeCall(obj, methodName, ...)
    local fn = obj and obj[methodName]
    if type(fn) ~= "function" then return nil end
    local ok, val = pcall(fn, obj, ...)
    if ok then return val end
    return nil
end
Inspect.safeCall = safeCall

local function playerEntityKey(player)
    if not player then return nil end
    if PNC and PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
        local k = PNC.PlayerCharacters.GetEntityKey(player)
        if k and tostring(k) ~= "" then return tostring(k) end
    end
    local oid = safeCall(player, "getOnlineID")
    if oid ~= nil and tonumber(oid) and tonumber(oid) >= 0 then
        return "player:" .. tostring(oid)
    end
    local uname = safeCall(player, "getUsername")
    return (uname and tostring(uname) ~= "") and ("player:" .. tostring(uname)) or "player:local"
end
Inspect.playerEntityKey = playerEntityKey

local function playerDisplayName(player)
    if not player then return "boss" end
    local desc = safeCall(player, "getDescriptor")
    local fore = desc and safeCall(desc, "getForename")
    if fore and tostring(fore) ~= "" then return tostring(fore) end
    local disp = safeCall(player, "getDisplayName")
    if disp and tostring(disp) ~= "" then return tostring(disp) end
    local uname = safeCall(player, "getUsername")
    if uname and tostring(uname) ~= "" then return tostring(uname) end
    return "boss"
end
Inspect.playerDisplayName = playerDisplayName

local function isCalmNPC(rec, now)
    if type(rec) ~= "table" or rec.id == nil or rec.alive == false then return false end
    local live = tostring(PNC and PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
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
Inspect.isCalmNPC = isCalmNPC

local function distanceSq(ax, ay, bx, by)
    local dx = (tonumber(ax) or 0) - (tonumber(bx) or 0)
    local dy = (tonumber(ay) or 0) - (tonumber(by) or 0)
    return dx * dx + dy * dy
end
Inspect.distanceSq = distanceSq

function Inspect.ResolveLeaderForCompanion(record)
    if type(record) ~= "table" or record.id == nil then return nil end
    local common = PNC and PNC.BehaviorCommon
    local orderKind = tostring(record.orderSpec and record.orderSpec.kind or "")
    local isFollowingOwner = (orderKind == tostring(PNC and PNC.Const and PNC.Const.ORDER_FOLLOW or "follow"))
        or (record.runtime and record.runtime.followOrderActive == true)
    if isFollowingOwner and common and type(common.GetOwner) == "function" then
        local owner = common.GetOwner(record)
        if owner and safeCall(owner, "isDead") ~= true then
            return {
                kind = "player",
                actor = owner,
                key = playerEntityKey(owner),
                id = playerEntityKey(owner),
                name = playerDisplayName(owner),
                x = safeCall(owner, "getX") or 0,
                y = safeCall(owner, "getY") or 0,
                z = safeCall(owner, "getZ") or 0,
            }
        end
    end
    local leaderId = record.leaderId or record.groupLeaderId
    if not leaderId and record.groupId and PNC and PNC.AbstractGroups
        and type(PNC.AbstractGroups.Get) == "function"
    then
        local grp = PNC.AbstractGroups.Get(record.groupId)
        leaderId = grp and grp.leaderId or nil
    end
    if leaderId and tostring(leaderId) ~= tostring(record.id) then
        local reg = PNC and PNC.Registry
        local leader = reg and type(reg.Get) == "function" and reg.Get(leaderId) or nil
        if type(leader) == "table" and leader.alive ~= false then
            return {
                kind = "npc",
                actor = leader,
                key = "npc:" .. tostring(leader.id),
                id = tostring(leader.id),
                name = tostring(leader.name or leader.fullName or "boss"),
                x = tonumber(leader.x) or 0,
                y = tonumber(leader.y) or 0,
                z = tonumber(leader.z) or 0,
            }
        end
    end
    return nil
end

local function readPlayerMoodleLevel(player, fieldName)
    local moodles = safeCall(player, "getMoodles")
    if not moodles then return 0 end
    local mType = type(MoodleType) == "table" and MoodleType[fieldName] or nil
    if mType ~= nil then
        local lvl = safeCall(moodles, "getMoodleLevel", mType)
        if tonumber(lvl) then return tonumber(lvl) end
    end
    local lvl = safeCall(moodles, "getMoodleLevel", fieldName)
    return tonumber(lvl) or 0
end
Inspect.readPlayerMoodleLevel = readPlayerMoodleLevel

local function readNPCNeed(record, key)
    if type(record) ~= "table" then return 0 end
    if PNC and PNC.IndividualNeeds and type(PNC.IndividualNeeds.Get) == "function" then
        local v = tonumber(PNC.IndividualNeeds.Get(record, key))
        if v ~= nil then return v end
    end
    local needs = type(record.needs) == "table" and record.needs or nil
    if needs and tonumber(needs[key]) ~= nil then
        return tonumber(needs[key])
    end
    local cond = type(record.conditionStats) == "table" and record.conditionStats or nil
    return cond and tonumber(cond[key]) or 0
end
Inspect.readNPCNeed = readNPCNeed

local function readNPCAilmentSeverity(record, ailmentId)
    if type(record) ~= "table" then return 0 end
    local wb = PNC and PNC.NPCWounds and PNC.NPCWounds.WholeBody or nil
    if wb and type(wb.GetSeverity) == "function" then
        local ok, v = pcall(wb.GetSeverity, record, ailmentId)
        if ok and tonumber(v) ~= nil then return tonumber(v) end
    end
    local ailments = record.health and record.health.body and record.health.body.wholeBodyAilments
        or (record.bodyHealth and record.bodyHealth.wholeBodyAilments)
        or nil
    if type(ailments) ~= "table" then return 0 end
    local entry = ailments[ailmentId]
    if type(entry) == "table" then
        return tonumber(entry.severity) or (entry.active == true and 1 or 0)
    end
    return tonumber(entry) or 0
end
Inspect.readNPCAilmentSeverity = readNPCAilmentSeverity

local function intensityFromPlayerMoodle(level)
    level = tonumber(level) or 0
    if level >= 4 then return "critical" end
    if level >= 3 then return "medium" end
    if level >= 2 then return "light" end
    return nil
end

local function ClassifyNeedIntensity(needKind, value, ailmentSeverity)
    local v = tonumber(value) or 0
    local a = tonumber(ailmentSeverity) or 0
    if needKind == "eat" or needKind == "hunger" then
        if v >= 0.70 or a >= 0.01 then return "critical" end
        if v >= 0.45 then return "medium" end
        if v >= 0.25 then return "light" end
        return nil
    elseif needKind == "drink" or needKind == "thirst" then
        if v >= 0.84 or a >= 0.01 then return "critical" end
        if v >= 0.55 then return "medium" end
        if v >= 0.25 then return "light" end
        return nil
    elseif needKind == "sleep" then
        if v >= 0.85 then return "critical" end
        if v >= 0.72 then return "medium" end
        return nil
    elseif needKind == "sit" or needKind == "fatigue" then
        if v >= 0.85 then return "critical" end
        if v >= 0.60 then return "medium" end
        if v >= 0.45 then return "light" end
        return nil
    elseif needKind == "cold" then
        local c = math.max(v, a)
        if c >= 0.70 then return "critical" end
        if c >= 0.35 then return "medium" end
        if c >= 0.15 then return "light" end
        return nil
    elseif needKind == "drop_load" or needKind == "encumbrance" then
        if v >= 0.90 then return "critical" end
        if v >= 0.75 then return "medium" end
        if v >= 0.60 then return "light" end
        return nil
    elseif needKind == "rest" or needKind == "pain" or needKind == "sickness" then
        local p = math.max(v, a)
        if p >= 0.70 then return "critical" end
        if p >= 0.40 then return "medium" end
        if p >= 0.20 then return "light" end
        return nil
    elseif needKind == "bleed" or needKind == "bleeding" then
        local b = math.max(v, a)
        if b >= 0.65 then return "critical" end
        if b >= 0.30 then return "medium" end
        if b >= 0.05 then return "light" end
        return nil
    elseif needKind == "knox" then
        local k = math.max(v, a)
        if k >= 0.85 then return "critical" end
        if k >= 0.45 then return "medium" end
        if k >= 0.20 then return "light" end
        return nil
    end
    return nil
end
Inspect.ClassifyNeedIntensity = ClassifyNeedIntensity

local function readNPCKnoxStage(record)
    if type(record) ~= "table" then return nil, 0 end
    local body = record.health and record.health.body or record.bodyHealth or nil
    local inf = type(body) == "table" and type(body.infection) == "table" and body.infection or nil
    local knoxFever = readNPCAilmentSeverity(record, "knox_fever")
    if inf and inf.active == true then
        local stage = string.lower(tostring(inf.stage or ""))
        local prog = tonumber(inf.progress) or 0
        if stage == "terminal" or prog >= 0.85 or knoxFever >= 0.75 then
            return "critical", math.max(prog, knoxFever, 0.90)
        elseif stage == "fever" or stage == "nauseous" or prog >= 0.45 or knoxFever >= 0.30 then
            return "medium", math.max(prog, knoxFever, 0.55)
        elseif stage == "queasy" or prog >= 0.20 or knoxFever >= 0.05 then
            return "light", math.max(prog, knoxFever, 0.25)
        end
    elseif knoxFever >= 0.05 then
        local tier = knoxFever >= 0.75 and "critical" or (knoxFever >= 0.30 and "medium" or "light")
        return tier, knoxFever
    end
    return nil, 0
end
Inspect.readNPCKnoxStage = readNPCKnoxStage

function Inspect.InspectLeaderMoodles(leader)
    if type(leader) ~= "table" or not leader.actor then return nil end
    local best = nil
    local function consider(need, moodle, severity, intensity)
        if severity <= 0 or not intensity then return end
        if not best or severity > best.severity then
            best = { need = need, moodle = moodle, severity = severity, intensity = intensity }
        end
    end
    if leader.kind == "player" then
        local p = leader.actor
        local endur = readPlayerMoodleLevel(p, "ENDURANCE")
        if endur >= 2 then consider("sit", "exhausted", endur + 0.5, intensityFromPlayerMoodle(endur)) end
        local tired = readPlayerMoodleLevel(p, "TIRED")
        if tired >= 2 then consider("sleep", "tired", tired + 0.3, intensityFromPlayerMoodle(tired)) end
        local hungry = readPlayerMoodleLevel(p, "HUNGRY")
        if hungry >= 2 then consider("eat", "hungry", hungry, intensityFromPlayerMoodle(hungry)) end
        local thirst = readPlayerMoodleLevel(p, "THIRST")
        if thirst >= 2 then consider("drink", "thirsty", thirst + 0.2, intensityFromPlayerMoodle(thirst)) end
        local heavy = readPlayerMoodleLevel(p, "HEAVY_LOAD")
        if heavy >= 2 then consider("drop_load", "overencumbered", heavy - 0.2, intensityFromPlayerMoodle(heavy)) end
        local pain = readPlayerMoodleLevel(p, "PAIN")
        local sick = readPlayerMoodleLevel(p, "SICK")
        if pain >= 2 or sick >= 2 then
            local peak = math.max(pain, sick)
            consider("rest", pain >= sick and "in_pain" or "sick", peak + 0.1, intensityFromPlayerMoodle(peak))
        end
        return best
    end
    local fatigue = readNPCNeed(leader.actor, "fatigue")
    local hunger = readNPCNeed(leader.actor, "hunger")
    local thirst = readNPCNeed(leader.actor, "thirst")
    local starv = readNPCAilmentSeverity(leader.actor, "starvation")
    local dehyd = readNPCAilmentSeverity(leader.actor, "dehydration")
    local cold = readNPCAilmentSeverity(leader.actor, "cold")
    local sleepTier = ClassifyNeedIntensity("sleep", fatigue)
    if sleepTier then
        consider("sleep", "tired", (INTENSITY_RANK[sleepTier] or 2) + fatigue, sleepTier)
    else
        local sitTier = ClassifyNeedIntensity("sit", fatigue)
        if sitTier then
            consider("sit", "exhausted", (INTENSITY_RANK[sitTier] or 1) + fatigue, sitTier)
        end
    end
    local thirstTier = ClassifyNeedIntensity("drink", thirst, dehyd)
    if thirstTier then
        consider("drink", "thirsty", (INTENSITY_RANK[thirstTier] or 1) + thirst + 0.2, thirstTier)
    end
    local hungerTier = ClassifyNeedIntensity("eat", hunger, starv)
    if hungerTier then
        consider("eat", "hungry", (INTENSITY_RANK[hungerTier] or 1) + hunger + 0.1, hungerTier)
    end
    local coldTier = ClassifyNeedIntensity("cold", 0, cold)
    if coldTier then
        consider("cold", "cold", (INTENSITY_RANK[coldTier] or 1) + cold, coldTier)
    end
    return best
end

function Inspect.inspectSelfNeed(record)
    if type(record) ~= "table" then return nil end
    local fatigue = readNPCNeed(record, "fatigue")
    local hunger = readNPCNeed(record, "hunger")
    local thirst = readNPCNeed(record, "thirst")
    local starv = readNPCAilmentSeverity(record, "starvation")
    local dehyd = readNPCAilmentSeverity(record, "dehydration")
    local cold = readNPCAilmentSeverity(record, "cold")
    local knoxTier, knoxProg = readNPCKnoxStage(record)
    local cond = type(record.conditionStats) == "table" and record.conditionStats or {}
    local health = type(record.health) == "table" and record.health or {}
    local bleedRate = tonumber(health.bleedingRate) or (health.bleeding == true and 0.5 or 0)
    local painVal = math.max(tonumber(cond.pain) or 0, tonumber(health.pain) or 0, tonumber(cond.sickness) or 0)
    local encVal = tonumber(cond.encumbrance) or tonumber(record.encumbranceRatio)
        or (cond.overencumbered == true and 0.80 or 0)

    local best = nil
    local function consider(need, needType, severity, intensity)
        if not intensity then return end
        if not best or severity > best.severity then
            best = { need = need, needType = needType, severity = severity, intensity = intensity }
        end
    end
    if knoxTier then
        consider("knox", "knox", (INTENSITY_RANK[knoxTier] or 1) * 1.35 + knoxProg, knoxTier)
    end
    local bleedTier = ClassifyNeedIntensity("bleed", bleedRate)
    if bleedTier then
        consider("bleed", "bleed", (INTENSITY_RANK[bleedTier] or 1) * 1.25 + bleedRate, bleedTier)
    end
    local sleepTier = ClassifyNeedIntensity("sleep", fatigue)
    if sleepTier then
        consider("sleep", "fatigue", (INTENSITY_RANK[sleepTier] or 2) * 1.1 + fatigue, sleepTier)
    else
        local sitTier = ClassifyNeedIntensity("sit", fatigue)
        if sitTier then
            consider("sit", "fatigue", (INTENSITY_RANK[sitTier] or 1) * 1.0 + fatigue, sitTier)
        end
    end
    local thirstTier = ClassifyNeedIntensity("drink", thirst, dehyd)
    if thirstTier then
        consider("drink", "thirst", (INTENSITY_RANK[thirstTier] or 1) * 1.15 + math.max(thirst, dehyd), thirstTier)
    end
    local hungerTier = ClassifyNeedIntensity("eat", hunger, starv)
    if hungerTier then
        consider("eat", "hunger", (INTENSITY_RANK[hungerTier] or 1) * 1.12 + math.max(hunger, starv), hungerTier)
    end
    local coldTier = ClassifyNeedIntensity("cold", 0, cold)
    if coldTier then
        consider("cold", "cold", (INTENSITY_RANK[coldTier] or 1) * 1.08 + cold, coldTier)
    end
    local restTier = ClassifyNeedIntensity("rest", painVal)
    if restTier then
        consider("rest", "pain", (INTENSITY_RANK[restTier] or 1) * 1.05 + painVal, restTier)
    end
    local encTier = ClassifyNeedIntensity("drop_load", encVal)
    if encTier then
        consider("drop_load", "encumbrance", (INTENSITY_RANK[encTier] or 1) * 0.95 + encVal, encTier)
    end
    return best
end

function Inspect.findNearbyListener(rec)
    local best = nil
    local bestDistSq = (12 * 12) + 1
    local rz = tonumber(rec.z) or 0
    local function considerPlayer(p)
        if not p or safeCall(p, "isDead") == true then return end
        local pz = tonumber(safeCall(p, "getZ")) or 0
        if math.abs(rz - pz) >= 1 then return end
        local px = tonumber(safeCall(p, "getX")) or 0
        local py = tonumber(safeCall(p, "getY")) or 0
        local dSq = distanceSq(rec.x, rec.y, px, py)
        if dSq <= (12 * 12) and dSq < bestDistSq then
            bestDistSq = dSq
            best = {
                kind = "player",
                actor = p,
                key = playerEntityKey(p),
                name = playerDisplayName(p),
            }
        end
    end
    if type(getOnlinePlayers) == "function" then
        local ok, players = pcall(getOnlinePlayers)
        if ok and players and type(players.size) == "function" then
            local n = tonumber(players:size()) or 0
            for i = 0, n - 1 do
                considerPlayer(players:get(i))
            end
        end
    end
    if not best and type(getSpecificPlayer) == "function" then
        local ok, p = pcall(getSpecificPlayer, 0)
        if ok and p then considerPlayer(p) end
    end
    if not best and PNC and PNC.BehaviorCommon and type(PNC.BehaviorCommon.GetOwner) == "function" then
        local owner = PNC.BehaviorCommon.GetOwner(rec)
        if owner then considerPlayer(owner) end
    end
    return best
end

local function isSameTeam(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.factionId ~= nil and b.factionId ~= nil and tostring(a.factionId) == tostring(b.factionId) then
        return true
    end
    if a.groupId ~= nil and b.groupId ~= nil and tostring(a.groupId) == tostring(b.groupId) then
        return true
    end
    if a.settlementId ~= nil and b.settlementId ~= nil and tostring(a.settlementId) == tostring(b.settlementId) then
        return true
    end
    if a.recruited == true and b.recruited == true then
        return true
    end
    return false
end

local function isHostilePair(a, b)
    if type(b) ~= "table" then return false end
    local role = string.lower(tostring(b.role or b.archetype or ""))
    if role == "bandit" or role == "raider" or role == "hostile" then
        return not isSameTeam(a, b)
    end
    return false
end

function Inspect.findNearbyReassurancePartners(rec, now)
    local sp = PNC and PNC.SpatialIndex
    if not sp or type(sp.QueryNPCs) ~= "function" then return nil, nil end
    local rx, ry, rz = tonumber(rec.x), tonumber(rec.y), tonumber(rec.z) or 0
    if not rx or not ry then return nil, nil end
    local near = sp.QueryNPCs(rx, ry, 12) or {}
    local primary, primaryScore = nil, -1
    local secondary, secondaryScore = nil, -1
    for i = 1, #near do
        local other = near[i]
        if type(other) == "table" and other.id ~= nil and tostring(other.id) ~= tostring(rec.id)
            and isCalmNPC(other, now) and not isHostilePair(rec, other)
            and math.abs((tonumber(other.z) or 0) - rz) < 1
        then
            local dSq = distanceSq(rx, ry, other.x, other.y)
            if dSq <= (12 * 12) then
                local score = (isSameTeam(rec, other) and 1000 or 100) - dSq
                if score > primaryScore then
                    secondary, secondaryScore = primary, primaryScore
                    primary, primaryScore = other, score
                elseif score > secondaryScore then
                    secondary, secondaryScore = other, score
                end
            end
        end
    end
    return primary, secondary
end

return Inspect
