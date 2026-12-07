-- Compatibility seam for existing PNC callers.
--
-- Predicate language/evaluation is Core-owned.  PNC keeps this module path
-- only so existing semantic/director callers consume the public Core contract
-- without a duplicate evaluator.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Predicate = require
    "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPredicate"
PNC.ConvoEngine.Predicate = Predicate

return Predicate
