-- Single-authority client bridge connecting live in-person conversations
-- (PsychopatzCore.Performance.Pipeline & Dialogue social choices) to
-- ProjectHoomans Puppet Opera paired choreography sessions.
--
-- Radio / remote channels are strictly rejected via Channel "physicalContact".
-- When a paired session starts from an open in-person conversation window,
-- the window is temporarily hidden so the player can watch the 2-actor act
-- unobstructed, then cleanly restored when the session finishes or aborts.

require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
require "PNC/Core/Choreography/PNC_Choreography_TriggerRegistry"
require "PNC/Definitions/Social/SocialAffectionInteractions"

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Bridge = Opera.ConversationBridge or {}
Opera.ConversationBridge = Bridge

local Channel = PsychopatzCore and PsychopatzCore.Conversation
    and PsychopatzCore.Conversation.Channel or nil
local TriggerRegistry = Opera.TriggerRegistry

Bridge.MAX_INTERACTION_TILES = 4.5
Bridge.HANDOFF_MAX_MS = 15000
Bridge.RETRIGGER_DEBOUNCE_MS = 1000
Bridge.NOTIFY_COOLDOWN_MS = 2500
Bridge.ActiveHandoff = Bridge.ActiveHandoff or nil
Bridge._lastFinishedAt = Bridge._lastFinishedAt or 0
Bridge._lastNotifyByKey = Bridge._lastNotifyByKey or {}

local resolveLocalPlayer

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

local function nowMs()
    local core = PNC and PNC.Core or nil
    if core and type(core.Now) == "function" then
        return tonumber(core.Now()) or 0
    end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    return 0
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

local function buildActorBindings(blueprintID, actorID, hasPlayer, partnerID)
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

local function hasPhysicalContact(ctx)
    if Channel and type(Channel.HasCapability) == "function" then
        return Channel.HasCapability(resolveChannel(ctx), "physicalContact") == true
    end
    local medium = type(ctx) == "table" and string.lower(tostring(ctx.channelMedium or "in_person")) or "in_person"
    return medium ~= "radio" and medium ~= "walkie"
end

resolveLocalPlayer = function(ctx)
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

local function resolveRelationship(actorID, cue, ctx, player)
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

local function resolveAffinity(actorID, cue, ctx)
    local rel = resolveRelationship(actorID, cue, ctx, resolveLocalPlayer(ctx))
    return rel and rel.approval or nil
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

local function isActorSafeForContact(actorID, body, player)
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

local function hideConversationView(actorID, ctx)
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

local function isDangerOrCombatAbort(snapshot)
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

local function restoreConversationView(handoff)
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

