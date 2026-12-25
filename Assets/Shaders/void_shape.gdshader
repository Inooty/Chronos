shader_type canvas_item;

// Paints a void shape in one flat color. void.gdshader reads that color as the outline color.
uniform vec4 outline_color : source_color = vec4(1.0, 0.98, 0.88, 1.0);

void fragment() {
	COLOR = vec4(outline_color.rgb, COLOR.a);
}
