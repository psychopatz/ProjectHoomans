--[[
    PNC Archetype Loader
    Ensures PsychopatzCore canonical archetypes and ProjectHoomans pnc.role
    extensions are registered once.
]]

PNC = PNC or {}
PNC.Archetypes = PNC.Archetypes or {}

local Archetypes = PNC.Archetypes
local Core = PNC.Core

local function loadDefaults()
    require "PNC/ArchetypeExtensions/LoadBuiltins"
    local count = Archetypes.List and Core and Core.TableSize
        and Core.TableSize(Archetypes.List()) or 0
    if Core and Core.LogInfo then
        Core.LogInfo("PNC archetype extensions ready. registeredDefinitions=" .. tostring(count))
    end
    if count <= 1 and Core and Core.LogWarn then
        Core.LogWarn("PNC archetype registry is nearly empty after bootstrap. Check Core/PH load order.")
    end
end

loadDefaults()
