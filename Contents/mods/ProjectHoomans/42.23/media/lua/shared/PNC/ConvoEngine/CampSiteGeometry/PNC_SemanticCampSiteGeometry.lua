-- Canonical entry point for room-backed semantic camp-site geometry.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Geometry = PNC.ConvoEngine.CampSiteGeometry or {}
PNC.ConvoEngine.CampSiteGeometry = Geometry

local CampSite = PNC.ConvoEngine.CampSite
    or require "PNC/ConvoEngine/PNC_SemanticCampSite"
local Internal = Geometry.Internal or {}
Geometry.Internal = Internal
Internal.CampSite = CampSite

Geometry.VERSION = 1
Geometry.MAX_ROOMS = 128
Geometry.MAX_LOCAL_ROOM_CANDIDATES = 64
Geometry.MAX_ROOM_SQUARES = 512
Geometry.MAX_FALLBACK_SCAN = 4096

require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_RuntimeAccess"
require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_RoomRecords"
require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_RoomAnalysis"
require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_RoomProjection"
require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_RoomEnumeration"
require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_RoomSelection"
require "PNC/ConvoEngine/CampSiteGeometry/PNC_SemanticCampSiteGeometry_SiteMembership"

-- Explicit engine-query facet for camp-zone and client hint adapters.
Geometry.RuntimeAccess = Geometry.RuntimeAccess or {}
Geometry.RuntimeAccess.Call = Internal.Call
Geometry.RuntimeAccess.Position = Internal.Position
Geometry.RuntimeAccess.RoomFor = Internal.RoomFor

return Geometry
