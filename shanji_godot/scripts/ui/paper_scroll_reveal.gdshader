shader_type canvas_item;

// 「墨卷入画」：用一张真正的横向手卷（木轴 + 绫边 + 青绿山水）做开合遮罩。
// 起手卷面在外、两轴从屏幕两侧向点击处合拢，把旧页面卷进去；
// 停顿一瞬后两轴分别向左、向右把卷面卷出去，中间露出下方新页面。
uniform sampler2D scroll_art : source_color, filter_linear, repeat_disable;
uniform sampler2D snapshot : source_color, filter_linear, repeat_disable;
uniform float left_edge : hint_range(0.0, 1.0) = 0.0;
uniform float right_edge : hint_range(0.0, 1.0) = 1.0;
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform float show_snapshot : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 uv = UV;
	vec4 col = vec4(0.0);
	if (uv.x < left_edge || uv.x > right_edge) {
		// 卷面区域：左半页从原图右端取图并镜像，让右侧木轴贴着内缘；右半页从原图左端取图。
		if (uv.x < left_edge) {
			float s = clamp(left_edge - uv.x, 0.0, 1.0);
			col = texture(scroll_art, vec2(1.0 - s, uv.y));
			float curl = smoothstep(0.0, 0.028, s) * (1.0 - smoothstep(0.028, 0.060, s));
			col.rgb *= 1.0 - 0.22 * curl;
		} else {
			float s = clamp(uv.x - right_edge, 0.0, 1.0);
			col = texture(scroll_art, vec2(s, uv.y));
			float curl = smoothstep(0.0, 0.028, s) * (1.0 - smoothstep(0.028, 0.060, s));
			col.rgb *= 1.0 - 0.22 * curl;
		}
	} else if (show_snapshot > 0.5) {
		// 「卷进去」阶段：两轴之间仍是扣下来的旧页面快照。
		col = texture(snapshot, uv);
	}
	// 其余情况输出透明，露出下方已经准备好的新页面。
	COLOR = vec4(col.rgb, col.a * fade);
}
