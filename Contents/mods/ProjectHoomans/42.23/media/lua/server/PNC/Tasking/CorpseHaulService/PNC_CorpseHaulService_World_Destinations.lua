if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.CorpseHaulService = PNC.CorpseHaulService or {}
PNC.CorpseHaulService.Internal = PNC.CorpseHaulService.Internal or {}

local Service = PNC.CorpseHaulService
local Internal = Service.Internal

local Core = PNC.Core
local Lifecycle = PNC.BodyLifecycle
local Stockpile = PNC.StockpileAccessService
local WorkRepository = PNC.WorkRepository
local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
local FacilityState = require "PNC/Core/Settlement/PNC_FacilityState"
local forEachRegionTile = Internal.forEachRegionTile
local squareAt = Internal.squareAt
local squareState = Internal.squareState
local dropReserved = Internal.dropReserved
local hasCorpse = Internal.hasCorpse

local function findDropPoint(facilityId, preferredX, preferredY, preferredZ,
    allowedRegion)
    local region = allowedRegion
    if not region then
        region = Stockpile and Stockpile.GetFacilityRegion
            and Stockpile.GetFacilityRegion(facilityId) or nil
    end
    local best
    local bestDistance
    forEachRegionTile(region, function(x, y, z)
        local square = squareAt(x, y, z)
        local state = squareState(x, y, z)
        if square and state == "walkable" and not hasCorpse(square)
            and not dropReserved(x, y, z)
        then
            local dx = x - (tonumber(preferredX) or x)
            local dy = y - (tonumber(preferredY) or y)
            local dz = z - (tonumber(preferredZ) or z)
            local distance = dx * dx + dy * dy + dz * dz
            if not best or distance < bestDistance then
                best = { x = x, y = y, z = z }
                bestDistance = distance
            end
        end
    end)
    return best
end

local function invalidateBaseScanCache(baseId)
    if baseId == nil then return end
    local key = tostring(baseId)
    if Service.Runtime.scanCacheByBase then
        Service.Runtime.scanCacheByBase[key] = nil
    end
    if Service.Runtime.countsByBase then
        Service.Runtime.countsByBase[key] = nil
    end
end

local function scanBaseCorpses(base, options)
    options = type(options) == "table" and options or {}
    local configuration = Internal.configurationFor(base)
    local zone = base and base.baseZoneId and Zones.get(base.baseZoneId) or nil
    local sourceRegion = configuration and configuration.sourceRegion
        or zone and zone.geometry or nil
    if not sourceRegion then return {} end

    local baseId = tostring(base and base.id or "")
    local rev = configuration and tonumber(configuration.revision) or 0
    local now = Core and Core.Now and Core.Now() or 0
    local scanCache = Service.Runtime.scanCacheByBase
    if not scanCache then
        scanCache = {}
        Service.Runtime.scanCacheByBase = scanCache
    end
    local cached = scanCache[baseId]
    if options.force ~= true and cached and cached.revision == rev
        and now < (cached.updatedAt + (tonumber(Service.SCAN_INTERVAL_MS) or 8000))
    then
        return cached.corpses
    end

    local cursorMap = Service.Runtime.scanCursorByBase
    if not cursorMap then
        cursorMap = {}
        Service.Runtime.scanCursorByBase = cursorMap
    end
    local partialMap = Service.Runtime.scanPartialByBase
    if not partialMap then
        partialMap = {}
        Service.Runtime.scanPartialByBase = partialMap
    end

    local budget = math.max(64, tonumber(Service.MAX_SCAN_TILES_PER_SLICE) or 512)
    local startCursor = math.max(0, tonumber(cursorMap[baseId]) or 0)
    local partial = partialMap[baseId]
    if startCursor == 0 or not partial or partial.revision ~= rev then
        partial = { revision = rev, found = {}, seen = {} }
        partialMap[baseId] = partial
    end

    local tileIndex = 0
    local inspected = 0
    local completedSweep = true
    forEachRegionTile(sourceRegion, function(x, y, z)
        tileIndex = tileIndex + 1
        if tileIndex <= startCursor then
            return
        end
        if inspected >= budget then
            completedSweep = false
            return
        end
        inspected = inspected + 1
        local square = squareAt(x, y, z)
        if square and Lifecycle and Lifecycle.Corpses
            and Lifecycle.Corpses.ForEach
        then
            Lifecycle.Corpses.ForEach(square, function(corpse)
                local token
                local data
                if Service.IsEligibleCorpse(corpse) then
                    token = Service.GetCorpseToken(corpse, false)
                    data = corpse and corpse.getModData
                        and corpse:getModData() or nil
                    if not partial.seen[corpse] then
                        partial.seen[corpse] = true
                        partial.found[#partial.found + 1] = {
                            corpse = corpse, token = token,
                            x = math.floor(corpse:getX()),
                            y = math.floor(corpse:getY()),
                            z = math.floor(corpse:getZ()),
                            squareX = x, squareY = y, squareZ = z,
                            deathMarkerId = data and (data.PNC_DeathMarkerID
                                or data.PNC_UUID) or nil,
                            taskId = data and data.PNC_CorpseHaulTaskId or nil,
                        }
                    end
                end
            end)
        end
    end)

    if completedSweep then
        cursorMap[baseId] = 0
        partialMap[baseId] = nil
        scanCache[baseId] = {
            revision = rev,
            updatedAt = now,
            corpses = partial.found,
        }
        return partial.found
    end

    cursorMap[baseId] = startCursor + inspected
    return cached and cached.corpses or partial.found
end

Internal.invalidateBaseScanCache = invalidateBaseScanCache

local function compareStringAsc(a, b) return tostring(a.id) < tostring(b.id) end

local function stockpileFacilities(base)
    local output = {}
    for facilityId, present in pairs(base and base.facilityIds or {}) do
        local facility = present == true and PNC.SettlementRepository
            and PNC.SettlementRepository.GetFacility(facilityId) or nil
        if facility and facility.definitionId == "stockpile"
            and (FacilityState.IsBuilt(facility)
                or facility.constructionState == "RECONSTRUCTING")
            and Stockpile and Stockpile.GetFacilityRegion
            and Stockpile.GetFacilityRegion(facility.id)
        then
            output[#output + 1] = facility
        end
    end
    PC_Util.sort(output, compareStringAsc)
    return output
end


Internal.findDropPoint = findDropPoint
Internal.scanBaseCorpses = scanBaseCorpses
Internal.stockpileFacilities = stockpileFacilities

return Service
