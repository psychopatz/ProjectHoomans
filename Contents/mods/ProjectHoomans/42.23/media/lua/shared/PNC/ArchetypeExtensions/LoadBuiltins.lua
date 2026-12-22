--[[
    PNC Archetype Extensions Bootstrap
    Loads Core canonical archetypes, then attaches ProjectHoomans pnc.role
    extensions. Third-party mods can call PsychopatzCore.Actors.Archetypes:Extend
    directly with their own self-registering file under common/.
]]

require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"

require "PNC/ArchetypeExtensions/General"
require "PNC/ArchetypeExtensions/Medic"
require "PNC/ArchetypeExtensions/Mechanic"
require "PNC/ArchetypeExtensions/Provisioner"
require "PNC/ArchetypeExtensions/Builder"
require "PNC/ArchetypeExtensions/Scavenger"
