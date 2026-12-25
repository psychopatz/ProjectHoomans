-- Identity, faction, and portrait projection for Conversation definitions.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

local Conversation = PNC.Conversation
local Context = {}
local Addressing = PNC.ConvoEngine.AddressResolver
local IdentityPresentation = PNC.NPCIdentityPresentation
local AddressResolver = PNC.ConvoEngine
    and PNC.ConvoEngine.AddressResolver
    or require "PNC/ConvoEngine/PNC_SemanticAddressResolver"

if type(Addressing) ~= "table"
    or type(Addressing.ResolveForNPC) ~= "function"
then
    pcall(require, "PNC/ConvoEngine/PNC_SemanticAddressResolver")
    Addressing = PNC.ConvoEngine.AddressResolver
end
if type(IdentityPresentation) ~= "table"
    or type(IdentityPresentation.GetFact) ~= "function"
    or type(IdentityPresentation.IsNameKnown) ~= "function"
then
    pcall(require, "PNC/Knowledge/PNC_NPCIdentityPresentation")
    IdentityPresentation = PNC.NPCIdentityPresentation
end

local function systemText(key)
    return PsychopatzCore.Conversation.Text.Resolve({
        key = key,
    })
end

local function cleanName(value)
    value = type(value) == "string" and value or nil
    if not value then return nil end
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value ~= "" and value or nil
end

local function nameParts(fullName, firstName, lastName)
    fullName = cleanName(fullName)
    firstName = cleanName(firstName)
    lastName = cleanName(lastName)
    if not firstName and fullName then
        firstName = string.match(fullName, "^(%S+)")
    end
    if not lastName and fullName then
        lastName = string.match(fullName, "^%S+%s+(.+)$")
    end
    if not fullName then
        fullName = table.concat({ firstName or "", lastName or "" }, " ")
        fullName = cleanName(fullName)
    end
    return fullName, firstName, lastName
end

local function npcIdentity(entry, projection, displayedName)
    if IdentityPresentation
        and type(IdentityPresentation.GetIdentityParts) == "function"
    then
        local parts = IdentityPresentation.GetIdentityParts(entry)
        if type(parts) == "table" and parts.level ~= "unknown" then
            return parts.fullName, parts.firstName, parts.surname,
                parts.displayName
        end
    end
    local snapshot = projection and projection.snapshot
        or entry and entry.snapshot or {}
    local record = entry and entry.record or {}
    local identity = snapshot.identity or record.identity or {}
    local survivor = identity.survivor or snapshot.survivor
        or record.survivor or {}
    return nameParts(
        displayedName,
        survivor.forename or snapshot.forename or record.forename,
        survivor.surname or snapshot.surname or record.surname
    )
end

local function resolvePlayerSelfLabel(player, playerContext)
    playerContext = type(playerContext) == "table" and playerContext or {}
    local full = cleanName(playerContext.fullName or playerContext.displayName)
    if full then return full end
    local fn = cleanName(playerContext.firstName or playerContext.forename)
    local ln = cleanName(playerContext.lastName or playerContext.surname)
    if fn then return ln and (fn .. " " .. ln) or fn end
    if player then
        if type(player.getDescriptor) == "function" then
            local okD, desc = pcall(player.getDescriptor, player)
            if okD and desc then
                local dfn = type(desc.getForename) == "function" and cleanName(desc:getForename()) or nil
                local dln = type(desc.getSurname) == "function" and cleanName(desc:getSurname()) or nil
                if dfn then return dln and (dfn .. " " .. dln) or dfn end
            end
        end
        if type(player.getFullName) == "function" then
            local okN, val = pcall(player.getFullName, player)
            if okN and cleanName(val) then return cleanName(val) end
        end
        if type(player.getDisplayName) == "function" then
            local okN, val = pcall(player.getDisplayName, player)
            if okN and cleanName(val) then return cleanName(val) end
        end
        if type(player.getUsername) == "function" then
            local okN, val = pcall(player.getUsername, player)
            if okN and cleanName(val) then return cleanName(val) end
        end
    end
    return nil
end

local function isColonistOrBonded(entry, npcID, clientState)
    local snap = entry and type(entry.snapshot) == "table" and entry.snapshot or {}
    local rec = entry and type(entry.record) == "table" and entry.record or {}
    if entry and (entry.recruited == true or entry.colonist == true or entry.colonyOwned == true or entry.ownedByPlayer == true) then
        return true
    end
    if snap.recruited == true or snap.colonist == true or snap.colonyOwned == true or snap.ownerUsername ~= nil then
        return true
    end
    if rec.recruited == true or rec.colonist == true or rec.colonyOwned == true or rec.ownerUsername ~= nil then
        return true
    end
    local rel = clientState and clientState.conversationRelationships
        and clientState.conversationRelationships[tostring(npcID or "")] or nil
    if type(rel) == "table" and type(rel.bond) == "table"
        and tostring(rel.bond.class or "none") ~= "none"
    then
        return true
    end
    return false
