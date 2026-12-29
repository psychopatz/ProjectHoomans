-- ProjectHoomans unified 12-primitive ActionPlanService, WorldTargetCatalog,
-- displacement stall watchdog, combat pause/resume, soft step-failure continuation,
-- shared locator/RingCache cleanup, compliance gate, introspection & L1-L5 tests.
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")

T.suite("semantics_convo_engine.unified_action_plan_primitives_and_cleanup", function()
    T.test("world_target_catalog_12_primitives_and_compliance_gate", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common_shared" }, { "ProjectHoomans", "shared" },
        })
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        require "PsychopatzCore/Definitions/Intents/SocialIntents_EN"
        require "PsychopatzCore/Definitions/Intents/Packs/SpatialAndNavigation_EN"
        require "PNC/ConvoEngine/Intents/IntentDataset_EN"
        require "PNC/ConvoEngine/Intents/Packs/BaseAndChores_EN"
        local Catalog = require "PNC/ConvoEngine/PNC_SemanticWorldTargetCatalog"
        local Compiler = require "PNC/ConvoEngine/BehaviorScriptCompiler"

        T.equal(Catalog.ResolveKind("trash bin"), "trash_bin", "trash_bin registered")
        T.equal(Catalog.ResolveKind("dumpster"), "dumpster", "dumpster registered")
        T.equal(Catalog.ResolveKind("toolbox"), "toolbox", "toolbox registered")
        T.equal(Catalog.ResolveKind("generator"), "generator", "generator registered")
        T.equal(Catalog.ResolveKind("sink"), "sink", "sink registered")
        T.equal(Catalog.ResolveKind("gun safe"), "gun_safe", "gun_safe registered")
        T.equal(Catalog.ResolveKind("recycle bin"), "recycle_bin", "recycle_bin preserved")
        T.equal(Catalog.IsContainerTarget("fridge"), true, "fridge is container")
        T.equal(Catalog.IsContainerTarget("gun safe"), true, "gun_safe is container")
        T.equal(Catalog.IsContainerTarget("generator"), false, "generator is non-container")
        T.equal(#Compiler.PRIMITIVES, 12, "12 canonical orthogonal primitives")

        local col = { id = "npc_c1", name = "Meghan", alive = true, tacticalClass = "colonist", colonist = true, x = 10, y = 10, z = 0, homeX = 20, homeY = 20, homeZ = 0 }
        local p1 = Compiler.CompileFromText("go near the trash bin and stay there", col, nil, {})
        T.equal(p1.stepCount, 2, "trash bin + stay there compiles to 2 steps")
        T.equal(p1.steps[1].primitive, "MOVE", "step 1 MOVE")
        T.equal(p1.steps[1].target.kind, "trash_bin", "step 1 target trash_bin")
        T.equal(p1.steps[2].primitive, "HOLD", "step 2 HOLD")
        T.equal(p1.steps[2].mode, "wait", "step 2 HOLD wait")
        T.equal(p1.steps[2].anchor.kind, "trash_bin", "step 2 anchor trash_bin")

        local p2 = Compiler.CompileFromText("loot all the items on the fridge then go home", col, nil, {})
        T.equal(p2.stepCount, 3, "loot fridge then go home compiles to 3 steps")
        T.equal(p2.steps[1].primitive, "MOVE", "step 1 MOVE fridge")
        T.equal(p2.steps[2].primitive, "TRANSFER", "step 2 TRANSFER take")
        T.equal(p2.steps[2].onFailure, "CONTINUE", "TRANSFER before downstream MOVE allows soft failure continuation")
        T.equal(p2.steps[3].primitive, "MOVE", "step 3 MOVE home")
        T.equal(p2.steps[3].targetKind, "home", "step 3 targetKind home")

        local p3 = Compiler.CompileFromText("grab everything in the fridge except rotten food", col, nil, {})
        T.equal(p3.steps[2].excludeFilter, "rotten food", "excludeFilter carried into TRANSFER")

        local cWill = Compiler.EvaluateCompliance(col, p2, { padV = 35, approval = 40 })
        local cGrud = Compiler.EvaluateCompliance(col, p2, { padV = -35, approval = -20 })
        local cNeed = Compiler.EvaluateCompliance(col, p2, { padV = -20, injured = true })
        local cDang = Compiler.EvaluateCompliance(col, p2, { inCombat = true, threatLevel = 0.9 })
        T.equal(cWill.outcome, "COMPLY_WILLINGLY", "willing compliance")
        T.equal(cGrud.outcome, "COMPLY_GRUDGINGLY", "grudging compliance")
        T.equal(cNeed.outcome, "REFUSE_NEED", "injured refusal")
        T.equal(cDang.outcome, "REFUSE_DANGER", "combat danger refusal")
    end)

    T.test("action_plan_budget_watchdog_combat_resume_and_soft_failure", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common_shared" }, { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        require "PNC/00_PNC_Init"
        local rec = { id = "npc_pump1", alive = true, x = 10, y = 10, z = 0, runtime = {} }
        PNC.Registry.AddRecord(rec)

        local Service = require "PNC/ConvoEngine/PNC_SemanticActionPlanService"
        local Watchdog = require "PNC/ConvoEngine/ActionPlanService/PNC_SemanticActionPlanService_Watchdog"
        local Pickup = require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider"
        local Reset = require "PsychopatzCore/ConvoEngine/ConvoRuntimeReset"
        require "PNC/ConvoEngine/Facts/PHFactProviders"
        local TP = require "PsychopatzCore/ConvoEngine/TurnPipeline"

        Service.ResetRuntime()
        Watchdog.ResetRuntime()
        T.equal(Service.MAX_PLAN_STEPS_PER_TICK, 4, "global round-robin budget is 4 steps/tick")

        -- Displacement stall watchdog (< 0.5 tiles over 3 non-combat windows, immune to low FPS & combat)
        local st1 = Watchdog.CheckStall("p_stall", "s1", 10, 10, 1000, false)
        T.equal(st1, false, "init window not stalled")
        T.equal(Watchdog.CheckStall("p_stall", "s1", 10.1, 10, 2000, false), false, "before window elapsed not stalled")
        T.equal(Watchdog.CheckStall("p_stall", "s1", 10.1, 10, 4100, false), false, "window 1/3")
        T.equal(Watchdog.CheckStall("p_stall", "s1", 10.1, 10, 7200, true), false, "combat tick does not count toward stall")
        T.equal(Watchdog.CheckStall("p_stall", "s1", 10.1, 10, 10500, false), false, "resumed window anchor")
        T.equal(Watchdog.CheckStall("p_stall", "s1", 10.1, 10, 13600, false), false, "window 2/3")
        local st3, wins = Watchdog.CheckStall("p_stall", "s1", 10.1, 10, 16700, false)
        T.equal(st3, true, "window 3/3 triggers movement stall")
        T.equal(wins, 3, "exactly 3 non-combat windows")

        -- Combat pause/resume + soft step-failure continuation on empty fridge -> MOVE(home)
        local moveCalls = 0
        Service.UnregisterProvider("TEST_SOFT_LOOT")
        Service.UnregisterProvider("TEST_HOME_MOVE")
        Service.RegisterProvider("TEST_SOFT_LOOT", {
            Resolve = function() return { ok = true } end,
            Start = function() return { softFail = true, reason = "no_matching_items" } end,
            Tick = function() return { softFail = true, reason = "no_matching_items" } end,
        })
        Service.RegisterProvider("TEST_HOME_MOVE", {
            Resolve = function() return { ok = true } end,
            Start = function() moveCalls = moveCalls + 1; return { complete = true } end,
            Tick = function() return { complete = true } end,
        })
        local okSub, submitted = Service.Submit({
            planID = "plan:soft_test", npcID = "npc_pump1",
            steps = {
                { id = "s_loot", action = "TEST_SOFT_LOOT", onFailure = "CONTINUE", parameters = { primitive = "TRANSFER", target = { text = "fridge" } } },
                { id = "s_home", action = "TEST_HOME_MOVE", parameters = { primitive = "MOVE", target = { kind = "home", text = "home" } } },
            },
        }, {})
        T.equal(okSub, true, "plan submitted")

        -- Combat interrupts & pauses plan preserving step index
        rec.runtime.target = { id = "zed_1" }
        Service.NextPumpAt = 0
        Service.Pump(2000)
        local pausedSnap = Service.Get("npc_pump1")
        T.equal(pausedSnap.state, "PAUSED", "combat pauses plan without cancelling")
        T.equal(pausedSnap.currentStep, 1, "combat pause preserves exact step index")
        local whyPaused = TP.ResolveGroundedFactReply({ action = "PLAN_STATUS", rawText = "why'd you stop?" }, { rec = rec }, nil, "why'd you stop?")
        T.truthy(string.find(string.lower(whyPaused or ""), "hostiles", 1, true) ~= nil, "introspection reports combat pause")

        -- Combat clears -> plan auto-resumes, soft-fails empty fridge, and proceeds to MOVE(home)!
        rec.runtime.target = nil
        for tick = 1, 6 do
            Service.NextPumpAt = 0
            Service.Pump(3000 + tick * 500)
        end
        local donePlan = Service.Get("npc_pump1")
        T.equal(donePlan.state, "COMPLETED", "plan completed after soft-failing step 1 and finishing step 2")
        T.equal(moveCalls, 1, "downstream MOVE(home) executed after empty fridge soft failure")
        T.truthy(donePlan.metadata and type(donePlan.metadata.softFailures) == "table" and #donePlan.metadata.softFailures == 1, "soft failure recorded")

        -- PC_RingCache(128) + ConvoRuntimeReset clears PickupProvider caches
        Pickup.ClaimTile(1, 2, 0, "npc_pump1", 5000)
        T.truthy(Pickup.ClaimCache:Count() >= 1, "claim cached in RingCache")
        Reset.Run()
        T.equal(Pickup.ClaimCache:Count(), 0, "ConvoRuntimeReset clears PickupProvider RingCache")
    end)

    T.test("l1_l2_l3_legacy_cleanup_and_core_delegation", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "ProjectHoomans", "common" }, { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })
        local Style = require "PNC/ConvoEngine/SpeechStyleContext"
        local resolved = Style.Resolve({
            actor = { id = "npc_l2", personality = { compassion = 80, sociability = 75, bravery = 60 } },
            pad = { v = 35, a = 15, d = 10 },
        })
        T.truthy(type(resolved) == "table" and type(resolved.voice) == "table" and resolved.voiceRegister ~= nil, "L2 SpeechStyleContext delegates to Core ActorPersonality_Voice + PAD")

        local DebugSvc = require "PNC/Tasking/PNC_UnifiedAIDebugService"
        PNC.DialogueMicroBeatDirector = nil
        local snap = DebugSvc.BuildSnapshot(nil, nil, "ok")
        T.truthy(type(snap) == "table" and type(snap.globals) == "table", "L1 UnifiedAIDebugService runs cleanly with zero DialogueMicroBeatDirector")
    end)
end)

T.finish()
