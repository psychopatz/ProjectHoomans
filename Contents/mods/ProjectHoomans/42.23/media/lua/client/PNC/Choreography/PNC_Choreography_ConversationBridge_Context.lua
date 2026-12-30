-- Context resolution, failure notification, contact safety, and view/danger
-- lifecycle helpers for PNC_Choreography_ConversationBridge.

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Bridge = Opera.ConversationBridge or {}
Opera.ConversationBridge = Bridge
Bridge.Internal = Bridge.Internal or {}
local I = Bridge.Internal

local function getChannel()
    return PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Channel or nil
end

local function nowMs()
    local core = PNC and PNC.Core or nil
    if core and type(core.Now) == "function" then
        return tonumber(core.Now()) or 0
    end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    return 0
end
I.nowMs = nowMs

local function resolveLocalPlayer(ctx)
    if type(ctx) == "table" and ctx.player then return ctx.player end
    local client = Opera.Client
    if client and type(client.GetLocalPlayer) == "function" then
        local p = client.GetLocalPlayer()
        if p then return p end
    end
    local players = PsychopatzCore and PsychopatzCore.Players or nil
    if players and type(players.GetLocal) == "function" then
        local p = players.GetLocal()
        if p then return p end
    end
    if getSpecificPlayer then return getSpecificPlayer(0) end
    return nil
end
I.resolveLocalPlayer = resolveLocalPlayer

local REASON_MESSAGES = {
    blocked_space = { key = "UI_PNC_ChoreoErr_BlockedSpace", fallback = "Not enough room here." },
    player_anchor_square_unavailable = { key = "UI_PNC_ChoreoErr_BlockedSpace", fallback = "Not enough room here." },
    player_movement_busy = { key = "UI_PNC_ChoreoErr_PlayerBusy", fallback = "Finish what you're doing first." },
    scene_already_active = { key = "UI_PNC_ChoreoErr_Busy", fallback = "Already in a scene." },
    scene_debounce = { key = "UI_PNC_ChoreoErr_Cooldown", fallback = "Give it a moment." },
    out_of_range = { key = "UI_PNC_ChoreoErr_OutOfRange", fallback = "Move closer first." },
    player_in_vehicle = { key = "UI_PNC_ChoreoErr_InVehicle", fallback = "Step out of the vehicle first." },
    player_in_combat = { key = "UI_PNC_ChoreoErr_InCombat", fallback = "Too dangerous right now." },
    npc_in_combat = { key = "UI_PNC_ChoreoErr_InCombat", fallback = "Too dangerous right now." },
    npc_sleeping = { key = "UI_PNC_ChoreoErr_Sleeping", fallback = "They're asleep." },
    npc_dead = { key = "UI_PNC_ChoreoErr_Unavailable", fallback = "Can't do that right now." },
    actor_unavailable = { key = "UI_PNC_ChoreoErr_Unavailable", fallback = "Can't do that right now." },
    phase_timeout = { key = "UI_PNC_ChoreoErr_Recovered", fallback = "Scene interrupted and recovered." },
    watchguard_client_timeout = { key = "UI_PNC_ChoreoErr_Recovered", fallback = "Scene interrupted and recovered." },
    watchguard_error = { key = "UI_PNC_ChoreoErr_Recovered", fallback = "Scene interrupted and recovered." },
}

local function formatFailureMessage(reason)
    local raw = string.lower(tostring(reason or ""))
    if raw == "" then return nil end
    local entry = REASON_MESSAGES[raw]
    if not entry then
        if string.find(raw, "danger", 1, true) ~= nil
            or string.find(raw, "threat", 1, true) ~= nil
            or string.find(raw, "combat", 1, true) ~= nil
        then
            entry = REASON_MESSAGES.player_in_combat
        elseif string.find(raw, "timeout", 1, true) ~= nil
            or string.find(raw, "watchguard", 1, true) ~= nil
        then
            entry = REASON_MESSAGES.phase_timeout
        elseif string.find(raw, "blocked", 1, true) ~= nil
            or string.find(raw, "space", 1, true) ~= nil
        then
            entry = REASON_MESSAGES.blocked_space
        elseif string.find(raw, "busy", 1, true) ~= nil then
            entry = REASON_MESSAGES.player_movement_busy
        end
    end
    if not entry then return nil end
    if type(getTextOrNull) == "function" then
        local localized = getTextOrNull(entry.key)
        if type(localized) == "string" and localized ~= "" then
            return localized
        end
    end
    return entry.fallback
