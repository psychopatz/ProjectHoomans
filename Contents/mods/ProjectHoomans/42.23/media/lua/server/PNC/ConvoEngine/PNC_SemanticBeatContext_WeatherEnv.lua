-- Cached world weather, player exposure, and utilities queries for SemanticBeatContext.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local WeatherEnv = {}

local WEATHER_TTL_MS = 2000
local EXPOSURE_TTL_MS = 2000
local UTILITIES_TTL_MS = 5000

local function primaryPlayerForExposure(player)
    if player ~= nil then return player end
    if type(getPlayer) == "function" then
        local ok, p = pcall(getPlayer)
        if ok and p ~= nil then return p end
    end
    if type(getOnlinePlayers) == "function" then
        local ok, list = pcall(getOnlinePlayers)
        if ok and list and type(list.size) == "function" and list:size() > 0 then
            return list:get(0)
        end
    end
    return nil
end

function WeatherEnv.attach(BC, safeCall)
    local weatherCache = { expiresAt = -1, data = nil }
    local exposureCache = { expiresAt = -1, data = nil }
    local utilitiesCache = { expiresAt = -1, data = nil }

    function BC.GetWorldWeather(now, force)
        now = tonumber(now) or (PNC and PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now())) or 0
        if not force and weatherCache.data and now < (tonumber(weatherCache.expiresAt) or 0) then
            return weatherCache.data
        end
        local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
        local coreSnap = (envSvc and type(envSvc.Get) == "function")
            and envSvc.Get(force == true) or nil
        local cm = not coreSnap and type(getClimateManager) == "function" and getClimateManager() or nil
        local isRain, rain, fog, isSnow, snowIntensity, windIntensity, windKph, temp
        local isBlizzard, isTropical, isThunderStorming
        if type(coreSnap) == "table" then
            isRain = coreSnap.isRaining == true
            rain = tonumber(coreSnap.rainIntensity) or 0
            fog = tonumber(coreSnap.fogIntensity) or 0
            isSnow = coreSnap.isSnowing == true
            snowIntensity = tonumber(coreSnap.snowIntensity) or 0
            windIntensity = tonumber(coreSnap.windIntensity) or 0
            windKph = windIntensity * 80
            temp = coreSnap.temperatureC
            isBlizzard = coreSnap.isBlizzard == true
            isTropical = coreSnap.isTropicalStorm == true
            isThunderStorming = coreSnap.isThunderStorm == true
        else
            isRain = safeCall(cm, "isRaining") == true
            rain = tonumber(safeCall(cm, "getRainIntensity")) or (isRain and 0.5 or 0)
            fog = tonumber(safeCall(cm, "getFogIntensity")) or 0
            isSnow = safeCall(cm, "isSnowing") == true
            snowIntensity = tonumber(safeCall(cm, "getSnowIntensity")) or (isSnow and 0.5 or 0)
            windIntensity = tonumber(safeCall(cm, "getWindIntensity")) or 0
            windKph = tonumber(safeCall(cm, "getWindspeedKph")) or 0
            temp = tonumber(safeCall(cm, "getTemperature"))
            local isThunder = safeCall(cm, "getIsThunderStorming") == true
            local wp = safeCall(cm, "getWeatherPeriod")
            local wpRunning = wp ~= nil and safeCall(wp, "isRunning") == true
            isBlizzard = wpRunning and safeCall(wp, "isBlizzard") == true
            isTropical = wpRunning and safeCall(wp, "isTropicalStorm") == true
            local isPeriodThunder = wpRunning and safeCall(wp, "isThunderStorm") == true
            isThunderStorming = isThunder or isPeriodThunder
        end

        local clock = PNC and PNC.WorldClock
        local hour
        local tod
        if clock and type(clock.Snapshot) == "function" then
            local snap = clock.Snapshot(now, force)
            hour = snap.timeOfDay
            tod = snap.band
        else
            local gt = type(getGameTime) == "function" and getGameTime() or nil
            hour = tonumber(safeCall(gt, "getTimeOfDay")) or 12
            tod = "day"
            if hour >= 5 and hour < 8 then tod = "dawn"
            elseif hour >= 17 and hour < 21 then tod = "dusk"
            elseif hour < 5 or hour >= 21 then tod = "night" end
        end

        local weather = "clear"
        if isBlizzard then weather = "blizzard"
        elseif isTropical then weather = "tropical_storm"
        elseif isThunderStorming then weather = "thunderstorm"
        elseif isSnow or snowIntensity >= 0.15 then weather = "snow"
        elseif isRain or rain >= 0.15 then weather = rain >= 0.7 and "storm" or "rain"
        elseif fog >= 0.35 then weather = "fog"
        elseif windIntensity >= 0.65 or windKph >= 45 then weather = "wind"
        elseif temp ~= nil and temp <= 5 then weather = "cold"
        elseif temp ~= nil and temp >= 32 then weather = "heat" end

        local isRainingFlag = isRain or rain >= 0.15
            or weather == "rain" or weather == "storm"
            or weather == "thunderstorm" or weather == "tropical_storm"
        local data = {
            weather = weather,
            isRaining = isRainingFlag,
            isSnowing = isSnow or snowIntensity >= 0.15 or isBlizzard,
            isThunderStorming = isThunderStorming,
            isBlizzard = isBlizzard,
            isTropicalStorm = isTropical,
            isFoggy = fog >= 0.35,
            isWindy = windIntensity >= 0.65 or windKph >= 45,
            isCold = temp ~= nil and temp <= 5,
            isHot = temp ~= nil and temp >= 32,
            isHarshWeather = weather ~= "clear",
            rainIntensity = rain,
            snowIntensity = snowIntensity,
            fogIntensity = fog,
            windIntensity = windIntensity,
            windSpeedKph = windKph,
            temperature = temp,
            timeOfDay = tod,
        }
        weatherCache.data = data
        weatherCache.expiresAt = now + WEATHER_TTL_MS
        return data
    end

    function BC.GetPlayerExposure(player, now, force)
        now = tonumber(now) or (PNC and PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now())) or 0
        if player == nil and not force and exposureCache.data
            and now < (tonumber(exposureCache.expiresAt) or 0)
        then
            return exposureCache.data
        end
        local p = primaryPlayerForExposure(player)
        if not p then
            return {
                hasPlayer = false,
                isOutside = false,
                wetLevel = 0,
                wetness = 0,
                hypoLevel = 0,
                hyperLevel = 0,
                windchillLevel = 0,
                coldMoodleLevel = 0,
                hasCold = false,
                isSoakingWet = false,
                isFreezing = false,
                isChilly = false,
                isOverheating = false,
                isHot = false,
            }
        end
        local isOutside = safeCall(p, "isOutside") == true
        local moodles = safeCall(p, "getMoodles")
        local mt = rawget(_G, "MoodleType")
        local wetLevel = (moodles and mt and mt.WET and tonumber(safeCall(moodles, "getMoodleLevel", mt.WET))) or 0
        local hypoLevel = (moodles and mt and mt.HYPOTHERMIA and tonumber(safeCall(moodles, "getMoodleLevel", mt.HYPOTHERMIA))) or 0
        local hyperLevel = (moodles and mt and mt.HYPERTHERMIA and tonumber(safeCall(moodles, "getMoodleLevel", mt.HYPERTHERMIA))) or 0
        local windchillLevel = (moodles and mt and mt.WINDCHILL and tonumber(safeCall(moodles, "getMoodleLevel", mt.WINDCHILL))) or 0
        local coldMoodleLevel = (moodles and mt and mt.HAS_A_COLD and tonumber(safeCall(moodles, "getMoodleLevel", mt.HAS_A_COLD))) or 0

        local stats = safeCall(p, "getStats")
        local cs = rawget(_G, "CharacterStat")
        local wetness = (stats and cs and cs.WETNESS and tonumber(safeCall(stats, "get", cs.WETNESS))) or 0
        local bd = safeCall(p, "getBodyDamage")
        local hasCold = (bd and safeCall(bd, "isHasACold") == true) or coldMoodleLevel >= 1

        local data = {
            hasPlayer = true,
            isOutside = isOutside,
            wetLevel = wetLevel,
            wetness = wetness,
            hypoLevel = hypoLevel,
            hyperLevel = hyperLevel,
            windchillLevel = windchillLevel,
            coldMoodleLevel = coldMoodleLevel,
            hasCold = hasCold,
            isSoakingWet = wetLevel >= 2 or wetness >= 35,
            isFreezing = hypoLevel >= 2 or (hypoLevel >= 1 and windchillLevel >= 2),
            isChilly = hypoLevel >= 1 or windchillLevel >= 2,
            isOverheating = hyperLevel >= 2,
            isHot = hyperLevel >= 1,
        }
        if player == nil then
            exposureCache.data = data
            exposureCache.expiresAt = now + EXPOSURE_TTL_MS
        end
        return data
    end

    function BC.GetWorldUtilities(now, force)
        now = tonumber(now) or (PNC and PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now())) or 0
        if not force and utilitiesCache.data and now < (tonumber(utilitiesCache.expiresAt) or 0) then
            return utilitiesCache.data
        end
        local sb = (type(getSandboxOptions) == "function" and getSandboxOptions())
            or (SandboxOptions and type(SandboxOptions.getInstance) == "function" and SandboxOptions.getInstance())
            or nil
        local world = (type(getWorld) == "function" and getWorld())
            or (IsoWorld and IsoWorld.instance)
            or nil
        local gt = type(getGameTime) == "function" and getGameTime() or nil

        local worldDays = tonumber(gt and safeCall(gt, "getWorldAgeDaysSinceBegin"))
        if worldDays == nil then
            local hours = tonumber(gt and safeCall(gt, "getWorldAgeHours"))
            worldDays = hours and (hours / 24) or 0
        end
        local currentDay = math.floor(worldDays)

        local elecShutDay = sb and tonumber(safeCall(sb, "getElecShutModifier")) or nil
        local waterShutDay = sb and tonumber(safeCall(sb, "getWaterShutModifier")) or nil

        local powerOn = true
        local hasHydro = world and type(world.isHydroPowerOn) == "function"
        local hasGrid = sb and type(sb.doesPowerGridExist) == "function"
        if hasHydro then
            powerOn = safeCall(world, "isHydroPowerOn") == true
        end
        if hasGrid then
            local grid = safeCall(sb, "doesPowerGridExist") == true
            powerOn = hasHydro and (powerOn and grid) or grid
        elseif not hasHydro and elecShutDay ~= nil and elecShutDay >= 0 then
            powerOn = worldDays < elecShutDay
        end

        local waterOn = true
        if waterShutDay ~= nil and waterShutDay >= 0 then
            waterOn = worldDays < waterShutDay
        end

        local powerOutToday = (not powerOn)
            and elecShutDay ~= nil
            and elecShutDay >= 0
            and currentDay == math.floor(elecShutDay)
        local waterOutToday = (not waterOn)
            and waterShutDay ~= nil
            and waterShutDay >= 0
            and currentDay == math.floor(waterShutDay)

        local data = {
            powerOn = powerOn == true,
            waterOn = waterOn == true,
            elecShutDay = elecShutDay,
            waterShutDay = waterShutDay,
            currentDay = currentDay,
            powerOutToday = powerOutToday == true,
            waterOutToday = waterOutToday == true,
        }
        utilitiesCache.data = data
        utilitiesCache.expiresAt = now + UTILITIES_TTL_MS
        return data
    end

    return function()
        weatherCache.expiresAt = -1
        weatherCache.data = nil
        exposureCache.expiresAt = -1
        exposureCache.data = nil
        utilitiesCache.expiresAt = -1
        utilitiesCache.data = nil
    end
end

return WeatherEnv
