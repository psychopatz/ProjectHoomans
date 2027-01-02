-- ProjectHoomans server bridge to PsychopatzCore.ActorDeparture.
-- Registers proximity-safe PNC_SemanticSpeechTransport bark emitter (priority 90),
-- delegates ph.ambient_visit (50) and ph.settlement_visit (40) registration to
-- PNC_ActorDepartureBridge_Providers, and owns TryStormOutVisitor for non-trader
-- Strike-3 / fedUp / approval <= -20 walkaways plus player-base perimeter ejection.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 265 LOC).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"
local ProvidersSlice = require "PNC/World/PNC_ActorDepartureBridge_Providers"

PNC = PNC or {}
PNC.ActorDepartureBridge = PNC.ActorDepartureBridge or {}
local Bridge = PNC.ActorDepartureBridge

local function finite(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback or 0 end
    return n
end

local function worldAgeHours(at)
    local n = tonumber(at)
    if n ~= nil and n == n and n ~= math.huge and n ~= -math.huge then return math.max(0, n) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return math.max(0, finite(sig.GetWorldAgeHours(), 0))
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return math.max(0, finite(gt:getWorldAgeHours(), 0))
    end
    return 0
end

local function getRecord(actorID)
    local id = tostring(actorID or "")
    if id == "" then return nil end
    local reg = PNC and PNC.Registry or nil
    if not reg or type(reg.Get) ~= "function" then return nil end
    local rec = reg.Get(id)
    if type(rec) ~= "table" or rec.alive == false then return nil end
    return rec
end

local function isColonistOrResident(rec)
    if type(rec) ~= "table" then return false end
    return rec.recruited == true
        or rec.colonyOwned == true
        or rec.ownerUsername ~= nil
        or rec.ownerOnlineID ~= nil
end

local function isPlayerOwnedFaction(faction)
    if type(faction) ~= "table" then return false end
    if faction.ownerPlayerKey ~= nil and tostring(faction.ownerPlayerKey) ~= "" then
        return true
    end
    for _, present in pairs(faction.playerMemberKeys or {}) do
        if present == true then return true end
    end
    return false
end

local function isDTFaction(faction)
    return type(faction) == "table" and type(faction.tags) == "table"
        and faction.tags.dynamicTrading == true
end

local function hasActiveConversationLease(rec)
    local lease = type(rec) == "table" and rec.runtime and rec.runtime.conversationLease or nil
    if type(lease) ~= "table" then return false end
    local scene = PNC and PNC.ConversationScene or nil
    if scene and type(scene.ValidateConversationLease) == "function" and lease.token then
        local ok, active = pcall(scene.ValidateConversationLease, rec, lease.player, lease.token)
        if ok then return active == true end
    end
    return true
end

local function endActiveConversation(rec, reason)
    if type(rec) ~= "table" then return false end
    local scene = PNC and PNC.ConversationScene or nil
    if scene and type(scene.End) == "function" then
        pcall(scene.End, rec, reason or "actor_departed")
        return true
    end
    if type(rec.runtime) == "table" then rec.runtime.conversationLease = nil end
    return true
end

local function detectHazardKind()
    local obs = PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil
    if obs and type(obs.GetHelicopterState) == "function" then
        local st = obs.GetHelicopterState()
        if type(st) == "table" and st.active == true then return "helicopter" end
    end
    local weather = PNC and PNC.WeatherDressingService or nil
    if weather and type(weather.IsRaining) == "function" and weather.IsRaining() == true then
        return "storm"
    end
    local cm = type(getClimateManager) == "function" and getClimateManager() or nil
    if cm then
        if (type(cm.isSnowing) == "function" and cm:isSnowing() == true)
            or (type(cm.getSnowIntensity) == "function" and finite(cm:getSnowIntensity(), 0) > 0.25)
        then
            return "blizzard"
        end
        if (type(cm.isRaining) == "function" and cm:isRaining() == true)
            or (type(cm.getRainIntensity) == "function" and finite(cm:getRainIntensity(), 0) > 0.35)
        then
            return "storm"
        end
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getTimeOfDay) == "function" then
        local tod = finite(gt:getTimeOfDay(), 12)
        if tod >= 21 or tod < 5 then return "night" end
    end
    return nil
end

local function ejectFromPlayerBase(rec, baseID, reason)
    if type(rec) ~= "table" or not baseID or tostring(baseID) == "" then return false end
    local amb = PNC and PNC.AmbientVisitService or nil
    local baseSvc = PNC and PNC.BaseService or nil
    local base = baseSvc and type(baseSvc.Get) == "function" and baseSvc.Get(baseID) or nil
    if not base or not amb or type(amb.ResolvePerimeterPoint) ~= "function" then return false end
    local pt = amb.ResolvePerimeterPoint(base, rec.x, rec.y, 6)
    if type(pt) ~= "table" or pt.x == nil or pt.y == nil then return false end
    local Const = PNC.Const or {}
    local order = {
        kind = Const.ORDER_ROAM or "roam",
        roamMode = "area",
        x = pt.x, y = pt.y, z = pt.z or 0,
        radius = 8,
        ejectedFromBaseID = tostring(baseID),
        ejectionReason = tostring(reason or "forced_out"),
    }
    if PNC.OrderSystem and type(PNC.OrderSystem.SetOrder) == "function" then
        pcall(PNC.OrderSystem.SetOrder, rec, order)
    else
        rec.orderSpec = order
    end
    if PNC.Registry and type(PNC.Registry.MarkDirty) == "function" then
        pcall(PNC.Registry.MarkDirty, rec, "actor_departure_eject")
    end
    return true
