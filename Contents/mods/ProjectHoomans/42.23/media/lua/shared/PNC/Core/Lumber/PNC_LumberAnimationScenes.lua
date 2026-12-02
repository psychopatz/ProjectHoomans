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

local function registerTransferAlias(sceneId, labelKey, descKey)
    if PNC.WorkAnimation
        and type(PNC.WorkAnimation.RegisterTransferAlias) == "function"
    then
        return PNC.WorkAnimation.RegisterTransferAlias(
            sceneId, tr(labelKey), tr(descKey), "lumber")
    end
    return Scenes.Register(sceneId, {
        label = tr(labelKey),
        description = tr(descKey),
        category = "lumber", priority = 45, repeatMode = "once",
        blocking = false, bump = "Loot", durationMs = 900,
        interrupts = {
            movement = true, combat = true, externalBump = true, abstract = true,
        },
    })
end

-- Backward-compatible aliases unified onto the shared work.grab / work.deposit
-- transfer contract (new lumber delivery uses WorkDefinitions -> work.grab/work.deposit).
registerTransferAlias("lumber.grab",
    "UI_PNC_LumberScene_Grab", "UI_PNC_LumberScene_GrabDescription")
registerTransferAlias("lumber.deposit",
    "UI_PNC_LumberScene_Deposit", "UI_PNC_LumberScene_DepositDescription")

return true
