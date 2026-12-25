if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.AbstractGroups = PNC.AbstractGroups or {}
PNC.AbstractGroupManagerInternal =
    PNC.AbstractGroupManagerInternal or {}

local Groups = PNC.AbstractGroups
local H = PNC.AbstractGroupManagerInternal
local Store = PNC.HoomansWorldView
local Types = PNC.AbstractWorldTypes
local Config = PNC.DirectorConfig
local Locations = PNC.AbstractLocations
local Core = PNC.Core
local Const = PNC.Const

Groups.Metrics = Groups.Metrics or { profileInvalidations = 0 }

function H.Authority()
    return Core and Core.IsAuthority and Core.IsAuthority() == true
end

function H.Touch(group, reason)
    group.revision = (tonumber(group.revision) or 0) + 1
    local adapter = PNC.CoreSurvivorWorldAdapter
    if adapter and adapter.CommitGroup then
        local canonical, syncReason = adapter.CommitGroup(
            group,
            reason or "pnc_group_touched"
        )
        if not canonical then
            Groups.LastCoreSyncError = tostring(
                syncReason or "core_group_sync_failed"
            )
            if Core and Core.LogWarn then
                Core.LogWarn(
                    "Core group sync failed id="
                    .. tostring(group.id)
                    .. " reason=" .. Groups.LastCoreSyncError
                )
            end
        else
            Groups.LastCoreSyncError = nil
        end
    end
    Store.Touch(reason)
end

function H.GroupTypeForFaction(faction)
    local archetypeID = faction and faction.archetypeID
    if archetypeID == "looter" then return "LOOTER" end
    if archetypeID == "refugee" then return "REFUGEE" end
    if archetypeID == "settler" then return "SETTLEMENT_PARTY" end
    if PNC.FactionArchetypes
        and PNC.FactionArchetypes.HasCapability
        and PNC.FactionArchetypes.HasCapability(
            archetypeID, "commercial")
    then
        return "TRADER"
    end
    return "WANDERER"
end

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function H.MemberIDs(faction)
    local output = {}
    local coreReg = PsychopatzCore and PsychopatzCore.Actors
        and PsychopatzCore.Actors.DefaultRegistry or nil
    for npcID, present in pairs(faction and faction.memberIDs or {}) do
        if present == true then
            local record = PNC.Registry and PNC.Registry.Get(npcID) or nil
            if record then
                if record.alive ~= false then
                    output[#output + 1] = npcID
                end
            elseif coreReg and type(coreReg.Get) == "function" then
                local actor = coreReg:Get(npcID)
                if type(actor) == "table" and actor.alive ~= false then
                    local status = string.lower(tostring(actor.status or actor.state or "active"))
                    if status ~= "dead" and status ~= "deceased" and status ~= "removed" then
                        output[#output + 1] = npcID
                    end
                end
            end
        end
    end
    PC_Util.sort(output, compareStringAsc)
    return output
end

function H.MemberSignature(ids)
    return table.concat(ids or {}, "|")
end

function Groups.Get(groupID)
    Store.EnsureLoaded()
    return Store.Registry.groupsByID[tostring(groupID or "")]
end

local function compareByIdAsc(a, b) return a.id < b.id end

function Groups.List()
    Store.EnsureLoaded()
    local output = {}
    for _, group in pairs(Store.Registry.groupsByID) do
        output[#output + 1] = group
    end
    PC_Util.sort(output, compareByIdAsc)
    return output
end

function Groups.FindByFactionID(factionID)
    Store.EnsureLoaded()
    for _, group in pairs(Store.Registry.groupsByID) do
        if group.factionId == factionID then return group end
    end
    return nil
end

function Groups.FindByMember(npcID)
    local target = tostring(npcID or "")
    if target == "" then return nil end
    Store.EnsureLoaded()
    for _, group in pairs(Store.Registry.groupsByID) do
        local members = group.memberIds
        if type(members) == "table" then
            for i = 1, #members do
                if tostring(members[i] or "") == target then
                    return group
                end
            end
        end
    end
    return nil
end

function Groups.Create(spec)
    if not H.Authority() then return nil, "not_authority" end
    Store.EnsureLoaded()
    local group = Types.NormalizeGroup(spec, spec and spec.id)
    if not group then return nil, "invalid_group" end
    if spec and spec.allowEmpty ~= true
        and group.homeCommunityId == nil
        and #(group.memberIds or {}) == 0
    then
        return nil, "group_members_required"
    end
    if Store.Registry.groupsByID[group.id] then
        return Store.Registry.groupsByID[group.id], "existing"
    end
    Store.Registry.groupsByID[group.id] = group
    if PNC.AbstractBehaviorProfile and PNC.AbstractBehaviorProfile.Build then
        PNC.AbstractBehaviorProfile.Build(group)
    end
    H.Touch(group, "group_created")
    Locations.Arrive(group, Store.WorldAgeHours(), 0)
    Store.Emit("GROUP_CREATED", { groupId = group.id })
    return group, "created"
end

