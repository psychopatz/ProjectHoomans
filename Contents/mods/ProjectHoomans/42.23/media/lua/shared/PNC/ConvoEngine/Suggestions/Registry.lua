-- Bounded, versioned choice-provider registry.
--
-- Providers contribute declarative candidates.  This module owns only the
-- reusable registration, normalization, ordering, and dedupe mechanism; it
-- does not evaluate gameplay authority or execute a choice.
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Registry = PNC.ConvoEngine.DialogueChoiceRegistry or {}
PNC.ConvoEngine.DialogueChoiceRegistry = Registry

Registry.VERSION = 1
Registry.CANDIDATE_SCHEMA = "semantic.choice.v1"
Registry.MAX_PROVIDERS = 32
Registry.MAX_CANDIDATES = 24
Registry.MAX_COLLECTION_DIAGNOSTICS = 8

local function trimSpeech(value)
    return string.gsub(tostring(value or ""), "^%s*(.-)%s*$", "%1")
end

local function isNavigationFrame(frame)
    if type(frame) ~= "table" then return false end
    local kind = tostring(frame.kind or "")
    return frame.navigationExchange == true
        or kind == "semantic_group_click_frame"
        or kind == "semantic_back_click_frame"
end

function Registry.HasValidInitiatingSay(candidate)
    if type(candidate) ~= "table" then
        return false, "candidate_must_be_object"
    end
    local frame = type(candidate.frame) == "table" and candidate.frame or nil
    if isNavigationFrame(frame) then
        return true, "navigation_frame"
    end
    local display = type(candidate.display) == "table"
        and candidate.display or {}
    for _, value in ipairs({
        display.utterance,
        display.utteranceFallback,
        candidate.utterance,
        candidate.utteranceFallback,
        frame and frame.utterance,
        frame and frame.utteranceFallback,
        frame and frame.textFallback,
    }) do
        if type(value) == "string" and trimSpeech(value) ~= "" then
            return true, "valid_initiating_say"
        end
    end
    if (type(display.utteranceKey) == "string"
            and trimSpeech(display.utteranceKey) ~= "")
        or (frame and type(frame.textKey) == "string"
            and trimSpeech(frame.textKey) ~= "")
    then
        return true, "valid_initiating_say_key"
    end
    return false, "initiating_say_required"
end

-- Generic collection consumes the already-presented candidate contract.
-- Static/capability providers retain their authoritative eligibility adapters;
-- raw definitions must not bypass those adapters merely because they are
-- discoverable in the registry.
local function isCanonicalCandidate(candidate)
    return type(candidate) == "table"
        and type(candidate.frame) == "table"
        and type(candidate.display) == "table"
        and Registry.HasValidInitiatingSay(candidate)
end

local function providerOrder(left, right)
    local leftOrder = tonumber(left.order) or 0
    local rightOrder = tonumber(right.order) or 0
    if leftOrder ~= rightOrder then return leftOrder < rightOrder end
    return tostring(left.id) < tostring(right.id)
end

local Store = Registry.Store or PC_Registry.New("pnc.convo_engine.dialogue_choice_providers", {
    onDuplicate = "replace",
    orderBy = providerOrder,
})
Registry.Store = Store
local providers = Store._entries
Registry._providers = providers
Registry._collectionDiagnostics = Registry._collectionDiagnostics or {}

local function addCollectionDiagnostic(providerID, reason, index)
    local diagnostics = Registry._collectionDiagnostics
    if #diagnostics >= Registry.MAX_COLLECTION_DIAGNOSTICS then return end
    diagnostics[#diagnostics + 1] = {
        providerID = tostring(providerID or ""),
        candidateIndex = tonumber(index) or nil,
        reason = tostring(reason or "provider_collection_failed"),
    }
end

local function validID(value)
    value = tostring(value or "")
    return value ~= "" and string.find(value, "[^%w_%.%-]") == nil
end

local function copyProvider(provider)
    return {
        id = provider.id,
        sourceKind = provider.sourceKind,
        order = tonumber(provider.order) or 0,
        enabled = provider.enabled ~= false,
    }
end

function Registry.RegisterProvider(provider)
    if type(provider) ~= "table" then
        return false, "provider_must_be_object"
    end
    local id = tostring(provider.id or "")
    if not validID(id) then return false, "provider_id_invalid" end
    if type(provider.collect) ~= "function" then
        return false, "provider_collect_required"
    end
    if not Store:Has(id) and Store:Count() >= Registry.MAX_PROVIDERS then
        return false, "provider_limit"
    end
    Store:Register(id, provider, {
        owner = tostring(provider.owner or "ProjectHoomans"),
        replace = true,
    })
    return true, "registered"
end

function Registry.GetProvider(id)
    return Store:Get(tostring(id or ""))
end

