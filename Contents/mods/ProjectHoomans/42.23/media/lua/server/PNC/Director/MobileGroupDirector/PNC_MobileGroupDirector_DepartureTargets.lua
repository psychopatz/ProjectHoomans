if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.MobileGroupDirector = PNC.MobileGroupDirector or {}
PNC.MobileGroupDirectorInternal = PNC.MobileGroupDirectorInternal or {}

local H = PNC.MobileGroupDirectorInternal
local Factions = PNC.Factions
local Constants = PNC.FactionConstants

local PCUtil = require "PsychopatzCore/Collections/PC_Util"

local function sortTargetsFriendly(left, right)
    local lp = left.kind == "ai_settlement" and 0 or 1
    local rp = right.kind == "ai_settlement" and 0 or 1
    if lp ~= rp then return lp < rp end
    if left.distanceSq ~= right.distanceSq then return left.distanceSq < right.distanceSq end
    return tostring(left.locationID) < tostring(right.locationID)
end

local function sortTargetsHostile(left, right)
    local lp = left.kind == "player_colony" and 0 or 1
    local rp = right.kind == "player_colony" and 0 or 1
    if lp ~= rp then return lp < rp end
    if left.distanceSq ~= right.distanceSq then return left.distanceSq < right.distanceSq end
    return tostring(left.locationID) < tostring(right.locationID)
end

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return fallback
    end
    return value
end

local function distanceSq(origin, target)
    local dx = finite(target.x, 0) - finite(origin.x, 0)
    local dy = finite(target.y, 0) - finite(origin.y, 0)
    return dx * dx + dy * dy
end

local function hasPlayerMembers(faction)
    for _, present in pairs(faction and faction.playerMemberKeys or {}) do
        if present == true then return true end
    end
    return false
end

local function isPlayerOwnedFaction(faction)
    return faction ~= nil
        and (hasPlayerMembers(faction)
            or faction.ownerPlayerKey ~= nil)
end

local function hasPlayerBase(factionID)
    local repository = PNC.SettlementRepository
    if not repository or not repository.State then return false end
    for _, base in pairs(repository.State.bases or {}) do
        if base and base.id and tostring(base.factionId or "")
            == tostring(factionID or "")
        then
            return true
        end
    end
    return false
end

function H.PlayerBaseCount()
    local repository = PNC.SettlementRepository
    if not repository or not repository.State then return 0 end
    local count = 0
    for _, base in pairs(repository.State.bases or {}) do
        local owner = base and base.factionId and Factions.Get
            and Factions.Get(base.factionId) or nil
        if base and base.id and isPlayerOwnedFaction(owner) then
            count = count + 1
        end
    end
    return count
end

local function locationForSite(site)
    local locations = PNC.AbstractLocations
    if not locations or not locations.RegisterSite then return nil end
    local location = locations.RegisterSite(site, {
        type = "SETTLEMENT",
        tags = { SETTLEMENT = true, FRIENDLY = true,
            SAFE = true, FOOD = true, WATER = true },
    })
    return type(location) == "table" and location or nil
end

local function targetFromLocation(location, kind, ids)
    if not location then return nil end
    ids = type(ids) == "table" and ids or {}
    return {
        kind = kind,
        locationID = location.id,
        x = location.x,
        y = location.y,
        z = location.z,
        radius = 16,
        siteID = ids.siteID,
        communityID = ids.communityID,
        baseID = ids.baseID,
        factionID = ids.factionID,
        zoneID = ids.zoneID,
    }
end

local function originPoint(faction, options)
    local mobile = faction and faction.mobile or nil
    local configured = type(options) == "table" and options.origin or nil
    if type(configured) == "table"
        and tonumber(configured.x) ~= nil
        and tonumber(configured.y) ~= nil
    then
        return configured
    end
    return mobile and mobile.site and mobile.site.home or { x = 0, y = 0 }
end

