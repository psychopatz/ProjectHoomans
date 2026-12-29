-- Actor predicates, wariness scoring, rumors, and relationship effects for StrangerEncounters.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Scoring = {}

Scoring.STANDOFF_FRONTIER = {
    { id = "standoff_comply",   speechAct = "ACCEPT",  decision = "accept",  stance = "stance_positive", priority = 14 },
    { id = "standoff_cautious", speechAct = "CLARIFY", decision = "clarify", stance = "stance_neutral",  priority = 12 },
    { id = "standoff_defiant",  speechAct = "REFUSE",  decision = "refuse",  stance = "stance_negative", priority = 10 },
}

Scoring.TERRITORY_FRONTIER = {
    { id = "territory_peaceful", speechAct = "ACCEPT",  decision = "accept",  stance = "stance_positive", priority = 14 },
    { id = "territory_passing",  speechAct = "CLARIFY", decision = "clarify", stance = "stance_neutral",  priority = 12 },
    { id = "territory_defiant",  speechAct = "REFUSE",  decision = "refuse",  stance = "stance_negative", priority = 10 },
}

Scoring.AID_FRONTIER = {
    { id = "aid_help",   speechAct = "ACCEPT",  decision = "accept",  stance = "stance_positive", priority = 14 },
    { id = "aid_none",   speechAct = "CLARIFY", decision = "clarify", stance = "stance_neutral",  priority = 12 },
    { id = "aid_refuse", speechAct = "REFUSE",  decision = "refuse",  stance = "stance_negative", priority = 10 },
}

local function clamp(val, lo, hi)
    if val < lo then return lo end
    if val > hi then return hi end
    return val
end
Scoring.clamp = clamp

local function pairKey(idA, idB)
    local a, b = tostring(idA or ""), tostring(idB or "")
    if a < b then return a .. "|" .. b end
    return b .. "|" .. a
end
Scoring.pairKey = pairKey

