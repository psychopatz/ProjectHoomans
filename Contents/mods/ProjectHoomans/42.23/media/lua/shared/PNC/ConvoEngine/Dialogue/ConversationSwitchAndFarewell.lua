-- Unified conversation opening, 2-second speaker-switch handoff, and goodbye controller.
-- Context & line realization lives in ConversationSwitchAndFarewell_Context.lua (<= 255 LOC).
-- Pending switch timer uses PsychopatzCore.TickBus ONLY while switches are queued
-- (E7A: zero raw Events.OnTick.Add, zero idle tick cost). Kahlua2-safe Lua 5.1.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Controller = PNC.ConvoEngine.ConversationSwitchAndFarewell or {}
PNC.ConvoEngine.ConversationSwitchAndFarewell = Controller

Controller.VERSION = 2
Controller.SWITCH_DELAY_MS = 2000

local Catalog = PNC.ConvoEngine.ResponseCatalog or require "PNC/ConvoEngine/Dialogue/ResponseCatalog"
local Lex = (PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SurfaceLexicon)
    or require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local Patience = PNC.ConvoEngine.PatienceTracker or require "PNC/ConvoEngine/PatienceTracker"
local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    or require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local TickBus = PsychopatzCore and PsychopatzCore.TickBus
    or require "PsychopatzCore/Events/PC_TickBus"
local ContextSlice = require "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell_Context"

ContextSlice.attach(Controller, {
    Catalog = Catalog, Lex = Lex, Patience = Patience, SocialBonds = SocialBonds,
})

local TICK_BUS_ID = "pnc.convo.pending_switches"
local pendingSwitches = {}
local tickRegistered = false

local function nowMs(explicit)
    local n = tonumber(explicit)
    if n ~= nil then return n end
    if getTimestampMs then
        local ok, val = pcall(getTimestampMs)
        if ok and tonumber(val) ~= nil then return tonumber(val) end
    end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        local ok, val = pcall(PNC.Core.Now)
        if ok and tonumber(val) ~= nil then return tonumber(val) end
    end
    return 0
end

local function copyList(src)
    local out = {}
    if type(src) ~= "table" then return out end
    for i = 1, #src do out[i] = src[i] end
    return out
end

