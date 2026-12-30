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
Bridge.Internal = Bridge.Internal or {}

local TriggerRegistry = Opera.TriggerRegistry

Bridge.MAX_INTERACTION_TILES = 4.5
Bridge.HANDOFF_MAX_MS = 15000
Bridge.RETRIGGER_DEBOUNCE_MS = 1000
Bridge.NOTIFY_COOLDOWN_MS = 2500
Bridge.ActiveHandoff = Bridge.ActiveHandoff or nil
Bridge._lastFinishedAt = Bridge._lastFinishedAt or 0
Bridge._lastNotifyByKey = Bridge._lastNotifyByKey or {}

require "PNC/Choreography/PNC_Choreography_ConversationBridge_Context"
local I = Bridge.Internal

function Bridge.Perform(actorID, body, cue, ctx)
    actorID = tostring(actorID or "")
    if actorID == "" or type(cue) ~= "table" then
        return false, "invalid_args"
    end
    local eventName = tostring(cue.choreographyEvent or "")
    if eventName == "" then
        return false, "choreography_event_missing"
    end
    if not I.hasPhysicalContact(ctx) then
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

    local curNow = I.nowMs()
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
    local player = hasPlayer and I.resolveLocalPlayer(ctx) or nil
    if hasPlayer then
        local safe, reason = I.isActorSafeForContact(actorID, body, player)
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

    local relObj, playerKey = I.resolveRelationship(actorID, cue, ctx, player)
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
            channel = I.resolveChannel(ctx),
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

    local actorBindings = I.buildActorBindings(pickedBlueprintId, actorID, hasPlayer, cueCtx.partnerID)
    local hidden = I.hideConversationView(actorID, ctx)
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
        I.restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
        Bridge.NotifyFailure("watchguard_error", {
            actorID = actorID,
            player = player,
            view = hidden and hidden.view or nil,
            now = I.nowMs(),
        })
        return false, "watchguard_error"
    end
    if accepted ~= true then
        I.restoreConversationView(Bridge.ActiveHandoff)
        Bridge.ActiveHandoff = nil
        Bridge.NotifyFailure(startResult or "choreography_start_rejected", {
            actorID = actorID,
            player = player,
            view = hidden and hidden.view or nil,
            now = I.nowMs(),
        })
        return false, startResult or "choreography_start_rejected"
    end
    return true, pickedBlueprintId
end

function Bridge.CheckHandoffTimeout(now)
    local handoff = Bridge.ActiveHandoff
    if not handoff then return false end
    local cur = tonumber(now) or I.nowMs()
    local startedAt = tonumber(handoff.startedAt) or 0
    if startedAt > 0 and cur > 0 and (cur - startedAt) >= Bridge.HANDOFF_MAX_MS then
        Bridge.ActiveHandoff = nil
        I.restoreConversationView(handoff)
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
    I.closeConversationViewOnDanger(handoff, reason or "danger")
    Bridge.NotifyFailure(reason or "danger_interrupt", {
        actorID = handoff.actorID,
        player = handoff.player,
        now = I.nowMs(),
    })
    return true
end

function Bridge.OnSessionFinished(snapshot)
    local handoff = Bridge.ActiveHandoff
    if not handoff then return false end
    Bridge.ActiveHandoff = nil
    local finishedAt = I.nowMs()
    Bridge._lastFinishedAt = finishedAt
    Bridge._lastFinishedActorID = handoff.actorID
    local reason = type(snapshot) == "table"
        and (snapshot.stopReason or snapshot.lastReason or snapshot.lastError)
        or nil
    if I.isDangerOrCombatAbort(snapshot) or I.isDangerGuardActive() then
        I.closeConversationViewOnDanger(handoff, reason or "danger_abort")
        Bridge.NotifyFailure(reason or "danger_abort", {
            actorID = handoff.actorID,
            player = handoff.player,
            now = finishedAt,
        })
        return true
    end
    I.restoreConversationView(handoff)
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
    elseif phase == "aborted" and reason
        and I.SAFE_TERMINAL_REASONS[string.lower(tostring(reason))] ~= true
    then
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
        I.restoreConversationView(Bridge.ActiveHandoff)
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
    if not I.hasPhysicalContact(performCtx) then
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
