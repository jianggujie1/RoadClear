shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.055, 0.060, 0.072, 1.0);
uniform vec4 wet_tint : source_color = vec4(0.022, 0.026, 0.035, 1.0);
uniform vec4 grime_color : source_color = vec4(0.085, 0.078, 0.065, 1.0);
uniform vec4 lane_line_color : source_color = vec4(0.84, 0.84, 0.78, 1.0);

uniform float wetness : hint_range(0.0, 1.0) = 0.74;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.52;
uniform float puddle_scale : hint_range(0.05, 4.0) = 0.30;
uniform float roughness_dry : hint_range(0.1, 1.0) = 0.78;
uniform float roughness_wet : hint_range(0.02, 0.5) = 0.12;
uniform float specular_level : hint_range(0.0, 1.0) = 0.52;
uniform float uv_scale : hint_range(0.1, 8.0) = 1.0;
uniform float grain_strength : hint_range(0.0, 0.25) = 0.042;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.12;
uniform float skid_strength : hint_range(0.0, 1.0) = 0.45;
uniform float edge_grime : hint_range(0.0, 1.0) = 0.45;
uniform float rain_ripple_strength : hint_range(0.0, 1.0) = 0.18;
uniform float lane_overlay_strength : hint_range(0.0, 1.0) = 0.0;
uniform float road_width : hint_range(4.0, 24.0) = 12.0;
uniform float safe_lane_x = -2.95;
uniform float danger_lane_x = 0.25;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	// C2-continuous quintic interpolation eliminates grid-edge specular seams
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);

	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));

	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec2 rot2(vec2 p) {
	return vec2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y);
}

float fbm2(vec2 p) {
	float v = value_noise(p) * 0.66;
	v += value_noise(rot2(p * 2.03) + vec2(13.7, 7.3)) * 0.34;
	return v;
}

float aggregate_height(vec2 p) {
	// Smooth rotated octaves prevent square cell artifacts in bright headlight pools
	float coarse = value_noise(p * 2.2) * 0.62;
	float mid = value_noise(rot2(p * 5.6) + vec2(5.1, 11.3)) * 0.38;
	return coarse + mid;
}

