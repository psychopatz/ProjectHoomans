-- Thin compatibility shim delegating directly to the canonical PsychopatzCore
-- faction-emblem schema, generator, and contrast pipeline (zero split system).
-- Kahlua2-safe Lua 5.1.

local CoreEmblems = require "PsychopatzCore/Actors/PsychopatzFactionEmblems"

PNC = PNC or {}
PNC.FactionEmblems = CoreEmblems

return CoreEmblems
