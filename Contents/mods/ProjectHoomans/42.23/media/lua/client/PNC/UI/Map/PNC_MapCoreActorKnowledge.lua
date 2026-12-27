-- Project Hoomans adapter for the provider-neutral Core actor-map hover.
-- Core owns the hover lifecycle and card; Hoomans contributes only its
-- learned-identity cache, request transport, and earlier portrait projection.

require "PNC/Knowledge/PNC_NPCIdentityPresentation"
local ClientPortraitSpec = require "PNC/UI/PNC_ClientPortraitSpec"

local SurvivorWorldClient = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local Hover = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"

PNC = PNC or {}
local Identity = PNC.NPCIdentityPresentation

local function actorIDFor(entryOrID)
    local value = type(entryOrID) == "table"
        and (entryOrID.actorID or entryOrID.id or entryOrID.npcId)
        or entryOrID
    return tostring(value or "")
end

local function portraitSpec(entry)
    return ClientPortraitSpec.Build(entry, {
        faceOnly = true,
        includeCurrentClothing = true,
        clothingMode = "current",
        coreFallback = SurvivorWorldClient
            and SurvivorWorldClient.GetPortraitSpec or nil,
    })
end

local function knowledge(entryOrID)
    local actorID = actorIDFor(entryOrID)
    local state = PNC.Network and PNC.Network.ClientState or nil
    local presentation = state and state.npcPresentations
        and state.npcPresentations[actorID] or nil
    local knownName = Identity
        and type(Identity.GetKnownName) == "function"
        and Identity.GetKnownName(actorID) or nil
    local faction = Identity
        and type(Identity.GetFaction) == "function"
        and Identity.GetFaction(actorID) or nil
    local factionName = faction and faction.name or nil
    local identityParts = Identity
        and type(Identity.GetIdentityParts) == "function"
        and Identity.GetIdentityParts(actorID) or {}
    local nameKnown = identityParts.level ~= "unknown"
        and identityParts.displayName ~= nil
        or knownName ~= nil and knownName ~= ""
    return {
        -- The learned identity API is the authority. A stale presentation
        -- row can remain `unknown` while the name fact has already arrived.
        -- Do not make Core wait for another unrelated presentation refresh.
        state = nameKnown and "known"
            or presentation and presentation.state or "unknown",
        pending = not nameKnown and presentation
            and presentation.knowledgePending == true or false,
        nameKnown = nameKnown,
        identity = {
            displayName = identityParts.fullName,
            fullName = identityParts.fullName,
            forename = identityParts.firstName,
            surname = identityParts.surname,
            nickname = identityParts.nickname,
        },
        knownIdentity = identityParts,
        knownName = nameKnown and identityParts.displayName or knownName,
        nicknameKnown = identityParts.nickname ~= nil,
        knownNickname = identityParts.nickname,
        surnameKnown = identityParts.surname ~= nil,
        knownSurname = identityParts.surname,
        factionKnown = faction ~= nil,
        factionID = faction and (faction.factionID or faction.id) or nil,
        factionName = factionName,
        revision = presentation
            and tonumber(presentation.knowledgeRevision) or 0,
    }
end

local function requestKnowledge(actorID)
    local client = PNC.Client
    if not client or type(client.RequestNPCKnowledge) ~= "function" then
        return false, "pnc_knowledge_unavailable"
    end
    return client.RequestNPCKnowledge(actorID)
end

local function submitIdentityClaim(actorID, options)
    local client = PNC.Client
    if not client or type(client.SubmitSemanticIdentity) ~= "function" then
        return false, "pnc_identity_submit_unavailable"
    end
    options = type(options) == "table" and options or {}
    local targetID = tostring(options.sourceActorID or actorID or "")
    if targetID == "" then return false, "invalid_npc_id" end
    return client.SubmitSemanticIdentity(targetID, options)
end

local function requestDisclosure(actorID, topicID, options)
    local client = PNC.Client
    if not client or type(client.RequestNPCKnowledgeTopic) ~= "function" then
        return false, "pnc_disclosure_unavailable"
    end
    options = type(options) == "table" and options or {}
    local targetID = tostring(options.sourceActorID or actorID or "")
    if targetID == "" then return false, "invalid_npc_id" end
    return client.RequestNPCKnowledgeTopic(targetID, topicID, options)
