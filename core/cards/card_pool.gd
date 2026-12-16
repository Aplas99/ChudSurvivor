class_name CardPool
extends RefCounted

## Categorized card registry and weighted level-up draft roller.
## Cards are separated by rarity:
##   - Normal    (Grey -> Blue)
##   - Advanced  (Purple -> Black)
##   - Legendary (Purple -> Gold)
##   - Red       (Game-Breaking interactions — isolated in its own section)

const DEFAULT_NORMAL_PATHS: PackedStringArray = [
	"res://data/cards/normal/bone_smashing.tres",
	"res://data/cards/normal/mewing_streak.tres",
	"res://data/cards/normal/touch_grass.tres",
	"res://data/cards/normal/locked_in.tres",
	"res://data/cards/normal/hydrated_king.tres",
	"res://data/cards/normal/personal_space.tres",
	"res://data/cards/normal/hot_take.tres",
	"res://data/cards/normal/dagger_fan.tres",
	"res://data/cards/normal/multitasking.tres",
	"res://data/cards/normal/high_voltage.tres",
]

const DEFAULT_ADVANCED_PATHS: PackedStringArray = [
	"res://data/cards/advanced/sigma_grindset.tres",
	"res://data/cards/advanced/built_different.tres",
	"res://data/cards/advanced/ratio_plus_l.tres",
	"res://data/cards/advanced/raw_milk_bulk.tres",
	"res://data/cards/advanced/superspreader.tres",
	"res://data/cards/advanced/ultra_instinct.tres",
	"res://data/cards/advanced/aura_farming.tres",
	"res://data/cards/advanced/parry_pilled.tres",
	"res://data/cards/advanced/stormcaller.tres",
	"res://data/cards/advanced/glacial_cleave.tres",
	"res://data/cards/advanced/cinder_slam.tres",
	"res://data/cards/advanced/venom_rend.tres",
]

const DEFAULT_LEGENDARY_PATHS: PackedStringArray = [
	"res://data/cards/legendary/mogging_aura.tres",
	"res://data/cards/legendary/ascended_chud.tres",
	"res://data/cards/legendary/main_character_syndrome.tres",
	"res://data/cards/legendary/thunder_step.tres",
	"res://data/cards/legendary/crash_out.tres",
	"res://data/cards/legendary/instant_transmission.tres",
	"res://data/cards/legendary/flow_state.tres",
	"res://data/cards/legendary/exponential_gains.tres",
	"res://data/cards/legendary/mr_electric.tres",
	"res://data/cards/legendary/let_him_cook.tres",
	"res://data/cards/legendary/cold_shoulder.tres",
	"res://data/cards/legendary/toxic_chat.tres",
]

# --- RED CARDS (Game-Breaking Section) ---
# Add new game-breaking card .tres paths here (or drop them into res://data/cards/red/).
const DEFAULT_RED_PATHS: PackedStringArray = [
	"res://data/cards/red/brainrot_overclock.tres",
	"res://data/cards/red/infinite_copium.tres",
	"res://data/cards/red/billion_must_crit.tres",
]

const RARITY_DIRECTORIES: Dictionary[int, String] = {
	CardData.Rarity.NORMAL: "res://data/cards/normal",
	CardData.Rarity.ADVANCED: "res://data/cards/advanced",
	CardData.Rarity.LEGENDARY: "res://data/cards/legendary",
	CardData.Rarity.RED: "res://data/cards/red",
}

var normal_cards: Array[CardData] = []
var advanced_cards: Array[CardData] = []
var legendary_cards: Array[CardData] = []
var red_cards: Array[CardData] = []

## Relative rarity roll weights when drafting cards on level-up.
var rarity_weights: Dictionary[int, float] = {
	CardData.Rarity.NORMAL: 58.0,
	CardData.Rarity.ADVANCED: 26.0,
	CardData.Rarity.LEGENDARY: 12.0,
	CardData.Rarity.RED: 4.0,
}

## Flat-increment bad-luck protection (pity) for high-rarity tiers.
var legendary_pity: PityRoll = PityRoll.new()
var red_pity: PityRoll = PityRoll.new()
var legendary_pity_increment: float = 3.0
var red_pity_increment: float = 1.5
var draft_rng: RandomNumberGenerator = null
var _last_offered_ids: Dictionary[StringName, bool] = {}


