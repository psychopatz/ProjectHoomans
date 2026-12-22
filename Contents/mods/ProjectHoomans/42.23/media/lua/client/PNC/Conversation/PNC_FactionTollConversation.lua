-- Unified Conversation UI + Headless InputBox controller for Looter Tolls.
-- Replaces the legacy standalone ISPNCFactionTollWindow with DialogueStories
-- choices and free-text semantic input.
PNC = PNC or {}
PNC.FactionTollConversation = PNC.FactionTollConversation or {}

local TollConvo = PNC.FactionTollConversation
local Const = PNC.Const

TollConvo.ActiveDemand = TollConvo.ActiveDemand or nil

local function activeStoryID(demand)
    if type(demand) == "table" and demand.kind == "surrender_mercy" then
        return "convo.combat.surrender_mercy"
    end
    return "convo.faction.looter_toll"
end

local function resolveStoryOffers(demand)
    local sid = activeStoryID(demand)
    local flowReg = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.FlowRegistry or nil
    if flowReg and type(flowReg.GetNode) == "function" then
        local node = flowReg.GetNode(sid)
        if type(node) == "table" and type(node.branchOffers) == "table" then
            return node.branchOffers
        end
    end
    local storiesMod = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.DialogueStories or nil
    local story = storiesMod and type(storiesMod.Get) == "function" and storiesMod.Get(sid) or nil
    if type(story) == "table" and type(story.choices) == "table" then
        local out = {}
        for i = 1, #story.choices do
            local c = story.choices[i]
            if type(c) == "table" then
                out[#out + 1] = {
                    id = c.id,
                    labelFallback = c.label,
                    utteranceFallback = (type(c.say) == "table" and c.say[1]) or c.say or c.label,
                }
            end
        end
        return out
    end
    return nil
end

local function resolvePlayerDecisionLine(choice, demand, opts)
    if type(opts) == "table" and type(opts.spokenText) == "string" and opts.spokenText ~= "" then
        return opts.spokenText
    end
    if choice == "drop_gear" and type(demand) == "table" then
        if demand.demandItemName and tostring(demand.demandItemName) ~= "" then
            return "Drop that " .. tostring(demand.demandItemName) .. " and get out of here."
        elseif (tonumber(demand.demandCash) or 0) > 0 then
            return "Drop $" .. tostring(math.floor(tonumber(demand.demandCash))) .. " and get out of here."
        end
    end
    local offers = resolveStoryOffers(demand)
    local nlp = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoSessionNLP or nil
    if offers and nlp and type(nlp.MatchOffer) == "function" then
        local matched = nlp.MatchOffer(offers, tostring(choice or ""))
        if type(matched) == "table" then
            local line = matched.utteranceFallback or matched.say or matched.labelFallback
            if type(line) == "string" and line ~= "" then
                return line
            end
        end
    end
    return nil
end

local function speakPlayerDecisionLine(player, demandID, choice, line)
    if not player or type(line) ~= "string" or line == "" then return end
    if PNC.PlayerSpeech and type(PNC.PlayerSpeech.Speak) == "function" then
        pcall(PNC.PlayerSpeech.Speak, player, line, {
            commandID = "faction_toll_decision",
            eventID = "toll_decision:" .. tostring(demandID or "toll") .. ":" .. tostring(choice),
            suppressSocialReaction = true,
        })
        return
    end
    if type(player.Say) == "function" then
        pcall(player.Say, player, line)
    end
end

local function sendTollDecision(demandID, decision, demand, opts)
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    if not player or not sendClientCommand or not demandID then return false end
    local choice = tostring(decision or "leave")
    local Perf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
    if Perf and type(Perf.PerformForPlayer) == "function" then
        local act = (choice == "pay" or choice == "spare") and "ACCEPT"
            or ((choice == "refuse" or choice == "no_mercy" or choice == "intimidate") and "REFUSE" or "DEPART")
        Perf.PerformForPlayer(player, { act = act })
    end
    speakPlayerDecisionLine(player, demandID, choice, resolvePlayerDecisionLine(choice, demand, opts))
    sendClientCommand(player, Const.MODULE, Const.CMD_FACTION_TOLL_RESPONSE, {
        kind = demand and demand.kind or "demand",
        demandID = demandID,
        surrendererID = demand and demand.surrendererID or nil,
        response = choice,
    })
    TollConvo.ActiveDemand = nil
    return true