function Bridge.Perform(actorID, body, cue, ctx)
    actorID = tostring(actorID or "")
    if actorID == "" or type(cue) ~= "table" then
        return false, "invalid_args"
    end
    local eventName = tostring(cue.choreographyEvent or "")
    if eventName == "" then
        return false, "choreography_event_missing"
    end
    if not hasPhysicalContact(ctx) then
        return false, "no_physical_contact"
    end
    if not TriggerRegistry or type(TriggerRegistry.PickBest) ~= "function" then
        return false, "trigger_registry_unavailable"
    end
    local client = Opera.Client
    local startFn = (type(ctx) == "table" and type(ctx.startChoreography) == "function")
        and ctx.startChoreography
        or (client and type(client.Start) == "function" and client.Start or nil)
    if not startFn then
        return false, "choreography_client_unavailable"
    end

    local curNow = nowMs()
    if Bridge.ActiveHandoff ~= nil then
        Bridge.NotifyFailure("scene_already_active", {
            actorID = actorID,
            view = type(ctx) == "table" and ctx.view or nil,
            now = curNow,
        })
        return false, "scene_already_active"
    end
    if not (type(ctx) == "table" and ctx.bypassDebounce == true)
        and curNow > 0
        and Bridge._lastFinishedAt > 0
        and Bridge._lastFinishedActorID == actorID
        and (curNow - Bridge._lastFinishedAt) < Bridge.RETRIGGER_DEBOUNCE_MS
    then
        Bridge.NotifyFailure("scene_debounce", {
            actorID = actorID,
            view = type(ctx) == "table" and ctx.view or nil,
            now = curNow,
        })
        return false, "scene_debounce"
    end

    local cueCtx = type(cue.choreographyContext) == "table" and cue.choreographyContext or {}
    local hasPlayer = cueCtx.hasPlayer ~= false
    local player = hasPlayer and resolveLocalPlayer(ctx) or nil
    if hasPlayer then
        local safe, reason = isActorSafeForContact(actorID, body, player)
        if not safe then
            Bridge.NotifyFailure(reason, {
                actorID = actorID,
                player = player,
                view = type(ctx) == "table" and ctx.view or nil,
                now = curNow,
            })
            return false, reason
        end
    end

    local relObj, playerKey = resolveRelationship(actorID, cue, ctx, player)
    local affinity = relObj and relObj.approval or nil
    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialCadence or nil
    local socialDef = interactions and interactions.GetByChoreographyEvent(eventName) or nil
    local pickedBlueprintId = nil
    local allowLongVariant = true

    if socialDef then
        local evalCtx = {
            channel = resolveChannel(ctx),
            bondClass = (relObj.bond and relObj.bond.class) or cueCtx.bondClass,
            bondKind = (relObj.bond and relObj.bond.kind) or cueCtx.bondKind,
            isEstranged = (relObj.bond and relObj.bond.estranged == true) or (cueCtx.isEstranged == true),
            distressed = cueCtx.distressed == true,
            inDanger = cueCtx.inDanger == true,
            outdoors = cueCtx.outdoors == true,
            indoors = cueCtx.indoors == true,
            approval = affinity,
        }
        local eval = interactions.Evaluate(socialDef, relObj, evalCtx)
        if not eval.allowed then
            if eval.redirectTo then
                local redirDef = interactions.Get(eval.redirectTo)
                if redirDef then
                    local redirEval = interactions.Evaluate(redirDef, relObj, evalCtx)
                    if redirEval.allowed then
                        socialDef = redirDef
                        eventName = redirDef.choreographyEvent or eventName
                        eval = redirEval
                    end
                end
            end
        end
        if not eval.allowed then
            return false, eval.reason or "social_interaction_rejected"
        end
        if cadence and type(cadence.Evaluate) == "function" and hasPlayer then
            local cad = cadence.Evaluate(playerKey, actorID, socialDef.category or "affection", evalCtx)
            if cad and cad.allowPhysical == false then
                return false, "cadence_" .. tostring(cad.stage or "blocked")
            end
            if cad and cad.allowLongVariant == false then
                allowLongVariant = false
            end
        end
        evalCtx.allowLongVariant = allowLongVariant
        local variant = interactions.PickVariant(socialDef, evalCtx)
        if type(variant) == "string" and variant ~= "" then
            local bpCheck = (Opera.GetBlueprint and Opera.GetBlueprint(variant))
                or (Opera.Blueprints and Opera.Blueprints.Get and Opera.Blueprints.Get(variant))
                or nil
            if type(bpCheck) == "table" then
                pickedBlueprintId = variant
            end
        end
    end

    if not pickedBlueprintId then
        local triggerContext = {
            hasPlayer = hasPlayer,
            affinity = socialDef and math.max(tonumber(affinity) or 0, 100) or affinity,
            sameFaction = cueCtx.sameFaction,
            actorKinds = hasPlayer and "local_player+nearby_live_npc" or "nearby_live_npc+nearby_live_npc",
        }
        local picked = TriggerRegistry.PickBest(eventName, triggerContext)
        if not picked or not picked.blueprintId then
            return false, "no_matching_blueprint"
        end
        pickedBlueprintId = picked.blueprintId
    end

    local actorBindings = buildActorBindings(pickedBlueprintId, actorID, hasPlayer, cueCtx.partnerID)
    local hidden = hideConversationView(actorID, ctx)
    Bridge.ActiveHandoff = {
        view = hidden and hidden.view or nil,
        inlinePart = hidden and hidden.inlinePart or nil,
        inlineState = hidden and hidden.inlineState or nil,
        actorID = actorID,
        player = player,
        eventName = eventName,
        blueprintId = pickedBlueprintId,
        startedAt = curNow,
    }

    local okCall, accepted, startResult = pcall(
        startFn, pickedBlueprintId, actorID, false, nil, actorBindings, true
    )
    if not okCall then
        print("[PNC][WATCHGUARD] choreography start error actor=" .. actorID
            .. " err=" .. tostring(accepted))
        restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
        Bridge.NotifyFailure("watchguard_error", {
            actorID = actorID,
            player = player,
            view = hidden and hidden.view or nil,
            now = nowMs(),
        })
        return false, "watchguard_error"
    end
    if accepted ~= true then
        restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
        Bridge.NotifyFailure(startResult or "choreography_start_rejected", {
            actorID = actorID,
            player = player,
            view = hidden and hidden.view or nil,
            now = nowMs(),
        })
        return false, startResult or "choreography_start_rejected"
    end
    return true, pickedBlueprintId
