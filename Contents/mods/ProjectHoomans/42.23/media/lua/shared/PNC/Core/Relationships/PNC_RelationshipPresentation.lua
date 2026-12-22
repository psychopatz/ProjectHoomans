-- Shared, player-safe relationship presentation data.  Both the conversation
-- overlay and developer inspector use this instead of maintaining parallel
-- attitude/score formatting rules.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.RelationshipPresentation = PNC.RelationshipPresentation or {}

local Presentation = PNC.RelationshipPresentation

Presentation.DebugStandingPresets = {
    admire = { label = "Admire", approval = 65, respect = 65 },
    pity = { label = "Pity", approval = 65, respect = -65 },
    fear = { label = "Fear", approval = -65, respect = 65 },
    despise = { label = "Despise", approval = -65, respect = -65 },
    indifferent = { label = "Indifferent", approval = 0, respect = 0 },
}

function Presentation.GetDebugStandingPreset(id)
    local preset = Presentation.DebugStandingPresets[tostring(id or "")]
    if not preset then return nil end
    return {
        id = tostring(id),
        label = preset.label,
        approval = preset.approval,
        respect = preset.respect,
    }
end

local function number(value)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        return 0
    end
    return value
end

local MEMORY_LABELS = {
    saved_from_incapacitation = "Saved from incapacitation",
    protected_from_attacker = "Protected in combat",
    abandoned_in_combat = "Abandoned in combat",
    reconciled_difference = "Reconciled after tension",
    heated_argument = "Heated argument",
    shared_road_news = "Swapped road news",
    heartfelt_talk = "Heartfelt conversation",
    combat_debrief = "Post-combat debrief",
    camp_chitchat = "Camp conversation",
    friendship_established = "Became friends",
    romance_accepted = "Became partners",
    romance_rejected = "Turned down romance",
    harmed_bonded_kin = "Harmed a loved one",
    slain_bonded_kin = "Killed a loved one",
}

local function humanizeMemoryType(memType)
    local key = tostring(memType or "")
    if MEMORY_LABELS[key] then return MEMORY_LABELS[key] end
    local s = string.gsub(key, "[_%.]+", " ")
    s = string.gsub(s, "^%s+", "")
    if s == "" then return "Shared memory" end
    return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

