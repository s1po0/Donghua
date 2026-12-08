extends RefCounted
## NoiseField - deterministic, seeded gradient noise used by the world generator.
##
## Table free on purpose: the gradient at a lattice point is derived directly
## from an integer hash, so the exact same field can be reproduced by
## tools/preview.py (Python) without shipping a gradient table. Keep the two
## implementations in sync.

var seed: int = 1337


func _init(p_seed: int = 1337) -> void:
	seed = p_seed


## 32-bit integer hash of a lattice point (+ salt).
func _hash(x: int, y: int, salt: int) -> int:
	var h: int = x * 374761393 + y * 668265263 + salt * 1274126177
	h = (h ^ (h >> 13)) & 0xFFFFFFFF
	h = (h * 1274126177) & 0xFFFFFFFF
	return (h ^ (h >> 16)) & 0xFFFF


## Gradient of unit length at a lattice point.
func _grad(x: int, y: int, salt: int) -> Vector2:
	var angle: float = float(_hash(x, y, salt + seed)) * (TAU / 65536.0)
	return Vector2(cos(angle), sin(angle))


static func _fade(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


## Gradient noise in roughly [-1, 1].
func noise_2d(x: float, y: float, salt: int = 0) -> float:
	var xi: int = floori(x)
	var yi: int = floori(y)
	var fx: float = x - float(xi)
	var fy: float = y - float(yi)

	var g00 := _grad(xi, yi, salt)
	var g10 := _grad(xi + 1, yi, salt)
	var g01 := _grad(xi, yi + 1, salt)
	var g11 := _grad(xi + 1, yi + 1, salt)

	var v00: float = g00.x * fx + g00.y * fy
	var v10: float = g10.x * (fx - 1.0) + g10.y * fy
	var v01: float = g01.x * fx + g01.y * (fy - 1.0)
	var v11: float = g11.x * (fx - 1.0) + g11.y * (fy - 1.0)

	var u: float = _fade(fx)
	var v: float = _fade(fy)
	return lerpf(lerpf(v00, v10, u), lerpf(v01, v11, u), v)


## Fractal Brownian motion, normalised to about [-1, 1].
func fbm(x: float, y: float, octaves: int = 5, lacunarity: float = 2.0, gain: float = 0.5, salt: int = 0) -> float:
	var amplitude: float = 1.0
	var frequency: float = 1.0
	var total: float = 0.0
	var norm: float = 0.0
	for o in octaves:
		total += amplitude * noise_2d(x * frequency, y * frequency, salt + o * 101)
		norm += amplitude
		amplitude *= gain
		frequency *= lacunarity
	if norm <= 0.0:
		return 0.0
	return total / norm


## Ridged multifractal in [0, 1] - the sharp "ink painting" mountain ridges.
func ridged(x: float, y: float, octaves: int = 4, salt: int = 0) -> float:
	var amplitude: float = 0.5
	var frequency: float = 1.0
	var total: float = 0.0
	var norm: float = 0.0
	for o in octaves:
		var n: float = 1.0 - absf(noise_2d(x * frequency, y * frequency, salt + o * 37))
		total += n * n * amplitude
		norm += amplitude
		amplitude *= 0.5
		frequency *= 2.0
	return clampf(total / maxf(norm, 0.0001), 0.0, 1.0)


## GLSL-compatible smoothstep.
static func smoothstep(edge0: float, edge1: float, x: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0 if x < edge0 else 1.0
	var t: float = clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
