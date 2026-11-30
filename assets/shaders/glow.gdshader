// Soft light in one palette colour, added to what is underneath (where
// light piles up it burns towards white). Brightest in the middle and gone
// at the radius; the falloff is stepped into a few levels with ordered
// dithering between them, so it stays crisp pixels. Draw any rect that
// covers it; coordinates are the canvas item's local pixels.
shader_type canvas_item;
render_mode unshaded, blend_add;

uniform vec4 color : source_color;
uniform float radius = 10.0;
uniform float intensity = 1.0;
// Ellipse: radius along y is multiplied by this (1 = circle), after rotating.
uniform float flatten = 1.0;
uniform float rotation = 0.0;
uniform float levels = 6.0;

const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

varying vec2 local;

float bayer(vec2 pixel) {
	int x = int(mod(pixel.x, 4.0));
	int y = int(mod(pixel.y, 4.0));
	return (BAYER[y * 4 + x] + 0.5) / 16.0;
}

void vertex() {
	local = VERTEX;
}

void fragment() {
	float c = cos(-rotation);
	float s = sin(-rotation);
	vec2 q = vec2(local.x * c - local.y * s, local.x * s + local.y * c);
	q.y /= max(flatten, 0.001);
	float r = length(q) / max(radius, 0.001);
	if (r >= 1.0) {
		discard;
	}
	float light = intensity * (1.0 - r) * (1.0 - r);
	float stepped = floor(light * levels + bayer(FRAGCOORD.xy)) / levels;
	if (stepped <= 0.0) {
		discard;
	}
	COLOR = vec4(color.rgb, stepped);
}
