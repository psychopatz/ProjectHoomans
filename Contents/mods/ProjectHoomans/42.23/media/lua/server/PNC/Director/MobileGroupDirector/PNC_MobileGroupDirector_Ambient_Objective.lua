-- Strategic target selection and abstract objective synchronization.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local H = PNC.MobileGroupDirectorInternal
local Internal = H.Internal
local Constants = PNC.FactionConstants
local Factions = PNC.Factions
local Resolver = PNC.CommunitySiteResolver
local Core = PNC.Core
local Const = PNC.Const
local Config = PNC.DirectorConfig or {}
local Diagnostics = PNC.PerformanceScalingDiagnostics
local beginDiagnosticTiming = Internal.AmbientTargets.beginDiagnosticTiming
local endDiagnosticTiming = Internal.AmbientTargets.endDiagnosticTiming
local incrementDiagnostic = Internal.incrementDiagnostic or function() end
local setDiagnosticGauge = Internal.setDiagnosticGauge or function() end
local finite = Internal.AmbientTargets.finite
local sameTarget = function(left, right)
    if not left or not right then return left == right end
    return left.kind == right.kind
        and left.siteID == right.siteID
        and left.baseID == right.baseID
        and math.abs(finite(left.x, 0) - finite(right.x, 0)) < 0.1
        and math.abs(finite(left.y, 0) - finite(right.y, 0)) < 0.1
        and math.abs(finite(left.z, 0) - finite(right.z, 0)) < 0.1
end

local function ambientOwnershipSnapshot(context)
    if context and context.ownershipSnapshot then
        return context.ownershipSnapshot
    end
    local snapshot = H.PlayerOwnershipSnapshot()
    if context then context.ownershipSnapshot = snapshot end
    return snapshot
end

function H.AmbientPhase(at)
    local hour = finite(at, 0) % 24
    if hour >= Constants.MOBILE_AMBIENT_DAY_START_HOUR
        and hour < Constants.MOBILE_AMBIENT_NIGHT_START_HOUR
    then
        return Constants.MOBILE_AMBIENT_DAY
    end
    return Constants.MOBILE_AMBIENT_NIGHT
end

-- Single cached rain-shelter check reusing WeatherDressingService's hysteretic
-- weather sample. Cached on `context` so a pump evaluates climate at most once.
function H.IsRainShelterActive(context)
    if type(context) == "table" and context.rainShelterActive ~= nil then
        return context.rainShelterActive == true
    end
    local raining = false
    local weatherSvc = PNC and PNC.WeatherDressingService or nil
    if weatherSvc and type(weatherSvc.IsRaining) == "function" then
        raining = weatherSvc.IsRaining() == true
    elseif PsychopatzCore and PsychopatzCore.Environment
        and type(PsychopatzCore.Environment.Get) == "function"
    then
        local snap = PsychopatzCore.Environment.Get(false)
        raining = (snap and tonumber(snap.rainIntensity) or 0) >= 0.25
    elseif type(getClimateManager) == "function" then
        local cm = getClimateManager()
        local intensity = cm and cm.getRainIntensity
            and tonumber(cm:getRainIntensity()) or 0
        raining = intensity >= 0.25
    end
    if type(context) == "table" then
        context.rainShelterActive = raining
    end
    return raining
end

-- Cached helicopter-shelter check matching IsRainShelterActive so mobile groups
-- seek nearby buildings during chopper flyovers without per-group world queries.
function H.IsHelicopterShelterActive(context)
    if type(context) == "table" and context.chopperShelterActive ~= nil then
        return context.chopperShelterActive == true
    end
    local active = false
    local obs = PsychopatzCore and PsychopatzCore.VanillaEventObserver or nil
    if obs and type(obs.GetHelicopterState) == "function" then
        local st = obs.GetHelicopterState()
        if type(st) == "table" and st.active == true then
            active = true
        end
    end
    if not active and type(getWorld) == "function" then
        local w = getWorld()
        local heli = w and type(w.getHelicopter) == "function" and w:getHelicopter() or nil
        if heli and type(heli.isActive) == "function" and heli:isActive() == true then
            active = true
        end
    end
    if type(context) == "table" then
        context.chopperShelterActive = active
    end
    return active
end

local okZones, ZoneRegistryMod = pcall(require, "PsychopatzCore/World/PC_ZoneRegistry")
local Zones = okZones and type(ZoneRegistryMod) == "table" and ZoneRegistryMod or nil

local function resolveBaseBounds(base, BaseService)
    if not base then return nil end
    local zReg = Zones or (PsychopatzCore and PsychopatzCore.ZoneRegistry) or nil
    if base.baseZoneId and zReg and type(zReg.get) == "function" then
        local zone = zReg.get(base.baseZoneId)
        if zone and type(zone.cachedBounds) == "table" then
            return zone.cachedBounds
        end
    end
    if BaseService and BaseService.BuildSnapshot then
        local snapshot = BaseService.BuildSnapshot(base)
        return snapshot and snapshot.geometry and snapshot.geometry.bounds or nil
    end
    return nil
