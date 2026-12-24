-- Project Hoomans adapter for the Core Radio OS Contacts provider.
-- Discovery remains the authority for names, phases and call requests;
-- this module only translates the bounded client snapshot into Core rows.

PNC = PNC or {}

local loaded, OS = pcall(require,
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS")
if not loaded or type(OS) ~= "table"
    or type(OS.RegisterContactProvider) ~= "function"
then
    return nil
end

local ClientState = PNC.Network and PNC.Network.ClientState or {}
local Presentation = PNC.WorldDiscoveryPresentation
local PROVIDER_ID = "projecthoomans:contacts"
local ACTION_ID = "projecthoomans:call_contact"
local MAX_CONTACTS = 64
local MAX_PAGE_SIZE = 12
local snapshotRequestStarted = false

local function T(key, fallback)
    local translation = PNC.Translation
    if translation and type(translation.GetKey) == "function" then
        return translation.GetKey(key, fallback)
    end
    return fallback or key or ""
end

local function currentSnapshot()
    local snapshot = ClientState.worldDiscovery
    return type(snapshot) == "table" and snapshot or nil
end

local function rowsFromSnapshot(snapshot)
    local rows = {}
    local entities = snapshot and snapshot.entities or {}
    if type(entities) ~= "table" then return rows end
    for _, entity in ipairs(entities) do
        if #rows >= MAX_CONTACTS then break end
        local kind = tostring(entity.kind or "")
        local entityID = tostring(entity.entityID or "")
        if kind ~= "" and entityID ~= "" then
            local title = tostring(entity.name or entityID)
            if Presentation and Presentation.SignalName then
                title = Presentation.SignalName(entity)
            end
            local status = tostring(entity.phaseName or entity.phase or "unknown")
            if Presentation and Presentation.Phase then
                status = Presentation.Phase(entity.phaseName or entity.phase)
            end
            rows[#rows + 1] = {
                id = kind .. ":" .. entityID,
                title = title,
                status = status,
                actions = {
                    {
                        id = ACTION_ID,
                        label = T("UI_PNC_DiscoveryCall",
                            "Call / triangulate"),
                    },
                },
                capabilities = {
                    kind = kind,
                    entityID = entityID,
                    approximate = entity.approximate == true,
                },
            }
        end
    end
    return rows
end

local function requestInitialSnapshot()
    if snapshotRequestStarted or currentSnapshot() then return end
    if PNC.Client and PNC.Client.RequestWorldDiscovery then
        snapshotRequestStarted = true
        PNC.Client.RequestWorldDiscovery("snapshot")
    end
end

local function listContacts(_, page)
    local snapshot = currentSnapshot()
    if not snapshot then requestInitialSnapshot() end
    local rows = rowsFromSnapshot(snapshot)
    page = type(page) == "table" and page or {}
    local offset = math.max(0, math.floor(tonumber(page.offset) or 0))
    local limit = math.max(1, math.min(MAX_PAGE_SIZE,
        math.floor(tonumber(page.limit) or MAX_PAGE_SIZE)))
    local contacts = {}
    for index = offset + 1, math.min(#rows, offset + limit) do
        contacts[#contacts + 1] = rows[index]
    end
    return {
        contacts = contacts,
        total = #rows,
        revision = snapshot and snapshot.revision or 0,
    }
end

local function splitContactID(contactID)
    local value = tostring(contactID or "")
    local kind, entityID = string.match(value, "^([^:]+):(.+)$")
    if not kind or not entityID then return nil, nil end
    return kind, entityID
end

local function resolveContactSpeakerEntry(entity)
    if type(entity) ~= "table" then return nil end
    local cs = PNC.Network and PNC.Network.ClientState or nil
    local snaps = cs and (cs.npcSnapshots or cs.snapshots) or nil
    local leaderID = tostring(entity.leaderNPCID or entity.leaderActorID or entity.npcID or "")
    local factionID = tostring(entity.factionID or "")
    if leaderID ~= "" then
        if type(snaps) == "table" and type(snaps[leaderID]) == "table" then
            return snaps[leaderID]
        end
        if PNC.Registry and type(PNC.Registry.Get) == "function" then
            local rec = PNC.Registry.Get(leaderID)
            if type(rec) == "table" then return rec end
        end
        return {
            id = leaderID,
            name = tostring(entity.name or leaderID),
            factionID = factionID ~= "" and factionID or nil,
        }
    end
    if factionID ~= "" and type(snaps) == "table" then
        for _, snap in pairs(snaps) do
            if type(snap) == "table" and snap.alive ~= false
                and tostring(snap.factionID or (snap.affiliation and snap.affiliation.factionID) or "") == factionID
            then
                return snap
            end
        end
    end
    return nil
end

local function openContactRadioConversation(entity, freqKhz, sig)
    local entry = resolveContactSpeakerEntry(entity)
    if not entry then return false, "contact_speaker_unavailable" end
    local conv = PNC.Conversation
    if not conv or type(conv.OpenRadio) ~= "function" then
        return false, "radio_conversation_unavailable"
    end
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    local host, reason = conv.OpenRadio(entry, player, {
        channelFreqKhz = freqKhz,
        signalInfo = sig,
    })
    return host ~= nil, reason
end

local function findSnapshotEntity(kind, entityID)
    local snapshot = currentSnapshot()
    local entities = snapshot and snapshot.entities or {}
    for i = 1, #entities do
        local e = entities[i]
        if type(e) == "table"
            and tostring(e.kind or "") == tostring(kind)
            and tostring(e.entityID or "") == tostring(entityID)
        then
            return e
        end
    end
    return nil
end

local function invokeContact(_, contactID, actionID)
    if tostring(actionID or "") ~= ACTION_ID then
        return false, "action_unsupported"
    end
    local kind, entityID = splitContactID(contactID)
    if not kind or not entityID then return false, "invalid_contact" end
    local entity = findSnapshotEntity(kind, entityID)
    if entity then
        local opened = openContactRadioConversation(entity, nil, nil)
        if opened then
            if PNC.Client and PNC.Client.RequestWorldDiscovery then
                pcall(PNC.Client.RequestWorldDiscovery, "call_contact", {
                    kind = kind,
                    entityID = entityID,
                })
            end
            return true, "radio_conversation_opened"
        end
    end
    if not PNC.Client or not PNC.Client.RequestWorldDiscovery then
        return false, "discovery_service_unavailable"
    end
    local sent, payload = PNC.Client.RequestWorldDiscovery("call_contact", {
        kind = kind,
        entityID = entityID,
    })
    if sent == false then return false, payload or "request_failed" end
    return true, payload
end

local definition = {
    id = PROVIDER_ID,
    ownerModID = "ProjectHoomans",
    order = 20,
    isAvailable = function()
        return PNC.Client and PNC.Client.RequestWorldDiscovery ~= nil
    end,
    list = listContacts,
    invoke = invokeContact,
    onRefresh = function()
        snapshotRequestStarted = false
    end,
}

if OS.UnregisterContactProvider then OS.UnregisterContactProvider(PROVIDER_ID) end
OS.RegisterContactProvider(definition)

-- Unified Radio OS SignalProvider for discovered ProjectHoomans settlements and
-- mobile groups so hailing their channel (`CAL`) opens the exact same Core
-- radio-anchored conversation UI (`PsychopatzCore.Conversation.Inline`) as DT.
local freqLoaded, Frequencies = pcall(require,
    "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies")
if not freqLoaded or type(Frequencies) ~= "table" then
    Frequencies = PsychopatzCore and PsychopatzCore.RadioFrequencies or nil
end
local contactFreqCache = {}

local function listHoomansContactSignals()
    local snapshot = currentSnapshot()
    if not snapshot then
        requestInitialSnapshot()
        return {}
    end
    local entities = snapshot.entities or {}
    if #entities == 0 then return {} end
    local ids = {}
    local byID = {}
    for i = 1, math.min(#entities, MAX_CONTACTS) do
        local e = entities[i]
        local kind = tostring(e and e.kind or "")
        local entityID = tostring(e and e.entityID or "")
        if kind ~= "" and entityID ~= "" then
            local key = kind .. ":" .. entityID
            ids[#ids + 1] = key
            byID[key] = e
        end
    end
    if #ids == 0 then return {} end
    local allocated = Frequencies and type(Frequencies.AllocateUnique) == "function"
        and Frequencies.AllocateUnique(ids, {
            minimum = 88.4,
            maximum = 107.8,
            step = 0.2,
            namespace = "projecthoomans:contacts",
            existing = contactFreqCache,
        }) or {}
    local signals = {}
    for i = 1, #ids do
        local key = ids[i]
        local mhz = tonumber(allocated[key])
        if mhz then
            contactFreqCache[key] = mhz
            local entity = byID[key]
            local freqKhz = math.floor(mhz * 1000 + 0.5)
            local title = Presentation and Presentation.SignalName
                and Presentation.SignalName(entity)
                or tostring(entity.name or key)
            signals[#signals + 1] = {
                id = "pnc:contact:" .. key,
                freqKhz = freqKhz,
                persistence = "persistent",
                priority = 90,
                category = "survivor",
                title = title,
                x = tonumber(entity.x),
                y = tonumber(entity.y),
                global = (tonumber(entity.x) == nil or tonumber(entity.y) == nil),
                canSave = true,
                onContact = function(_, _, sig)
                    local opened = openContactRadioConversation(entity, freqKhz, sig)
                    if PNC.Client and PNC.Client.RequestWorldDiscovery then
                        pcall(PNC.Client.RequestWorldDiscovery, "call_contact", {
                            kind = entity.kind,
                            entityID = entity.entityID,
                        })
                    end
                    return opened or true, opened and "radio_conversation_opened" or "contact_called"
                end,
            }
        end
    end
    return signals
end

if type(OS.RegisterSignalProvider) == "function" then
    if OS.UnregisterSignalProvider then
        OS.UnregisterSignalProvider(PROVIDER_ID)
    end
    OS.RegisterSignalProvider({
        id = PROVIDER_ID,
        ownerModID = "ProjectHoomans",
        order = 35,
        list = listHoomansContactSignals,
    })
end

return definition
