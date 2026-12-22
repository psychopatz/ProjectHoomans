-- Stable response-catalog entry point.
-- Selection stays deterministic while pool providers remain independently
-- loadable and the public ResponseCatalog object remains unchanged.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Catalog = PNC.ConvoEngine.ResponseCatalog or {}
PNC.ConvoEngine.ResponseCatalog = Catalog
local ConversationRegistry = require
    "PNC/ConvoEngine/Registry"

local Core = require
    "PNC/ConvoEngine/Dialogue/ResponseCatalog_Core"
local registerCatalog = require
    "PNC/ConvoEngine/Dialogue/ResponseCatalog_Registration"
local installSelection = require
    "PNC/ConvoEngine/Dialogue/ResponseCatalog_Selection"
local registerConversationPools = require
    "PNC/ConvoEngine/Dialogue/ResponseCatalog_Conversation"

Core.install(Catalog)
registerCatalog(Catalog, Core)
installSelection(Catalog, Core)

-- Self-registering Lua Dialogue packs under PNC/Dialogue/ are the single
-- authored response authority.

registerConversationPools(
    Catalog,
    ConversationRegistry and ConversationRegistry.RESPONSE_POOLS
)

return Catalog
