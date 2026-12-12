shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_prepass_alpha;

uniform sampler2D sprite_texture : source_color, filter_nearest;
uniform float sharpness : hint_range(0.0, 1.0) = 0.0;
uniform float legacy_mark : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 source = texture(sprite_texture, UV);
	if (source.a < 0.02) {
		discard;
	}
	float shade = dot(source.rgb, vec3(0.299, 0.587, 0.114));
	float v = clamp(UV.y, 0.0, 1.0);
	float x = clamp(UV.x, 0.0, 1.0);
	vec3 hood = vec3(0.045, 0.065, 0.12);
	vec3 armor = vec3(0.46, 0.42, 0.33);
	vec3 leather = vec3(0.20, 0.105, 0.055);
	vec3 cloak = vec3(0.055, 0.09, 0.18);
	vec3 steel = vec3(0.48, 0.58, 0.7);
	vec3 brass = vec3(0.56, 0.34, 0.14);

	// Distinct hood, layered breastplate, and cloak panels replace the blank
	// white read while keeping the original animation silhouettes untouched.
	vec3 color = mix(hood, armor, smoothstep(0.20, 0.31, v));
	color = mix(color, cloak, smoothstep(0.66, 0.75, v));
	color = mix(color, steel, smoothstep(0.94, 0.985, shade) * 0.5);
	color *= mix(0.56, 1.0, smoothstep(0.1, 0.95, shade));

	float torso = smoothstep(0.27, 0.34, v) * (1.0 - smoothstep(0.62, 0.69, v));
	float strap_a = 1.0 - smoothstep(0.012, 0.027, abs(v - (0.61 - (x - 0.39) * 0.58)));
	float strap_b = 1.0 - smoothstep(0.012, 0.027, abs(v - (0.35 + (x - 0.39) * 0.58)));
	float strap_window = step(0.36, x) * (1.0 - step(0.88, x));
	color = mix(color, leather, max(strap_a, strap_b) * strap_window * torso * 0.92);

	// Broad shoulder plates, edge piping and a chest sigil give the sprite
	// recognizable costume pieces at the game's small on-screen scale.
	float shoulder_l = 1.0 - smoothstep(0.075, 0.13, distance(UV, vec2(0.43, 0.34)));
	float shoulder_r = 1.0 - smoothstep(0.075, 0.13, distance(UV, vec2(0.81, 0.34)));
	color = mix(color, vec3(0.66, 0.59, 0.43), max(shoulder_l, shoulder_r) * 0.86);
	float diamond_distance = abs(x - 0.62) + abs(v - 0.5) * 0.78;
	float crest = 1.0 - smoothstep(0.025, 0.045, diamond_distance);
	float belt = (1.0 - smoothstep(0.008, 0.019, abs(v - 0.68))) * step(0.38, x) * (1.0 - step(0.86, x));
	color = mix(color, brass, max(crest * torso * 0.95, belt * 0.88));
	// First-win cosmetic unlock: a small worn star on the left breastplate.
	float legacy_distance = abs(x - 0.49) + abs(v - 0.51) * 0.8;
	float legacy_star = (1.0 - smoothstep(0.018, 0.034, legacy_distance)) * torso * legacy_mark;
	color = mix(color, vec3(0.62, 0.52, 0.34), legacy_star * 0.9);

	// A tiny warm eye glint and cloak piping keep the dark hood readable.
	float eye = 1.0 - smoothstep(0.012, 0.025, distance(UV, vec2(0.62, 0.18)));
	float hem = (1.0 - smoothstep(0.008, 0.02, min(abs(x - 0.4), abs(x - 0.84)))) * smoothstep(0.72, 0.78, v);
	color = mix(color, vec3(1.0, 0.58, 0.2), eye * 0.92);
	color = mix(color, brass, hem * 0.62);
	float blade_area = step(0.08, x) * (1.0 - step(0.43, x)) * step(0.08, v) * (1.0 - step(0.68, v));
	float blade_tone = smoothstep(0.24, 0.46, shade) * (1.0 - smoothstep(0.82, 0.94, shade));
	color = mix(color, vec3(0.34, 0.7, 0.96), blade_area * blade_tone * sharpness * 0.72);

	// A restrained warm inner rim separates the player from dark stalls and
	// scenery. It stays inside the source alpha, so frame layouts and collision
	// are unaffected and no outline geometry can disturb sprite sorting.
	vec2 texel = 1.0 / vec2(textureSize(sprite_texture, 0));
	float neighbor_alpha = min(
		min(texture(sprite_texture, UV + vec2(texel.x, 0.0)).a,
			texture(sprite_texture, UV - vec2(texel.x, 0.0)).a),
		min(texture(sprite_texture, UV + vec2(0.0, texel.y)).a,
			texture(sprite_texture, UV - vec2(0.0, texel.y)).a));
	float silhouette_edge = 1.0 - smoothstep(0.02, 0.88, neighbor_alpha);
	color = mix(color, vec3(0.48, 0.39, 0.27), silhouette_edge * 0.22);
	// Low-amplitude woven grain; avoids shimmer on the alpha edge.
	float weave = sin(x * 210.0) * sin(v * 170.0) * 0.018;
	color = clamp(color + weave, vec3(0.0), vec3(1.0));
	ALBEDO = color;
	ALPHA = source.a;
}
