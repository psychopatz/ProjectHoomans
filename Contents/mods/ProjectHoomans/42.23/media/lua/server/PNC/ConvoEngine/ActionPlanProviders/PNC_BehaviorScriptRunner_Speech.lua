-- Voice-conditioned compositional speech readbacks & loot-grab barks for BehaviorScriptRunner.
-- Retires hardcoded readback strings in favor of EpistemicReference.HydrateTurnTokens +
-- Core MicroPlanner.AssembleReply + SurfaceLexicon (voiceRegister, profanityStyle, PAD).
-- Kahlua2-safe Lua 5.1; <= 235 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local GrammarJoin = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.GrammarJoin)
    or require "PNC/ConvoEngine/GrammarJoin"
local EpistemicRef = require "PsychopatzCore/ConvoEngine/EpistemicReference"
local MicroPlanner = require "PsychopatzCore/ConvoEngine/MicroPlanner"
local ActorPersonality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"

local Speech = {}

local function playerDisplayName(player)
    if not player then return nil end
    if type(player) == "table" and (player.firstName or player.displayName or player.name) then
        return tostring(player.firstName or player.displayName or player.name)
    end
    local desc = player.getDescriptor and player:getDescriptor() or nil
    local fore = desc and desc.getForename and tostring(desc:getForename() or "") or ""
    if fore ~= "" then return fore end
    local disp = player.getDisplayName and tostring(player:getDisplayName() or "") or ""
    if disp ~= "" then return disp end
    local uname = player.getUsername and tostring(player:getUsername() or "") or ""
    return uname ~= "" and uname or nil
end
Speech.playerDisplayName = playerDisplayName

function Speech.shortItemLabel(name)
    if type(name) ~= "string" or name == "" then return "" end
    local s = string.gsub(name, ":", " ")
    s = (s:gsub("^%s+", ""):gsub("%s+$", ""))
    if #s > 24 then s = string.sub(s, 1, 21) .. "..." end
    return s
end

local function buildHydratedVoiceCtx(record, player, role, extraTokens, fallbackName, overrides)
    local rec = type(record) == "table" and record or {}
    local ov = type(overrides) == "table" and overrides or {}
    local prof = (ActorPersonality and type(ActorPersonality.Resolve) == "function")
        and ActorPersonality.Resolve(rec, ov) or {}
    local felt = (Feeling and type(Feeling.Resolve) == "function")
        and Feeling.Resolve(rec, ov) or {}
    local addrName = playerDisplayName(player) or fallbackName
    local ctx = {
        actor = rec, npcRecord = rec, actorID = rec.id or rec.actorID or "npc", npcID = rec.id or rec.actorID or "npc",
        npcName = rec.name or rec.displayName, gender = rec.gender, isFemale = rec.isFemale,
        role = rec.role or rec.tacticalClass or "companion",
        isCompanion = true, knowsListenerName = (addrName ~= nil and addrName ~= ""),
        playerName = addrName, playerFirstName = addrName,
        voiceRegister = ov.voiceRegister or prof.voiceRegister or "guarded",
        profanityStyle = ov.profanityStyle or prof.profanityStyle or "mild",
        warmth = ov.warmth or prof.warmth or "steady",
        verbosity = ov.verbosity or prof.verbosity or "normal",
        feeling = ov.feeling or felt.feeling or "calm",
        feelingFamily = ov.feelingFamily or felt.feelingFamily or "baseline",
        feelingIntensity = ov.feelingIntensity or felt.feelingIntensity or "mild",
        pad = ov.pad or felt.pad,
        padV = ov.padV or (type(felt.pad) == "table" and felt.pad.v) or 0,
        bondClass = ov.bondClass, bondKind = ov.bondKind,
        inCombat = ov.inCombat == true,
        beatRole = role, commandRole = role, combatReactionRole = role, topic = "command_ack",
    }
    local tokens = {}
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do tokens[k] = v end
    end
    if addrName and addrName ~= "" then tokens["listener.name"] = addrName end
    if EpistemicRef and type(EpistemicRef.HydrateTurnTokens) == "function" then
        EpistemicRef.HydrateTurnTokens(ctx, tokens)
    end
    return ctx, tokens