end

local function generateAlias(source)
    local aliasMod = PNC.IdentityAlias
        or (PNC.ConvoEngine and PNC.ConvoEngine.IdentityAlias)
        or nil
    if not aliasMod then
        local ok, loaded = pcall(require, "PNC/Core/Identity/PNC_IdentityAlias")
        if ok and type(loaded) == "table" then aliasMod = loaded end
    end
    if aliasMod and type(aliasMod.Generate) == "function" then
        local ok, value = pcall(aliasMod.Generate, source)
        if ok and type(value) == "string" and value ~= "" then
            return value
        end
    end
    return nil
end

local function context(entry)
    local actorID = actorIDFor(entry)
    local presentation = PNC.FactionPresentation
        and type(PNC.FactionPresentation.Resolve) == "function"
        and PNC.FactionPresentation.Resolve(entry) or nil
    local faction = Identity
        and type(Identity.GetFaction) == "function"
        and Identity.GetFaction(actorID) or nil
    local knownName = Identity
        and type(Identity.GetKnownName) == "function"
        and Identity.GetKnownName(actorID) or nil
    return {
        name = knownName or "Stranger",
        factionID = faction and (faction.factionID or faction.id) or nil,
        factionName = faction and (faction.name or faction.factionName) or "",
        factionRole = faction and (faction.role or faction.rank) or "",
        factionPresentation = faction and presentation or nil,
        presence = entry and entry.presenceState,
        provider = entry and entry.provider,
        providerState = entry and entry.providerState,
    }
end

local function submitReferral(sourceActorID, subjectActorID, facts, options)
    local client = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if client and type(client.SubmitReferral) == "function" then
        return client.SubmitReferral(sourceActorID, subjectActorID, facts, options)
    end
    return false, "core_referral_unavailable"
end

local Adapter = {
    getPortraitSpec = portraitSpec,
    getContext = context,
    get = knowledge,
    request = requestKnowledge,
    submitIdentityClaim = submitIdentityClaim,
    requestDisclosure = requestDisclosure,
    submitReferral = submitReferral,
    generateAlias = generateAlias,
}

if SurvivorWorldClient
    and type(SurvivorWorldClient.RegisterActorKnowledgeProvider)
        == "function"
then
    SurvivorWorldClient.RegisterActorKnowledgeProvider(
        "ProjectHoomans", Adapter)
    -- DTLive and DTAbstract project the same PNC knowledge under their provider IDs.
    SurvivorWorldClient.RegisterActorKnowledgeProvider(
        "DTLive", Adapter)
    SurvivorWorldClient.RegisterActorKnowledgeProvider(
        "DTAbstract", Adapter)
end

if Hover and type(Hover.RegisterProvider) == "function" then
    Hover.RegisterProvider("ProjectHoomans", Adapter)
end