end

function Bridge.NotifyFailure(reason, opts)
    opts = type(opts) == "table" and opts or {}
    local msg = formatFailureMessage(reason)
    if not msg then return false, nil end
    local now = tonumber(opts.now) or nowMs()
    local throttleKey = tostring(opts.actorID or "local") .. ":" .. tostring(reason or "")
    local lastAt = tonumber(Bridge._lastNotifyByKey[throttleKey]) or 0
    if now > 0 and lastAt > 0 and (now - lastAt) < Bridge.NOTIFY_COOLDOWN_MS then
        return false, msg
    end
    Bridge._lastNotifyByKey[throttleKey] = now

    local view = opts.view
    if view and type(view.isVisible) == "function" and view:isVisible() == true
        and type(view.session) == "table" and type(view.session.append) == "function"
    then
        pcall(view.session.append, view.session, {
            speakerKind = "system",
            text = msg,
        })
        return true, msg
    end
    local player = opts.player or resolveLocalPlayer(opts)
    if player and HaloTextHelper and type(HaloTextHelper.addText) == "function" then
        local color = HaloTextHelper.getColorRed and HaloTextHelper.getColorRed() or nil
        pcall(HaloTextHelper.addText, player, msg, color)
        return true, msg
    end
    return false, msg
end

local function slotAllowsKind(def, kind)
    if type(def) ~= "table" then return false end
    if def.kind ~= nil then return def.kind == kind end
    if type(def.allowedKinds) == "table" then
        for i = 1, #def.allowedKinds do
            if def.allowedKinds[i] == kind then return true end
        end
    end
    return false
end

function I.buildActorBindings(blueprintID, actorID, hasPlayer, partnerID)
    local bp = Opera.GetBlueprint and Opera.GetBlueprint(blueprintID)
        or (Opera.Blueprints and Opera.Blueprints.Get and Opera.Blueprints.Get(blueprintID))
        or nil
    if type(bp) ~= "table" or type(bp.actors) ~= "table" then
        if hasPlayer then
            return { actor_1 = "__local_player__", actor_2 = tostring(actorID) }
        end
        return {
            actor_1 = tostring(actorID),
            actor_2 = partnerID and tostring(partnerID) or nil,
        }
    end
    local bindings = {}
    if hasPlayer then
        if bp.actors.actor_1 and slotAllowsKind(bp.actors.actor_1, "local_player") then
            bindings.actor_1 = "__local_player__"
            if bp.actors.actor_2 and slotAllowsKind(bp.actors.actor_2, "nearby_live_npc") then
                bindings.actor_2 = tostring(actorID)
            end
            return bindings
        end
        local assignedPlayer = false
        local assignedNPC = false
        for slotID, def in pairs(bp.actors) do
            if not assignedPlayer and slotAllowsKind(def, "local_player") then
                bindings[slotID] = "__local_player__"
                assignedPlayer = true
            elseif not assignedNPC and slotAllowsKind(def, "nearby_live_npc") then
                bindings[slotID] = tostring(actorID)
                assignedNPC = true
            end
        end
        return bindings
    end
    if bp.actors.actor_1 and slotAllowsKind(bp.actors.actor_1, "nearby_live_npc") then
        bindings.actor_1 = tostring(actorID)
    end
    if partnerID and bp.actors.actor_2 and slotAllowsKind(bp.actors.actor_2, "nearby_live_npc") then
        bindings.actor_2 = tostring(partnerID)
    end
    return bindings
end

local function resolveChannel(ctx)
    local Channel = getChannel()
    if not Channel or type(Channel.Resolve) ~= "function" then
        return nil
    end
    if type(ctx) == "table" then
        if ctx.channel then return Channel.Resolve(ctx.channel) end
        if ctx.channelMedium then return Channel.Resolve(ctx.channelMedium) end
        local view = ctx.view
        local spec = view and view.spec or nil
        if spec and (spec.channel or spec.medium or spec.mode) then
            return Channel.Resolve(spec)
        end
    end
    return Channel.Resolve("in_person")
