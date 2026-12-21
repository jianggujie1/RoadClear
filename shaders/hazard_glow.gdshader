shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform vec4 glow_color : source_color = vec4(1.0, 0.72, 0.12, 0.9);
uniform vec4 secondary_color : source_color = vec4(1.0, 0.42, 0.05, 0.22);
uniform float scroll_speed : hint_range(-4.0, 4.0) = 0.85;
uniform float pulse_speed : hint_range(0.0, 10.0) = 3.2;
uniform float stripe_density : hint_range(1.0, 30.0) = 6.0;
uniform float stripe_duty : hint_range(0.1, 0.9) = 0.44;
uniform float border_width : hint_range(0.01, 0.25) = 0.09;
uniform float edge_fade : hint_range(0.0, 0.4) = 0.06;
uniform float fresnel_power : hint_range(0.5, 6.0) = 1.4;
uniform float intensity : hint_range(0.0, 4.0) = 1.35;
uniform float fill_alpha : hint_range(0.0, 1.0) = 0.24;
uniform bool chevron_mode = true;

void fragment() {
	vec2 uv = UV;
	float edge_x = min(uv.x, 1.0 - uv.x);
	float edge_y = min(uv.y, 1.0 - uv.y);
	float min_edge = min(edge_x, edge_y);

	// Crisp glowing outer perimeter border
	float border = 1.0 - smoothstep(border_width * 0.65, border_width, min_edge);

	// Animated diagonal stripes or symmetrical forward chevrons
	float pattern_coord = 0.0;
	if (chevron_mode) {
		pattern_coord = (uv.y - abs(uv.x - 0.5) * 0.85) * stripe_density - TIME * scroll_speed;
	} else {
		pattern_coord = (uv.x + uv.y) * stripe_density - TIME * scroll_speed;
	}
	float phase = fract(pattern_coord);
	float stripe = smoothstep(0.0, 0.08, phase) * (1.0 - smoothstep(stripe_duty, stripe_duty + 0.08, phase));

	// Smooth heartbeat pulse
	float pulse = 0.72 + 0.28 * sin(TIME * pulse_speed);

	// Soft grazing-angle lift for holographic feel
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(1.0 - clamp(ndv, 0.0, 1.0), fresnel_power);

	float outer_soft = smoothstep(0.0, max(edge_fade, 0.001), min_edge);
	float inner_mask = stripe * 0.62 + fill_alpha + fresnel * 0.28;
	float alpha = clamp(max(border * 0.95, inner_mask * outer_soft) * pulse, 0.0, 1.0);

	vec3 col = mix(secondary_color.rgb, glow_color.rgb, clamp(max(border, stripe * 0.9 + fresnel * 0.35), 0.0, 1.0));
	ALBEDO = col * intensity;
	ALPHA = alpha * glow_color.a;
}
