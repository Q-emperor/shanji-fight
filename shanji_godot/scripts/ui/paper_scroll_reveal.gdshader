shader_type canvas_item;

// 「墨卷入画」：用一张真正的横向手卷（木轴 + 绫边 + 青绿山水）做展开遮罩。
// 初始两轴合拢在点击处、卷面铺满全屏；随后木轴带着卷面向左右两翼卷走，中间露出下方新页面。
uniform sampler2D scroll_art : source_color, filter_linear, repeat_disable;
uniform sampler2D snapshot : source_color, filter_linear, repeat_disable;
uniform float left_edge : hint_range(0.0, 1.0) = 0.26;
uniform float right_edge : hint_range(0.0, 1.0) = 0.26;
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform float use_scroll_art : hint_range(0.0, 1.0) = 1.0;
uniform float dim : hint_range(0.0, 1.0) = 0.0;

const vec3 DIM_COLOR = vec3(0.016, 0.063, 0.102);

void fragment() {
	vec2 uv = UV;
	vec4 col = vec4(0.0);
	if (uv.x < left_edge || uv.x > right_edge) {
		if (use_scroll_art > 0.5) {
			if (uv.x < left_edge) {
				// 左半页：从原图右端取图并镜像，让右侧木轴贴着展开边向左走。
				float s = clamp(left_edge - uv.x, 0.0, 1.0);
				col = texture(scroll_art, vec2(1.0 - s, uv.y));
				// 靠近木轴的卷筒收束阴影，让纸面像绕在轴上。
				float curl = smoothstep(0.0, 0.028, s) * (1.0 - smoothstep(0.028, 0.060, s));
				col.rgb *= 1.0 - 0.22 * curl;
			} else {
				// 右半页：从原图左端取图，让左侧木轴贴着展开边向右走。
				float s = clamp(uv.x - right_edge, 0.0, 1.0);
				col = texture(scroll_art, vec2(s, uv.y));
				float curl = smoothstep(0.0, 0.028, s) * (1.0 - smoothstep(0.028, 0.060, s));
				col.rgb *= 1.0 - 0.22 * curl;
			}
		} else {
			// 没有卷面贴图时的旧快照回退。
			vec3 c = texture(snapshot, uv).rgb;
			c = mix(c, DIM_COLOR, 0.42 * dim);
			col = vec4(c, 1.0);
		}
	}
	COLOR = vec4(col.rgb, col.a * fade);
}
