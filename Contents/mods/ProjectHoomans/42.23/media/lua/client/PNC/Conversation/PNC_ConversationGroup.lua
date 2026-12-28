-- Client-local group conversation coordinator.
--
-- Nearby mode has one visible conversation queue, but each participant keeps
-- its own semantic router, context, and authoritative action request.  This
-- module only coordinates those boundaries; it never mutates world state.
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Group = PNC.Conversation.Group or {}
PNC.Conversation.Group = Group

Group.VERSION = 1
Group.MAX_PARTICIPANTS = 12
Group.MAX_EVENTS = 16
Group.MAX_INPUT_LENGTH = 4000


require "PNC/Conversation/PNC_ConversationGroup_Core"
do -- [folded from PNC_ConversationGroup_Addressing]
local Group = PNC.Conversation.Group
local Internal = Group.Internal
local memberFor = Internal.MemberFor
local normalizedName = Internal.NormalizedName

local function collectIDs(self, value, output, depth)
    if type(value) ~= "table" then return end
    depth = tonumber(depth) or 0
    if depth >= 5 then return end
    local id = value.id or value.entityID or value.npcID
    id = tostring(id or "")
    if id ~= "" and memberFor(self, id) then output[id] = true end
    for key, child in pairs(value) do
        if type(child) == "table"
            and (key == "target" or key == "recipient"
                or key == "actor" or key == "destination")
        then
            collectIDs(self, child, output, depth + 1)
        end
    end
end

function Group:AddressedIDs(result, rawText)
    local addressed = {}
    local ir = result and result.ir or nil
    local ext = type(ir) == "table" and type(ir.extensions) == "table" and ir.extensions or nil
    local scope = ext and type(ext.audienceScope) == "table" and ext.audienceScope or nil
    if scope then
        if scope.scope == "GROUP" then
            -- Explicit group broadcast ("you all", "everyone"): all members respond.
            return addressed
        elseif scope.scope == "INDIVIDUAL" and type(scope.targetIDs) == "table" then
            for i = 1, #scope.targetIDs do
                local tid = tostring(scope.targetIDs[i] or "")
                if tid ~= "" and memberFor(self, tid) then
                    addressed[tid] = true
                end
            end
            for _ in pairs(addressed) do return addressed end
        elseif scope.scope == "GROUP_EXCEPT" and type(scope.excludeIDs) == "table" then
            local excluded = {}
            for i = 1, #scope.excludeIDs do
                excluded[tostring(scope.excludeIDs[i] or "")] = true
            end
            for i = 1, #(self.members or {}) do
                local m = self.members[i]
                if m and m.id ~= nil and not excluded[tostring(m.id)] then
                    addressed[m.id] = true
                end
            end
            for _ in pairs(addressed) do return addressed end
        end
    end
    if ext and ext.vocativeTargetID ~= nil then
        local vid = tostring(ext.vocativeTargetID)
        if vid ~= "" and memberFor(self, vid) then
            addressed[vid] = true
            return addressed
        end
    end
    if type(ir) == "table" then
        collectIDs(self, ir.target, addressed, 0)
        collectIDs(self, ir.recipient, addressed, 0)
        collectIDs(self, ir.destination, addressed, 0)
    end
    local count = 0
    for _ in pairs(addressed) do count = count + 1 end
    if count > 0 then return addressed end
    -- Skip duplicate raw name scan when Core GroupAddressing already resolved scope.
    if ext and type(ext.addressing) == "table" then return addressed end

    local normalized = normalizedName(rawText, self.entityResolver)
    if normalized == "" then return addressed end
    local padded = " " .. normalized .. " "
    for index = 1, #self.members do
        local member = self.members[index]
        local aliases = { member.firstName, member.name }
        for aliasIndex = 1, #aliases do
            local alias = normalizedName(aliases[aliasIndex], self.entityResolver)
            if alias ~= ""
                and string.find(padded, " " .. alias .. " ", 1, true)
            then
                addressed[member.id] = true
                break
            end
        end
    end
    return addressed
end

function Group:ShouldRespond(member, result, rawText)
    local addressed = self:AddressedIDs(result, rawText)
    local hasAddress = false
    for _ in pairs(addressed) do
        hasAddress = true
        break
    end
    if not hasAddress then return true end
    return addressed[member.id] == true
end
end
do -- [folded from PNC_ConversationGroup_Camp]
local Group = PNC.Conversation.Group
local Internal = Group.Internal
local runtimeNow = Internal.RuntimeNow
local audit = Internal.Audit

local function cloneIR(value)
    local semantics = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
    local ir = semantics and semantics.IR or nil
    if ir and type(ir.Clone) == "function" then return ir.Clone(value) end
    return value