end
I.resolveChannel = resolveChannel

function I.hasPhysicalContact(ctx)
    local Channel = getChannel()
    if Channel and type(Channel.HasCapability) == "function" then
        return Channel.HasCapability(resolveChannel(ctx), "physicalContact") == true
    end
    local medium = type(ctx) == "table" and string.lower(tostring(ctx.channelMedium or "in_person")) or "in_person"
    return medium ~= "radio" and medium ~= "walkie"
end

local function resolveCanonicalPlayerKey(player, ctx)
    if type(ctx) == "table" and type(ctx.playerKey) == "string" and ctx.playerKey ~= "" then
        return ctx.playerKey
    end
    if player and PNC and PNC.PlayerCharacters
        and type(PNC.PlayerCharacters.GetEntityKey) == "function"
    then
        local key = PNC.PlayerCharacters.GetEntityKey(player)
        if type(key) == "string" and key ~= "" then return key end
    end
    if player and PNC and PNC.Relationships
        and type(PNC.Relationships.ResolvePlayerTargetKey) == "function"
    then
        local key = PNC.Relationships.ResolvePlayerTargetKey(player)
        if type(key) == "string" and key ~= "" then return key end
    end
    if player and PNC and PNC.EntityRef
        and type(PNC.EntityRef.ForPlayerIdentity) == "function"
    then
        local account = (player.getUsername and player:getUsername()) or "local"
        local uuid = (player.getOnlineID and tostring(player:getOnlineID())) or "0"
        local key = PNC.EntityRef.ForPlayerIdentity(account, uuid)
        if type(key) == "string" and key ~= "" then return key end
    end
    return "player"
end

function I.resolveRelationship(actorID, cue, ctx, player)
    local out = {}
    local cueCtx = type(cue) == "table" and type(cue.choreographyContext) == "table"
        and cue.choreographyContext or nil
    if cueCtx then
        if type(cueCtx.relationship) == "table" then
            out.approval = tonumber(cueCtx.relationship.approval) or tonumber(cueCtx.relationship.affinity)
            out.state = cueCtx.relationship.state
            out.bond = cueCtx.relationship.bond
        end
        if tonumber(cueCtx.affinity) ~= nil then out.approval = tonumber(cueCtx.affinity) end
        if type(cueCtx.bond) == "table" then out.bond = cueCtx.bond end
    end
    if type(ctx) == "table" then
        if type(ctx.relationship) == "table" then
            out.approval = out.approval or tonumber(ctx.relationship.approval) or tonumber(ctx.relationship.affinity)
            out.state = out.state or ctx.relationship.state
            out.bond = out.bond or ctx.relationship.bond
        end
        if tonumber(ctx.affinity) ~= nil and out.approval == nil then out.approval = tonumber(ctx.affinity) end
        if type(ctx.bond) == "table" and out.bond == nil then out.bond = ctx.bond end
    end
    -- 2. Active conversation view context
    local view = (type(ctx) == "table" and ctx.view)
        or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.instance)
        or nil
    local viewCtx = view and view.spec and view.spec.context or nil
    if type(viewCtx) == "table" then
        local actorCtx = viewCtx.actorConversationContext
        local actorRel = actorCtx and actorCtx.relationship or viewCtx.relationship
        if type(actorRel) == "table" then
            if out.approval == nil then
                out.approval = tonumber(actorRel.approval) or tonumber(actorRel.affinity)
            end
            out.state = out.state or actorRel.state
            out.bond = out.bond or actorRel.bond
        end
        if actorCtx and type(actorCtx.bond) == "table" and out.bond == nil then
            out.bond = actorCtx.bond
        end
    end
    -- 3. Client network snapshot cache (Dedicated MP)
    local snapshots = PNC and PNC.Network and PNC.Network.ClientState
        and PNC.Network.ClientState.snapshots or nil
    local snap = snapshots and snapshots[tostring(actorID)] or nil
    local snapRel = snap and (snap.relationship or (snap.relationships and snap.relationships.player)) or nil
    if type(snapRel) == "table" then
        if out.approval == nil then
            out.approval = tonumber(snapRel.approval) or tonumber(snapRel.affinity)
        end
        out.state = out.state or snapRel.state
        out.bond = out.bond or snapRel.bond
    end
    if snap and type(snap.bond) == "table" and out.bond == nil then
        out.bond = snap.bond
    end
    -- 4. SP / host authoritative Relationships using canonical player UUID key
    local rel = PNC and PNC.Relationships or nil
    local playerKey = resolveCanonicalPlayerKey(player, ctx)
    if rel then
        if out.approval == nil and type(rel.GetApproval) == "function" then
            local val = rel.GetApproval(actorID, playerKey)
            if tonumber(val) == nil and playerKey ~= "player" then
                val = rel.GetApproval(actorID, "player")
            end
            if tonumber(val) ~= nil then out.approval = tonumber(val) end
        end
        local getBondFn = (PNC.RelationshipTypes ~= nil and type(rel.GetDurableBond) == "function" and rel.GetDurableBond)
            or (type(rel.GetBond) == "function" and rel.GetBond) or nil
        if out.bond == nil and getBondFn then
            local b = getBondFn(actorID, playerKey)
            if type(b) ~= "table" and playerKey ~= "player" then
                b = getBondFn(actorID, "player")
            end
            if type(b) == "table" then out.bond = b end
        end
        if type(rel.GetRecord) == "function" then
            local recRel = rel.GetRecord(actorID, playerKey)
                or (playerKey ~= "player" and rel.GetRecord(actorID, "player") or nil)
            if type(recRel) == "table" then
                if out.approval == nil and tonumber(recRel.approval) ~= nil then
                    out.approval = tonumber(recRel.approval)
                end
                out.state = out.state or recRel.state
                out.bond = out.bond or recRel.bond
            end
        end
    end
    local reg = PNC and PNC.Registry or nil
    local rec = reg and type(reg.Get) == "function" and reg.Get(actorID) or nil
    local rels = rec and (rec.relationships or (rec.social and rec.social.relationships)) or nil
    local scores = type(rels) == "table" and (rels[playerKey] or rels.player) or nil
    if type(scores) == "table" then
        if out.approval == nil and tonumber(scores.approval) ~= nil then
            out.approval = tonumber(scores.approval)
        end
        out.state = out.state or scores.state
        out.bond = out.bond or scores.bond
    end
    return out, playerKey
