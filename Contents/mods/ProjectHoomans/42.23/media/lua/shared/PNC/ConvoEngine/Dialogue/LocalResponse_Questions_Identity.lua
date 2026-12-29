-- Deterministic identity & AboutYou facet question responses (E6-0).
-- Enforces familiarity gating via DisclosureTraits.EffectiveFamiliarity BEFORE
-- disclosing surname/faction/nickname, emits fresh first-time replies vs.
-- genuine repeat-ask lines, and distinguishes gate-blocked vs. no-nickname replies.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Response = PNC.ConvoEngine.LocalResponse
local Internal = Response and Response.Internal or {}
Response.Internal = Internal
local copyArgs = Internal.CopyArgs
local catalogResponse = Internal.CatalogResponse
local RepeatAsk = require "PNC/ConvoEngine/Dialogue/LocalResponse_RepeatAsk"
local AboutYou = require "PNC/ConvoEngine/Suggestions/AboutYouCatalog"

local _disclosureMod = nil
local function getDisclosureTraits()
    if _disclosureMod ~= nil then return _disclosureMod or nil end
    local mod = PsychopatzCore and PsychopatzCore.DisclosureTraits or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzDisclosureTraits")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _disclosureMod = mod
    return mod or nil
end

local _factionIntroMod = nil
local function getFactionIntro()
    if _factionIntroMod ~= nil then return _factionIntroMod or nil end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzFactionIntro")
    _factionIntroMod = (ok and type(loaded) == "table") and loaded or false
    return _factionIntroMod or nil
end

local function cleanIdentityFacet(value)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    if value == "" then return nil end
    local normalized = string.lower(value)
    if normalized == "stranger"
        or normalized == "unknown survivor"
        or normalized == "unknown"
        or normalized == "none"
    then
        return nil
    end
    return value
end

local function knowledgeIdentity(context)
    local knowledge = context and (context.npcKnowledge or context.knowledge or context.identityKnowledge) or nil
    local identity = type(knowledge) == "table" and knowledge.identity or nil
    if type(identity) == "table" then return identity end
    local entry = context and context.entry or nil
    local snapshot = type(entry) == "table" and entry.snapshot or nil
    identity = type(snapshot) == "table" and snapshot.identity or nil
    return type(identity) == "table" and identity or {}
end

local function fullNameWithoutNickname(value)
    value = cleanIdentityFacet(value)
    if not value then return nil end
    value = string.gsub(value, "%s*%([^()]*%)%s*$", "")
    return cleanIdentityFacet(value)
end

local function firstNameOfActor(context)
    local rec = type(context) == "table" and (context.npcRecord or context.speakerActor or context.actor) or nil
    local raw = (type(rec) == "table" and (rec.firstName or rec.forename))
        or (type(context) == "table" and (context.npcFirstName or context.npcName or context.npcFullName))
        or nil
    local clean = fullNameWithoutNickname(raw)
    return clean and cleanIdentityFacet(string.match(clean, "^(%S+)")) or nil
end

local function identityFacetValue(context, facet)
    local identity = knowledgeIdentity(context)
    local rec = type(context) == "table" and (context.npcRecord or context.speakerActor or context.actor) or nil
    if facet == "nickname" then
        local nickname = cleanIdentityFacet(identity.nickname)
            or cleanIdentityFacet(context and context.npcNickname)
            or cleanIdentityFacet(type(rec) == "table" and rec.nickname or nil)
        if nickname then return nickname end
        local visible = cleanIdentityFacet(context and context.npcName)
        local parenthetical = visible and string.match(visible, "%(([^()]*)%)%s*$") or nil
        if parenthetical then return cleanIdentityFacet(parenthetical) end
        if context and context.identityLevel == "nickname" then return visible end
        return nil
    end
    if facet == "surname" then
        local surname = cleanIdentityFacet(identity.surname)
            or cleanIdentityFacet(context and context.npcSurname)
            or cleanIdentityFacet(type(rec) == "table" and rec.surname or nil)
        if surname then return surname end
        local fullName = fullNameWithoutNickname(
            identity.displayName or (context and context.npcFullName) or (type(rec) == "table" and rec.name or nil)
        )
        return fullName and cleanIdentityFacet(string.match(fullName, "^%S+%s+(.+)$")) or nil
    end
    if facet == "faction" then
        local faction = cleanIdentityFacet(context and context.factionName)
            or cleanIdentityFacet(identity.factionName)
            or cleanIdentityFacet(type(rec) == "table" and (rec.factionName or rec.factionID) or nil)
        if faction then return faction end
        local knownFaction = context and context.knownFaction
        return type(knownFaction) == "table" and cleanIdentityFacet(knownFaction.name) or nil
    end
    return nil
