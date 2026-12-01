local T = require "tests/support/test"

local now = 10000
local worldHour = 50.0

getGameTime = function()
    return { getWorldAgeHours = function() return worldHour end }
end
getScriptManager = function() return nil end
isServer = function() return false end
isClient = function() return false end

PNC = {
    Const = {
        BANDAGE_TYPE = "Base.Bandage",
        BANDAGE_TYPES = {
            "Base.AlcoholBandage", "Base.Bandage", "Base.Bandaid",
            "Base.AlcoholRippedSheets", "Base.RippedSheets",
            "Base.BandageDirty", "Base.RippedSheetsDirty",
        },
        BANDAGE_RANGE = 3.0,
        BANDAGE_DIRTY_AFTER_WORLD_HOURS = 8,
        BANDAGE_HEAL_PER_WORLD_HOUR = 1.5,
        TACTICAL_CLASS_COLONIST = "colonist",
        TACTICAL_CLASS_NEUTRAL = "neutral",
        TACTICAL_CLASS_HOSTILE = "hostile",
        ABSTRACT_MEDICAL_TREATMENT_TYPE = "PNC.AbstractMedical",
        ABSTRACT_MEDICAL_TREATMENT_NAME = "Abstract medical treatment",
    },
    Core = {
        IsAuthority = function() return true end,
        Now = function() return now end,
        Clamp = function(v, lo, hi)
            if v < lo then return lo end
            if v > hi then return hi end
            return v
        end,
        DeepCopy = function(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for k, val in pairs(v) do out[k] = PNC.Core.DeepCopy(val) end
            return out
        end,
        DistanceSq = function(x1, y1, x2, y2) return (x1 - x2) ^ 2 + (y1 - y2) ^ 2 end,
    },
    Registry = {
        Data = {},
        Get = function(id) return PNC.Registry.Data[tostring(id)] end,
        GetLiveZombie = function() return nil end,
        MarkDirty = function() end,
    },
    Network = {
        BroadcastRecord = function() end,
    },
    Skills = {
        GetLevel = function() return 4 end,
        AddXP = function() end,
    },
    Inventory = {
        EnsureRecordInventory = function(rec)
            rec.inventory = rec.inventory or { items = {}, revision = 1 }
            rec.inventory.items = rec.inventory.items or {}
            return rec.inventory
        end,
        ApplyDelta = function(rec, ops)
            local inv = PNC.Inventory.EnsureRecordInventory(rec)
            for _, op in ipairs(ops or {}) do
                if op.op == "remove" then
                    inv.items[op.itemID] = nil
                elseif op.op == "update" and inv.items[op.itemID] then
                    inv.items[op.itemID].stack = op.stack
                end
            end
            inv.revision = (tonumber(inv.revision) or 0) + 1
            return true
        end,
        AddItems = function(rec, specs)
            local inv = PNC.Inventory.EnsureRecordInventory(rec)
            local ids = {}
            for i, spec in ipairs(specs or {}) do
                local id = "item_" .. tostring(inv.revision) .. "_" .. tostring(i)
                inv.items[id] = { id = id, type = spec.type, stack = spec.stack or 1 }
                ids[#ids + 1] = id
            end
            inv.revision = (tonumber(inv.revision) or 0) + 1
            return true, nil, ids
        end,
    },
}

T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Definitions.lua"))
T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_BodyState.lua"))
T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_NPCWounds/PNC_NPCWounds_Treatment.lua"))
T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Health/PNC_Treatment.lua"))

local Wounds = PNC.NPCWounds
local Treatment = PNC.Treatment

local function makeNPC(id, opts)
    opts = opts or {}
    local rec = {
        id = id,
        alive = true,
        recruited = opts.recruited == true,
        colonyOwned = opts.recruited == true,
        tacticalClass = opts.recruited and "colonist" or "neutral",
        x = 0, y = 0, z = 0,
        runtime = {},
        health = { current = 60, max = 100, state = "normal" },
        inventory = { items = opts.items or {}, revision = 1 },
    }
    Wounds.Ensure(rec)
    PNC.Registry.Data[id] = rec
    return rec
end

-- 1. AI-owned NPC with NO tweezers/suture/disinfectant cures lodged bullet -> disinfect -> stitch -> bandage.
do
    local ai = makeNPC("ai_bullet", {
        recruited = false,
        items = { r1 = { id = "r1", type = "Base.RippedSheets", stack = 2 } },
    })
    ai.health.body.wounds.UpperLeg_L = {
        partId = "UpperLeg_L",
        type = "bullet",
        haveBullet = true,
        deepWounded = true,
        bleedingRate = 0.095,
        damage = 14,
        infectedWound = true,
        woundInfectionLevel = 1.2,
    }
    T.equal(Treatment.CanNPCExtractForeignBody(ai), true, "AI-owned NPC can extract lodged bullets without tweezers")

    local p1 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
    T.equal(p1 and p1.action, "remove_bullet", "Step 1: AI removes lodged bullet first")
    local ok1, r1 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p1)
    T.truthy(ok1, r1)
    T.equal(ai.health.body.wounds.UpperLeg_L.haveBullet, false, "bullet extracted")

    local p2 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
    T.equal(p2 and p2.action, "disinfect", "Step 2: AI disinfects infected wound without disinfectant item")
    local ok2, r2 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p2)
    T.truthy(ok2, r2)
    T.truthy((ai.health.body.wounds.UpperLeg_L.alcoholLevel or 0) >= 0.5, "wound disinfected")

    local p3 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
    T.equal(p3 and p3.action, "stitch", "Step 3: AI stitches deep wound without suture kit")
    local ok3, r3 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p3)
    T.truthy(ok3, r3)
    T.equal(ai.health.body.wounds.UpperLeg_L.stitched, true, "deep wound stitched")

    local p4 = Treatment.ResolveNextAction(ai, ai, "UpperLeg_L")
    T.equal(p4 and p4.action, "bandage", "Step 4: AI bandages after surgical care")
    local ok4, r4 = Treatment.ExecuteResolvedAction(ai, ai, "UpperLeg_L", p4)
    T.truthy(ok4, r4)
    T.equal(ai.health.body.wounds.UpperLeg_L.bandaged, true, "wound bandaged")