end

local function visibleIdentityArguments(
    entry,
    player,
    projection,
    clientState,
    npcName,
    npcKnown,
    npcID
)
    local stranger = systemText("UI_PsychopatzConversation_Identity_Stranger")
    local playerContext = clientState and clientState.playerContext or {}
    local playerSelfLabel = resolvePlayerSelfLabel(player, playerContext)
    local knownByRelation = isColonistOrBonded(entry, npcID, clientState)
    local playerAddress = Addressing.ResolveForNPC({
        npcID = npcID,
        npcIdentitySeed = Addressing.ResolveNPCSeed(entry, npcID),
        player = player,
        playerContext = playerContext,
        playerUUID = playerContext.characterUUID or playerContext.playerUUID,
        playerNameKnown = knownByRelation and true or nil,
        relationshipKind = entry and (
            entry.relationshipKind or entry.relationshipCategory
                or entry.relationshipState or entry.socialRole
                or entry.npcType or entry.tacticalClass
        ) or nil,
        tone = entry and (entry.tone or entry.beatTone) or nil,
        persona = entry and (entry.persona or entry.personaStyle) or nil,
        familiarity = entry and entry.familiarity or nil,
        state = clientState,
    })
    local npcFull, npcFirst, npcLast, npcDisplay = npcIdentity(
        entry, projection, npcName
    )
    local address = AddressResolver.Resolve({
        target = entry,
        identityKnown = npcKnown,
        knownName = npcKnown and (npcDisplay or npcFull) or nil,
        relationshipKind = entry and (
            entry.relationshipKind or entry.relationshipCategory
        ),
        familiarity = entry and entry.familiarity,
        tone = entry and (entry.tone or entry.beatTone),
        persona = entry and (entry.persona or entry.personaStyle),
        seed = npcID,
        recentAddresses = clientState and clientState.semanticAddressHistory
            and clientState.semanticAddressHistory[npcID] or nil,
    })
    if clientState and not address.known then
        clientState.semanticAddressHistory =
            clientState.semanticAddressHistory or {}
        clientState.semanticAddressHistory[npcID] =
            clientState.semanticAddressHistory[npcID] or {}
        AddressResolver.Remember(
            clientState.semanticAddressHistory[npcID], address
        )
    end
    -- Addressing is a social-language projection.  It must never overwrite
    -- the identity fields consumed by speaker headers and name placeholders.
    -- Unknown NPCs therefore remain Stranger in the GUI even when the spoken
    -- line uses mate, pal, bro, or another contextual address.
    if not address.known then
        npcFull = nil
        npcFirst = nil
        npcLast = nil
        npcDisplay = stranger
    end
    return {
        playerSelfLabel = playerSelfLabel,
        playerName = playerAddress.addressName,
        playerAddressName = playerAddress.addressName,
        playerFullName = playerAddress.fullName or stranger,
        playerFirstName = playerAddress.firstName or stranger,
        playerLastName = playerAddress.lastName or "",
        playerSurname = playerAddress.surname or "",
        playerNameKnown = playerAddress.known,
        playerIsFemale = playerAddress.isFemale,
        playerNicknameID = playerAddress.nicknameID,
        npcName = npcDisplay or npcFull or stranger,
        npcFullName = npcFull or stranger,
        npcFirstName = npcFirst or npcDisplay or stranger,
        npcLastName = npcLast or "",
        npcSurname = npcLast or "",
        npcAddress = address.address,
        npcAddressID = address.id,
        npcIdentityKnown = address.known,
    }
end

