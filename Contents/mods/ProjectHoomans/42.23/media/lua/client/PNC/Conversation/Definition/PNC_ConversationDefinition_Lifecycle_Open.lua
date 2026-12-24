PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
-- Conversation open and ceasefire entry points.

local Conversation = PNC.Conversation
local Relationship = Conversation.Relationship
local Lifecycle = Conversation.Lifecycle
local IdentityPresentation = PNC.NPCIdentityPresentation
local TalkStart = Conversation.TalkStart
    or require "PNC/Conversation/PNC_ConversationTalkStart"

local function auditTalkStart(eventName, projection, extra)
    local diagnostics = PNC.ConvoEngine
        and PNC.ConvoEngine.SemanticDiagnostics or nil
    if not diagnostics or type(diagnostics.Record) ~= "function" then
        return false
    end
    local data = {
        entryID = projection and projection.entryID,
        targetType = projection and projection.targetType,
        tacticalClass = projection and projection.tacticalClass,
        route = projection and projection.route,
        routeReason = projection and projection.routeReason,
        available = projection and projection.availability
            and projection.availability.available,
        availabilityReason = projection and projection.availability
            and projection.availability.reason,
        hostileInlineAvailable = projection
            and projection.hostileInlineAvailable,
        hostileInlineReason = projection
            and projection.hostileInlineReason,
    }
    for key, value in pairs(type(extra) == "table" and extra or {}) do
        data[key] = value
    end
    return diagnostics.Record(eventName, data)
end

function Conversation.RequestCeasefire(context)
    return Lifecycle and Lifecycle.RequestCeasefire
        and Lifecycle.RequestCeasefire(context) or false
end

function Conversation.HandleCeasefireResult(args)
    args = type(args) == "table" and args or {}
    Conversation.lastCeasefireResult = args
    pcall(require, "PNC/Dialogue/Social/membership_and_actions")
    local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.Dialogue or nil
    local poolID = args.ok == true
        and "social.ceasefire.accepted" or "social.ceasefire.rejected"
    local value = Dialogue and type(Dialogue.Select) == "function"
        and Dialogue.Select(poolID, { actorID = tostring(args.npcID or "npc") }, nil, tostring(args.npcID or "ceasefire"))
        or (args.ok == true
            and "Alright - weapons down. Don't make me regret holding fire."
            or "Too late for talking. Back off!")
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or getPlayer and getPlayer() or nil
    if player and HaloTextHelper and HaloTextHelper.addText then
        HaloTextHelper.addText(player, value)
    end
    return args.ok == true, args.reason
end