end

-- 2. AI-owned NPC cures lodged glass & limb fracture without tools.
do
    local ai = makeNPC("ai_glass_frac", { recruited = false })
    ai.health.body.wounds.Hand_R = {
        partId = "Hand_R",
        type = "deep_wound_glass",
        haveGlass = true,
        deepWounded = true,
        bleedingRate = 0.075,
        damage = 11,
    }
    ai.health.body.wounds.LowerLeg_R = {
        partId = "LowerLeg_R",
        type = "fracture",
        fractured = true,
        damage = 10,
    }
    local pg = Treatment.ResolveNextAction(ai, ai, "Hand_R")
    T.equal(pg and pg.action, "remove_glass", "AI extracts lodged glass without tweezers")
    T.truthy(Treatment.ExecuteResolvedAction(ai, ai, "Hand_R", pg))
    T.equal(ai.health.body.wounds.Hand_R.haveGlass, false, "glass extracted")

    local pf = Treatment.ResolveNextAction(ai, ai, "LowerLeg_R")
    T.equal(pf and pf.action, "splint", "AI splints limb fracture without splint item")
    T.truthy(Treatment.ExecuteResolvedAction(ai, ai, "LowerLeg_R", pf))
    T.equal(ai.health.body.wounds.LowerLeg_R.splinted, true, "fracture splinted")
end

