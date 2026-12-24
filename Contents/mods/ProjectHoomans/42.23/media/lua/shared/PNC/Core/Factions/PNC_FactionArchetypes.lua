-- Thin Project Hoomans query/extension view over PsychopatzCore's canonical
-- SurvivorWorld.FactionProfiles registry. Zero duplicate faction definitions
-- live here; Hoomans attaches only its `ProjectHoomans` behavior/mobile policy.

PNC = PNC or {}
PNC.FactionArchetypes = PNC.FactionArchetypes or {}

local Archetypes = PNC.FactionArchetypes
local CoreProfiles = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldFactionProfiles"
local LoadoutBuiltins = require "PsychopatzCore/Actors/PsychopatzLoadoutBuiltins"
local SOURCE_ID = "ProjectHoomans"

-- Ensure Core's canonical self-registering faction profiles (settler, looter, refugee)
-- are loaded before attaching Hoomans policy extensions.
LoadoutBuiltins.EnsureFactionProfiles()

local HOOMANS_EXTENSIONS = {
    settler = {
        behavior = { hostileToOutsiders = false },
        mobile = {
            enabled = false,
            npcArchetype = "general",
            hostile = false,
        },
    },
    looter = {
        behavior = { hostileToOutsiders = false },
        mobile = {
            enabled = true,
            npcArchetype = "scavenger",
            hostile = true,
        },
    },
    refugee = {
        behavior = { hostileToOutsiders = false },
        mobile = {
            enabled = true,
            npcArchetype = "drifter",
            hostile = false,
        },
    },
}

local function copy(value)
    local output = {}
    if type(value) ~= "table" then return value end
    for key, item in pairs(value) do
        output[key] = type(item) == "table" and copy(item) or item
    end
    return output
end

local CUSTOM = {}
local MAX_CUSTOM = 32

local function validID(value)
    return type(value) == "string"
        and #value > 0 and #value <= 128
        and string.match(value, "^[%w_%-%.:]+$") ~= nil
end

