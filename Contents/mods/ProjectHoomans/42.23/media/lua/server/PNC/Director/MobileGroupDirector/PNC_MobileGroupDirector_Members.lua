if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.MobileGroupDirector = PNC.MobileGroupDirector or {}
PNC.MobileGroupDirectorInternal = PNC.MobileGroupDirectorInternal or {}

local Director = PNC.MobileGroupDirector
local H = PNC.MobileGroupDirectorInternal
local Constants = PNC.FactionConstants
local CommunityConstants = PNC.CommunityConstants
local Factions = PNC.Factions
local Resolver = PNC.CommunitySiteResolver
local Core = PNC.Core
local Const = PNC.Const

function H.FactionMembersAreAbstract(faction)
    local hasMember = false
    local coreProvider = PNC.Persistence and PNC.Persistence.CoreProvider or nil
    for npcID, _ in pairs(faction.memberIDs or {}) do
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(npcID) or nil
        if record and record.alive ~= false then
            hasMember = true
            local live = PNC.Registry.GetLiveZombie
                and PNC.Registry.GetLiveZombie(record.id) or nil
            if live or record.presenceState == Const.PRESENCE_LIVE then
                return false, "mobile_group_live"
            end
        elseif not record
            and coreProvider
            and type(coreProvider.IsAliveCoreActor) == "function"
            and coreProvider.IsAliveCoreActor(npcID, PsychopatzCore)
        then
            hasMember = true
        end
    end
    return hasMember, hasMember and "abstract" or "no_members"
end

function H.SetRecordAtSite(record, point, site, faction, mobile)
    if record and record.orderSpec
        and tostring(record.orderSpec.kind or "")
            == tostring(Const.ORDER_FOLLOW or "follow")
    then
        -- Mobile-group relocation cannot displace a durable Follow Me order.
        return false, "FOLLOWING_PLAYER"
    end
    local order = H.MobileOrder(faction, mobile, site)
    record.x = point.x
    record.y = point.y
    record.z = point.z
    record.anchorX = site.home.x
    record.anchorY = site.home.y
    record.anchorZ = site.home.z
    record.runtime = record.runtime or {}
    record.runtime.target = nil
    record.runtime.attackAction = nil
    record.runtime.roaming = nil
    if PNC.OrderSystem and PNC.OrderSystem.SetOrder then
        PNC.OrderSystem.SetOrder(record, order)
    else
        record.orderSpec = order
    end
    if PNC.Registry and PNC.Registry.MarkDirty then
        PNC.Registry.MarkDirty(record, "mobile_group_relocation")
    end
    if PNC.Network and PNC.Network.BroadcastRecord then
        PNC.Network.BroadcastRecord(record, "mobile_group_relocation")
    end
end

local function compareSortEntry1(left, right)
    return tostring(left.id) < tostring(right.id)
end

function H.ActiveMembers(faction)
    local output = {}
    for npcID, _ in pairs(faction.memberIDs or {}) do
        local record = PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(npcID) or nil
        if record and record.alive ~= false then
            output[#output + 1] = record
        end
    end
    PC_Util.sort(output, compareSortEntry1)
    return output
end

function H.BuildMobileState(site, mode, at, previous, moved, controlMode,
    mobilityIntent)
    local interval = tonumber(previous and previous.relocationHours)
        or Constants.MOBILE_GROUP_RELOCATION_HOURS
    local relocationCount = tonumber(previous
        and previous.relocationCount) or 0
    local revision = tonumber(previous and previous.revision) or 0
    local playerRoam = previous and H.Copy(previous.playerRoam) or nil
    if mode == Constants.MOBILE_PATH_PLAYER then
        playerRoam = playerRoam or {
            phase = Constants.MOBILE_PLAYER_ROAM_PHASE_APPROACH,
            area = nil,
            untilAt = 0,
            lastArrivalAt = 0,
            lastRollDay = -1,
        }
    else
        playerRoam = nil
    end
    if moved == true then relocationCount = relocationCount + 1 end
    return {
        active = true,
        pathMode = mode,
        controlMode = controlMode
            or previous and previous.controlMode
            or mode == Constants.MOBILE_PATH_PLAYER
                and Constants.MOBILE_CONTROL_STRATEGIC
            or Constants.MOBILE_CONTROL_AMBIENT,
        strategicTarget = previous and H.Copy(previous.strategicTarget)
            or nil,
        ambient = previous and H.Copy(previous.ambient) or nil,
        activity = previous and previous.activity
            or Constants.MOBILE_ACTIVITY_STREET_ROAMING,
        travel = previous and H.Copy(previous.travel) or nil,
        pendingSettlementArrival = previous
            and H.Copy(previous.pendingSettlementArrival) or nil,
        visit = previous and H.Copy(previous.visit) or nil,
        mobilityIntent = mobilityIntent
            or previous and previous.mobilityIntent or nil,
        settlementHistory = previous
            and H.Copy(previous.settlementHistory) or {},
        playerRoam = playerRoam,
        lastDepartureAt = previous and previous.lastDepartureAt or -1,
        site = site,
        lastMovedAt = at,
        nextMoveAt = at + interval,
        relocationHours = interval,
        relocationCount = relocationCount,
        revision = revision + 1,
    }
end
