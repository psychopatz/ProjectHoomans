-- Environment watcher and built-in weather dialogue beat hooks.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local ENV_CHECK_INTERVAL_MS = 10000

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local function isFollowingPlayer(rec)
    if type(rec) ~= "table" then return false end
    local followOrder = tostring(PNC.Const and PNC.Const.ORDER_FOLLOW or "follow")
    local orderKind = type(rec.orderSpec) == "table" and tostring(rec.orderSpec.kind or "") or ""
    if orderKind == followOrder then return true end
    local rt = type(rec.runtime) == "table" and rec.runtime or nil
    if rt and rt.followOrderActive == true then return true end
    return false
end

local function calmRejectionReason(rec, teamKey, now)
    if type(rec) ~= "table" or rec.id == nil then return "invalid_record" end
    if rec.alive == false then return "not_alive" end
    local live = tostring(PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
    if rec.presenceState ~= nil and tostring(rec.presenceState) ~= live then
        return "presence:" .. tostring(rec.presenceState)
    end
    if type(rec.runtime) == "table" then
        if rec.runtime.target ~= nil then return "has_target" end
        if rec.runtime.attackAction ~= nil then return "has_attack_action" end
    end
    local perc = PNC.Perception
    if teamKey and not isFollowingPlayer(rec)
        and perc and type(perc.GetActiveSkirmish) == "function"
        and perc.GetActiveSkirmish(teamKey, now) ~= nil
    then
        return "active_skirmish"
    end
    return nil
end

local function isCalmSquadmate(rec, teamKey, now)
    return calmRejectionReason(rec, teamKey, now) == nil
end

local function findCalmSpeakerNearPoint(x, y, radius, now)
    local perc, sp = PNC.Perception, PNC.SpatialIndex
    local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
    if not sp or type(sp.QueryNPCs) ~= "function" then
        if audit then
            Beats.AuditLog("speaker_search", {
                "x=" .. tostring(x),
                "y=" .. tostring(y),
                "radius=" .. tostring(radius or 12),
                "reason=spatial_index_unavailable",
            })
        end
        return nil, nil
    end
    local list = sp.QueryNPCs(x, y, radius or 12) or {}
    local hasAllyCheck = perc and type(perc.AreWarningAllies) == "function"
    local firstCalm = nil
    local rejected = audit and {} or nil
    local calmCount = 0
    for i = 1, #list do
        local a = list[i]
        local tk = perc and perc.GetTeamKey and perc.GetTeamKey(a) or nil
        local rejA = calmRejectionReason(a, tk, now)
        if rejA == nil then
            calmCount = calmCount + 1
            if not firstCalm then firstCalm = a end
            for j = i + 1, #list do
                local b = list[j]
                if isCalmSquadmate(b, tk, now)
                    and (not hasAllyCheck or perc.AreWarningAllies(a, b) == true)
                then
                    if audit then
                        Beats.AuditLog("speaker_search", {
                            "x=" .. tostring(math.floor(tonumber(x) or 0)),
                            "y=" .. tostring(math.floor(tonumber(y) or 0)),
                            "radius=" .. tostring(radius or 12),
                            "queried=" .. tostring(#list),
                            "anchor=" .. tostring(a.id or ""),
                            "partner=" .. tostring(b.id or ""),
                            "rejected=" .. (#rejected > 0 and table.concat(rejected, ",") or "none"),
                        })
                    end
                    return a, b
                end
            end
        elseif rejected and #rejected < 8 then
            rejected[#rejected + 1] = tostring(a and a.id or "?") .. ":" .. rejA
        end
    end
    if audit then
        Beats.AuditLog("speaker_search", {
            "x=" .. tostring(math.floor(tonumber(x) or 0)),
            "y=" .. tostring(math.floor(tonumber(y) or 0)),
            "radius=" .. tostring(radius or 12),
            "queried=" .. tostring(#list),
            "calm=" .. tostring(calmCount),
            "anchor=" .. tostring(firstCalm and firstCalm.id or "nil"),
            "partner=nil",
            "rejected=" .. (#rejected > 0 and table.concat(rejected, ",") or "none"),
        })
    end
    return firstCalm, nil
end

local function findCalmPairNearPlayer(now)
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return nil, nil end
    local anchor, partner = nil, nil
    core.ForEachPlayer(function(p)
        if anchor then return end
        local x = p and p.getX and tonumber(p:getX())
        local y = p and p.getY and tonumber(p:getY())
        if x and y then
            local a, b = findCalmSpeakerNearPoint(x, y, 12, now)
            if a and b then anchor, partner = a, b end
        end
    end)
    return anchor, partner
end

local function findCalmSpeakerNearPlayer(now)
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return nil, nil end
    local fallbackAnchor = nil
    local anchor, partner = nil, nil
    core.ForEachPlayer(function(p)
        if anchor then return end
        local x = p and p.getX and tonumber(p:getX())
        local y = p and p.getY and tonumber(p:getY())
        if x and y then
            local a, b = findCalmSpeakerNearPoint(x, y, 12, now)
            if a and b then
                anchor, partner = a, b
            elseif a and not fallbackAnchor then
                fallbackAnchor = a
            end
        end
    end)
    if anchor then return anchor, partner end
    return fallbackAnchor, nil
end

local function findNearestPlayerName(x, y)
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return "friend" end
    local bestDistSq = math.huge
    local bestName = nil
    local px0, py0 = tonumber(x), tonumber(y)
    core.ForEachPlayer(function(p)
        if not p then return end
        local px = p.getX and tonumber(p:getX())
        local py = p.getY and tonumber(p:getY())
        local distSq = 0
        if px0 and py0 and px and py then
            local dx, dy = px - px0, py - py0
            distSq = dx * dx + dy * dy
        end
        if distSq <= bestDistSq then
            local desc = p.getDescriptor and p:getDescriptor() or nil
            local name = (desc and desc.getForename and desc:getForename())
                or (p.getDisplayName and p:getDisplayName())
                or (p.getUsername and p:getUsername())
                or nil
            if name and tostring(name) ~= "" then
                bestDistSq = distSq
                bestName = tostring(name)
            end
        end
    end)
    return bestName or "friend"
end

local function findCalmGroupsNearPoint(x, y, radius, now, maxGroups, allowAlerted)
    local perc, sp = PNC.Perception, PNC.SpatialIndex
    local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
    if not sp or type(sp.QueryNPCs) ~= "function" then
        if audit then
            Beats.AuditLog("speaker_search", {
                "mode=groups",
                "x=" .. tostring(x),
                "y=" .. tostring(y),
                "radius=" .. tostring(radius or 16),
                "reason=spatial_index_unavailable",
            })
        end
        return {}
    end
    local list = sp.QueryNPCs(x, y, radius or 16) or {}
    local limit = math.max(1, tonumber(maxGroups) or 3)
    local byKey = {}
    local order = {}
    local rejected = audit and {} or nil
    for i = 1, #list do
        local rec = list[i]
        local tk = perc and perc.GetTeamKey and perc.GetTeamKey(rec) or nil
        local rej = calmRejectionReason(rec, tk, now)
        if allowAlerted == true and (rej == "has_target" or rej == "in_combat" or rej == "active_skirmish") then
            rej = nil
        end
        if rej == nil then
            local factionId = (type(rec.affiliation) == "table" and rec.affiliation.factionID) or rec.factionID
            local gKey = tostring(tk or factionId or ("solo:" .. tostring(rec.id)))
            local group = byKey[gKey]
            if not group then
                if #order < limit then
                    group = { teamKey = gKey, members = {} }
                    byKey[gKey] = group
                    order[#order + 1] = group
                end
            end
            if group and #group.members < 4 then
                group.members[#group.members + 1] = rec
            end
        elseif rejected and #rejected < 8 then
            rejected[#rejected + 1] = tostring(rec and rec.id or "?") .. ":" .. rej
        end
    end
    if audit then
        Beats.AuditLog("speaker_search", {
            "mode=groups",
            "x=" .. tostring(math.floor(tonumber(x) or 0)),
            "y=" .. tostring(math.floor(tonumber(y) or 0)),
            "radius=" .. tostring(radius or 16),
            "queried=" .. tostring(#list),
            "groups=" .. tostring(#order),
            "rejected=" .. (#rejected > 0 and table.concat(rejected, ",") or "none"),
        })
    end
    return order
end

local PLAYER_BUBBLE_CACHE_TTL_MS = 1500
local playerBubbleCache = {
    at = -1,
    radius = 0,
    list = nil,
}

function Beats.InvalidatePlayerBubbleCache()
    playerBubbleCache.at = -1
    playerBubbleCache.radius = 0
    playerBubbleCache.list = nil
end

-- O(1) player-perceived reality gate: returns true if any active player is within
-- maxRadius tiles of (x, y). If no player iterator is wired (isolated tests),
-- returns true so non-player unit tests continue to function.
function Beats.IsNearAnyPlayer(x, y, maxRadius)
    local nx, ny = tonumber(x), tonumber(y)
    if not nx or not ny then return false end
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return true end
    local r = tonumber(maxRadius) or 20
    local rSq = r * r
    local sawPlayer = false
    local near = false
    core.ForEachPlayer(function(p)
        if near or not p then return end
        local px = p.getX and tonumber(p:getX()) or tonumber(p.x)
        local py = p.getY and tonumber(p:getY()) or tonumber(p.y)
        if px and py then
            sawPlayer = true
            local dx, dy = px - nx, py - ny
            if (dx * dx + dy * dy) <= rSq then
                near = true
            end
        end
    end)
    if not sawPlayer then return true end
    return near
end

-- Shared 1.5s TTL witness roster around active players (reused by beats and
-- CoPresenceService so multiple hooks do not repeat SpatialIndex.QueryNPCs).
function Beats.GetPlayerBubbleWitnesses(at, radius)
    local now = nowMs(at)
    local r = tonumber(radius) or 20
    if playerBubbleCache.list ~= nil
        and now >= playerBubbleCache.at
        and (now - playerBubbleCache.at) < PLAYER_BUBBLE_CACHE_TTL_MS
        and playerBubbleCache.radius >= r
    then
        return playerBubbleCache.list
    end
    local sp, core = PNC.SpatialIndex, PNC.Core
    if not sp or type(sp.QueryNPCs) ~= "function"
        or not core or type(core.ForEachPlayer) ~= "function"
    then
        return {}
    end
    local seen = {}
    local out = {}
    core.ForEachPlayer(function(p)
        if not p then return end
        local px = p.getX and tonumber(p:getX()) or tonumber(p.x)
        local py = p.getY and tonumber(p:getY()) or tonumber(p.y)
        if px and py then
            local near = sp.QueryNPCs(px, py, r) or {}
            for i = 1, #near do
                local rec = near[i]
                local id = type(rec) == "table" and rec.id ~= nil and tostring(rec.id) or nil
                if id and not seen[id] and rec.alive ~= false then
                    seen[id] = true
                    out[#out + 1] = rec
                end
            end
        end
    end)
    playerBubbleCache.at = now
    playerBubbleCache.radius = r
    playerBubbleCache.list = out
    return out
end

local function findCalmGroupsNearPlayer(now, maxGroups, radius, allowAlerted)
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return {} end
    local groups = {}
    core.ForEachPlayer(function(p)
        if #groups > 0 or not p then return end
        local x = p.getX and tonumber(p:getX())
        local y = p.getY and tonumber(p:getY())
        if x and y then
            groups = findCalmGroupsNearPoint(x, y, radius or 20, now, maxGroups or 3, allowAlerted == true)
        end
    end)
    return groups
end

Beats.IsCalmSquadmate = isCalmSquadmate
Beats.FindCalmPairNearPlayer = findCalmPairNearPlayer
Beats.FindCalmSpeakerNearPoint = findCalmSpeakerNearPoint
Beats.FindCalmSpeakerNearPlayer = findCalmSpeakerNearPlayer
Beats.FindCalmGroupsNearPoint = findCalmGroupsNearPoint
Beats.FindCalmGroupsNearPlayer = findCalmGroupsNearPlayer
Beats.FindNearestPlayerName = findNearestPlayerName

function Beats.BuildDynamicResponderResolver(spec)
    spec = type(spec) == "table" and spec or {}
    local maxDynamicTurns = math.max(1, tonumber(spec.maxDynamicTurns) or 1)
    local emittedDynamic = 0
    return function(thread, now)
        if emittedDynamic >= maxDynamicTurns then return nil end
        local lastSpk = type(thread) == "table" and thread.lastSpeaker or nil
        if type(lastSpk) ~= "table" or lastSpk.x == nil or lastSpk.y == nil then return nil end
        local sp = PNC.SpatialIndex
        if not sp or type(sp.QueryNPCs) ~= "function" then return nil end
        local near = sp.QueryNPCs(tonumber(lastSpk.x), tonumber(lastSpk.y), tonumber(spec.radius) or 12) or {}
        local best, bestDistSq = nil, math.huge
        local lz = tonumber(lastSpk.z) or 0
        for i = 1, #near do
            local cand = near[i]
            local rt = type(cand) == "table" and type(cand.runtime) == "table" and cand.runtime or nil
            if type(cand) == "table" and cand.id ~= nil and tostring(cand.id) ~= tostring(lastSpk.id)
                and cand.alive ~= false and (not rt or (rt.target == nil and rt.attackAction == nil))
                and math.abs((tonumber(cand.z) or 0) - lz) < 1
            then
                local dx = (tonumber(cand.x) or 0) - tonumber(lastSpk.x)
                local dy = (tonumber(cand.y) or 0) - tonumber(lastSpk.y)
                local dSq = dx * dx + dy * dy
                if dSq < bestDistSq then
                    best, bestDistSq = cand, dSq
                end
            end
        end
        if not best then return nil end
        emittedDynamic = emittedDynamic + 1
        local act = spec.replyAct or "REACT"
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if Dir and type(Dir.SelectSuggestionForNPC) == "function" and type(spec.frontier) == "table" then
            local chosen = Dir.SelectSuggestionForNPC(best, lastSpk, spec.frontier, { now = now })
            if type(chosen) == "table" and chosen.speechAct then
                act = chosen.speechAct
            end
        end
        return {
            speaker = best,
            addressee = lastSpk,
            poolID = spec.poolID,
            eventType = spec.eventType or "social_beat",
            domain = spec.domain or "world",
            channel = spec.channel or spec.domain or "world",
            topic = spec.topic or "world_event",
            act = act,
            role = spec.replyRole,
            family = spec.family,
            priority = tonumber(spec.priority) or 35,
            holdMs = tonumber(spec.holdMs) or 1800,
            fallback = spec.fallback,
            eventRef = tostring(thread.threadID or "dyn") .. ":dyn" .. tostring(emittedDynamic),
        }
    end
end

function Beats.BuildWorldThread(a, b, spec)
    if type(a) ~= "table" or a.alive == false or a.id == nil then return nil end
    spec = type(spec) == "table" and spec or {}
    local allowInCombat = spec.allowInCombat == true
    local art = type(a.runtime) == "table" and a.runtime or nil
    if not allowInCombat and art and art.target ~= nil then return nil end
    if type(b) == "table" then
        local brt = type(b.runtime) == "table" and b.runtime or nil
        if b.alive == false or (not allowInCombat and brt and brt.target ~= nil) then b = nil end
    end
    local ref = tostring(spec.refPrefix or "world") .. ":" .. tostring(a.id)
    local cds = { familyMs = 3000, speakerMs = 3000, ambientMs = 800, mergeWindowMs = 0 }
    local pri = tonumber(spec.priority) or 35
    local holdMs = tonumber(spec.holdMs) or 1800
    local audSvc = PNC.ConvoEngine and PNC.ConvoEngine.AudienceContext or nil
    local listeners = {}
    if type(b) == "table" then listeners[#listeners + 1] = b end
    if type(spec.third) == "table" then listeners[#listeners + 1] = spec.third end
    if type(spec.fourth) == "table" then listeners[#listeners + 1] = spec.fourth end
    local aud = audSvc and type(audSvc.Resolve) == "function"
        and audSvc.Resolve(a, listeners, { includeNearbyPlayer = true, playerRadius = 14 }) or nil
    local playerName = (aud and aud.playerName) or ((not b) and findNearestPlayerName(a.x, a.y) or nil)
    local openTokens = {}
    if aud and type(aud.tokens) == "table" then
        for k, v in pairs(aud.tokens) do openTokens[k] = v end
    end
    if type(spec.tokens) == "table" then
        for k, v in pairs(spec.tokens) do openTokens[k] = v end
    end
    if not openTokens["listener.name"] and playerName then
        openTokens["listener.name"] = playerName
    end
    local function buildTurnContext(extra)
        local c = {}
        if aud and type(aud.context) == "table" then
            for k, v in pairs(aud.context) do c[k] = v end
        end
        if type(spec.context) == "table" then
            for k, v in pairs(spec.context) do c[k] = v end
        end
        if type(extra) == "table" then
            for k, v in pairs(extra) do c[k] = v end
        end
        return c
    end
    local openingOfferIDs = spec.offerIDs
    if openingOfferIDs == nil and spec.enablePlayerOffers == true and (not b) and playerName ~= nil then
        openingOfferIDs = { "checkin.ask_wellbeing", "checkin.ask_needs" }
    end
    local plan = {
        threadID = ref,
        family = spec.family,
        eventRef = ref,
        topic = spec.topic or "world_event",
        groupKey = spec.groupKey,
        bubbleKey = spec.bubbleKey,
        resolveNextTurn = spec.resolveNextTurn
            or (spec.dynamicResponder == true and Beats.BuildDynamicResponderResolver(spec) or nil),
        opening = {
            speaker = a,
            addressee = b,
            target = spec.target,
            lane = spec.lane,
            sceneKey = spec.sceneKey,
            poolID = spec.poolID,
            eventType = spec.eventType,
            domain = spec.domain or "world",
            channel = spec.channel or spec.domain or "world",
            topic = spec.topic or "world_event",
            inCombat = allowInCombat and art ~= nil and art.target ~= nil or false,
            allowInCombat = allowInCombat,
            act = spec.openAct or "REACT",
            role = spec.openRole,
            family = spec.family,
            priority = pri,
            priorityHoldMs = 500,
            holdMs = holdMs,
            delayMs = tonumber(spec.openingDelayMs) or 0,
            cooldownMs = spec.cooldownMs,
            familyCooldownMs = spec.familyCooldownMs,
            streamKey = spec.streamKey,
            urgent = spec.urgent == true,
            interrupt = spec.interrupt == true,
            acousticClass = spec.acousticClass,
            witnessRadius = spec.witnessRadius,
            clientCooldowns = cds,
            eventRef = ref,
            offerIDs = openingOfferIDs,
            tokens = openTokens,
            context = buildTurnContext(nil),
        },
        replies = {},
    }
    local function copySpecTokens()
        local t = {}
        if playerName then t["player.name"] = playerName end
        if type(spec.tokens) == "table" then
            for k, v in pairs(spec.tokens) do t[k] = v end
        end
        return t
    end
    local replyDelay = tonumber(spec.delayMs) or 1150
    if type(b) == "table" and spec.replyRole then
        plan.replies[#plan.replies + 1] = {
            speaker = b,
            addressee = a,
            target = spec.target,
            lane = spec.lane,
            sceneKey = spec.sceneKey,
            poolID = spec.poolID,
            eventType = spec.eventType,
            domain = spec.domain or "world",
            channel = spec.channel or spec.domain or "world",
            topic = spec.topic or "world_event",
            inCombat = false,
            allowInCombat = allowInCombat,
            act = spec.replyAct or "REACT",
            role = spec.replyRole,
            family = spec.family,
            delayMs = replyDelay,
            priority = pri,
            priorityHoldMs = 500,
            holdMs = holdMs,
            cooldownMs = spec.replyCooldownMs or spec.cooldownMs,
            familyCooldownMs = spec.replyFamilyCooldownMs or spec.familyCooldownMs,
            urgent = spec.urgent == true,
            interrupt = spec.interrupt == true,
            acousticClass = spec.acousticClass,
            witnessRadius = spec.witnessRadius,
            clientCooldowns = cds,
            eventRef = ref .. ":r1",
            tokens = copySpecTokens(),
            context = buildTurnContext(nil),
        }
    end
    local c = spec.third
    if type(c) == "table" and c.alive ~= false and c.id ~= nil
        and c.id ~= a.id and (not b or c.id ~= b.id) and spec.chimeRole
    then
        local crt = type(c.runtime) == "table" and c.runtime or nil
        if allowInCombat or not (crt and crt.target ~= nil) then
            plan.replies[#plan.replies + 1] = {
                speaker = c,
                addressee = b or a,
                poolID = spec.poolID,
                eventType = spec.eventType,
                domain = spec.domain or "world",
                channel = spec.channel or spec.domain or "world",
                topic = spec.topic or "world_event",
                inCombat = false,
                allowInCombat = allowInCombat,
                act = spec.chimeAct or spec.replyAct or "REACT",
                role = spec.chimeRole,
                family = spec.family,
                delayMs = tonumber(spec.chimeDelayMs) or (replyDelay + 1450),
                priority = pri,
                priorityHoldMs = 500,
                holdMs = holdMs,
                clientCooldowns = cds,
                eventRef = ref .. ":r2",
                tokens = copySpecTokens(),
                context = buildTurnContext(nil),
            }
        end
    end
    local d = spec.fourth
    if type(d) == "table" and d.alive ~= false and d.id ~= nil
        and spec.wrapRole
    then
        local drt = type(d.runtime) == "table" and d.runtime or nil
        if not (drt and drt.target ~= nil) then
            plan.replies[#plan.replies + 1] = {
                speaker = d,
                addressee = c or b or a,
                poolID = spec.poolID,
                eventType = spec.eventType,
                domain = spec.domain or "world",
                channel = spec.channel or spec.domain or "world",
                topic = spec.topic or "world_event",
                inCombat = false,
                act = spec.wrapAct or spec.replyAct or "REACT",
                role = spec.wrapRole,
                family = spec.family,
                delayMs = tonumber(spec.wrapDelayMs) or (replyDelay + 2900),
                priority = pri,
                priorityHoldMs = 500,
                holdMs = holdMs,
                clientCooldowns = cds,
                eventRef = ref .. ":r3",
                tokens = copySpecTokens(),
                context = buildTurnContext(nil),
            }
        end
    end
    if spec.lane == "scene" and tonumber(spec.sceneLockMs) and tonumber(spec.sceneLockMs) > 0 then
        local transport = PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
        if transport and type(transport.AcquireSceneLock) == "function" then
            local lockIds = {}
            if type(a) == "table" and a.id ~= nil then lockIds[#lockIds + 1] = tostring(a.id) end
            if type(b) == "table" and b.id ~= nil then lockIds[#lockIds + 1] = tostring(b.id) end
            if type(c) == "table" and c.id ~= nil then lockIds[#lockIds + 1] = tostring(c.id) end
            if #lockIds > 0 then
                transport.AcquireSceneLock(spec.sceneKey or ref, lockIds, {
                    ownerFamily = spec.family,
                    ownerTopic = spec.topic,
                    minPriority = tonumber(spec.sceneMinPriority) or 75,
                    ttlMs = tonumber(spec.sceneLockMs),
                })
            end
        end
    end
    return plan
end

local _envFrame = {
    now = 0,
    env = nil,
    util = nil,
    groups = nil,
}

local function ensureEnvFrameWeather()
    local BC = PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
    if _envFrame.env == nil and BC and type(BC.GetWorldWeather) == "function" then
        _envFrame.env = BC.GetWorldWeather(_envFrame.now)
    end
    if _envFrame.util == nil and BC and type(BC.GetWorldUtilities) == "function" then
        _envFrame.util = BC.GetWorldUtilities(_envFrame.now)
    end
end

local function envFrameGetGroups(maxGroups, radius)
    if _envFrame.groups == nil and type(Beats.FindCalmGroupsNearPlayer) == "function" then
        _envFrame.groups = Beats.FindCalmGroupsNearPlayer(_envFrame.now, maxGroups or 3, radius or 18)
    end
    return _envFrame.groups or {}
end
_envFrame.getGroups = envFrameGetGroups

local function resetEnvFrame(now)
    _envFrame.now = now
    _envFrame.env = nil
    _envFrame.util = nil
    _envFrame.groups = nil
    return _envFrame
end

function Beats.QueryLocalBubbleNPCs(radius, cap)
    local out, seen = {}, {}
    local limit = tonumber(cap) or 32
    local r = tonumber(radius) or 22
    local sp = PNC.SpatialIndex
    local core = PNC.Core
    if not sp or type(sp.QueryNPCs) ~= "function" or not core or type(core.ForEachPlayer) ~= "function" then
        return out
    end
    core.ForEachPlayer(function(p)
        if #out >= limit then return end
        local px = p and type(p.getX) == "function" and tonumber(p:getX()) or nil
        local py = p and type(p.getY) == "function" and tonumber(p:getY()) or nil
        if not px or not py then return end
        local list = sp.QueryNPCs(px, py, r) or {}
        for i = 1, #list do
            if #out >= limit then break end
            local rec = list[i]
            if type(rec) == "table" and rec.id ~= nil and not seen[rec.id] then
                seen[rec.id] = true
                out[#out + 1] = rec
            end
        end
    end)
    return out
end

local function runHelicopterCheck(now)
    if PNC.WorldKnowledge and type(PNC.WorldKnowledge.ObserveHelicopterEpisode) == "function" then
        local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
            and PNC.Core.NowWorldAgeHours() or nil
        local heliRes = PNC.WorldKnowledge.ObserveHelicopterEpisode(worldHours)
        if type(heliRes) == "table" then
            if heliRes.action == "started" then
                Beats.EmitForNearbyGroups("environment.helicopter_start", {
                    x = heliRes.x, y = heliRes.y, factID = heliRes.factID,
                }, now, 28, 3)
            elseif heliRes.action == "ended" then
                Beats.EmitForNearbyGroups("environment.helicopter_ended", {
                    x = heliRes.x, y = heliRes.y, factID = heliRes.factID,
                }, now, 28, 3)
            end
        end
    end
end

-- Native Events.EveryTenMinutes handler: owns non-event periodic world checks
-- (water shutoff, exposure dwell/relief, state watchers, helicopter state).
function Beats.OnEveryTenMinutes(now)
    now = nowMs(now)
    local frame = resetEnvFrame(now)
    if type(Beats.CheckUtilities) == "function" then
        Beats.CheckUtilities(now, { waterOnly = true })
    end
    runHelicopterCheck(now)
    ensureEnvFrameWeather()
    local wxEmitted = false
    if type(Beats.CheckWeatherAndExposure) == "function" then
        wxEmitted = Beats.CheckWeatherAndExposure(now, frame) == true
    end
    local watcherEmitted = false
    if type(Beats.CheckStateWatchers) == "function" then
        watcherEmitted = Beats.CheckStateWatchers(now, frame, { cadence = "slow" }) == true
    end
    return wxEmitted or watcherEmitted
end

if Events and Events.EveryTenMinutes and type(Events.EveryTenMinutes.Add) == "function"
    and not Beats._EveryTenMinutesHooked
then
    Events.EveryTenMinutes.Add(function() Beats.OnEveryTenMinutes() end)
    Beats._EveryTenMinutesHooked = true
end

-- Lightweight local-bubble ambient heartbeat (zero per-tick closures, no 9-task
-- carousel starvation, no LastWeather ~= nil startup deadlock).
function Beats.CheckEnvironment(now)
    now = nowMs(now)
    if now < (tonumber(Beats.NextEnvCheckAt) or 0) then return false end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local intervalMs = ENV_CHECK_INTERVAL_MS
    if Dir then
        if type(Dir.GetSandboxTuning) == "function" then
            local tuning = Dir.GetSandboxTuning()
            if tuning and tonumber(tuning.envCheckIntervalMs) then
                intervalMs = tonumber(tuning.envCheckIntervalMs)
            end
        end
        if type(Dir.SyncClientCadence) == "function" then
            Dir.SyncClientCadence()
        end
    end
    Beats.NextEnvCheckAt = now + intervalMs

    local frame = resetEnvFrame(now)
    if type(Beats.CheckHouseAlarmEnded) == "function" then
        Beats.CheckHouseAlarmEnded(now)
    end
    if type(Beats.CheckLeaderMoodlesAndKnoxFX) == "function" then
        Beats.CheckLeaderMoodlesAndKnoxFX(now)
    end
    ensureEnvFrameWeather()
    local fastEmitted = false
    if type(Beats.CheckWeatherAndExposure) == "function" then
        fastEmitted = Beats.CheckWeatherAndExposure(now, frame, { weatherOnly = true }) == true
    end
    if type(Beats.CheckStateWatchers) == "function" then
        if Beats.CheckStateWatchers(now, frame, { cadence = "fast" }) == true then
            fastEmitted = true
        end
    end
    if PNC.CoPresenceService and type(PNC.CoPresenceService.TryTriggerAmbientBubble) == "function" then
        PNC.CoPresenceService.TryTriggerAmbientBubble(now)
    end
    if type(Beats.CheckNearbyWorldObjects) == "function" then
        Beats.CheckNearbyWorldObjects(now)
    end
    if type(Beats.MaybeLogPeriodicAuditSnapshot) == "function" then
        Beats.MaybeLogPeriodicAuditSnapshot("env_check", now)
    end
    return fastEmitted
end

Beats.RegisterHook("environment.weather_rain", {
    eventTypes = { "environment.weather_changed" },
    priority = 30,
    cooldownMs = 0,
    evaluate = function(_, payload, ctx)
        local w = tostring(payload.weather or (ctx.env and ctx.env.weather) or "")
        if w ~= "rain" and w ~= "storm" and w ~= "thunderstorm" and w ~= "tropical_storm" then return nil end
        local isStorm = w == "storm" or w == "thunderstorm" or w == "tropical_storm"
        local prefix = isStorm and "weather_storm" or "weather_rain"
        local a, b = payload.anchor or payload.speaker, payload.partner or payload.addressee
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "weather:" .. w .. ":" .. tostring(payload.groupIndex or 1),
            family = isStorm and "environment_weather_storm" or "environment_weather_rain",
            poolID = "semantic.world.weather.rain",
            eventType = "world_weather_beat",
            domain = "weather",
            channel = "weather",
            topic = "weather",
            openAct = "REACT",
            replyAct = "REACT",
            openRole = prefix .. "_open",
            replyRole = prefix .. "_reply",
            chimeRole = prefix .. "_chime",
            third = payload.third,
            openingDelayMs = payload.openingDelayMs,
            priority = isStorm and 33 or 30,
            delayMs = 900,
            chimeDelayMs = 2100,
            offerIDs = (not b) and { "weather.find_shelter", "weather.keep_moving" } or nil,
        })
    end,
})

local function faceLiveNPC(record, x, y)
    if type(record) ~= "table" or not x or not y then return end
    local body = record.zombie or (PNC.Registry and PNC.Registry.GetZombie
        and PNC.Registry.GetZombie(record.id)) or nil
    if body and type(body.faceLocation) == "function" then
        body:faceLocation(x, y)
    end
end

local function compareChattinessEntry(e1, e2)
    if e1.chattiness ~= e2.chattiness then return e1.chattiness > e2.chattiness end
    return e1.id < e2.id
end

local function sortList(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    if PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, cmp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and cmp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

function Beats.EmitForNearbyGroups(eventName, basePayload, now, radius, maxGroups)
    now = nowMs(now)
    basePayload = type(basePayload) == "table" and basePayload or {}
    local groups
    if basePayload.x ~= nil and basePayload.y ~= nil and basePayload.usePlayerProximity ~= true then
        groups = findCalmGroupsNearPoint(basePayload.x, basePayload.y, radius or 28, now, maxGroups or 3, basePayload.allowAlerted == true)
    else
        groups = findCalmGroupsNearPlayer(now, maxGroups or 3, radius or 20, basePayload.allowAlerted == true)
    end
    if #groups == 0 then return false, "no_calm_speaker", 0 end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local emitted = 0
    local firstTid = nil
    for gi = 1, #groups do
        local rawMembers = groups[gi].members
        local members = rawMembers
        if Dir and type(Dir.ResolveVoiceProfile) == "function" and #rawMembers > 1 then
            local ranked = {}
            for mi = 1, #rawMembers do
                local m = rawMembers[mi]
                local profile = Dir.ResolveVoiceProfile(m, now)
                ranked[mi] = {
                    member = m,
                    chattiness = (profile and profile.chattiness) or 1.0,
                    id = tostring(m and m.id or ""),
                }
            end
            sortList(ranked, compareChattinessEntry)
            members = {}
            for mi = 1, #ranked do members[mi] = ranked[mi].member end
        end
        local a, b, c = members[1], members[2], members[3]
        if a then
            if basePayload.x and basePayload.y then
                faceLiveNPC(a, basePayload.x, basePayload.y)
                if b then faceLiveNPC(b, basePayload.x, basePayload.y) end
                if c then faceLiveNPC(c, basePayload.x, basePayload.y) end
            end
            local payload = {}
            for k, v in pairs(basePayload) do payload[k] = v end
            payload.anchor = a
            payload.speaker = a
            payload.partner = b
            payload.third = c
            payload.openingDelayMs = (gi - 1) * 1800
            payload.groupIndex = gi
            local ok, tid = Beats.Emit(eventName, payload, now)
            if ok then
                emitted = emitted + 1
                if not firstTid then firstTid = tid end
                if Dir and type(Dir.RecordStoryMoment) == "function" then
                    if eventName == "environment.house_alarm_ended" then
                        Dir.RecordStoryMoment(groups[gi].teamKey, {
                            kind = "house_alarm_ended",
                            topic = "post_alarm",
                            actorId = a.id,
                            salience = 76,
                            valence = -1,
                            ttlMs = 300000,
                        }, now)
                    elseif eventName == "environment.helicopter_ended" then
                        Dir.RecordStoryMoment(groups[gi].teamKey, {
                            kind = "chopper_ended",
                            topic = "post_chopper",
                            actorId = a.id,
                            salience = 84,
                            valence = -1,
                            ttlMs = 360000,
                        }, now)
                    end
                end
            end
        end
    end
    return emitted > 0, firstTid or "no_beat_selected", emitted
end

local function tryStartHelicopterSession(storyID, topic, payload)
    local svc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if not svc or type(svc.StartCircle) ~= "function" then return false end
    local a = payload.anchor or payload.speaker
    if type(a) ~= "table" or a.alive == false then return false end
    local parts = { a }
    if type(payload.partner) == "table" and payload.partner.alive ~= false then
        parts[#parts + 1] = payload.partner
    end
    if type(payload.third) == "table" and payload.third.alive ~= false then
        parts[#parts + 1] = payload.third
    end
    local ok = svc.StartCircle({
        storyID = storyID,
        topic = topic,
        subject = "HELICOPTER",
        urgent = true,
        maxTurns = 4,
        participants = parts,
        location = payload.locationLabel or a.roomName or a.zoneName or "nearby",
        tokens = {
            ["scene.location"] = payload.locationLabel or a.roomName or a.zoneName or "nearby",
        },
    })
    return ok == true
end

Beats.RegisterHook("environment.helicopter_start", {
    eventTypes = { "environment.helicopter_start" },
    priority = 46,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        if type(a) ~= "table" or a.alive == false then return nil end
        if tryStartHelicopterSession("convo.event.helicopter_start", "helicopter_event", payload) then
            return nil
        end
        return Beats.BuildWorldThread(a, payload.partner, {
            refPrefix = "world:chopper_start:" .. tostring(payload.groupIndex or 1),
            lane = "scene",
            sceneKey = "scene:helicopter_start:" .. tostring(payload.groupIndex or 1),
            sceneLockMs = 15000,
            sceneMinPriority = 75,
            family = "world_chopper_start",
            poolID = "semantic.world.chopper.react",
            eventType = "world_event_beat",
            domain = "world",
            channel = "world",
            topic = "helicopter_event",
            openAct = "WARN",
            replyAct = "REACT",
            openRole = "chopper_start_open",
            replyRole = "chopper_start_reply",
            chimeRole = "chopper_start_chime",
            third = payload.third,
            openingDelayMs = payload.openingDelayMs,
            priority = 46,
            delayMs = 950,
            chimeDelayMs = 2100,
            offerIDs = (not payload.partner) and { "alarm.move_out", "alarm.hold_ground" } or nil,
        })
    end,
})

Beats.RegisterHook("environment.helicopter_ended", {
    eventTypes = { "environment.helicopter_ended" },
    priority = 44,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        if type(a) ~= "table" or a.alive == false then return nil end
        if tryStartHelicopterSession("convo.event.helicopter_ended", "helicopter_ended", payload) then
            return nil
        end
        return Beats.BuildWorldThread(a, payload.partner, {
            refPrefix = "world:chopper_ended:" .. tostring(payload.groupIndex or 1),
            lane = "scene",
            sceneKey = "scene:helicopter_ended:" .. tostring(payload.groupIndex or 1),
            sceneLockMs = 12000,
            sceneMinPriority = 75,
            family = "world_chopper_ended",
            poolID = "semantic.world.chopper.react",
            eventType = "world_event_beat",
            domain = "world",
            channel = "world",
            topic = "helicopter_ended",
            openAct = "REACT",
            replyAct = "REACT",
            openRole = "chopper_ended_open",
            replyRole = "chopper_ended_reply",
            chimeRole = "chopper_ended_chime",
            third = payload.third,
            openingDelayMs = payload.openingDelayMs,
            priority = 44,
            delayMs = 1050,
            chimeDelayMs = 2250,
        })
    end,
})

Beats.RegisterHook("ambient.chopper_shelter.enter", {
    eventTypes = { "ambient.chopper_shelter.enter" },
    priority = 45,
    cooldownMs = 45000,
    evaluate = function(_, payload, ctx)
        local a = payload.speaker or payload.anchor
        if type(a) ~= "table" or a.alive == false then return nil end
        local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
        if b == a then b = nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "chopper_shelter_enter",
            family = "ambient_chopper_shelter_enter",
            poolID = "semantic.ambient.chopper_shelter.enter",
            eventType = "ambient_chopper_shelter_enter",
            domain = "world",
            topic = "chopper_shelter",
            openRole = "open",
            replyRole = "reply",
            priority = 45,
        })
    end,
})

Beats.RegisterHook("ambient.chopper_shelter.clear", {
    eventTypes = { "ambient.chopper_shelter.clear" },
    priority = 43,
    cooldownMs = 45000,
    evaluate = function(_, payload, ctx)
        local a = payload.speaker or payload.anchor
        if type(a) ~= "table" or a.alive == false then return nil end
        local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
        if b == a then b = nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "chopper_shelter_clear",
            family = "ambient_chopper_shelter_clear",
            poolID = "semantic.ambient.chopper_shelter.clear",
            eventType = "ambient_chopper_shelter_clear",
            domain = "world",
            topic = "chopper_shelter",
            openRole = "open",
            replyRole = "reply",
            priority = 43,
        })
    end,
})

Beats.RegisterHook("ambient.rain_shelter.enter", {
    eventTypes = { "ambient.rain_shelter.enter" },
    priority = 32,
    cooldownMs = 90000,
    evaluate = function(_, payload, ctx)
        local a = payload.speaker or payload.anchor
        if type(a) ~= "table" or a.alive == false then return nil end
        local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
        if b == a then b = nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "rain_shelter_enter",
            family = "ambient_rain_shelter_enter",
            poolID = "semantic.ambient.rain_shelter.enter",
            eventType = "ambient_rain_shelter_enter",
            domain = "weather",
            topic = "rain_shelter",
            openRole = "open",
            replyRole = "reply",
            priority = 32,
        })
    end,
})

Beats.RegisterHook("ambient.rain_shelter.clear", {
    eventTypes = { "ambient.rain_shelter.clear" },
    priority = 32,
    cooldownMs = 90000,
    evaluate = function(_, payload, ctx)
        local a = payload.speaker or payload.anchor
        if type(a) ~= "table" or a.alive == false then return nil end
        local _, b = findCalmSpeakerNearPoint(a.x, a.y, 10, ctx.now)
        if b == a then b = nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "rain_shelter_clear",
            family = "ambient_rain_shelter_clear",
            poolID = "semantic.ambient.rain_shelter.clear",
            eventType = "ambient_rain_shelter_clear",
            domain = "weather",
            topic = "rain_shelter",
            openRole = "open",
            replyRole = "reply",
            priority = 32,
        })
    end,
})

Beats.RegisterHook("ambient.world_event.react", {
    eventTypes = { "ambient.world_event.react" },
    priority = 42,
    cooldownMs = 45000,
    evaluate = function(_, payload)
        local a = payload.speaker or payload.anchor
        local b = payload.partner
        if type(a) ~= "table" or a.alive == false then return nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "world_event_react",
            family = "ambient_world_event_react",
            poolID = "semantic.ambient.world_event.react",
            eventType = "ambient_world_event_react",
            domain = "world",
            topic = tostring(payload.topic or "world_event"),
            openRole = "open",
            replyRole = "reply",
            priority = 42,
        })
    end,
})

Beats.RegisterHook("ambient.player_sight", {
    eventTypes = { "ambient.player_sight" },
    priority = 36,
    cooldownMs = 60000,
    evaluate = function(_, payload)
        local a = payload.speaker or payload.anchor
        if type(a) ~= "table" or a.alive == false then return nil end
        return Beats.BuildWorldThread(a, nil, {
            refPrefix = "player_sight",
            family = "ambient_player_sight",
            poolID = "semantic.ambient.player_sight",
            eventType = "ambient_player_sight",
            domain = "social",
            topic = tostring(payload.topic or "unarmed"),
            priority = 36,
            tokens = payload.playerName and { ["listener.name"] = payload.playerName } or nil,
        })
    end,
})

local META_AMBIENT_TOPICS = {
    MetaAssaultRifle1 = "meta_gunshot",
    MetaPistol1 = "meta_gunshot",
    MetaPistol2 = "meta_gunshot",
    MetaPistol3 = "meta_gunshot",
    MetaShotgun1 = "meta_gunshot",
    MetaScream = "meta_scream",
    chopper = "helicopter_event",
}

local function isAnyPlayerWithin(x, y, maxDist)
    local core = PNC.Core
    if not core or type(core.ForEachPlayer) ~= "function" then return false end
    local rSq = (tonumber(maxDist) or 700) ^ 2
    local near = false
    core.ForEachPlayer(function(p)
        if near or not p then return end
        local px = p.getX and tonumber(p:getX())
        local py = p.getY and tonumber(p:getY())
        if px and py then
            local dx, dy = px - x, py - y
            if (dx * dx + dy * dy) <= rSq then near = true end
        end
    end)
    return near
end

-- Event-driven world-event reaction (zero polling): nearby calm NPCs turn
-- toward gunshots/screams/chopper/road stories, acquire the WorldKnowledge fact
-- so they remember it in dialogue, and emit one group-deduped Dialogue beat.
function Beats.OnWorldEventNearNPCs(eventSpec, now)
    local audit = type(Beats.IsAuditEnabled) == "function" and Beats.IsAuditEnabled() == true
    if type(eventSpec) ~= "table" then return false end
    now = nowMs(now)
    local x = tonumber(eventSpec.x)
    local y = tonumber(eventSpec.y)
    if not x or not y then return false end
    local a, b
    if eventSpec.usePlayerProximity == true then
        if not isAnyPlayerWithin(x, y, tonumber(eventSpec.hearingRadius) or 700) then
            if audit then
                Beats.AuditLog("world_event_near_npcs", {
                    "topic=" .. tostring(eventSpec.topic or "world_event"),
                    "x=" .. tostring(math.floor(x)),
                    "y=" .. tostring(math.floor(y)),
                    "ok=false",
                    "reason=out_of_hearing_radius",
                })
            end
            return false
        end
        a, b = findCalmSpeakerNearPlayer(now)
        if not a and eventSpec.allowFollowingWitnesses == true
            and type(Beats.GetPlayerBubbleWitnesses) == "function"
        then
            local witnesses = Beats.GetPlayerBubbleWitnesses(now, 18) or {}
            for i = 1, #witnesses do
                local w = witnesses[i]
                local rt = type(w) == "table" and type(w.runtime) == "table" and w.runtime or nil
                local inCombat = rt and (rt.combatTarget ~= nil or rt.target ~= nil or now < (tonumber(rt.inCombatUntil) or 0))
                if type(w) == "table" and w.alive ~= false and not inCombat then
                    if not a then
                        a = w
                    elseif not b and w ~= a then
                        b = w
                        break
                    end
                end
            end
        end
    else
        a, b = findCalmSpeakerNearPoint(x, y, tonumber(eventSpec.radius) or 28, now)
    end
    if not a then
        if audit then
            Beats.AuditLog("world_event_near_npcs", {
                "topic=" .. tostring(eventSpec.topic or "world_event"),
                "x=" .. tostring(math.floor(x)),
                "y=" .. tostring(math.floor(y)),
                "ok=false",
                "reason=no_calm_speaker",
            })
        end
        return false
    end
    faceLiveNPC(a, x, y)
    if b then faceLiveNPC(b, x, y) end
    local wkg = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if wkg and type(wkg.Acquire) == "function" and eventSpec.factID then
        wkg.Acquire(a.actorID or a.id, eventSpec.factID, { provenance = "environmental" })
        if b then
            wkg.Acquire(b.actorID or b.id, eventSpec.factID, { provenance = "environmental" })
        end
    end
    local ok, res = Beats.Emit("ambient.world_event.react", {
        speaker = a,
        partner = b,
        topic = eventSpec.topic or "world_event",
        x = x,
        y = y,
    }, now)
    if audit then
        Beats.AuditLog("world_event_near_npcs", {
            "topic=" .. tostring(eventSpec.topic or "world_event"),
            "x=" .. tostring(math.floor(x)),
            "y=" .. tostring(math.floor(y)),
            "anchor=" .. tostring(a.id or ""),
            "partner=" .. tostring(b and b.id or "nil"),
            "ok=" .. tostring(ok == true),
            "result=" .. tostring(res or "nil"),
        })
    end
    return ok, res
end

local META_CATEGORY_TOPICS = {
    scream = "meta_scream",
    gunshot = "meta_gunshot",
    helicopter = "helicopter_event",
}

local function resolveMetaAmbientTopic(name, category)
    local raw = tostring(name or "")
    local exact = META_AMBIENT_TOPICS[raw]
    if exact then return exact end
    local catTopic = META_CATEGORY_TOPICS[tostring(category or "")]
    if catTopic then return catTopic end
    local lower = string.lower(raw)
    if lower == "" then return nil end
    if string.find(lower, "scream", 1, true)
        or string.find(lower, "eaten", 1, true)
        or string.find(lower, "woman", 1, true)
    then
        return "meta_scream"
    end
    if string.find(lower, "gun", 1, true)
        or string.find(lower, "shot", 1, true)
        or string.find(lower, "pistol", 1, true)
        or string.find(lower, "rifle", 1, true)
    then
        return "meta_gunshot"
    end
    if string.find(lower, "chopper", 1, true)
        or string.find(lower, "heli", 1, true)
    then
        return "helicopter_event"
    end
    return nil
end

local okMetaRouter, MetaEventRouter = pcall(require, "PNC/ConvoEngine/Beats/PNC_SemanticMetaEventRouter")
if not okMetaRouter or type(MetaEventRouter) ~= "table" then
    MetaEventRouter = PNC.ConvoEngine and PNC.ConvoEngine.MetaEventRouter or nil
end

local function onMetaAmbientSound(name, x, y, category)
    if MetaEventRouter and type(MetaEventRouter.HandleAmbientMetaSound) == "function" then
        return MetaEventRouter.HandleAmbientMetaSound(name, x, y, category)
    end
    local topic = resolveMetaAmbientTopic(name, category)
    if not topic then return end
    Beats.OnWorldEventNearNPCs({
        topic = topic,
        x = x,
        y = y,
        hearingRadius = 700,
        usePlayerProximity = true,
        allowFollowingWitnesses = true,
    }, nil)
end

local engineSignals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
if not engineSignals then
    local ok, mod = pcall(require, "PsychopatzCore/Events/PC_EngineSignals")
    if ok and type(mod) == "table" then engineSignals = mod end
end
if engineSignals and type(engineSignals.Subscribe) == "function"
    and not Beats._MetaAmbientSoundHooked
then
    engineSignals.Subscribe("AMBIENT_META", "pnc.dialogue_beats.ambient_meta", function(sig)
        if type(sig) ~= "table" then return end
        onMetaAmbientSound(sig.soundName, sig.x, sig.y, sig.category)
    end, 30)
    Beats._MetaAmbientSoundHooked = true
end

return Beats
