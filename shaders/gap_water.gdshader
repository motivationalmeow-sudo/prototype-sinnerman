shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled;

void fragment() {
	float phase = TIME * 1.7;
	float ripple_a = sin(UV.x * 54.0 + UV.y * 9.0 + phase);
	float ripple_b = sin(UV.x * 31.0 - UV.y * 17.0 - phase * 1.3);
	float shimmer = (ripple_a + ripple_b) * 0.5;
	float edge_dist = min(UV.x, 1.0 - UV.x);
	float edge = 1.0 - smoothstep(0.0, 0.075, edge_dist);
	vec3 deep = vec3(0.012, 0.075, 0.095);
	vec3 current = vec3(0.035, 0.22, 0.25);
	vec3 color = mix(deep, current, 0.34 + shimmer * 0.13);
	color = mix(color, vec3(0.16, 0.62, 0.66), edge * 0.8);
	ALBEDO = color;
	EMISSION = color * (0.16 + edge * 0.55 + max(shimmer, 0.0) * 0.06);
	ALPHA = 0.92;
}
