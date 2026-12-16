class_name DeepRng
extends RefCounted

## Deterministic integer-only PRNG (Mulberry32 + FNV-1a).
## Guarantees identical mountains, deals, and AI turns across replays and Blazium peers.

const MASK32: int = 0xFFFFFFFF
const FNV_OFFSET: int = 0x811C9DC5
const FNV_PRIME: int = 0x01000193

var state: int = 1


func _init(seed_value: int = 1) -> void:
	reseed(seed_value)


func reseed(seed_value: int) -> void:
	state = (seed_value & MASK32)
	if state == 0:
		state = 0x6D2B79F5


static func hash_string(text: String) -> int:
	var h: int = FNV_OFFSET
	var bytes: PackedByteArray = text.to_utf8_buffer()
	for b in bytes:
		h = ((h ^ int(b)) * FNV_PRIME) & MASK32
	if h == 0:
		h = 1
	return h


func next_u32() -> int:
	state = (state + 0x6D2B79F5) & MASK32
	var t: int = state
	t = _imul32(t ^ (t >> 15), t | 1)
	t = (t ^ ((t + _imul32(t ^ (t >> 7), t | 61)) & MASK32)) & MASK32
	return (t ^ (t >> 14)) & MASK32


func next_int(limit: int) -> int:
	if limit <= 1:
		return 0
	return next_u32() % limit


func next_range(min_val: int, max_val: int) -> int:
	if max_val <= min_val:
		return min_val
	return min_val + next_int(max_val - min_val + 1)


func shuffle_array(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j: int = next_int(i + 1)
		var tmp = items[i]
		items[i] = items[j]
		items[j] = tmp


func clone() -> DeepRng:
	var copy := DeepRng.new(1)
	copy.state = state
	return copy


static func _imul32(a: int, b: int) -> int:
	var a_lo: int = a & 0xFFFF
	var a_hi: int = (a >> 16) & 0xFFFF
	var b_lo: int = b & 0xFFFF
	var b_hi: int = (b >> 16) & 0xFFFF
	var lo: int = a_lo * b_lo
	var mid: int = ((a_hi * b_lo + a_lo * b_hi) & 0xFFFF) << 16
	return (lo + mid) & MASK32