local function appendLog(view, speaker, text, speakerKind)
    if type(view) ~= "table" or tostring(text or "") == "" then return end
    if type(view.appendMessage) == "function" then
        pcall(view.appendMessage, view, speaker, text)
    elseif view.session and type(view.session.queueMessage) == "function" then
        pcall(view.session.queueMessage, view.session, speakerKind or "npc", text)
    else
        view.messages = view.messages or {}
        view.messages[#view.messages + 1] = { speaker = speaker, text = text }
    end
end

local function readLogMessages(view)
    if type(view) ~= "table" then return {} end
    if type(view.getMessages) == "function" then return copyList(view:getMessages()) end
    if view.historyPart and type(view.historyPart.messages) == "table" then return copyList(view.historyPart.messages) end
    return copyList(view.messages)
end

local function writeLogMessages(view, messages)
    if type(view) ~= "table" then return end
    local cloned = copyList(messages)
    if type(view.setMessages) == "function" then
        pcall(view.setMessages, view, cloned)
    elseif view.historyPart and type(view.historyPart.setMessages) == "function" then
        pcall(view.historyPart.setMessages, view.historyPart, cloned)
    else
        view.messages = cloned
    end
end

local function unregisterTickBus()
    if not tickRegistered then return end
    if TickBus and type(TickBus.Unregister) == "function" then
        TickBus.Unregister("TickBus", TICK_BUS_ID)
    end
    tickRegistered = false
end

local function onTickBusPump()
    if #pendingSwitches > 0 then
        Controller.TickPendingSwitches()
    end
    if #pendingSwitches == 0 then
        unregisterTickBus()
    end
end

local function ensureTickBus()
    if tickRegistered or #pendingSwitches == 0 then return end
    if TickBus and type(TickBus.Register) == "function" then
        TickBus.Register("TickBus", TICK_BUS_ID, onTickBusPump, 60)
        tickRegistered = true
    end
end

function Controller.ResolveSpeakerRoster(view)
    local ctx = type(view) == "table" and view.spec and view.spec.context or nil
    local activeID = tostring(
        (view and view.session and view.session.npcID)
        or (view and view.spec and view.spec.npcID)
        or (ctx and ctx.entry and ctx.entry.id) or ""
    )
    local roster = {}
    if view and type(view.session) == "table" and type(view.session.speakerRoster) == "table" and #view.session.speakerRoster > 0 then
        roster = view.session.speakerRoster
    elseif ctx and type(ctx.speakerRoster) == "table" and #ctx.speakerRoster > 0 then
        roster = ctx.speakerRoster
    elseif view and view.groupConversation and type(view.groupConversation.members) == "table" then
        for i = 1, #view.groupConversation.members do
            local m = view.groupConversation.members[i]
            if m and m.entry then roster[#roster + 1] = m.entry end
        end
    elseif PNC.CompanionTargetResolver and type(PNC.CompanionTargetResolver.CollectNearbyTargets) == "function" then
        local player = (ctx and ctx.player) or (getSpecificPlayer and getSpecificPlayer(0)) or (getPlayer and getPlayer()) or nil
        if player then
            local ok, nearby = pcall(PNC.CompanionTargetResolver.CollectNearbyTargets, player)
            if ok and type(nearby) == "table" then
                for i = 1, #nearby do
                    if nearby[i] and nearby[i].id then roster[#roster + 1] = nearby[i] end
                end
            end
        end
    end
    local currentIndex = 1
    if activeID ~= "" then
        for i = 1, #roster do
            if tostring(roster[i] and roster[i].id or "") == activeID then currentIndex = i; break end
        end
    end
    return roster, currentIndex
end

local function executeSwitch(req)
    local view, session = req.view, req.session
    if type(view) ~= "table" or type(session) ~= "table" then return false end
    session.historyByActor = session.historyByActor or {}
    session.pausedActors = session.pausedActors or {}

    local currentID = tostring(req.fromActorID or "")
    local nextActor = req.toActor
    local nextID = tostring(nextActor and nextActor.id or "")
    if nextID == "" then return false end

    if currentID ~= "" then
        session.historyByActor[currentID] = readLogMessages(view)
        session.pausedActors[currentID] = true
    end
    if type(req.applySwitch) == "function" then req.applySwitch(nextActor, req.toIndex) end

    local saved = session.historyByActor[nextID]
    writeLogMessages(view, (type(saved) == "table" and #saved > 0) and saved or {})

    local poolID = nil
    if req.skipOpeningLine ~= true then
        local line
        line, poolID = Controller.ResolveOpeningLine(session, nextActor, req.partner, req.nextContext, "switch:" .. nextID)
        if line ~= "" then appendLog(view, nextActor.name or nextID, line, "npc") end
    end
    session.activeActorID = nextID
    session.pendingSpeakerSwitch = nil
    return true, poolID
end

function Controller.TickPendingSwitches(explicitNow)
    if #pendingSwitches == 0 then unregisterTickBus(); return 0 end
    local ts, executed = nowMs(explicitNow), 0
    for i = #pendingSwitches, 1, -1 do
        local req = pendingSwitches[i]
        if ts >= (tonumber(req.executeAt) or 0) then
            table.remove(pendingSwitches, i)
            executeSwitch(req)
            executed = executed + 1
        end
    end
    if #pendingSwitches == 0 then unregisterTickBus() end
    return executed
end

function Controller.RequestSpeakerSwitch(view, direction, opts)
    opts = type(opts) == "table" and opts or {}
    if type(view) ~= "table" then return false, "view_unavailable" end
    local session = view.session or opts.session
    if type(session) ~= "table" then session = {}; view.session = session end
    local roster = opts.roster
    if type(roster) ~= "table" or #roster < 2 then return false, "insufficient_participants" end

    local curIdx = tonumber(opts.currentIndex) or 1
    local step = (tonumber(direction) or 1) < 0 and -1 or 1
    local nextIdx = curIdx + step
    if nextIdx < 1 then nextIdx = #roster elseif nextIdx > #roster then nextIdx = 1 end
    local curActor, nextActor = roster[curIdx], roster[nextIdx]
    if not nextActor then return false, "target_unavailable" end

    if session.pendingSpeakerSwitch then
        for i = #pendingSwitches, 1, -1 do
            if pendingSwitches[i] == session.pendingSpeakerSwitch then table.remove(pendingSwitches, i) end
        end
        if #pendingSwitches == 0 then unregisterTickBus() end
        return executeSwitch({
            view = view, session = session, fromActorID = curActor and curActor.id,
            toActor = nextActor, toIndex = nextIdx, partner = opts.partner,
            nextContext = opts.nextContext, applySwitch = opts.applySwitch,
        }), "switched_immediate"
    end

    if opts.skipHandoffLines == true or (tonumber(opts.delayMs) == 0) then
        return executeSwitch({
            view = view, session = session, fromActorID = curActor and curActor.id,
            toActor = nextActor, toIndex = nextIdx, partner = opts.partner,
            nextContext = opts.nextContext, applySwitch = opts.applySwitch,
            skipOpeningLine = opts.skipOpeningLine == true,
        }), "switched_immediate"
    end

    local sayLine, ackLine = Controller.ResolvePauseSwitch(
        curActor, opts.partner, opts.currentContext, "sw:" .. tostring(curActor and curActor.id or "")
    )
    appendLog(view, opts.speakerLabel or "YOU", sayLine, "player")
    appendLog(view, (curActor and curActor.name) or "NPC", ackLine, "npc")
    if type(opts.onHandoffLines) == "function" then pcall(opts.onHandoffLines, sayLine, ackLine, curActor, nextActor) end

    local req = {
        view = view, session = session, fromActorID = curActor and curActor.id,
        toActor = nextActor, toIndex = nextIdx, partner = opts.partner,
        nextContext = opts.nextContext, applySwitch = opts.applySwitch,
        executeAt = nowMs(opts.now) + (tonumber(opts.delayMs) or Controller.SWITCH_DELAY_MS),
    }
    session.pendingSpeakerSwitch = req
    pendingSwitches[#pendingSwitches + 1] = req
    ensureTickBus()
    return true, "handoff_scheduled"
end

function Controller.TriggerStandardizedGoodbye(view, closeFn, opts)
    opts = type(opts) == "table" and opts or {}
    local session = type(view) == "table" and view.session or opts.session
    if type(session) == "table" and session._farewellTriggered == true then
        if type(closeFn) == "function" then closeFn() end
        return true, "already_triggered"
    end
    if type(session) == "table" then
        session._farewellTriggered = true
        if session.pendingSpeakerSwitch then
            for i = #pendingSwitches, 1, -1 do
                if pendingSwitches[i] == session.pendingSpeakerSwitch then table.remove(pendingSwitches, i) end
            end
            session.pendingSpeakerSwitch = nil
            if #pendingSwitches == 0 then unregisterTickBus() end
        end
    end
    local fw = Controller.ResolveFarewell(opts.actor, opts.partner, opts.context, opts.salt)
    if type(view) == "table" then
        appendLog(view, opts.speakerLabel or "YOU", fw.playerLine, "player")
        appendLog(view, (opts.actor and opts.actor.name) or "NPC", fw.npcReply, "npc")
    end
    if type(opts.onFarewellLines) == "function" then pcall(opts.onFarewellLines, fw.playerLine, fw.npcReply) end
    if type(closeFn) == "function" then closeFn() end
    return true, fw
end

function Controller.Reset()
    pendingSwitches = {}
    unregisterTickBus()
end

do
    local ok, socialLines = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationSocialLines")
    if ok and type(socialLines) == "table" and type(socialLines.RegisterProvider) == "function" then
        socialLines.RegisterProvider({
            ResolvePauseSwitch = function(context, seed)
                return Controller.ResolvePauseSwitch({ id = context and context.npcID, role = context and context.traderRole }, nil, context, seed)
            end,
            ResolveResume = function(context, seed)
                local actor = { id = context and context.npcID, role = context and context.traderRole }
                return Controller.ResolveOpeningLine({ pausedActors = { [tostring(actor.id or "")] = true } }, actor, nil, context, seed)
            end,
            ResolveFarewell = function(context, seed)
                local fw = Controller.ResolveFarewell({ id = context and context.npcID, role = context and context.traderRole }, nil, context, seed)
                return type(fw) == "table" and { playerLine = fw.playerLine, npcReply = fw.npcReply } or nil
            end,
        })
    end
end

return Controller
