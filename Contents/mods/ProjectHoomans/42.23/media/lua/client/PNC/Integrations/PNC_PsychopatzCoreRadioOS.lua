-- Project Hoomans adapter for Core Radio OS (Companions + Discovered Contacts)
-- and Core ActorInteraction client opener.
--
-- Reuses PsychopatzCore.RadioOS.RegisterActorChannelSource + PsychopatzCore.ActorInteraction
-- so distant/abstract companions (with mutual radio + real RF EffectiveRange) and
-- discovered settlements/groups share the EXACT same device-anchored Radio OS
-- conversation UI and channel bridge as DynamicTrading (zero split systems).
-- Kahlua2-safe Lua 5.1.

PNC = PNC or {}

local loaded, OS = pcall(require,
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS")
if not loaded or type(OS) ~= "table" then
    return nil
end

local okBridge = pcall(require, "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge")
local okIX, CoreInteraction = pcall(require, "PsychopatzCore/Actors/PsychopatzActorInteraction")

local ClientState = PNC.Network and PNC.Network.ClientState or {}
local Presentation = PNC.WorldDiscoveryPresentation

local COMPANIONS_SOURCE_ID = "projecthoomans:companions"
local CONTACTS_SOURCE_ID = "projecthoomans:contacts"
local CALL_ACTION_ID = "projecthoomans:call_contact"
local HAIL_COMPANION_ACTION_ID = "projecthoomans:hail_companion"
local MAX_CONTACTS = 64
local snapshotRequestStarted = false
local colonyRequestStarted = false

local function T(key, fallback)
    local translation = PNC.Translation
    if translation and type(translation.GetKey) == "function" then
        return translation.GetKey(key, fallback)
    end
    return fallback or key or ""
end

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function currentSnapshot()
    local snapshot = ClientState.worldDiscovery
    return type(snapshot) == "table" and snapshot or nil
end

local function requestInitialSnapshot()
    if snapshotRequestStarted or currentSnapshot() then return end
    if PNC.Client and PNC.Client.RequestWorldDiscovery then
        snapshotRequestStarted = true
        PNC.Client.RequestWorldDiscovery("snapshot")
    end
end

local function requestInitialColonyRoster()
    if colonyRequestStarted then return end
    local snap = ClientState.colonyManagement or ClientState.colonyBase
    if type(snap) == "table" and type(snap.people) == "table" then return end
    if PNC.ColonyManagementClient and type(PNC.ColonyManagementClient.RequestSnapshot) == "function" then
        colonyRequestStarted = true
        pcall(PNC.ColonyManagementClient.RequestSnapshot, nil, { "people" })
    end
end

local function npcHasEquippedRadio(entry)
    if type(entry) ~= "table" then return false end
    if type(entry.radioGear) == "table" and entry.radioGear.equipped == true then
        return true
    end
    local gear = PNC.Equipment and PNC.Equipment.RadioGear or nil
    if gear and type(gear.HasEquipped) == "function" then
        local ok, has = pcall(gear.HasEquipped, entry)
        if ok and has == true then return true end
    end
    return false
end

local function resolveCompanionEntryByID(npcID)
    npcID = tostring(npcID or "")
    if npcID == "" then return nil end
    local snaps = ClientState.npcSnapshots or ClientState.snapshots
    if type(snaps) == "table" and type(snaps[npcID]) == "table" then
        return snaps[npcID]
    end
    local colony = ClientState.colonyManagement or ClientState.colonyBase
    if type(colony) == "table" and type(colony.people) == "table" then
        for i = 1, #colony.people do
            local p = colony.people[i]
            if type(p) == "table" and tostring(p.id or "") == npcID then
                return p
            end
        end
    end
    if PNC.Registry and type(PNC.Registry.Get) == "function" then
        local rec = PNC.Registry.Get(npcID)
        if type(rec) == "table" then return rec end
    end
    return nil
end

local function resolveContactSpeakerEntry(entity)
    if type(entity) ~= "table" then return nil end
    local leaderID = tostring(entity.leaderNPCID or entity.leaderActorID or entity.npcID or "")
    local factionID = tostring(entity.factionID or "")
    if leaderID ~= "" then
        local found = resolveCompanionEntryByID(leaderID)
        if found then return found end
        return {
            id = leaderID,
            name = tostring(entity.name or leaderID),
            factionID = factionID ~= "" and factionID or nil,
        }
    end
    local snaps = ClientState.npcSnapshots or ClientState.snapshots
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

local function openRadioConversation(entry, freqKhz, sigMeta, isCompanion)
    if type(entry) ~= "table" or entry.id == nil then
        return false, "contact_speaker_unavailable"
    end
    local conv = PNC.Conversation
    if not conv or type(conv.OpenRadio) ~= "function" then
        return false, "radio_conversation_unavailable"
    end
    local host, reason = conv.OpenRadio(entry, currentPlayer(), {
        channelFreqKhz = freqKhz,
        signalInfo = sigMeta,
        isCompanion = isCompanion == true,
    })
    return host ~= nil, reason
end

-- Register unified Core ActorInteraction client opener for ProjectHoomans actors
-- (both live and abstract companions/contacts open the exact same device-anchored UI).
if okIX and type(CoreInteraction) == "table"
    and type(CoreInteraction.RegisterClientOpener) == "function"
then
    CoreInteraction.RegisterClientOpener("projecthoomans:actor", {
        ownerMod = "ProjectHoomans",
        priority = 60,
        matches = function(outcome)
            return type(outcome) == "table"
                and (outcome.domain == "projecthoomans:actor" or outcome.policyID == "projecthoomans:actor")
        end,
        open = function(outcome)
            local pd = type(outcome.policyData) == "table" and outcome.policyData or {}
            local npcID = tostring(pd.npcID or outcome.actorID or outcome.targetID or "")
            local entry = resolveCompanionEntryByID(npcID) or {
                id = npcID,
                name = tostring(outcome.displayName or pd.displayName or npcID),
                recruited = pd.isCompanion == true,
            }
            return openRadioConversation(
                entry,
                outcome.channelFreqKhz,
                outcome.signalInfo,
                pd.isCompanion == true or entry.recruited == true
            )
        end,
    })
end

-- Build unified companion list merging MP colonyManagement.people + snapshots + SP registry.
-- Enforces mutual radio requirement: only companions carrying radio gear appear.
local function listRadioCompanions(context)
    requestInitialColonyRoster()
    local player = (context and context.player) or currentPlayer()
    local auth = PNC.ClientCompanionAuthority
    local seen = {}
    local rows = {}

    local function consider(raw)
        if type(raw) ~= "table" or raw.id == nil or raw.alive == false then return end
        local id = tostring(raw.id)
        if id == "" or seen[id] then return end
        local isComp = (raw.recruited == true or raw.colonyOwned == true or raw.followingCurrentPlayer ~= nil)
            or (auth and type(auth.IsCompanion) == "function" and auth.IsCompanion(raw) == true)
        if not isComp then return end
        if player and auth and type(auth.IsOwnedByPlayer) == "function"
            and raw.followingCurrentPlayer == nil
            and auth.IsOwnedByPlayer(raw, player) ~= true
        then
            return
        end
        if not npcHasEquippedRadio(raw) then return end
        seen[id] = true

        local x = tonumber(raw.x) or (type(raw.location) == "table" and tonumber(raw.location.x)) or nil
        local y = tonumber(raw.y) or (type(raw.location) == "table" and tonumber(raw.location.y)) or nil
        local body = PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
            and PNC.Registry.GetLiveZombie(id) or nil
        if body and type(body.getX) == "function" and type(body.getY) == "function" then
            local okX, bx = pcall(body.getX, body)
            local okY, by = pcall(body.getY, body)
            if okX and okY and tonumber(bx) and tonumber(by) then
                x, y = tonumber(bx), tonumber(by)
            end
        end

        local status = "READY"
        local orderKind = type(raw.order) == "table" and tostring(raw.order.kind or "") or tostring(raw.orderKind or "")
        if orderKind == "travel" or tostring(raw.activity or "") == "traveling" then
            status = "EN ROUTE"
        elseif orderKind == "colony_home" or tostring(raw.presenceState or "") == "abstract" then
            status = "AT BASE"
        elseif body ~= nil then
            status = "NEARBY"
        end
        local name = (type(raw.identity) == "table" and raw.identity.displayName)
            or raw.displayName or raw.name or id
        rows[#rows + 1] = {
            id = id,
            actorID = id,
            npcID = id,
            targetID = id,
            title = tostring(name),
            status = status,
            x = x,
            y = y,
            identified = true,
            category = "companion",
            priority = 110,
            actions = {
                {
                    id = HAIL_COMPANION_ACTION_ID,
                    label = T("UI_PNC_RadioHailCompanion", "Hail Companion"),
                },
            },
            capabilities = {
                remote = true,
                talk = true,
                companion = true,
                npcID = id,
                actorID = id,
            },
            _raw = raw,
        }
    end

    -- 1. Colony management snapshot (works identically in SP and Dedicated MP for abstract colonists!)
    local colony = ClientState.colonyManagement or ClientState.colonyBase
    if type(colony) == "table" and type(colony.people) == "table" then
        for i = 1, #colony.people do consider(colony.people[i]) end
    end
    -- 2. Replicated NPC snapshots
    local snaps = ClientState.npcSnapshots or ClientState.snapshots
    if type(snaps) == "table" then
        for _, snap in pairs(snaps) do consider(snap) end
    end
    -- 3. Local SP authority registry fallback
    if PNC.Registry and type(PNC.Registry.Data) == "table" then
        for _, rec in pairs(PNC.Registry.Data) do consider(rec) end
    end
    return rows
end

local function listDiscoveredContacts()
    local snapshot = currentSnapshot()
    if not snapshot then
        requestInitialSnapshot()
        return {}
    end
    local entities = snapshot.entities or {}
    local rows = {}
    for i = 1, math.min(#entities, MAX_CONTACTS) do
        local entity = entities[i]
        local kind = tostring(entity and entity.kind or "")
        local entityID = tostring(entity and entity.entityID or "")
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
                actorID = entity.leaderNPCID or entity.leaderActorID or entity.npcID,
                title = title,
                status = status,
                x = tonumber(entity.x),
                y = tonumber(entity.y),
                category = "survivor",
                priority = 90,
                actions = {
                    {
                        id = CALL_ACTION_ID,
                        label = T("UI_PNC_DiscoveryCall", "Call / triangulate"),
                    },
                },
                capabilities = {
                    kind = kind,
                    entityID = entityID,
                    approximate = entity.approximate == true,
                },
                _entity = entity,
            }
        end
    end
    return rows
end

local function currentWorldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local ok, h = pcall(sig.GetWorldAgeHours)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, h = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    return 0
end

-- Auto-track every recruited/colony colonist carrying a valid equipped walkie-talkie
-- in Core MapTracking under the separated `colonist` category (`pinnedBy = "auto_colonist"`).
-- Drops colonists automatically if they unequip/lose their radio or die.
local function syncAutoColonistTracks(context)
    local tracking = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if not tracking or type(tracking.Pin) ~= "function" or type(tracking.Unpin) ~= "function" then
        return 0
    end
    local rows = listRadioCompanions(context)
    local activeIDs = {}
    for i = 1, #rows do
        local r = rows[i]
        local id = tostring(r.actorID or r.id or "")
        if id ~= "" then
            activeIDs[id] = true
            local freq = OS and OS.ActorBridge and type(OS.ActorBridge.GetFrequencyKhz) == "function"
                and OS.ActorBridge.GetFrequencyKhz(COMPANIONS_SOURCE_ID, r.id) or nil
            tracking.Pin({
                id = id,
                kind = "actor",
                actorID = id,
                category = "colonist",
                pinnedBy = "auto_colonist",
                label = r.title,
                status = r.status,
                x = r.x,
                y = r.y,
                frequencyKhz = freq,
                color = { r = 0.30, g = 0.96, b = 0.58, a = 1.0 },
                expiresAtHours = nil,
            })
        end
    end
    local existing = tracking.ListPins({ pinnedBy = "auto_colonist" })
    for i = 1, #existing do
        local pin = existing[i]
        if pin and not activeIDs[tostring(pin.id or "")] then
            tracking.Unpin(pin.id, { onlyPinnedBy = "auto_colonist" })
        end
    end
    return #rows
end

PNC.SyncAutoColonistTracks = syncAutoColonistTracks

if Events and Events.EveryOneMinute and type(Events.EveryOneMinute.Add) == "function"
    and not PNC._autoColonistTrackHooked
then
    PNC._autoColonistTrackHooked = true
    Events.EveryOneMinute.Add(function()
        pcall(syncAutoColonistTracks, nil)
    end)
end

if okBridge and type(OS.RegisterActorChannelSource) == "function" then
    -- 1. Companions channel source (mutual radio + real RF EffectiveRange)
    OS.RegisterActorChannelSource(COMPANIONS_SOURCE_ID, {
        ownerModID = "ProjectHoomans",
        domain = "projecthoomans:actor",
        order = 15,
        signalOrder = 15,
        contactOrder = 15,
        signalPrefix = "pnc:companion:",
        freqNamespace = "projecthoomans:companions",
        hailActionID = HAIL_COMPANION_ACTION_ID,
        hailActionLabel = T("UI_PNC_RadioHailCompanion", "Hail Companion"),
        enforceRangeInContacts = true,
        isAvailable = function(context)
            return context == nil or context.active ~= false
        end,
        listActors = listRadioCompanions,
        onHail = function(entry, freqKhz, sigMeta)
            if okIX and type(CoreInteraction) == "table"
                and type(CoreInteraction.Request) == "function"
                and CoreInteraction._policies
                and CoreInteraction._policies["projecthoomans:actor"] ~= nil
            then
                return CoreInteraction.Request({
                    domain = "projecthoomans:actor",
                    targetID = entry.id,
                    actorID = entry.actorID or entry.id,
                    npcID = entry.npcID or entry.id,
                    action = "talk",
                    medium = "radio",
                    mode = "radio",
                    displayName = entry.title,
                    channelFreqKhz = freqKhz,
                    signalInfo = sigMeta,
                })
            end
            return openRadioConversation(entry._raw or entry, freqKhz, sigMeta, true)
        end,
        onRefresh = function()
            colonyRequestStarted = false
            pcall(syncAutoColonistTracks, nil)
        end,
    })

    if type(OS.RegisterSquadCheckInHandler) == "function" then
        OS.RegisterSquadCheckInHandler("projecthoomans:squad_checkin", function(context)
            colonyRequestStarted = false
            requestInitialColonyRoster()
            local count = syncAutoColonistTracks(context)
            local player = (context and context.player) or currentPlayer()
            if player and type(player.Say) == "function" then
                local msg = count > 0
                    and string.format("[HAM Roll Call] %d radio-equipped colonist(s) checked in on the map.", count)
                    or "[HAM Roll Call] No colonists responded - make sure they carry a walkie-talkie."
                pcall(player.Say, player, msg)
            end
            return count, count > 0 and string.format("ROLL CALL: %d OK", count) or "NO RADIO SQUAD"
        end)
    end

    -- 2. Discovered settlements & mobile groups channel source
    OS.RegisterActorChannelSource(CONTACTS_SOURCE_ID, {
        ownerModID = "ProjectHoomans",
        domain = "projecthoomans:actor",
        order = 35,
        signalOrder = 35,
        contactOrder = 20,
        signalPrefix = "pnc:contact:",
        freqNamespace = "projecthoomans:contacts",
        hailActionID = CALL_ACTION_ID,
        hailActionLabel = T("UI_PNC_DiscoveryCall", "Call / triangulate"),
        isAvailable = function()
            return PNC.Client and PNC.Client.RequestWorldDiscovery ~= nil
        end,
        listActors = listDiscoveredContacts,
        onHail = function(entry, freqKhz, sigMeta, context)
            local entity = entry._entity
            local opened = false
            if entity then
                local speakerEntry = resolveContactSpeakerEntry(entity)
                if speakerEntry then
                    opened = openRadioConversation(speakerEntry, freqKhz, sigMeta, false) == true
                end
                local tracking = PsychopatzCore and PsychopatzCore.MapTracking or nil
                local Signals = OS and OS.Signals or nil
                local pinID = tostring(entry.actorID or entry.id or "")
                if tracking and type(tracking.Pin) == "function" and pinID ~= ""
                    and tonumber(entry.x) ~= nil and tonumber(entry.y) ~= nil
                then
                    local isHam = Signals and type(Signals.IsHamContext) == "function" and Signals.IsHamContext(context) == true
                    local dur = type(tracking.GetRadioTrackingDurationHours) == "function"
                        and tracking.GetRadioTrackingDurationHours(isHam) or 2.0
                    local exp = dur and (currentWorldAgeHours() + dur) or nil
                    tracking.Pin({
                        id = pinID,
                        kind = entry.actorID and "actor" or "waypoint",
                        actorID = entry.actorID,
                        category = "survivor",
                        pinnedBy = "radio_locate",
                        label = entry.title,
                        status = entry.status,
                        x = entry.x,
                        y = entry.y,
                        frequencyKhz = freqKhz,
                        expiresAtHours = exp,
                    })
                end
                if PNC.Client and PNC.Client.RequestWorldDiscovery then
                    pcall(PNC.Client.RequestWorldDiscovery, "call_contact", {
                        kind = entity.kind,
                        entityID = entity.entityID,
                    })
                end
            end
            return opened or true, opened and "radio_conversation_opened" or "contact_called"
        end,
        onInvoke = function(entry, actionID, freqKhz, sigMeta)
            if tostring(actionID or "") ~= CALL_ACTION_ID then
                return false, "action_unsupported"
            end
            local entity = entry._entity
            if not entity then return false, "invalid_contact" end
            local speakerEntry = resolveContactSpeakerEntry(entity)
            local opened = speakerEntry and openRadioConversation(speakerEntry, freqKhz, sigMeta, false) == true
            if PNC.Client and PNC.Client.RequestWorldDiscovery then
                local sent, payload = PNC.Client.RequestWorldDiscovery("call_contact", {
                    kind = entity.kind,
                    entityID = entity.entityID,
                })
                if opened then return true, "radio_conversation_opened" end
                if sent == false then return false, payload or "request_failed" end
                return true, payload
            end
            return opened == true, opened and "radio_conversation_opened" or "discovery_service_unavailable"
        end,
        onRefresh = function()
            snapshotRequestStarted = false
        end,
    })
end

-- Register ProjectHoomans plug-ins on Core PsychopatzCore.RadioIncomingCall
-- (companion SOS + courier delivery check-in) so companions can ring the
-- player's walkie-talkie / Base HAM using the single shared Core pipeline.
local okInc, IncomingCalls = pcall(require, "PsychopatzCore/Radio/PsychopatzRadioIncomingCall")
if okInc and type(IncomingCalls) == "table" and type(IncomingCalls.RegisterCallType) == "function"
    and not PNC._radioIncomingCallTypesRegistered
then
    PNC._radioIncomingCallTypesRegistered = true
    local function resolveCompanionCallLabel(call)
        local npcID = tostring(call.actorID or call.targetID or "")
        local entry = npcID ~= "" and resolveCompanionEntryByID(npcID) or nil
        if type(entry) == "table" then
            local nm = (type(entry.identity) == "table" and entry.identity.displayName)
                or entry.displayName or entry.name
            if nm and tostring(nm) ~= "" then return tostring(nm) end
        end
        return tostring(call.callerLabel or "Companion")
    end
    local function resolveCompanionCallFreq(call)
        local npcID = tostring(call.actorID or call.targetID or "")
        if npcID ~= "" and OS and OS.ActorBridge and type(OS.ActorBridge.GetFrequencyKhz) == "function" then
            return OS.ActorBridge.GetFrequencyKhz(COMPANIONS_SOURCE_ID, npcID)
        end
        return nil
    end
    local function openCompanionIncomingCall(call)
        local npcID = tostring(call.actorID or call.targetID or "")
        local entry = (npcID ~= "" and resolveCompanionEntryByID(npcID)) or {
            id = npcID,
            name = tostring(call.callerLabel or "Companion"),
            recruited = true,
        }
        return openRadioConversation(entry, tonumber(call.freqKhz), nil, true) == true
    end

    IncomingCalls.RegisterCallType("pnc.courier_completed", {
        priority = 55,
        ringDurationSec = 22,
        ringIntervalMs = 2800,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        resolveCallerLabel = resolveCompanionCallLabel,
        resolveFrequencyKhz = resolveCompanionCallFreq,
        buildConversation = function(call)
            return openCompanionIncomingCall(call)
        end,
    })

    IncomingCalls.RegisterCallType("pnc.companion_sos", {
        priority = 100,
        ringDurationSec = 30,
        ringIntervalMs = 1900,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        resolveCallerLabel = resolveCompanionCallLabel,
        resolveFrequencyKhz = resolveCompanionCallFreq,
        buildConversation = function(call)
            local nav = PsychopatzCore and PsychopatzCore.MapTrackingNavigator or nil
            if nav and type(nav.NavigateTo) == "function" and call.actorID then
                pcall(nav.NavigateTo, call.actorID)
            end
            return openCompanionIncomingCall(call)
        end,
    })
end

return {
    companionsSourceID = COMPANIONS_SOURCE_ID,
    contactsSourceID = CONTACTS_SOURCE_ID,
}