end

local function isWithinDistance(player, body)
    if not player or not body then return true end
    if not player.getX or not player.getY or not body.getX or not body.getY then
        return true
    end
    local dx = (tonumber(player:getX()) or 0) - (tonumber(body:getX()) or 0)
    local dy = (tonumber(player:getY()) or 0) - (tonumber(body:getY()) or 0)
    local maxD = Bridge.MAX_INTERACTION_TILES
    return (dx * dx + dy * dy) <= (maxD * maxD)
end

function I.isActorSafeForContact(actorID, body, player)
    if not player then return false, "player_missing" end
    if player.isDead and player:isDead() == true then
        return false, "player_dead"
    end
    if player.getVehicle and player:getVehicle() ~= nil then
        return false, "player_in_vehicle"
    end
    if player.isAttacking and player:isAttacking() == true then
        return false, "player_in_combat"
    end
    if body then
        if body.isDead and body:isDead() == true then
            return false, "npc_dead"
        end
        if not isWithinDistance(player, body) then
            return false, "out_of_range"
        end
    end
    local reg = PNC and PNC.Registry or nil
    local rec = reg and type(reg.Get) == "function" and reg.Get(actorID) or nil
    if rec then
        if rec.alive == false then return false, "npc_dead" end
        local lbc = PNC and PNC.LiveBodyControl or nil
        if lbc then
            if type(lbc.IsPresentationCombatActive) == "function"
                and lbc.IsPresentationCombatActive(rec)
            then
                return false, "npc_in_combat"
            end
            if type(lbc.IsSleeping) == "function" and lbc.IsSleeping(rec) then
                return false, "npc_sleeping"
            end
        end
    end
    return true, nil
end