local function projectMemories(rawMemories)
    if type(rawMemories) ~= "table" or #rawMemories == 0 then return {} end
    local out = {}
    local startIdx = math.max(1, #rawMemories - 11)
    for i = #rawMemories, startIdx, -1 do
        local m = rawMemories[i]
        if type(m) == "table" and tostring(m.type or "") ~= "" then
            out[#out + 1] = {
                id = tostring(m.id or ("mem:" .. tostring(i))),
                type = tostring(m.type),
                label = humanizeMemoryType(m.type),
                approvalEffect = number(m.approvalEffect),
                respectEffect = number(m.respectEffect),
                createdAt = number(m.createdAt),
                permanent = m.permanent == true or m.retentionClass == "ANCHOR",
                sourceMode = tostring(m.sourceMode or m.knowledgeSource or "experienced"),
            }
        end
    end
    return out
end

local function projectSocialCircle(record, excludeKey)
    local rels = type(record) == "table" and type(record.social) == "table"
        and record.social.relationships or nil
    if type(rels) ~= "table" then return {} end
    local SocialBonds = PsychopatzCore
        and (PsychopatzCore.SocialBonds or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds))
        or nil
    local Graph = PNC.RelationshipGraph
    local Registry = PNC.Registry
    local rows = {}
    for targetKey, rel in pairs(rels) do
        local tKey = tostring(targetKey or "")
        if tKey ~= "" and tKey ~= tostring(excludeKey or "") and type(rel) == "table" then
            local otherID = string.match(tKey, "^npc:(.+)$")
            if otherID then
                local hasBond = type(rel.bond) == "table" and tostring(rel.bond.class or "none") ~= "none"
                local fam = number(rel.familiarity)
                if hasBond or fam >= 15 then
                    local otherRec = Registry and type(Registry.Get) == "function" and Registry.Get(otherID) or nil
                    local name = (otherRec and (otherRec.name or otherRec.displayName
                        or (type(otherRec.identity) == "table" and otherRec.identity.displayName)))
                        or (type(rel.historicalLabel) == "string" and rel.historicalLabel)
                        or otherID
                    local app = number(rel.approval)
                    local resp = number(rel.respect)
                    local badge = nil
                    local bondCopy = nil
                    if hasBond then
                        bondCopy = {
                            class = tostring(rel.bond.class),
                            kind = rel.bond.kind,
                        }
                        if SocialBonds and type(SocialBonds.FormatBadge) == "function" then
                            badge = SocialBonds.FormatBadge(rel.bond, { approval = app, respect = resp })
                        else
                            badge = string.upper(tostring(rel.bond.kind or rel.bond.class))
                        end
                    end
                    local attitude = (Graph and type(Graph.ResolveAttitude) == "function")
                        and Graph.ResolveAttitude(app, resp) or tostring(rel.state or "neutral")
                    rows[#rows + 1] = {
                        targetID = otherID,
                        name = tostring(name),
                        bond = bondCopy,
                        bondBadge = badge,
                        attitude = attitude,
                        approval = app,
                        respect = resp,
                        familiarity = fam,
                        deceased = otherRec ~= nil and otherRec.alive == false,
                        _rank = (hasBond and 1000 or 0) + fam + math.abs(app),
                    }
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a._rank ~= b._rank then return a._rank > b._rank end
        return tostring(a.name) < tostring(b.name)
    end)
    local out = {}
    for i = 1, math.min(8, #rows) do
        rows[i]._rank = nil
        out[i] = rows[i]
    end
    return out
end

function Presentation.Summarize(relationship, exists)
    relationship = type(relationship) == "table" and relationship or {}
    local interactionJournal = PNC.RelationshipTypes
        and PNC.RelationshipTypes.NormalizeInteractionJournal
        and PNC.RelationshipTypes.NormalizeInteractionJournal(
            relationship.interactionJournal
        ) or {}
    local identityTrust
    for index = 1, #interactionJournal do
        local interaction = interactionJournal[index]
        if interaction.interactionType == "identity_deception"
            or interaction.interactionType == "identity_evasion"
        then
            identityTrust = "untrustworthy"
            break
        end
    end
    local bond = nil
    if type(relationship.bond) == "table"
        and tostring(relationship.bond.class or "none") ~= "none"
    then
        bond = {
            schemaVersion = tonumber(relationship.bond.schemaVersion) or 2,
            class = tostring(relationship.bond.class),
            kind = relationship.bond.kind,
            establishedAt = number(relationship.bond.establishedAt),
            source = relationship.bond.source,
        }
    end
    local topAnchorType, topAnchorTarget, topAnchorSalience = nil, nil, -1
    if type(relationship.memories) == "table" then
        for _, mem in ipairs(relationship.memories) do
            if type(mem) == "table" and (mem.permanent == true or mem.retentionClass == "ANCHOR") then
                local sal = tonumber(mem.salience) or 100
                if sal > topAnchorSalience then
                    topAnchorSalience = sal
                    topAnchorType = mem.type
                    topAnchorTarget = mem.subjectKey or mem.aboutKey
                end
            end
        end
    end
    local summary = {
        exists = exists == true,
        approval = number(relationship.approval),
        respect = number(relationship.respect),
        familiarity = number(relationship.familiarity),
        state = tostring(relationship.state or "unknown"),
        previousState = tostring(relationship.previousState or "unknown"),
        bond = bond,
        topAnchorType = topAnchorType or relationship.topAnchorType,
        topAnchorTarget = topAnchorTarget or relationship.topAnchorTarget,
        memories = projectMemories(relationship.memories),
        socialCircle = type(relationship.socialCircle) == "table" and relationship.socialCircle or nil,
        revision = math.max(0, math.floor(number(relationship.revision))),
        identityTrust = identityTrust,
    }
    if PNC.RelationshipTypes
        and PNC.RelationshipTypes.NormalizeInteractionJournal
    then
        summary.interactionRevision = math.max(
            0,
            math.floor(number(relationship.interactionRevision))
        )
        summary.interactionJournal = interactionJournal
    end
    return summary
end

function Presentation.BuildEvaluation(summary, requirement, context)
    local graph = PNC.RelationshipGraph
    if not graph or not graph.Evaluate then return nil end
    summary = Presentation.Summarize(
        summary,
        type(summary) == "table" and summary.exists == true
    )
    return graph.Evaluate(
        summary.approval,
        summary.respect,
        requirement or "inspect",
        context
    )
end

local function buildRecruitmentPreview(record, relationship)
    local graph = PNC.RelationshipGraph
    if not graph or not graph.EvaluateRecruitment then return nil end
    local personality = graph.ResolveNPCPersonality
        and graph.ResolveNPCPersonality(record) or {}
    local evaluation = graph.EvaluateRecruitment(
        relationship and relationship.approval,
        relationship and relationship.respect,
        personality
    )
    if not evaluation then return nil end
    return {
        -- This is a derived adjustment only; personality fields are not sent
        -- to the client. The graph uses it to mirror the server score.
        graphContext = { bonus = evaluation.contextBonus },
        score = evaluation.score,
        threshold = evaluation.threshold,
        margin = evaluation.margin,
        personalityBreakdown = evaluation.personalityBreakdown
            and PNC.RecruitmentPersonalityPolicy
            and PNC.RecruitmentPersonalityPolicy.CopyBreakdown
            and PNC.RecruitmentPersonalityPolicy.CopyBreakdown(
                evaluation.personalityBreakdown
            ) or nil,
        approvalMinimum = evaluation.requirement.minimumApproval,
        respectMinimum = evaluation.requirement.minimumRespect,
        meetsMinimums = evaluation.meetsMinimums == true,
        normalEligible = evaluation.normal == true,
        fearEligible = evaluation.fear == true,
    }
end

local function buildDeparturePreview(record, relationship)
    local policy = PNC.ColonistDeparturePolicy
    local graph = PNC.RelationshipGraph
    if not policy or not policy.Evaluate then return nil end
    local personality = graph and graph.ResolveNPCPersonality
        and graph.ResolveNPCPersonality(record) or {}
    local evaluation = policy.Evaluate(
        relationship and relationship.approval,
        relationship and relationship.respect,
        personality
    )
    return policy.CopyPreview and policy.CopyPreview(evaluation) or evaluation
end

-- This only exposes the current player's directed relationship with the
-- requested NPC.  Detailed memories/personality remain debug-only.
function Presentation.BuildForConversation(player, npcID)
    local registry = PNC.Registry
    local playerCharacters = PNC.PlayerCharacters
    local relationships = PNC.Relationships
    local record = registry and registry.Get
        and registry.Get(tostring(npcID or "")) or nil
    if not record or record.alive == false then
        return nil, "npc_not_found"
    end
    if PNC.Persistence and PNC.Persistence.CoreSocial
        and type(PNC.Persistence.CoreSocial.EnsureRuntimeView) == "function"
    then
        PNC.Persistence.CoreSocial.EnsureRuntimeView(record, PsychopatzCore)
    end
    if not playerCharacters or not playerCharacters.GetEntityKey then
        return nil, "player_identity_unavailable"
    end
    local targetKey, reason = playerCharacters.GetEntityKey(player, {
        callback = "conversation_relationship",
    })
    if not targetKey then return nil, reason end
    local relationship = relationships and relationships.Get
        and relationships.Get(record.id, targetKey) or nil
    local summary = Presentation.Summarize(
        relationship,
        relationship ~= nil
    )
    summary.npcID = tostring(record.id)
    summary.socialCircle = projectSocialCircle(record, targetKey)
    summary.recruitmentPreview = buildRecruitmentPreview(
        record,
        relationship
    )
    summary.departurePreview = buildDeparturePreview(record, relationship)
    summary.settlementVisit = PNC.MobileSettlementVisitService
        and PNC.MobileSettlementVisitService.GetNPCVisit
        and PNC.MobileSettlementVisitService.GetNPCVisit(
            record.id,
            player
        ) or nil
    summary.ambientVisitPreview = PNC.AmbientVisitService
        and PNC.AmbientVisitService.GetInvitationPreview
        and PNC.AmbientVisitService.GetInvitationPreview(
            record,
            player,
            relationship
        ) or nil
    -- These fields are intentionally part of the player's own presentation
    -- response. They make SP/MP identity drift diagnosable without exposing
    -- another player's relationship data.
    summary.identityKey = targetKey
    summary.relationshipLookup = relationship and "matched" or "missing"
    summary.socialRevision = record.social
        and tonumber(record.social.revision) or 0
    local coreActors = PsychopatzCore and PsychopatzCore.Actors or nil
    local coreReg = coreActors and coreActors.DefaultRegistry or nil
    if coreReg and type(coreReg.ProjectIdentity) == "function" then
        local npcRef = tostring(record.coreActorID or record.id)
        local npcProj = coreReg:ProjectIdentity(npcRef)
        local targetProj = coreReg:ProjectIdentity(targetKey)
        if npcProj then
            summary.lifecycleStatus = npcProj.status
            summary.lifecycleRevision = npcProj.lifecycleRevision
        end
        if targetProj then
            summary.targetLifecycleStatus = targetProj.status
            summary.targetLifecycleRevision = targetProj.lifecycleRevision
            if targetProj.status == "FORGOTTEN" then
                summary.degradedLabel = (type(relationship) == "table"
                    and (relationship.degradedLabel or relationship.historicalLabel))
                    or "someone"
            end
        end
    end
    if type(relationship) == "table" then
        summary.historical = relationship.historical == true
        summary.targetLifecycleStatus = summary.targetLifecycleStatus
            or relationship.targetLifecycleStatus
        summary.targetLifecycleRevision = summary.targetLifecycleRevision
            or relationship.targetLifecycleRevision
        summary.degradedLabel = summary.degradedLabel
            or relationship.degradedLabel
            or relationship.historicalLabel
    end
    summary.identityDiagnostics = {
        accountIdentity = targetKey
            and tostring(string.match(targetKey, "^player:([^:]+):") or "")
            or nil,
        characterUUID = targetKey
            and tostring(string.match(targetKey, ":([^:]+)$") or "")
            or nil,
        relationshipRevision = summary.revision,
        interactionRevision = summary.interactionRevision or 0,
    }
    local Providers = PNC.ConvoEngine and PNC.ConvoEngine.InteractionProviders
    if Providers and type(Providers.QueryEvidence) == "function" then
        local time = getGameTime and getGameTime() or nil
        local at = time and time.getWorldAgeHours and time:getWorldAgeHours() or 0
        local actorID = summary.identityDiagnostics.characterUUID
        local queryContext = { npcID = record.id,
            playerID = actorID, playerEntityKey = targetKey,
            worldContext = { worldAgeHours = at } }
        local Relations = require "PNC/ConvoEngine/Interaction/Relations"
        local families = Relations.ContextualRelations()
        local rows, seen = {}, {}
        local limit = math.max(1, math.floor(16 / math.max(1, #families)))
        for _, relation in ipairs(families) do
            local projection = Providers.QueryEvidence(queryContext, { relations = { relation }, limit = limit })
            for _, row in ipairs(projection.rows) do
                if not seen[row.sourceRef] and #rows < 16 then
                    rows[#rows + 1], seen[row.sourceRef] = row, true
                end
            end
        end
        local Events = PNC.Conversation and PNC.Conversation.Memory
            and PNC.Conversation.Memory.Events
        summary.semanticEvidence = { rows = rows,
            observedWorldAgeHours = at,
            observedWorldDay = Events and Events.Internal.CurrentWorldDay() }
    end
    return summary
end

return Presentation