function Registry.ProviderForSourceKind(sourceKind)
    local candidates = Registry.ListProviders()
    for _, summary in ipairs(candidates) do
        if summary.sourceKind == sourceKind then return summary.id end
    end
    return nil
end

function Registry.ListProviders()
    local output = {}
    local list = Store:List()
    for i = 1, #list do
        local provider = list[i]
        if provider.enabled ~= false then
            output[#output + 1] = copyProvider(provider)
        end
    end
    return output
end

function Registry.NormalizeCandidate(candidate, providerID, localOrder)
    if type(candidate) ~= "table" then
        return nil, "candidate_must_be_object"
    end
    local id = tostring(candidate.id or candidate.candidateID or "")
    if id == "" then return nil, "candidate_id_required" end
    local provider = Registry.GetProvider(providerID)
    if not provider then return nil, "provider_unknown" end
    if provider.enabled == false then return nil, "provider_disabled" end
    if type(candidate.frame) == "table" then
        local validSay, sayReason = Registry.HasValidInitiatingSay(candidate)
        if not validSay then
            return nil, sayReason or "initiating_say_required"
        end
    end

    local output = {}
    local key
    local value
    for key, value in pairs(candidate) do output[key] = value end
    output.id = id
    output.candidateSchema = candidate.candidateSchema
        or Registry.CANDIDATE_SCHEMA
    output.providerID = candidate.providerID or provider.id
    output.providerOrder = tonumber(candidate.providerOrder)
        or tonumber(provider.order) or 0
    output.rank = tonumber(candidate.rank) or tonumber(localOrder) or 0

    local source = type(candidate.source) == "table"
        and candidate.source or {}
    local normalizedSource = {}
    for key, value in pairs(source) do normalizedSource[key] = value end
    normalizedSource.providerID = normalizedSource.providerID
        or output.providerID
    normalizedSource.kind = normalizedSource.kind
        or provider.sourceKind
    output.source = normalizedSource
    return output
end

function Registry.NormalizeList(candidates, providerID, maximum)
    maximum = tonumber(maximum) or Registry.MAX_CANDIDATES
    if type(candidates) ~= "table" then return {}, "candidates_invalid" end
    local output = {}
    local seen = {}
    local provider = Registry.GetProvider(providerID)
    if not provider then return {}, "provider_unknown" end
    for index = 1, #candidates do
        if #output >= maximum then break end
        local candidate = Registry.NormalizeCandidate(
            candidates[index], providerID, index
        )
        if candidate and not seen[candidate.id] then
            seen[candidate.id] = true
            output[#output + 1] = candidate
        end
    end
    return output, "normalized"
end

function Registry.Collect(context, maximum)
    maximum = tonumber(maximum) or Registry.MAX_CANDIDATES
    local output = {}
    local seen = {}
    Registry._collectionDiagnostics = {}
    local providersInOrder = Registry.ListProviders()
    for _, summary in ipairs(providersInOrder) do
        if #output >= maximum then break end
        local provider = Registry.GetProvider(summary.id)
        local ok, candidatesOrError = pcall(provider.collect, context)
        if not ok then
            addCollectionDiagnostic(
                provider.id, candidatesOrError, nil
            )
        elseif type(candidatesOrError) ~= "table" then
            addCollectionDiagnostic(
                provider.id, "candidates_invalid", nil
            )
        else
            for index = 1, #candidatesOrError do
                if #output >= maximum then break end
                local candidate, reason = Registry.NormalizeCandidate(
                    candidatesOrError[index], provider.id, index
                )
                if not candidate then
                    addCollectionDiagnostic(provider.id, reason, index)
                elseif isCanonicalCandidate(candidate)
                    and not seen[candidate.id]
                then
                    seen[candidate.id] = true
                    output[#output + 1] = candidate
                end
            end
        end
    end
    return output
end

function Registry.CollectionDiagnostics()
    local output = {}
    for index, diagnostic in ipairs(Registry._collectionDiagnostics or {}) do
        output[index] = {
            providerID = diagnostic.providerID,
            candidateIndex = diagnostic.candidateIndex,
            reason = diagnostic.reason,
        }
    end
    return output
end

-- Optional/domain adapters can contribute through the same provider contract
-- without forcing the central projection to invoke every provider twice.
function Registry.CollectProvider(providerID, context, maximum)
    maximum = tonumber(maximum) or Registry.MAX_CANDIDATES
    local provider = Registry.GetProvider(providerID)
    if not provider or provider.enabled == false then return {} end
    local ok, candidates = pcall(provider.collect, context)
    if not ok or type(candidates) ~= "table" then return {} end
    return Registry.NormalizeList(candidates, provider.id, maximum)
end

function Registry.Snapshot()
    return {
        schemaVersion = Registry.VERSION,
        candidateSchema = Registry.CANDIDATE_SCHEMA,
        providers = Registry.ListProviders(),
        collectionDiagnostics = Registry.CollectionDiagnostics(),
    }
end

return Registry
