-- Thin compatibility shim delegating directly to the canonical PsychopatzCore
-- faction-emblem and banner renderer (zero split system).
-- Kahlua2-safe Lua 5.1.

local CoreRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionEmblemRenderer"

PNC = PNC or {}
PNC.FactionEmblemRenderer = CoreRenderer

return CoreRenderer
