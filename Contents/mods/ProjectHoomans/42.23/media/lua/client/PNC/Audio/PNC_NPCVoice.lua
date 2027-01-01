--[[
    PNC client-only NPC voice adapter over PsychopatzCore.Voice.
    Preserves the PNC.NPCVoice API contract while delegating deterministic
    profiles, parameterized FMOD playback, priority arbitration, and live-body
    registration to PsychopatzCore.
]]

require "PsychopatzCore/Voice/PsychopatzVoiceProfile"
require "PsychopatzCore/Voice/PsychopatzVoiceCatalog"
require "PsychopatzCore/Voice/PsychopatzVoicePlayback"
pcall(require, "PsychopatzCore/Performance/PsychopatzPerformancePipeline")

PNC = PNC or {}
PNC.NPCVoice = PNC.NPCVoice or {}

local Voice = PNC.NPCVoice
local CoreVoice = PsychopatzCore and PsychopatzCore.Voice or {}
local CoreProfile = CoreVoice.Profile
local CorePlayback = CoreVoice.Playback

Voice.MODE_LOCAL = CorePlayback and CorePlayback.MODE_LOCAL or "local"
Voice.MODE_WORLD = CorePlayback and CorePlayback.MODE_WORLD or "world"
Voice.MODE_UI = CorePlayback and CorePlayback.MODE_UI or "ui"
Voice.DEFAULT_SOUND = CoreProfile and CoreProfile.DEFAULT_SOUND or "ShoutHey"
Voice.DEFAULT_WORLD_RADIUS = CorePlayback and CorePlayback.DEFAULT_WORLD_RADIUS or 18
Voice.DEFAULT_WORLD_VOLUME = CorePlayback and CorePlayback.DEFAULT_WORLD_VOLUME or 18
Voice.DEFAULT_STRESS_HUMANS = false

Voice.FEMALE_PITCH_MIN = CoreProfile and CoreProfile.FEMALE_PITCH_MIN or -8
Voice.FEMALE_PITCH_MAX = CoreProfile and CoreProfile.FEMALE_PITCH_MAX or 18
Voice.MALE_PITCH_MIN = CoreProfile and CoreProfile.MALE_PITCH_MIN or -18
Voice.MALE_PITCH_MAX = CoreProfile and CoreProfile.MALE_PITCH_MAX or 8

local function isServerRuntime()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if not role then
        local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
        if ok and type(mod) == "table" then role = mod end
    end
    return role and type(role.HasLocalClient) == "function"
        and not role.HasLocalClient() or false
end

function Voice.GetProfile(snapshot, body)
    if isServerRuntime() or (not body and not snapshot) then return nil end
    return CoreProfile and CoreProfile.GetForActor(snapshot, body) or nil
end

function Voice.Bind(snapshot, body)
    return Voice.GetProfile(snapshot, body)
end

function Voice.GetAlias(body, sound, snapshot)
    local profile = Voice.GetProfile(snapshot, body)
    if not profile then return nil end
    return CoreProfile and CoreProfile.ResolveAlias(profile, sound) or nil
end

function Voice.PlayLocal(body, sound, options)
    if not CorePlayback then return 0, nil end
    local handle, profile = CorePlayback.PlayLocal(body, sound, options)
    return handle, profile
end

function Voice.PlayPreview(body, sound, profile)
    if not CorePlayback then return 0, nil end
    local handle, resolved = CorePlayback.PlayPreview(body, sound, profile)
    return handle, resolved
end

function Voice.PlayWorld(body, sound, options)
    if not CorePlayback then return 0, nil end
    local handle, profile = CorePlayback.PlayWorld(body, sound, options)
    return handle, profile
end

function Voice.PlayWorldAt(snapshot, sound, options)
    if not CorePlayback then return 0, nil end
    local handle, profile = CorePlayback.PlayWorldAt(snapshot, sound, options)
    return handle, profile
end

