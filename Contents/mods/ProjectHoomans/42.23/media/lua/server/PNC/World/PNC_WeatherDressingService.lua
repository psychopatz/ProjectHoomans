-- Lightweight, server-only weather-appropriate dressing for Project Hoomans.
-- Delegates weather sampling, clothing profile caching, and non-owned dynamic
-- overlays to PsychopatzCore.Actors.WeatherDressing (zero duplicated pools).
-- Player-owned colonists strictly use owned items from personal inventory and
-- faction storage and revert cleanly.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.WeatherDressingService = PNC.WeatherDressingService or {}

local Service = PNC.WeatherDressingService
local ActorControl = PNC.ActorControl
    or require "PNC/Core/ActorControl/PNC_ActorControl"
local CoreWeather = require "PsychopatzCore/Actors/PsychopatzWeatherDressing"

Service.BAND_NORMAL = CoreWeather.BAND_NORMAL
Service.BAND_RAIN = CoreWeather.BAND_RAIN
Service.BAND_COLD = CoreWeather.BAND_COLD
Service.BAND_HOT = CoreWeather.BAND_HOT

Service.SAMPLE_INTERVAL_MS = CoreWeather.SAMPLE_INTERVAL_MS
Service.INDOOR_DEBOUNCE_MS = 15000
Service.MAX_NPCS_PER_TICK = 4

Service.CurrentBand = CoreWeather.CurrentBand
Service.WeatherRevision = CoreWeather.WeatherRevision
Service.NextSampleAt = CoreWeather.NextSampleAt
Service.ClothingProfileCache = CoreWeather.ClothingProfileCache
Service.PumpCursor = tonumber(Service.PumpCursor) or 1

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
end

local function isPlayerOwned(record)
    if type(record) ~= "table" then return false end
    if record.recruited == true or record.colonyOwned == true
        or record.ownerUsername ~= nil or record.ownerOnlineID ~= nil
    then
        return true
    end
    local verifier = PNC.Identity and PNC.Identity.Verifier or nil
    if verifier then
        if verifier.IsCompanion and verifier.IsCompanion(record) == true then
            return true
        end
        if verifier.IsColonyOwnedNPC then
            local ok, owned = pcall(verifier.IsColonyOwnedNPC, record)
            if ok and owned == true then return true end
        end
    end
    return false
end

local function isEligible(record, zombie, now)
    if type(record) ~= "table" or not zombie or record.alive == false then
        return false
    end
    if record.presenceState ~= (PNC.Const and PNC.Const.PRESENCE_LIVE or "live") then
        return false
    end
    if ActorControl and ActorControl.IsPuppetOwned
        and ActorControl.IsPuppetOwned(record)
    then
        return false
    end
    local rt = record.runtime
    if rt and (
        rt.combatTarget ~= nil or rt.attackAction ~= nil
        or now < (tonumber(rt.inCombatUntil) or 0)
    ) then
        return false
    end
    return true
end

local function isIndoors(zombie)
    local sq = zombie and zombie.getCurrentSquare and zombie:getCurrentSquare() or nil
    if not sq then return false end
    if sq.isOutside then return sq:isOutside() ~= true end
    if sq.getRoom then return sq:getRoom() ~= nil end
    return false
end

local function syncCoreState()
    Service.CurrentBand = CoreWeather.CurrentBand
    Service.WeatherRevision = CoreWeather.WeatherRevision
    Service.NextSampleAt = CoreWeather.NextSampleAt
    Service.ClothingProfileCache = CoreWeather.ClothingProfileCache
end

---Samples ClimateManager once per SAMPLE_INTERVAL_MS with hysteresis via Core.
function Service.SampleWeather(now, override)
    if Service.NextSampleAt == 0 then
        CoreWeather.NextSampleAt = 0
    end
    local band, rev = CoreWeather.SampleWeather(nowMs(now), override)
    syncCoreState()
    return band, rev
end

---O(1) cached rain check with hysteresis, shared by dressing and shelter AI.
function Service.IsRaining(now, override)
    local band = Service.SampleWeather(now, override)
    return band == Service.BAND_RAIN
end

---Lazy-cached clothing thermal/rain/armor profile per item fullType via Core.
function Service.GetClothingProfile(fullType)
    return CoreWeather.GetClothingProfile(fullType)
end

