-- Data-only social language definitions for the semantic layer.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Social = PNC.ConvoEngine.SocialCatalog or {}
PNC.ConvoEngine.SocialCatalog = Social

require "PNC/ConvoEngine/Social/Catalog_Definitions"
-- [folded from Catalog_Register.lua]
do
-- Delegates portable social concepts & patterns (INSULT, HOSTILE_REMARK,
-- PROFANITY, THREATEN, APOLOGIZE, THANK, COMPLIMENT, COMPLAIN,
-- SELF_REFLECTION, relationship-status questions) to PsychopatzCore.
-- ProjectHoomans registers only its adopter-owned pack patterns on top.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Social = PNC.ConvoEngine.SocialCatalog or {}
PNC.ConvoEngine.SocialCatalog = Social
local Internal = Social.Internal or {}
Social.Internal = Internal
local Registry = Internal.Registry
local registerDirectedPattern = Internal.RegisterDirectedPattern
local CoreSocialNLU = require "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU"

function Social.Register()
    if CoreSocialNLU and type(CoreSocialNLU.Register) == "function" then
        CoreSocialNLU.Register(true)
    end
    local registry = require "PNC/ConvoEngine/Registry"
    local packList = type(registry) == "table" and type(registry.PACKS) == "table" and registry.PACKS or {}
    for _, pack in ipairs(packList) do
        if type(pack) == "table" and type(pack.patterns) == "table" then
            for _, pat in ipairs(pack.patterns) do
                if type(pat) == "table" and type(pat.id) == "string"
                    and type(pat.emit) == "table" and pat.emit.speechAct
                    and type(registerDirectedPattern) == "function"
                then
                    registerDirectedPattern(
                        pat.id,
                        pat.match or {},
                        pat.emit.speechAct,
                        pat.emit.severity or "moderate",
                        pat.confidence or 0.9,
                        pat.priority or 50
                    )
                end
            end
        end
    end
    Social.registered = true
    Social.registryRevision = Registry and Registry.GetRevision and Registry.GetRevision() or 0
    return true, Social.registryRevision
end

Social.Register()
end

return Social