function Voice.PlayPortrait(actorOrProfile, sound, options)
    if not CorePlayback then return 0, nil end
    local handle, profile = CorePlayback.PlayPortrait(actorOrProfile, sound, options)
    return handle, profile
end

function Voice.Play(body, sound, mode, options)
    if not CorePlayback then return 0, nil end
    local handle, profile = CorePlayback.Play(body, sound, mode, options)
    return handle, profile
end

function Voice.InterruptForDeath(snapshot, body, cause, options)
    local facial = PsychopatzCore and PsychopatzCore.Performance
        and PsychopatzCore.Performance.Facial or nil
    if body and facial and type(facial.ClearBody) == "function" then
        pcall(facial.ClearBody, body)
    end
    if not CorePlayback then return 0, nil end
    local handle, profile = CorePlayback.InterruptForDeath(snapshot, body, cause, options)
    return handle, profile
end

function Voice.Stop(body)
    return CorePlayback and CorePlayback.Stop(body) or false
end

function Voice.Reset()
    if CoreProfile and CoreProfile.Reset then CoreProfile.Reset() end
    if CorePlayback and CorePlayback.Reset then CorePlayback.Reset() end
end

-- Register ProjectHoomans live-body sink with Core's Performance Pipeline so
-- in-person PH conversations spatialize audio onto the live 3D body and run
-- safe body gestures / paired Puppet Opera through ONE single path (SP + MP).
local MAX_SEEN_EVENT_IDS = 64
local SEEN_EVENT_IDS = {}

local function markSeenEvent(eventID)
    local key = tostring(eventID or "")
    if key == "" then return true end
    if SEEN_EVENT_IDS[key] ~= nil then return false end
    local now = PNC and PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
    SEEN_EVENT_IDS[key] = now
    local count = 0
    local oldestKey
    local oldestAt
    for k, at in pairs(SEEN_EVENT_IDS) do
        count = count + 1
        if oldestAt == nil or (tonumber(at) or 0) < oldestAt then
            oldestKey = k
            oldestAt = tonumber(at) or 0
        end
    end
    if count > MAX_SEEN_EVENT_IDS and oldestKey then
        SEEN_EVENT_IDS[oldestKey] = nil
    end
    return true
end

function Voice.ResetSeenEvents()
    SEEN_EVENT_IDS = {}
end

