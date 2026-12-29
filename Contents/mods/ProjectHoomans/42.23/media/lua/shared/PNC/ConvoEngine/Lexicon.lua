-- Thin delegator to PsychopatzCore.ConvoEngine.SurfaceLexicon (S3).
-- Zero duplicated expansion logic; preserves existing require path for PH callers.
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.Lexicon = SurfaceLexicon
return SurfaceLexicon
