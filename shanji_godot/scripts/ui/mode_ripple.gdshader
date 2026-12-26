shader_type canvas_item;
render_mode unshaded, blend_mix;

// 模式切换涟漪：上方一层是旧界面快照，以点击点为圆心向外扩散圆形遮罩，
// 遮罩内部露出下方已经切好的新界面；波前带金/青色光环与轻微折射。
uniform sampler2D snapshot : source_color, filter_linear, repeat_disable;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec2 center = vec2(0.5, 0.5);
uniform float aspect = 1.7777778;
uniform float ring_strength : hint_range(0.0, 2.0) = 1.0;
uniform vec4 gold : source_color = vec4(0.94, 0.75, 0.25, 1.0);
uniform vec4 jade : source_color = vec4(0.56, 0.83, 0.91, 1.0);

void fragment() {
	vec2 uv = UV;
	vec2 p = uv - center;
	p.x *= aspect;
	float dist = length(p);
	vec2 corner = vec2(max(center.x, 1.0 - center.x) * aspect, max(center.y, 1.0 - center.y));
	float max_r = length(corner);
	float front = progress * (max_r + 0.24);
	float edge = dist - front;

	float soft = 0.065;
	float old_mask = smoothstep(-soft, soft, edge);

	vec2 dir = p / max(dist, 0.0001);
	float ring = exp(-pow(edge / 0.10, 2.0));
	float wobble = sin(dist * 48.0 - TIME * 7.0) * 0.018 * ring;
	vec2 offset = vec2(dir.x / aspect, dir.y) * wobble;
	offset.y += sin(uv.x * 26.0 + TIME * 5.0) * 0.003 * ring;
	vec3 old_col = texture(snapshot, clamp(uv + offset, vec2(0.0), vec2(1.0))).rgb;
	old_col *= mix(1.0, 0.70, progress);
	old_col = mix(old_col, old_col * vec3(0.82, 0.94, 1.06), progress * 0.5);

	// 波前主环 + 内侧两道细环
	float band1 = exp(-pow(edge / 0.018, 2.0));
	float band2 = exp(-pow((edge + 0.085) / 0.014, 2.0));
	float band3 = exp(-pow((edge + 0.175) / 0.012, 2.0));
	float glow_alpha = clamp((band1 * 0.95 + band2 * 0.50 + band3 * 0.28) * ring_strength, 0.0, 1.0);
	vec3 glow_col = (gold.rgb * band1 + jade.rgb * (band2 + band3 * 0.65))
			/ max(band1 + band2 + band3, 0.001);

	// 波前内侧的淡青色水光，让新界面随波纹浮现
	float inner_wash = smoothstep(-0.30, 0.0, edge) * (1.0 - smoothstep(-0.01, 0.02, edge));
	glow_alpha = max(glow_alpha, inner_wash * 0.20 * ring_strength);
	vec3 wash_col = mix(glow_col, jade.rgb, 0.35 * inner_wash);

	float alpha = clamp(max(old_mask, glow_alpha), 0.0, 1.0);
	vec3 col = mix(wash_col, old_col + glow_col * (band1 * 0.45), old_mask);
	COLOR = vec4(col, alpha);
}