-- 3. Player-owned colonist WITHOUT tweezers applies emergency bandage first, then extracts once given tweezers.
do
    local col = makeNPC("col_bullet", {
        recruited = true,
        items = { b1 = { id = "b1", type = "Base.Bandage", stack = 2 } },
    })
    col.health.body.wounds.UpperLeg_L = {
        partId = "UpperLeg_L",
        type = "bullet",
        haveBullet = true,
        deepWounded = true,
        bleedingRate = 0.095,
        damage = 14,
    }
    T.equal(Treatment.CanNPCExtractForeignBody(col), false, "colonist without tweezers cannot extract bullet")
    local pNoTool = Treatment.ResolveNextAction(col, col, "UpperLeg_L")
    T.equal(pNoTool and pNoTool.action, "bandage", "colonist without tweezers applies emergency pressure bandage")
    T.equal(pNoTool and pNoTool.missingTool, "missing_tweezers", "reports missing_tweezers")
    T.truthy(Treatment.ExecuteResolvedAction(col, col, "UpperLeg_L", pNoTool))
    T.equal(col.health.body.wounds.UpperLeg_L.bandaged, true, "emergency bandage applied")
    T.equal(col.health.body.wounds.UpperLeg_L.haveBullet, true, "bullet still lodged")

    -- While bandaged without tweezers, FindTreatableWound does not spin.
    T.falsy(Wounds.FindTreatableWound(col, { canExtractForeign = Treatment.CanNPCExtractForeignBody(col) }),
        "no infinite retry while bandaged without tweezers")

    -- Give colonist tweezers + suture needle -> bullet becomes treatable, unwraps bandage, keeps reusable tweezers, stitches!
    col.inventory.items.tw1 = { id = "tw1", type = "Base.Tweezers", stack = 1 }
    col.inventory.items.sn1 = { id = "sn1", type = "Base.SutureNeedle", stack = 1 }
    T.equal(Treatment.CanNPCExtractForeignBody(col), true, "colonist with tweezers can extract bullet")
    local treatPart = Wounds.FindTreatableWound(col, { canExtractForeign = true })
    T.equal(treatPart, "UpperLeg_L", "lodged bullet re-queued once tweezers are present")

    local pExt = Treatment.ResolveNextAction(col, col, "UpperLeg_L")
    T.equal(pExt and pExt.action, "remove_bullet", "colonist extracts bullet with tweezers")
    T.truthy(Treatment.ExecuteResolvedAction(col, col, "UpperLeg_L", pExt))
    T.equal(col.health.body.wounds.UpperLeg_L.haveBullet, false, "colonist extracted bullet")
    T.equal(col.health.body.wounds.UpperLeg_L.bandaged, false, "temporary bandage unwrapped cleanly")
    T.truthy(col.inventory.items.tw1 ~= nil, "tweezers remain in inventory (reusable)")

    local pSut = Treatment.ResolveNextAction(col, col, "UpperLeg_L")
    T.equal(pSut and pSut.action, "stitch", "colonist stitches deep wound with SutureNeedle")
    T.truthy(Treatment.ExecuteResolvedAction(col, col, "UpperLeg_L", pSut))
    T.equal(col.health.body.wounds.UpperLeg_L.stitched, true, "colonist stitched wound")
    T.falsy(col.inventory.items.sn1, "SutureNeedle consumed on stitch")
end

-- 4. Player health-panel surgical action (SP/MP authoritative TryBandage route) requires tweezers unless debugFree.
do
    local target = makeNPC("target_bullet", { recruited = true })
    target.health.body.wounds.Torso_Upper = {
        partId = "Torso_Upper",
        type = "bullet",
        haveBullet = true,
        deepWounded = true,
        bleedingRate = 0.095,
        damage = 14,
    }
    local hasTweezers = false
    local removedItems = 0
    local mockContainer = { Remove = function() removedItems = removedItems + 1 end }
    local mockItem = { getContainer = function() return mockContainer end, getFullType = function() return "Base.Tweezers" end }
    local player = {
        getX = function() return 0.5 end,
        getY = function() return 0.5 end,
        getZ = function() return 0 end,
        getInventory = function()
            return {
                getAllTypeRecurse = function(_, ft)
                    if hasTweezers and ft == "Base.Tweezers" then
                        return { size = function() return 1 end, get = function() return mockItem end }
                    end
                    return { size = function() return 0 end, get = function() return nil end }
                end,
            }
        end,
    }
    local okNoTool, errNoTool = Treatment.TryBandage(player, target.id, "Torso_Upper", {
        consumeItem = true,
        surgicalAction = "remove_bullet",
    })
    T.falsy(okNoTool, "player cannot remove bullet without tweezers")
    T.equal(errNoTool, "missing_tweezers")

    hasTweezers = true
    local okWithTool, resWithTool = Treatment.TryBandage(player, target.id, "Torso_Upper", {
        consumeItem = true,
        surgicalAction = "remove_bullet",
    })
    T.truthy(okWithTool, resWithTool)
    T.equal(target.health.body.wounds.Torso_Upper.haveBullet, false, "player removed bullet")
    T.equal(removedItems, 0, "player tweezers are reusable and not consumed")
end

T.finish("pnc_surgical_treatment_smoke")
