shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;

uniform vec4 old_dark : source_color = vec4(0.1686, 0.1569, 0.2314, 1.0);
uniform vec4 old_light : source_color = vec4(1.0, 1.0, 0.8863, 1.0);

// The colors shown on screen
uniform vec4 new_dark : source_color = vec4(0.1686, 0.1569, 0.2314, 1.0);
uniform vec4 new_light : source_color = vec4(1.0, 1.0, 0.8863, 1.0);

void fragment() {
	vec3 pixel = texture(screen_texture, SCREEN_UV).rgb;
	vec3 range = old_light.rgb - old_dark.rgb;

	float amount = clamp(dot(pixel - old_dark.rgb, range) / dot(range, range), 0.0, 1.0);
	COLOR = vec4(mix(new_dark.rgb, new_light.rgb, amount), 1.0);
}