local function addCommunityTargets(output, faction, options)
    local communities = PNC.Communities
    local commercial = type(options) == "table"
        and options.commercial == true
    local origin = originPoint(faction, options)
    local excludedCommunityID = type(options) == "table"
        and options.excludeCommunityID or nil
    if not communities or not communities.ListSites
        or not communities.Get
    then
        return
    end
    for _, site in ipairs(communities.ListSites() or {}) do
        if site.occupantCommunityID
            and tostring(site.occupantCommunityID)
                ~= tostring(excludedCommunityID or "")
            and not (faction.mobile and faction.mobile.site
                and faction.mobile.site.id == site.id)
        then
            local community = communities.Get(site.occupantCommunityID)
            local ownerFactionID = community and community.factionID or nil
            local ownerFaction = ownerFactionID and Factions.Get
                and Factions.Get(ownerFactionID) or nil
            if ownerFaction and ownerFaction.id ~= faction.id then
                local playerOwned = isPlayerOwnedFaction(ownerFaction)
                local eligible = not playerOwned
                    or commercial
                    or hasPlayerBase(ownerFaction.id)
                if eligible then
                    local location = locationForSite(site)
                    local kind = playerOwned
                        and "player_colony" or "ai_settlement"
                    local target = targetFromLocation(location, kind, {
                        siteID = site.id,
                        communityID = site.occupantCommunityID,
                        factionID = ownerFaction.id,
                    })
                    if target then
                        target.playerOwned = playerOwned
                        target.hasPlayerMembers = hasPlayerMembers(
                            ownerFaction)
                        target.distanceSq = distanceSq(origin, target)
                        output[#output + 1] = target
                    end
                end
            end
        end
    end
end

local okZones, ZoneRegistryMod = pcall(require, "PsychopatzCore/World/PC_ZoneRegistry")
local ZoneRegistry = okZones and type(ZoneRegistryMod) == "table" and ZoneRegistryMod or nil

local function resolveBaseBoundsFast(base, baseService)
    local zReg = ZoneRegistry or (PsychopatzCore and PsychopatzCore.ZoneRegistry) or nil
    if base and base.baseZoneId and zReg and type(zReg.get) == "function" then
        local zone = zReg.get(base.baseZoneId)
        if zone and type(zone.cachedBounds) == "table" then
            return zone.cachedBounds
        end
    end
    if baseService and type(baseService.BuildSnapshot) == "function" then
        local snapshot = baseService.BuildSnapshot(base)
        return snapshot and snapshot.geometry and snapshot.geometry.bounds or nil
    end
    return nil
end

local function addPlayerBaseTargets(output, faction, options)
    local repository = PNC.SettlementRepository
    local baseService = PNC.BaseService
    local locations = PNC.AbstractLocations
    if not repository or not repository.State
        or not faction or not faction.mobile
    then
        return
    end
    local origin = originPoint(faction, options)
    local hostile = faction.archetypeID == "looter"
        or (Factions and type(Factions.IsFactionAtWar) == "function"
            and Factions.IsFactionAtWar(faction.id) == true)
    for _, base in pairs(repository.State.bases or {}) do
        local ownerFaction = base.factionId and Factions.Get
            and Factions.Get(base.factionId) or nil
        if ownerFaction and ownerFaction.id ~= faction.id
            and isPlayerOwnedFaction(ownerFaction)
        then
            local bounds = resolveBaseBoundsFast(base, baseService)
            if bounds then
                local targetX = (bounds.minX + bounds.maxX) / 2
                local targetY = (bounds.minY + bounds.maxY) / 2
                local targetZ = bounds.minZ or 0
                local perimeterStaging = false
                if not hostile and PNC.AmbientVisitService
                    and type(PNC.AmbientVisitService.ResolvePerimeterPoint) == "function"
                then
                    local perim = PNC.AmbientVisitService.ResolvePerimeterPoint(
                        base, origin.x, origin.y, 4
                    )
                    if perim then
                        targetX, targetY, targetZ = perim.x, perim.y, perim.z
                        perimeterStaging = true
                    end
                end
                local locPrefix = perimeterStaging and "aloc_mobile_player_base_perim_"
                    or "aloc_mobile_player_base_"
                local location = locations and locations.Register
                    and locations.Register({
                        id = locPrefix .. tostring(base.id),
                        type = "SETTLEMENT",
                        x = targetX, y = targetY,
                        z = targetZ,
                        tags = { SETTLEMENT = true, FRIENDLY = true,
                            SAFE = true },
                    }) or nil
                local target = targetFromLocation(location,
                    "player_colony", {
                        baseID = base.id,
                        factionID = ownerFaction.id,
                        zoneID = base.baseZoneId,
                    })
                if target then
                    target.perimeterStaging = perimeterStaging
                    target.radius = perimeterStaging and 5 or math.max(8, math.min(32,
                        math.sqrt(((bounds.maxX - bounds.minX) / 2) ^ 2
                            + ((bounds.maxY - bounds.minY) / 2) ^ 2)))
                    target.distanceSq = distanceSq(origin, target)
                    output[#output + 1] = target
                end
            end
        end
    end
end

function H.ResolveSettlementDepartureTargets(faction, options)
    local output = {}
    options = type(options) == "table" and options or {}
    addCommunityTargets(output, faction, options)
    addPlayerBaseTargets(output, faction, options)
    local hostile = faction.archetypeID == "looter"
    PCUtil.sort(output, hostile and sortTargetsHostile or sortTargetsFriendly)
    local limit = math.floor(tonumber(options.candidateLimit)
        or Constants and Constants.COMMERCIAL_DESTINATION_CANDIDATE_LIMIT
        or 16)
    limit = math.max(1, math.min(64, limit))
    while #output > limit do table.remove(output) end
    return output
end

function H.ResolveSettlementDepartureTarget(faction)
    return H.ResolveSettlementDepartureTargets(faction)[1]
end

return H
