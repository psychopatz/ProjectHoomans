-- Sandbox chatter density tuning profiles and actor voice profile resolution.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Tuning = {}

local VOICE_CACHE_TTL_MS = 5000
local MAX_VOICE_CACHE = 64

local STYLE_CHATTINESS = {
    warm = 1.45,
    friendly = 1.38,
    supportive = 1.25,
    protective = 1.08,
    practical = 1.00,
    neutral = 1.00,
    tactical = 0.88,
    brave = 0.85,
    aggressive = 1.05,
    shaken = 1.28,
    guarded = 0.62,
    cold = 0.55,
    withdrawn = 0.42,
    hostile = 0.70,
}

local SANDBOX_TUNING_PROFILES = {
    [0] = {
        level = 0,
        name = "off",
        ambientEnabled = false,
        thresholdScale = 99.0,
        cooldownScale = 4.0,
        envCheckIntervalMs = 20000,
        floorGapMs = 2400,
        clientAmbientCadenceMs = 12000,
        clientCadenceScale = 2.5,
    },
    [1] = {
        level = 1,
        name = "quiet",
        ambientEnabled = true,
        thresholdScale = 1.25,
        cooldownScale = 1.65,
        envCheckIntervalMs = 14000,
        floorGapMs = 2100,
        clientAmbientCadenceMs = 6800,
        clientCadenceScale = 1.50,
    },
    [2] = {
        level = 2,
        name = "cinematic",
        ambientEnabled = true,
        thresholdScale = 1.00,
        cooldownScale = 1.00,
        envCheckIntervalMs = 10000,
        floorGapMs = 1650,
        clientAmbientCadenceMs = 4500,
        clientCadenceScale = 1.00,
    },
    [3] = {
        level = 3,
        name = "lively",
        ambientEnabled = true,
        thresholdScale = 0.72,
        cooldownScale = 0.50,
        envCheckIntervalMs = 5500,
        floorGapMs = 1200,
        clientAmbientCadenceMs = 2400,
        clientCadenceScale = 0.55,
    },
    [4] = {
        level = 4,
        name = "very_high",
        ambientEnabled = true,
        thresholdScale = 0.62,
        cooldownScale = 0.40,
        envCheckIntervalMs = 4500,
        floorGapMs = 1050,
        clientAmbientCadenceMs = 1800,
        clientCadenceScale = 0.40,
    },
}

local SANDBOX_STRING_ALIASES = {
    off = 0,
    silent = 0,
    none = 0,
    quiet = 1,
    low = 1,
    cinematic = 2,
    normal = 2,
    medium = 2,
    lively = 3,
    high = 3,
    very_high = 4,
    ["very high"] = 4,
}

