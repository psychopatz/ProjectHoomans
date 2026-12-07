-- Domain-neutral semantic speech presentation transport.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.Semantics = PNC.Semantics or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/Semantics/PNC_SemanticSpeechTransport_Resolve"

local Transport = PNC.Semantics.SpeechTransport or {}
PNC.Semantics.SpeechTransport = Transport

Transport.VERSION = 1
Transport.SceneLocksByKey = Transport.SceneLocksByKey or {}
Transport.SceneLockByNPC = Transport.SceneLockByNPC or {}

local finite = Transport.Finite
local cleanText = Transport.CleanText
local copyShallow = Transport.CopyShallow
local playerKey = Transport.PlayerKey
local canHear = Transport.CanHear
local reserveNeutralCooldown = Transport.ReserveNeutralCooldown

local function pruneExpiredSceneLock(npcId, now)
    local lock = Transport.SceneLockByNPC[npcId]
    if type(lock) ~= "table" then return nil end
    local exp = tonumber(lock.expiresAtMs) or 0
    if exp > 0 and now >= exp then
        Transport.ReleaseSceneLock(lock.sceneKey)
        return nil
    end
    return lock
end

---Acquires an exclusive speech scene lock on participating NPC IDs so ambient,
---looting, work, or lower-priority observation beats cannot bleed over an
---active specialized scene (e.g. looter hold-up, surrender mercy, helicopter).
function Transport.AcquireSceneLock(sceneKey, npcIds, opts)
    local key = cleanText(sceneKey)
    if not key or type(npcIds) ~= "table" then return false end
    opts = type(opts) == "table" and opts or {}
    local core = PNC.Core
    local now = finite(opts.now) or (core and type(core.Now) == "function" and finite(core.Now())) or 0
    local ttlMs = math.max(1000, tonumber(opts.ttlMs) or 15000)
    local expiresAtMs = tonumber(opts.expiresAtMs) or (now + ttlMs)

    if Transport.SceneLocksByKey[key] then
        Transport.ReleaseSceneLock(key)
    end

    local lock = {
        sceneKey = key,
        ownerFamily = cleanText(opts.ownerFamily),
        ownerTopic = cleanText(opts.ownerTopic),
        minPriority = tonumber(opts.minPriority) or 95,
        acquiredAtMs = now,
        expiresAtMs = expiresAtMs,
        npcIds = {},
    }
    for i = 1, #npcIds do
        local id = cleanText(npcIds[i])
        if id then
            lock.npcIds[#lock.npcIds + 1] = id
            Transport.SceneLockByNPC[id] = lock
        end
    end
    if #lock.npcIds == 0 then return false end
    Transport.SceneLocksByKey[key] = lock
    return true
end

function Transport.ReleaseSceneLock(sceneKey)
    local key = cleanText(sceneKey)
    if not key then return false end
    local lock = Transport.SceneLocksByKey[key]
    if type(lock) ~= "table" then return false end
    for i = 1, #(lock.npcIds or {}) do
        local id = lock.npcIds[i]
        if Transport.SceneLockByNPC[id] == lock then
            Transport.SceneLockByNPC[id] = nil
        end
    end
    Transport.SceneLocksByKey[key] = nil
    return true
end

function Transport.GetActiveSceneLock(npcId, now)
    local id = cleanText(npcId)
    if not id then return nil end
    local core = PNC.Core
    now = finite(now) or (core and type(core.Now) == "function" and finite(core.Now())) or 0
    return pruneExpiredSceneLock(id, now)
end

function Transport.ResetSceneLocks()
    Transport.SceneLocksByKey = {}
    Transport.SceneLockByNPC = {}
end

local function logTransportAudit(diag, eventName, fields)
    local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
    if beats and type(beats.AuditLog) == "function" then
        return beats.AuditLog(eventName, fields)
    end
    local fn = diag and diag.LogBeatsAudit or nil
    if type(fn) == "function" then
        return fn(eventName, fields)
    end
    return false
end

function Transport.Deliver(rec, now, opts)
    if type(rec) ~= "table" or rec.alive == false or rec.id == nil then return 0 end
    opts = type(opts) == "table" and opts or {}
    local core, net = PNC.Core, PNC.Network
    if not (core and core.ForEachPlayer and net and net.SendConversationRelationshipForNPC) then
        return 0
    end

    now = finite(now) or (type(core.Now) == "function" and finite(core.Now())) or 0
    local npcId = tostring(rec.id)
    local ref = cleanText(opts.eventRef or opts.eventID)
    if not ref then return 0 end

    local lane = (opts.lane == "scene") and "scene" or "beat"
    local ev = cleanText(opts.eventType) or (lane == "scene" and "semantic_scene" or "social_beat")
    local domain = cleanText(opts.domain or opts.topic) or (lane == "scene" and "scene" or "social")
    local topic = cleanText(opts.topic) or domain
    local channel = cleanText(opts.channel) or domain
    local pres = opts.presentationClass or "BARK"
    local fam = opts.family or (lane == "scene" and "semantic_scene" or "semantic_beat")
    local pri = tonumber(opts.priority) or (lane == "scene" and 80 or 40)

    -- Scene Speech Lock gate (O(1) per delivery): prevent unrelated ambient,
    -- looting, work, or observation beats from overwriting an active scene.
    local activeLock = pruneExpiredSceneLock(npcId, now)
    if activeLock then
        local sameOwner = (opts.sceneKey ~= nil and tostring(opts.sceneKey) == activeLock.sceneKey)
            or (activeLock.ownerFamily ~= nil and (fam == activeLock.ownerFamily or ev == activeLock.ownerFamily))
            or (activeLock.ownerTopic ~= nil and (topic == activeLock.ownerTopic or domain == activeLock.ownerTopic))
        local urgentOverride = pri >= (tonumber(activeLock.minPriority) or 95)
        if not sameOwner and not urgentOverride then
            local diag = PNC.PerformanceScalingDiagnostics
            if lane == "beat" and diag ~= nil and diag.BeatsAuditEnabled == true then
                logTransportAudit(diag, "transport_drop", {
                    "npc=" .. npcId,
                    "eventType=" .. tostring(ev),
                    "poolID=" .. tostring(opts.poolID or "nil"),
                    "reason=scene_lock_active:" .. tostring(activeLock.sceneKey),
                })
            end
            return 0
        end
    end
    local cd = math.max(0, tonumber(opts.cooldownMs) or 1500)
    local famCd = math.max(0, tonumber(opts.familyCooldownMs) or cd)
    local tid = (lane == "beat") and (cleanText(opts.threadID) or ref) or nil
    local sid = (lane == "scene") and (cleanText(opts.sceneID) or ref) or nil
    local convID = cleanText(opts.conversationID) or (lane == "scene" and sid or nil)
    local cCds = opts.clientCooldowns or Transport.DefaultCooldowns(2500, 2500, 700)
    local streamKey = cleanText(opts.streamKey) or (channel .. ":" .. npcId)
    local acousticClass = cleanText(opts.acousticClass)
    local isShout = (acousticClass == "shout") or (pri >= 60)
    local witnessRadius = tonumber(opts.witnessRadius)
        or (isShout and 22 or (acousticClass == "whisper" and 8 or 14))
    local hearOpts = { priority = pri, acousticClass = acousticClass }
    local tts = opts.tts ~= false
    local act = opts.act or "REACT"
    local sent = 0
    local diag = PNC.PerformanceScalingDiagnostics
    local beatAudit = lane == "beat" and diag ~= nil and diag.BeatsAuditEnabled == true
    local playerCount = 0

    core.ForEachPlayer(function(p)
        playerCount = playerCount + 1
        if type(opts.audienceFilter) == "function" then
            if opts.audienceFilter(p, rec) ~= true then
                if beatAudit then
                    logTransportAudit(diag, "transport_drop", {
                        "npc=" .. npcId,
                        "eventType=" .. tostring(ev),
                        "poolID=" .. tostring(opts.poolID or "nil"),
                        "reason=audience_filter",
                    })
                end
                return
            end
        else
            local heard, hearDropCode = canHear(p, rec, witnessRadius, hearOpts)
            if not heard then
                if beatAudit then
                    local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
                    if beats and type(beats.RecordDrop) == "function" then
                        beats.RecordDrop(tostring(hearDropCode or "CAN_HEAR_RANGE"))
                    end
                    local px = p and p.getX and finite(p:getX())
                    local py = p and p.getY and finite(p:getY())
                    local pz = p and p.getZ and finite(p:getZ())
                    local nx, ny, nz = finite(rec.x), finite(rec.y), finite(rec.z)
                    local dist = (px and py and nx and ny)
                        and math.floor(math.sqrt((px - nx) * (px - nx) + (py - ny) * (py - ny)) * 10 + 0.5) / 10
                        or -1
                    local zDiff = (pz and nz) and math.abs(pz - nz) or -1
                    logTransportAudit(diag, "transport_drop", {
                        "npc=" .. npcId,
                        "eventType=" .. tostring(ev),
                        "poolID=" .. tostring(opts.poolID or "nil"),
                        "reason=can_hear_false",
                        "dropCode=" .. tostring(hearDropCode or "CAN_HEAR_RANGE"),
                        "dist=" .. tostring(dist),
                        "witnessRadius=" .. tostring(witnessRadius),
                        "zDiff=" .. tostring(zDiff),
                    })
                end
                return
            end
        end
        local aud = playerKey(p)
        if not aud then
            if beatAudit then
                logTransportAudit(diag, "transport_drop", {
                    "npc=" .. npcId,
                    "eventType=" .. tostring(ev),
                    "reason=no_player_key",
                })
            end
            return
        end
        if type(opts.preDeliver) == "function" then
            if opts.preDeliver(rec, aud, now, opts) ~= true then
                if beatAudit then
                    logTransportAudit(diag, "transport_drop", {
                        "npc=" .. npcId,
                        "eventType=" .. tostring(ev),
                        "aud=" .. tostring(aud),
                        "reason=pre_deliver_false",
                    })
                end
                return
            end
        elseif not reserveNeutralCooldown(streamKey, fam, npcId, aud, now, cd, famCd) then
            if beatAudit then
                local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
                if beats and type(beats.RecordDrop) == "function" then
                    beats.RecordDrop("COOLDOWN_TRANSPORT")
                end
                logTransportAudit(diag, "transport_drop", {
                    "npc=" .. npcId,
                    "eventType=" .. tostring(ev),
                    "aud=" .. tostring(aud),
                    "streamKey=" .. tostring(streamKey),
                    "family=" .. tostring(fam),
                    "reason=COOLDOWN",
                })
            end
            return
        end

        local ctx = copyShallow(opts.context)
        ctx.eventType = ctx.eventType or ev
        ctx.eventRef = ctx.eventRef or ref
        ctx.presentationClass = ctx.presentationClass or pres
        ctx.lane = lane
        ctx.domain = ctx.domain or domain
        ctx.topic = ctx.topic or topic
        if lane == "beat" then
            ctx.threadID = ctx.threadID or tid
            if ctx.transient == nil then ctx.transient = true end
        else
            ctx.sceneID = ctx.sceneID or sid
        end

        local responsePlanID = opts.responsePlanID or ctx.responsePlanID
        local realizationID = opts.realizationID or ctx.realizationID
        local poolID = opts.poolID or ctx.poolID
        local realizationFamily = opts.realizationFamily or ctx.realizationFamily
        local flowID = opts.flowID or ctx.flowID
        local hasReplyOffers = type(opts.offerIDs) == "table" and #opts.offerIDs > 0
        local observerOnly
        if opts.observerOnly ~= nil then
            observerOnly = opts.observerOnly == true
        else
            observerOnly = not hasReplyOffers
        end
        local recipientKind = opts.recipientKind or (observerOnly and "npc" or "player")
        local ok = net.SendConversationRelationshipForNPC(p, npcId, ev, {
            lightweightBark = opts.lightweightBark == true or (opts.lightweightBark == nil and lane ~= "scene"),
            source = ev,
            eventID = ref,
            eventRef = ref,
            npcID = npcId,
            meaningful = opts.meaningful == true,
            transientInteraction = lane ~= "scene",
            interactionTTLHours = 10 / 3600,
            responsePlanID = responsePlanID,
            realizationID = realizationID,
            poolID = poolID,
            realizationFamily = realizationFamily,
            flowID = flowID,
            factRefs = opts.factRefs,
            offerIDs = opts.offerIDs,
            semanticEventFacts = opts.semanticEventFacts,
            ambientFlavor = {
                observerOnly = observerOnly,
                recipientKind = recipientKind,
                eventID = ref,
                eventRef = ref,
                lane = lane,
                threadID = tid,
                sceneID = sid,
                conversationID = convID,
                speechEventID = opts.speechEventID or ("semantic." .. channel .. "." .. ev),
                text = opts.text,
                semanticOwned = true,
                eventType = ev,
                act = act,
                topic = topic,
                domain = domain,
                responsePlanID = responsePlanID,
                realizationID = realizationID,
                poolID = poolID,
                realizationFamily = realizationFamily,
                flowID = flowID,
                factRefs = opts.factRefs or {},
                offerIDs = opts.offerIDs or {},
                semanticEventFacts = opts.semanticEventFacts,
                family = fam,
                priority = pri,
                weight = tonumber(opts.weight) or (lane == "scene" and 100 or 0.25),
                llmEligible = opts.llmEligible == true,
                memoryEligible = opts.memoryEligible == true,
                npcID = npcId,
                mergeKey = opts.mergeKey or (ref .. ":" .. npcId),
                ttlMs = tonumber(opts.ttlMs) or 9000,
                holdMs = opts.holdMs,
                interrupt = opts.interrupt == true,
                cooldowns = cCds,
                presentationState = { tts = tts, interrupt = opts.interrupt == true },
                context = ctx,
                presentationClass = pres,
                source = {
                    kind = "semantic_speech", channel = channel, lane = lane,
                    topic = topic, domain = domain, eventType = ev,
                    sceneID = sid, threadID = tid, sessionID = sid, priority = pri,
                },
            },
        }) == true

        if type(opts.postDeliver) == "function" then
            opts.postDeliver(ok, rec, aud, now, opts)
        end
        if ok then
            sent = sent + 1
            if beatAudit then
                local beats = PNC.Semantics and PNC.Semantics.DialogueBeats or nil
                if beats then
                    if type(beats.RecordFunnel) == "function" then
                        beats.RecordFunnel("acousticListeners", 1)
                        beats.RecordFunnel("serverSent", 1)
                    end
                    if type(beats.RecordDeliveryOrigin) == "function" then
                        beats.RecordDeliveryOrigin({
                            eventID = ref,
                            eventType = ev,
                            lane = lane,
                            channel = channel,
                            sourceKind = "semantic_speech",
                            speakerId = npcId,
                            text = opts.text,
                        })
                    end
                end
                local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
                local deliveryMode = (role and type(role.IsLocalPlayer) == "function" and role.IsLocalPlayer(p))
                    and "LOOPBACK_QUEUED" or "SOCKET_SENT"
                logTransportAudit(diag, "transport_deliver", {
                    "npc=" .. npcId,
                    "eventType=" .. tostring(ev),
                    "aud=" .. tostring(aud),
                    "delivery=" .. deliveryMode,
                })
            end
        elseif beatAudit then
            logTransportAudit(diag, "transport_drop", {
                "npc=" .. npcId,
                "eventType=" .. tostring(ev),
                "aud=" .. tostring(aud),
                "reason=network_send_false",
            })
        end
    end)

    if sent > 0 then
        local dir = PNC.Semantics and PNC.Semantics.ConversationDirector or nil
        if dir and type(dir.RecordRecentRealization) == "function" then
            if opts.realizationID ~= nil and tostring(opts.realizationID) ~= "" then
                dir.RecordRecentRealization(npcId, tostring(opts.realizationID))
            end
            if type(opts.text) == "string" and opts.text ~= "" then
                dir.RecordRecentRealization(npcId, opts.text)
            end
        end
    end

    if beatAudit and playerCount == 0 then
        logTransportAudit(diag, "transport_drop", {
            "npc=" .. npcId,
            "eventType=" .. tostring(ev),
            "reason=no_players",
        })
    end

    return sent
end

local _singlePlayerTarget = nil
local function matchSinglePlayer(p)
    return p == _singlePlayerTarget
end

-- Single-player convenience entry for emitters that already resolved their target
-- player (CombatReactionService, SocialGreeting, SocialEventHooks) so they still
-- share acoustic CanHear, recent-line LRU, bubble-floor reservation, and BeatsAudit.
function Transport.DeliverToPlayer(player, rec, now, opts)
    if player == nil or type(rec) ~= "table" then return 0 end
    opts = type(opts) == "table" and copyShallow(opts) or {}
    if opts.checkCanHear ~= false and not canHear(player, rec, opts.witnessRadius, opts) then
        local diag = PNC.PerformanceScalingDiagnostics
        if diag and diag.BeatsAuditEnabled == true then
            logTransportAudit(diag, "transport_drop", {
                "npc=" .. tostring(rec.id or ""),
                "eventType=" .. tostring(opts.eventType or "social_beat"),
                "reason=can_hear_false",
            })
        end
        return 0
    end
    local prev = _singlePlayerTarget
    _singlePlayerTarget = player
    opts.audienceFilter = matchSinglePlayer
    local sent = Transport.Deliver(rec, now, opts)
    _singlePlayerTarget = prev
    return sent
end

return Transport
