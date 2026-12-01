-- Unified Group & Faction Navigation Service (SP/MP identical).
-- Unifies AI factions, player colonists/followers, and convoys under one
-- adaptive subgroup corridor pipeline with interior-safe formation slots,
-- doorway bottleneck reservation tokens, and Priority 0-4 preemption.

PNC = PNC or {}
PNC.GroupNavigationService = PNC.GroupNavigationService or {}
PNC.GroupNavigationService.Internal = PNC.GroupNavigationService.Internal or {}

require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Preemption"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Bottleneck"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Formation"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Clustering"
require "PNC/Core/Pathing/PNC_GroupNavigationService/PNC_GroupNavigationService_Portal"

return PNC.GroupNavigationService