function Scoring.isHostilePair(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local h = PNC and PNC.Hostility
    if h and type(h.IsHostile) == "function" then
        local ok, res = pcall(h.IsHostile, a, b)
        if ok and res == true then return true end
    end
    local ma = string.lower(tostring(a.hostility and a.hostility.mode or ""))
    local mb = string.lower(tostring(b.hostility and b.hostility.mode or ""))
    return ma == "hostile" or mb == "hostile"
end

function Scoring.sameFactionOrGroup(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.groupId ~= nil and b.groupId ~= nil and tostring(a.groupId) ~= "" and a.groupId == b.groupId then
        return true
    end
    local fa = (a.affiliation and a.affiliation.factionID) or a.factionID
    local fb = (b.affiliation and b.affiliation.factionID) or b.factionID
    if fa ~= nil and fb ~= nil and tostring(fa) ~= "" and fa == fb then
        return true
    end
    if a.colonyOwned == true and b.colonyOwned == true then return true end
    return false
end

function Scoring.firstNameOf(rec)
    local raw = type(rec) == "table" and (rec.name or rec.fullName or rec.displayName) or nil
    if not raw then return "stranger" end
    local s = string.gsub(tostring(raw), "^%s+", "")
    return string.match(s, "^([^%s]+)") or "stranger"
end

local function hasTrait(rec, traitId)
    local target = string.lower(tostring(traitId or ""))
    if target == "" or type(rec) ~= "table" then return false end
    if PNC and PNC.NPCTraitContext and type(PNC.NPCTraitContext.HasTrait) == "function" then
        local ok, res = pcall(PNC.NPCTraitContext.HasTrait, rec, traitId)
        if ok and res == true then return true end
    end
    local traits = rec.traits
    if type(traits) ~= "table" then return false end
    if traits[traitId] == true or traits[target] == true then return true end
    for i = 1, #traits do
        if string.lower(tostring(traits[i] or "")) == target then return true end
    end
    return false
end
Scoring.hasTrait = hasTrait

local function resolvePersonality(rec)
    local pers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if not pers then
        local okP, modP = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
        if okP and type(modP) == "table" then pers = modP end
    end
    if pers and type(pers.Resolve) == "function" then
        return pers.Resolve(rec)
    end
    return nil
end

local function socialStyleOf(rec)
    if type(rec) ~= "table" then return "neutral" end
    local s = string.lower(tostring(rec.socialStyle or (rec.personality and rec.personality.socialStyle) or ""))
    if s ~= "" then return s end
    local prof = resolvePersonality(rec)
    if type(prof) == "table" then
        if prof.socialStyle == "guarded" or prof.socialStyle == "terse" then return "guarded" end
        if prof.socialStyle == "warm" or prof.warmth == "warm" then return "warm" end
        local soc = tonumber(prof.axes and prof.axes.sociability) or 50
        if soc <= 38 then return "guarded" end
        if soc >= 64 then return "warm" end
    end
    return "neutral"
end
Scoring.socialStyleOf = socialStyleOf

local function isGuardedStyle(style)
    return style == "hostile" or style == "guarded" or style == "withdrawn"
end
Scoring.isGuardedStyle = isGuardedStyle

local function isWarmStyle(style)
    return style == "warm" or style == "friendly" or style == "protective"
end
Scoring.isWarmStyle = isWarmStyle

function Scoring.liveBodyFor(rec)
    if type(rec) ~= "table" then return nil end
    if rec.zombie ~= nil then return rec.zombie end
    if rec.body ~= nil then return rec.body end
    local reg = PNC and PNC.Registry
    if reg and type(reg.GetLiveZombie) == "function" and rec.id ~= nil then
        return reg.GetLiveZombie(rec.id)
    end
    return nil
end

function Scoring.findFirearmFor(rec)
    local suicide = PNC and PNC.BehaviorSuicide
    if suicide and type(suicide.FindFirearm) == "function" then
        return suicide.FindFirearm(rec)
    end
    return nil
end

function Scoring.isCampedOrHome(rec)
    if type(rec) ~= "table" then return false end
    local job = string.lower(tostring(rec.activeJob or rec.activeBehavior or ""))
    if job == "atcamp" or job == "athome" or job == "camp" then return true end
    local orderKind = string.lower(tostring(rec.orderSpec and rec.orderSpec.kind or ""))
    return orderKind == "camp" or orderKind == "guard"
end

function Scoring.isMourningActor(rec)
    if type(rec) ~= "table" then return false end
    local job = tostring(rec.activeJob or "")
    if job == "SuicideWitness" then return true end
    return rec.runtime and rec.runtime.suicideWitness ~= nil or false
end

function Scoring.detectStrangerNeed(rec)
    if type(rec) ~= "table" then return nil, nil end
    local h = rec.health
    if type(h) == "table" and tonumber(h.current) and tonumber(h.max) and tonumber(h.max) > 0 then
        if (tonumber(h.current) / tonumber(h.max)) < 0.65 then
            return "a bandage", "bandage"
        end
    end
    local thirst = nil
    local hunger = nil
    if PNC and PNC.IndividualNeeds and type(PNC.IndividualNeeds.Get) == "function" then
        thirst = tonumber(PNC.IndividualNeeds.Get(rec, "thirst"))
        hunger = tonumber(PNC.IndividualNeeds.Get(rec, "hunger"))
    elseif PNC and PNC.WorldHourNeeds and type(PNC.WorldHourNeeds.GetPseudoNeed) == "function" then
        thirst = tonumber(PNC.WorldHourNeeds.GetPseudoNeed(rec, "thirst"))
        hunger = tonumber(PNC.WorldHourNeeds.GetPseudoNeed(rec, "hunger"))
    end
    local needs = type(rec.needs) == "table" and rec.needs or nil
    if thirst == nil and needs then thirst = tonumber(needs.thirst) end
    if hunger == nil and needs then hunger = tonumber(needs.hunger) end
    if (thirst or 0) >= 0.70 then return "some water", "thirst" end
    if (hunger or 0) >= 0.70 then return "some food", "hunger" end
    return nil, nil
end

local function actorTargetKey(actor)
    if type(actor) ~= "table" then return nil end
    if actor.isPlayer == true or actor.kind == "player" or actor.player ~= nil then
        return tostring(actor.key or "player:local")
    end
    return actor.id ~= nil and ("npc:" .. tostring(actor.id)) or nil
end
Scoring.actorTargetKey = actorTargetKey

local function isPlayerActor(actor)
    return type(actor) == "table" and (actor.isPlayer == true or actor.kind == "player" or actor.player ~= nil)
end
Scoring.isPlayerActor = isPlayerActor

local function isActorArmed(actor)
    if isPlayerActor(actor) then
        local p = actor.player
        if p and type(p.getPrimaryHandItem) == "function" then
            local ok, item = pcall(p.getPrimaryHandItem, p)
            if ok and item and type(item.isRanged) == "function" then
                local okR, r = pcall(item.isRanged, item)
                if okR and r == true then return true end
            end
        end
        return actor.armed == true
    end
    local stance = PNC and PNC.CombatStance
    return stance and type(stance.IsArmed) == "function" and stance.IsArmed(actor) == true
end
Scoring.isActorArmed = isActorArmed

function Scoring.ComputeEncounterWariness(actorA, actorB, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local score = 0.35
    local styleA = socialStyleOf(actorA)

    if isGuardedStyle(styleA) then
        score = score + 0.25
    elseif isWarmStyle(styleA) then
        score = score - 0.18
    end

    local profA = resolvePersonality(actorA)
    local axesA = type(profA) == "table" and type(profA.axes) == "table" and profA.axes or nil
    if axesA then
        local bravery = tonumber(axesA.bravery) or 50
        if bravery <= 42 then
            score = score + 0.15
        elseif bravery >= 62 then
            score = score - 0.08
        end
        local forgiveness = tonumber(axesA.forgiveness) or 50
        local compassion = tonumber(axesA.compassion) or 50
        local trustEst = (forgiveness + compassion) / 200.0
        if trustEst < 0.40 then
            score = score + 0.10
        elseif trustEst >= 0.65 then
            score = score - 0.10
        end
    else
        local pA = type(actorA) == "table" and type(actorA.personality) == "table" and actorA.personality or nil
        if pA then
            local trust = tonumber(pA.trust or pA.altruism) or 0.5
            if trust > 1 then trust = trust / 100.0 end
            if trust < 0.40 then
                score = score + 0.10
            elseif trust >= 0.65 then
                score = score - 0.10
            end
        end
    end

    local sizeA = math.max(1, tonumber(ctx.groupSizeA) or 1)
    local sizeB = math.max(1, tonumber(ctx.groupSizeB) or 1)
    if sizeB > sizeA then
        score = score + 0.12 * math.min(3, sizeB - sizeA)
    elseif sizeA > sizeB then
        if isGuardedStyle(styleA) then
            score = score + 0.08
        elseif isWarmStyle(styleA) then
            score = score - 0.10
        end
    end

    if isActorArmed(actorB) then
        score = score + 0.18
    end
    if ctx.hasFirearmA == true then
        score = score + 0.06
    end

    local bBody = type(actorB) == "table" and (actorB.health and actorB.health.body or actorB.bodyHealth) or nil
    local bInf = type(bBody) == "table" and type(bBody.infection) == "table" and bBody.infection or nil
    if bInf and bInf.active == true and (tonumber(bInf.progress) or 0) >= 0.45 then
        score = score + 0.30
    end

    return clamp(score, 0.0, 1.0)
end

function Scoring.buildGroundedRumor(now)
    local BC = PNC and PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    local util = BC and type(BC.GetWorldUtilities) == "function" and BC.GetWorldUtilities(now) or nil
    if util then
        if util.powerOn == false and util.waterOn == false then
            return "both power and water are out across the grid - stock up while you can"
        elseif util.powerOn == false then
            return "the power grid's dead in this area - don't get caught indoors without a light"
        elseif util.waterOn == false then
            return "water's shut off around here - keep your bottles topped off"
        end
    end
    local weather = BC and type(BC.GetWorldWeather) == "function" and BC.GetWorldWeather(now) or nil
    if weather then
        if weather.isRaining == true then
            return "this rain's covering up footsteps - deadheads sneak right up on you"
        elseif weather.isNight == true then
            return "visibility's awful tonight - stick to clear sightlines"
        end
    end
    return nil
end

function Scoring.applyEncounterRelationship(a, b, famDelta, appDelta, resDelta, memType, now)
    local relSvc = PNC and PNC.Relationships
    if not relSvc or type(relSvc.ApplyConversationEffect) ~= "function" then return false end
    local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
        and PNC.Core.NowWorldAgeHours() or 0
    local spec = {
        familiarityDelta = famDelta,
        approvalDelta = appDelta,
        respectDelta = resDelta,
        memoryType = memType,
        worldHours = worldHours,
        at = now,
    }
    local keyB = actorTargetKey(b)
    if type(a) == "table" and a.id ~= nil and not isPlayerActor(a) and keyB then
        pcall(relSvc.ApplyConversationEffect, tostring(a.id), keyB, spec)
    end
    local keyA = actorTargetKey(a)
    if type(b) == "table" and b.id ~= nil and not isPlayerActor(b) and keyA then
        pcall(relSvc.ApplyConversationEffect, tostring(b.id), keyA, spec)
    end
    return true
end

return Scoring