local function refreshLiveVisuals(record, zombie)
    local visuals = PNC.Visuals
    local hasOverlay = record and record.runtime and record.runtime.weatherOverlay ~= nil
    if visuals and type(visuals.ApplyHumanVisuals) == "function" then
        pcall(visuals.ApplyHumanVisuals, zombie, record)
    elseif visuals and type(visuals.ApplyResolvedAppearance) == "function" then
        local appearance = record and record.runtime and record.runtime.appearanceCache
            or (record and record.appearance)
        pcall(visuals.ApplyResolvedAppearance, zombie, appearance,
            record and record.isFemale == true, record)
    end
    if PNC.Equipment then
        if not hasOverlay and type(PNC.Equipment.Apply) == "function" then
            pcall(PNC.Equipment.Apply, zombie, record)
        elseif hasOverlay and type(PNC.Equipment.ApplyHands) == "function" then
            pcall(PNC.Equipment.ApplyHands, zombie, record)
        end
    end
end

local function tryBorrowFromFactionStorage(record, band)
    local factionId = record and (record.factionID
        or (record.affiliation and record.affiliation.factionID)) or nil
    local repo = PNC.ColonyStorageRepository
    local storageSvc = PNC.ColonyStorageService
    if not factionId or not repo or not repo.PrimaryByFaction
        or not storageSvc or type(storageSvc.BorrowItemForNPC) ~= "function"
    then
        return nil
    end
    local storage = repo.PrimaryByFaction[tostring(factionId)]
    local records = storage and storage.inventory and storage.inventory.records or nil
    if type(records) ~= "table" then return nil end
    local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
    local coreInv = PsychopatzCore and PsychopatzCore.Inventory or nil
    local bestScore, bestProfile, bestTypeKey
    for i = 1, #records do
        local rec = records[i]
        local rawType = rec and rec[C.TYPE_ID] or nil
        local ft = type(rawType) == "string" and rawType or nil
        if not ft and type(rawType) == "number" and coreInv
            and coreInv.Registry and coreInv.Registry.getFullType
        then
            ft = coreInv.Registry.getFullType(rawType)
        end
        local qty = rec and tonumber(rec[C.QUANTITY]) or 0
        if ft and qty >= 1 then
            local prof = CoreWeather.GetClothingProfile(ft)
            local matches, score = CoreWeather.ItemMatchesBand(prof, band)
            if matches and (not bestScore or score > bestScore) then
                bestScore, bestProfile, bestTypeKey = score, prof, rawType
            end
        end
    end
    if not bestProfile then return nil end
    local ok, _, details = storageSvc.BorrowItemForNPC(
        storage, record, bestTypeKey, "weather_gear")
    if not ok or not details or not details.itemId then return nil end
    return details.itemId, bestProfile.slot, storage.id, bestTypeKey
end

local function revertOwnedWeatherItems(record, zombie)
    local rt = record.runtime
    local tracked = rt and rt.weatherEquipped or nil
    if type(tracked) ~= "table" then return false end
    local invSvc = PNC.Inventory
    local storageSvc = PNC.ColonyStorageService
    local changed = false
    for i = #tracked, 1, -1 do
        local entry = tracked[i]
        if invSvc and invSvc.ClearWorn and entry.itemId then
            invSvc.ClearWorn(record, entry.itemId, "weather_revert")
            changed = true
        end
        if entry.fromStorageId and entry.itemId
            and storageSvc and type(storageSvc.ReturnItemFromNPC) == "function"
        then
            storageSvc.ReturnItemFromNPC(
                entry.fromStorageId, record, entry.itemId, "weather_gear")
        end
        tracked[i] = nil
    end
    rt.weatherEquipped = nil
    if changed then refreshLiveVisuals(record, zombie) end
    return changed
end

