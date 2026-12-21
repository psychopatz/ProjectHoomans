-- Delegates directly to Core's PsychopatzRelationshipGraphPanel (zero duplication).
local CorePanel = require "PsychopatzCore/UI/Components/PsychopatzRelationshipGraphPanel"

PNC = PNC or {}
ISPNCRelationshipGraphPanel = CorePanel
PNC.RelationshipGraphPanel = CorePanel

return CorePanel