function Tuning.attach(Director, deps)
    local nowMs = deps.nowMs
    local clamp = deps.clamp
    local lruPut = deps.lruPut
    local voiceCache, voiceOrder = {}, {}

    function Director.GetSandboxTuning()
        local raw = nil
        if type(SandboxVars) == "table" and type(SandboxVars.ProjectHoomans) == "table" then
            raw = SandboxVars.ProjectHoomans.ChatterDensity
        end
        local level = nil
        if raw ~= nil then
            if type(raw) == "number" then
                level = math.floor(raw)
            elseif type(raw) == "string" then
                local key = string.lower(string.gsub(string.gsub(raw, "^%s+", ""), "%s+$", ""))
                level = SANDBOX_STRING_ALIASES[key] or tonumber(key)
                if level ~= nil then level = math.floor(level) end
            elseif raw == false then
                level = 0
            end
        end
        if level == nil then
            if PNC and PNC.Sandbox and type(PNC.Sandbox.ChatterDensity) == "function" then
                level = tonumber(PNC.Sandbox.ChatterDensity())
                if level ~= nil then level = math.floor(level) end
            elseif PNC and PNC.Sandbox and type(PNC.Sandbox.ChatterDensityProfile) == "function" then
                local prof = PNC.Sandbox.ChatterDensityProfile()
                if type(prof) == "table" and prof.cooldownScale and prof.thresholdScale then
                    return {
                        rawValue = prof.level or 2,
                        level = prof.level or 2,
                        name = prof.name or "custom",
                        ambientEnabled = prof.ambientEnabled ~= false,
                        thresholdScale = prof.thresholdScale,
                        cooldownScale = prof.cooldownScale,
                        envCheckIntervalMs = prof.envCheckIntervalMs or 10000,
                        floorGapMs = prof.floorGapMs or 1650,
                        clientAmbientCadenceMs = prof.clientAmbientCadenceMs or 4500,
                        clientCadenceScale = prof.clientCadenceScale or 1.0,
                    }
                elseif type(prof) == "string" then
                    level = SANDBOX_STRING_ALIASES[string.lower(prof)]
                end
            end
        end
        if level == nil then level = 2 end
        if level < 0 then level = 0 end
        if level > 4 then level = 4 end
        local base = SANDBOX_TUNING_PROFILES[level] or SANDBOX_TUNING_PROFILES[2]
        return {
            rawValue = raw ~= nil and raw or base.level,
            level = base.level,
            name = base.name,
            ambientEnabled = base.ambientEnabled,
            thresholdScale = base.thresholdScale,
            cooldownScale = base.cooldownScale,
            envCheckIntervalMs = base.envCheckIntervalMs,
            floorGapMs = base.floorGapMs,
            clientAmbientCadenceMs = base.clientAmbientCadenceMs,
            clientCadenceScale = base.clientCadenceScale,
        }
    end

    function Director.GetDensityProfile()
        return Director.GetSandboxTuning()
    end

    function Director.SyncClientCadence()
        local flavor = PsychopatzCore and PsychopatzCore.SocialFlavorClient or nil
        if type(flavor) ~= "table" then return false end
        local tuning = Director.GetSandboxTuning()
        if type(flavor.SetCadenceScale) == "function" then
            flavor.SetCadenceScale(tuning.clientCadenceScale)
        end
        if type(flavor.SetAmbientEnabled) == "function" then
            flavor.SetAmbientEnabled(tuning.ambientEnabled)
        end
        return true
    end

    function Director.ResolveVoiceProfile(record, at)
        if type(record) ~= "table" or record.id == nil then
            return { chattiness = 1.0, composure = 0.5, empathy = 0.5, reactivity = 0.5, socialStyle = "neutral" }
        end
        local now = nowMs(at)
        local id = tostring(record.id)
        local cached = voiceCache[id]
        if cached and now < (tonumber(cached.expiresAt) or 0) then
            return cached.data
        end

        local pers = record.social and record.social.personality or nil
        local style = tostring((pers and pers.socialStyle) or record.socialStyle or "neutral")
        local chattiness = STYLE_CHATTINESS[style] or 1.0
        local composure = 0.55
        local empathy = 0.50
        local reactivity = 0.50

        local BC = PNC and PNC.ConvoEngine and PNC.ConvoEngine.BeatContext or nil
        if BC and type(BC.ResolveActorStats) == "function" then
            local st = BC.ResolveActorStats(record, { inCombat = false }, now)
            if type(st) == "table" then
                if st.style and STYLE_CHATTINESS[st.style] and style == "neutral" then
                    style = st.style
                    chattiness = STYLE_CHATTINESS[st.style]
                end
                local bravery = tonumber(st.bravery) or 0.5
                local compassion = tonumber(st.compassion) or 0.5
                local stress = tonumber(st.stress) or 0
                local panic = (tonumber(st.panic) or 0) / 100
                composure = clamp(bravery - (stress * 0.35) - (panic * 0.45), 0.1, 1.0)
                empathy = clamp(compassion, 0.1, 1.0)
                reactivity = clamp(0.45 + stress * 0.35 + panic * 0.45 - bravery * 0.25, 0.15, 1.0)
                if st.isCowardly then chattiness = chattiness * 1.12 end
                if st.isExhausted then chattiness = chattiness * 0.82 end
            end
        end

        if pers and tonumber(pers.sociability) then
            local soc = tonumber(pers.sociability)
            if soc > 1 then soc = soc / 100 end
            chattiness = chattiness * clamp(0.65 + soc * 0.70, 0.55, 1.45)
        end
        chattiness = clamp(chattiness, 0.30, 1.75)

        local profile = {
            chattiness = chattiness,
            composure = composure,
            empathy = empathy,
            reactivity = reactivity,
            socialStyle = style,
        }
        lruPut(voiceCache, voiceOrder, id, { expiresAt = now + VOICE_CACHE_TTL_MS, data = profile }, MAX_VOICE_CACHE)
        return profile
    end

    return {
        reset = function()
            voiceCache, voiceOrder = {}, {}
        end,
        count = function()
            return #voiceOrder
        end,
    }
end

return Tuning
