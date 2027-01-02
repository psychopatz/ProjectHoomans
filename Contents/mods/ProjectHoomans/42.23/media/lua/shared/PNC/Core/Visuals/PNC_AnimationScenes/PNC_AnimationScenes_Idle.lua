local Scenes = PNC.AnimationScenes
local Internal = Scenes.Internal
local Const = PNC.Const
local CoreIdle = nil
local CoreClock = nil

local function getCoreIdle()
    if CoreIdle ~= nil then return CoreIdle or nil end
    local ok, mod = pcall(require, "PsychopatzCore/Performance/PsychopatzPerformanceIdle")
    CoreIdle = (ok and type(mod) == "table") and mod or false
    return CoreIdle or nil
end

local function getCoreClock()
    if CoreClock ~= nil then return CoreClock or nil end
    local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_WorldClock")
    CoreClock = (ok and type(mod) == "table") and mod or false
    return CoreClock or nil
end

local function sampleIdleEnv(zombie)
    local env = { isCold = false, isRaining = false, indoors = false, isNight = false }
    local sq = zombie and zombie.getCurrentSquare and zombie:getCurrentSquare() or nil
    if sq and sq.getRoom and sq:getRoom() ~= nil then
        env.indoors = true
    end
    local clk = getCoreClock()
    if clk and type(clk.Snapshot) == "function" then
        local snap = clk.Snapshot()
        env.isNight = (snap and snap.available == true and snap.isNight == true) or false
    end
    if type(getClimateManager) == "function" then
        local ok, cm = pcall(getClimateManager)
        if ok and cm then
            if type(cm.getPrecipitationIntensity) == "function" then
                local okP, rain = pcall(cm.getPrecipitationIntensity, cm)
                if okP and (tonumber(rain) or 0) > 0.15 then env.isRaining = true end
            end
            if type(cm.getTemperature) == "function" then
                local okT, temp = pcall(cm.getTemperature, cm)
                if okT and (tonumber(temp) or 20) <= 6 then env.isCold = true end
            end
        end
    end
    return env
end

local DEFAULT_IDLE_MIN_MS = 8000
local DEFAULT_IDLE_JITTER_MS = 12000

function Internal.ScheduleNextIdle(record, now, shortRetry)
    local runtime = record.runtime or {}
    local minimum = shortRetry == true and 1000
        or tonumber(Const.ANIMATION_IDLE_SCENE_MIN_MS)
        or DEFAULT_IDLE_MIN_MS
    local jitter = shortRetry == true and 1500
        or tonumber(Const.ANIMATION_IDLE_SCENE_JITTER_MS)
        or DEFAULT_IDLE_JITTER_MS
    record.runtime = runtime
    runtime.nextIdleAnimationSceneAt =
        now + minimum + Internal.NextRandom(jitter + 1)
end

function Internal.IsIdleEligible(record, zombie, now)
    local runtime = record and record.runtime or nil
    local path = runtime and runtime.pathing or nil
    local navigation = runtime and runtime.localNavigation or nil
    local followState = runtime and runtime.followState or nil
    local treatment = runtime and runtime.selfTreatment or nil
    if not record or not zombie
        or record.alive == false
        or record.presenceState ~= Const.PRESENCE_LIVE
        or record.health
            and tostring(record.health.state or "normal") ~= "normal"
        or runtime and runtime.target ~= nil
        or runtime and runtime.attackAction ~= nil
        or runtime and now < (tonumber(runtime.inCombatUntil) or 0)
        or record.health
            and now < (tonumber(record.health.recentDamageUntil) or 0)
        or followState and followState.ownerMoving == true
        or treatment and treatment.phase == "bandaging"
    then
        return false
    end
    if path and (
        path.phase == "requested"
        or path.phase == "active"
        or now < (tonumber(path.visualMovingUntil) or 0)
        or now < (tonumber(path.specialMoveUntil) or 0)
    ) then
        return false
    end
    if navigation and (
        navigation.nativeActive == true
        or navigation.nativeTraversalState ~= nil
    ) then
        return false
    end
    return true
end

local function allowsStandingIdle(record, zombie)
    local liveControl = PNC and PNC.LiveBodyControl or nil
    local runtime = record and record.runtime or nil
    if liveControl and type(liveControl.AllowsStandingIdle) == "function" then
        return liveControl.AllowsStandingIdle(record, zombie) == true
    end
    if record and record.orderSpec
        and record.orderSpec.kind == "facility_activity"
    then
        return false
    end
    if runtime and (
        runtime.facilityActivity ~= nil
        or runtime.roamingSeat ~= nil
        or runtime.roamAmbient ~= nil
        or runtime.lifeActivity ~= nil
    ) then
        return false
    end
    if zombie then
        if zombie.isSittingOnFurniture
            and zombie:isSittingOnFurniture() == true
        then
            return false
        end
        if zombie.isSitOnGround and zombie:isSitOnGround() == true then
            return false
        end
        if zombie.getVariableBoolean
            and zombie:getVariableBoolean("PNCSeated") == true
        then
            return false
        end
    end
    return true
end

local function idlePrerequisites(record, zombie)
    return record
        and record.presenceState == Const.PRESENCE_LIVE
        and zombie ~= nil
        and Scenes.Pools.idle ~= nil
        and #Scenes.Pools.idle > 0
        and allowsStandingIdle(record, zombie)
end

function Scenes.TryIdle(record, zombie, now)
    local runtime
    local sceneId
    if not idlePrerequisites(record, zombie) then
        return false
    end
    runtime = record.runtime or {}
    record.runtime = runtime
    if runtime.animationScene then return false end
    if runtime.nextIdleAnimationSceneAt == nil then
        Internal.ScheduleNextIdle(record, now, true)
        return false
    end
    if now < (tonumber(runtime.nextIdleAnimationSceneAt) or 0) then
        return false
    end
    if not Internal.IsIdleEligible(record, zombie, now) then
        Internal.ScheduleNextIdle(record, now, true)
        return false
    end
    local coreIdle = getCoreIdle()
    if coreIdle and type(coreIdle.PickNext) == "function" then
        local env = sampleIdleEnv(zombie)
        local picked = coreIdle.PickNext(tostring(record.id or "npc"), {
            surface = "live",
            posture = "standing",
            indoors = env.indoors,
            isCold = env.isCold,
            isRaining = env.isRaining,
            isNight = env.isNight,
            requireLive = true,
            seed = tostring(now or 0),
        })
        local weatherOrNight = (env.isCold and not env.indoors)
            or (env.isRaining and not env.indoors)
            or env.isNight
        if weatherOrNight and picked and picked.id and Scenes.Get and Scenes.Get(picked.id) then
            sceneId = picked.id
        end
    end
    if not sceneId then
        sceneId = Internal.ChoosePoolScene("idle")
    end
    Internal.ScheduleNextIdle(record, now, false)
    if not sceneId then return false end
    return Scenes.Request(record, zombie, sceneId, {
        now = now,
        reason = "idle_injection",
    })
end
