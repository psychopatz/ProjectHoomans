-- Nonblocking chopping presentation. Damage remains server-side in the
-- lumber executor; this scene only drives the live NPC's visual state.
PNC = PNC or {}

local Scenes = PNC.AnimationScenes
if not Scenes or not Scenes.Register then return false end
local function tr(key) return PNC.Translation.GetKey(key) end

Scenes.Register("lumber.chop", {
    label = tr("UI_PNC_LumberScene_Chop"),
    description = tr("UI_PNC_LumberScene_ChopDescription"),
    category = "lumber",
    priority = 40,
    repeatMode = "loop",
    blocking = false,
    steps = {
        { id = "chop_tree", bump = "ChopTree", durationMs = 1500 },
    },
    interrupts = {
        movement = true,
        combat = true,
        externalBump = true,
        abstract = true,
    },
    onTick = function(record, _zombie, scene)
        if type(record) ~= "table" or type(scene) ~= "table" then return true end
        local runtime = record.runtime
        if runtime and runtime.animationSceneDebug then return true end
        if tostring(scene.reason or "") ~= "lumber_chop" then return true end
        local spec = record.orderSpec
        if type(spec) ~= "table" then return false end
        local kind = tostring(spec.kind or "")
        if kind == "production_work" and tostring(spec.operation or "") == "LUMBER" then
            local lumber = runtime and runtime.lumber or nil
            if lumber and tostring(lumber.phase or "") ~= ""
                and tostring(lumber.phase) ~= "CHOPPING"
            then
                return false
            end
            return true
        end
        return kind == "lumber"
    end,
    onStop = function(_record, zombie)
        if zombie and type(zombie.setVariable) == "function" then
            zombie:setVariable("PNCLumbering", false)
        end
    end,
})

Scenes.Register("lumber.grab", {
    label = tr("UI_PNC_LumberScene_Grab"),
    description = tr("UI_PNC_LumberScene_GrabDescription"),
    category = "lumber", priority = 45, repeatMode = "once",
    blocking = false, bump = "Loot", durationMs = 900,
    interrupts = {
        movement = true, combat = true, externalBump = true, abstract = true,
    },
})

Scenes.Register("lumber.deposit", {
    label = tr("UI_PNC_LumberScene_Deposit"),
    description = tr("UI_PNC_LumberScene_DepositDescription"),
    category = "lumber", priority = 45, repeatMode = "once",
    blocking = false, bump = "Loot", durationMs = 900,
    interrupts = {
        movement = true, combat = true, externalBump = true, abstract = true,
    },
})

return true
