-- ProjectHoomans declarative social affection definitions.
-- Single source of truth registered onto PsychopatzCore.ConvoEngine.SocialInteractionRegistry
-- and consumed by SocialProvider, LocalResponse, ConversationBridge,
-- Choreography Authority, and CoPresenceService.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path allocations).

local SocialInteractions = require "PsychopatzCore/ConvoEngine/Social/SocialInteractionRegistry"
require "PsychopatzCore/ConvoEngine/Social/SocialCadence"
require "PsychopatzCore/Dialogue/Social/social_acts_love"
require "PsychopatzCore/Dialogue/Social/social_affection"
require "PsychopatzCore/Dialogue/Text/TL/social_affection_tl"

PNC = PNC or {}
PNC.Definitions = PNC.Definitions or {}
PNC.Definitions.SocialAffection = PNC.Definitions.SocialAffection or {}

local Defs = PNC.Definitions.SocialAffection

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

-- Single canonical player-key normalizer shared by LocalResponse_Resolve,
-- SocialProvider, and Input_Actions_Social so client cadence lookups match
-- server PlayerCharacters.GetEntityKey ("player:<account>:<charUUID>") in SP & MP.
function Defs.ResolveCanonicalPlayerKey(context, player)
    context = type(context) == "table" and context or {}
    local pk = type(context.playerKey) == "string" and context.playerKey or nil
    if pk and string.sub(pk, 1, 7) == "player:" then
        return pk
    end
    local ctxPC = type(context.playerContext) == "table" and context.playerContext or nil
    local ctxEK = ctxPC and type(ctxPC.entityKey) == "string" and ctxPC.entityKey or nil
    if ctxEK and string.sub(ctxEK, 1, 7) == "player:" then
        return ctxEK
    end
    local rawUUID = type(context.characterUUID) == "string" and context.characterUUID
        or (type(context.playerUUID) == "string" and context.playerUUID) or nil
    if rawUUID and string.sub(rawUUID, 1, 7) == "player:" then
        return rawUUID
    end
    local netPC = PNC and PNC.Network and PNC.Network.ClientState
        and PNC.Network.ClientState.playerContext or nil
    local netEK = type(netPC) == "table" and type(netPC.entityKey) == "string" and netPC.entityKey or nil
    if netEK and string.sub(netEK, 1, 7) == "player:" then
        return netEK
    end
    local livePlayer = player or context.player
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer())
        or nil
    if livePlayer and PNC and PNC.PlayerCharacters
        and type(PNC.PlayerCharacters.GetEntityKey) == "function"
    then
        local resolved = PNC.PlayerCharacters.GetEntityKey(livePlayer)
        if type(resolved) == "string" and resolved ~= "" then
            return resolved
        end
    end
    if rawUUID and rawUUID ~= "" and rawUUID ~= "unbound" then
        if PNC and PNC.EntityRef and type(PNC.EntityRef.ForPlayerIdentity) == "function" then
            local acc = (livePlayer and type(livePlayer.getUsername) == "function" and livePlayer:getUsername())
                or (ctxPC and ctxPC.accountKey)
                or context.accountKey
                or "local"
            local built = PNC.EntityRef.ForPlayerIdentity(acc, rawUUID)
            if type(built) == "string" and built ~= "" then
                return built
            end
        end
        return rawUUID
    end
    if pk and pk ~= "" then return pk end
    return "player:local"
end

