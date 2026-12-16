class_name RunRng
extends RefCounted

## Run-scoped split deterministic RNG streams derived from a single run seed.
## Isolating streams prevents combat rolls from perturbing card drafts or map
## generation, enabling reproducible tests and future Daily/Shared Seed runs.

var run_seed: int = 0
var map_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var draft_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var wave_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var combat_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(initial_seed: int = 0) -> void:
	reseed(initial_seed)


func reseed(initial_seed: int = 0) -> void:
	if initial_seed == 0:
		var temp := RandomNumberGenerator.new()
		temp.randomize()
		run_seed = temp.randi()
	else:
		run_seed = initial_seed

	map_rng.seed = int(hash("map:%d" % run_seed))
	draft_rng.seed = int(hash("draft:%d" % run_seed))
	wave_rng.seed = int(hash("wave:%d" % run_seed))
	combat_rng.seed = int(hash("combat:%d" % run_seed))
