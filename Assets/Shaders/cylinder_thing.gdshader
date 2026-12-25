shader_type canvas_item;
render_mode skip_vertex_transform;

// For objects on the cylinder tower. Bends them around it and dithers them near the edge,
// so they match the tiles in cylinder.gdshader. cylinder.gd puts this on them and sets everything.

uniform vec2 tower;            // global position of the tower
uniform float radius = 61.1;
uniform vec2 face_size = vec2(122.0, 160.0);
uniform float edge_shadow = 0.8;
uniform vec4 shadow_color : source_color = vec4(0.1686, 0.1569, 0.2314, 1.0); // #2b283b
uniform float drawn_x = 0.0;   // where the object is, from the middle of the tower
uniform float flat_x = 0.0;    // where it would be if the tower was unrolled

varying float flat_pos;
varying vec2 bent;

// Same pattern as in cylinder.gdshader
const float BAYER[16] = {
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
};

void vertex() {
	bent = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy - tower;
	flat_pos = bent.x - drawn_x + flat_x;
	bent.x = sin(clamp(flat_pos / radius, -PI / 2.0, PI / 2.0)) * radius;
	VERTEX = bent + tower;
}

void fragment() {
	if (abs(flat_pos) > radius * PI / 2.0) {
		discard;   // on the back
	}
	float x = min(abs(bent.x) / radius, 1.0);
	float dark = (1.0 - sqrt(1.0 - x * x)) * edge_shadow;
	ivec2 cell = ivec2(mod(floor(bent + vec2(face_size.x / 2.0, face_size.y)), 4.0));
	if (dark > (BAYER[cell.y * 4 + cell.x] + 0.5) / 16.0) {
		COLOR.rgb = shadow_color.rgb;
	}
}
