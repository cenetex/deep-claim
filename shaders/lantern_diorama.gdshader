shader_type canvas_item;

// Unified subterranean diorama shader: warm lantern bloom, soft painted paper grain,
// gentle edge framing, and subtle roof-stress tremor (disabled under reduced_motion).

uniform vec2 lantern_pos = vec2(0.5, 0.42);
uniform float lantern_radius : hint_range(0.15, 0.9) = 0.56;
uniform float stress : hint_range(0.0, 1.0) = 0.0;
uniform float reduced_motion : hint_range(0.0, 1.0) = 0.0;
uniform vec3 seam_tint = vec3(0.95, 0.78, 0.45);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;
	float motion_scale = 1.0 - reduced_motion;
	float t = TIME * motion_scale;

	float quake = stress * stress * 0.0025 * motion_scale;
	uv.x += sin(t * 26.0 + uv.y * 12.0) * quake;

	vec4 base = texture(TEXTURE, uv) * COLOR;

	// Warm lantern pool around active delve
	float d = distance(uv, lantern_pos);
	float flicker = 1.0 + sin(t * 4.2) * 0.02 * motion_scale;
	float glow = smoothstep(lantern_radius * flicker, 0.0, d);
	vec3 warm_tint = mix(vec3(0.96, 0.80, 0.48), seam_tint, 0.30);
	base.rgb += warm_tint * glow * 0.11;

	// Subtle painted paper texture
	float grain = (hash21(floor(uv * vec2(260.0, 180.0))) - 0.5) * 0.018;
	base.rgb += grain;

	// Light storybook vignette (keeps subterranean artwork bright and legible)
	float vig = smoothstep(1.05, 0.40, distance(uv, vec2(0.5, 0.5)));
	base.rgb *= mix(0.84, 1.0, vig);

	// Crimson rim pulse only when support pillars run critically low
	float rim = smoothstep(0.52, 0.90, distance(uv, vec2(0.5, 0.5)));
	base.rgb = mix(base.rgb, vec3(0.58, 0.22, 0.25), rim * stress * 0.25);

	COLOR = base;
}