end

local function actionName(result)
    local decision = result and result.decision or nil
    local ir = result and result.ir or nil
    local intent = decision and decision.actionIntent or nil
    return decision and decision.action
        or ir and ir.action
        or type(intent) == "table" and intent.action
        or ""
end

local function isBroadcastCamp(self, result, value)
    local addressed
    if string.upper(tostring(actionName(result))) ~= "CAMP" then
        return false
    end
    if type(self.AddressedIDs) ~= "function" then return true end
    local ok
    ok, addressed = pcall(self.AddressedIDs, self, result, value)
    if not ok or type(addressed) ~= "table" then return true end
    for _ in pairs(addressed) do return false end
    return true
end

-- CAMP is a group-wide world action, but its acknowledgement remains a
-- multi-speaker conversation. Reuse the primary semantic result and action
-- transport result; only enqueue the other speakers. This keeps one server
-- command and one semantic interpretation while preserving group dialogue.
function Group:QueueGroupCampResponses(value, primaryResult, actionResult)
    local input = self.dialogueInput
    local internal = input and input.Internal or nil
    local primary = self.primaryHost
    local queued = 0
    if not internal or not primary or not primaryResult then
        return 0, "group_camp_response_unavailable"
    end
    local primaryMember = self:MemberForHost(primary)
    if primaryMember and self:ShouldRespond(primaryMember, primaryResult, value)
    then
        queued = 1
    end
    for index = 1, #self.members do
        local member = self.members[index]
        local host = member.host
        if host ~= primary and self:ShouldRespond(member, primaryResult, value)
            and type(internal.QueueDeterministicResponse) == "function"
        then
            local responseQueued = internal.QueueDeterministicResponse(
                host,
                value,
                primaryResult,
                actionResult,
                {
                    groupConversation = self,
                    session = self:PrimarySession(),
                    speakerID = member.id,
                    speakerName = member.name,
                    participants = self.participantIDs,
                    groupID = self.id,
                    groupTurnID = self.activeTurn and self.activeTurn.id,
                }
            )
            if responseQueued == true then queued = queued + 1 end
        end
    end
    if self.activeTurn then self.activeTurn.responseCount = queued end
    audit(self, "semantic.group.camp_responses_queued", {
        groupID = self.id,
        turnID = self.activeTurn and self.activeTurn.id,
        responseCount = queued,
        actionDispatchCount = 1,
    })
    return queued, "group_camp_responses_queued"
end



Internal.CloneIR = cloneIR
Internal.ActionName = actionName
Internal.IsBroadcastCamp = isBroadcastCamp

require "PNC/Conversation/PNC_ConversationGroup_Fanout_MemberDispatch"
require "PNC/Conversation/PNC_ConversationGroup_Fanout"
end
do -- [folded from PNC_ConversationGroup_Submit]
local Group = PNC.Conversation.Group
local Internal = Group.Internal
local buildMembers = Internal.BuildMembers
local safeID = Internal.SafeID
local audit = Internal.Audit
local copyIDs = Internal.CopyIDs
local isBroadcastCamp = Internal.IsBroadcastCamp