static func create_default() -> CardPool:
	var pool := CardPool.new()
	pool.load_default_cards()
	return pool


func load_default_cards() -> void:
	normal_cards.clear()
	advanced_cards.clear()
	legendary_cards.clear()
	red_cards.clear()

	_load_paths_into(DEFAULT_NORMAL_PATHS, normal_cards)
	_load_paths_into(DEFAULT_ADVANCED_PATHS, advanced_cards)
	_load_paths_into(DEFAULT_LEGENDARY_PATHS, legendary_cards)
	_load_paths_into(DEFAULT_RED_PATHS, red_cards)

	# Also discover any additional .tres cards placed in res://data/cards/<tier>/
	for rarity_key: int in RARITY_DIRECTORIES:
		_scan_directory_into(RARITY_DIRECTORIES[rarity_key], get_bucket(rarity_key))


func get_bucket(rarity: int) -> Array[CardData]:
	match rarity:
		CardData.Rarity.NORMAL:
			return normal_cards
		CardData.Rarity.ADVANCED:
			return advanced_cards
		CardData.Rarity.LEGENDARY:
			return legendary_cards
		CardData.Rarity.RED:
			return red_cards
	return normal_cards


func get_all_cards() -> Array[CardData]:
	var all: Array[CardData] = []
	all.append_array(normal_cards)
	all.append_array(advanced_cards)
	all.append_array(legendary_cards)
	all.append_array(red_cards)
	return all


## Rolls up to `count` distinct eligible cards using weighted rarity selection,
## flat-increment pity for Legendary/Red tiers, recent-offer avoidance, passive
## slot/prerequisite filtering, and optional early Passive Unlock slot guarantee.
func roll_draft(
		count: int = 3,
		owned_stacks: Dictionary = {},
		allow_red: bool = true,
		owned_passives: Dictionary = {},
		max_passive_slots: int = 2,
		guarantee_passive_unlock: bool = false,
		owned_elements: Dictionary = {}
) -> Array[CardData]:
	var chosen: Array[CardData] = []
	var chosen_ids: Dictionary[StringName, bool] = {}

	# Early hybrid guarantee: ensure at least 1 Passive Unlock card appears on Level 2
	# if the player doesn't own a passive yet.
	if guarantee_passive_unlock and owned_passives.is_empty() and count > 0:
		var passive_candidates: Array[CardData] = []
		for card in get_all_cards():
			if card != null and not card.passive_grant_id.is_empty():
				if _is_card_eligible(card, owned_stacks, chosen_ids, owned_passives, max_passive_slots, owned_elements):
					passive_candidates.append(card)
		if not passive_candidates.is_empty():
			var idx := draft_rng.randi_range(0, passive_candidates.size() - 1) if draft_rng else (randi() % passive_candidates.size())
			var picked_passive := passive_candidates[idx]
			chosen.append(picked_passive)
			chosen_ids[_card_key(picked_passive)] = true

	while chosen.size() < count:
		var rarity := _roll_available_rarity(owned_stacks, chosen_ids, allow_red, owned_passives, max_passive_slots, owned_elements)
		if rarity < 0:
			break
		var candidates := _eligible_in_bucket(get_bucket(rarity), owned_stacks, chosen_ids, owned_passives, max_passive_slots, owned_elements)
		if candidates.is_empty():
			break
		# Prefer cards not shown in the immediately previous draft (Managed Rotation)
		var fresh: Array[CardData] = []
		for c in candidates:
			if not _last_offered_ids.has(_card_key(c)):
				fresh.append(c)
		var pick_from := fresh if not fresh.is_empty() else candidates
		var pick_idx := draft_rng.randi_range(0, pick_from.size() - 1) if draft_rng else (randi() % pick_from.size())
		var picked := pick_from[pick_idx]
		chosen.append(picked)
		chosen_ids[_card_key(picked)] = true

	# Update flat-increment pity counters & recent-offer cache
	var saw_legendary := false
	var saw_red := false
	_last_offered_ids.clear()
	for card in chosen:
		_last_offered_ids[_card_key(card)] = true
		if card.rarity == CardData.Rarity.LEGENDARY:
			saw_legendary = true
		elif card.rarity == CardData.Rarity.RED:
			saw_red = true

	if saw_legendary:
		legendary_pity.record_hit()
	else:
		legendary_pity.record_miss()

	if allow_red:
		if saw_red:
			red_pity.record_hit()
		else:
			red_pity.record_miss()

	return chosen


