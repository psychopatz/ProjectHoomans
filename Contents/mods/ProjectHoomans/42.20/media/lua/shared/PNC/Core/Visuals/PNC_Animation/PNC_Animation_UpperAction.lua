-- Walking-agnostic upper-body animation sub-layer controller.
-- Layers upper-body actions (such as firearm reloads) over any lower-body
-- locomotion/idle state via AdvancedAnimator:setState(rootState, subStates)
-- using `pnc-upper-action` nodes with upper-body SubStateBoneWeights.

PNC = PNC or {}
PNC.Animation = PNC.Animation or {}
PNC.Animation.Internal = PNC.Animation.Internal or {}

local Animation = PNC.Animation
local Internal = Animation.Internal

local UPPER_SUBSTATE_NAME = "pnc-upper-action"
local UPPER_ACTION_VALUES = {
    PNC_LoadRevolver = "LoadRevolver",
    PNC_LoadPistol = "LoadPistol",
    PNC_LoadRifle = "LoadRifle",
    PNC_LoadShotgun = "LoadShotgun",
    PNC_LoadDBShotgun = "LoadDBShotgun",
    PNC_ReloadPistol = "ReloadPistol",
    PNC_ReloadRifle = "ReloadRifle",
    PNC_RackPistol = "RackPistol",
    PNC_RackRifle = "RackRifle",
    PNC_RackShotgun = "RackShotgun",
    PNC_RackDBShotgun = "RackDBShotgun",
}

local function resolveUpperActionValue(animOrAction)
    if type(animOrAction) ~= "string" or animOrAction == "" then
        return nil
    end
    if UPPER_ACTION_VALUES[animOrAction] then
        return UPPER_ACTION_VALUES[animOrAction]
    end
    for _, v in pairs(UPPER_ACTION_VALUES) do
        if v == animOrAction then
            return v
        end
    end
    return nil
end

function Animation.RegisterUpperBodyAction(actionKey, substateValue)
    if type(actionKey) == "string" and actionKey ~= ""
        and type(substateValue) == "string" and substateValue ~= ""
    then
        UPPER_ACTION_VALUES[actionKey] = substateValue
        return true
    end
    return false
end

function Animation.IsUpperBodyActionAnim(animOrAction)
    return resolveUpperActionValue(animOrAction) ~= nil
end

function Animation.SyncUpperAction(zombie, animOrAction, active, _rootStateOverride)
    if not zombie then return false end
    local actionValue = active == true and resolveUpperActionValue(animOrAction) or nil

    -- AdvancedAnimator is opaque Java userdata in Build 42 (not @UsedFromLua),
    -- so indexing getAdvancedAnimator().setState throws a Kahlua RuntimeException.
    -- Update animation variables cleanly and return false so callers fall back
    -- to standard bumped reload playback when no Java-driven sub-layer applies.
    if actionValue ~= nil then
        if zombie.setVariable then
            zombie:setVariable("PNCUpperAction", actionValue)
            zombie:setVariable("TurnAlertedValue", "")
        end
        return false
    end

    if zombie.setVariable then
        local curVal = zombie.getVariableString
            and tostring(zombie:getVariableString("PNCUpperAction") or "") or ""
        if curVal ~= "" then
            zombie:setVariable("PNCUpperAction", "")
            return true
        end
    end
    return false
end

Internal.ResolveUpperActionValue = resolveUpperActionValue
Internal.UPPER_SUBSTATE_NAME = UPPER_SUBSTATE_NAME
