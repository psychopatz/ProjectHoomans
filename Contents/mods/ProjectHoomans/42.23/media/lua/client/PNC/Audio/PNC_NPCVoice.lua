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
-- safe body gestures instead of duplicating portrait audio.
local Pipeline = PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Pipeline or nil
if Pipeline and type(Pipeline.RegisterBodySink) == "function" then
    Pipeline.RegisterBodySink("ProjectHoomans", {
        priority = 100,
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
        performBody = function(actorID, body, cue)
            if not body or type(cue) ~= "table" then return false end
            local animID = cue.bodyAnim or cue.anim
            if not animID or animID == "" then return false end
            local Pres = PNC and PNC.PresentationAnimations or nil
            if Pres and type(Pres.Request) == "function" then
                local reg = PNC and PNC.Registry or nil
                local record = reg and type(reg.Get) == "function" and reg.Get(actorID) or nil
                if not record then
                    record = {
                        id = actorID,
                        presenceState = PNC and PNC.Const and PNC.Const.PRESENCE_LIVE or "live",
                        alive = true,
                        zombie = body,
                    }
                end
                local ok, res = pcall(Pres.Request, record, body, animID, {
                    reason = "core_performance_pipeline",
                    durationMs = cue.durationMs or 2200,
                })
                if ok and res == true then return true end
            end
            return false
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

return Voice