local function roleLabel(value)
    value = tostring(value or "")
    local output = {}
    local capitalize = true
    for index = 1, #value do
        local character = string.sub(value, index, index)
        if character == "_" then
            output[#output + 1] = " "
            capitalize = true
        else
            if capitalize then
                character = string.upper(character)
                capitalize = false
            end
            output[#output + 1] = character
        end
    end
    return table.concat(output)
end

Conversation.FormatRoleLabel = roleLabel

local function factionPresentation(entry)
    local faction = IdentityPresentation.GetFaction(entry)
    if type(faction) ~= "table" then return nil end
    local name = tostring(faction.name or "")
    local role = roleLabel(faction.role or faction.rank)
    if name == "" and type(faction.banner) ~= "table" then return nil end
    return {
        name = name ~= "" and name or nil,
        role = role ~= "" and role or nil,
        id = faction.id,
        banner = faction.banner,
        color = faction.color,
    }
end

local function _compareSort1(left, right)
    return tostring(left) < tostring(right)
end

local function stablePortraitSignature(value, depth)
    local keys = {}
    local parts = {}
    local index
    local key
    depth = tonumber(depth) or 0
    if type(value) ~= "table" then return tostring(value or "") end
    if depth > 4 then return "[depth]" end
    for key, _ in pairs(value) do keys[#keys + 1] = key end
    PC_Util.sort(keys, _compareSort1)
    for index = 1, #keys do
        key = keys[index]
        parts[#parts + 1] = tostring(key) .. "="
            .. stablePortraitSignature(value[key], depth + 1)
    end
    return "{" .. table.concat(parts, ";") .. "}"
end

local ClientPortraitSpec = require "PNC/UI/PNC_ClientPortraitSpec"

local function portraitSpec(entry)
    local built = ClientPortraitSpec.Build(entry, {
        id = entry and entry.id or nil,
        snapshot = entry and entry.snapshot or nil,
        record = entry and entry.record or nil,
        faceOnly = true,
        includeCurrentClothing = true,
        clothingMode = "current",
    })
    if built then return built end
    return {
        id = entry and entry.id,
        identitySeed = 1,
        isFemale = false,
        preferDescriptor = true,
        faceOnly = true,
        includeCurrentClothing = true,
        clothingMode = "current",
        appearance = {},
        equipment = { worn = {} },
    }
end

local function identityProjection(entry)
    local npcID = tostring(entry and entry.id or "debug-npc")
    local clientState = PNC.Network and PNC.Network.ClientState or {}
    local projection = clientState.npcPresentations
        and clientState.npcPresentations[npcID] or nil
    local verifiedDisclosures = clientState.identityDisclosureVerified
    local verifiedDisclosure = verifiedDisclosures
        and verifiedDisclosures[npcID] or nil
    local playerContext = clientState.playerContext or {}
    local identityClaimVerified = type(verifiedDisclosure) == "table"
        and verifiedDisclosure.verified == true
        and tostring(verifiedDisclosure.characterUUID or "")
            == tostring(playerContext.characterUUID or "")
    local verifiedIdentityLevel = identityClaimVerified
        and verifiedDisclosure.identityLevel or nil
    local identityParts = IdentityPresentation.GetIdentityParts
        and IdentityPresentation.GetIdentityParts(entry) or {}
    local learnedName = IdentityPresentation.GetFact(entry, "identity.name")
        or IdentityPresentation.GetFact(entry, "identity.full_name")
    local identityKnown = IdentityPresentation.IsNameKnown(entry)
    local storedName = identityClaimVerified
        and tostring(verifiedDisclosure.displayName or "") or ""
    local knownName = identityParts.level ~= "unknown"
        and identityParts.displayName or nil
    knownName = storedName ~= "" and storedName
        or knownName
        or learnedName and learnedName.value
        or projection and projection.displayName
    -- Every candidate must be a real name. A descriptor without a usable value
    -- and the server's own "Unknown survivor" projection are both placeholders,
    -- and rendering either as a learned name produces a plate that claims the
    -- player was told something they were not.
    if knownName ~= nil
        and IdentityPresentation.IsPlaceholderName
        and IdentityPresentation.IsPlaceholderName(tostring(knownName))
    then
        knownName = nil
    end
    if (knownName == nil or tostring(knownName) == "") and identityKnown
        and IdentityPresentation.GetKnownName
    then
        knownName = IdentityPresentation.GetKnownName(entry)
    end
    -- A verified name exchange is one way to know an NPC, but not the only
    -- one: player-scoped knowledge (including lifelong family/friend facts)
    -- must also make the speaker's identity visible.
    local state = (identityKnown or identityClaimVerified) and knownName
        and tostring(knownName) ~= "" and "known"
        or "unknown"
    local identityLevel = identityParts.level
    if verifiedIdentityLevel then
        identityLevel = verifiedIdentityLevel
    elseif learnedName and learnedName.value then
        identityLevel = "full_name"
    elseif knownName and identityLevel == "unknown" then
        identityLevel = "nickname"
    end
    if projection then
        projection.identityLevel = identityLevel
        projection.identity = identityParts
    end
    if projection and not identityClaimVerified then
        -- Older saves may contain an identity fact learned through the
        -- premature disclosure route. It is not proof of a verified exchange.
        projection.canAskName = true
    end
    local name = state == "known"
        and tostring(knownName)
        or systemText("UI_PsychopatzConversation_Identity_Stranger")
    return state, name, projection, clientState, identityClaimVerified
end

Context.FactionPresentation = factionPresentation
Context.IdentityProjection = identityProjection
Context.PortraitSpec = portraitSpec
Context.VisibleIdentityArguments = visibleIdentityArguments

return Context