-- Live <-> Abstract coordinate & portrait provider for Core MapTracking.
-- Keeps physically spawned (LIVE) colonists, survivors, and DTLive traders
-- updating smoothly at body coordinates and seamlessly hands back to abstract
-- colony/snapshot/Core-projected coordinates when dematerialized.
local okMT, CoreMapTracking = pcall(require, "PsychopatzCore/World/PsychopatzMapTracking")
if okMT and type(CoreMapTracking) == "table" and type(CoreMapTracking.RegisterMetadataProvider) == "function" then
    CoreMapTracking.RegisterMetadataProvider("ProjectHoomans:Actor", {
        priority = 80,
        resolve = function(pin, resolved)
            if type(pin) ~= "table" or pin.kind ~= "actor" then return nil end
            local id = tostring(pin.actorID or pin.id or "")
            if id == "" then return nil end

            local x, y, z, presence = nil, nil, nil, nil
            local reg = PNC.Registry
            -- 1. Live physical body always wins (exact frame-accurate position)
            if reg and type(reg.GetLiveZombie) == "function" then
                local okB, body = pcall(reg.GetLiveZombie, id)
                if okB and body then
                    local dead = type(body.isDead) == "function" and select(2, pcall(body.isDead, body)) == true
                    if not dead and type(body.getX) == "function" and type(body.getY) == "function" then
                        local okX, bx = pcall(body.getX, body)
                        local okY, by = pcall(body.getY, body)
                        local okZ, bz = type(body.getZ) == "function" and pcall(body.getZ, body) or true, 0
                        if okX and okY and tonumber(bx) ~= nil and tonumber(by) ~= nil then
                            x, y, z, presence = tonumber(bx), tonumber(by), tonumber(bz) or 0, "live"
                        end
                    end
                end
            end

            -- 2. Replicated MP client snapshots & colony management people (when not already live)
            local state = PNC.Network and PNC.Network.ClientState or nil
            local snap = state and ((type(state.npcSnapshots) == "table" and state.npcSnapshots[id])
                or (type(state.snapshots) == "table" and state.snapshots[id])) or nil
            if x == nil and type(snap) == "table" and tonumber(snap.x) ~= nil and tonumber(snap.y) ~= nil then
                x, y, z = tonumber(snap.x), tonumber(snap.y), tonumber(snap.z) or 0
                presence = tostring(snap.presenceState or (snap.materialized and "live" or "abstract"))
            end
            if x == nil and state then
                local colony = state.colonyManagement or state.colonyBase
                if type(colony) == "table" and type(colony.people) == "table" then
                    for i = 1, #colony.people do
                        local p = colony.people[i]
                        if type(p) == "table" and tostring(p.id or "") == id then
                            local lx = tonumber(p.x) or (type(p.location) == "table" and tonumber(p.location.x))
                            local ly = tonumber(p.y) or (type(p.location) == "table" and tonumber(p.location.y))
                            if lx and ly then
                                x, y, z = lx, ly, tonumber(p.z) or 0
                                presence = tostring(p.presenceState or "abstract")
                            end
                            break
                        end
                    end
                end
            end
            if x == nil and reg and type(reg.Get) == "function" then
                local okR, rec = pcall(reg.Get, id)
                if okR and type(rec) == "table" and tonumber(rec.x) ~= nil and tonumber(rec.y) ~= nil then
                    x, y, z, presence = tonumber(rec.x), tonumber(rec.y), tonumber(rec.z) or 0, "abstract"
                end
            end

            local pSpec = nil
            if not (type(resolved) == "table" and type(resolved.portraitSpec) == "table") then
                local okP, spec = pcall(portraitSpec, resolved and resolved.actorEntry or { id = id, actorID = id })
                if okP and type(spec) == "table" then pSpec = spec end
            end

            if x == nil and pSpec == nil then return nil end
            local patch = { portraitSpec = pSpec }
            -- Only overwrite coords if we found a live body OR if higher-priority provider didn't already supply live coords
            if x ~= nil and (presence == "live" or (type(resolved) ~= "table" or resolved.presence ~= "live")) then
                patch.x = x
                patch.y = y
                patch.z = z
                patch.presence = presence
            end
            return patch
        end,
    })
end

-- Mirror Core-confirmed actor knowledge snapshots into PNC client presentation
-- state so world nametags, portraits, and dossiers stay synchronized.
local coreKnowledgeClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient
if coreKnowledgeClient and type(coreKnowledgeClient.Subscribe) == "function"
    and not Adapter._coreKnowledgeSubscribed
then
    Adapter._coreKnowledgeSubscribed = true
    coreKnowledgeClient.Subscribe(function(actorID, snapshot, sourceActorID)
        if type(snapshot) ~= "table" then return end
        if snapshot.nameKnown ~= true and snapshot.roleKnown ~= true then return end
        local key = tostring(sourceActorID or actorID or "")
        if key == "" then return end
        local state = PNC.Network and PNC.Network.ClientState or nil
        if not state then return end
        state.npcPresentations = state.npcPresentations or {}
        local pres = state.npcPresentations[key] or { npcID = key }
        if snapshot.nameKnown == true then
            pres.state = "known"
            pres.displayName = snapshot.knownName or pres.displayName
            pres.canAskName = false
        end
        if snapshot.roleKnown == true then
            pres.roleKnown = true
            pres.knownRoleID = snapshot.knownRoleID
            pres.knownRoleLabel = snapshot.knownRoleLabel
        end
        pres.knowledgePending = false
        pres.knowledgeRevision = tonumber(snapshot.revision) or pres.knowledgeRevision or 1
        state.npcPresentations[key] = pres
    end)
end

return Adapter
