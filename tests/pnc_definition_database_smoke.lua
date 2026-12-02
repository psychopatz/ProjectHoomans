local T = require "tests/support/test"

T.addPackagePaths()
local mem, StoreManager = T.installMemoryStorage()

local indexContent = [[
{"schemaVersion":2,"kind":"ProjectHoomans.DefinitionIndex","entries":[
{"definitionType":"npc","fileName":"Example.txt","displayName":"Example"},
{"definitionType":"starter","fileName":"Family.txt","displayName":"Family"}
]}
]]

PNC = {}
local Database = require "PNC/Core/Definitions/PNC_DefinitionDatabase"
assert(StoreManager.saveLocalText("hoomans", Database.INDEX_PATH, indexContent))

local npcEntries = Database.List("npc")
local starterEntries = Database.List("starter")
local index = Database.ReadIndex()

T.equal(#npcEntries, 1,
    "definition index lists NPC entries without crashing")
T.equal(npcEntries[1].fileName, "Example.txt",
    "definition index preserves the NPC filename")
T.equal(#starterEntries, 1,
    "definition index lists starter entries independently")
T.equal(#index.files, 1,
    "definition index exposes its derived NPC file list")
T.equal(index.files[1], "Example.txt",
    "derived NPC file list contains the expected filename")

T.truthy(Database.Delete('starter', 'Family.txt'), 'indexed preset can be deleted')
T.equal(#Database.List('starter'), 0, 'deleted preset is absent from subsequent index reads')
T.equal(#Database.List('npc'), 1, 'deleting a starter preset preserves other namespaces')
local deletedPayload = StoreManager.loadLocalText("hoomans", Database.GetPath('starter', 'Family.txt'))
T.truthy(deletedPayload and string.find(deletedPayload, 'DeletedDefinition', 1, true),
    'old payload is replaced by a non-loadable deletion marker')
local before = StoreManager.loadLocalText("hoomans", Database.INDEX_PATH)
T.falsy(Database.Delete('npc', '../outside.txt'), 'deletion rejects path traversal')
T.falsy(Database.Delete('npc', 'Unindexed.txt'), 'deletion cannot target an unindexed file')
T.equal(StoreManager.loadLocalText("hoomans", Database.INDEX_PATH), before,
    'rejected deletion cannot change index state')

T.finish("pnc_definition_database_smoke")
