-- Speech formatting and loot-grab/acknowledgement barks for BehaviorScriptRunner.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local GrammarJoin = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.GrammarJoin)
    or require "PNC/ConvoEngine/GrammarJoin"

local Speech = {}

local function playerDisplayName(player)
    if not player then return "boss" end
    local desc = player.getDescriptor and player:getDescriptor() or nil
    local fore = desc and desc.getForename and tostring(desc:getForename() or "") or ""
    if fore ~= "" then return fore end
    local disp = player.getDisplayName and tostring(player:getDisplayName() or "") or ""
    if disp ~= "" then return disp end
    local uname = player.getUsername and tostring(player:getUsername() or "") or ""
    return uname ~= "" and uname or "boss"
end
Speech.playerDisplayName = playerDisplayName

function Speech.shortItemLabel(name)
    if type(name) ~= "string" or name == "" then return "" end
    local s = string.gsub(name, ":", " ")
    s = (s:gsub("^%s+", ""):gsub("%s+$", ""))
    if #s > 24 then s = string.sub(s, 1, 21) .. "..." end
    return s
end

local function fallbackLineForRole(role, addrName, summary, extraTokens)
    local who = (addrName and addrName ~= "") and (", " .. addrName) or ""
    if role == "ack_script_done_loot" then
        local loot = extraTokens and extraTokens["slot.loot.summary"] or "some supplies"
        return "Done looting" .. who .. " - I found " .. tostring(loot) .. "!"
    elseif role == "ack_script_done_empty" then
        return "Done checking" .. who .. " - didn't find anything useful."
    elseif role == "ack_script_done" then
        return "All done" .. who .. "."
    elseif role == "ack_script_cancelled" then
        return "Alright" .. who .. ", stopping now."
    elseif role == "ack_follow" then
        return "Right behind you" .. who .. "."
    elseif role == "ack_script_plan" then
        return "Got it" .. who .. " - I'll " .. tostring(summary or "handle that") .. "."
    end
    return "Got it" .. who .. "."
end

function Speech.speakScriptLine(deps, record, player, role, summary, now, extraTokens, fallbackName, resolveOnly)
    local Transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not Transport or type(Transport.ResolveLine) ~= "function" then
        return false, nil
    end
    local addrName = player and playerDisplayName(player) or (fallbackName or "boss")
    local cleanSummary = summary and GrammarJoin.CleanSurface(summary) or "handle that"
    local ref = "bscript:" .. tostring(record.id) .. ":" .. tostring(role) .. ":" .. tostring(math.floor(now))
    local tokens = {
        ["listener.name"] = addrName,
        ["slot.plan.summary"] = cleanSummary,
    }
    if type(extraTokens) == "table" then
        for k, v in pairs(extraTokens) do
            tokens[k] = v
        end
    end
    local ctx = {
        beatRole = role,
        commandRole = role,
        combatReactionRole = role,
        topic = "command_ack",
        inCombat = false,
    }
    local text, res = Transport.ResolveLine(record, {
        eventType = "behavior_script",
        eventID = ref,
        act = role == "ack_script_cancelled" and "ACK" or "ACCEPT",
        topic = "command_ack",
        poolID = "semantic.command.ack",
        role = role,
        tokens = tokens,
        context = ctx,
        inCombat = false,
    })
    if not text or text == "" then
        text = fallbackLineForRole(role, addrName, cleanSummary, extraTokens)
    end
    text = GrammarJoin.CleanSurface(text)
    if resolveOnly == true or type(Transport.Deliver) ~= "function" then
        return true, text
    end
    local isDone = (role == "ack_script_done_loot" or role == "ack_script_done_empty" or role == "ack_script_done")
    local sent = Transport.Deliver(record, now, {
        eventType = "behavior_script",
        speechEventID = res and res.realizationID or ("semantic.command.ack." .. role),
        act = isDone and "INFORM" or "ACK",
        domain = "social",
        topic = "command_ack",
        channel = "social",
        family = "behavior_script_" .. role,
        priority = isDone and 68 or 60,
        priorityHoldMs = 1200,
        cooldownMs = 800,
        familyCooldownMs = isDone and 1200 or 1000,
        witnessRadius = 24,
        ttlMs = 8000,
        clientCooldowns = { familyMs = 800, speakerMs = 1000, ambientMs = 300, mergeWindowMs = 0 },
        poolID = res and res.poolID or "semantic.command.ack",
        lightweightBark = true,
        observerOnly = true,
        eventRef = ref,
        threadID = ref,
        streamKey = "bscript:" .. tostring(record.id),
        text = text,
        presentationClass = res and res.presentationClass or "BARK",
        context = ctx,
    })
    if deps.isAuditEnabled() then
        deps.auditLog("speak", record, "role=" .. tostring(role) .. " sent=" .. tostring(sent) .. " text=\"" .. tostring(text) .. "\"")
    end
    return (tonumber(sent) or 0) > 0, text
end

function Speech.emitLootGrabBeat(record, itemName, now)
    if not itemName or itemName == "" then return false end
    local Transport = PNC and PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport or nil
    if not Transport or type(Transport.ResolveLine) ~= "function" or type(Transport.Deliver) ~= "function" then
        return false
    end
    local cleanItem = GrammarJoin.CleanSurface(itemName)
    local ref = "bscript_loot:" .. tostring(record.id) .. ":" .. tostring(math.floor(now))
    local ctx = {
        beatRole = "loot_grab_item",
        commandRole = "loot_grab_item",
        topic = "command_ack",
        inCombat = false,
    }
    local text, res = Transport.ResolveLine(record, {
        eventType = "behavior_script_loot_grab",
        eventID = ref,
        act = "INFORM",
        topic = "command_ack",
        poolID = "semantic.command.ack",
        role = "loot_grab_item",
        tokens = { ["slot.item"] = cleanItem },
        context = ctx,
        inCombat = false,
    })
    if not text or text == "" then
        text = "Grabbing " .. tostring(cleanItem) .. "."
    end
    text = GrammarJoin.CleanSurface(text)
    local sent = Transport.Deliver(record, now, {
        eventType = "behavior_script_loot_grab",
        speechEventID = res and res.realizationID or "semantic.command.ack.loot_grab_item",
        act = "INFORM",
        domain = "social",
        topic = "command_ack",
        channel = "social",
        family = "behavior_script_loot_grab",
        priority = 42,
        priorityHoldMs = 900,
        cooldownMs = 4000,
        familyCooldownMs = 4500,
        witnessRadius = 20,
        ttlMs = 6000,
        clientCooldowns = { familyMs = 4500, speakerMs = 4000, ambientMs = 1200, mergeWindowMs = 2500 },
        poolID = res and res.poolID or "semantic.command.ack",
        lightweightBark = true,
        observerOnly = true,
        eventRef = ref,
        threadID = ref,
        streamKey = "bscript_loot:" .. tostring(record.id),
        text = text,
        presentationClass = res and res.presentationClass or "BARK",
        context = ctx,
    })
    return (tonumber(sent) or 0) > 0
end

return Speech
