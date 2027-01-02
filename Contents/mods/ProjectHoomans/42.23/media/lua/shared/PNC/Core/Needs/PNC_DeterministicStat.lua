-- Thin delegate to PsychopatzCore.DeterministicStat.
-- Preserves PNC.DeterministicStat for all ProjectHoomans callers with zero
-- duplicate anchor-and-slope math.

local CoreStat = require "PsychopatzCore/Actors/PsychopatzDeterministicStat"

PNC = PNC or {}
PNC.DeterministicStat = CoreStat

return CoreStat