-- Context-smart kiss blueprint picker:
--   * Danger / outdoors / recent combat -> social.kiss_short (quick reassuring peck)
--   * Distressed / injured / sad / grieving -> social.kiss_forehead
--   * Safe camp / indoors / high-bond lover -> social.kiss_long or social.kiss
local function pickKissVariant(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    if ctx.allowLongVariant == false then
        return "social.kiss_short"
    end
    local distressed = ctx.distressed == true
        or ctx.injured == true
        or ctx.panicked == true
        or ctx.grieving == true
        or normLower(ctx.feeling or "") == "sad"
        or normLower(ctx.feeling or "") == "afraid"
    if distressed then
        return "social.kiss_forehead"
    end
    if ctx.inDanger == true or ctx.recentCombat == true or ctx.outdoors == true then
        return "social.kiss_short"
    end
    local approval = tonumber(ctx.approval) or 0
    if approval >= 65 then
        return "social.kiss_long"
    end
    return "social.kiss"
end

function Defs.RegisterAll()
    SocialInteractions.Register("social.hug", {
        id = "social.hug",
        action = "SOCIAL_HUG",
        category = "hug",
        choreographyEvent = "social_hug",
        defaultVariant = "social.hug",
        requiresPhysicalContact = true,
        despiseCutoff = -20,
        allowedBonds = {
            lover = { minApproval = -19 },
            family = { minApproval = -19 },
            friend = { minApproval = -19 },
            none = { minApproval = 35, distressedMinApproval = 15 },
        },
        forbidBonds = { enmity = true },
        memory = {
            type = "affection_hug",
            approval = 3,
            respect = 1,
            familiarity = 2,
            morale = 4,
            saturationMax = 25,
            decayPerDay = 0.12,
            retentionClass = "MEDIUM",
            shareable = false,
        },
        playerRelief = {
            stress = -0.08,
            unhappiness = -6,
            panic = -8,
            cooldownHours = 3.0,
        },
        cadence = {
            windowHours = 2.0,
            baseTolerance = 2,
        },
        aiDirector = {
            allowNpcToNpc = true,
            allowNpcToPlayer = true,
            contexts = { "reunion_12h", "post_combat_relief", "comfort_injured", "grief_support", "quiet_camp" },
            pairCooldownMinutes = 10,
        },
        pools = {
            accept = "social.affection.hug.accept",
            refuse = "social.affection.refuse",
            afterglow = "social.affection.afterglow",
            cancelled = "social.affection.cancelled",
            offerToPlayer = "social.affection.hug.offer",
            witness = "social.affection.witness",
        },
        pill = {
            utteranceKey = "UI_PNC_Conversation_Suggestion_Hug_Utterance",
            utteranceFallback = "Come here, give me a hug.",
            priority = 20,
        },
    }, { owner = "ProjectHoomans", replace = true })

    SocialInteractions.Register("social.kiss_forehead", {
        id = "social.kiss_forehead",
        action = "SOCIAL_KISS_FOREHEAD",
        category = "kiss",
        choreographyEvent = "social_kiss_forehead",
        defaultVariant = "social.kiss_forehead",
        requiresPhysicalContact = true,
        despiseCutoff = -20,
        allowedBonds = {
            lover = { minApproval = -19 },
            family = { minApproval = -19 },
        },
        forbidBonds = { enmity = true },
        memory = {
            type = "affection_comfort",
            approval = 3,
            respect = 1,
            familiarity = 2,
            morale = 4,
            saturationMax = 25,
            decayPerDay = 0.12,
            retentionClass = "MEDIUM",
            shareable = false,
        },
        playerRelief = {
            stress = -0.08,
            unhappiness = -6,
            panic = -10,
            cooldownHours = 3.0,
        },
        cadence = {
            windowHours = 2.0,
            baseTolerance = 2,
        },
        aiDirector = {
            allowNpcToNpc = true,
            allowNpcToPlayer = true,
            contexts = { "comfort_injured", "grief_support", "post_combat_relief", "quiet_camp" },
            pairCooldownMinutes = 10,
        },
        pools = {
            accept = "social.affection.kiss_forehead.accept",
            refuse = "social.affection.refuse",
            afterglow = "social.affection.afterglow",
            cancelled = "social.affection.cancelled",
            offerToPlayer = "social.affection.hug.offer",
            witness = "social.affection.witness",
        },
        pill = {
            utteranceKey = "UI_PNC_Conversation_Suggestion_ForeheadKiss_Utterance",
            utteranceFallback = "Come here - let me kiss your forehead.",
            priority = 18,
        },
    }, { owner = "ProjectHoomans", replace = true })

    SocialInteractions.Register("social.kiss", {
        id = "social.kiss",
        action = "SOCIAL_KISS",
        category = "kiss",
        choreographyEvent = "social_kiss",
        defaultVariant = "social.kiss",
        pickVariant = pickKissVariant,
        requiresPhysicalContact = true,
        despiseCutoff = -20,
        allowedBonds = {
            lover = { minApproval = -19 },
        },
        forbidBonds = { family = true, enmity = true },
        redirectOnForbidBond = { family = "social.kiss_forehead" },
        memory = {
            type = "affection_kiss",
            approval = 4,
            respect = 1,
            familiarity = 2,
            morale = 5,
            saturationMax = 30,
            decayPerDay = 0.10,
            retentionClass = "MEDIUM",
            shareable = false,
        },
        playerRelief = {
            stress = -0.10,
            unhappiness = -8,
            panic = -10,
            cooldownHours = 3.0,
        },
        cadence = {
            windowHours = 2.0,
            baseTolerance = 2,
        },
        aiDirector = {
            allowNpcToNpc = true,
            allowNpcToPlayer = true,
            contexts = { "reunion_12h", "post_combat_relief", "quiet_camp" },
            pairCooldownMinutes = 12,
        },
        pools = {
            accept = "social.affection.kiss.accept",
            refuse = "social.affection.refuse",
            afterglow = "social.affection.afterglow",
            cancelled = "social.affection.cancelled",
            offerToPlayer = "social.affection.kiss.offer",
            witness = "social.affection.witness",
        },
        pill = {
            utteranceKey = "UI_PNC_Conversation_Suggestion_Kiss_Utterance",
            utteranceFallback = "Come here, give me a kiss.",
            priority = 19,
        },
    }, { owner = "ProjectHoomans", replace = true })

    SocialInteractions.Register("social.express_love", {
        id = "social.express_love",
        action = "EXPRESS_LOVE",
        category = "love",
        choreographyEvent = nil,
        requiresPhysicalContact = false,
        allowWhenDespised = true,
        despiseCutoff = -20,
        allowedBonds = {
            lover = { minApproval = -100 },
            family = { minApproval = -100 },
            friend = { minApproval = -100 },
            none = { minApproval = -100 },
        },
        forbidBonds = {},
        memory = {
            type = "affection_love",
            approval = 4,
            respect = 1,
            familiarity = 2,
            morale = 3,
            saturationMax = 25,
            decayPerDay = 0.12,
            retentionClass = "MEDIUM",
            shareable = false,
        },
        cadence = {
            windowHours = 2.0,
            baseTolerance = 2,
        },
        aiDirector = {
            allowNpcToNpc = false,
            allowNpcToPlayer = false,
        },
        pools = {
            accept = "social.act.express_love",
            refuse = "social.act.express_love",
        },
        pill = {
            utteranceKey = "UI_PNC_Conversation_Suggestion_ExpressLove_Utterance",
            utteranceFallback = "I love you.",
            priority = 17,
        },
    }, { owner = "ProjectHoomans", replace = true })

    Defs._registered = true
    return true
end

Defs.RegisterAll()

return Defs
