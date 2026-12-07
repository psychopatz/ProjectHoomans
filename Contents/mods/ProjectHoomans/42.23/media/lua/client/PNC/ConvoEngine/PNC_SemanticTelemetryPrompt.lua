-- Client prompt shown when semantic policy asks the player to clarify.
require "PsychopatzCore/UI/PsychopatzUI"
require "ISUI/ISComboBox"
require "ISUI/ISLabel"
require "PNC/ConvoEngine/Dialogue/Policy"
require "PNC/ConvoEngine/PNC_SemanticTelemetryStorage"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local TelemetryPrompt = PNC.ConvoEngine.SemanticTelemetryPrompt or {}
PNC.ConvoEngine.SemanticTelemetryPrompt = TelemetryPrompt
TelemetryPrompt.Queue = TelemetryPrompt.Queue or {}
TelemetryPrompt.Seen = TelemetryPrompt.Seen or {}
TelemetryPrompt.SeenOrder = TelemetryPrompt.SeenOrder or {}
TelemetryPrompt.Internal = TelemetryPrompt.Internal or {}

require "PNC/ConvoEngine/PNC_SemanticTelemetryPrompt_Window"
require "PNC/ConvoEngine/PNC_SemanticTelemetryPrompt_Queue"

return TelemetryPrompt
