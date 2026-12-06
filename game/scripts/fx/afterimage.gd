extends CanvasGroup
## Afterimage: a coloured copy of a character's current picture that stays where it
## was made and fades out. Used for rushes, dives and armor dashes.
## The copy is drawn just behind the character (same z, earlier sibling).
##
## A character is many overlapping part sprites (scripts/player/sprite_visual.gd), so
## the copy is a CanvasGroup like the character's own rig node: the parts are composed
## first and the result is tinted and faded as one image (group_shader()). Fading the
## sprites one by one would show every joint twice as dark.

## The heroes' shipped colours, per part sprite: the art's colour times itself (and the
## inherited modulate once). The per-sprite flash shader of the frame-sheet days
## (sprite_flash.gdshader) multiplied the texture in twice, because Godot 4's fragment
## COLOR already holds it, so every hero has always been shown with squared, darker
## colours: deep outlines, near-black accessory fills (cape / wing / coat roots). The
## game keeps that look until it is changed on purpose (then drop this material and
## paint the fills; the HUD badge already shows the true colours, as before).
## Alpha is not squared, so the soft edges of high-density art keep their width.
const PART_CODE := """shader_type canvas_item;

void fragment() {
	COLOR.rgb *= texture(TEXTURE, UV).rgb;
}
"""

## Tint + fade for a CanvasGroup's composed picture (the sprite_flash look applied to
## the whole figure at once, after PART_CODE coloured the parts). `fade` is the
## figure's opacity: ancestors' modulate already reached the children, so the group
## does not apply COLOR a second time.
## `clip_below` cuts the picture under a line in the group's own space (y down, feet
## at 0): the old frame cells ended 4 units under the feet, which kept wing tips and
## coat tails from showing through the floor.
const GROUP_FLASH_CODE := """shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec4 tint : source_color = vec4(1.0);
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform float clip_below = 1000000.0;

varying float local_y;

void vertex() {
	local_y = VERTEX.y;
}

void fragment() {
	vec4 c = textureLod(screen_texture, SCREEN_UV, 0.0);
	if (local_y > clip_below) {
		c.a = 0.0;
	}
	if (c.a > 0.0001) {
		c.rgb /= c.a;
	}
	c.rgb = mix(c.rgb, tint.rgb, amount);
	COLOR = vec4(c.rgb, c.a * fade);
}
"""

static var _group_shader: Shader
static var _part_material: ShaderMaterial

var life := 0.22
var _t := 0.0
var _start_alpha := 0.6
var _mat: ShaderMaterial


## The shader every character group shares (uniforms: tint, amount, fade).
static func group_shader() -> Shader:
	if _group_shader == null:
		_group_shader = Shader.new()
		_group_shader.code = GROUP_FLASH_CODE
	return _group_shader


## The material every character part sprite shares (PART_CODE: shipped colours).
static func part_material() -> ShaderMaterial:
	if _part_material == null:
		var sh := Shader.new()
		sh.code = PART_CODE
		_part_material = ShaderMaterial.new()
		_part_material.shader = sh
	return _part_material


## Copies the visible Sprite2D children of `rig` (a SpriteVisual's rig node) into a
## new afterimage at the rig's world position. Returns null if nothing was visible.
static func capture(rig: Node2D, actor: Node2D, color: Color, alpha := 0.6, duration := 0.22) -> Node2D:
	var host := actor.get_parent()
	if host == null:
		return null
	var ghost = load("res://scripts/fx/afterimage.gd").new()
	ghost.life = duration
	ghost._start_alpha = alpha
	ghost.z_index = actor.z_index
	ghost.z_as_relative = actor.z_as_relative
	# Same filtering as the rig (linear for high-resolution parts).
	ghost.texture_filter = rig.texture_filter
	var n := 0
	for s in rig.get_children():
		if not (s is Sprite2D) or not s.visible:
			continue
		var c := Sprite2D.new()
		c.texture = s.texture
		c.centered = s.centered
		c.offset = s.offset
		c.flip_h = s.flip_h
		c.flip_v = s.flip_v
		c.region_enabled = s.region_enabled
		c.region_rect = s.region_rect
		c.position = s.position
		c.rotation = s.rotation
		c.scale = s.scale
		c.texture_filter = s.texture_filter
		# The part's own colouring (part_material()); the ghost's group tints it.
		c.material = s.material
		ghost.add_child(c)
		n += 1
	if n == 0:
		ghost.free()
		return null
	# One material per ghost: each fades on its own.
	var mat := ShaderMaterial.new()
	mat.shader = group_shader()
	mat.set_shader_parameter("tint", color)
	mat.set_shader_parameter("amount", 0.6)
	mat.set_shader_parameter("fade", alpha)
	if rig.material is ShaderMaterial:
		var clip = (rig.material as ShaderMaterial).get_shader_parameter("clip_below")
		if clip != null:
			mat.set_shader_parameter("clip_below", clip)
	ghost.material = mat
	ghost._mat = mat
	host.add_child(ghost)
	host.move_child(ghost, actor.get_index())
	# Whole transform: keeps the rig's facing flip and texel scale.
	ghost.global_transform = rig.global_transform
	return ghost


func _process(delta: float) -> void:
	_t += delta
	if _t >= life:
		queue_free()
		return
	var k := _t / life
	if _mat != null:
		_mat.set_shader_parameter("fade", _start_alpha * (1.0 - k * k))