local Pipeline = PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Pipeline or nil
if Pipeline and type(Pipeline.RegisterBodySink) == "function" then
    Pipeline.RegisterBodySink("ProjectHoomans", {
        priority = 100,
        supportsRemoteCommand = true,
        resolveBody = function(actorID)
            local sync = PNC and PNC.ClientPresenceSync or nil
            if sync and sync.BodyByID then
                local b = sync.BodyByID[tostring(actorID)]
                if b and b ~= false then return b end
            end
            local reg = PNC and PNC.Registry or nil
            if reg and type(reg.GetLiveZombie) == "function" then
                return reg.GetLiveZombie(actorID)
            end
            return nil
        end,
        performBody = function(actorID, body, cue, ctx)
            if type(cue) ~= "table" then return false end
            local animID = cue.bodyAnim or cue.anim
            if not animID or animID == "" then return false end
            local Pres = PNC and PNC.PresentationAnimations or nil
            if not Pres or type(Pres.Get) ~= "function" then return false end
            local def = Pres.Get(animID)
            if not def then return false end

            local eventID = type(ctx) == "table" and tostring(ctx.eventID or "") or ""
            if eventID ~= "" and not markSeenEvent(eventID) then
                return false
            end

            -- Dedicated MP client-only: forward to authoritative server command handler.
            local core = PNC and PNC.Core or nil
            if core and type(core.IsClientOnly) == "function" and core.IsClientOnly() then
                local const = PNC and PNC.Const or nil
                local transport = (PsychopatzCore and PsychopatzCore.Transport)
                    or require "PsychopatzCore/Runtime/PC_Transport"
                if not const or not transport or not transport.CanSendToAuthority(const.MODULE, const.CMD_NPC_PRESENTATION_ANIMATION) then
                    return false
                end
                transport.SendToAuthority(
                    const.MODULE,
                    const.CMD_NPC_PRESENTATION_ANIMATION,
                    {
                        id = tostring(actorID),
                        animationID = def.id,
                        eventID = eventID,
                        token = type(ctx) == "table" and ctx.conversationToken or nil,
                    },
                    nil,
                    { omitPlayer = true }
                )
                return true
            end

            if not body or type(Pres.Request) ~= "function" then return false end
            local reg = PNC and PNC.Registry or nil
            local record = reg and type(reg.Get) == "function" and reg.Get(actorID) or nil
            if not record then return false end
            -- Overhead world banter only animates idle, standing, non-combat, non-moving NPCs.
            if type(ctx) == "table" and ctx.overheadOnly == true then
                if body.isDead and body:isDead() == true then return false end
                if body.isMoving and body:isMoving() == true then return false end
                local lbc = PNC and PNC.LiveBodyControl or nil
                if lbc then
                    if type(lbc.IsPresentationCombatActive) == "function"
                        and lbc.IsPresentationCombatActive(record)
                    then
                        return false
                    end
                    if type(lbc.IsSeated) == "function" and lbc.IsSeated(record) then return false end
                    if type(lbc.IsSleeping) == "function" and lbc.IsSleeping(record) then return false end
                end
                local runtime = type(record.runtime) == "table" and record.runtime or nil
                if runtime and runtime.moveIntent and runtime.moveIntent.kind == "move" then
                    return false
                end
            end
            local ok, res = pcall(Pres.Request, record, body, def.id, {
                eventID = eventID ~= "" and eventID or nil,
                reason = (type(ctx) == "table" and ctx.overheadOnly == true)
                    and "overhead_world_banter" or "conversation_delivery",
                durationMs = cue.durationMs or def.durationMs or 2200,
            })
            return ok and res == true
        end,
        performChoreography = function(actorID, body, cue, ctx)
            local bridge = PNC and PNC.Choreography and PNC.Choreography.ConversationBridge or nil
            if not bridge then
                local okReq, loaded = pcall(require, "PNC/Choreography/PNC_Choreography_ConversationBridge")
                if okReq and type(loaded) == "table" then bridge = loaded end
            end
            if bridge and type(bridge.Perform) == "function" then
                local handled = bridge.Perform(actorID, body, cue, ctx)
                return handled == true
            end
            return false
        end,
    })
end

local CoreFacial = PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Facial or nil
if CoreFacial then
    if type(CoreFacial.RegisterManagedBodyGuard) == "function" then
        CoreFacial.RegisterManagedBodyGuard("ProjectHoomans", function(body)
            return PNC and PNC.Core and type(PNC.Core.IsManagedNPCBody) == "function"
                and PNC.Core.IsManagedNPCBody(body) == true
        end)
    end
    if type(CoreFacial.RegisterWorldBodyProvider) == "function" then
        CoreFacial.RegisterWorldBodyProvider("ProjectHoomans", function(outBuffer, count)
            local sync = PNC and PNC.ClientPresenceSync or nil
            local bodies = sync and sync.BodyByID or nil
            if type(bodies) ~= "table" then return count end
            for _, body in pairs(bodies) do
                if body and body ~= false then
                    count = count + 1
                    outBuffer[count] = body
                end
            end
            return count
        end)
    end
    if type(CoreFacial.RegisterSceneActivity) == "function" then
        CoreFacial.RegisterSceneActivity("survival.eat.inventory", "eat")
        CoreFacial.RegisterSceneActivity("survival.drink.*", "drink")
        CoreFacial.RegisterSceneActivity("facility.sleep.*", "sleep")
    end
end

return Voice
