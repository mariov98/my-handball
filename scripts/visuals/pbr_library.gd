extends RefCounted
class_name PbrLibrary

## Procedural PBR maps for the indoor hall. No purchased textures.
## Albedo / tangent normal / ORM (R=AO, G=roughness, B=metallic) generated once
## and shared. Kit colours stay on albedo_color so Home/Away remain distinct.

const WOOD_SIZE := 256
const DETAIL_SIZE := 128
const BALL_W := 256
const BALL_H := 128
const LUT_SIZE := 17

static var _ready: bool = false
static var _wood_albedo: ImageTexture
static var _wood_normal: ImageTexture
static var _wood_orm: ImageTexture
static var _concrete_albedo: ImageTexture
static var _concrete_normal: ImageTexture
static var _concrete_orm: ImageTexture
static var _fabric_albedo: ImageTexture
static var _fabric_normal: ImageTexture
static var _fabric_orm: ImageTexture
static var _skin_normal: ImageTexture
static var _skin_orm: ImageTexture
static var _hair_normal: ImageTexture
static var _hair_orm: ImageTexture
static var _ball_albedo: ImageTexture
static var _ball_normal: ImageTexture
static var _ball_orm: ImageTexture
static var _leather_orm: ImageTexture
static var _paint_orm: ImageTexture
static var _plastic_orm: ImageTexture
static var _metal_orm: ImageTexture
static var _lut: ImageTexture3D


static func ensure() -> void:
	if _ready:
		return
	_build_wood()
	_build_concrete()
	_build_fabric()
	_build_skin()
	_build_hair()
	_build_ball()
	_leather_orm = _solid_orm(DETAIL_SIZE, 0.92, 0.48, 0.04)
	_paint_orm = _solid_orm(64, 0.96, 0.42, 0.08)
	_plastic_orm = _solid_orm(64, 0.94, 0.58, 0.02)
	_metal_orm = _solid_orm(64, 0.88, 0.38, 0.72)
	_lut = _build_indoor_lut()
	_ready = true


static func court_wood() -> ORMMaterial3D:
	ensure()
	var mat := _orm_mat(Color(0.82, 0.72, 0.58), _wood_albedo, _wood_normal, _wood_orm, 0.92)
	_triplanar(mat, Vector3(0.22, 0.22, 0.22))
	return mat


static func hall_concrete(albedo: Color) -> ORMMaterial3D:
	ensure()
	var mat := _orm_mat(albedo, _concrete_albedo, _concrete_normal, _concrete_orm, 0.55)
	_triplanar(mat, Vector3(0.18, 0.18, 0.18))
	return mat


static func painted(albedo: Color, roughness_mul: float = 1.0) -> ORMMaterial3D:
	ensure()
	return _orm_mat(albedo, null, null, _paint_orm, roughness_mul)


static func plastic(albedo: Color) -> ORMMaterial3D:
	ensure()
	return _orm_mat(albedo, null, null, _plastic_orm, 1.0)


static func metal(albedo: Color) -> ORMMaterial3D:
	ensure()
	return _orm_mat(albedo, null, null, _metal_orm, 1.0)


static func fabric(albedo: Color, roughness_mul: float = 1.0) -> ORMMaterial3D:
	ensure()
	var mat := _orm_mat(albedo, _fabric_albedo, _fabric_normal, _fabric_orm, roughness_mul)
	mat.uv1_scale = Vector3(3.2, 3.2, 3.2)
	return mat


static func skin(albedo: Color) -> ORMMaterial3D:
	ensure()
	return _orm_mat(albedo, null, _skin_normal, _skin_orm, 1.0)


static func hair(albedo: Color) -> ORMMaterial3D:
	ensure()
	return _orm_mat(albedo, null, _hair_normal, _hair_orm, 1.0)


static func leather(albedo: Color) -> ORMMaterial3D:
	ensure()
	return _orm_mat(albedo, null, null, _leather_orm, 1.0)


static func ball() -> ORMMaterial3D:
	ensure()
	var mat := _orm_mat(Color(1.0, 0.96, 0.90), _ball_albedo, _ball_normal, _ball_orm, 1.0)
	# Keep the ball the brightest orange object under indoor floods.
	mat.emission_enabled = true
	mat.emission = Color(0.42, 0.14, 0.02)
	mat.emission_energy_multiplier = 0.22
	return mat


