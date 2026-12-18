shader_type canvas_item;
render_mode unshaded, blend_mix;

// 全息 3D 卡面：把 2D 画布里的一个矩形按 yaw/pitch/roll 做透视反投影，
// 再叠上金框、彩虹箔、流动金沙与闪光。整套效果参考 holo-card-3d（MIT）。
uniform sampler2D u_art : source_color, filter_linear, repeat_disable;
uniform sampler2D u_frame : source_color, filter_linear, repeat_disable;
uniform float u_art_aspect = 0.6666667;
uniform float u_view_aspect = 1.0;
uniform float u_card_w = 0.60;
uniform float u_card_h = 0.80;
uniform float u_radius = 0.020;
uniform float u_dcam = 2.4;
uniform float u_yaw = 0.0;
uniform float u_pitch = 0.0;
uniform float u_roll = 0.0;
uniform float u_bob = 0.0;
uniform float u_time = 0.0;
uniform float u_holo = 1.0;
uniform float u_flash = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 hash32(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

vec3 spectral(float phase) {
	float p = phase * 2.0 * 3.14159265;
	return 0.5 + 0.5 * cos(p + vec3(0.0, 2.0944, 4.1888));
}

void fragment() {
	vec2 sp = vec2((UV.x - 0.5) * u_view_aspect, 0.5 - UV.y);
	vec3 O = vec3(0.0, 0.0, u_dcam);
	vec3 S = vec3(sp.x, sp.y, 0.0);
	vec3 dir = normalize(S - O);

	float cy = cos(u_yaw);
	float sy = sin(u_yaw);
	float cp = cos(u_pitch);
	float sp_ = sin(u_pitch);
	float cr = cos(u_roll);
	float sr = sin(u_roll);

	// R = Rz(roll) * Ry(yaw) * Rx(pitch)
	vec3 ux = vec3(cy * cr, cy * sr, -sy);
	vec3 uy = vec3(sp_ * sy * cr - cp * sr, sp_ * sy * sr + cp * cr, sp_ * cy);
	vec3 uz = vec3(cp * sy * cr + sp_ * sr, cp * sy * sr - sp_ * cr, cp * cy);

	vec3 T = vec3(0.0, -u_bob, 0.0);
	float denom = dot(dir, uz);
	if (abs(denom) < 1e-4) {
		COLOR = vec4(0.0);
	} else {
		float t = dot(T - O, uz) / denom;
		vec3 hit = O + t * dir;
		vec3 rel = hit - T;
		float lx = dot(rel, ux);
		float ly = dot(rel, uy);
		vec2 half_card = vec2(u_card_w * 0.5, u_card_h * 0.5);
		float sd = sd_round_box(vec2(lx, ly), half_card, u_radius);
		// 1.2px 左右软边（世界单位），避免倾斜时圆角锯齿。
		float edge_aa = 0.0028;
		float alpha = 1.0 - smoothstep(-edge_aa, edge_aa, sd);

		if (alpha > 0.001) {
			vec2 uv = vec2(lx / u_card_w + 0.5, 0.5 - ly / u_card_h);
			float card_aspect = u_card_w / u_card_h;

			// 立绘按 cover 方式裁进 3:4 卡面，不变形也不露底色。
			vec2 auv = uv;
			if (u_art_aspect < card_aspect) {
				float s = u_art_aspect / card_aspect;
				auv.y = 0.5 + (uv.y - 0.5) * s;
			} else {
				float s = card_aspect / u_art_aspect;
				auv.x = 0.5 + (uv.x - 0.5) * s;
			}
			auv = clamp(auv, vec2(0.002), vec2(0.998));
			vec4 art = texture(u_art, auv);
			vec4 frame = texture(u_frame, uv);

			vec3 base = art.rgb * 0.94;
			base = mix(base, frame.rgb, frame.a);

			vec3 N = uz;
			vec3 V = normalize(O - hit);
			vec3 L = normalize(vec3(-0.35, 0.55, 0.80));
			vec3 H = normalize(L + V);
			float diff = max(dot(N, L), 0.0);
			float spec = pow(max(dot(N, H), 0.0), 46.0);
			float fres = pow(1.0 - max(dot(N, V), 0.0), 2.0);

			float tilt_shift = u_yaw * 1.15 + u_pitch * 0.90;
			float frame_mask = smoothstep(0.03, 0.30, frame.a);

			// 彩虹箔：随倾斜与时间移动的宽泛色带。
			vec3 sheen_col = spectral(uv.x * 1.25 + uv.y * 0.85 + tilt_shift * 0.42 + u_time * 0.035);
			float band_phase = (uv.x * 0.85 + uv.y * 1.05) * 3.4 - tilt_shift * 1.7 + u_time * 0.11;
			float band = pow(0.5 + 0.5 * cos(band_phase * 6.2831), 6.0);

			// 金框上的棱镜小格：各自闪不同彩虹色。
			vec2 fg = uv * vec2(11.0, 15.0);
			vec2 fid = floor(fg);
			vec2 ff = fract(fg);
			float tile = smoothstep(0.0, 0.10, ff.x) * smoothstep(0.0, 0.10, 1.0 - ff.x)
					* smoothstep(0.0, 0.10, ff.y) * smoothstep(0.0, 0.10, 1.0 - ff.y);
			float th = hash12(fid + 4.7);
			float tw = pow(0.5 + 0.5 * cos(th * 6.2831 + u_yaw * 0.85 + u_pitch * 0.55 + u_time * 0.22), 2.4);
			vec3 foil = spectral(th * 2.05 + tilt_shift * 0.85 + u_time * 0.02) * (tile * (0.10 + 0.50 * tw));
			foil += vec3(0.95, 0.98, 1.0) * (1.0 - tile) * 0.07;

			// 流沙金屑：22x30 小格里随机点亮 + 闪烁，卡面倾斜时随卡移动。
			vec2 sg = uv * vec2(22.0, 30.0);
			vec2 sid = floor(sg);
			vec2 sf = fract(sg);
			vec3 sh = hash32(sid + 9.1);
			vec2 cpos = vec2(0.18 + 0.64 * sh.x, 0.18 + 0.64 * sh.y);
			float dstar = length(sf - cpos);
			float twk = 0.5 + 0.5 * sin(u_time * (0.9 + 2.4 * sh.z) + sh.y * 25.0);
			float sparkle = smoothstep(0.085, 0.0, dstar) * pow(twk, 5.0) * step(0.52, sh.z);
			// 一点点十字星芒
			vec2 dsd = abs(sf - cpos);
			float cross_star = smoothstep(0.075, 0.0, dsd.x) * smoothstep(0.022, 0.0, dsd.y)
					+ smoothstep(0.075, 0.0, dsd.y) * smoothstep(0.022, 0.0, dsd.x);
			sparkle += cross_star * pow(twk, 6.0) * step(0.62, sh.z) * 0.65;

			vec3 col = base;
			col *= (0.90 + 0.22 * diff);
			col += sheen_col * (0.10 + 0.26 * band) * (0.32 + 0.68 * frame_mask) * u_holo;
			col += foil * frame_mask * u_holo;
			col += sheen_col * fres * 0.30 * u_holo;
			col += vec3(1.0, 0.95, 0.82) * spec * 0.30;
			col += vec3(1.0, 0.86, 0.52) * sparkle * (0.42 + 0.72 * frame_mask) * u_holo;
			col += vec3(1.0, 0.98, 0.92) * band * (1.0 - frame_mask) * 0.08 * u_holo;

			// 圆角边缘的一圈金色高光，转动时随视角变亮。
			float rim = smoothstep(-0.014, -0.001, sd);
			col += vec3(1.0, 0.86, 0.55) * rim * (0.18 + 0.42 * spec + 0.18 * band);
			// 换人时整张卡闪一下暖金。
			col += vec3(1.0, 0.86, 0.55) * u_flash * (0.22 + 0.5 * frame_mask);

			COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), alpha);
		} else {
			COLOR = vec4(0.0);
		}
	}
}
