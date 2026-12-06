extends RefCounted
class_name AiConfigure

## AI enable / ball / actions / tactics wiring peeled from MatchController (Arch §8).
## Zero feel change; team control stays. No adaptive profiles (AI-009 deferred).
## MatchController still owns control switch and calls these after roster / exclusion changes.


## Wire ball + ActionPipeline + TacticalCoordinator; enable AI on uncontrolled on-court players.
static func configure(
	home: Array,
	away: Array,
	ball: Variant,
	actions: Variant,
	tactics: Variant,
	controlled: Player,
	away_controlled: Player
) -> void:
	for p in home:
		if p == null:
			continue
		p.match_ball = ball
		p.actions = actions
		p.tactics = tactics
		# Phase 4/G: uncontrolled on-court home teammates hold formation slots.
		p.ai_enabled = (not p.excluded) and (not p.on_bench) and p != controlled
	for p in away:
		if p == null:
			continue
		p.match_ball = ball
		p.actions = actions
		p.tactics = tactics
		p.ai_enabled = (
			(not p.excluded)
			and (not p.on_bench)
			and p != away_controlled
		)


## Refresh Home AI flags after control switch; keep hotseat Away human (P2).
static func refresh_home(
	home: Array,
	ball: Variant,
	actions: Variant,
	tactics: Variant,
	controlled: Player,
	away_controlled: Player,
	hotseat: bool
) -> void:
	for p in home:
		if p == null:
			continue
		p.ai_enabled = (not p.excluded) and (not p.on_bench) and p != controlled
		p.match_ball = ball
		p.actions = actions
		p.tactics = tactics
	# Hotseat Away stays human (P2) — never re-enable their AI from Home refresh.
	if away_controlled and hotseat:
		away_controlled.ai_enabled = false
		if away_controlled.has_method("set_human_pad"):
			away_controlled.set_human_pad(2)
