-- Authoritative semantic camp site resolver composition root.
-- Shared normalization loads before hint validation and broad resolution.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticDiagnostics"

local Resolver = PNC.ConvoEngine.CampSiteResolver or {}
PNC.ConvoEngine.CampSiteResolver = Resolver
Resolver.Internal = Resolver.Internal or {}

require "PNC/ConvoEngine/CampSiteResolver/PNC_SemanticCampSiteResolver_Core"
require "PNC/ConvoEngine/CampSiteResolver/PNC_SemanticCampSiteResolver_Validation"
require "PNC/ConvoEngine/CampSiteResolver/PNC_SemanticCampSiteResolver_Resolve"

return Resolver
