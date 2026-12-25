shader_type canvas_item;

// Metaball shader (Godot 4).
// Apply to a TextureRect / Sprite2D that displays a SubViewport texture
// containing your shapes on a TRANSPARENT background.

uniform vec4 fill_color : source_color = vec4(0.1686, 0.1569, 0.2314, 1.0); // #2b283b
uniform vec4 outline_color : source_color = vec4(1.0, 0.98, 0.88, 1.0);

// ON = use the color each shape was painted with (void.gd) and ignore outline_color.
uniform bool outline_from_shapes = false;

// How far shapes "reach" for each other, in texture pixels.
uniform float merge_radius : hint_range(1.0, 32.0) = 10.0;
// Outline width in pixels (0 = no outline).
uniform float outline_thickness : hint_range(0.0, 24.0) = 8.0;
// Lower = blobs grow and merge more, higher = tighter shapes.
uniform float threshold : hint_range(0.05, 0.95) = 0.4;

// Kernel resolution: samples = about 3.14 * R * R. Lower R for speed,
// raise R for a smoother edge.
const int R = 8;

// Returns vec3(field, gradient.x, gradient.y). The gradient is computed
// in the same loop, so it costs no extra texture reads.
vec3 field(sampler2D tex, vec2 uv, vec2 px) {
	float sum = 0.0;
	float wsum = 0.0;
	vec2 grad = vec2(0.0);
	float step_len = merge_radius / float(R);
	float r2 = float(R * R);

	for (int x = -R; x <= R; x++) {
		for (int y = -R; y <= R; y++) {
			vec2 o = vec2(float(x), float(y));
			float d2 = dot(o, o) / r2;
			if (d2 > 1.0) {
				continue;
			}
			float w = 1.0 - d2; // smooth falloff
			float a = textureLod(tex, uv + o * step_len * px, 0.0).a;
			sum += a * w;
			wsum += w;
			grad += a * o;
		}
	}

	// Derivative of the kernel, converted to per-pixel units.
	vec2 g = grad * (2.0 / r2) / (wsum * step_len);
	return vec3(sum / wsum, g);
}

// Color of the shape that counts most at this pixel. Only runs on outline pixels, to save time.
vec3 shape_color(sampler2D tex, vec2 uv, vec2 px) {
	float strongest = 0.0;
	vec3 color = outline_color.rgb;
	float step_len = merge_radius / float(R);
	for (int x = -R; x <= R; x++) {
		for (int y = -R; y <= R; y++) {
			vec2 o = vec2(float(x), float(y));
			vec4 texel = textureLod(tex, uv + o * step_len * px, 0.0);
			float strength = texel.a * (1.0 - dot(o, o) / float(R * R));
			if (strength > strongest) {
				strongest = strength;
				color = texel.rgb / texel.a;   // SubViewport colors are already multiplied by alpha
			}
		}
	}
	return color;
}

void fragment() {
	vec3 fg = field(TEXTURE, UV, TEXTURE_PIXEL_SIZE);
	float f = fg.x;

	// Approximate signed distance (in pixels) from the blob edge.
	float gl = max(length(fg.yz), 0.0001);
	float dist = (f - threshold) / gl;

	float inside = step(0.0, dist);
	float rim = inside * (1.0 - step(outline_thickness, dist));

	vec4 col = fill_color;
	if (rim > 0.5) {
		col = outline_from_shapes ? vec4(shape_color(TEXTURE, UV, TEXTURE_PIXEL_SIZE), 1.0) : outline_color;
	}
	COLOR = vec4(col.rgb, col.a * inside);
}
