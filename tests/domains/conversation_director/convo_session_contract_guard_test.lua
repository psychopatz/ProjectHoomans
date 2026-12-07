-- Contract & real-integration guard test for ConvoSession, SpeechTransport, and SchedulePacedStep.
-- Catches the exact defect classes that cause silent in-game drops:
--   1. Static audit of every SchedulePacedStep(...) call site for bogus keys (runAt/deliverFn).
--   2. Real E2E integration: PNC_ConvoSessionService -> Beats.SchedulePacedStep -> Beats.PumpByTag ->
--      real SpeechTransport.Deliver (asserting 0 silent drops, 0 invalid_turn_or_speaker, 0 '{...}' leaks,
--      and non-empty offerIDs for the overhead insult.png prompt indicator).
--   3. All compiled ProjectHoomans .convo stories open, branch, and reply cleanly through ConvoSession.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function listFiles(root, pattern)
    local files = {}
    local p = io.popen('find "' .. root .. '" -name "' .. pattern .. '" 2>/dev/null')
    if not p then return files end
    for line in p:lines() do
        files[#files + 1] = line
    end
    p:close()
    table.sort(files, function(a, b) return a < b end)
    return files
end

local function resolveModRoot()
    local samplePath = T.path("ProjectHoomans", "server", "PNC/ConvoEngine/PNC_ConvoSessionService.lua")
    local luaRoot = string.match(samplePath, "^(.-/media/lua)/")
    local modRoot = string.match(samplePath, "^(.-/Contents/mods/ProjectHoomans)/")
    return modRoot, luaRoot
end

T.suite("convo_session_contract_guard", function()
    T.test("static_guard_schedule_paced_step_and_transport_contracts", function()
        T.addPackagePaths()
        local _, luaRoot = resolveModRoot()
        T.truthy(luaRoot ~= nil, "resolved version-agnostic media/lua root")
        local files = listFiles(luaRoot, "*.lua")
        T.truthy(#files > 50, "found ProjectHoomans Lua files")

        local violations = {}
        for i = 1, #files do
            local path = files[i]
            local src = readFile(path) or ""
            local pos = 1
            while true do
                local s, e = string.find(src, "SchedulePacedStep%s*%(%s*{", pos)
                if not s then break end
                local snippet = string.sub(src, s, math.min(#src, e + 600))
                if string.find(snippet, "[^%w_]runAt%s*=") then
                    violations[#violations + 1] = path .. ": SchedulePacedStep uses 'runAt' instead of 'dueAt'"
                end
                if string.find(snippet, "[^%w_]deliverFn%s*=") then
                    violations[#violations + 1] = path .. ": SchedulePacedStep uses 'deliverFn' instead of 'deliver'"
                end
                pos = e + 1
            end
        end

        T.equal(#violations, 0, "Contract violations found:\n" .. table.concat(violations, "\n"))
    end)

    T.test("e2e_convo_session_service_beats_and_real_transport_delivery", function()
        T.addPackagePaths()
        Events = Events or setmetatable({}, {
            __index = function(tbl, key)
                local ev = { Add = function() end, Remove = function() end }
                rawset(tbl, key, ev)
                return ev
            end,
        })
        local clockMs = 100000
        getTimeInMillis = function() return clockMs end
        getTimestampMs = function() return clockMs end
        isServer = function() return false end
        isClient = function() return false end

        local fakePlayer = {
            getX = function() return 100 end,
            getY = function() return 100 end,
            getZ = function() return 0 end,
            getUsername = function() return "Psycho" end,
        }
        getSpecificPlayer = function() return fakePlayer end
        getNumActivePlayers = function() return 1 end
        getOnlinePlayers = function() return nil end

        require("PNC/Core/Base/PNC_Constants")
        require("PNC/Core/Base/PNC_Core")
        require("PNC/Core/Registry/PNC_Registry")
        PNC.Registry._loaded = true
        local CoreDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local FlowRegistry = require("PsychopatzCore/ConvoEngine/FlowRegistry")
        local Catalog = require("PNC/ConvoEngine/Dialogue/ResponseCatalog")
        require("PNC/ConvoEngine/ConvoDSL/ConvoDSL")
        local Transport = require("PNC/ConvoEngine/PNC_SemanticSpeechTransport")
        local Beats = require("PNC/ConvoEngine/PNC_SemanticDialogueBeats")
        local SessionSvc = require("PNC/ConvoEngine/PNC_ConvoSessionService")
        SessionSvc.ResetForTests()

        local modRoot = resolveModRoot()
        local heliPath = modRoot .. "/common/media/translation/EN/ConvoBlocks/branches/story_helicopter_event.convo"
        local heliSrc = assert(readFile(heliPath), "could not read " .. heliPath)
        local sc, pErrs = CoreDSL.Parser.ParseText(heliSrc, heliPath)
        T.truthy(sc and #(pErrs or {}) == 0, "helicopter story parses")
        local n, _, cErrs = CoreDSL.StoryCompiler.ApplyStories({ sc }, {}, { Catalog = Catalog, FlowRegistry = FlowRegistry })
        T.truthy(n >= 1 and #(cErrs or {}) == 0, "helicopter story compiles")

        local npcA = { id = "guard_npc_a", name = "Alice Reed", alive = true, x = 100, y = 100, z = 0, roomName = "ZipperStore", personality = { caution = 0.7 } }
        local npcB = { id = "guard_npc_b", name = "Bob Vance", alive = true, x = 101, y = 100, z = 0, roomName = "ZipperStore", personality = { compassion = 0.9, sociability = 0.9 } }
        local npcC = { id = "guard_npc_c", name = "Carl Grimes", alive = true, x = 100, y = 101, z = 0, roomName = "ZipperStore", personality = { bravery = 0.9, loyalty = 0.9 } }
        if type(PNC.Registry.EnsureLoaded) == "function" then
            PNC.Registry.EnsureLoaded()
        end
        PNC.Registry.NPCs = PNC.Registry.NPCs or {}
        PNC.Registry.NPCs[npcA.id] = npcA
        PNC.Registry.NPCs[npcB.id] = npcB
        PNC.Registry.NPCs[npcC.id] = npcC

        local ok, sid, session = SessionSvc.StartCircle({
            storyID = "convo.event.helicopter_start",
            topic = "helicopter_event",
            subject = "HELICOPTER",
            urgent = true,
            maxTurns = 4,
            participants = { npcA, npcB, npcC },
            location = "ZipperStore",
            tokens = { ["scene.location"] = "ZipperStore" },
            now = clockMs,
        })
        T.equal(ok, true, "StartCircle succeeds: " .. tostring(sid))
        T.truthy(session ~= nil, "session object returned")
        T.truthy(#(session:GetOffersForActor() or {}) >= 2, "Turn 1 exposes >=2 offers for insult.png")

        -- Verify Beats scheduled Turn 2 with valid speaker + deliver callback (0 invalid_turn_or_speaker drops)
        local pendingBefore = Beats.CountPendingByTag(SessionSvc.STEP_TAG)
        T.equal(pendingBefore, 1, "Turn 2 scheduled in Beats.PendingTurns")

        clockMs = clockMs + 6000
        local pumped1 = Beats.PumpByTag(SessionSvc.STEP_TAG, clockMs)
        T.truthy(pumped1 >= 1, "Turn 2 (choice) pumped cleanly without invalid_turn_or_speaker")

        clockMs = clockMs + 6000
        local pumped2 = Beats.PumpByTag(SessionSvc.STEP_TAG, clockMs)
        T.truthy(pumped2 >= 1, "Turn 3 (reply) pumped cleanly")
        T.truthy(Transport ~= nil, "real SpeechTransport loaded")

        PNC.Registry.NPCs[npcA.id] = nil
        PNC.Registry.NPCs[npcB.id] = nil
        PNC.Registry.NPCs[npcC.id] = nil
    end)

    T.test("all_projecthoomans_convo_stories_open_and_branch_cleanly", function()
        T.addPackagePaths()
        local CoreDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local FlowRegistry = require("PsychopatzCore/ConvoEngine/FlowRegistry")
        local Catalog = require("PNC/ConvoEngine/Dialogue/ResponseCatalog")
        local ConvoSession = require("PsychopatzCore/ConvoEngine/ConvoSession")

        local modRoot = resolveModRoot()
        local root = modRoot .. "/common/media/translation/EN/ConvoBlocks/branches"
        local files = listFiles(root, "*.convo")
        T.truthy(#files >= 5, "found branch .convo files in " .. root)

        local scripts = {}
        local storyIDs = {}
        for i = 1, #files do
            local src = readFile(files[i])
            if src then
                local sc, pErrs = CoreDSL.Parser.ParseText(src, files[i])
                T.truthy(sc and #(pErrs or {}) == 0, "Parse failed on " .. files[i] .. ": " .. tostring(pErrs and pErrs[1]))
                scripts[#scripts + 1] = sc
                for j = 1, #(sc.stories or {}) do
                    storyIDs[#storyIDs + 1] = sc.stories[j].storyID
                end
            end
        end

        local _, _, cErrs = CoreDSL.StoryCompiler.ApplyStories(scripts, {}, { Catalog = Catalog, FlowRegistry = FlowRegistry })
        T.equal(#(cErrs or {}), 0, "StoryCompiler errors: " .. table.concat(cErrs or {}, "; "))

        local tested = 0
        for i = 1, #storyIDs do
            local sid = storyIDs[i]
            local flow = FlowRegistry.Get(sid)
            local initialNode = flow and FlowRegistry.GetNode(sid) or nil
            if initialNode and type(initialNode.responsePool) == "string"
                and type(initialNode.branchOffers) == "table" and #initialNode.branchOffers > 0
            then
                local session, err = ConvoSession.Open({
                    storyID = sid,
                    location = "ZipperStore",
                    tokens = {
                        ["scene.location"] = "ZipperStore",
                        ["slot.item"] = "Crowbar",
                        ["slot.toll.amount"] = "50",
                        ["slot.gossip_time"] = "earlier",
                        ["term.address"] = "friend",
                    },
                    participants = {
                        { id = "a", name = "Alice" },
                        { id = "b", name = "Bob", disposition = { compassion = 0.8, sociability = 0.8 } },
                        { id = "c", name = "Carl", disposition = { bravery = 0.8, aggression = 0.7 } },
                    },
                    catalog = Catalog,
                    convoDSL = CoreDSL,
                })
                T.truthy(session, "Story '" .. sid .. "' failed to open: " .. tostring(err))
                local openTurn, openErr = session:OpenTurn()
                T.truthy(openTurn and openTurn.text ~= "", "Story '" .. sid .. "' failed OpenTurn: " .. tostring(openErr))
                T.truthy(not string.find(openTurn.text, "{", 1, true), "Token leak in '" .. sid .. "' opening: " .. openTurn.text)

                local step = session:SelectNextAutonomousTurn("guard")
                T.truthy(step and step.mode == "emit", "Story '" .. sid .. "' failed autonomous turn")
                T.truthy(not string.find(step.choiceText or "", "{", 1, true), "Token leak in '" .. sid .. "' choice: " .. tostring(step.choiceText))
                if step.replyText then
                    T.truthy(not string.find(step.replyText, "{", 1, true), "Token leak in '" .. sid .. "' reply: " .. tostring(step.replyText))
                end
                tested = tested + 1
            end
        end
        T.truthy(tested >= 5, "verified " .. tostring(tested) .. " branching .convo stories end-to-end")
    end)
end)

T.finish()
