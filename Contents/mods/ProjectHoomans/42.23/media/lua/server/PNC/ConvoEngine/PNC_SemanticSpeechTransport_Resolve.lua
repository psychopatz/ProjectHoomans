-- Domain-neutral semantic speech realization and token formatting helpers.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Transport = PNC.ConvoEngine.SpeechTransport or {}
PNC.ConvoEngine.SpeechTransport = Transport

local TokenFormatter = PNC.ConvoEngine.TokenFormatter
    or require "PNC/ConvoEngine/TokenFormatter"
local Lexicon = PNC.ConvoEngine.Lexicon
    or require "PNC/ConvoEngine/Lexicon"
local GrammarJoin = PNC.ConvoEngine.GrammarJoin
    or require "PNC/ConvoEngine/GrammarJoin"
local ActorProfile = PNC.ConvoEngine.ActorDialogueProfile
    or require "PNC/ConvoEngine/ActorDialogueProfile"

local MAX_COOLDOWN_KEYS = 256
local sr = nil
local streamCooldowns, streamOrder = {}, {}
local familyCooldowns, familyOrder = {}, {}

local function finite(v)
    v = tonumber(v)
    if v == nil or v ~= v or v == math.huge or v == -math.huge then return nil end
    return v
end
Transport.Finite = finite