static func indoor_lut() -> ImageTexture3D:
	ensure()
	return _lut


static func maps_ready() -> bool:
	return _ready and _wood_albedo != null and _ball_albedo != null and _lut != null


static func _orm_mat(
	albedo: Color,
	albedo_tex: Texture2D,
	normal_tex: Texture2D,
	orm_tex: Texture2D,
	roughness_mul: float
) -> ORMMaterial3D:
	var mat := ORMMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = roughness_mul
	mat.metallic = 1.0
	if albedo_tex:
		mat.albedo_texture = albedo_tex
	if normal_tex:
		mat.normal_enabled = true
		mat.normal_texture = normal_tex
		mat.normal_scale = 0.7
	if orm_tex:
		mat.orm_texture = orm_tex
	return mat


static func _triplanar(mat: ORMMaterial3D, scale: Vector3) -> void:
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = scale
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


static func _tex(img: Image) -> ImageTexture:
	# Dummy/headless renderer has no GPU mip chain; skip so smoke stays quiet.
	if DisplayServer.get_name() != "headless":
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _hash(ix: int, iy: int, seed: int) -> float:
	var n := ix * 374761393 + iy * 668265263 + seed * 1274126177
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0x7fffffff) / 2147483647.0


static func _fade(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


static func _value_noise(x: float, y: float, seed: int) -> float:
	var x0 := int(floor(x))
	var y0 := int(floor(y))
	var fx := _fade(x - float(x0))
	var fy := _fade(y - float(y0))
	var v00 := _hash(x0, y0, seed)
	var v10 := _hash(x0 + 1, y0, seed)
	var v01 := _hash(x0, y0 + 1, seed)
	var v11 := _hash(x0 + 1, y0 + 1, seed)
	return lerpf(lerpf(v00, v10, fx), lerpf(v01, v11, fx), fy)


static func _fbm(x: float, y: float, seed: int, octaves: int) -> float:
	var amp := 0.5
	var freq := 1.0
	var sum := 0.0
	var norm := 0.0
	for i in octaves:
		sum += amp * _value_noise(x * freq, y * freq, seed + i * 19)
		norm += amp
		amp *= 0.5
		freq *= 2.03
	return sum / maxf(norm, 0.0001)


static func _put_rgb(data: PackedByteArray, i: int, r: float, g: float, b: float) -> void:
	data[i] = int(clampf(r, 0.0, 1.0) * 255.0)
	data[i + 1] = int(clampf(g, 0.0, 1.0) * 255.0)
	data[i + 2] = int(clampf(b, 0.0, 1.0) * 255.0)


static func _image_rgb(w: int, h: int, data: PackedByteArray) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.set_data(w, h, false, Image.FORMAT_RGB8, data)
	return img


static func _normal_from_height(height: PackedFloat32Array, w: int, h: int, strength: float) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(w * h * 3)
	for y in h:
		for x in w:
			var xl := height[y * w + ((x - 1 + w) % w)]
			var xr := height[y * w + ((x + 1) % w)]
			var yd := height[((y - 1 + h) % h) * w + x]
			var yu := height[((y + 1) % h) * w + x]
			var nx := (xl - xr) * strength
			var ny := (yd - yu) * strength
			var nz := 1.0
			var inv := 1.0 / sqrt(nx * nx + ny * ny + nz * nz)
			var i := (y * w + x) * 3
			_put_rgb(data, i, nx * inv * 0.5 + 0.5, ny * inv * 0.5 + 0.5, nz * inv * 0.5 + 0.5)
	return _tex(_image_rgb(w, h, data))


static func _solid_orm(size: int, ao: float, rough: float, metal: float) -> ImageTexture:
	var data := PackedByteArray()
	data.resize(size * size * 3)
	for i in size * size:
		_put_rgb(data, i * 3, ao, rough, metal)
	return _tex(_image_rgb(size, size, data))


static func _build_wood() -> void:
	var w := WOOD_SIZE
	var h := WOOD_SIZE
	var albedo := PackedByteArray()
	var orm := PackedByteArray()
	albedo.resize(w * h * 3)
	orm.resize(w * h * 3)
	var height := PackedFloat32Array()
	height.resize(w * h)
	# ~12 boards across the 2 m tile → ~16.5 cm indoor maple boards.
	var boards := 12.0
	for y in h:
		for x in w:
			var u := float(x) / float(w)
			var v := float(y) / float(h)
			var board_f := u * boards
			var board_i := int(floor(board_f))
			var local := board_f - float(board_i)
			var edge := minf(local, 1.0 - local)
			var seam := 1.0 - smoothstep(0.0, 0.045, edge)
			var plank := _hash(board_i, 3, 11)
			var grain := _fbm(u * 3.0 + plank * 4.0, v * 28.0, 21, 4)
			var fine := _value_noise(u * 40.0, v * 90.0, 7)
			var tone := 0.86 + plank * 0.18 + (grain - 0.5) * 0.16 + (fine - 0.5) * 0.05
			tone *= 1.0 - seam * 0.38
			var r := 0.72 * tone
			var g := 0.50 * tone
			var b := 0.30 * tone
			var i := (y * w + x) * 3
			_put_rgb(albedo, i, r, g, b)
			var ao := 1.0 - seam * 0.45
			var rough := 0.40 + seam * 0.22 + (1.0 - grain) * 0.06
			_put_rgb(orm, i, ao, rough, 0.0)
			height[y * w + x] = grain * 0.35 + fine * 0.08 - seam * 0.85
	_wood_albedo = _tex(_image_rgb(w, h, albedo))
	_wood_orm = _tex(_image_rgb(w, h, orm))
	_wood_normal = _normal_from_height(height, w, h, 3.4)


static func _build_concrete() -> void:
	var w := DETAIL_SIZE
	var h := DETAIL_SIZE
	var albedo := PackedByteArray()
	var orm := PackedByteArray()
	albedo.resize(w * h * 3)
	orm.resize(w * h * 3)
	var height := PackedFloat32Array()
	height.resize(w * h)
	for y in h:
		for x in w:
			var u := float(x) / float(w)
			var v := float(y) / float(h)
			var n := _fbm(u * 8.0, v * 8.0, 41, 4)
			var speck := _hash(x, y, 5)
			var tone := 0.78 + (n - 0.5) * 0.18 + (speck - 0.5) * 0.06
			var i := (y * w + x) * 3
			_put_rgb(albedo, i, tone, tone, tone * 1.02)
			_put_rgb(orm, i, 0.92, 0.82 + n * 0.1, 0.0)
			height[y * w + x] = n
	_concrete_albedo = _tex(_image_rgb(w, h, albedo))
	_concrete_orm = _tex(_image_rgb(w, h, orm))
	_concrete_normal = _normal_from_height(height, w, h, 1.6)


static func _build_fabric() -> void:
	var w := DETAIL_SIZE
	var h := DETAIL_SIZE
	var albedo := PackedByteArray()
	var orm := PackedByteArray()
	albedo.resize(w * h * 3)
	orm.resize(w * h * 3)
	var height := PackedFloat32Array()
	height.resize(w * h)
	for y in h:
		for x in w:
			var weave_u := 0.5 + 0.5 * sin(float(x) * 0.85)
			var weave_v := 0.5 + 0.5 * sin(float(y) * 0.85)
			var weave := weave_u * 0.55 + weave_v * 0.45
			var n := _value_noise(float(x) * 0.2, float(y) * 0.2, 9)
			var tone := 0.90 + (weave - 0.5) * 0.10 + (n - 0.5) * 0.04
			var i := (y * w + x) * 3
			_put_rgb(albedo, i, tone, tone, tone)
			_put_rgb(orm, i, 0.94, 0.70 + (1.0 - weave) * 0.12, 0.0)
			height[y * w + x] = weave
	_fabric_albedo = _tex(_image_rgb(w, h, albedo))
	_fabric_orm = _tex(_image_rgb(w, h, orm))
	_fabric_normal = _normal_from_height(height, w, h, 2.2)


static func _build_skin() -> void:
	var w := DETAIL_SIZE
	var h := DETAIL_SIZE
	var orm := PackedByteArray()
	orm.resize(w * h * 3)
	var height := PackedFloat32Array()
	height.resize(w * h)
	for y in h:
		for x in w:
			var n := _fbm(float(x) * 0.18, float(y) * 0.18, 61, 3)
			var i := (y * w + x) * 3
			_put_rgb(orm, i, 0.96, 0.58 + n * 0.1, 0.0)
			height[y * w + x] = n
	_skin_orm = _tex(_image_rgb(w, h, orm))
	_skin_normal = _normal_from_height(height, w, h, 0.9)


static func _build_hair() -> void:
	var w := DETAIL_SIZE
	var h := DETAIL_SIZE
	var orm := PackedByteArray()
	orm.resize(w * h * 3)
	var height := PackedFloat32Array()
	height.resize(w * h)
	for y in h:
		for x in w:
			var strand := 0.5 + 0.5 * sin(float(x) * 1.7 + _value_noise(float(x) * 0.1, float(y) * 0.05, 3) * 4.0)
			var i := (y * w + x) * 3
			_put_rgb(orm, i, 0.9, 0.78 + strand * 0.1, 0.0)
			height[y * w + x] = strand
	_hair_orm = _tex(_image_rgb(w, h, orm))
	_hair_normal = _normal_from_height(height, w, h, 1.8)


static func _build_ball() -> void:
	var w := BALL_W
	var h := BALL_H
	var albedo := PackedByteArray()
	var orm := PackedByteArray()
	albedo.resize(w * h * 3)
	orm.resize(w * h * 3)
	var height := PackedFloat32Array()
	height.resize(w * h)
	for y in h:
		for x in w:
			var u := float(x) / float(w)
			var v := float(y) / float(h)
			# Handball-like panel seams: meridians + two latitude bands.
			var seam_u := absf(fposmod(u * 8.0, 1.0) - 0.5)
			var seam_v := minf(absf(v - 0.33), absf(v - 0.67))
			var seam := 1.0 if (seam_u > 0.46 or seam_v < 0.018) else 0.0
			var pebble := _fbm(u * 36.0, v * 18.0, 77, 3)
			var tone := 0.92 + (pebble - 0.5) * 0.10
			tone *= 1.0 - seam * 0.55
			var i := (y * w + x) * 3
			_put_rgb(albedo, i, 0.98 * tone, 0.40 * tone, 0.06 * tone)
			_put_rgb(orm, i, 1.0 - seam * 0.25, 0.36 + seam * 0.2 + (1.0 - pebble) * 0.06, 0.02)
			height[y * w + x] = pebble * 0.45 - seam * 0.9
	_ball_albedo = _tex(_image_rgb(w, h, albedo))
	_ball_orm = _tex(_image_rgb(w, h, orm))
	_ball_normal = _normal_from_height(height, w, h, 2.6)


static func _build_indoor_lut() -> ImageTexture3D:
	var n := LUT_SIZE
	var images: Array[Image] = []
	for z in n:
		var data := PackedByteArray()
		data.resize(n * n * 3)
		var b := float(z) / float(n - 1)
		for y in n:
			var g := float(y) / float(n - 1)
			for x in n:
				var r := float(x) / float(n - 1)
				# Indoor sports grade: slight warm highlights, lifted readable shadows,
				# preserve near-whites so court lines stay clean.
				var luma := r * 0.30 + g * 0.59 + b * 0.11
				var shadow := clampf(1.0 - luma * 2.4, 0.0, 1.0)
				var hi := clampf((luma - 0.62) / 0.38, 0.0, 1.0)
				var rr := r + shadow * 0.025 + hi * 0.018
				var gg := g + shadow * 0.018 + hi * 0.008
				var bb := b + shadow * 0.030 - hi * 0.012
				# Gentle contrast around midtones without crushing kits.
				rr = clampf((rr - 0.5) * 1.04 + 0.5, 0.0, 1.0)
				gg = clampf((gg - 0.5) * 1.04 + 0.5, 0.0, 1.0)
				bb = clampf((bb - 0.5) * 1.04 + 0.5, 0.0, 1.0)
				_put_rgb(data, (y * n + x) * 3, rr, gg, bb)
		images.append(_image_rgb(n, n, data))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, n, n, n, false, images)
	return tex
