-- Declarative metadata for detailed relationship kinds used by dialogue.
--
-- This registry is deliberately not a persistence owner. Starting Companion
-- records continue to store their detailed relationshipKind; dialogue derives
-- a transient bond class and localized term keys from this metadata.
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"

PNC = PNC or {}
PNC.RelationshipKinds = PNC.RelationshipKinds or {}

local Registry = PNC.RelationshipKinds

Registry.VERSION = 1
Registry.SCHEMA = "pnc.relationship.kind.v1"
Registry.MAX_DEFINITIONS = 64

local VALID_CLASSES = {
    friend = true,
    family = true,
    lover = true,
}

local Store = Registry.Store or PC_Registry.New("pnc.relationship_kinds", {
    onDuplicate = "reject",
    orderBy = "id_asc",
})
Registry.Store = Store
local definitions = Store._entries
Registry._definitions = definitions

local function normalized(value)
    value = tostring(value or "")
    value = string.lower(value)
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function copyDefinition(definition)
    if type(definition) ~= "table" then return nil end
    local terms = type(definition.termKeys) == "table"
        and definition.termKeys or {}
    return {
        kind = definition.kind,
        class = definition.class,
        productionSupported = definition.productionSupported == true,
        termKeys = {
            reference = terms.reference,
            address = terms.address,
        },
    }
end

function Registry.Register(definition)
    if type(definition) ~= "table" then
        return false, "relationship_kind_definition_required"
    end
    local kind = normalized(definition.kind)
    local class = normalized(definition.class)
    local terms = definition.termKeys
    if kind == "" then return false, "relationship_kind_required" end
    if not VALID_CLASSES[class] then
        return false, "relationship_kind_class_invalid"
    end
    if type(terms) ~= "table"
        or normalized(terms.reference) == ""
        or normalized(terms.address) == ""
    then
        return false, "relationship_kind_terms_required"
    end
    local existing = Store:Get(kind)
    if existing then
        if existing.class == class
            and existing.termKeys.reference == terms.reference
            and existing.termKeys.address == terms.address
        then
            return true, "already_registered"
        end
        return false, "relationship_kind_duplicate"
    end
    if Store:Count() >= Registry.MAX_DEFINITIONS then
        return false, "relationship_kind_limit"
    end
    Store:Register(kind, {
        kind = kind,
        class = class,
        productionSupported = definition.productionSupported == true,
        termKeys = {
            reference = tostring(terms.reference),
            address = tostring(terms.address),
        },
    }, { owner = "ProjectHoomans" })
    return true, "registered"
end

function Registry.GetDefinition(kind)
    return copyDefinition(Store:Get(normalized(kind)))
end

function Registry.GetDefinitions()
    local output = {}
    local list = Store:List()
    for i = 1, #list do
        if #output >= Registry.MAX_DEFINITIONS then break end
        output[#output + 1] = copyDefinition(list[i])
    end
    return output
end

-- Normal production catalogs must describe kinds that a live producer can
-- actually create. Keep GetDefinitions extensible for diagnostics and addon
-- registration, but give consumers a truthful normal-mode projection.
function Registry.GetProductionDefinitions()
    local output = {}
    local list = Store:List()
    for i = 1, #list do
        local definition = list[i]
        if definition.productionSupported == true
            and #output < Registry.MAX_DEFINITIONS
        then
            output[#output + 1] = copyDefinition(definition)
        end
    end
    return output
end

function Registry.Project(kind, source)
    local definition = Registry.GetDefinition(kind)
    if not definition then return nil end
    return {
        class = definition.class,
        kind = definition.kind,
        source = tostring(source or "starting_companion_trait"),
        term = {
            referenceKey = definition.termKeys.reference,
            addressKey = definition.termKeys.address,
        },
    }
end

local BUILTINS = {
    { kind = "friend", class = "friend", productionSupported = true },
    { kind = "lover", class = "lover", productionSupported = true },
    { kind = "partner", class = "lover", productionSupported = false },
    { kind = "spouse", class = "lover", productionSupported = false },
    { kind = "mother", class = "family", productionSupported = true },
    { kind = "father", class = "family", productionSupported = true },
    { kind = "sister", class = "family", productionSupported = true },
    { kind = "brother", class = "family", productionSupported = true },
    { kind = "cousin", class = "family", productionSupported = false },
}

for index = 1, #BUILTINS do
    local definition = BUILTINS[index]
    Registry.Register({
        kind = definition.kind,
        class = definition.class,
        productionSupported = definition.productionSupported,
        termKeys = {
            reference = "UI_PNC_SemanticAddressing_RelationshipTerm_"
                .. definition.kind:gsub("^%l", string.upper) .. "_Reference",
            address = "UI_PNC_SemanticAddressing_RelationshipTerm_"
                .. definition.kind:gsub("^%l", string.upper) .. "_Address",
        },
    })
end

return Registry