function I.hideConversationView(actorID, ctx)
    local hidden = {}
    local view = (type(ctx) == "table" and ctx.view)
        or (PsychopatzCore and PsychopatzCore.Conversation and PsychopatzCore.Conversation.instance)
        or nil
    if view and type(view.setVisible) == "function" then
        local visible = type(view.isVisible) ~= "function" or view:isVisible() == true
        if visible then
            view:setVisible(false)
            hidden.view = view
        end
    end
    -- Also hide active InlineChat panel (headless InlineChat hosts do not have view:setVisible).
    local inline = PNC and PNC.Conversation and PNC.Conversation.InlineChat or nil
    local inlinePart = inline and inline.State and inline.State.part or nil
    if inlinePart and type(inlinePart.setVisible) == "function" then
        local inlineVis = type(inlinePart.isVisible) ~= "function" or inlinePart:isVisible() == true
        if inlineVis then
            inlinePart:setVisible(false)
            inline.State._choreographyHidden = true
            hidden.inlinePart = inlinePart
            hidden.inlineState = inline.State
        end
    end
    if not hidden.view and not hidden.inlinePart then return nil end
    return hidden
end

local function isDangerGuardActive()
    local guard = PsychopatzCore and PsychopatzCore.UI
        and PsychopatzCore.UI.DangerGuard or nil
    if guard and type(guard.GetActiveAlert) == "function" then
        return guard.GetActiveAlert() ~= nil
    end
    return false
end
I.isDangerGuardActive = isDangerGuardActive

local DANGER_REASON_PATTERNS = {
    "danger",
    "threat",
    "combat",
    "damage",
    "bite",
    "bitten",
    "dead",
    "death",
    "vehicle",
    "incapacitated",
    "stagger",
    "hit_reaction",
    "aiming",
    "attacking",
    "falldown",
    "onground",
    "flee",
    "interrupted",
}

local SAFE_TERMINAL_REASONS = {
    [""] = true,
    completed = true,
    restored = true,
    user_stop = true,
    player_voluntary_cancel = true,
    session_replaced = true,
}
I.SAFE_TERMINAL_REASONS = SAFE_TERMINAL_REASONS

function I.isDangerOrCombatAbort(snapshot)
    if type(snapshot) ~= "table" then return false end
    local phase = string.lower(tostring(snapshot.phase or ""))
    local reason = string.lower(tostring(
        snapshot.stopReason or snapshot.lastReason or snapshot.lastError or ""
    ))
    if phase == "completed" then
        return false
    end
    if SAFE_TERMINAL_REASONS[reason] == true then
        return false
    end
    for i = 1, #DANGER_REASON_PATTERNS do
        if string.find(reason, DANGER_REASON_PATTERNS[i], 1, true) ~= nil then
            return true
        end
    end
    if phase == "aborted" then
        return true
    end
    return false
end

local function closeConversationViewOnDanger(handoff, reason)
    if type(handoff) ~= "table" then return false end
    local closedAny = false
    if handoff.inlineState then
        handoff.inlineState._choreographyHidden = nil
        local inline = PNC and PNC.Conversation and PNC.Conversation.InlineChat or nil
        if inline and type(inline.Close) == "function" then
            inline.Close("danger")
            closedAny = true
        elseif handoff.inlinePart and type(handoff.inlinePart.setVisible) == "function" then
            handoff.inlinePart:setVisible(false)
            closedAny = true
        end
    end
    local view = handoff.view
    if not view then return closedAny end
    local opts = {
        suppressResume = true,
        immediate = true,
        dangerReason = tostring(reason or "danger"),
    }
    if type(view.closeImmediate) == "function" then
        view:closeImmediate("danger", opts)
        return true
    end
    if type(view.close) == "function" then
        view:close(opts)
        return true
    end
    if type(view.setVisible) == "function" then
        view:setVisible(false)
    end
    return true
end
I.closeConversationViewOnDanger = closeConversationViewOnDanger

function I.restoreConversationView(handoff)
    if type(handoff) ~= "table" then return false end
    if isDangerGuardActive() then
        closeConversationViewOnDanger(handoff, "danger_guard_active")
        return false
    end
    local restored = false
    if handoff.inlineState then
        handoff.inlineState._choreographyHidden = nil
        if handoff.inlinePart and handoff.inlineState.part == handoff.inlinePart
            and type(handoff.inlinePart.setVisible) == "function"
        then
            handoff.inlinePart:setVisible(true)
            restored = true
        end
    end
    local view = handoff.view
    if view and type(view.setVisible) == "function" then
        view:setVisible(true)
        restored = true
    end
    return restored
end

return Bridge
