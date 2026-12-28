-- World beat thread plan builder and dynamic responder resolver for DialogueBeats.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Threads = {}

function Threads.attach(Beats, findNearestPlayerName)
    function Beats.BuildDynamicResponderResolver(spec)
        spec = type(spec) == "table" and spec or {}
        local maxDynamicTurns = math.max(1, tonumber(spec.maxDynamicTurns) or 1)
        local emittedDynamic = 0
        return function(thread, now)
            if emittedDynamic >= maxDynamicTurns then return nil end
            local lastSpk = type(thread) == "table" and thread.lastSpeaker or nil
            if type(lastSpk) ~= "table" or lastSpk.x == nil or lastSpk.y == nil then return nil end
            local sp = PNC and PNC.SpatialIndex
            if not sp or type(sp.QueryNPCs) ~= "function" then return nil end
            local near = sp.QueryNPCs(tonumber(lastSpk.x), tonumber(lastSpk.y), tonumber(spec.radius) or 12) or {}
            local candidates = {}
            local byID = {}
            local lz = tonumber(lastSpk.z) or 0
            for i = 1, #near do
                local cand = near[i]
                local rt = type(cand) == "table" and type(cand.runtime) == "table" and cand.runtime or nil
                if type(cand) == "table" and cand.id ~= nil and tostring(cand.id) ~= tostring(lastSpk.id)
                    and cand.alive ~= false and (not rt or (rt.target == nil and rt.attackAction == nil))
                    and math.abs((tonumber(cand.z) or 0) - lz) < 1
                then
                    local cid = tostring(cand.id)
                    byID[cid] = cand
                    local candRels = (type(cand.social) == "table" and type(cand.social.relationships) == "table" and cand.social.relationships)
                        or cand.relationships
                        or nil
                    candidates[#candidates + 1] = {
                        id = cand.id,
                        name = cand.name or cand.fullName,
                        alive = true,
                        socialStyle = cand.socialStyle,
                        personality = cand.personality,
                        relationships = candRels,
                        isInjured = cand.isInjured == true or cand.injured == true,
                    }
                end
            end
            if #candidates == 0 then return nil end
            local best = nil
            local CoreFloor = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConversationFloor or nil
            if CoreFloor and type(CoreFloor.ResolveTurn) == "function" then
                local floorGroup = tostring(thread and (thread.groupKey or thread.threadID) or "beat_dyn")
                local resolved = CoreFloor.ResolveTurn(floorGroup, candidates, {
                    intent = spec.replyAct or "REACT",
                    subject = spec.topic or "world_event",
                }, nil, { allowInterjection = false })
                if resolved and resolved.primaryID ~= nil then
                    best = byID[tostring(resolved.primaryID)]
                end
            end
            if not best then
                best = byID[tostring(candidates[1].id)]
            end
            if not best then return nil end
            emittedDynamic = emittedDynamic + 1
            local act = spec.replyAct or "REACT"
            local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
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
        local audSvc = PNC and PNC.ConvoEngine and PNC.ConvoEngine.AudienceContext or nil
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
            local transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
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
end

return Threads