end

function TollConvo.ParseFreeTextDecision(text)
    local s = string.lower(tostring(text or ""))
    if s == "" then return nil end
    local isMercy = type(TollConvo.ActiveDemand) == "table" and TollConvo.ActiveDemand.kind == "surrender_mercy"
    if isMercy then
        if string.find(s, "drop", 1, true) or string.find(s, "gear", 1, true) or string.find(s, "stuff", 1, true) then
            return "drop_gear"
        end
        if string.find(s, "no mercy", 1, true) or string.find(s, "kill", 1, true) or string.find(s, "die", 1, true)
            or string.find(s, "finish", 1, true) or s == "no"
        then
            return "no_mercy"
        end
        if string.find(s, "spare", 1, true) or string.find(s, "run", 1, true) or string.find(s, "go", 1, true)
            or string.find(s, "leave", 1, true) or string.find(s, "fine", 1, true)
        then
            return "spare"
        end
        return nil
    end
    if string.find(s, "intimidate", 1, true) or string.find(s, "back off", 1, true)
        or string.find(s, "walk away", 1, true) or string.find(s, "try me", 1, true)
        or string.find(s, "bluff", 1, true)
    then
        return "intimidate"
    end
    if string.find(s, "refuse", 1, true) or string.find(s, "screw", 1, true)
        or string.find(s, "fight", 1, true) or string.find(s, "come take", 1, true)
        or string.find(s, "hell", 1, true) or string.find(s, "no deal", 1, true)
        or s == "no"
    then
        return "refuse"
    end
    local allowLeave = not (type(TollConvo.ActiveDemand) == "table"
        and (TollConvo.ActiveDemand.allowLeave == false or TollConvo.ActiveDemand.isMobile == true))
    if allowLeave and (string.find(s, "leave", 1, true) or string.find(s, "leaving", 1, true)
        or string.find(s, "back out", 1, true) or string.find(s, "backing out", 1, true)
        or string.find(s, "walk away", 1, true) or string.find(s, "turning around", 1, true)
        or string.find(s, "sorry", 1, true))
    then
        return "leave"
    end
    if string.find(s, "pay", 1, true) or string.find(s, "take it", 1, true)
        or string.find(s, "here", 1, true) or string.find(s, "fine", 1, true)
        or string.find(s, "deal", 1, true)
    then
        return "pay"
    end
    return nil
end

function TollConvo.SubmitDecision(decision, opts)
    local d = TollConvo.ActiveDemand
    if not d or not d.demandID then return false end
    return sendTollDecision(d.demandID, decision, d, opts)
end

function TollConvo.SubmitFreeText(text)
    local decision = TollConvo.ParseFreeTextDecision(text)
    if not decision then return false end
    return TollConvo.SubmitDecision(decision, { spokenText = tostring(text or "") })
end