end

function Bridge.CheckHandoffTimeout(now)
    local handoff = Bridge.ActiveHandoff
    if not handoff then return false end
    local cur = tonumber(now) or nowMs()
    local startedAt = tonumber(handoff.startedAt) or 0
    if startedAt > 0 and cur > 0 and (cur - startedAt) >= Bridge.HANDOFF_MAX_MS then
        Bridge.ActiveHandoff = nil
        restoreConversationView(handoff)
        Bridge.NotifyFailure("phase_timeout", {
            actorID = handoff.actorID,
            player = handoff.player,
            view = handoff.view,
            now = cur,
        })
        return true
    end
    return false
end

function Bridge.CloseOnDanger(reason)
    local handoff = Bridge.ActiveHandoff
    if not handoff then return false end
    Bridge.ActiveHandoff = nil
    closeConversationViewOnDanger(handoff, reason or "danger")
    Bridge.NotifyFailure(reason or "danger_interrupt", {
        actorID = handoff.actorID,
        player = handoff.player,
        now = nowMs(),
    })
    return true
end

function Bridge.OnSessionFinished(snapshot)
    local handoff = Bridge.ActiveHandoff
    if not handoff then return false end
    Bridge.ActiveHandoff = nil
    local finishedAt = nowMs()
    Bridge._lastFinishedAt = finishedAt
    Bridge._lastFinishedActorID = handoff.actorID
    local reason = type(snapshot) == "table"
        and (snapshot.stopReason or snapshot.lastReason or snapshot.lastError)
        or nil
    if isDangerOrCombatAbort(snapshot) or isDangerGuardActive() then
        closeConversationViewOnDanger(handoff, reason or "danger_abort")
        Bridge.NotifyFailure(reason or "danger_abort", {
            actorID = handoff.actorID,
            player = handoff.player,
            now = finishedAt,
        })
        return true
    end
    restoreConversationView(handoff)
    local phase = type(snapshot) == "table" and string.lower(tostring(snapshot.phase or "")) or ""
    if phase == "completed" then
        local ev = string.lower(tostring(handoff.eventName or ""))
        local bp = string.lower(tostring(handoff.blueprintId or ""))
        local isKiss = ev == "social_kiss" or string.find(bp, "social.kiss", 1, true) ~= nil
        local isHug = ev == "social_hug" or string.find(bp, "social.hug", 1, true) ~= nil
        if isKiss or isHug then
            local feeling = isKiss and "flirty" or "happy"
            local view = handoff.view
            if view and view.portrait and type(view.portrait.setRestingMood) == "function" then
                pcall(view.portrait.setRestingMood, view.portrait, "positive")
            end
            local pipeline = PsychopatzCore and PsychopatzCore.Performance
                and PsychopatzCore.Performance.Pipeline or nil
            if pipeline and type(pipeline.HandleConversationMessage) == "function" then
                pcall(pipeline.HandleConversationMessage, {
                    speakerKind = "npc",
                    speakerId = handoff.actorID,
                    feeling = feeling,
                    feelingFamily = "positive",
                    feelingIntensity = isKiss and 0.85 or 0.75,
                    performance = {
                        feeling = feeling,
                        feelingIntensity = isKiss and 0.85 or 0.75,
                    },
                }, {
                    channelMedium = "in_person",
                    surfaceID = view and "conversation_ui" or "overhead_world",
                    view = view,
                    feeling = feeling,
                    feelingFamily = "positive",
                    feelingIntensity = isKiss and 0.85 or 0.75,
                })
            end
        end
    elseif phase == "aborted" and reason and SAFE_TERMINAL_REASONS[string.lower(tostring(reason))] ~= true then
        Bridge.NotifyFailure(reason, {
            actorID = handoff.actorID,
            player = handoff.player,
            view = handoff.view,
            now = finishedAt,
        })
    end
    return true
