-- Client-side relationship and identity projection for farewell flavor.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}

require "PNC/ConvoEngine/PNC_SemanticAddressResolver"
local FarewellRole = require "PNC/ConvoEngine/Dialogue/FarewellRole"
local AddressResolver = PNC.ConvoEngine
    and PNC.ConvoEngine.AddressResolver
    or require "PNC/ConvoEngine/PNC_SemanticAddressResolver"

local Context = PNC.Conversation.FarewellContext or {}
PNC.Conversation.FarewellContext = Context
local Addressing = PNC.ConvoEngine.AddressResolver

local function clean(value, fallback)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value ~= "" and value or fallback
end

local function call(object, method)
    if not object or type(object[method]) ~= "function" then return nil end
    local ok, value = pcall(object[method], object)
    return ok and value or nil
end

function Context.ResolveSocialRole(spec)
    return FarewellRole.ResolveFromSpec(spec)
end

local function nameParts(fullName, firstName)
    fullName = clean(fullName, "Survivor")
    firstName = clean(firstName, string.match(fullName, "^(%S+)"))
    return fullName, firstName
end

function Context.Build(spec, role, npcID)
    local source = spec and spec.context or {}
    local entry = source.entry or {}
    local snapshot = entry.snapshot or {}
    local player = source.player or getSpecificPlayer and getSpecificPlayer(0)
    local state = PNC.Network and PNC.Network.ClientState or {}
    local playerContext = state.playerContext or {}
    local npcName = source.npcName or entry.displayName
        or snapshot.displayName or snapshot.name or npcID
    local identityKnown = false
    local identity = PNC.NPCIdentityPresentation
    if identity and type(identity.GetName) == "function" then
        local ok, resolved = pcall(identity.GetName, entry)
        if ok and clean(resolved, nil) then npcName = resolved end
    end
    if identity and type(identity.IsNameKnown) == "function" then
        identityKnown = identity.IsNameKnown(entry) == true
    end
    local address = AddressResolver.Resolve({
        target = entry,
        identityKnown = identityKnown,
        knownName = identityKnown and npcName or nil,
        relationshipKind = source.conversationRelationshipID
            or source.relationshipState or role,
        familiarity = source.familiarity,
        tone = source.tone or source.beatTone,
        persona = source.persona or source.personaStyle,
        seed = npcID,
        language = source.language,
        recentAddresses = source.recentAddresses
            or state.semanticAddressHistory
            and state.semanticAddressHistory[npcID],
    })
    if not address.known then
        state.semanticAddressHistory = state.semanticAddressHistory or {}
        state.semanticAddressHistory[npcID] =
            state.semanticAddressHistory[npcID] or {}
        AddressResolver.Remember(
            state.semanticAddressHistory[npcID], address
        )
    end
    local npcFull, npcFirst = nameParts(address.address)
    local playerID = clean(
        playerContext.characterUUID or playerContext.playerUUID
            or call(player, "getUsername") or call(player, "getOnlineID"),
        "local-player"
    )
    local playerAddress = Addressing.ResolveForNPC({
        npcID = npcID,
        npcIdentitySeed = Addressing.ResolveNPCSeed(entry, npcID),
        player = player,
        playerContext = playerContext,
        playerUUID = playerID,
        playerNameKnown = source.playerNameKnown,
        isFemale = source.playerIsFemale,
        relationshipKind = source.conversationRelationshipID
            or source.relationshipState or role or source.socialRole
            or source.npcType,
        tone = source.tone or source.beatTone,
        persona = source.persona or source.personaStyle,
        familiarity = source.familiarity,
        state = state,
    })
    return {
        npcID = npcID,
        npcType = role,
        socialRole = role,
        relationshipState = source.conversationRelationshipID
            or source.relationshipState or role,
        player = playerAddress.addressName,
        playerName = playerAddress.addressName,
        playerAddressName = playerAddress.addressName,
        playerFullName = playerAddress.fullName,
        playerFirstName = playerAddress.firstName,
        playerSurname = playerAddress.surname,
        playerLastName = playerAddress.lastName,
        playerNameKnown = playerAddress.known,
        playerIsFemale = playerAddress.isFemale,
        playerNicknameID = playerAddress.nicknameID,
        npcIdentitySeed = Addressing.ResolveNPCSeed(entry, npcID),
        npcName = npcFull,
        npcFullName = npcFull,
        npcFirstName = npcFirst,
        npcAddress = address.address,
        npcAddressID = address.id,
        npcIdentityKnown = address.known,
        playerUUID = playerID,
    }, player, playerID
end

return Context
