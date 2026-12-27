shader_type canvas_item;

// 「墨卷入画」：旧画面快照只在卷轴展开带之外可见，带内露出下方新页面。
uniform sampler2D snapshot : source_color, filter_linear, repeat_disable;
uniform float left_edge : hint_range(0.0, 1.0) = 0.26;
uniform float right_edge : hint_range(0.0, 1.0) = 0.26;
uniform float dim : hint_range(0.0, 1.0) = 0.0;

const vec3 DIM_COLOR = vec3(0.016, 0.063, 0.102);

void fragment() {
	vec2 uv = UV;
	if (uv.x >= left_edge && uv.x <= right_edge) {
		COLOR = vec4(0.0);
	} else {
		vec3 c = texture(snapshot, uv).rgb;
		c = mix(c, DIM_COLOR, 0.42 * dim);
		COLOR = vec4(c, 1.0);
	}
}