float rain_ripple(vec2 p, float t) {
	vec2 cell = floor(p);
	vec2 local = fract(p) - 0.5;
	float rnd = hash21(cell);
	vec2 offset = vec2(rnd - 0.5, fract(rnd * 17.3) - 0.5) * 0.34;
	float d = length(local - offset);
	float phase = fract(t * 0.82 + rnd);
	float ring = sin((d - phase * 0.42) * 34.0);
	float mask = smoothstep(0.46, 0.08, d) * smoothstep(0.0, 0.12, phase) * (1.0 - phase);
	float band = smoothstep(0.14, 0.0, abs(d - phase * 0.40));
	return ring * mask * band;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wp = v_world_pos.xz * uv_scale;
	float top_mask = smoothstep(0.55, 0.85, v_world_normal.y);

	// Procedural asphalt aggregate grain (smooth rotated noise, zero square aliasing)
	float h0 = aggregate_height(wp);
	float grain_micro = value_noise(rot2(wp * 14.5) + vec2(2.7, 9.4)) - 0.5;
	float grain = (h0 - 0.5) * grain_strength + grain_micro * grain_strength * 0.45;

	// Large irregular puddle patches (stretched gently along road Z axis)
	vec2 puddle_uv = vec2(wp.x * puddle_scale * 1.15, wp.y * puddle_scale * 0.72);
	float p_noise = fbm2(puddle_uv);
	float p_detail = value_noise(wp * 1.35 + vec2(4.2, -3.1)) * 0.18;
	float puddle_raw = p_noise + p_detail - 0.55;
	float threshold = mix(0.32, -0.14, puddle_amount);
	float puddle_mask = smoothstep(threshold, threshold + 0.18, puddle_raw) * wetness * top_mask;

	// Twin tire-track damp wear bands aligned with TrafficSpawner safe/danger lanes
	float ax = v_world_pos.x;
	float half_axle = 0.72;
	float tr1 = exp(-pow((ax - (safe_lane_x - half_axle)) / 0.48, 2.0));
	float tr2 = exp(-pow((ax - (safe_lane_x + half_axle)) / 0.48, 2.0));
	float tr3 = exp(-pow((ax - (danger_lane_x - half_axle)) / 0.48, 2.0));
	float tr4 = exp(-pow((ax - (danger_lane_x + half_axle)) / 0.48, 2.0));
	float track_mask = clamp((tr1 + tr2 + tr3 + tr4) * 0.9, 0.0, 1.0) * top_mask;
	float track_var = mix(0.65, 1.0, value_noise(vec2(ax * 2.0, wp.y * 0.35)));
	float tracks = track_mask * track_var * skid_strength;

	// Shoulder grime accumulation near road edges
	float half_w = road_width * 0.5;
	float edge_dist = abs(ax) / max(half_w, 0.5);
	float grime_noise = value_noise(vec2(ax * 1.8, wp.y * 0.85));
	float grime = smoothstep(0.68, 1.02, edge_dist + (grime_noise - 0.5) * 0.22) * edge_grime * top_mask;

	// Base asphalt color darkened by moisture, tire polish, and edge grime
	vec3 col = base_color.rgb + vec3(grain * 0.85, grain * 0.88, grain * 0.94);
	col = mix(col, wet_tint.rgb, wetness * 0.32);
	col = mix(col, col * 0.62, tracks * 0.65);
	col = mix(col, grime_color.rgb * (0.75 + 0.35 * grime_noise), grime * 0.68);
	// Puddles darken stone underneath while reflecting sky/lights
	col = mix(col, wet_tint.rgb * 0.68, puddle_mask * 0.82);

	// Optional procedural lane markings overlay (off by default when geometry markings exist)
	if (lane_overlay_strength > 0.001) {
		float edge_line = smoothstep(0.11, 0.06, abs(abs(ax) - (half_w - 0.65)));
		float dash_period = fract(v_world_pos.z * 0.2);
		float center_dash = smoothstep(0.10, 0.055, abs(ax)) * smoothstep(0.54, 0.48, dash_period);
		float paint_wear = mix(0.62, 1.0, value_noise(wp * 3.8));
		float lane_mask = max(edge_line, center_dash) * paint_wear * lane_overlay_strength * top_mask;
		col = mix(col, lane_line_color.rgb * (1.0 - puddle_mask * 0.25), lane_mask);
	}

	// Roughness: dry aggregate vs damp sheen vs tire polish vs glassy puddles
	float r_base = mix(roughness_dry, mix(0.30, 0.48, h0), wetness);
	r_base = mix(r_base, 0.24, tracks * 0.72);
	r_base = mix(r_base, roughness_dry + 0.10, grime * 0.55);
	float final_rough = mix(r_base, roughness_wet, puddle_mask);

	// Subtle silky finite-difference normal perturbation (flattened inside puddles!)
	float eps = 0.09;
	float hx = aggregate_height(wp + vec2(eps, 0.0));
	float hz = aggregate_height(wp + vec2(0.0, eps));
	vec2 grad = vec2(h0 - hx, h0 - hz) / eps;
	float bump_amp = normal_strength * (1.0 - puddle_mask * 0.95) * top_mask;
	vec2 n_offset = clamp(grad * bump_amp * 0.11, vec2(-0.18), vec2(0.18));

	// Lightweight rain ripples strictly inside puddles
	if (rain_ripple_strength > 0.001 && puddle_mask > 0.08) {
		float r_a = rain_ripple(wp * 0.85, TIME);
		float r_b = rain_ripple(rot2(wp * 1.25) + vec2(7.3, 3.9), TIME * 1.11 + 0.37);
		float rip = (r_a + r_b) * rain_ripple_strength * puddle_mask;
		n_offset += vec2(rip * 0.06, rip * 0.05);
	}

	vec3 t_vs = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	vec3 b_vs = normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
	NORMAL = normalize(NORMAL + t_vs * n_offset.x + b_vs * n_offset.y);

	ALBEDO = col;
	ROUGHNESS = clamp(final_rough, 0.02, 1.0);
	METALLIC = mix(0.04, 0.16, puddle_mask * wetness);
	SPECULAR = mix(specular_level * 0.55, min(specular_level + 0.28, 1.0), puddle_mask);
}