end

-- True ONLY when this facet was genuinely previously disclosed to the player
-- (never solely because the NPC's own record happens to have a surname/faction).
local function wasFacetPreviouslyDisclosed(context, state, facet)
    if type(RepeatAsk.GetCount) == "function" and RepeatAsk.GetCount(facet, context, state) >= 1 then
        return true
    end
    if type(context) ~= "table" then return false end
    local k = (type(context.npcKnowledge) == "table" and context.npcKnowledge)
        or (type(context.knowledge) == "table" and context.knowledge)
        or (type(context.identityKnowledge) == "table" and context.identityKnowledge)
        or nil
    if type(k) ~= "table" then return false end
    local id = type(k.identity) == "table" and k.identity or nil
    if facet == "nickname" then
        if k.nicknameKnown == false then return false end
        return k.nicknameKnown == true
            or cleanIdentityFacet(k.knownNickname) ~= nil
            or (id ~= nil and cleanIdentityFacet(id.nickname) ~= nil)
    elseif facet == "surname" then
        if k.surnameKnown == false then return false end
        return k.surnameKnown == true
            or cleanIdentityFacet(k.knownSurname) ~= nil
            or (id ~= nil and cleanIdentityFacet(id.surname) ~= nil)
    elseif facet == "faction" then
        if k.factionKnown == false then return false end
        return k.factionKnown == true
            or cleanIdentityFacet(k.factionName) ~= nil
            or cleanIdentityFacet(k.factionID) ~= nil
            or (id ~= nil and cleanIdentityFacet(id.factionName) ~= nil)
    end
    return false
end

local function effectiveFamiliarity(context)
    local rawFam = AboutYou.Familiarity(context)
    local dt = getDisclosureTraits()
    if dt and type(dt.EffectiveFamiliarity) == "function" then
        local rec = type(context) == "table" and (context.npcRecord or context.speakerActor or context.actor) or nil
        local traits = (type(context) == "table" and context.traits)
            or (type(rec) == "table" and rec.traits) or nil
        local eff = dt.EffectiveFamiliarity(rawFam, traits)
        if tonumber(eff) ~= nil then return tonumber(eff) end
    end
    return rawFam
end

local function resolveIdentityQuestion(ir, state, context)
    local text
    if context and context.identityTrust == "untrustworthy" then
        local response = catalogResponse("semantic.question.identity", ir, state, context)
        if response then return response end
        text = "I don't share my name with liars. What's yours, truthfully?"
    elseif Internal.IdentityKnown(context) then
        local knownName = context.npcFullName or context.npcName
        local repeatResp = RepeatAsk.BuildKnownRepeatResponse("identity", knownName, context, state)
        repeatResp.args = copyArgs({ npcName = knownName, ["speaker.name"] = knownName })
        return repeatResp
    else
        local response = catalogResponse("semantic.question.identity", ir, state, context)
        if response then return response end
        text = "I'll tell you my name once we've established some trust. What's your name?"
    end
    return {
        templateID = "question.identity",
        fallback = text,
        args = copyArgs({ npcName = context and (context.npcFullName or context.npcName) }),
    }
end

local function resolveIdentityFacetQuestion(facet, ir, state, context)
    local value = identityFacetValue(context, facet)
    local alreadyDisclosed = wasFacetPreviouslyDisclosed(context, state, facet)
    local facetDef = AboutYou.FindByKey(facet)
    local minFam = (type(context) == "table" and tonumber(context.minFamiliarity))
        or (facetDef and tonumber(facetDef.minFamiliarity)) or 0
    local effFam = effectiveFamiliarity(context)

    -- 1. Enforce familiarity gate BEFORE revealing undisclosed personal facets.
    if not alreadyDisclosed and minFam > 0 and effFam < minFam then
        return RepeatAsk.ResolveRelationshipGate(facet, minFam, context)
    end
    if not alreadyDisclosed and facet == "nickname" and type(context) == "table" and context.nicknameGated == true then
        return RepeatAsk.ResolveRelationshipGate("nickname", math.max(minFam, 10), context)
    end

    -- 2. Emit repeat-ask line ONLY when genuinely previously disclosed to this player.
    if alreadyDisclosed and value then
        local repeatResp = RepeatAsk.BuildKnownRepeatResponse(facet, value, context, state)
        repeatResp.args = copyArgs({
            nickname = facet == "nickname" and value or nil,
            surname = facet == "surname" and value or nil,
            factionName = facet == "faction" and value or nil,
        })
        repeatResp.groundedFactRefs = { "identity." .. facet }
        return repeatResp
    end

    -- 3. Gate passed and first-time ask: disclose value (and record count) or emit clean no-value reply.
    local firstName = firstNameOfActor(context)
    local seq = (type(state) == "table" and tonumber(state.sequence))
        or (type(context) == "table" and tonumber(context.turnCount)) or 0
    local templateID, fallback, unknown
    if facet == "nickname" then
        unknown = "IDENTITY_NICKNAME"
        if value then
            RepeatAsk.BumpCount(facet, context, state)
            templateID = "semantic.question.identity.nickname.known"
            fallback = "Most people call me " .. value .. "."
        else
            templateID = "semantic.question.identity.nickname.none"
            if firstName then
                fallback = (seq % 2 == 0)
                    and ("No nickname - just " .. firstName .. ".")
                    or ("Never really picked one up - just " .. firstName .. ".")
            else
                fallback = "Never really picked one up."
            end
        end
    elseif facet == "surname" then
        unknown = "IDENTITY_SURNAME"
        if value then
            RepeatAsk.BumpCount(facet, context, state)
            templateID = "semantic.question.identity.surname.known"
            if firstName and (seq % 2 == 1) then
                fallback = "Name's " .. firstName .. " " .. value .. "."
            else
                fallback = value .. "."
            end
        else
            templateID = "semantic.question.identity.surname.unknown"
            fallback = "Never much cared for last names out here."
        end
    else
        unknown = "IDENTITY_FACTION"
        if value then
            RepeatAsk.BumpCount(facet, context, state)
            templateID = "semantic.question.identity.faction.known"
            fallback = "I'm with " .. value .. "."
            local FactionIntro = getFactionIntro()
            if FactionIntro and type(FactionIntro.Compose) == "function" then
                local npc = context and context.dialogueSituation and context.dialogueSituation.npc or {}
                local composed = FactionIntro.Compose({
                    actorID = npc.id or (context and context.npcID) or nil,
                    factionName = value,
                    archetypeID = npc.factionArchetypeID,
                    roleID = npc.roleID or npc.role,
                    socialStyle = npc.socialStyle,
                    familiarity = effFam,
                })
                if composed and type(composed.reply) == "string" and composed.reply ~= "" then
                    fallback = composed.reply
                end
            end
        else
            templateID = "semantic.question.identity.faction.none"
            fallback = "Not running with any outfit right now - just on my own."
        end
    end
    return {
        templateID = templateID,
        fallback = fallback,
        args = copyArgs({
            nickname = facet == "nickname" and value or nil,
            surname = facet == "surname" and value or nil,
            factionName = facet == "faction" and value or nil,
        }),
        dialogueAct = "FACT_ANSWER",
        topic = unknown,
        uncertainty = value and "known" or "none",
        groundedFactRefs = value and { "identity." .. facet } or {},
        selectionSource = "identity_knowledge",
    }
end

Internal.ResolveIdentityQuestion = resolveIdentityQuestion
Internal.ResolveIdentityFacetQuestion = resolveIdentityFacetQuestion

return Response
