-- Modular, lightweight Corpse Dump Zone looting & cloth-ripping service.
--
-- Single canonical zone source: reads the base's painted corpse-dump GridRegion
-- directly from PNC.CorpseHaulService / StockpileAccessService. Scans ONLY
-- corpses inside that region (never house containers, curtains, or floor tiles)
-- and dispatches directly through PNC.WorldItemService + PNC.WorldItemExecutor
-- so movement, animations, claims, and MP container sync share one pipeline.
--
-- Extensible filter API:
--   * { mode = "rip_bandage" }                       -> cloth ripping today
--   * { categories = { misc = true, ... } }          -> category corpse looting
--   * { tags = { "Jewelry", "Accessory", ... } }     -> MarketSense tag looting
--   * { predicate = function(item, itemCtx) ... end } -> custom future jobs
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local GridRegion = require "PsychopatzCore/World/PC_GridRegion"

PNC = PNC or {}
PNC.CorpseDumpLoot = PNC.CorpseDumpLoot or {}

local DumpLoot = PNC.CorpseDumpLoot

DumpLoot.CACHE_TTL_MS = 3000
DumpLoot.MAX_CORPSES_PER_SCAN = 48
DumpLoot.MAX_ITEMS_PER_CORPSE = 32
DumpLoot._cacheByBase = DumpLoot._cacheByBase or {}

local function nowMs()
    return PNC.Core and type(PNC.Core.Now) == "function"
        and tonumber(PNC.Core.Now()) or 0
end

local function safeCall(obj, method, ...)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, value = pcall(obj[method], obj, ...)
    if not ok then return nil end
    return value
end

