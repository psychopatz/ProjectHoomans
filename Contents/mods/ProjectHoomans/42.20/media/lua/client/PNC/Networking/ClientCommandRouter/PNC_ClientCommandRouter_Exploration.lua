local Internal = PNC.Client.Internal
local Const = PNC.Const
local Core = PNC.Core
local ClientState = PNC.Network.ClientState

function Internal.ApplyWorldDiscoverySnapshot(payload)
    if type(payload) ~= "table" then return false end
    local current = ClientState.worldDiscovery
    if current and current.characterUUID and payload.characterUUID
        and tostring(current.characterUUID)
            ~= tostring(payload.characterUUID)
    then current = nil end
    if current and tonumber(payload.revision)
        < (tonumber(current.revision) or 0)
    then return false end
    ClientState.worldDiscovery = payload
    ClientState.lastWorldDiscoveryReceiveAt = Core.Now()
    local contactsUI = PNC.ContactsUI or PNC.WorldDiscoveryUI
    if contactsUI and contactsUI.ReceiveSnapshot then
        contactsUI.ReceiveSnapshot(payload)
    end
    if PNC.RadioDiscoveryPresentation
        and PNC.RadioDiscoveryPresentation.ShowResult
    then
        PNC.RadioDiscoveryPresentation.ShowResult(payload)
    end
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS
    if radioOS and radioOS.EmitContactRefresh then
        radioOS.EmitContactRefresh("projecthoomans:contacts")
    end
    return true
end

local function normalizeClientPolicyEntry(source, existing)
    local cats = PNC.WorldItemCategories
    local out = type(existing) == "table" and existing or {}
    if type(source.categories) == "table" then
        out.categories = cats and cats.NormalizeCategories
            and cats.NormalizeCategories(source.categories) or source.categories
    elseif not out.categories then
        out.categories = cats and cats.Defaults and cats.Defaults(false) or {}
    end
    if type(source.preferences) == "table" then
        out.preferences = {
            containers = source.preferences.containers ~= false,
            floorItems = source.preferences.floorItems ~= false,
            corpses = source.preferences.corpses ~= false,
            allowStealing = source.preferences.allowStealing == true,
            opportunisticScavenge = source.preferences.opportunisticScavenge == true,
        }
    elseif not out.preferences then
        out.preferences = {
            containers = true, floorItems = true, corpses = true,
            allowStealing = false, opportunisticScavenge = false,
        }
    end
    return out
end

function Internal.ApplyScavengeSnapshot(payload)
    if type(payload) ~= "table" then return false end
    if payload.requestFailed == true then
        ClientState.lastScavengeFailure = payload.reason
        return false
    end
    if payload.policyOnly ~= true and payload.categories == nil
        and payload.enabled == nil and payload.preferences == nil
        and payload.npcs == nil
    then
        return true
    end
    ClientState.scavengePolicyByNpc = type(ClientState.scavengePolicyByNpc) == "table"
        and ClientState.scavengePolicyByNpc or {}
    if payload.npcId ~= nil and tostring(payload.npcId) ~= "" then
        local npcId = tostring(payload.npcId)
        local entry = normalizeClientPolicyEntry(payload, ClientState.scavengePolicyByNpc[npcId])
        entry.npcId = npcId
        entry.synced = true
        ClientState.scavengePolicyByNpc[npcId] = entry
        ClientState.scavengePolicyRevision = (tonumber(ClientState.scavengePolicyRevision) or 0) + 1
        ClientState.lastScavengeFailure = nil
        return true
    end
    local current = normalizeClientPolicyEntry(payload, ClientState.scavengePolicy)
    if payload.enabled ~= nil then
        current.enabled = payload.enabled == true
    elseif current.enabled == nil then
        current.enabled = true
    end
    if type(payload.npcs) == "table" then
        for npcId, npcSnap in pairs(payload.npcs) do
            if type(npcSnap) == "table" then
                local id = tostring(npcId)
                local entry = normalizeClientPolicyEntry(npcSnap, ClientState.scavengePolicyByNpc[id])
                entry.npcId = id
                entry.synced = true
                ClientState.scavengePolicyByNpc[id] = entry
            end
        end
    end
    ClientState.scavengePolicy = current
    ClientState.scavengePolicySynced = true
    ClientState.scavengePolicyRevision = (tonumber(ClientState.scavengePolicyRevision) or 0) + 1
    ClientState.lastScavengeFailure = nil
    return true
end

Internal.RegisterServerCommand(Const.CMD_WORLD_DISCOVERY_STATE,
    Internal.ApplyWorldDiscoverySnapshot)
Internal.RegisterServerCommand(Const.CMD_SCAVENGE_STATE,
    Internal.ApplyScavengeSnapshot)

-- Public lifecycle/delivery contract; the owner retains its internal reference.
PNC.Client.ApplyScavengeSnapshot = Internal.ApplyScavengeSnapshot

return PNC.Client