end

function H.FindPlayerBaseTarget(faction)
    local mobile = faction and faction.mobile or nil
    local current = mobile and mobile.strategicTarget or nil
    local BaseService = PNC.BaseService
    if current and current.baseID and BaseService and BaseService.Get then
        local base = BaseService.Get(current.baseID)
        if base then
            local bounds = resolveBaseBounds(base, BaseService)
            if bounds then
                return {
                    kind = "player_base",
                    baseID = base.id,
                    factionID = base.factionId,
                    zoneID = base.baseZoneId,
                    x = (bounds.minX + bounds.maxX) / 2,
                    y = (bounds.minY + bounds.maxY) / 2,
                    z = bounds.minZ,
                    radius = math.max(8, math.min(
                        32,
                        math.sqrt(
                            ((bounds.maxX - bounds.minX) / 2) ^ 2
                                + ((bounds.maxY - bounds.minY) / 2) ^ 2
                        )
                    )),
                }
            end
        end
    end
    local best
    local bestDistance = math.huge
    local origin = mobile and mobile.site and mobile.site.home or {}
    local function considerBase(base)
        if not base or not BaseService then return end
        local bounds = resolveBaseBounds(base, BaseService)
        if not bounds then return end
        local targetX = (bounds.minX + bounds.maxX) / 2
        local targetY = (bounds.minY + bounds.maxY) / 2
        local distance = Core.DistanceSq(
            origin.x or 0,
            origin.y or 0,
            targetX,
            targetY
        )
        if distance < bestDistance then
            bestDistance = distance
            best = {
                kind = "player_base",
                baseID = base.id,
                factionID = base.factionId,
                zoneID = base.baseZoneId,
                x = targetX,
                y = targetY,
                z = bounds.minZ,
                radius = math.max(8, math.min(
                    32,
                    math.sqrt(
                        ((bounds.maxX - bounds.minX) / 2) ^ 2
                            + ((bounds.maxY - bounds.minY) / 2) ^ 2
                    )
                )),
            }
        end
    end

    local nearestPlayerPos = nil
    local nearestPlayerDist = math.huge
    if Core and Core.ForEachPlayer then
        Core.ForEachPlayer(function(player)
            if BaseService and BaseService.GetForFaction and Factions then
                local playerFaction = Factions.GetPlayerFaction
                    and Factions.GetPlayerFaction(player) or nil
                local base = playerFaction
                    and BaseService.GetForFaction(playerFaction.id) or nil
                if not base and Factions.GetPlayerDiplomacyFaction then
                    local dipFaction = Factions.GetPlayerDiplomacyFaction(player)
                    base = dipFaction
                        and BaseService.GetForFaction(dipFaction.id) or nil
                end
                considerBase(base)
            end
            if player and type(player.getX) == "function"
                and type(player.getY) == "function"
                and not (player.isDead and player:isDead())
            then
                local px = tonumber(player:getX())
                local py = tonumber(player:getY())
                local pz = tonumber(player.getZ and player:getZ()) or 0
                if px and py then
                    local d = Core.DistanceSq(origin.x or 0, origin.y or 0, px, py)
                    if d < nearestPlayerDist then
                        nearestPlayerDist = d
                        nearestPlayerPos = {
                            kind = "player",
                            x = px,
                            y = py,
                            z = pz,
                            radius = 12,
                        }
                    end
                end
            end
        end)
    end
    -- Also scan SettlementRepository bases when player only has a colony base
    -- without a formal non-provisional diplomacy faction binding.
    if not best and BaseService and PNC.SettlementRepository
        and type(PNC.SettlementRepository.State) == "table"
        and type(PNC.SettlementRepository.State.bases) == "table"
    then
        for _, base in pairs(PNC.SettlementRepository.State.bases) do
            considerBase(base)
        end
    end
    -- If no player BaseZone exists yet, strategic player-hunting groups fall
    -- back to hunting the nearest live player's position.
    if not best and nearestPlayerPos
        and mobile
        and mobile.controlMode == Constants.MOBILE_CONTROL_STRATEGIC
        and mobile.pathMode == Constants.MOBILE_PATH_PLAYER
    then
        return nearestPlayerPos
    end
    return best
end

function H.TargetPlayerBaseSite(faction, at, searchRadius)
    local target = H.FindPlayerBaseTarget(faction)
    if not target then return nil, "no_player_base" end
    local snapshot = H.PlayerOwnershipSnapshot()
    local site = Resolver.FindAvailableNear(
        target.x,
        target.y,
        target.z,
        {
            createdAt = at,
            searchRadius = searchRadius
                or Constants.MOBILE_AMBIENT_SHELTER_SEARCH_RADIUS,
            siteFilter = H.ShelterFilter(snapshot),
        }
    )
    if site and H.IsValidShelterSite(site, snapshot) then
        return site, "player_base_staging_site"
    end
    return nil, "no_player_base_staging_site"