end

function Speech.composeScriptReadback(record, player, role, summary, extraTokens, fallbackName, overrides)
    local ctx, tokens = buildHydratedVoiceCtx(record, player, role, extraTokens, fallbackName, overrides)
    local cleanSummary = (summary and summary ~= "") and GrammarJoin.CleanSurface(summary) or "handle that"
    tokens["slot.plan.summary"] = cleanSummary
    tokens["slot.echo_target"] = tokens["slot.echo_target"] or cleanSummary

    local body, opKey, clKey, skipCl = "", "opener.plan", "closer.plan", false
    if role == "ack_script_done_loot" then
        tokens["slot.loot.summary"] = tokens["slot.loot.summary"] or "some {lex.supply.gear}"
        body = "Done looting, {listener.vocative} - found {slot.loot.summary}."
        opKey, clKey = "opener.pad", "closer.pad"
    elseif role == "ack_script_done_empty" then
        body = "Checked it over, {listener.vocative} - nothing worth hauling."
        opKey, clKey = "opener.pad", "closer.pad"
    elseif role == "ack_script_done" then
        body = "All wrapped up, {listener.vocative}."
        opKey, clKey = "opener.pad", "closer.pad"
    elseif role == "ack_script_cancelled" then
        body = "Stopping now, {listener.vocative}."
        opKey, clKey, skipCl = "opener.plan", "closer.pad", true
    elseif role == "ack_follow" then
        body = "{lex.ack.follow}, {listener.vocative}."
        opKey, clKey, skipCl = "opener.plan", "closer.pad", true
    elseif role == "loot_grab_item" then
        body = "Grabbing {slot.item}."
        opKey, clKey, skipCl = "opener.plan", "closer.plan", true
    elseif role == "ack_script_plan" then
        body = "I'll {slot.plan.summary}, {listener.vocative}."
        opKey, clKey = "opener.plan", "closer.plan"
        local scorer = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
            and PsychopatzCore.ConvoEngine.NLU.AffectiveFallbackScorer or nil
        if scorer and type(scorer.ComposeFetchWorldWarning) == "function" then
            local warn = scorer.ComposeFetchWorldWarning(cleanSummary, nil, overrides or ctx)
            if type(warn) == "string" and warn ~= "" then
                body = "I'll {slot.plan.summary}, {listener.vocative} - power's been dead for days though, so I'll stick to whatever's still sealed."
                skipCl = true
            end
        end
    else
        body = "On it, {listener.vocative}."
        opKey, skipCl = "opener.plan", true
    end

    local assembled = MicroPlanner and type(MicroPlanner.AssembleReply) == "function"
        and MicroPlanner.AssembleReply({
            body = body, openerKey = opKey, closerKey = clKey,
            skipOpener = (role == "ack_follow" or role == "loot_grab_item"),
            skipCloser = skipCl,
            echoTarget = tokens["slot.echo_target"],
            tag = "bscript:" .. tostring(role),
        }, ctx, tokens, { salt = tostring(ctx.actorID) .. ":" .. tostring(role) .. ":" .. cleanSummary }) or nil
    local text = (assembled and type(assembled.text) == "string" and assembled.text ~= "")
        and assembled.text or ("I'll " .. cleanSummary .. ".")
    return GrammarJoin.CleanSurface(text), ctx, tokens
end

