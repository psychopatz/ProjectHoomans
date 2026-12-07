-- Identity claim registration hub.
--
-- Keep this public path stable; spokes own shared grammar construction,
-- direct name claims, and alias-style introductions.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.Catalog or {}
local Internal = Catalog.Internal or {}
Catalog.Internal = Internal

require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_Identity_Core"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_Identity_Direct"
require "PNC/ConvoEngine/SemanticCatalog/PNC_SemanticCatalog_Identity_Aliases"

function Internal.RegisterIdentityPatterns()
    Internal.RegisterIdentityDirectPatterns()
    Internal.RegisterIdentityAliasPatterns()
end

return Internal
