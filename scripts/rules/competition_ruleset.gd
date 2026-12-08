extends Resource
class_name CompetitionRuleset

## Lite sandbox competition rules profile (Arch §14).
## Holds current sandbox rule tunables so HandballRules / FoulDetector /
## MatchRulesOwnership read one source. Defaults match today's hardcoded feel
## exactly (zero feel change). MatchController may mirror @exports into this.

# --- Default constants (smoke / docs / const aliases) ---
const DEFAULT_MAX_STEPS := 3
const DEFAULT_STEP_LENGTH_M := 1.8
const DEFAULT_MOVE_SPEED_MPS := 0.75
const DEFAULT_STOP_SETTLE_S := 0.1
const DEFAULT_PASSIVE_WARN_S := 7.0
const DEFAULT_PASSIVE_TURNOVER_S := 11.0
const DEFAULT_PASSIVE_PROGRESS_M := 1.5
const DEFAULT_PASSIVE_MAX_RECEIVES := 5
const DEFAULT_GOAL_AREA_GRACE_S := 0.22
const DEFAULT_OOB_COOLDOWN_S := 0.4
const DEFAULT_HOLD_MAX_S := 3.0
const DEFAULT_HOLD_WARN_S := 2.4
const DEFAULT_HOLD_ASSIST_S := 2.55
const DEFAULT_STEPS_ASSIST_AT := 3
const DEFAULT_AUTO_DRIBBLE_ASSIST := true
const DEFAULT_CONTACT_REACH_M := 1.12
const DEFAULT_FOUL_ARC_MIN_M := 6.0
const DEFAULT_FOUL_ARC_MAX_M := 9.5
const DEFAULT_CLEAR_CHANCE_DIST_M := 8.0
const DEFAULT_CLEAR_CHANCE_GROUND_DIST_M := 7.0
const DEFAULT_CONTACT_HOLD_S := 0.07
const DEFAULT_BEHIND_SIDE_DOT := 0.28
const DEFAULT_BEHIND_PUSH_DOT := -0.15
const DEFAULT_HEAD_CONTACT_M := 0.58
const DEFAULT_HEAD_HIT_APPROACH_MPS := 2.45
const DEFAULT_EXCLUDE_ON_SEVEN_M := true
const DEFAULT_SEVEN_M_READY_LIMIT_S := 5.0
const DEFAULT_EXCLUSION_SECONDS := 120.0
const DEFAULT_PERIOD_LENGTH_SECONDS := 120.0
const DEFAULT_PERIODS_TOTAL := 2
const DEFAULT_WALL_GAP_M := 3.2
const DEFAULT_RESTART_GAP_M := 3.0

@export_group("Steps / hold")
@export var max_steps: int = DEFAULT_MAX_STEPS
@export var step_length_m: float = DEFAULT_STEP_LENGTH_M
@export var move_speed_mps: float = DEFAULT_MOVE_SPEED_MPS
@export var stop_settle_s: float = DEFAULT_STOP_SETTLE_S
@export var hold_max_s: float = DEFAULT_HOLD_MAX_S
@export var hold_warn_s: float = DEFAULT_HOLD_WARN_S
@export var hold_assist_s: float = DEFAULT_HOLD_ASSIST_S
@export var steps_assist_at: int = DEFAULT_STEPS_ASSIST_AT
@export var auto_dribble_assist: bool = DEFAULT_AUTO_DRIBBLE_ASSIST

@export_group("Passive")
@export var passive_warn_s: float = DEFAULT_PASSIVE_WARN_S
## Deprecated wall-clock turnover — kept for smoke/docs. Enforcement is receive-count.
@export var passive_turnover_s: float = DEFAULT_PASSIVE_TURNOVER_S
@export var passive_progress_m: float = DEFAULT_PASSIVE_PROGRESS_M
@export var passive_max_receives: int = DEFAULT_PASSIVE_MAX_RECEIVES

@export_group("Goal area / OOB")
@export var goal_area_grace_s: float = DEFAULT_GOAL_AREA_GRACE_S
@export var oob_cooldown_s: float = DEFAULT_OOB_COOLDOWN_S

@export_group("Contact / fouls")
@export var contact_reach_m: float = DEFAULT_CONTACT_REACH_M
@export var foul_arc_min_m: float = DEFAULT_FOUL_ARC_MIN_M
@export var foul_arc_max_m: float = DEFAULT_FOUL_ARC_MAX_M
@export var clear_chance_dist_m: float = DEFAULT_CLEAR_CHANCE_DIST_M
@export var clear_chance_ground_dist_m: float = DEFAULT_CLEAR_CHANCE_GROUND_DIST_M
@export var contact_hold_s: float = DEFAULT_CONTACT_HOLD_S
@export var behind_side_dot: float = DEFAULT_BEHIND_SIDE_DOT
@export var behind_push_dot: float = DEFAULT_BEHIND_PUSH_DOT
@export var head_contact_m: float = DEFAULT_HEAD_CONTACT_M
@export var head_hit_approach_mps: float = DEFAULT_HEAD_HIT_APPROACH_MPS
@export var exclude_on_seven_m: bool = DEFAULT_EXCLUDE_ON_SEVEN_M
@export var seven_m_ready_limit_s: float = DEFAULT_SEVEN_M_READY_LIMIT_S

@export_group("Clock / exclusion / wall")
@export var exclusion_seconds: float = DEFAULT_EXCLUSION_SECONDS
@export var period_length_seconds: float = DEFAULT_PERIOD_LENGTH_SECONDS
@export var periods_total: int = DEFAULT_PERIODS_TOTAL
@export var wall_gap_m: float = DEFAULT_WALL_GAP_M
## Throw-in / goal-throw hold-back (Wave 4) — distinct from free-throw wall gap.
@export var restart_gap_m: float = DEFAULT_RESTART_GAP_M


## Fresh instance with sandbox defaults (same as .new() with no overrides).
static func sandbox_defaults() -> CompetitionRuleset:
	return CompetitionRuleset.new()