function Conversation.Open(entry, player, forcedTime)
    local npcID = tostring(entry and entry.id or "debug-npc")
    local talkStart = TalkStart.Project(entry, player, {
        source = "native",
    })
    auditTalkStart("native.talk.start", talkStart)
    -- Hostile NPCs use the compact nameplate chat route. Opening the full
    -- conversation view first would create a normal scene lease and let the
    -- combat safety gate reject it before the player can type anything.
    -- Keep this handoff targeted to the selected entry so it cannot silently
    -- switch the player to the nearest unrelated NPC.
    if talkStart.route == "hostile_inline"
        and Conversation.InlineChat
        and Conversation.InlineChat.OpenForTarget
    then
        local handedOff = Conversation.InlineChat.OpenForTarget(entry)
        auditTalkStart("native.talk.inline_handoff", talkStart, {
            handedOff = handedOff == true,
        })
        if not handedOff then
            -- Continue through the production fallback conversation when the
            -- optional inline provider cannot open its selected target.
            talkStart.route = "hostile_full_conversation"
            talkStart.routeReason = "hostile_inline_handoff_rejected"
        else
            Relationship.RequestPresentation(npcID)
            if PNC.Client and PNC.Client.RequestNPCKnowledge then
                PNC.Client.RequestNPCKnowledge(npcID)
            end
            return nil
        end
    end
    local state = PNC.Network and PNC.Network.ClientState
    if state then
        state.npcPresentations = state.npcPresentations or {}
        local current = state.npcPresentations[npcID]
        if not current or current.state ~= "known" then
            current = current or { npcID = npcID }
            current.npcID = npcID
            if IdentityPresentation.IsNameKnown(entry) then
                current.state = "known"
                current.canAskName = false
                current.knowledgePending = false
                state.npcPresentations[npcID] = current
            else
                -- Unknown identity is a valid conversational state. The
                -- request for the player's latest knowledge is a separate
                -- transport concern and must never replace the category menu.
                if current.state ~= "unknown" then current.state = "unknown" end
                if current.canAskName == nil then current.canAskName = true end
                current.requestState = "loading"
                current.knowledgePending = true
                state.npcPresentations[npcID] = current
            end
        end
    end
    local definition = Conversation.BuildDefinition(
        entry,
        player,
        forcedTime,
        talkStart
    )
    local view = PsychopatzCore.Conversation.Open(definition)
    auditTalkStart("native.talk.view_result", talkStart, {
        opened = view ~= nil,
        conversationID = view and view.session
            and view.session.conversationID or nil,
    })
    if view then
        -- The semantic projection is rendered through Core's native choices
        -- part. Refresh once after Core has created the session; subsequent
        -- semantic turns refresh the same part through the input lifecycle.
        local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
        local internal = input and input.Internal or nil
        -- Keep the just-opened native host discoverable by the same semantic
        -- request/composer path used by later choice clicks. This reference
        -- is runtime-only; it is never persisted or sent over the network.
        if input then input.ActiveView = view end
        if internal and type(internal.RefreshRootSuggestions) == "function" then
            internal.RefreshRootSuggestions(view)
        end
        -- Core's audit panel is created while Core.Open constructs the view,
        -- so publish the route marker on the shared view for its live
        -- component report. The Hoomans overlay remains the fallback when
        -- a stale Core copy has no native audit panel.
        view.pncRouteSource = "PNC.Conversation.Open [Workshop/ProjectHoomans]"
    end
    -- Core owns the full view, but this route-level marker is intentionally
    -- independent of the Core overlay. It exposes stale/mismatched Core
    -- copies instead of silently assuming the source trees are loaded.
    local runtimeDebugEnabled = view
        and PsychopatzCore
        and PsychopatzCore.Conversation
        and type(PsychopatzCore.Conversation.IsRuntimeDebugEnabled)
            == "function"
        and PsychopatzCore.Conversation.IsRuntimeDebugEnabled(view.spec)
    if view and runtimeDebugEnabled and not view.debugOverlay
        and PNCConversationRuntimeDebugOverlay
        and type(view.addToUIManager) == "function"
    then
        local overlay = PNCConversationRuntimeDebugOverlay:new(view)
        overlay:initialise()
        overlay:instantiate()
        overlay:addToUIManager()
        if overlay.setAlwaysOnTop then overlay:setAlwaysOnTop(true) end
        if overlay.bringToTop then overlay:bringToTop() end
        view.pncRuntimeDebugOverlay = overlay
    end
    if view and view.setAlwaysOnTop then view:setAlwaysOnTop(true) end
    if view and view.bringToTop then view:bringToTop() end
    Relationship.RequestPresentation(definition.npcID)
    if PNC.Client and PNC.Client.RequestNPCKnowledge then
        PNC.Client.RequestNPCKnowledge(definition.npcID)
    end
    return view
end