local function toLuaArray(list)
    local out = {}
    if not list then return out end
    if type(list) == "table" and not list.size then
        for i = 1, #list do out[i] = list[i] end
        return out
    end
    local size = safeCall(list, "size")
    if type(size) == "number" and size > 0 then
        for i = 0, size - 1 do
            local elem = safeCall(list, "get", i)
            if elem ~= nil then out[#out + 1] = elem end
        end
    end
    return out
end

function DumpLoot.InvalidateCache(baseId)
    if baseId == nil then
        DumpLoot._cacheByBase = {}
    else
        DumpLoot._cacheByBase[tostring(baseId)] = nil
    end
end

function DumpLoot.GetDumpRegion(base)
    if type(base) ~= "table" then return nil, nil end
    local haul = PNC.CorpseHaulService
    local internal = haul and haul.Internal or nil
    if internal and type(internal.configurationFor) == "function" then
        local cfg = internal.configurationFor(base)
        if type(cfg) == "table" and cfg.destinationRegion then
            return cfg.destinationRegion, cfg.facilityId
        end
    end
    local ch = type(base.corpseHaul) == "table" and base.corpseHaul or nil
    local facId = ch and ch.destinationFacilityId or nil
    if facId and PNC.StockpileAccessService
        and type(PNC.StockpileAccessService.GetFacilityRegion) == "function"
    then
        local reg = PNC.StockpileAccessService.GetFacilityRegion(facId)
        if reg then return reg, facId end
    end
    return nil, nil
end

local function forEachRegionTile(region, visitor)
    if type(region) ~= "table" or type(visitor) ~= "function" then return end
    local normalized = GridRegion and type(GridRegion.normalize) == "function"
        and GridRegion.normalize(region) or region
    local levels = type(normalized) == "table" and normalized.levels or nil
    if type(levels) ~= "table" then return end
    for zKey, level in pairs(levels) do
        local z = tonumber(zKey) or tonumber(level and level.z) or 0
        local rows = type(level) == "table" and (level.rows or level) or nil
        if type(rows) == "table" then
            for yKey, spans in pairs(rows) do
                local y = tonumber(yKey)
                if y and type(spans) == "table" then
                    for idx = 1, #spans, 2 do
                        local first = tonumber(spans[idx])
                        local last = tonumber(spans[idx + 1])
                        if first and last and first <= last then
                            for x = first, last do
                                if visitor(x, y, z) == false then return end
                            end
                        end
                    end
                end
            end
        end
    end
end

function DumpLoot.ScanCorpseDump(base, options)
    options = type(options) == "table" and options or {}
    if type(base) ~= "table" or base.id == nil then return {}, "base_required" end
    local baseId = tostring(base.id)
    local now = tonumber(options.now) or nowMs()
    local cached = DumpLoot._cacheByBase[baseId]
    if options.force ~= true and cached and now >= cached.at
        and (now - cached.at) < DumpLoot.CACHE_TTL_MS
    then
        return cached.corpses, nil
    end
    local region = DumpLoot.GetDumpRegion(base)
    if not region then
        DumpLoot._cacheByBase[baseId] = { at = now, corpses = {} }
        return {}, "corpse_dump_unconfigured"
    end
    local cell = options.cell or (type(getCell) == "function" and getCell() or nil)
    if not cell or type(cell.getGridSquare) ~= "function" then
        return {}, "world_unavailable"
    end
    local lifecycle = PNC.BodyLifecycle
    local forEachCorpse = lifecycle and lifecycle.Corpses and lifecycle.Corpses.ForEach or nil
    local corpses = {}
    local seen = {}
    local maxCorpses = math.max(1, tonumber(options.maxCorpses) or DumpLoot.MAX_CORPSES_PER_SCAN)

    forEachRegionTile(region, function(x, y, z)
        if #corpses >= maxCorpses then return false end
        local sq = cell:getGridSquare(x, y, z)
        if sq then
            local function collect(corpse)
                if #corpses >= maxCorpses or not corpse or seen[corpse] then return end
                local cont = safeCall(corpse, "getContainer")
                    or (type(corpse) == "table" and corpse.container) or nil
                if cont then
                    seen[corpse] = true
                    corpses[#corpses + 1] = {
                        corpse = corpse,
                        container = cont,
                        square = sq,
                        x = x,
                        y = y,
                        z = z,
                    }
                end
            end
            if type(forEachCorpse) == "function" then
                forEachCorpse(sq, collect)
            else
                local list = toLuaArray(safeCall(sq, "getDeadBodys"))
                for i = 1, #list do collect(list[i]) end
                local staticList = toLuaArray(safeCall(sq, "getStaticMovingObjects"))
                for i = 1, #staticList do
                    local obj = staticList[i]
                    local isBody = (type(instanceof) == "function" and instanceof(obj, "IsoDeadBody"))
                        or (type(obj) == "table" and obj.isDeadBody == true)
                        or safeCall(obj, "isSkeleton") ~= nil
                        or (type(obj) == "table" and type(obj.getContainer) == "function")
                    if isBody then collect(obj) end
                end
            end
        end
    end)

    DumpLoot._cacheByBase[baseId] = { at = now, corpses = corpses }
    return corpses, nil
end

local function matchesTagList(item, tags)
    if type(tags) ~= "table" or #tags == 0 then return false end
    local ms = PNC.ConvoEngine and PNC.ConvoEngine.MarketSenseAdapter or nil
    if ms and type(ms.MatchesCategory) == "function" then
        for i = 1, #tags do
            local ok, matched = pcall(ms.MatchesCategory, item, tags[i])
            if ok and matched == true then return true end
        end
    end
    local ft = string.lower(tostring(safeCall(item, "getFullType")
        or (type(item) == "table" and (item.fullType or item.type)) or ""))
    local dispCat = string.lower(tostring(safeCall(item, "getDisplayCategory") or ""))
    for i = 1, #tags do
        local needle = string.lower(tostring(tags[i] or ""))
        if needle ~= "" and (string.find(ft, needle, 1, true) or string.find(dispCat, needle, 1, true)) then
            return true
        end
    end
    return false
end

local function matchesFilter(item, itemCtx, filter, options)
    filter = type(filter) == "table" and filter or {}
    if type(filter.predicate) == "function" then
        local ok, matched, score = pcall(filter.predicate, item, itemCtx)
        if ok and matched == true then
            return true, tonumber(score) or 10
        end
        return false, 0
    end
    if type(filter.tags) == "table" and #filter.tags > 0 then
        if matchesTagList(item, filter.tags) then
            return true, 12
        end
        return false, 0
    end
    local classifier = PNC.WorldItemContext and PNC.WorldItemContext.Classifier or nil
    if classifier and type(classifier.MatchesFilter) == "function" then
        local ok, score = classifier.MatchesFilter(itemCtx, filter, options)
        if ok then return true, tonumber(score) or 5 end
    end
    if type(filter.categories) == "table" and PNC.WorldLoot
        and type(PNC.WorldLoot.MatchesPolicy) == "function"
    then
        local ok = PNC.WorldLoot.MatchesPolicy(item, {
            enabled = true,
            categories = filter.categories,
            autoGrab = filter.autoGrab or {},
        })
        if ok then return true, 8 end
    end
    return false, 0
end

function DumpLoot.FindBestItem(record, base, filter, options)
    options = type(options) == "table" and options or {}
    if type(record) ~= "table" or type(base) ~= "table" then
        return nil, "invalid_arguments"
    end
    local corpses, scanErr = DumpLoot.ScanCorpseDump(base, options)
    if #corpses == 0 then
        return nil, scanErr or "corpse_dump_empty"
    end
    local ctxMod = PNC.WorldItemContext or {}
    local classifier = ctxMod.Classifier
    local claims = ctxMod.Claims
    local now = tonumber(options.now) or nowMs()
    local npcId = tostring(record.id or "")
    local rx = tonumber(record.x) or 0
    local ry = tonumber(record.y) or 0
    local maxItems = math.max(1, tonumber(options.maxItemsPerCorpse) or DumpLoot.MAX_ITEMS_PER_CORPSE)
    local inspectOpts = { sourceType = "corpse", allowEquipped = true }
    local best = nil

    for cIdx = 1, #corpses do
        local entry = corpses[cIdx]
        local dx = (entry.x + 0.5) - rx
        local dy = (entry.y + 0.5) - ry
        local distSq = (dx * dx) + (dy * dy)
        local items = toLuaArray(safeCall(entry.container, "getItems"))
        local limit = math.min(#items, maxItems)
        for i = 1, limit do
            local item = items[i]
            if item then
                local claimKey = claims and type(claims.MakeKey) == "function"
                    and claims.MakeKey("corpse", entry.x, entry.y, entry.z, item)
                    or ("corpse_dump:" .. tostring(entry.x) .. ":" .. tostring(entry.y) .. ":" .. tostring(i))
                local claimed = claims and type(claims.IsClaimedByOther) == "function"
                    and claims.IsClaimedByOther(claimKey, npcId, now) == true
                if not claimed then
                    local itemCtx = classifier and type(classifier.InspectItem) == "function"
                        and classifier.InspectItem(item, inspectOpts)
                        or { fullType = tostring(safeCall(item, "getFullType") or "") }
                    local ok, score = matchesFilter(item, itemCtx, filter, options)
                    if ok then
                        local rank = (score * 100) - distSq
                        if not best or rank > best.rank then
                            best = {
                                sourceType = "corpse",
                                square = entry.square,
                                object = entry.corpse,
                                container = entry.container,
                                worldObject = nil,
                                item = item,
                                itemCtx = itemCtx,
                                x = entry.x,
                                y = entry.y,
                                z = entry.z,
                                distanceSq = distSq,
                                claimKey = claimKey,
                                score = score,
                                rank = rank,
                                fromCorpseDump = true,
                                baseId = tostring(base.id),
                            }
                        end
                    end
                end
            end
        end
    end

    if not best then
        return nil, "corpse_dump_no_matching_item"
    end
    return best, nil
end

function DumpLoot.RequestAction(record, base, spec, options)
    spec = type(spec) == "table" and spec or {}
    options = type(options) == "table" and options or {}
    local service = PNC.WorldItemService
    if not service or type(service.RequestIntent) ~= "function" then
        return false, "world_item_service_unavailable"
    end
    local cand, reason = DumpLoot.FindBestItem(record, base, spec.filter, options)
    if not cand then
        return false, reason or "corpse_dump_empty"
    end
    local reqOpts = {}
    for k, v in pairs(options) do reqOpts[k] = v end
    reqOpts.preselectedCandidate = cand
    reqOpts.allowRestrictedZones = true
    return service.RequestIntent(record, {
        action = spec.action or "grab",
        purpose = spec.purpose or "corpse_dump_loot",
        precedence = spec.precedence or "OPTIONAL",
        urgency = tonumber(spec.urgency) or 0.65,
        radius = tonumber(spec.radius) or 24,
        filter = spec.filter,
        sourceTypes = { corpses = true, containers = false, floorItems = false, curtains = false },
    }, reqOpts)
end

return DumpLoot
