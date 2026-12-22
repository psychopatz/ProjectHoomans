-- Delegates base faction name definitions (settler, looter, refugee) to
-- PsychopatzCore. Expansion mods may place PNC-only faction definitions
-- alongside this file and register them into PsychopatzCore.FactionNames.

local CoreRegister = require "PsychopatzCore/Actors/Definitions/Factions/Register"
local CoreNames = require "PsychopatzCore/Actors/PsychopatzFactionNames"

local Register = {}

function Register.Apply(coreTarget, pncGenerator)
    local target = coreTarget or CoreNames
    local count = 0
    if CoreRegister and type(CoreRegister.Apply) == "function" then
        count = CoreRegister.Apply(target)
    end
    if pncGenerator and pncGenerator ~= target and type(pncGenerator.RegisterPool) == "function" then
        for _, pool in ipairs(CoreRegister.Definitions or {}) do
            if type(pool) == "table" and pool.id then
                pncGenerator.RegisterPool(pool.id, pool)
            end
        end
    end
    return count
end

Register.Definitions = CoreRegister.Definitions or {}

return Register
