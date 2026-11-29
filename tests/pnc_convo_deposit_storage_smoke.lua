-- Regression coverage for dedicated deposit_storage.convo + semantic command wiring.
local T = require "tests/support/test"

T.addPackagePaths()

local ConvoParser = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL_Parser"

-- 1. Parse deposit_storage.convo directly via ConvoDSL_Parser (zero syntax errors)
local convoPath = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/exchanges/deposit_storage.convo"
local handle = assert(io.open(convoPath, "r"), "deposit_storage.convo must exist")
local rawText = handle:read("*a")
handle:close()

local parsed, parseErr = ConvoParser.ParseText(rawText, convoPath, "EN")
T.truthy(parsed, "deposit_storage.convo parses cleanly: " .. tostring(parseErr))
T.equal(#(parsed.errors or {}), 0, "deposit_storage.convo has zero parser errors")

local foundExchange = false
local foundDialogues = {}
local foundExtends = {}
for _, plan in ipairs(parsed.plans or {}) do
    if plan.id == "command.deposit_storage" then
        foundExchange = true
        T.truthy(plan.replies and plan.replies.queued and plan.replies.rejected and plan.replies.failed, "command.deposit_storage defines queued/rejected/failed replies")
    end
end
T.equal(foundExchange, true, "exchange command.deposit_storage present in deposit_storage.convo")

for _, pool in ipairs(parsed.pools or {}) do
    local pid = tostring(pool.id or pool.poolID or pool.name or "")
    if pool.kind == "extend" or pool.extend == true then
        foundExtends[pid] = true
    else
        foundDialogues[pid] = true
    end
end
T.equal(foundDialogues["command.companion.deposit_storage"], true, "dialogue command.companion.deposit_storage present")
T.equal(foundDialogues["command.player.deposit_storage"], true, "dialogue command.player.deposit_storage present")
T.equal(foundDialogues["command.reply.deposit_storage"], true, "dialogue command.reply.deposit_storage present")
T.equal(foundExtends["semantic.command.player"], true, "extend semantic.command.player present")
T.equal(foundExtends["semantic.command.reply"], true, "extend semantic.command.reply present")

-- 2. Verify IntentDataset_EN contains deposit_storage with natural-language variants
local ds = require "PNC/ConvoEngine/Intents/IntentDataset_EN"
local depositIntent = nil
for _, entry in ipairs(ds.intents or ds.entries or {}) do
    if entry.id == "deposit_storage" then
        depositIntent = entry
        break
    end
end
T.truthy(depositIntent, "IntentDataset_EN registers deposit_storage intent")
T.equal(depositIntent.action, "DEPOSIT_STORAGE", "deposit_storage maps to DEPOSIT_STORAGE action")
local hasTargetPhrase = false
for _, ex in ipairs(depositIntent.examples or {}) do
    if ex == "deposit your loot at the base" then
        hasTargetPhrase = true
        break
    end
end
T.equal(hasTargetPhrase, true, "IntentDataset_EN includes 'deposit your loot at the base'")
T.truthy(#(depositIntent.examples or {}) >= 15, "IntentDataset_EN includes rich phrasing variants")

-- 3. Verify SemanticCommandAdapter resolves DEPOSIT_STORAGE -> deposit_storage with contextual replies
PNC = PNC or {}
PNC.Semantics = PNC.Semantics or {}
PNC.Client = PNC.Client or {}
T.load("ProjectHoomans", "client", "PNC/Semantics/PNC_SemanticCommandAdapter_Registry.lua")
T.load("ProjectHoomans", "client", "PNC/Semantics/PNC_SemanticCommandAdapter_CompanionActions.lua")
T.load("ProjectHoomans", "client", "PNC/Semantics/PNC_SemanticCommandAdapter_ContextualResponses.lua")
T.load("ProjectHoomans", "client", "PNC/Semantics/PNC_SemanticCommandAdapter_Dispatch.lua")

local Adapter = PNC.Semantics.CommandAdapter
local cmdId, resolveErr = Adapter.Resolve({ action = "DEPOSIT_STORAGE" }, {})
T.equal(cmdId, "deposit_storage", "DEPOSIT_STORAGE resolves to companion command deposit_storage (" .. tostring(resolveErr) .. ")")
local def = Adapter.Actions.DEPOSIT_STORAGE
T.truthy(def and def.responsePools and def.responsePools.queued, "DEPOSIT_STORAGE has queued response pool")
T.equal(def.responsePools.queued.templateID, "command.deposit_storage.queued", "queued templateID matches exchange")
T.truthy(#(def.responsePools.queued.variants or {}) >= 5, "contextual queued variants attached")

-- 4. Verify CompanionCommandDefinitions.deposit_storage delegates to RequestNPCCourierDeposit
local capturedCall = nil
PNC.Const = PNC.Const or { ORDER_FOLLOW = "follow", ORDER_GUARD = "guard", ORDER_CAMP = "camp", ORDER_ROAM = "roam" }
PNC.Core = PNC.Core or { Now = function() return 1000 end }
PNC.CompanionCommands = {
    Registered = {},
    RegisterGroup = function() end,
    Register = function(spec)
        PNC.CompanionCommands.Registered[spec.id] = spec
    end,
}
PNC.ColonyStorageService = {
    RequestNPCCourierDeposit = function(player, args, opts)
        capturedCall = { player = player, args = args, opts = opts }
        return true, "courier_returning_home"
    end,
}
T.load("ProjectHoomans", "shared", "PNC/Core/Commands/PNC_CompanionCommandDefinitions.lua")

local depositCmd = PNC.CompanionCommands.Registered.deposit_storage
T.truthy(depositCmd, "deposit_storage registered in CompanionCommandDefinitions")
T.equal(depositCmd.radioRelay, true, "deposit_storage supports radio relay")
local mockPlayer = { getUsername = function() return "psychopatz" end }
local mockRecord = { id = "npc:alta" }
local ok, reason = depositCmd.apply(mockRecord, mockPlayer)
T.equal(ok, true, "deposit_storage apply succeeds")
T.equal(reason, "courier_returning_home", "deposit_storage returns courier_returning_home")
T.truthy(capturedCall, "deposit_storage delegated to RequestNPCCourierDeposit")
T.equal(capturedCall.args.npcId, "npc:alta", "delegated npcId matches record.id")
T.equal(capturedCall.opts.allowFollowOverride, true, "delegated with allowFollowOverride=true")


-- 5. Verify reason-specific replies and round-trip exchange in deposit_storage.convo
local foundReturnExchange = false
for _, plan in ipairs(parsed.plans or {}) do
    if plan.id == "command.deposit_storage" then
        T.truthy(plan.replies.rejected_no_items, "deposit_storage has rejected_no_items reply")
        T.truthy(plan.replies.rejected_no_stockpile, "deposit_storage has rejected_no_stockpile reply")
        T.truthy(plan.replies.rejected_storage_full, "deposit_storage has rejected_storage_full reply")
        T.truthy(plan.replies.completed_partial, "deposit_storage has completed_partial reply")
    elseif plan.id == "command.deposit_storage_return" then
        foundReturnExchange = true
        T.truthy(plan.replies and plan.replies.queued and plan.replies.rejected and plan.replies.failed,
            "deposit_storage_return has queued/rejected/failed replies")
    end
end
T.equal(foundReturnExchange, true, "exchange command.deposit_storage_return present")

-- 6. Verify proactive branching story_pack_full_deposit.convo parses cleanly
local storyPath = "Contents/mods/ProjectHoomans/common/media/translation/EN/ConvoBlocks/branches/story_pack_full_deposit.convo"
local sh = assert(io.open(storyPath, "r"), "story_pack_full_deposit.convo must exist")
local storyText = sh:read("*a")
sh:close()
local parsedStory, storyErr = ConvoParser.ParseText(storyText, storyPath, "EN")
T.truthy(parsedStory, "story_pack_full_deposit.convo parses cleanly: " .. tostring(storyErr))
T.equal(#(parsedStory.errors or {}), 0, "story_pack_full_deposit.convo has zero parser errors")
T.truthy(#(parsedStory.stories or {}) >= 1, "story_pack_full_deposit.convo defines convo.pack_full_deposit")

-- 7. Verify DEPOSIT_STORAGE_RETURN adapter + command delegation
local retCmdId = Adapter.Resolve({ action = "DEPOSIT_STORAGE_RETURN" }, {})
T.equal(retCmdId, "deposit_storage_return", "DEPOSIT_STORAGE_RETURN resolves to deposit_storage_return")
local retCmd = PNC.CompanionCommands.Registered.deposit_storage_return
T.truthy(retCmd, "deposit_storage_return registered in CompanionCommandDefinitions")
capturedCall = nil
local retOk = retCmd.apply(mockRecord, mockPlayer)
T.equal(retOk, true, "deposit_storage_return apply succeeds")
T.equal(capturedCall and capturedCall.args and capturedCall.args.returnAfterDeposit, true,
    "deposit_storage_return passes returnAfterDeposit=true")


-- 8. Verify real Semantic.Parser + DialoguePolicy.Process resolves all phrasing variants
local Catalog = require "PNC/Semantics/PNC_SemanticCatalog"
local Policy = require "PNC/ConvoEngine/Dialogue/Policy"
Catalog.Register()

local expectedPhrases = {
    { text = "store your loot at the base", action = "DEPOSIT_STORAGE" },
    { text = "deposit your loot at the base", action = "DEPOSIT_STORAGE" },
    { text = "deposit your loot", action = "DEPOSIT_STORAGE" },
    { text = "drop off your loot at base", action = "DEPOSIT_STORAGE" },
    { text = "stash your gear in storage", action = "DEPOSIT_STORAGE" },
    { text = "unload at base", action = "DEPOSIT_STORAGE" },
    { text = "drop your loot at home", action = "DEPOSIT_STORAGE" },
    { text = "drop your loot at base and come back", action = "DEPOSIT_STORAGE_RETURN" },
    { text = "deposit your loot and come back", action = "DEPOSIT_STORAGE_RETURN" },
    { text = "store your loot at the base and return", action = "DEPOSIT_STORAGE_RETURN" },
    { text = "camp at the kitchen", action = "CAMP" },
    { text = "go home", action = "GO" },
}
for _, row in ipairs(expectedPhrases) do
    local ir, dec = Policy.Process(row.text, nil, {}, {})
    T.equal(ir and ir.action, row.action,
        "Policy.Process action for '" .. row.text .. "'")
    T.equal(dec and dec.branch, "COMMAND_ACCEPTED",
        "Policy.Process branch for '" .. row.text .. "'")
end

T.finish("pnc_convo_deposit_storage_smoke")