-- Unified Radio OS conversation entry point for ProjectHoomans contacts.
-- Opens the EXACT same Core PsychopatzCore.Conversation.OpenInline(spec) shell
-- anchored to the walkie-talkie/HAM device as DynamicTrading (zero split UI).
function Conversation.OpenRadio(entry, player, radioOpts)
    radioOpts = type(radioOpts) == "table" and radioOpts or {}
    if type(entry) ~= "table" or entry.id == nil then
        return nil, "npc_entry_required"
    end
    player = player
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer())
        or nil
    local npcID = tostring(entry.id)
    local coreConv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if not coreConv or type(coreConv.OpenInline) ~= "function" then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversation")
        coreConv = (ok and type(loaded) == "table" and loaded) or (PsychopatzCore and PsychopatzCore.Conversation)
    end
    if not coreConv or type(coreConv.OpenInline) ~= "function" then
        return nil, "core_open_inline_unavailable"
    end

    local definition = Conversation.BuildDefinition(entry, player, nil, nil)
    definition.mode = "radio"
    definition.surface = "inline_radio"
    definition.surfaceProfile = "radio"
    definition.channelFreqKhz = tonumber(radioOpts.channelFreqKhz) or nil
    definition.signalInfo = radioOpts.signalInfo
    definition.maxTranscriptLines = 4
    definition.draggable = false
    definition.context = type(definition.context) == "table" and definition.context or {}
    definition.context.channel = "radio"
    definition.context.channelMedium = "radio"
    definition.context.channelRemote = true
    definition.context.abstractConversation = true
    definition.context.signalInfo = radioOpts.signalInfo

    -- Inject radio-bridge companion choices (reusing existing HomeDutyService
    -- follow / return-home actions with zero split movement systems).
    local isCompanion = radioOpts.isCompanion == true
        or entry.recruited == true
        or entry.colonyOwned == true
        or (PNC.ClientCompanionAuthority
            and type(PNC.ClientCompanionAuthority.IsCompanion) == "function"
            and PNC.ClientCompanionAuthority.IsCompanion(entry) == true)
    if isCompanion and type(definition.nodes) == "table"
        and type(definition.nodes.greeting) == "table"
    then
        local existing = type(definition.nodes.greeting.choices) == "table"
            and definition.nodes.greeting.choices or {}
        local sig = type(radioOpts.signalInfo) == "table" and radioOpts.signalInfo or nil
        local function formatCheckIn()
            local statusLabel = tostring(entry.activity or entry.job or entry.presenceState or "holding steady")
            local healthLabel = type(entry.health) == "string" and entry.health
                or (type(entry.health) == "table" and entry.health.state) or "alright"
            local locHint = (sig and sig.bearing and sig.distBand and sig.bearing ~= "HERE")
                and ("about " .. tostring(sig.distBand) .. " " .. tostring(sig.bearing) .. " of you")
                or "not far from your grid"
            return "Copy - I'm " .. locHint .. ", " .. statusLabel .. ". Feeling " .. tostring(healthLabel) .. "."
        end
        local radioChoices = {
            {
                id = "pnc.radio.follow_me",
                text = "Head my way (Follow me)",
                utterance = "Pack up and head toward my position.",
                order = 5,
                response = function()
                    if PNC.Client and type(PNC.Client.RequestColonyAction) == "function" then
                        local ok, reason = PNC.Client.RequestColonyAction("colonist_follow", { npcID = npcID })
                        if ok then
                            return "Copy that - heading toward your coordinates now."
                        end
                        if tostring(reason or "") == "WORK_ORDER_IN_PROGRESS" then
                            return "Hands are full finishing a build here - call back once I'm clear."
                        end
                        return "Can't break away right now (" .. tostring(reason or "busy") .. ")."
                    end
                    return "Can't lock onto your channel right now."
                end,
            },
            {
                id = "pnc.radio.return_home",
                text = "Head back to base",
                utterance = "Fall back to base when you can.",
                order = 6,
                response = function()
                    if PNC.Client and type(PNC.Client.RequestColonyAction) == "function" then
                        local ok, reason = PNC.Client.RequestColonyAction("colonist_home", { npcID = npcID })
                        if ok then
                            return "Roger - heading back to base now."
                        end
                        return "Can't head back right now (" .. tostring(reason or "no_base") .. ")."
                    end
                    return "Radio relay unavailable right now."
                end,
            },
            {
                id = "pnc.radio.check_in",
                text = "Report in (status & location)",
                utterance = "Status check - where are you and how are you holding up?",
                order = 7,
                response = formatCheckIn,
            },
        }
        for i = 1, #existing do
            radioChoices[#radioChoices + 1] = existing[i]
        end
        definition.nodes.greeting.choices = radioChoices
        if type(definition.nodes.menu) == "table" then
            definition.nodes.menu.choices = radioChoices
        end
    end

    definition.onInlineSubmit = function(owner, value, widget)
        local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
        if input and type(input.Submit) == "function" then
            return input.Submit(owner, value, widget)
        end
        return false, "semantic_input_unavailable"
    end

    local host, reason = coreConv.OpenInline(definition)
    if host then
        local input = PNC.ConvoEngine and PNC.ConvoEngine.DialogueInput or nil
        local internal = input and input.Internal or nil
        if input then input.ActiveView = host end
        if internal and type(internal.RefreshRootSuggestions) == "function" then
            pcall(internal.RefreshRootSuggestions, host)
        end
        Relationship.RequestPresentation(npcID)
        if PNC.Client and PNC.Client.RequestNPCKnowledge then
            PNC.Client.RequestNPCKnowledge(npcID)
        end
    end
    return host, reason
end
