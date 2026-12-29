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

varying vec2 water_size;

void vertex() {
	water_size = vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy)) / TEXTURE_PIXEL_SIZE;
	VERTEX.y += sin(TIME) * 0.01;
}

void fragment() {
	vec2 grid = water_size / pixel_size;
	vec2 puv = (floor(UV * grid) + 0.5) / grid;
	vec2 snapped_screen = SCREEN_UV + (puv - UV) * water_size * y_zoom * SCREEN_PIXEL_SIZE;

	float noise = texture(fast_noise, puv * water_size / ripple_size + speed * TIME).r - 0.5;

	// a point this deep under the surface mirrors the point equally far above it,
	// so the sample moves up by twice the depth
	float depth = puv.y * water_size.y;
	vec2 reflected_uv = vec2(snapped_screen.x, snapped_screen.y - 2.0 * depth * y_zoom * SCREEN_PIXEL_SIZE.y);

	// sideways only, in whole water pixels
	float shift = floor(noise * 2.0 * wave_strength / pixel_size + 0.5) * pixel_size;
	reflected_uv.x += shift * y_zoom * SCREEN_PIXEL_SIZE.x;

	COLOR = texture(SCREEN_TEXTURE, reflected_uv) + CAST_COLOR;
}