function Group:Submit(value, part)
    if self.closed == true then return false, "group_closed" end
    if self.submitting == true then return false, "group_submit_busy" end
    local input = self.dialogueInput
    local internal = input and input.Internal or nil
    local primary = self.primaryHost
    if not internal or type(internal.SubmitSingle) ~= "function"
        or not primary
    then
        return false, "group_input_unavailable"
    end

    self.submitting = true
    self:BeginTurn(value)
    local participants = {}
    for i = 1, #(self.members or {}) do
        local m = self.members[i]
        if m and m.id ~= nil then
            participants[#participants + 1] = {
                id = m.id,
                name = m.name,
                firstName = m.firstName,
            }
        end
    end
    local prevParticipants = primary.spec and primary.spec.context
        and primary.spec.context.groupParticipants or nil
    local prevWM = primary.spec and primary.spec.context and primary.spec.context.workingMemory or nil
    local prevFloor = primary.spec and primary.spec.context and primary.spec.context.groupFloor or nil
    local wm = self:GetWorkingMemory()
    local CoreFloor = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConversationFloor or nil
    if primary.spec and type(primary.spec.context) == "table" then
        primary.spec.context.groupParticipants = participants
        primary.spec.context.workingMemory = wm
        primary.spec.context.groupFloor = CoreFloor and CoreFloor.Get(self.id) or nil
    end
    -- Build the actor-independent shared player/world snapshot ONCE per submit.
    -- Never share primary's npcID, relationship, npcState, npcKnowledge, or orderKind.
    local SHARED_SNAPSHOT_KEYS = {
        "playerTraits",
        "worldContext",
        "locationObservation",
        "engineFacts",
        "llmEnabled",
        "llmAvailable",
        "llmProviderStatus",
        "llmProviderReason",
    }
    if type(internal.ShallowContext) == "function" then
        local fullPrimaryCtx = internal.ShallowContext(primary)
        if type(fullPrimaryCtx) == "table" then
            local snap = {}
            for i = 1, #SHARED_SNAPSHOT_KEYS do
                local k = SHARED_SNAPSHOT_KEYS[i]
                if fullPrimaryCtx[k] ~= nil then snap[k] = fullPrimaryCtx[k] end
            end
            self._sharedTurnSnapshot = snap
        else
            self._sharedTurnSnapshot = nil
        end
    else
        self._sharedTurnSnapshot = nil
    end
    primary.semanticRequestID = self:RequestID(
        tostring(primary.spec and primary.spec.npcID or "primary")
    )
    local ok, accepted, reason = pcall(
        internal.SubmitSingle, primary, value, part)
    primary.semanticRequestID = nil
    if primary.spec and type(primary.spec.context) == "table" then
        primary.spec.context.groupParticipants = prevParticipants
        primary.spec.context.workingMemory = prevWM
        primary.spec.context.groupFloor = prevFloor
    end
    if not ok then
        self._sharedTurnSnapshot = nil
        self.submitting = false
        audit(self, "semantic.group.submit_failed", {
            groupID = self.id,
            turnID = self.activeTurn and self.activeTurn.id,
            reason = tostring(accepted),
        })
        return false, "group_submit_failed"
    end

    local primaryResult = primary.lastSemanticDialogueResult
    local primaryActionResult = primary.lastSemanticActionResult
    local decision = primaryResult and primaryResult.decision or nil
    if decision and (decision.branch == "FAREWELL_ACKNOWLEDGED"
        or decision.closeConversation == true)
    then
        for _, member in ipairs(self.members or {}) do
            local host = member and member.host
            local st = host and (host.lifecycleState
                or (host.spec and host.spec.context
                    and host.spec.context.conversationLifecycleState))
            if type(st) == "table" then st.farewellEvaluated = true end
        end
    elseif accepted == true and primaryResult
        and decision
        and decision.route ~= "llm_fallback"
        and not decision.giftOffer
        and not decision.giftConsent
    then
        if isBroadcastCamp(self, primaryResult, value) then
            self:QueueGroupCampResponses(
                value, primaryResult, primaryActionResult)
        else
            self:Fanout(value, primaryResult)
        end
    end
    self._sharedTurnSnapshot = nil
    self.submitting = false
    return accepted, reason
end

function Group:GetWorkingMemory()
    if self.workingMemory == nil then
        local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
        if not WM then
            local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
            WM = (ok and type(mod) == "table") and mod or nil
        end
        if WM and type(WM.New) == "function" then
            self.workingMemory = WM.New()
        end
    end
    return self.workingMemory
end

function Group:SubmitSemanticNavigationFrame(frame, value)
    if type(frame) ~= "table" then
        return false, "navigation_frame_invalid"
    end
    value = tostring(value or frame.utterance or frame.textFallback or "")
    if value == "" then return false, "navigation_frame_text_missing" end
    return self:Submit(value, {
        semanticFrame = frame,
        navigationFrame = true,
    })
end

function Group.Create(primaryHost, hosts, entries, player, options)
    options = type(options) == "table" and options or {}
    local members = buildMembers(hosts, entries)
    if not primaryHost or #members == 0 then
        return nil, "group_participant_unavailable"
    end
    local base = primaryHost.session and primaryHost.session.conversationID
        or primaryHost.spec and primaryHost.spec.npcID or "conversation"
    local self = {
        version = Group.VERSION,
        id = "group:" .. safeID(base),
        player = player,
        mode = options.mode,
        dialogueInput = options.dialogueInput,
        semanticDiagnostics = options.semanticDiagnostics,
        entityResolver = options.entityResolver,
        turnSequence = 0,
        events = {},
        activeTurn = nil,
        submitting = false,
        closed = false,
    }
    setmetatable(self, { __index = Group })
    local rebound, reason = self:Rebind(hosts, entries, primaryHost)
    if not rebound then return nil, reason end
    audit(self, "semantic.group.created", {
        groupID = self.id,
        participantCount = #self.members,
        participantIDs = copyIDs(self.participantIDs),
        mode = self.mode,
    })
    return self
end
end
return Group
