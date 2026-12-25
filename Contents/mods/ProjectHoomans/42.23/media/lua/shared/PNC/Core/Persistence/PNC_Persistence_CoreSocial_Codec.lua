-- Core <-> Hoomans social state codec (ToCoreSocial / FromCoreSocial).

local Adapter = PNC.Persistence.CoreSocial
local Internal = Adapter.Internal
local service = Internal.Service
local clone = Internal.Clone
local hasEntries = Internal.HasEntries

function Adapter.ToCoreSocial(recordSocial, core)
    local Social = service(core or PsychopatzCore)
    if not Social or type(Social.NewState) ~= "function" then
        return nil, "core_social_unavailable"
    end
    if type(recordSocial) ~= "table" then
        return nil, "source_social_missing"
    end

    local conductCopy = clone(recordSocial.conduct)
    if type(conductCopy) == "table" then
        conductCopy.scores = nil
    end

    local existingExt = type(recordSocial.extensions) == "table"
        and clone(recordSocial.extensions) or {}
    existingExt.ProjectHoomans = {
        morale = tonumber(recordSocial.morale) or 0,
        moraleBaseline = tonumber(recordSocial.moraleBaseline) or 0,
        conduct = conductCopy,
        lastEvaluatedAt = tonumber(recordSocial.lastEvaluatedAt) or 0,
    }

    local relationships = {}
    local memoryBank = {}
    if type(recordSocial.relationships) == "table" then
        for targetKey, rel in pairs(recordSocial.relationships) do
            if type(targetKey) == "string" and type(rel) == "table" then
                local relExt = type(rel.extensions) == "table"
                    and clone(rel.extensions) or {}
                local hasActiveBond = type(rel.bond) == "table"
                    and tostring(rel.bond.class or "none") ~= "none"
                local bondPayload = hasActiveBond and clone(rel.bond) or nil
                local hasJournal = recordSocial.runtimeView == true
                    and type(rel.interactionJournal) == "table"
                    and #rel.interactionJournal > 0
                local intRev = tonumber(rel.interactionRevision) or 0
                if hasActiveBond or hasJournal or intRev > 0 then
                    relExt.ProjectHoomans = {
                        bond = bondPayload,
                        interactionRevision = intRev,
                        interactionJournal = hasJournal
                            and clone(rel.interactionJournal) or nil,
                    }
                end
                relationships[targetKey] = {
                    targetKey = targetKey,
                    approval = tonumber(rel.approval) or 0,
                    respect = tonumber(rel.respect) or 0,
                    familiarity = tonumber(rel.familiarity) or 0,
                    baselineApproval = tonumber(rel.baselineApproval) or 0,
                    baselineRespect = tonumber(rel.baselineRespect) or 0,
                    state = rel.state,
                    previousState = rel.previousState,
                    bond = bondPayload,
                    knowsName = rel.knowsName == true and true or nil,
                    firstMetAt = tonumber(rel.firstMetAt),
                    cooldowns = clone(rel.cooldowns),
                    saturation = clone(rel.saturation),
                    revision = tonumber(rel.revision) or 0,
                    lastEventAt = rel.lastInteractionAt or rel.lastEvaluatedAt,
                    lastEvaluatedAt = tonumber(rel.lastEvaluatedAt) or 0,
                    historical = rel.historical,
                    historicalPin = rel.historicalPin,
                    historicalLabel = rel.historicalLabel,
                    degradedLabel = rel.degradedLabel,
                    targetLifecycleStatus = rel.targetLifecycleStatus,
                    targetLifecycleRevision = rel.targetLifecycleRevision,
                    extensions = relExt,
                }
                for _, mem in ipairs(rel.memories or {}) do
                    if type(mem) == "table" then
                        local mCopy = clone(mem)
                        mCopy.aboutKey = targetKey
                        memoryBank[#memoryBank + 1] = mCopy
                    end
                end
            end
        end
    end

    return Social.NewState({
        schemaVersion = Social.SCHEMA_VERSION,
        revision = tonumber(recordSocial.revision) or 0,
        personality = clone(recordSocial.personality or {}),
        personalityOverrides = clone(recordSocial.personalityOverrides or {}),
        recentEventIDs = clone(recordSocial.recentEventIDs or {}),
        relationships = relationships,
        memoryBank = memoryBank,
        extensions = existingExt,
    })
end

function Adapter.FromCoreSocial(coreSocial, fallbackSocial)
    if type(coreSocial) ~= "table" then return nil, "core_social_missing" end
    fallbackSocial = type(fallbackSocial) == "table" and fallbackSocial or {}
    local Social = service(PsychopatzCore)

    local hoomansExt = coreSocial.extensions
        and coreSocial.extensions.ProjectHoomans or {}
    local Types = PNC.RelationshipTypes
    local Constants = PNC.RelationshipConstants
    local extMap = type(fallbackSocial.relationshipExtensions) == "table"
        and fallbackSocial.relationshipExtensions or nil
    local relMap = type(fallbackSocial.relationships) == "table"
        and fallbackSocial.relationships or nil
    local isCoreEnvelope = fallbackSocial.authority == "core"

    local relationships = {}
    if type(coreSocial.relationships) == "table" then
        for targetKey, coreRel in pairs(coreSocial.relationships) do
            if type(targetKey) == "string" and type(coreRel) == "table" then
                local extEntry = extMap and type(extMap[targetKey]) == "table"
                    and extMap[targetKey] or nil
                local relEntry = relMap and type(relMap[targetKey]) == "table"
                    and relMap[targetKey] or nil
                local fallbackRel = relEntry or extEntry or {}
                if relEntry and extEntry then
                    local relHasBond = type(relEntry.bond) == "table"
                        and tostring(relEntry.bond.class or "none") ~= "none"
                    local relHasJournal = type(relEntry.interactionJournal) == "table"
                        and #relEntry.interactionJournal > 0
                    if relHasBond or relHasJournal
                        or (tonumber(relEntry.interactionRevision) or 0) > 0
                    then
                        fallbackRel = relEntry
                    else
                        fallbackRel = extEntry
                    end
                end
                local relExt = coreRel.extensions
                    and coreRel.extensions.ProjectHoomans or {}

                local state = coreRel.state or relExt.state or fallbackRel.state
                if not state or state == "" then
                    if PNC.RelationshipStates
                        and type(PNC.RelationshipStates.ResolveState) == "function"
                    then
                        state = PNC.RelationshipStates.ResolveState(coreRel)
                    else
                        state = Constants and Constants.STATE_UNKNOWN or "unknown"
                    end
                end

                local targetMemories
                if Social and type(Social.GetMemoriesForTarget) == "function"
                    and type(coreSocial.memoryBank) == "table"
                then
                    targetMemories = Social.GetMemoriesForTarget(coreSocial, targetKey)
                else
                    targetMemories = clone(coreRel.memories or {})
                end

                local baseApp = coreRel.baselineApproval
                if baseApp == nil then baseApp = relExt.baselineApproval end
                local baseResp = coreRel.baselineRespect
                if baseResp == nil then baseResp = relExt.baselineRespect end
                if baseApp == nil or baseResp == nil then
                    local memApp, memResp = 0, 0
                    for _, m in ipairs(targetMemories) do
                        memApp = memApp + (tonumber(m.approvalEffect) or 0)
                        memResp = memResp + (tonumber(m.respectEffect) or 0)
                    end
                    if baseApp == nil then
                        baseApp = fallbackRel.baselineApproval ~= nil
                            and tonumber(fallbackRel.baselineApproval)
                            or ((tonumber(coreRel.approval) or 0) - memApp)
                    end
                    if baseResp == nil then
                        baseResp = fallbackRel.baselineRespect ~= nil
                            and tonumber(fallbackRel.baselineRespect)
                            or ((tonumber(coreRel.respect) or 0) - memResp)
                    end
                end

                local coreNativeBond = type(coreRel.bond) == "table"
                    and tostring(coreRel.bond.class or "none") ~= "none"
                    and coreRel.bond or nil
                local fallbackBond = fallbackRel.bond
                local fallbackHasBond = type(fallbackBond) == "table"
                    and (tostring(fallbackBond.class or "none") ~= "none"
                        or isCoreEnvelope)
                local bondValue = coreNativeBond
                    or (fallbackHasBond and fallbackBond or (relExt.bond or fallbackBond))

                local fallbackJournal = fallbackRel.interactionJournal
                local fallbackHasJournal = type(fallbackJournal) == "table"
                    and (#fallbackJournal > 0 or isCoreEnvelope)
                local journalValue = fallbackHasJournal and fallbackJournal
                    or (relExt.interactionJournal or fallbackJournal or {})

                local fallbackIntRev = tonumber(fallbackRel.interactionRevision)
                local interactionRev
                if (fallbackIntRev and fallbackIntRev > 0) or isCoreEnvelope then
                    interactionRev = fallbackIntRev or 0
                else
                    interactionRev = tonumber(relExt.interactionRevision)
                        or fallbackIntRev or 0
                end

                local lastIntAt = tonumber(fallbackRel.lastInteractionAt)
                if not lastIntAt or lastIntAt == 0 then
                    lastIntAt = tonumber(relExt.lastInteractionAt)
                        or tonumber(coreRel.lastEventAt) or 0
                end

                relationships[targetKey] = {
                    targetKey = targetKey,
                    approval = tonumber(coreRel.approval) or 0,
                    respect = tonumber(coreRel.respect) or 0,
                    familiarity = tonumber(coreRel.familiarity) or 0,
                    revision = tonumber(coreRel.revision) or 0,
                    baselineApproval = tonumber(baseApp) or 0,
                    baselineRespect = tonumber(baseResp) or 0,
                    state = state,
                    previousState = coreRel.previousState
                        or relExt.previousState
                        or fallbackRel.previousState
                        or Constants and Constants.STATE_UNKNOWN or "unknown",
                    bond = clone(bondValue),
                    saturation = clone(coreRel.saturation or relExt.saturation or fallbackRel.saturation or {}),
                    cooldowns = clone(coreRel.cooldowns or relExt.cooldowns or fallbackRel.cooldowns or {}),
                    interactionJournal = clone(journalValue),
                    interactionRevision = interactionRev,
                    lastInteractionAt = lastIntAt,
                    lastEvaluatedAt = tonumber(coreRel.lastEvaluatedAt
                        or relExt.lastEvaluatedAt or fallbackRel.lastEvaluatedAt) or 0,
                    memories = targetMemories,
                    extensions = clone(coreRel.extensions or {}),
                }
            end
        end
    end

    if type(extMap) == "table" then
        for targetKey, extRel in pairs(extMap) do
            if type(targetKey) == "string" and relationships[targetKey] == nil
                and type(extRel) == "table"
            then
                relationships[targetKey] = {
                    targetKey = targetKey,
                    approval = 0,
                    respect = 0,
                    familiarity = 0,
                    revision = 0,
                    baselineApproval = 0,
                    baselineRespect = 0,
                    state = Constants and Constants.STATE_UNKNOWN or "unknown",
                    previousState = Constants and Constants.STATE_UNKNOWN or "unknown",
                    bond = clone(extRel.bond),
                    saturation = {},
                    cooldowns = {},
                    interactionJournal = clone(extRel.interactionJournal or {}),
                    interactionRevision = tonumber(extRel.interactionRevision) or 0,
                    lastInteractionAt = tonumber(extRel.lastInteractionAt) or 0,
                    lastEvaluatedAt = 0,
                    memories = {},
                    extensions = {},
                }
            end
        end
    end

    local moraleVal
    if isCoreEnvelope or (tonumber(fallbackSocial.morale) ~= nil and tonumber(fallbackSocial.morale) ~= 0) then
        moraleVal = tonumber(fallbackSocial.morale) or 0
    else
        moraleVal = tonumber(hoomansExt.morale) or tonumber(fallbackSocial.morale) or 0
    end

    local moraleBaseVal
    if isCoreEnvelope or (tonumber(fallbackSocial.moraleBaseline) ~= nil and tonumber(fallbackSocial.moraleBaseline) ~= 0) then
        moraleBaseVal = tonumber(fallbackSocial.moraleBaseline) or 0
    else
        moraleBaseVal = tonumber(hoomansExt.moraleBaseline) or tonumber(fallbackSocial.moraleBaseline) or 0
    end

    local lastEvalVal
    if isCoreEnvelope or (tonumber(fallbackSocial.lastEvaluatedAt) ~= nil and tonumber(fallbackSocial.lastEvaluatedAt) ~= 0) then
        lastEvalVal = tonumber(fallbackSocial.lastEvaluatedAt) or 0
    else
        lastEvalVal = tonumber(hoomansExt.lastEvaluatedAt) or tonumber(fallbackSocial.lastEvaluatedAt) or 0
    end

    local fallbackHasConduct = type(fallbackSocial.conduct) == "table"
        and (isCoreEnvelope
            or (type(fallbackSocial.conduct.evidence) == "table" and #fallbackSocial.conduct.evidence > 0)
            or (tonumber(fallbackSocial.conduct.revision) or 0) > 0)
    local conductVal = fallbackHasConduct and fallbackSocial.conduct
        or (hoomansExt.conduct or fallbackSocial.conduct)

    local personalityVal = hasEntries(coreSocial.personality)
        and coreSocial.personality or (fallbackSocial.personality or {})
    local overridesVal = hasEntries(fallbackSocial.personalityOverrides)
        and fallbackSocial.personalityOverrides
        or (hasEntries(coreSocial.personalityOverrides) and coreSocial.personalityOverrides or {})

    local reconstructed = {
        schemaVersion = Constants and Constants.SOCIAL_SCHEMA_VERSION or 4,
        revision = tonumber(coreSocial.revision) or 0,
        morale = moraleVal,
        moraleBaseline = moraleBaseVal,
        conduct = clone(conductVal),
        lastEvaluatedAt = lastEvalVal,
        personality = clone(personalityVal),
        personalityOverrides = clone(overridesVal),
        recentEventIDs = clone(coreSocial.recentEventIDs or {}),
        relationships = relationships,
        extensions = clone(coreSocial.extensions or {}),
    }

    if Types and type(Types.NormalizeSocialState) == "function" then
        return Types.NormalizeSocialState(reconstructed)
    end
    return reconstructed
end