local function normalizeMobile(value, allowedRoles, defaultRole)
    value = type(value) == "table" and value or {}
    local roleOrder = {}
    for index = 1, math.min(#(value.roleOrder or {}), 32) do
        local role = value.roleOrder[index]
        if type(role) == "string"
            and allowedRoles[role] == true
        then
            roleOrder[#roleOrder + 1] = role
        end
    end
    if #roleOrder == 0 and defaultRole then
        roleOrder[1] = defaultRole
    end
    return {
        enabled = value.enabled == true,
        roleOrder = roleOrder,
        npcArchetype = type(value.npcArchetype) == "string"
            and value.npcArchetype ~= "" and value.npcArchetype
            or "general",
        hostile = value.hostile == true,
    }
end

local function customCount()
    local count = 0
    for _ in pairs(CUSTOM) do count = count + 1 end
    return count
end

for profileID, ext in pairs(HOOMANS_EXTENSIONS) do
    local coreProfile = CoreProfiles.Get(profileID)
    if coreProfile then
        local mobileExt = copy(ext.mobile)
        mobileExt.roleOrder = copy(coreProfile.roster or {})
        CoreProfiles.Extend(profileID, {
            capabilities = { mobile = mobileExt.enabled == true },
            extensions = {
                [SOURCE_ID] = {
                    behavior = copy(ext.behavior),
                    mobile = mobileExt,
                },
            },
        })
    end
end

local function projectProfile(profile)
    if not profile then return nil end
    local extension = profile.extensions
        and profile.extensions[SOURCE_ID] or {}
    if type(extension) ~= "table"
        or (extension.mobile == nil and extension.behavior == nil)
    then
        for _, candidate in pairs(profile.extensions or {}) do
            if type(candidate) == "table"
                and (candidate.mobile ~= nil or candidate.behavior ~= nil)
            then
                extension = candidate
                break
            end
        end
    end
    local mobile = copy(extension.mobile)
    if type(mobile) == "table" and (#(mobile.roleOrder or {}) == 0) then
        mobile.roleOrder = copy(profile.roster or {})
    end
    local behavior = extension.behavior or {
        hostileToOutsiders = false,
    }
    return {
        id = profile.id,
        label = profile.label,
        description = profile.description,
        allowedRoles = copy(profile.allowedRoles),
        defaultRole = profile.defaultRole,
        roster = copy(profile.roster or {}),
        roleArchetypes = copy(profile.roleArchetypes or {}),
        defaultArchetypeID = profile.defaultArchetypeID or "general",
        kitModifiers = copy(profile.kitModifiers),
        behavior = copy(behavior),
        policyDefaults = copy(profile.policyDefaults),
        capabilities = copy(profile.capabilities),
        sourceMod = profile.sourceMod,
        mobile = mobile,
    }
end

function Archetypes.Get(archetypeID)
    return projectProfile(CoreProfiles.Get(archetypeID))
end

function Archetypes.Exists(archetypeID)
    return CoreProfiles.Exists(archetypeID)
end

function Archetypes.ResolveMemberRoleAndArchetype(archetypeID, memberIndex, seed)
    return CoreProfiles.ResolveMemberRoleAndArchetype(archetypeID, memberIndex, seed)
end

function Archetypes.HasCapability(archetypeID, capability)
    local profile = CoreProfiles.Get(archetypeID)
    return profile ~= nil
        and type(profile.capabilities) == "table"
        and profile.capabilities[tostring(capability or "")] == true
end

function Archetypes.FindByCapability(capability)
    for _, profile in ipairs(CoreProfiles.List()) do
        if type(profile.capabilities) == "table"
            and profile.capabilities[tostring(capability or "")] == true
        then
            return profile.id
        end
    end
    return nil
end

function Archetypes.List()
    local output = {}
    for _, profile in ipairs(CoreProfiles.List()) do
        output[profile.id] = projectProfile(profile)
    end
    return output
end

function Archetypes.IsRoleAllowed(archetypeID, role)
    local definition = CoreProfiles.Get(archetypeID)
    return definition ~= nil
        and definition.allowedRoles[role] == true
end

function Archetypes.GetDefaultRole(archetypeID)
    local definition = CoreProfiles.Get(archetypeID)
    return definition and definition.defaultRole or "civilian"
end

function Archetypes.GetPolicyDefaults(archetypeID)
    local definition = CoreProfiles.Get(archetypeID)
    return definition and copy(definition.policyDefaults) or nil
end

function Archetypes.SupportsMobile(archetypeID)
    local definition = CoreProfiles.Get(archetypeID)
    return definition ~= nil
        and definition.capabilities ~= nil
        and definition.capabilities.mobile == true
end

function Archetypes.GetMobileRoleOrder(archetypeID)
    local definition = projectProfile(CoreProfiles.Get(archetypeID))
    if not definition then return nil end
    local mobile = definition.mobile
    if mobile and type(mobile.roleOrder) == "table" and #mobile.roleOrder > 0 then
        return copy(mobile.roleOrder)
    end
    return copy(definition.roster)
end

function Archetypes.GetMobileNPCArchetype(archetypeID)
    local definition = projectProfile(CoreProfiles.Get(archetypeID))
    if not definition then return nil end
    local mobile = definition.mobile
    return (mobile and mobile.npcArchetype) or definition.defaultArchetypeID or "general"
end

function Archetypes.IsMobileHostile(archetypeID)
    local definition = projectProfile(CoreProfiles.Get(archetypeID))
    local mobile = definition and definition.mobile or nil
    return mobile and mobile.hostile == true or false
end

function Archetypes.Register(archetypeID, definition)
    if not validID(archetypeID) then
        return false, "faction_archetype_id_invalid"
    end
    if CoreProfiles.Exists(archetypeID) then
        return false, "faction_archetype_exists"
    end
    if customCount() >= MAX_CUSTOM then
        return false, "faction_archetype_capacity"
    end
    if type(definition) ~= "table"
        or type(definition.allowedRoles) ~= "table"
    then
        return false, "faction_archetype_definition_required"
    end

    local allowedRoles = {}
    for role, enabled in pairs(definition.allowedRoles) do
        if type(role) == "string" and enabled == true then
            allowedRoles[role] = true
        end
    end
    local defaultRole = definition.defaultRole
    if type(defaultRole) ~= "string"
        or not allowedRoles[defaultRole]
    then
        return false, "faction_archetype_default_role_invalid"
    end

    local policyDefaults = type(definition.policyDefaults) == "table"
        and copy(definition.policyDefaults) or {
            aggression = 0.5,
            retaliation = 0.5,
            caution = 0.5,
            hospitality = 0.5,
            opportunism = 0.5,
            outsiderPolicy = "neutral",
            warThreshold = 70,
            peaceThreshold = 25,
        }
    local mobile = normalizeMobile(definition.mobile, allowedRoles, defaultRole)
    local capabilities = copy(definition.capabilities)
    capabilities = type(capabilities) == "table" and capabilities or {}
    capabilities.mobile = mobile.enabled == true
    local registered, reason = CoreProfiles.Register(archetypeID, {
        label = tostring(definition.label or archetypeID),
        description = tostring(definition.description or ""),
        sourceMod = SOURCE_ID,
        allowedRoles = allowedRoles,
        defaultRole = defaultRole,
        roster = copy(definition.roster or mobile.roleOrder),
        roleArchetypes = copy(definition.roleArchetypes or {}),
        defaultArchetypeID = definition.defaultArchetypeID or mobile.npcArchetype or "general",
        kitModifiers = copy(definition.kitModifiers),
        policyDefaults = policyDefaults,
        capabilities = capabilities,
        extensions = {
            [SOURCE_ID] = {
                behavior = copy(definition.behavior or { hostileToOutsiders = false }),
                mobile = mobile,
            },
        },
    })
    if not registered then
        return false, reason or "faction_archetype_registration_failed"
    end
    CUSTOM[archetypeID] = true
    return true
end

function Archetypes.IsCustom(archetypeID)
    return CUSTOM[archetypeID] == true
end

function Archetypes.ResetCustomForTests()
    for archetypeID in pairs(CUSTOM) do
        CoreProfiles.Unregister(archetypeID)
        CUSTOM[archetypeID] = nil
    end
end

function Archetypes.IsHostileToOutsiders(archetypeID)
    local definition = projectProfile(CoreProfiles.Get(archetypeID))
    return definition ~= nil
        and definition.behavior ~= nil
        and definition.behavior.hostileToOutsiders == true
end

return Archetypes
