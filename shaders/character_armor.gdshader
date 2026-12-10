shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_prepass_alpha;

uniform sampler2D sprite_texture : source_color, filter_nearest;

void fragment() {
	vec4 source = texture(sprite_texture, UV);
	if (source.a < 0.02) {
		discard;
	}
	float shade = dot(source.rgb, vec3(0.299, 0.587, 0.114));
	float v = clamp(UV.y, 0.0, 1.0);
	vec3 hood = vec3(0.075, 0.105, 0.19);
	vec3 armor = vec3(0.74, 0.72, 0.64);
	vec3 leather = vec3(0.31, 0.19, 0.105);
	vec3 cloak = vec3(0.11, 0.15, 0.27);
	vec3 metal = vec3(0.58, 0.68, 0.78);
	vec3 color = mix(hood, armor, smoothstep(0.22, 0.31, v));
	color = mix(color, cloak, smoothstep(0.68, 0.78, v));
	color = mix(color, metal, smoothstep(0.94, 0.985, shade) * 0.48);
	color *= mix(0.48, 1.08, smoothstep(0.12, 0.95, shade));

	// A fine chestplate diamond and narrow belt make the old silhouette read
	// as an outfitted wanderer, while staying subtle at gameplay scale.
	float diamond_distance = abs(UV.x - 0.5) + abs(v - 0.51) * 0.78;
	float crest = 1.0 - smoothstep(0.018, 0.032, diamond_distance);
	float belt_band = (1.0 - smoothstep(0.006, 0.014, abs(v - 0.7))) * step(0.28, UV.x) * (1.0 - step(0.72, UV.x));
	vec3 brass = vec3(0.56, 0.34, 0.14);
	color = mix(color, brass, max(crest * 0.8, belt_band * 0.7));

	// Low-amplitude woven grain gives the cloth a material response without
	// adding shimmer or noise to the alpha edge.
	float weave = sin(UV.x * 210.0) * sin(v * 170.0) * 0.025;
	color = clamp(color + weave, vec3(0.0), vec3(1.0));
	ALBEDO = color;
	ALPHA = source.a;
}
