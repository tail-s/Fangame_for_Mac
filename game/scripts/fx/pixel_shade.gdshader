shader_type canvas_item;
// CanvasGroup shader for enemies, bosses and their shots: gives the flat vector
// drawing an inked, cel-shaded look.
//   - dark outline around solid shapes
//   - edge bevel: a pixel just below a different colour region (or the shape's top
//     edge) gets the light tone, one just above gets the shadow tone
//   - darker inner line where a region meets a lighter one on its left / right
// Translucent pixels (telegraphs, glows, frozen overlay) pass through untouched.
// Pre-shaded art (baked sprites, which already have outlines) opts out by being
// drawn at alpha ~0.98 (PixelArt.PRESHADED): it passes through and gets no outline.
//
// The canvas is drawn at the window's resolution, so "next pixel" means nothing in
// world terms. Outline and bevel are `line_width` world units wide instead: the
// neighbours are sampled that far away, using the global `px_per_unit` (device
// pixels per world unit) that the Game autoload keeps current. At about 4 px one
// tap per side would leave notches at corners, so the outline looks around in two
// rings (16 + 8 directions) and the bevel also at half the distance.

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec4 outline_color : source_color = vec4(0.05, 0.08, 0.16, 1.0);
uniform float solid = 0.8;
uniform float edge = 0.09;
// Outline and bevel width in world units (what one pixel of the old 768x432 canvas was).
uniform float line_width = 0.5;
global uniform float px_per_unit;
const float PRE_LO = 0.95;
const float PRE_HI = 0.992;
const vec3 LUMA = vec3(0.299, 0.587, 0.114);

// Unit directions every 22.5 degrees; the even entries are the 8 compass points.
const vec2 RING[16] = vec2[16](
	vec2(1.0, 0.0), vec2(0.9239, 0.3827), vec2(0.7071, 0.7071), vec2(0.3827, 0.9239),
	vec2(0.0, 1.0), vec2(-0.3827, 0.9239), vec2(-0.7071, 0.7071), vec2(-0.9239, 0.3827),
	vec2(-1.0, 0.0), vec2(-0.9239, -0.3827), vec2(-0.7071, -0.7071), vec2(-0.3827, -0.9239),
	vec2(0.0, -1.0), vec2(0.3827, -0.9239), vec2(0.7071, -0.7071), vec2(0.9239, -0.3827));

bool preshaded(vec4 c) {
	return c.a >= PRE_LO && c.a < PRE_HI;
}

bool outlines(vec4 c) {
	return c.a >= solid && !preshaded(c);
}

vec4 px(vec2 uv) {
	vec4 c = textureLod(screen_texture, uv, 0.0);
	if (c.a > 0.0001) {
		c.rgb /= c.a;
	}
	return c;
}

bool differs(vec4 a, vec4 b) {
	if (b.a < solid) {
		return true;
	}
	vec3 d = abs(a.rgb - b.rgb);
	return d.r + d.g + d.b > edge * 3.0;
}

// A lighter solid region lies on that side (the inner line is drawn on the darker one).
bool lighter_side(vec4 c, vec4 side, float lum) {
	return differs(c, side) && side.a >= solid && dot(side.rgb, LUMA) > lum;
}

void fragment() {
	// Whole device pixels: every tap must land on a pixel centre. Seen in the
	// Compatibility renderer: a tap between two pixels comes back blended (the
	// nearest hint does not hold for the screen texture), which turns a pre-shaded
	// edge (alpha 0.98) into a "solid" alpha and draws a stray outline around it.
	float r = max(1.0, floor(line_width * px_per_unit + 0.5));
	float h = max(1.0, floor(r * 0.5 + 0.5));
	vec2 d = SCREEN_PIXEL_SIZE * r;
	vec2 dh = SCREEN_PIXEL_SIZE * h;
	vec4 c = px(SCREEN_UV);
	if (preshaded(c)) {
		COLOR = vec4(c.rgb, 1.0);
	} else if (c.a < solid) {
		// Outline: a solid pixel within `r` in any direction.
		bool hit = false;
		for (int i = 0; i < 16 && !hit; i++) {
			hit = outlines(px(SCREEN_UV + floor(RING[i] * r + 0.5) * SCREEN_PIXEL_SIZE));
		}
		for (int i = 0; i < 16 && !hit; i += 2) {
			hit = outlines(px(SCREEN_UV + floor(RING[i] * h + 0.5) * SCREEN_PIXEL_SIZE));
		}
		COLOR = hit ? outline_color : c;
	} else {
		vec3 col = c.rgb;
		float lum = dot(col, LUMA);
		vec2 x = vec2(1.0, 0.0);
		vec2 y = vec2(0.0, 1.0);
		if (differs(c, px(SCREEN_UV - y * d)) || differs(c, px(SCREEN_UV - y * dh))) {
			col = mix(col, vec3(1.0, 0.98, 0.92), 0.32);
		} else if (differs(c, px(SCREEN_UV + y * d)) || differs(c, px(SCREEN_UV + y * dh))) {
			col = col * vec3(0.62, 0.64, 0.78);
		} else if (lighter_side(c, px(SCREEN_UV - x * d), lum) || lighter_side(c, px(SCREEN_UV - x * dh), lum)
				|| lighter_side(c, px(SCREEN_UV + x * d), lum) || lighter_side(c, px(SCREEN_UV + x * dh), lum)) {
			col = col * 0.72;
		}
		COLOR = vec4(col, 1.0);
	}
}