function Speech.speakScriptLine(deps, record, player, role, summary, now, extraTokens, fallbackName, resolveOnly)
    local Transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    local cleanSummary = summary and GrammarJoin.CleanSurface(summary) or "handle that"
    local ref = "bscript:" .. tostring(record.id) .. ":" .. tostring(role) .. ":" .. tostring(math.floor(tonumber(now) or 0))
    local composedText, ctx, tokens = Speech.composeScriptReadback(record, player, role, cleanSummary, extraTokens, fallbackName)

    local text, res = nil, nil
    if Transport and type(Transport.ResolveLine) == "function" then
        text, res = Transport.ResolveLine(record, {
            eventType = "behavior_script", eventID = ref,
            act = role == "ack_script_cancelled" and "ACK" or "ACCEPT",
            topic = "command_ack", poolID = "semantic.command.ack", role = role,
            tokens = tokens, context = ctx, inCombat = false,
        })
    end
    if not text or text == "" then text = composedText end
    text = GrammarJoin.CleanSurface(text)
    if resolveOnly == true or not Transport or type(Transport.Deliver) ~= "function" then
        return true, text
    end
    local isDone = (role == "ack_script_done_loot" or role == "ack_script_done_empty" or role == "ack_script_done")
    local sent = Transport.Deliver(record, now, {
        eventType = "behavior_script",
        speechEventID = res and res.realizationID or ("semantic.command.ack." .. role),
        act = isDone and "INFORM" or "ACK", domain = "social", topic = "command_ack",
        channel = "social", family = "behavior_script_" .. role,
        priority = isDone and 68 or 60, priorityHoldMs = 1200, cooldownMs = 800,
        familyCooldownMs = isDone and 1200 or 1000, witnessRadius = 24, ttlMs = 8000,
        clientCooldowns = { familyMs = 800, speakerMs = 1000, ambientMs = 300, mergeWindowMs = 0 },
        poolID = res and res.poolID or "semantic.command.ack",
        lightweightBark = true, observerOnly = true, eventRef = ref, threadID = ref,
        streamKey = "bscript:" .. tostring(record.id), text = text,
        presentationClass = res and res.presentationClass or "BARK", context = ctx,
    })
    if deps and type(deps.isAuditEnabled) == "function" and deps.isAuditEnabled() then
        deps.auditLog("speak", record, "role=" .. tostring(role) .. " sent=" .. tostring(sent) .. " text=\"" .. tostring(text) .. "\"")
    end
    return (tonumber(sent) or 0) > 0, text
end

function Speech.emitLootGrabBeat(record, itemName, now)
    if not itemName or itemName == "" then return false end
    local Transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not Transport or type(Transport.Deliver) ~= "function" then return false end
    local cleanItem = GrammarJoin.CleanSurface(itemName)
    local ref = "bscript_loot:" .. tostring(record.id) .. ":" .. tostring(math.floor(tonumber(now) or 0))
    local composedText, ctx, tokens = Speech.composeScriptReadback(record, nil, "loot_grab_item", cleanItem, { ["slot.item"] = cleanItem })
    local text, res = nil, nil
    if type(Transport.ResolveLine) == "function" then
        text, res = Transport.ResolveLine(record, {
            eventType = "behavior_script_loot_grab", eventID = ref, act = "INFORM",
            topic = "command_ack", poolID = "semantic.command.ack", role = "loot_grab_item",
            tokens = tokens, context = ctx, inCombat = false,
        })
    end
    text = GrammarJoin.CleanSurface((text and text ~= "") and text or composedText)
    local sent = Transport.Deliver(record, now, {
        eventType = "behavior_script_loot_grab",
        speechEventID = res and res.realizationID or "semantic.command.ack.loot_grab_item",
        act = "INFORM", domain = "social", topic = "command_ack",
        channel = "social", family = "behavior_script_loot_grab",
        priority = 42, priorityHoldMs = 900, cooldownMs = 4000, familyCooldownMs = 4500,
        witnessRadius = 20, ttlMs = 6000,
        clientCooldowns = { familyMs = 4500, speakerMs = 4000, ambientMs = 1200, mergeWindowMs = 2500 },
        poolID = res and res.poolID or "semantic.command.ack",
        lightweightBark = true, observerOnly = true, eventRef = ref, threadID = ref,
        streamKey = "bscript_loot:" .. tostring(record.id), text = text,
        presentationClass = res and res.presentationClass or "BARK", context = ctx,
    })
    return (tonumber(sent) or 0) > 0
end

return Speech
