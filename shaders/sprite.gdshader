shader_type canvas_item;
// キャラ用: 暗い素材を明るく持ち上げ、背景から浮かせる細い縁取りを付ける
uniform float bright = 1.6;
uniform vec4 rim : source_color = vec4(0.75, 0.85, 1.0, 0.55);

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 px = TEXTURE_PIXEL_SIZE;
	float a = max(max(texture(TEXTURE, UV + vec2(px.x, 0.0)).a, texture(TEXTURE, UV - vec2(px.x, 0.0)).a),
		max(texture(TEXTURE, UV + vec2(0.0, px.y)).a, texture(TEXTURE, UV - vec2(0.0, px.y)).a));
	// 暗部ほど強く持ち上げる(明るい部分は飽和させない)
	float l = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	vec3 col = c.rgb * (1.0 + (bright - 1.0) * (1.0 - clamp(l * 1.2, 0.0, 1.0)));
	col += vec3(0.06, 0.07, 0.09) * c.a;
	if (c.a < 0.1 && a > 0.1) {
		COLOR = vec4(rim.rgb, rim.a);
	} else {
		COLOR = vec4(col, c.a);
	}
}
