-- Build 42.20 compatibility entry for conversation definitions.
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

require "PNC/ConvoEngine/PNC_SemanticAddressResolver"
if not PNC.Conversation.Audience then
    require "PNC/Conversation/PNC_ConversationAudience"
end

require "PNC/Conversation/Definition/PNC_ConversationDefinition_Context"
require "PNC/Conversation/Definition/PNC_ConversationDefinition_Builder"
-- [folded from PNC_ConversationDefinition_Lifecycle.lua]
-- Stable conversation-definition lifecycle entry point.
-- Keep this module path and Conversation API compatible with callers.
pcall(require, "PNC/Conversation/PNC_ConversationRuntimeDebugOverlay")

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
local Conversation = PNC.Conversation
Conversation.DefinitionLifecycleInternal =
    Conversation.DefinitionLifecycleInternal or {}

-- [folded from PNC_ConversationDefinition_Lifecycle_Open.lua]
do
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

    -- Detect nearby-live radio call (<= 18 tiles on same floor): live NPC
    -- turns to face you and reacts with confusion why you're calling them on
    -- the walkie while standing right next to them!
    local liveBody = PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(npcID) or entry.zombie
    local nearbyLive, nearbyDist = false, nil
    if liveBody and player
        and type(liveBody.getX) == "function" and type(liveBody.getY) == "function"
        and type(player.getX) == "function" and type(player.getY) == "function"
    then
        local dead = type(liveBody.isDead) == "function" and select(2, pcall(liveBody.isDead, liveBody)) == true
        if not dead then
            local okP, px, py, pz = pcall(function()
                return tonumber(player:getX()), tonumber(player:getY()),
                    type(player.getZ) == "function" and tonumber(player:getZ()) or 0
            end)
            local okN, nx, ny, nz = pcall(function()
                return tonumber(liveBody:getX()), tonumber(liveBody:getY()),
                    type(liveBody.getZ) == "function" and tonumber(liveBody:getZ()) or 0
            end)
            if okP and okN and px and py and nx and ny
                and math.abs((pz or 0) - (nz or 0)) < 1
            then
                local dx, dy = nx - px, ny - py
                local dSq = dx * dx + dy * dy
                if dSq <= (18 * 18) then
                    nearbyLive = true
                    nearbyDist = math.sqrt(dSq)
                    if type(liveBody.faceLocationF) == "function" then
                        pcall(liveBody.faceLocationF, liveBody, px, py)
                    elseif type(liveBody.faceLocation) == "function" then
                        pcall(liveBody.faceLocation, liveBody, px, py)
                    end
                end
            end
        end
    end

    local isCompanion = radioOpts.isCompanion == true
        or entry.recruited == true
        or entry.colonyOwned == true
        or (PNC.ClientCompanionAuthority
            and type(PNC.ClientCompanionAuthority.IsCompanion) == "function"
            and PNC.ClientCompanionAuthority.IsCompanion(entry) == true)

    -- Pass mode="radio" directly into BuildDefinition so TopicRegistry
    -- evaluates modes={"radio"} and RootChoices_RadioSpecs natively with zero
    -- ad-hoc choicePresentation wrappers.
    local definition = Conversation.BuildDefinition(entry, player, nil, nil, {
        mode = "radio",
        channel = "radio",
        channelNearbyLive = nearbyLive,
        channelNearbyDistance = nearbyDist,
        signalInfo = radioOpts.signalInfo,
        isCompanion = isCompanion,
    })
    definition.mode = "radio"
    definition.surface = "inline_radio"
    definition.surfaceProfile = "radio"
    definition.channelFreqKhz = tonumber(radioOpts.channelFreqKhz) or nil
    definition.signalInfo = radioOpts.signalInfo
    definition.maxTranscriptLines = 4
    definition.draggable = false
    -- Strict radio speaker isolation: NEVER mirror nearby street combat/squad
    -- chatter (e.g., Floyd shouting next to you) into a radio call with Iris.
    definition.ambientMirrorPolicy = "none"
    definition.matchActorID = function(aKey, sKey)
        return tostring(aKey or "") == npcID
            or (sKey ~= nil and sKey ~= "" and tostring(sKey) == npcID)
    end
    definition.context = type(definition.context) == "table" and definition.context or {}
    definition.context.channel = "radio"
    definition.context.channelMedium = "radio"
    definition.context.channelRemote = true
    definition.context.abstractConversation = true
    definition.context.signalInfo = radioOpts.signalInfo
    definition.nearbyLive = nearbyLive
    definition.nearbyDistance = nearbyDist
    definition.context.channelNearbyLive = nearbyLive
    definition.context.channelNearbyDistance = nearbyDist

    if nearbyLive and type(definition.nodes) == "table" and type(definition.nodes.greeting) == "table" then
        local gruff = type(entry.personality) == "table"
            and (tonumber(entry.personality.aggression) or 0) >= 55
        definition.nodes.greeting.text = gruff
            and "Turn that down - I'm standing right here! You trying to pull every walker on the block?"
            or "Uh... I'm standing right next to you. Why are you calling me on the walkie?"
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
end
require "PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Refresh"
require "PNC/Conversation/Definition/PNC_ConversationDefinition_Lifecycle_Disclosure"
return PNC.Conversation