end

local function findMobileVisitFactionForActor(actorID, ctx)
    local factions = PNC and PNC.Factions or nil
    if not factions or type(factions.Get) ~= "function" then return nil, nil end
    local fid = type(ctx) == "table" and ctx.factionID or nil
    local rec = getRecord(actorID)
    if not fid and rec then
        fid = (type(factions.GetFactionID) == "function" and factions.GetFactionID(rec))
            or (rec.affiliation and rec.affiliation.factionID) or nil
    end
    if not fid then return nil, rec end
    local fac = factions.Get(fid)
    if type(fac) ~= "table" or fac.status ~= "active" or isDTFaction(fac) then
        return nil, rec
    end
    if type(fac.mobile) ~= "table" or type(fac.mobile.visit) ~= "table" then
        return nil, rec
    end
    return fac, rec
end

local function emitSpeechBark(payload, _ctx)
    if type(payload) ~= "table" then return false end
    local actorID = payload.actorID
    local stage = payload.eventKind
    local line = payload.text
    local snap = payload.schedule
    if type(line) ~= "string" or line == "" then return false end
    local rec = getRecord(actorID)
    if not rec then return false end
    local transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not transport or type(transport.Deliver) ~= "function" then return false end
    local nowMs = (PNC.Core and type(PNC.Core.Now) == "function" and finite(PNC.Core.Now(), 0))
        or (type(getTimeInMillis) == "function" and finite(getTimeInMillis(), 0))
        or 0
    local urgent = (stage == "packing_up" or stage == "bad_mood" or stage == "forced_out")
    local ref = "departure:" .. tostring(snap and snap.scheduleID or actorID) .. ":" .. tostring(stage)
    local sent = transport.Deliver(rec, nowMs, {
        lane = "beat",
        eventRef = ref,
        eventType = "actor_departure_" .. tostring(stage),
        domain = "departure",
        topic = "departure",
        channel = "departure",
        family = "actor_departure",
        presentationClass = "BARK",
        text = line,
        priority = urgent and 72 or 52,
        urgent = urgent,
        witnessRadius = urgent and 24 or 18,
        cooldownMs = 1500,
    })
    return (tonumber(sent) or 0) > 0
end

function Bridge.IsConversationHeld(actorID)
    local rec = getRecord(actorID)
    return rec ~= nil and hasActiveConversationLease(rec)
end

-- Shared Strike-3 / fedUp / approval <= -20 storm-out seam for ALL non-trader
-- ProjectHoomans visitors (both PNC_CoreSocialBridge and ApplySocialEvent call here).
function Bridge.TryStormOutVisitor(record, player, event)
    if type(record) ~= "table" or record.alive == false then return false, "record_invalid" end
    if isColonistOrResident(record) then return false, "colonist_or_resident" end
    event = type(event) == "table" and event or {}

    local factions = PNC and PNC.Factions or nil
    local fid = (factions and type(factions.GetFactionID) == "function")
        and factions.GetFactionID(record)
        or (record.affiliation and record.affiliation.factionID)
    local fac = fid and factions and type(factions.Get) == "function" and factions.Get(fid) or nil
    if isDTFaction(fac) then return false, "dt_trader_owned" end

    local cutoff = tonumber(SocialConsequences.CUTOFF) or -20
    local approval = tonumber(event.approval)
        or (type(event.relationshipAfter) == "table" and tonumber(event.relationshipAfter.approval))
        or 0
    local hostilityCount = tonumber(event.hostilityCount) or 0
    local actID = string.upper(tostring(event.actID or event.speechAct or ""))
    local isNegAct = (actID == "INSULT" or actID == "HOSTILE_REMARK" or actID == "MOCK"
        or actID == "THREATEN" or actID == "HATE_SPEECH" or actID == "ANTAGONIZE")
    local triggered = event.fedUp == true
        or event.hostileCutoff == true
        or actID == "HATE_SPEECH"
        or actID == "THREATEN"
        or (isNegAct and (approval <= cutoff or hostilityCount >= 3))
    if not triggered then return false, "below_threshold" end

    local nowH = worldAgeHours(event.occurredAt or event.worldAgeHours)
    local snap = Departure.ResolveSchedule(record.id, { factionID = fid }, nowH)
    if not snap or snap.status == "resident" then
        return false, "no_visitor_schedule"
    end

    local res = Departure.ForceDepart(record.id, "social_walkaway", {
        player = player,
        actorID = record.id,
        factionID = fid,
        approval = approval,
        targetKey = event.targetKey or event.actorKey,
    }, nowH)
    endActiveConversation(record, "social_walkaway")
    return type(res) == "table" and res.ok == true, res
end

local HELPERS = {
    finite = finite,
    getRecord = getRecord,
    isColonistOrResident = isColonistOrResident,
    isPlayerOwnedFaction = isPlayerOwnedFaction,
    hasActiveConversationLease = hasActiveConversationLease,
    endActiveConversation = endActiveConversation,
    detectHazardKind = detectHazardKind,
    ejectFromPlayerBase = ejectFromPlayerBase,
    findMobileVisitFactionForActor = findMobileVisitFactionForActor,
}

function Bridge.Register()
    if Bridge._registered then return true end
    Bridge._registered = true
    Departure.RegisterBarkEmitter("projecthoomans.speech_transport", emitSpeechBark, 90, "ProjectHoomans")
    ProvidersSlice.RegisterProviders(HELPERS)
    return true
end

Bridge.Register()
return Bridge
