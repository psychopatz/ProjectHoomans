-- Server-side canonical name lookup and identity response projection.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Presentation = {}
local DeterministicContent = PNC.DeterministicContent
if type(DeterministicContent) ~= "table" then
    local ok, loaded = pcall(require,
        "PsychopatzCore/Content/PsychopatzDeterministicContent"
    )
    if ok and type(loaded) == "table" then DeterministicContent = loaded end
end

local function clean(value)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

function Presentation.Clean(value)
    return clean(value)
end

function Presentation.PlayerName(player, context)
    local record = context and context.characterUUID
        and PNC.PlayerCharacters
        and PNC.PlayerCharacters.GetRegistryRecord
        and PNC.PlayerCharacters.GetRegistryRecord(context.characterUUID)
        or nil
    local name = clean(record and record.displayName)
    if name == "" then
        name = clean(record and record.identity
            and record.identity.displayName)
    end
    if record then
        local forename = clean(record.forename)
        local surname = clean(record.surname)
        if forename ~= "" or surname ~= "" then
            local composed = forename
            if surname ~= "" then
                composed = composed .. (composed ~= "" and " " or "")
                    .. surname
            end
            name = composed
        end
    end
    if name == "" and player and player.getDescriptor then
        local descriptor = player:getDescriptor()
        local forename = descriptor and descriptor.getForename
            and clean(descriptor:getForename()) or ""
        local surname = descriptor and descriptor.getSurname
            and clean(descriptor:getSurname()) or ""
        if forename ~= "" or surname ~= "" then
            name = forename
            if surname ~= "" then
                name = name .. (name ~= "" and " " or "") .. surname
            end
        end
    end
    if name == "" and player and player.getDisplayName then
        name = clean(player:getDisplayName())
    end
    return clean(name)
end

function Presentation.PlayerIdentitySeed(player, context)
    context = type(context) == "table" and context or {}
    return tostring(context.characterUUID or context.entityKey
        or player and player.getUsername and player:getUsername()
        or "player")
end

local function npcName(record)
    local identity = record and record.identity
    local name = clean(identity and identity.displayName
        or record and (record.displayName or record.name))
    if name ~= "" then return name end
    if record then
        local forename = clean(record.forename)
        local surname = clean(record.surname)
        if forename ~= "" then
            return forename .. (surname ~= "" and " " or "") .. surname
        end
        return surname
    end
    return ""
end

local function npcNickname(record)
    local identity = record and record.identity or nil
    local nickname = clean(identity and identity.nickname)
    if nickname ~= "" then return nickname end
    if PNC.IdentityNames
        and type(PNC.IdentityNames.ResolveNickname) == "function"
    then
        local survivor = identity and identity.survivor or {}
        local isFemale = identity and identity.isFemale
        if isFemale == nil and record then isFemale = record.isFemale end
        local resolved = clean(PNC.IdentityNames.ResolveNickname(
            survivor and survivor.forename,
            identity and identity.seed or record and record.identitySeed,
            {
                isFemale = isFemale,
                version = PNC.IdentityNames.NICKNAME_GENERATOR_VERSION,
            }
        ))
        if resolved ~= "" then return resolved end
    end
    return clean(string.match(npcName(record), "^(%S+)") or "")
end

local function displayName(record, nicknameKnown)
    local full = npcName(record)
    local nickname = nicknameKnown and npcNickname(record) or ""
    if full ~= "" and nickname ~= "" then
        return full .. " (" .. nickname .. ")"
    end
    return full ~= "" and full or nickname
end

local function firstName(value)
    value = clean(value)
    return string.match(value, "^(%S+)") or value
end

local function localized(key, fallback, ...)
    local translation = PNC.Translation
    if translation and type(translation.TrFormat) == "function" then
        return translation.TrFormat(key, fallback, ...)
    end
    return fallback
end

function Presentation.BuildResponse(
    record, truthful, introduction, playerName, disclosureSucceeded,
    disclosedName
)
    if truthful then
        local name = clean(disclosedName)
        if name == "" then name = displayName(record, false) end
        local playerFirst = firstName(playerName)
        if name == "" and introduction then
            local introduced = clean(introduction)
            local extracted = string.match(introduced, "^[Ii]'m%s+(.+)%.$")
            name = clean(extracted or "")
        end
        if disclosureSucceeded == true and name ~= ""
            and playerFirst ~= ""
        then
            local fallback = "Okay " .. playerFirst
                .. ", nice to meet you. I'm " .. name .. "."
            local key = "UI_PNC_Conversation_Semantic_IdentityExchangeConfirmed"
            return localized(key, fallback, playerFirst, name), key,
                { playerFirst, name }
        end
        if playerFirst ~= "" then
            local fallback = "Okay " .. playerFirst
                .. ", nice to meet you."
            local key = "UI_PNC_Conversation_Semantic_IdentityExchangeConfirmedUnnamed"
            return localized(key, fallback, playerFirst), key,
                { playerFirst }
        end
        return localized(
        "conversation.content.semantic.tool_reply.ask_name.unnamed.1.neutral.01",
        "You want to know my name? Give me a second."
    ), "conversation.content.semantic.tool_reply.ask_name.unnamed.1.neutral.01", nil
    end
    local key = "UI_PNC_Conversation_Identity_FalseName"
    return localized(key, "That isn't your exact name. Don't lie to me."),
        key, nil
