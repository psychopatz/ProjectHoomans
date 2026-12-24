if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.MobileGroupDirector = PNC.MobileGroupDirector or {}
PNC.MobileGroupDirectorInternal = PNC.MobileGroupDirectorInternal or {}

local Director = PNC.MobileGroupDirector
local H = PNC.MobileGroupDirectorInternal
local Constants = PNC.FactionConstants
local Config = PNC.DirectorConfig
local Factions = PNC.Factions

local PCUtil = require "PsychopatzCore/Collections/PC_Util"

local function sortIDsAsc(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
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

function H.IsStreetRoaming(faction)
    local mobile = faction and faction.mobile or nil
    local visit = mobile and mobile.visit or nil
    local at = H.WorldAge()
    if mobile and mobile.pendingSettlementArrival then return false end
    if not mobile or mobile.active ~= true
        or (mobile.activity ~= nil
            and mobile.activity ~= Constants.MOBILE_ACTIVITY_STREET_ROAMING)
        or mobile.travel
        or mobile.controlMode ~= Constants.MOBILE_CONTROL_AMBIENT
    then
        return false
    end
    if visit then
        -- Settlement arrival clears the old road objective. Once the visit
        -- expires, the ordinary departure pump may choose a new objective.
        return (tonumber(visit.expiresAt) or 0) <= at
    end
    return mobile.ambient
        and mobile.ambient.objective == Constants.MOBILE_AMBIENT_ROAD
end

-- Admission departures remain ambient-only. Generic purpose-specific mobility
-- may opt into this same settlement-travel primitive when it supplies an
-- explicit mobility intent; no consumer gets a second movement controller.
function H.CanStartSettlementTravel(faction, options)
    local mobile = faction and faction.mobile or nil
    local expectedIntent = type(options) == "table"
        and options.mobilityIntent or nil
    if H.IsStreetRoaming(faction) then return true end
    if type(options) ~= "table"
        or options.allowNonStreetRoaming ~= true
        or not mobile
        or mobile.active ~= true
        or mobile.travel
        or mobile.pendingSettlementArrival
        or mobile.controlMode ~= Constants.MOBILE_CONTROL_STRATEGIC
        or mobile.pathMode == Constants.MOBILE_PATH_PLAYER
    then
        return false
    end
    if mobile.visit
        and (tonumber(mobile.visit.expiresAt) or 0) > H.WorldAge()
    then
        return false
    end
    if expectedIntent ~= nil
        and tostring(mobile.mobilityIntent or "")
            ~= tostring(expectedIntent)
    then
        return false
    end
    return mobile.activity == nil
        or mobile.activity == Constants.MOBILE_ACTIVITY_STREET_ROAMING
end

function H.DepartureDay(at)
    return math.floor(math.max(0, finite(at, 0)) / 24)
end

function H.NextDailyDepartureAt(at)
    at = math.max(0, finite(at, 0))
    local day = H.DepartureDay(at)
    local startHour = tonumber(Constants.MOBILE_AMBIENT_DAY_START_HOUR)
        or 6
    local nextAt = day * 24 + startHour
    if nextAt < at then nextAt = nextAt + 24 end
    return nextAt
end

function H.DepartureChance()
    local chance = finite(
        Config.MOBILE_DAILY_DEPARTURE_BASE_CHANCE,
        0.10
    )
    local sandbox
    if PNC.PopulationSandbox
        and PNC.PopulationSandbox.Resolve
    then
        local ok, value = pcall(
            PNC.PopulationSandbox.Resolve
        )
        sandbox = ok and value or nil
    end
    local multiplier = sandbox
        and finite(sandbox.roamingGroupMultiplier, 1) or 1
    return math.max(0, math.min(1, chance * multiplier))
end

function H.DailyDepartureRoll(factionID, day)
    if type(Director.DailyDepartureRoll) == "function" then
        return math.max(0, math.min(1,
            finite(Director.DailyDepartureRoll(factionID, day), 1)))
    end
    local token = tostring(factionID or "") .. ":" .. tostring(day or 0)
    local hash = 17
    for index = 1, #token do
        hash = (hash * 31 + string.byte(token, index)) % 1000003
    end
    return hash / 1000003
end

local function targetLocation(target)
    local locations = PNC.AbstractLocations
    if not target or not locations then return nil end
    if target.locationID and locations.Get then
        return locations.Get(target.locationID)
    end
    return nil
end

function Director.StartSettlementTravel(factionID, target, at, options)
    if not H.Authority() then return false, "not_authority" end
    local faction = Factions.Get(factionID)
    if not faction then return false, "faction_not_found" end
    if not Factions.IsMobileGroup(faction) then
        return false, "not_mobile_group"
    end
    options = type(options) == "table" and options or {}
    if not H.CanStartSettlementTravel(faction, options) then
        return false, "mobile_group_not_street_roaming"
    end
    target = type(target) == "table" and H.Copy(target)
        or H.ResolveSettlementDepartureTarget(faction)
    local location = targetLocation(target)
    if not target or not location then
        return false, "no_settlement_target"
    end
    at = H.WorldAge(at)
    local purpose = options.purpose
        and Constants.VALID_MOBILE_TRAVEL_PURPOSES[options.purpose]
        and options.purpose
        or faction.archetypeID == "looter"
            and Constants.MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT
            or Constants.MOBILE_TRAVEL_PURPOSE_ADMISSION
    local travel = {
        kind = Constants.MOBILE_TRAVEL_SETTLEMENT,
        purpose = purpose,
        intent = options.intent
            and tostring(options.intent) or nil,
        destination = target,
        startedAt = at,
        departureDay = H.DepartureDay(at),
        revision = math.max(
            tonumber(faction.mobile.lastTravelRevision) or 0,
            faction.mobile.travel
                and tonumber(faction.mobile.travel.revision) or 0
        ) + 1,
    }
    local ok, reason, mobile = Factions.UpdateMobileGroup(
        faction.id,
        {
            activity = Constants.MOBILE_ACTIVITY_TRAVELING_TO_SETTLEMENT,
            travel = travel,
            lastTravelRevision = travel.revision,
            ambient = nil,
            lastDepartureAt = at,
        },
        "mobile_settlement_departure"
    )
    if not ok then return false, reason end
    local groups = PNC.AbstractGroups
    local traversal = PNC.AbstractTraversal
    local group = groups and groups.FindByFactionID
        and groups.FindByFactionID(faction.id) or nil
    if group then
        local live = groups.HasLiveMembers
            and groups.HasLiveMembers(group) == true
        local hadLiveMembers = live == true
        group.mobileAmbient = false
        group.ambientObjective = nil
        if live and PNC.Presence and PNC.Presence.Abstract then
            for _, npcID in ipairs(group.memberIds or {}) do
                local record = PNC.Registry and PNC.Registry.Get
                    and PNC.Registry.Get(npcID) or nil
                if record and record.alive ~= false then
                    PNC.Presence.Abstract(
                        record, "mobile_settlement_departure")
                end
            end
            live = groups.HasLiveMembers
                and groups.HasLiveMembers(group) == true
            if not live and groups.RefreshLOD then
                groups.RefreshLOD(group, at)
            end
        elseif PNC.AbstractGroupManagerInternal
            and PNC.AbstractGroupManagerInternal.Touch
        then
            PNC.AbstractGroupManagerInternal.Touch(
                group,
                "mobile_settlement_departure"
            )
        end
        if not live and group.state == "TRAVELING" then
            -- A street-roaming abstract group may already be moving toward
            -- its current road sample. Settlement travel supersedes that
            -- ambient leg, so capture its current live member centroid (if
            -- just abstracted) or in-flight journey coordinates before clearing.
            local synced = hadLiveMembers
                and type(groups.SyncLocationFromMembers) == "function"
                and groups.SyncLocationFromMembers(group)
            if not synced and type(group.journey) == "table" and type(group.location) == "table" then
                local jx = tonumber(group.journey.x)
                local jy = tonumber(group.journey.y)
                local jz = math.floor((tonumber(group.journey.z) or tonumber(group.location.z) or 0) + 0.5)
                if jx and jy then
                    local loc = group.location
                    local lx = tonumber(loc.x)
                    local ly = tonumber(loc.y)
                    local lz = math.floor((tonumber(loc.z) or 0) + 0.5)
                    local dx = lx and (jx - lx) or math.huge
                    local dy = ly and (jy - ly) or math.huge
                    if (dx * dx + dy * dy) > 1 or jz ~= lz then
                        group.location = {
                            id = loc.id,
                            type = loc.type,
                            name = loc.name,
                            x = jx,
                            y = jy,
                            z = jz,
                        }
                    end
                end
            end
            group.targetLocation = nil
            if groups.SetState then
                groups.SetState(group, "ARRIVED", at, at)
            else
                group.state = "ARRIVED"
            end
        elseif not live and type(groups.SyncLocationFromMembers) == "function" then
            -- If members walked away before this departure and LOD was already
            -- abstracted (or skipped RefreshLOD), ensure group.location matches.
            if groups.SyncLocationFromMembers(group)
                and PNC.AbstractGroupManagerInternal
                and PNC.AbstractGroupManagerInternal.Touch
            then
                PNC.AbstractGroupManagerInternal.Touch(
                    group,
                    "mobile_settlement_departure_origin"
                )
            end
        end
        if not live and not (group.location
            and group.location.id == location.id)
        then
            if not traversal or not traversal.Begin then
                return false, "traversal_unavailable"
            end
            local started, startReason = traversal.Begin(
                group,
                location,
                at
            )
            if not started then return false, startReason end
        end
    end
    return true, "mobile_settlement_departed", mobile
end

local function markDepartureAttempt(faction, at)
    return Factions.UpdateMobileGroup(
        faction.id,
        { lastDepartureAt = at },
        "mobile_settlement_departure_roll"
    )
end

function Director.PumpDepartures(at, budget)
    if not H.Authority() then return 0 end
    at = H.WorldAge(at)
    budget = math.max(1, math.floor(tonumber(budget) or 12))
    local moved = 0
    local day = H.DepartureDay(at)
    local dayStart = day * 24
    local chance = H.DepartureChance()
    local factionIDs = {}
    for factionID, faction in pairs(
        Factions.Registry and Factions.Registry.byID or {}
    ) do
        if faction.status == "active" and Factions.IsMobileGroup(faction)
            and (
                H.IsPlayerRoamStreetPool
                    and H.IsPlayerRoamStreetPool(faction.mobile)
                or H.IsStreetRoaming(faction)
                    and faction.mobile.pathMode
                        ~= Constants.MOBILE_PATH_PLAYER
                    and finite(faction.mobile.lastDepartureAt, -1)
                        < dayStart
            )
        then
            factionIDs[#factionIDs + 1] = factionID
        end
    end
    PCUtil.sort(factionIDs, sortIDsAsc)
    for _, factionID in ipairs(factionIDs) do
        local faction = Factions.Get(factionID)
        if faction
            and H.IsPlayerRoamStreetPool
            and H.IsPlayerRoamStreetPool(faction.mobile)
        then
            if moved < budget and H.RollPlayerRoam then
                local ok = H.RollPlayerRoam(faction, at)
                if ok then moved = moved + 1 end
            end
        elseif faction and H.IsStreetRoaming(faction)
            and faction.mobile.pathMode
                ~= Constants.MOBILE_PATH_PLAYER
        then
            local roll = H.DailyDepartureRoll(factionID, day)
            if roll < chance then
                -- A daily departure budget is an execution cap, not a reason
                -- to consume a faction's once-per-day chance. Leave overflow
                -- candidates untouched so later groups are not permanently
                -- starved by sorted iteration order.
                if moved < budget then
                    local target = H.ResolveSettlementDepartureTarget(faction)
                    local ok = target
                        and Director.StartSettlementTravel(
                            factionID, target, at
                        ) or false
                    if ok then moved = moved + 1 end
                    if not ok then markDepartureAttempt(faction, at) end
                end
            else
                markDepartureAttempt(faction, at)
            end
        end
    end
    return moved
end

return Director
