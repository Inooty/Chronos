shader_type canvas_item;

uniform vec4 CAST_COLOR : source_color;
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_nearest;
uniform sampler2D fast_noise : repeat_enable, filter_linear;
uniform vec2 speed = vec2(0.03, 0.07);
// how far ripples push sideways, in game pixels
uniform float wave_strength = 2.0;
uniform float y_zoom;
uniform float pixel_size = 1.0;
uniform vec2 ripple_size = vec2(512.0, 64.0);

// sloped bank at each end of the water: how far it reaches in at the bottom, in game pixels (0 = off)
uniform float shore_left = 0.0;
uniform float shore_right = 0.0;
// how wide the strip is where the reflection breaks up before it reaches the bank
uniform float shore_fade = 24.0;
uniform vec4 shore_color : source_color = vec4(1.0, 1.0, 0.8863, 1.0);
// plain water, what the reflection breaks up into
uniform vec4 deep_color : source_color = vec4(0.1686, 0.1569, 0.2314, 1.0);

// line along the top of the water, set its alpha to 0 to hide it
uniform vec4 surface_color : source_color = vec4(1.0, 1.0, 0.8863, 1.0);
// filled in by water.gd: x position in game pixels, age in seconds, height in game pixels
const int MAX_RIPPLES = 16;
uniform vec3 ripples[MAX_RIPPLES];
// how fast ripples travel, in game pixels per second
uniform float ripple_speed = 55.0;

// empty room above the water, so waves can rise past the sprite's top edge
const float HEADROOM = 8.0;

varying vec2 water_size;
// how far the water has moved up or down right now, in game pixels
varying flat float bob;

// height of the surface at x in game pixels, below 0 means higher than calm water
float surface(float x) {
	float height = 0.0;
	for (int i = 0; i < MAX_RIPPLES; i++) {
		if (ripples[i].z <= 0.0) {
			continue;
		}
		// each ripple is a short bump that travels away from where it started, on both sides
		float from_front = abs(x - ripples[i].x) - ripples[i].y * ripple_speed;
		float bump = cos(from_front * 0.45) * exp(-from_front * from_front / 90.0);
		height -= bump * ripples[i].z * exp(-ripples[i].y * 1.8);
	}
	return clamp(floor(height / pixel_size + 0.5) * pixel_size, -HEADROOM + pixel_size, HEADROOM);
}

// distance from the bank in game pixels, below 0 means inside the ground
float shore_distance(vec2 p) {
	// sqrt makes the bank shallow near the surface and steeper further down
	float slope = sqrt(clamp(p.y / water_size.y, 0.0, 1.0));
	// uneven steps, so the bank isn't a clean curve
	float bump = (texture(fast_noise, vec2(p.y / 90.0, 0.3)).r - 0.5) * 16.0 * slope;
	float dist = 100000.0;
	if (shore_left > 0.0) {
		dist = min(dist, p.x - shore_left * slope - bump);
	}
	if (shore_right > 0.0) {
		dist = min(dist, water_size.x - p.x - shore_right * slope - bump);
	}
	return dist;
}

// checker-like pattern of 16 thresholds, for fading without half transparent pixels
float dither(vec2 cell) {
	ivec2 c = ivec2(mod(cell, 4.0));
	int bayer[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
	return (float(bayer[c.y * 4 + c.x]) + 0.5) / 16.0;
}

void vertex() {
	water_size = vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy)) / TEXTURE_PIXEL_SIZE;
	// whole pixels only, so the bank can stay lined up with the ground
	bob = floor(sin(TIME) * 0.01 * water_size.y / pixel_size + 0.5) * pixel_size;
	VERTEX.y += bob / length(MODEL_MATRIX[1].xy);

	// stretch the top edge up by HEADROOM. UV.y goes below 0 there, so the water itself stays in place
	if (UV.y < 0.5) {
		VERTEX.y -= HEADROOM / length(MODEL_MATRIX[1].xy);
		UV.y -= HEADROOM / water_size.y;
	}
}

void fragment() {
	vec2 grid = water_size / pixel_size;
	vec2 puv = (floor(UV * grid) + 0.5) / grid;
	vec2 snapped_screen = SCREEN_UV + (puv - UV) * water_size * y_zoom * SCREEN_PIXEL_SIZE;

	float noise = texture(fast_noise, puv * water_size / ripple_size + speed * TIME).r - 0.5;

	// a point this deep under the surface mirrors the point equally far above it,
	// so the sample moves up by twice the depth
	float depth = max(puv.y * water_size.y, 0.0);
	vec2 reflected_uv = vec2(snapped_screen.x, snapped_screen.y - 2.0 * depth * y_zoom * SCREEN_PIXEL_SIZE.y);

	// sideways only, in whole water pixels
	float x = puv.x * water_size.x;
	float top = surface(x);
	float top_left = surface(x - pixel_size);
	float top_right = surface(x + pixel_size);
	// ripples bend the reflection too, less the deeper it is
	float bend = (surface(x + 3.0) - surface(x - 3.0)) * exp(-depth / 25.0);
	float shift = floor((noise * 2.0 * wave_strength + bend) / pixel_size + 0.5) * pixel_size;
	reflected_uv.x += shift * y_zoom * SCREEN_PIXEL_SIZE.x;

	COLOR = texture(SCREEN_TEXTURE, reflected_uv) + CAST_COLOR;

	// transparent pixels show the ground tiles behind the water
	// adding bob cancels the water's movement, so the bank stays still
	vec2 p = puv * water_size + vec2(0.0, bob);
	float dist = shore_distance(p);
	float y = puv.y * water_size.y;
	if (dist < 0.0 || y < top) {
		COLOR.a = 0.0;
	} else if (shore_distance(p + vec2(pixel_size, 0.0)) < 0.0
			|| shore_distance(p - vec2(pixel_size, 0.0)) < 0.0
			|| shore_distance(p + vec2(0.0, pixel_size)) < 0.0) {
		COLOR = shore_color;
	} else if (surface_color.a > 0.0 && y - pixel_size < max(top, max(top_left, top_right))) {
		// also fills the sides of steep waves, so the line has no gaps
		COLOR = surface_color;
	} else if (dist / shore_fade < dither(floor(p / pixel_size))) {
		COLOR = deep_color;
	}
}