end

function Bridge.Reset()
    if Bridge.ActiveHandoff then
        restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
    end
    Bridge._lastFinishedAt = 0
    Bridge._lastFinishedActorID = nil
    Bridge._lastNotifyByKey = {}
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Bridge.Reset)
end

function Bridge.ExecuteStoryAction(eventName, actorID, targetKey, ctx, opts)
    local performCtx = {}
    if type(ctx) == "table" then
        for k, v in pairs(ctx) do performCtx[k] = v end
    end
    if type(opts) == "table" then
        if opts.session and opts.session.view and not performCtx.view then
            performCtx.view = opts.session.view
        end
        if opts.autonomous == true then
            performCtx.hasPlayer = false
        end
    end
    if not hasPhysicalContact(performCtx) then
        return false, "no_physical_contact"
    end
    local body = performCtx.body
    if not body then
        local reg = PNC and PNC.Registry or nil
        if reg and type(reg.GetLiveZombie) == "function" then
            body = reg.GetLiveZombie(actorID)
        end
    end
    return Bridge.Perform(actorID, body, {
        choreographyEvent = eventName,
        choreographyContext = {
            hasPlayer = performCtx.hasPlayer ~= false,
            partnerID = performCtx.partnerID,
            affinity = performCtx.affinity,
        },
    }, performCtx)
end

-- Register declarative DialogueStories actions ("social_hug", "social_kiss",
-- "social_kiss_forehead") via the unified SP/MP router so SP load order never
-- clobbers autonomous NPC<->NPC vs. Player<->NPC handlers.
local function registerStoryChoreographyActions()
    local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.DialogueStories or nil
    if not Stories or type(Stories.RegisterAction) ~= "function" then
        local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
        if okS and type(modS) == "table" then Stories = modS end
    end
    if not Stories or type(Stories.RegisterAction) ~= "function" then return end

    local function makeStoryActionHandler(eventName)
        return function(actorID, targetKey, ctx, opts)
            local isAutonomous = (type(opts) == "table" and opts.autonomous == true)
                or (type(targetKey) == "string" and string.sub(targetKey, 1, 4) == "npc:")
            local auton = Opera.SocialAutonomous
            if isAutonomous and auton and type(auton.RouteStorySocialAction) == "function" then
                return auton.RouteStorySocialAction(eventName, actorID, targetKey, ctx, opts)
            end
            return Bridge.ExecuteStoryAction(eventName, actorID, targetKey, ctx, opts)
        end
    end

    Stories.RegisterAction("social_hug", {
        owner = "ProjectHoomans",
        allowInAutonomous = true,
        handler = makeStoryActionHandler("social_hug"),
    })
    Stories.RegisterAction("social_kiss", {
        owner = "ProjectHoomans",
        allowInAutonomous = true,
        handler = makeStoryActionHandler("social_kiss"),
    })
    Stories.RegisterAction("social_kiss_forehead", {
        owner = "ProjectHoomans",
        allowInAutonomous = true,
        handler = makeStoryActionHandler("social_kiss_forehead"),
    })
end

registerStoryChoreographyActions()

return Bridge