func _roll_available_rarity(
		owned_stacks: Dictionary,
		chosen_ids: Dictionary[StringName, bool],
		allow_red: bool,
		owned_passives: Dictionary,
		max_passive_slots: int,
		owned_elements: Dictionary = {}
) -> int:
	var available: Array[int] = []
	var weights: Array[float] = []
	var total_weight := 0.0

	for rarity_val: int in [
		CardData.Rarity.NORMAL,
		CardData.Rarity.ADVANCED,
		CardData.Rarity.LEGENDARY,
		CardData.Rarity.RED,
	]:
		if rarity_val == CardData.Rarity.RED and not allow_red:
			continue
		var w := float(rarity_weights.get(rarity_val, 0.0))
		if rarity_val == CardData.Rarity.LEGENDARY:
			w = legendary_pity.get_boosted_value(w, legendary_pity_increment)
		elif rarity_val == CardData.Rarity.RED:
			w = red_pity.get_boosted_value(w, red_pity_increment)
		if w <= 0.0:
			continue
		if _eligible_in_bucket(get_bucket(rarity_val), owned_stacks, chosen_ids, owned_passives, max_passive_slots, owned_elements).is_empty():
			continue
		available.append(rarity_val)
		weights.append(w)
		total_weight += w

	if available.is_empty():
		return -1

	var roll := (draft_rng.randf() if draft_rng else randf()) * total_weight
	var accum := 0.0
	for i in available.size():
		accum += weights[i]
		if roll <= accum:
			return available[i]
	return available.back()


func _eligible_in_bucket(
		bucket: Array[CardData],
		owned_stacks: Dictionary,
		chosen_ids: Dictionary[StringName, bool],
		owned_passives: Dictionary = {},
		max_passive_slots: int = 2,
		owned_elements: Dictionary = {}
) -> Array[CardData]:
	var result: Array[CardData] = []
	for card in bucket:
		if _is_card_eligible(card, owned_stacks, chosen_ids, owned_passives, max_passive_slots, owned_elements):
			result.append(card)
	return result


func _is_card_eligible(
		card: CardData,
		owned_stacks: Dictionary,
		chosen_ids: Dictionary[StringName, bool],
		owned_passives: Dictionary,
		max_passive_slots: int,
		owned_elements: Dictionary = {}
) -> bool:
	if card == null:
		return false
	var key := _card_key(card)
	if chosen_ids.has(key):
		return false
	if card.max_stacks > 0 and int(owned_stacks.get(key, 0)) >= card.max_stacks:
		return false
	if not card.required_passive_id.is_empty() and int(owned_passives.get(card.required_passive_id, 0)) <= 0:
		return false
	if not card.required_element.is_empty() and not owned_elements.has(card.required_element):
		return false
	if not card.passive_grant_id.is_empty():
		var already_has := int(owned_passives.get(card.passive_grant_id, 0)) > 0
		if not already_has:
			if owned_passives.size() >= max_passive_slots:
				return false
			if PassiveLoadoutComponent.has_category_filled(owned_passives, card.passive_grant_id):
				return false
	return true


func _load_paths_into(paths: PackedStringArray, target: Array[CardData]) -> void:
	for path in paths:
		if not ResourceLoader.exists(path):
			continue
		var res := ResourceLoader.load(path)
		if res is CardData:
			_append_unique(res as CardData, target)


func _scan_directory_into(dir_path: String, target: Array[CardData]) -> void:
	if not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var full_path := dir_path.path_join(file_name)
			var res := ResourceLoader.load(full_path)
			if res is CardData:
				_append_unique(res as CardData, target)
		file_name = dir.get_next()
	dir.list_dir_end()


func _append_unique(card: CardData, target: Array[CardData]) -> void:
	var key := _card_key(card)
	for existing in target:
		if _card_key(existing) == key:
			return
	target.append(card)


static func _card_key(card: CardData) -> StringName:
	return card.id if not card.id.is_empty() else StringName(card.title.to_snake_case())
