local T = require "tests/support/test"

T.addPackagePaths({ { "ProjectHoomans", "shared" } })

local registered = {}
local sequenceDefinitions = {}

PNC = {
    AnimationScenes = {
        Register = function(id, definition)
            registered[id] = definition
            return true
        end,
    },
    WorkSequence = {
        Register = function(operation, definition)
            sequenceDefinitions[operation] = definition
            return true
        end,
    },
}

T.load("ProjectHoomans", "shared",
    "PNC/Core/Production/PNC_WorkAnimationScenes.lua")

local grab = registered["production.corpse_grab"]
local drop = registered["production.corpse_drop"]
local liftXml = T.read("ProjectHoomans", "common",
    "AnimSets/zombie/idle/PNC_CarryDrag_CarrierLift.xml")
local walkXml = T.read("ProjectHoomans", "common",
    "AnimSets/zombie/walktoward/PNC_CarryDrag_CarrierWalk.xml")
local idleXml = T.read("ProjectHoomans", "common",
    "AnimSets/zombie/idle/PNC_CarryDrag_CarrierIdle.xml")
local lowerXml = T.read("ProjectHoomans", "common",
    "AnimSets/zombie/idle/PNC_CarryDrag_CarrierLower.xml")

T.truthy(grab, "corpse grab scene is registered")
T.equal(grab.route, "anim_vars",
    "corpse grab uses the anim_vars Back Drag route")
T.equal(grab.animVars and grab.animVars.style, "carry_drag",
    "corpse grab uses carry_drag style")
T.equal(grab.animVars and grab.animVars.role, "Carrier",
    "corpse grab uses Carrier role")
T.equal(grab.animVars and grab.animVars.phase, "lift",
    "corpse grab uses lift phase")
T.equal(grab.durationMs, 1100, "corpse grab keeps a one-shot duration")

T.truthy(drop, "corpse drop scene remains registered")
T.equal(drop.route, "anim_vars",
    "corpse drop uses the anim_vars Back Drag route")
T.equal(drop.animVars and drop.animVars.style, "carry_drag",
    "corpse drop uses carry_drag style")
T.equal(drop.animVars and drop.animVars.role, "Carrier",
    "corpse drop uses Carrier role")
T.equal(drop.animVars and drop.animVars.phase, "lower",
    "corpse drop uses lower phase")
T.equal(drop.durationMs, 900, "corpse drop keeps a one-shot duration")

T.contains(liftXml, "<m_AnimName>PNC_CarryDragLift</m_AnimName>",
    "zombie carry drag lift XML node exists")
T.contains(walkXml, "<m_AnimName>PNC_CarryDragWalk</m_AnimName>",
    "zombie carry drag walk XML node exists")
T.contains(idleXml, "<m_AnimName>PNC_CarryDragIdle</m_AnimName>",
    "zombie carry drag idle XML node exists")
T.contains(lowerXml, "<m_AnimName>PNC_CarryDragLower</m_AnimName>",
    "zombie carry drag lower XML node exists")

local corpseActions = sequenceDefinitions.CORPSE_HAUL.actions
T.equal(corpseActions.GRAB_PENDING.sceneId, "production.corpse_grab",
    "corpse work sequence points to the Back Drag lift grab scene")
T.equal(corpseActions.DROP_PENDING.sceneId, "production.corpse_drop",
    "corpse work sequence points to the Back Drag lower drop scene")

T.finish("pnc_corpse_grab_animation_smoke")
