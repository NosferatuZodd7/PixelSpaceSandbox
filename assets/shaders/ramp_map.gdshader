// Recolours an original effect sheet along a ramp of palette colours by
// brightness (brightest takes the ramp's first, hottest colour), keeping the
// sheet's shapes and its soft edges.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D ramp : filter_nearest, repeat_disable;
uniform float ramp_size = 8.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float luma = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	float at = clamp(1.0 - sqrt(luma), 0.0, 0.999);
	COLOR = vec4(texture(ramp, vec2((floor(at * ramp_size) + 0.5) / ramp_size, 0.5)).rgb, c.a);
}