end

function Presentation.ResolveClaim(
    player, request, record, truthful, verifiedPlayerName, relationship
)
    local introduction
    local disclosureSucceeded = false
    local disclosedName
    if truthful and clean(verifiedPlayerName) ~= "" then
        local knowledge = PNC.NPCKnowledgeAPI
        if knowledge and type(knowledge.DiscloseForPlayer) == "function" then
            relationship = type(relationship) == "table" and relationship or {}
            local familiarity = tonumber(
                relationship.familiarity or relationship.familiarityValue
            ) or 0
            local fullIdentity = familiarity >= 25
            local topicID = fullIdentity
                and "identity_full_name" or "identity_nickname"
            local disclosure = knowledge.DiscloseForPlayer(player, {
                npcID = request.npcID,
                topicID = topicID,
                requestID = request.requestID .. ":" .. topicID,
                conversationToken = request.args.conversationToken
                    or request.args.token,
                origin = "semantic_identity_claim",
                verifiedIdentityClaim = true,
                traderConversation = tostring(request.args.origin or "")
                    == "trader_conversation",
            })
            disclosureSucceeded = type(disclosure) == "table"
                and disclosure.accepted == true
            if disclosureSucceeded then
                local snapshot = disclosure.snapshot or {}
                local identity = snapshot.identity or {}
                if fullIdentity then
                    disclosedName = npcName(record)
                    local nickname = identity.nickname
                    if nickname and tostring(nickname) ~= "" then
                        disclosedName = disclosedName .. " ("
                            .. tostring(nickname) .. ")"
                    end
                else
                    disclosedName = tostring(identity.nickname
                        or npcNickname(record) or "")
                    if disclosedName == "" then
                        disclosedName = firstName(npcName(record))
                    end
                end
                local commands = PNC.PlayerKnowledgeCommands
                local internal = commands and commands.Internal or nil
                if fullIdentity
                    and internal
                    and type(internal.IntroductionText) == "function"
                then
                    introduction = internal.IntroductionText(request.npcID)
                elseif internal and type(internal.NicknameText) == "function" then
                    introduction = internal.NicknameText(request.npcID)
                end
            end
        end
    end
    return Presentation.BuildResponse(
        record,
        truthful,
        introduction,
        verifiedPlayerName,
        disclosureSucceeded,
        disclosedName
    )
end

function Presentation.ResolveEvasion(player, request)
    local variants = {
        {
            key = "UI_PNC_Conversation_Identity_Evasion_Rude_1",
            fallback = "That's a rude way to answer.",
        },
        {
            key = "UI_PNC_Conversation_Identity_Evasion_Rude_2",
            fallback = "If you want my help, show some basic courtesy.",
        },
        {
            key = "UI_PNC_Conversation_Identity_Evasion_Rude_3",
            fallback = "Fine. Keep your name to yourself, then.",
        },
    }
    local index = 1
    if DeterministicContent
        and type(DeterministicContent.Index) == "function"
    then
        index = DeterministicContent.Index(
            request and request.context and request.context.saveSeed,
            Presentation.PlayerIdentitySeed(player, request and request.context),
            "projecthoomans.identity.evasion",
            #variants,
            tostring(request and request.npcID or "")
        ) or 1
    end
    local selected = variants[index] or variants[1]
    local okAI, ActorIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzActorIntro")
    if okAI and type(ActorIntro) == "table" and type(ActorIntro.Compose) == "function" then
        local composed = ActorIntro.Compose({
            actorID = tostring(request and request.npcID or ""),
            kind = "identity_evasion",
            socialStyle = request and request.context and request.context.socialStyle or nil,
        })
        if composed and type(composed.reply) == "string" and composed.reply ~= "" then
            return composed.reply, selected.key, nil
        end
    end
    return localized(selected.key, selected.fallback), selected.key, nil
end

return Presentation