local function dressOwnedColonist(record, zombie, effectiveBand)
    local invSvc = PNC.Inventory
    if not invSvc or not invSvc.EnsureRecordInventory or not invSvc.SetWorn then
        return false
    end
    if effectiveBand == Service.BAND_NORMAL or effectiveBand == Service.BAND_HOT then
        return revertOwnedWeatherItems(record, zombie)
    end
    local inv = invSvc.EnsureRecordInventory(record, {
        reconcileWaterContainer = false,
    })
    if not inv or type(inv.items) ~= "table" then return false end
    local bestBySlot = {}
    for itemId, item in pairs(inv.items) do
        if item and item.type and not item.wornSlot then
            local prof = CoreWeather.GetClothingProfile(item.type)
            local matches, score = CoreWeather.ItemMatchesBand(prof, effectiveBand)
            if matches then
                local current = bestBySlot[prof.slot]
                if not current or score > current.score
                    or (score == current.score and tostring(itemId) < tostring(current.itemId))
                then
                    bestBySlot[prof.slot] = {
                        itemId = itemId, slot = prof.slot,
                        score = score, fullType = item.type,
                    }
                end
            end
        end
    end
    local rt = record.runtime or {}
    record.runtime = rt
    rt.weatherEquipped = rt.weatherEquipped or {}
    local equippedAny = false
    for slot, pick in pairs(bestBySlot) do
        if not (inv.worn and inv.worn[slot]) then
            local ok = invSvc.SetWorn(record, pick.itemId, slot, "weather_dress")
            if ok then
                rt.weatherEquipped[#rt.weatherEquipped + 1] = {
                    itemId = pick.itemId, slot = slot, fullType = pick.fullType,
                }
                equippedAny = true
            end
        end
    end
    if not equippedAny and not (inv.worn and inv.worn.Jacket) then
        local borrowedId, slot, storageId, fullType =
            tryBorrowFromFactionStorage(record, effectiveBand)
        if borrowedId and slot then
            local ok = invSvc.SetWorn(record, borrowedId, slot, "weather_dress")
            if ok then
                rt.weatherEquipped[#rt.weatherEquipped + 1] = {
                    itemId = borrowedId, slot = slot,
                    fromStorageId = storageId, fullType = fullType,
                }
                equippedAny = true
            end
        end
    end
    if equippedAny then refreshLiveVisuals(record, zombie) end
    return equippedAny
end

local function dressDynamicNPC(record, zombie, effectiveBand)
    local rt = record.runtime or {}
    record.runtime = rt
    if effectiveBand == Service.BAND_NORMAL then
        if rt.weatherOverlay ~= nil then
            rt.weatherOverlay = nil
            refreshLiveVisuals(record, zombie)
            return true
        end
        return false
    end
    if rt.weatherOverlay and rt.weatherOverlay.band == effectiveBand then
        return false
    end
    local overlay = CoreWeather.ResolveOverlay(record, effectiveBand)
    if not overlay then return false end
    rt.weatherOverlay = overlay
    refreshLiveVisuals(record, zombie)
    return true
end

function Service.EvaluateNPC(record, zombie, now)
    now = nowMs(now)
    if not isEligible(record, zombie, now) then return false end
    local rt = record.runtime or {}
    record.runtime = rt
    local indoors = isIndoors(zombie)
    if rt.lastWeatherIndoors ~= nil and rt.lastWeatherIndoors ~= indoors then
        if now < (tonumber(rt.weatherIndoorDebounceUntil) or 0) then
            return false
        end
        rt.weatherIndoorDebounceUntil = now + Service.INDOOR_DEBOUNCE_MS
    end
    local effectiveBand = Service.CurrentBand
    if indoors and effectiveBand == Service.BAND_RAIN then
        effectiveBand = Service.BAND_NORMAL
    end
    if rt.lastWeatherDressRevision == Service.WeatherRevision
        and rt.lastWeatherEffectiveBand == effectiveBand
    then
        return false
    end
    rt.lastWeatherDressRevision = Service.WeatherRevision
    rt.lastWeatherEffectiveBand = effectiveBand
    rt.lastWeatherIndoors = indoors
    if isPlayerOwned(record) then
        return dressOwnedColonist(record, zombie, effectiveBand)
    end
    return dressDynamicNPC(record, zombie, effectiveBand)
end

function Service.Pump(now)
    now = nowMs(now)
    Service.SampleWeather(now)
    local reg = PNC.Registry
    if not reg or type(reg.LiveList) ~= "table" then return 0 end
    local live = reg.LiveList
    local total = #live
    if total == 0 then return 0 end
    local processed = 0
    local limit = math.min(total, Service.MAX_NPCS_PER_TICK)
    for _ = 1, limit do
        if Service.PumpCursor > total then Service.PumpCursor = 1 end
        local record = live[Service.PumpCursor]
        Service.PumpCursor = Service.PumpCursor + 1
        if record and record.id then
            local zombie = reg.GetLiveZombie and reg.GetLiveZombie(record.id) or nil
            if zombie then
                Service.EvaluateNPC(record, zombie, now)
                processed = processed + 1
            end
        end
    end
    return processed
end

function Service.Reset()
    CoreWeather.Reset()
    syncCoreState()
    Service.PumpCursor = 1
end

return Service
