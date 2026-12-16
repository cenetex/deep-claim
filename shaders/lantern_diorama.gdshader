shader_type canvas_item;

// Unified subterranean diorama shader: warm lantern glow, painted paper grain,
// deep-cavern vignette, and subtle pillar-stress tremor (disabled under reduced_motion).

uniform vec2 lantern_pos = vec2(0.5, 0.35);
uniform float lantern_radius : hint_range(0.15, 0.9) = 0.48;
uniform float stress : hint_range(0.0, 1.0) = 0.0;
uniform float reduced_motion : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;
	float motion_scale = 1.0 - reduced_motion;
	float t = TIME * motion_scale;

	// Subtle roof tremor when support pillars run low
	float quake = stress * stress * 0.004 * motion_scale;
	uv.x += sin(t * 28.0 + uv.y * 12.0) * quake;

	vec4 base = texture(TEXTURE, uv) * COLOR;

	// Warm lantern pool around active delve
	float d = distance(uv, lantern_pos);
	float flicker = 1.0 + sin(t * 4.7) * 0.025 * motion_scale;
	float glow = smoothstep(lantern_radius * flicker, 0.0, d);
	vec3 warm_tint = vec3(0.95, 0.78, 0.45);
	base.rgb += warm_tint * glow * 0.14;

	// Painted paper grain (deterministic brushwork feel)
	float grain = (hash21(floor(uv * vec2(260.0, 180.0))) - 0.5) * 0.045;
	base.rgb += grain;

	// Soft subterranean vignette
	float vig = smoothstep(0.92, 0.32, distance(uv, vec2(0.5, 0.5)));
	base.rgb *= mix(0.68, 1.0, vig);

	// Crimson stress rim when pillars <= 3
	float rim = smoothstep(0.45, 0.85, distance(uv, vec2(0.5, 0.5)));
	base.rgb = mix(base.rgb, vec3(0.55, 0.21, 0.24), rim * stress * 0.32);

	COLOR = base;
}