local function cleanText(v)
    if v == nil then return nil end
    if GrammarJoin and type(GrammarJoin.CleanSurface) == "function" then
        return GrammarJoin.CleanSurface(v)
    end
    local s = tostring(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s ~= "" and s or nil
end
Transport.CleanText = cleanText

local function copyShallow(source)
    local out = {}
    if type(source) ~= "table" then return out end
    for k, v in pairs(source) do out[k] = v end
    return out
end
Transport.CopyShallow = copyShallow

function Transport.FirstTokenName(raw)
    return TokenFormatter.FirstTokenName(raw)
end

function Transport.FormatTokens(text, tokens)
    return TokenFormatter.Format(text, tokens)
end

function Transport.DefaultCooldowns(familyMs, speakerMs, ambientMs)
    return { familyMs = familyMs, speakerMs = speakerMs, ambientMs = ambientMs, mergeWindowMs = 0 }
end

function Transport.PlayerKey(p)
    if not p then return nil end
    if type(p.getOnlineID) == "function" then
        local v = p:getOnlineID()
        if v ~= nil then return tostring(v) end
    end
    if type(p.getUsername) == "function" then
        local v = p:getUsername()
        if v and v ~= "" then return tostring(v) end
    end
    return nil
end

local function coord(o, m)
    return (o and type(o[m]) == "function") and finite(o[m](o)) or nil
end

local function squareBuilding(sq)
    if sq == nil then return nil end
    if type(sq.getBuilding) == "function" then
        return sq:getBuilding()
    end
    if type(sq) == "table" then
        return sq.building
    end
    return nil
end

local function resolvePlayerBuilding(p)
    if p == nil then return nil end
    if type(p.getCurrentSquare) == "function" then
        return squareBuilding(p:getCurrentSquare())
    end
    if type(p) == "table" then
        if p.building ~= nil then return p.building end
        if p.square ~= nil then return squareBuilding(p.square) end
    end
    return nil
end

local function resolveSpeakerBuilding(rec, nx, ny, nz)
    if type(rec) ~= "table" then return nil end
    if rec.building ~= nil then return rec.building end
    local actor = rec.zombie or rec.actor or rec.isoPlayer or rec.body
    if actor == nil and rec.id ~= nil and PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function" then
        actor = PNC.Registry.GetLiveZombie(rec.id)
    end
    if actor ~= nil and type(actor.getCurrentSquare) == "function" then
        return squareBuilding(actor:getCurrentSquare())
    end
    if rec.square ~= nil then
        return squareBuilding(rec.square)
    end
    if type(getCell) == "function" then
        local cell = getCell()
        if cell ~= nil and type(cell.getGridSquare) == "function" then
            return squareBuilding(cell:getGridSquare(math.floor(nx), math.floor(ny), math.floor(nz)))
        end
    end
    return nil
end

function Transport.CanHear(p, rec, radius, opts)
    local px, py, pz = coord(p, "getX"), coord(p, "getY"), coord(p, "getZ")
    local nx, ny, nz = finite(rec and rec.x), finite(rec and rec.y), finite(rec and rec.z)
    if not px or not py or not pz or not nx or not ny or not nz then
        return false, "CAN_HEAR_COORDS"
    end
    local acousticClass = type(opts) == "table" and opts.acousticClass or nil
    local priority = type(opts) == "table" and tonumber(opts.priority) or 0
    local isShout = (acousticClass == "shout") or (priority >= 60)
    local isWhisper = (acousticClass == "whisper")
    local zDiff = math.abs(pz - nz)
    if isShout then
        if zDiff > 1 then return false, "CAN_HEAR_Z" end
    else
        if zDiff >= 1 then return false, "CAN_HEAR_Z" end
    end
    local baseRadius = tonumber(radius)
    if baseRadius == nil then
        baseRadius = isShout and 26 or (isWhisper and 10 or 20)
    end
    local dx, dy = px - nx, py - ny
    local distSq = dx * dx + dy * dy
    if distSq > baseRadius * baseRadius then
        return false, "CAN_HEAR_RANGE"
    end
    -- Building/room boundary muffling instead of strict visual tile LOS:
    -- NPCs behind counters, shelves, or interior doorways in the same building
    -- (or both outdoors) are heard at full baseRadius; cross-building speech is
    -- acoustically attenuated to 0.55x (min 7 tiles normal, 14 tiles shout).
    local pBld = resolvePlayerBuilding(p)
    local nBld = resolveSpeakerBuilding(rec, nx, ny, nz)
    if pBld ~= nBld then
        local minMuffled = isShout and 14 or 7
        local muffledRadius = math.max(minMuffled, baseRadius * 0.55)
        if distSq > muffledRadius * muffledRadius then
            return false, "CAN_HEAR_MUFFLED"
        end
    end
    return true, nil
end

local function setBoundedCooldown(map, order, key, untilAt)
    if map[key] == nil then
        while #order >= MAX_COOLDOWN_KEYS do
            local oldest = table.remove(order, 1)
            map[oldest] = nil
        end
        order[#order + 1] = key
    end
    map[key] = untilAt
end

function Transport.ReserveNeutralCooldown(streamKey, family, npcId, aud, now, cd, famCd)
    local sKey = aud .. "|" .. streamKey
    local fKey = aud .. "|" .. tostring(family) .. "|" .. npcId
    if cd > 0 and now < (tonumber(streamCooldowns[sKey]) or -math.huge) then return false end
    if famCd > 0 and now < (tonumber(familyCooldowns[fKey]) or -math.huge) then return false end
    if cd > 0 then setBoundedCooldown(streamCooldowns, streamOrder, sKey, now + cd) end
    if famCd > 0 then setBoundedCooldown(familyCooldowns, familyOrder, fKey, now + famCd) end
    return true
end

function Transport.ResetRuntime()
    streamCooldowns, streamOrder = {}, {}
    familyCooldowns, familyOrder = {}, {}
end

function Transport.ResolveLine(rec, opts)
    if type(rec) ~= "table" or rec.id == nil then return nil, nil end
    opts = type(opts) == "table" and opts or {}
    local react = PNC.ConvoEngine and PNC.ConvoEngine.SocialReactions
    if type(react) ~= "table" or type(react.Resolve) ~= "function" then return nil, nil end

    local evType = tostring(opts.eventType or "social_beat")
    local ref = opts.eventID or opts.eventRef or evType
    local act = tostring(opts.act or "REACT")
    local topic = cleanText(opts.topic or opts.domain) or evType
    local context = copyShallow(opts.context)
    if context.topic == nil then context.topic = topic end
    local profile = ActorProfile and type(ActorProfile.Build) == "function"
        and ActorProfile.Build(rec, opts.addressee) or nil
    if profile then
        if context.actorRole == nil then context.actorRole = profile.role end
        if context.actorVoiceRegister == nil then context.actorVoiceRegister = profile.voiceRegister end
        if context.socialStyle == nil then context.socialStyle = profile.socialStyle end
        if context["actor.role"] == nil then context["actor.role"] = profile.role end
        if context["actor.voice_register"] == nil then context["actor.voice_register"] = profile.voiceRegister end
        if context["actor.social_style"] == nil then context["actor.social_style"] = profile.socialStyle end
        if profile.bondClass ~= "none" then
            if context.bondClass == nil then context.bondClass = profile.bondClass end
            if context.relBond == nil then context.relBond = profile.bondClass end
            if context["bond.class"] == nil then context["bond.class"] = profile.bondClass end
        end
    end
    local role = opts.role or opts.replyRole
    if role ~= nil then
        context.beatRole = role
        context.combatReactionRole = role
    end
    if opts.inCombat ~= nil then context.inCombat = opts.inCombat == true end

    local mergedTokens = copyShallow(opts.tokens)
    if profile then
        if mergedTokens["slot.bond.vocative"] == nil then mergedTokens["slot.bond.vocative"] = profile.bondVocative end
        if mergedTokens["slot.bond.noun"] == nil then mergedTokens["slot.bond.noun"] = profile.bondNoun end
    end
    if mergedTokens["speaker.name"] == nil or cleanText(mergedTokens["speaker.name"]) == nil then
        mergedTokens["speaker.name"] = TokenFormatter.FirstTokenName(
            rec.name or rec.fullName or rec.displayName
        )
    end
    local listenerActor = opts.listener or opts.addressee
    if mergedTokens["listener.name"] == nil or cleanText(mergedTokens["listener.name"]) == nil then
        local addr = type(listenerActor) == "table" and listenerActor or nil
        local refMod = PNC.ActorReference or (PNC.ConvoEngine and PNC.ConvoEngine.ActorReference)
        local addrAllowed = addr == nil
            or (addr.identityKnown ~= false and addr.isUnknown ~= true
                and (not refMod or type(refMod.KnowsName) ~= "function" or refMod.KnowsName(rec, addr) == true))
        local rawListener = addrAllowed and addr
            and (addr.name or addr.fullName or addr.displayName) or nil
        if rawListener == nil then
            if context.playerNameKnown == true then
                rawListener = opts.listenerName or opts.addresseeName or context.listenerName
                    or context.addresseeName or context.playerAddressName or context.playerName
            elseif context.playerNameKnown == false then
                rawListener = context.playerAddressName or context.player
            else
                rawListener = opts.listenerName or opts.addresseeName or context.targetName
            end
        end
        if rawListener == nil and context.npcIdentityKnown == true then
            rawListener = context.npcName
        end
        mergedTokens["listener.name"] = TokenFormatter.FirstTokenName(rawListener)
    else
        mergedTokens["listener.name"] = TokenFormatter.CleanName(mergedTokens["listener.name"])
    end
    if mergedTokens["scene.location"] == nil then
        mergedTokens["scene.location"] = TokenFormatter.CleanLocation(
            opts.sceneLocation or opts.locationLabel or context.sceneLocation
            or context.locationLabel or context.locationName or context.zoneName
            or context.settlementName or context.roomName or rec.zoneName
            or rec.locationName or rec.settlementName or rec.roomName
        )
    elseif cleanText(mergedTokens["scene.location"]) == nil then
        mergedTokens["scene.location"] = nil
    end
    if mergedTokens["scene.clock"] == nil or cleanText(mergedTokens["scene.clock"]) == nil then
        mergedTokens["scene.clock"] = TokenFormatter.CleanName(
            opts.sceneClock or context.sceneClock or context.timeOfDay
        )
    end
    if type(TokenFormatter.AttachPronouns) == "function" then
        TokenFormatter.AttachPronouns(mergedTokens, "speaker", rec)
        if type(listenerActor) == "table" or listenerActor ~= nil then
            TokenFormatter.AttachPronouns(mergedTokens, "listener", listenerActor)
        end
        if type(opts.target) == "table" or opts.target ~= nil then
            TokenFormatter.AttachPronouns(mergedTokens, "target", opts.target)
        end
    end
    if context.tokens == nil then
        context.tokens = mergedTokens
    end

    local dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local hasRecent = dir and type(dir.HasRecentRealization) == "function" and dir.HasRecentRealization or nil
    local speakerID = tostring(rec.id)

    local res
    if opts.templateID ~= nil or opts.fallback ~= nil then
        res = {
            realizationID = opts.realizationID or opts.templateID or ("semantic.beat." .. tostring(role or evType)),
            templateID = opts.templateID,
            fallback = opts.fallback,
            presentationClass = opts.presentationClass or "BARK",
        }
    else
        res = react.Resolve({
            eventType = evType, eventID = ref, npcID = speakerID,
            act = act, topic = topic, poolID = opts.poolID, context = context,
        })
        if type(res) == "table" and hasRecent then
            local candKey = tostring(res.realizationID or res.fallback or res.text or "")
            if candKey ~= "" and hasRecent(speakerID, candKey) then
                for attempt = 1, 3 do
                    local altRes = react.Resolve({
                        eventType = evType,
                        eventID = tostring(ref) .. ":alt" .. tostring(attempt),
                        npcID = speakerID,
                        act = act,
                        topic = topic,
                        poolID = opts.poolID,
                        context = context,
                    })
                    if type(altRes) == "table" then
                        local altKey = tostring(altRes.realizationID or altRes.fallback or altRes.text or "")
                        if altKey ~= "" and not hasRecent(speakerID, altKey) then
                            res = altRes
                            break
                        end
                    end
                end
            end
        end
    end
    if type(res) ~= "table" then
        local diag = PNC.PerformanceScalingDiagnostics
        if diag ~= nil and diag.BeatsAuditEnabled == true then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            if beats then
                if type(beats.RecordDrop) == "function" then
                    beats.RecordDrop("CONVO_RESOLVE_NIL", { eventType = evType, poolID = opts.poolID })
                end
                if type(beats.RecordConvoTrace) == "function" then
                    beats.RecordConvoTrace({
                        eventType = evType,
                        poolID = opts.poolID or (type(react.PoolFor) == "function" and react.PoolFor({ eventType = evType, context = context }) or "nil"),
                        role = role,
                        matchedRuleOrNil = nil,
                        dropReason = "CONVO_RESOLVE_NIL",
                        speakerId = speakerID,
                    })
                end
            end
        end
        return nil, nil
    end

    local raw = res.fallback or res.text
    sr = sr or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechRealization)
    -- Unified Lua Dialogue pools already enforce all `when` predicates, role
    -- filters, active-language overlays, and anti-repeat history. Never let
    -- SpeechRealization/ConvoPlanFamily overwrite a Dialogue-selected line with
    -- an unconditioned variant from the wider pool.
    if res.dialogueResolved ~= true and sr and type(sr.Apply) == "function" then
        local baseSalt = tostring(ref or "") .. ":" .. speakerID
        local ap = sr.Apply(
            { selectionID = res.realizationID, templateID = res.templateID, fallback = raw },
            { npcID = speakerID, phraseSalt = baseSalt }
        )
        if type(ap) == "table" and type(ap.fallback) == "string" and ap.fallback ~= "" then
            raw = ap.fallback
            if hasRecent and hasRecent(speakerID, raw) then
                for attempt = 1, 3 do
                    local altAp = sr.Apply(
                        { selectionID = res.realizationID, templateID = res.templateID, fallback = res.fallback or res.text },
                        { npcID = speakerID, phraseSalt = baseSalt .. ":alt" .. tostring(attempt) }
                    )
                    if type(altAp) == "table" and type(altAp.fallback) == "string"
                        and altAp.fallback ~= "" and not hasRecent(speakerID, altAp.fallback)
                    then
                        raw = altAp.fallback
                        break
                    end
                end
            end
        end
    end
    if type(raw) ~= "string" or raw == "" then
        local diag = PNC.PerformanceScalingDiagnostics
        if diag ~= nil and diag.BeatsAuditEnabled == true then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            if beats then
                if type(beats.RecordDrop) == "function" then
                    beats.RecordDrop("CONVO_RESOLVE_EMPTY", { eventType = evType, poolID = opts.poolID })
                end
                if type(beats.RecordConvoTrace) == "function" then
                    beats.RecordConvoTrace({
                        eventType = evType,
                        poolID = opts.poolID or res.realizationFamily or "nil",
                        role = role,
                        matchedRuleOrNil = res.realizationID or res.templateID,
                        dropReason = "CONVO_RESOLVE_EMPTY",
                        speakerId = speakerID,
                    })
                end
            end
        end
        return nil, nil
    end
    do
        local diag = PNC.PerformanceScalingDiagnostics
        if diag ~= nil and diag.BeatsAuditEnabled == true then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            if beats then
                if type(beats.RecordFunnel) == "function" then
                    beats.RecordFunnel("convoResolved", 1)
                end
                if type(beats.RecordConvoTrace) == "function" then
                    beats.RecordConvoTrace({
                        eventType = evType,
                        poolID = opts.poolID or res.realizationFamily or "nil",
                        role = role,
                        matchedRuleOrNil = res.realizationID or res.templateID or "matched",
                        dropReason = nil,
                        speakerId = speakerID,
                    })
                end
            end
        end
    end
    if Lexicon and type(Lexicon.Expand) == "function" then
        context.npcID = context.npcID or tostring(rec.id)
        return Lexicon.Expand(raw, context, mergedTokens, {
            salt = tostring(ref or "") .. ":" .. tostring(rec.id),
        }), res
    end
    return Transport.FormatTokens(raw, mergedTokens), res
end

return Transport
