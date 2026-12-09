shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform sampler2D surface_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform float elapsed = 0.0;
uniform float distortion = 0.006;
uniform float energy = 0.16;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float radius = length(p);
	float angle = atan(p.y, p.x);
	float ripple = sin(angle * 4.0 - radius * 17.0 + elapsed * 1.35);
	vec2 tangent = vec2(-p.y, p.x);
	vec2 uv = clamp(UV + tangent * ripple * distortion, vec2(0.002), vec2(0.998));
	vec4 texel = texture(surface_texture, uv);
	float pulse = 0.78 + 0.22 * sin(elapsed * 2.2 + radius * 7.0);
	ALBEDO = texel.rgb * COLOR.rgb;
	EMISSION = texel.rgb * COLOR.rgb * energy * pulse;
	ALPHA = texel.a * COLOR.a;
}
