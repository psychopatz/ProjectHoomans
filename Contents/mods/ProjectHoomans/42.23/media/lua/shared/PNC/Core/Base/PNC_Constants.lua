-- Stable entry point for Project Hoomans shared constants.

PNC = PNC or {}
PNC.Const = PNC.Const or {}

require "PNC/Core/Base/PNC_Constants/Identity"
require "PNC/Core/Base/PNC_Constants/NetworkCommands"
require "PNC/Core/Base/PNC_Constants/Orders"
require "PNC/Core/Base/PNC_Constants/SchedulingPresence"
require "PNC/Core/Base/PNC_Constants/TravelPathing"
require "PNC/Core/Base/PNC_Constants/BehaviorInventory"
require "PNC/Core/Base/PNC_Constants/HealthThreats"
require "PNC/Core/Base/PNC_Constants/ReplicationBodies"
-- [folded from CombatTactics.lua]
PNC = PNC or {}
PNC.Const = PNC.Const or {}

local Const = PNC.Const

-- Recovery retreat uses a 35% stamina threshold (above the 30% zombie-damage
-- exposure floor) with a hysteresis re-engage band so NPCs kite to recover
-- before their stamina shield fails and don't oscillate.
Const.STAMINA_BASE_MAX = 130
Const.STAMINA_RECOVERY_RETREAT_WALK = 4.5
Const.STAMINA_RECOVERY_RETREAT_HOLD = 9.5
Const.COMBAT_RETREAT_STAMINA_CURRENT = 35
Const.COMBAT_RETREAT_STAMINA_RATIO = 0.35
Const.COMBAT_REENGAGE_STAMINA_RATIO = 0.58
-- Low-stamina fallback counter window (used only when physically cornered).
Const.COMBAT_EXHAUSTED_COUNTER_MS = 1200
Const.COMBAT_EXHAUSTED_REENGAGE_CURRENT = 55
Const.COMBAT_RETREAT_SAFETY_BUFFER = 0.25
Const.COMBAT_RECOVERY_SAFETY_RADIUS = 4.6
Const.COMBAT_RANGED_RECOVERY_SAFETY_RADIUS = 6.2
Const.COMBAT_SWARM_KITE_COOLDOWN_MS = 900
Const.COMBAT_DAMAGE_KITE_COOLDOWN_MS = 1200
Const.COMBAT_MELEE_FOOTWORK_STEP = 1.15
Const.COMBAT_MELEE_FOOTWORK_LOCK_MS = 420
Const.COMBAT_MELEE_FOOTWORK_COOLDOWN_MS = 650
Const.COMBAT_RANGED_STRAFE_DISTANCE = 2.2
Const.COMBAT_RANGED_STRAFE_LOCK_MS = 600
Const.COMBAT_RANGED_STRAFE_COOLDOWN_MS = 950
Const.COMBAT_RANGED_LOW_HP_RATIO = 0.45
Const.COMBAT_SURROUND_RADIUS = 1.8
Const.COMBAT_SURROUND_COUNT = 3
Const.COMBAT_PRESSURE_RADIUS = 3.0
Const.COMBAT_PRESSURE_COUNT = 4
Const.COMBAT_HORDE_RADIUS = 5.5
-- A reactive retreat needs a real horde, not merely a crowded melee bubble.
Const.COMBAT_HORDE_COUNT = 4
Const.COMBAT_TARGET_CROWD_RADIUS = 2.2
Const.COMBAT_TARGET_CROWD_COUNT = 3
Const.COMBAT_KITE_MELEE_ENTER_BUFFER = 0.25
Const.COMBAT_KITE_MELEE_HOLD_BUFFER = 0.45
Const.COMBAT_KITE_MELEE_STOP_BUFFER = 0.16
Const.COMBAT_KITE_RETREAT_LOCK_MS = 1100
Const.COMBAT_RETREAT_STALL_MS = 900
Const.COMBAT_RETREAT_RETRY_MS = 800
Const.COMBAT_RETREAT_PROGRESS_DISTANCE = 0.18
Const.MIXED_MELEE_SWITCH_RANGE = 2.4
Const.MIXED_MELEE_FALLBACK_RANGE = 4.0
Const.COMBAT_KITE_DAMAGE_PRESSURE_MS = 2500
Const.COMBAT_KITE_DAMAGE_LOCK_MS = 900
Const.COMBAT_KITE_DAMAGE_DISTANCE = 2.2
Const.COMBAT_KITE_NEAR_MISS_WINDOW_MS = 1400
Const.COMBAT_SHOVE_RANGE = 1.35
Const.COMBAT_SHOVE_PRESSURE_COUNT = 2
Const.COMBAT_TACTICAL_RETREAT_MIN_PRESSURE = 2
Const.COMBAT_GROUND_FINISHER_MAX_PRESSURE = 1
Const.COMBAT_FORMATION_QUERY_RADIUS = 2.4
Const.COMBAT_FORMATION_SLOT_RADIUS = 1.05
Const.COMBAT_TACTICAL_DIAGNOSTIC_MS = 200
Const.COMBAT_DEBUG_CONE_RADIUS = 8.5
Const.COMBAT_DEBUG_CONE_HALF_ANGLE_DEGREES = 55
Const.COMBAT_DEBUG_VISIBLE_ZOMBIE_LIMIT = 6
-- Runtime-only semantic/ambient zombie observation reuses the existing
-- perception frame and never performs its own world census.
Const.ZOMBIE_OBSERVATION_CACHE_MS = 750

return PNC.Const
