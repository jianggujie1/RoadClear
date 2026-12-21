shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// Expects an open-ended cone/cylinder mesh (cap_top = false, cap_bottom = false)
// where UV.y = 0 at the light apex and UV.y = 1 at the far end (toggle flip_axial if inverted).
uniform vec4 beam_color : source_color = vec4(1.0, 0.62, 0.12, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.20;
uniform float energy : hint_range(0.0, 6.0) = 1.45;
uniform float axial_fade_power : hint_range(0.5, 6.0) = 1.9;
uniform float top_fade : hint_range(0.0, 0.5) = 0.08;
uniform float edge_softness : hint_range(0.5, 6.0) = 2.2;
uniform float flicker_amount : hint_range(0.0, 0.5) = 0.0;
uniform float flicker_speed : hint_range(0.0, 20.0) = 7.5;
uniform float mist_strength : hint_range(0.0, 0.6) = 0.14;
uniform bool flip_axial = false;

void fragment() {
	float v = flip_axial ? (1.0 - clamp(UV.y, 0.0, 1.0)) : clamp(UV.y, 0.0, 1.0);

	// Soft top entry (prevents hard seam at lamp housing) and exponential tail fade
	float entry = smoothstep(0.0, max(top_fade, 0.001), v);
	float tail = pow(1.0 - v, axial_fade_power);
	float axial = entry * tail;

	// Soft silhouette falloff (fake volumetric edge feathering, works from inside or outside)
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(clamp(ndv, 0.0, 1.0), edge_softness);

	// Subtle drifting atmospheric haze bands
	float mist = 1.0;
	if (mist_strength > 0.001) {
		float w1 = sin(UV.x * TAU * 3.0 + TIME * 0.45 + v * 5.0);
		float w2 = sin(v * 11.0 - TIME * 0.9);
		mist = 1.0 + (w1 * 0.55 + w2 * 0.45) * mist_strength;
	}

	float flicker = 1.0 - flicker_amount * (0.5 + 0.5 * sin(TIME * flicker_speed));
	float alpha = clamp(axial * edge * opacity * mist * flicker, 0.0, 1.0);

	ALBEDO = beam_color.rgb * energy;
	ALPHA = alpha;
}
