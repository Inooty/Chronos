shader_type canvas_item;

// Two cylinders, one inside the other. The solid tiles sit on the outer one (radius) and
// the background wall on the inner one (wall_radius). The gap between them is the pop out.

uniform sampler2D level_tex : filter_nearest;   // solid tiles, flat
uniform sampler2D wall_tex : filter_nearest;    // background tiles, flat
uniform float center = 0.0;
uniform float edge_shadow : hint_range(0.0, 1.0) = 0.8;
uniform vec4 shadow_color : source_color = vec4(0.1686, 0.1569, 0.2314, 1.0); // #2b283b
uniform float pop_out : hint_range(0.0, 24.0, 1.0) = 8.0;     // how far tiles stick out, in game pixels
uniform float drop_shadow : hint_range(0.0, 8.0, 1.0) = 3.0;  // shadow height under the tiles
uniform vec4 outline_color : source_color = vec4(1.0, 1.0, 0.886, 1.0); // #ffffe2
uniform float outline_width : hint_range(0.0, 8.0, 1.0) = 1.0;   // in game pixels, 0 = no outline

// Set by cylinder.gd
uniform vec2 face_size = vec2(122.0, 160.0);
uniform float radius = 61.1;

const int SIDE_STEPS = 12;   // samples used to draw the side of a tile

// 4x4 dither pattern: how dark it must be before each pixel in the block turns dark
const float BAYER[16] = {
    0.0, 8.0, 2.0, 10.0,
    12.0, 4.0, 14.0, 6.0,
    3.0, 11.0, 1.0, 9.0,
    15.0, 7.0, 13.0, 5.0
};

// Which column of the flat picture shows up px pixels from the middle of a cylinder with radius r
float column(float px, float r) {
    return fract(center + asin(clamp(px / r, -1.0, 1.0)) / TAU); // loops around
}

// Is this pixel dark? Darker near the edge of a cylinder with radius r
bool in_shadow(float px, float r, ivec2 cell) {
    float x = min(abs(px) / r, 1.0);
    float dark = (1.0 - sqrt(1.0 - x * x)) * edge_shadow;
    return dark > (BAYER[cell.y * 4 + cell.x] + 0.5) / 16.0;
}

void fragment() {
    vec2 pixel = floor(UV * face_size);
    float px = pixel.x + 0.5 - face_size.x / 2.0;   // pixels from the middle
    float y = (pixel.y + 0.5) / face_size.y;
    ivec2 cell = ivec2(pixel) % 4;

    float wall_radius = radius - pop_out;   // the wall sits deeper than the tiles

    vec4 c = vec4(0.0);
    vec4 front = textureLod(level_tex, vec2(column(px, radius), y), 0.0);
    if (abs(px) < radius && front.a > 0.5) {
        // Front of a solid tile
        c = in_shadow(px, radius, cell) ? shadow_color : front;
    } else {
        // Background wall
        if (abs(px) < wall_radius) {
            c = textureLod(wall_tex, vec2(column(px, wall_radius), y), 0.0);
            float above = y - drop_shadow / face_size.y;
            bool under_tile = above > 0.0 && textureLod(level_tex, vec2(column(px, wall_radius), above), 0.0).a > 0.5;
            if (c.a > 0.5 && (under_tile || in_shadow(px, wall_radius, cell))) {
                c.rgb = shadow_color.rgb;
            }
            // Outline on the left, right and top edge. Tiles still draw over it.
            if (abs(px) > wall_radius - outline_width || pixel.y < outline_width) {
                c = outline_color;
            }
        }
        // Side of a solid tile: go inward step by step and see if the tile is in the way
        for (int i = 1; i <= SIDE_STEPS; i++) {
            float r = mix(radius, wall_radius, float(i) / float(SIDE_STEPS));
            if (abs(px) < r && textureLod(level_tex, vec2(column(px, r), y), 0.0).a > 0.5) {
                c = shadow_color;
                break;
            }
        }
    }
    COLOR = c;
}
