class_name MarbleBag
extends RefCounted

## Draw-without-replacement shuffle bag (Wyatt Cheng's "Marble Bag" tool).
## Preserves exact long-term ratios while eliminating extreme streaks of bad or
## unfair rolls (e.g., all-Brute wave spikes or repeating boss moves).

var _template: Array = []
var _bag: Array = []


func clear() -> void:
	_template.clear()
	_bag.clear()


func add_item(item: Variant, count: int = 1) -> void:
	for _i in maxi(count, 0):
		_template.append(item)


func set_entries(entries: Dictionary) -> void:
	clear()
	for item in entries:
		add_item(item, int(entries[item]))


func is_empty() -> bool:
	return _template.is_empty()


func remaining() -> int:
	return _bag.size()


func refill(rng: RandomNumberGenerator = null) -> void:
	_bag = _template.duplicate()
	_shuffle(_bag, rng)


func draw(rng: RandomNumberGenerator = null) -> Variant:
	if _template.is_empty():
		return null
	if _bag.is_empty():
		refill(rng)
	return _bag.pop_back()


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	if rng == null:
		arr.shuffle()
		return
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