function TollConvo.BuildChoices(demand)
    demand = type(demand) == "table" and demand or {}
    if demand.kind == "surrender_mercy" then
        local demandLabel = "Drop your gear and get out"
        if demand.demandItemName and tostring(demand.demandItemName) ~= "" then
            demandLabel = "Demand " .. tostring(demand.demandItemName) .. " and let them go"
        elseif (tonumber(demand.demandCash) or 0) > 0 then
            demandLabel = "Demand $" .. tostring(math.floor(tonumber(demand.demandCash))) .. " and let them go"
        end
        return {
            { id = "spare", label = "Spare them freely", enabled = true, intent = "ACCEPT", subject = "SURRENDER" },
            { id = "drop_gear", label = demandLabel, enabled = true, intent = "DEMAND", subject = "SURRENDER" },
            { id = "no_mercy", label = "No mercy", enabled = true, intent = "REFUSE", subject = "SURRENDER" },
        }
    end
    local amt = tonumber(demand.amount) or 0
    local cashAvail = tonumber(demand.cashAvailable)
    local itemName = demand.itemName
    local canAfford = demand.canAfford
    if canAfford == nil then
        canAfford = (amt <= 0) or (cashAvail == nil) or (cashAvail >= amt)
    end
    local payLabel
    if itemName and itemName ~= "" and amt > 0 then
        payLabel = "Hand over " .. tostring(itemName) .. " + $" .. tostring(amt)
    elseif itemName and itemName ~= "" then
        payLabel = "Hand over " .. tostring(itemName)
    else
        payLabel = "Pay $" .. tostring(amt)
    end
    local payTooltip = nil
    if canAfford == false then
        payTooltip = "You can't afford this ($" .. tostring(cashAvail or 0) .. " / $" .. tostring(amt) .. ")"
    end
    local choices = {
        { id = "pay", label = payLabel, enabled = canAfford ~= false, tooltip = payTooltip, intent = "ACCEPT", subject = "TOLL" },
    }
    if demand.allowLeave ~= false and demand.isMobile ~= true then
        choices[#choices + 1] = { id = "leave", label = "Back out of their territory", enabled = true, intent = "WITHDRAW", subject = "TOLL" }
    end
    choices[#choices + 1] = { id = "intimidate", label = "Intimidate - tell them to back off", enabled = true, intent = "THREATEN", subject = "TOLL" }
    choices[#choices + 1] = { id = "refuse", label = "Refuse - stand your ground", enabled = true, intent = "REFUSE", subject = "TOLL" }
    return choices
end

local function resolveSpeakerEntry(args)
    local npcId = args and args.leaderNPCID and tostring(args.leaderNPCID) or nil
    if not npcId or npcId == "" then return nil end
    local snap = PNC.Network and PNC.Network.ClientState
        and PNC.Network.ClientState.snapshots
        and PNC.Network.ClientState.snapshots[npcId] or nil
    local zombie = nil
    if PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function" then
        zombie = PNC.Registry.GetLiveZombie(npcId)
    elseif PNC.ClientPresenceSync and type(PNC.ClientPresenceSync.ResolveBodyForNPC) == "function" then
        zombie = PNC.ClientPresenceSync.ResolveBodyForNPC(npcId, snap)
    end
    return {
        id = npcId,
        name = (snap and snap.name) or tostring(args.factionName or "Looters"),
        snapshot = snap,
        zombie = zombie,
    }
end

function TollConvo.HandleServerMessage(args)
    args = type(args) == "table" and args or {}
    local conv = PNC.Conversation
    local function refreshInlineControls()
        local part = conv and conv.InlineChat and conv.InlineChat.State
            and conv.InlineChat.State.part or nil
        if part and type(part.refreshControls) == "function" then
            part:refreshControls()
        end
    end
    if args.kind == "result" then
        if args.ok == true or not args.reopen then
            local hadDemand = TollConvo.ActiveDemand ~= nil
            TollConvo.ActiveDemand = nil
            if hadDemand and conv and conv.InlineChat
                and type(conv.InlineChat.IsActive) == "function"
                and conv.InlineChat.IsActive() == true
                and type(conv.InlineChat.Close) == "function"
            then
                conv.InlineChat.Close("toll_result")
            else
                refreshInlineControls()
            end
        end
        return true
    end
    if args.kind ~= "demand" and args.kind ~= "surrender_mercy" then return false end

    TollConvo.ActiveDemand = args
    local player = getSpecificPlayer and getSpecificPlayer(0) or nil
    local entry = resolveSpeakerEntry(args) or args.guardEntry
    -- Open strictly through the unified InlineChat / Conversation UI surface
    -- (never the legacy standalone ISPNCFactionTollWindow popup).
    if conv and conv.InlineChat and entry
        and type(conv.InlineChat.OpenForTarget) == "function"
    then
        conv.InlineChat.OpenForTarget(entry)
        refreshInlineControls()
        return true
    end
    if conv and conv.InlineChat and type(conv.InlineChat.Open) == "function" then
        conv.InlineChat.Open()
        refreshInlineControls()
        return true
    end
    if conv and type(conv.Open) == "function" and entry then
        conv.Open(entry, player)
        return true
    end
    return true
end

return TollConvo
