shader_type canvas_item;

// how far the top moves, in the sprite's own pixels
uniform float strength = 4.0;
uniform float speed = 1.5;

void vertex() {
	// each tree starts at a different point in the swing, based on where it stands
	float offset = MODEL_MATRIX[3].x * 0.05;
	float wind = sin(TIME * speed + offset);
	// 1 at the leaves, 0 at the roots, so the base stays planted
	float weight = 1.0 - UV.y;
	VERTEX.x += wind * weight * strength;
}