end

local function abstractTargetLocation(faction, target, objective)
    local Locations = PNC.AbstractLocations
    if not Locations then return nil end
    if target.kind == "building" then
        local site = {
            id = target.siteID,
            kind = "building",
            home = { x = target.x, y = target.y, z = target.z,
                radius = target.radius },
            bounds = target.bounds,
        }
        return Locations.RegisterSite and Locations.RegisterSite(site, {
            tags = { SHELTER = true },
        }) or nil
    end
    local factionKey = string.gsub(tostring(faction.id), "[^%w_%-%.:]", "_")
    local id = "aloc_mobile_nav_" .. string.sub(factionKey, 1, 120)
        .. "_" .. tostring(math.floor(target.x))
        .. "_" .. tostring(math.floor(target.y))
    return Locations.Register and Locations.Register({
        id = id,
        type = "TEMPORARY",
        x = target.x,
        y = target.y,
        z = target.z,
        tags = { ROAD = true, SHELTER = false },
    }) or nil
end

function H.SyncAbstractObjective(faction, objective, target, at)
    local Groups = PNC.AbstractGroups
    local Traversal = PNC.AbstractTraversal
    if faction and faction.mobile
        and faction.mobile.activity
            == Constants.MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT
    then
        return false
    end
    if not Groups or not Groups.FindByFactionID or not Traversal
        or not target
    then
        return false
    end
    local group = Groups.FindByFactionID(faction.id)
    if not group then return false end
    local live = Groups.HasLiveMembers
        and Groups.HasLiveMembers(group) == true
    if live then
        group.mobileAmbient = true
        group.ambientObjective = objective
    end
    if live and Groups.RefreshLOD then
        Groups.RefreshLOD(group, at)
    end
    local location = abstractTargetLocation(faction, target, objective)
    if type(location) == "table" and location.id then
        group.mobileAmbient = true
        group.ambientObjective = objective
        if not live
            and group.location and group.location.id ~= location.id
            and group.state ~= "TRAVELING"
        then
            Traversal.Begin(group, location, at)
        end
        if PNC.AbstractGroupManagerInternal
            and PNC.AbstractGroupManagerInternal.Touch
        then
            PNC.AbstractGroupManagerInternal.Touch(
                group,
                "mobile_ambient_objective"
            )
        end
        return true
    end
    return false
end

local function updateMobile(faction, patch, reason)
    if not Factions or not Factions.UpdateMobileGroup then
        return faction
    end
    local ok = Factions.UpdateMobileGroup(
        faction.id,
        patch,
        reason,
        { skipReturnCopy = true }
    )
    if ok then
        return (Factions.Peek and Factions.Peek(faction.id))
            or Factions.Get(faction.id)
            or faction
    end
    return faction
end

function H.RefreshStrategic(faction, at)
    local mobile = faction and faction.mobile or nil
    if not mobile
        or mobile.controlMode ~= Constants.MOBILE_CONTROL_STRATEGIC
    then
        return faction, false
    end
    if H.IsPlayerRoamArea and H.IsPlayerRoamArea(mobile) then
        return faction, false
    end
    if mobile.activity
        == Constants.MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT
    then
        return faction, false
    end
    local timingName, timingStart = beginDiagnosticTiming(
        "MobileAmbient.RefreshStrategic"
    )
    local target = H.FindPlayerBaseTarget(faction)
    local current = mobile.strategicTarget
    local changed = false
    if target and not sameTarget(current, target) then
        faction = updateMobile(faction, {
            strategicTarget = target,
        }, "mobile_player_base_target")
        changed = true
    elseif not target and current and current.baseID then
        faction = updateMobile(faction, {
            strategicTarget = nil,
        }, "mobile_player_base_lost")
        changed = true
    end
    local revKey = tostring((faction.mobile and faction.mobile.revision) or 0)
        .. ":" .. tostring((faction.mobile and faction.mobile.ambient and faction.mobile.ambient.revision) or 0)
    local prevKey = H.LastRepairedAmbientRevision
        and H.LastRepairedAmbientRevision[faction.id] or nil
    if changed or prevKey ~= revKey then
        H.RepairMobileOrders(faction)
    end
    endDiagnosticTiming(
        timingName,
        timingStart,
        target and "target" or "no_target"
    )
    return faction, target ~= nil
end

Internal.ambientOwnershipSnapshot = ambientOwnershipSnapshot
Internal.updateMobile = updateMobile
Internal.sameTarget = sameTarget

return H
