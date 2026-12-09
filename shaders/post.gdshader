shader_type canvas_item;
// ポスト: 洞窟の暗闇(光源だけが照らす) + 色収差 + ビネット + 微かなコントラスト
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float ca = 0.0;
uniform float vig = 0.5;
uniform vec4 flash : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform float ambient = 0.4;
uniform float aspect = 1.7778;
uniform vec4 L_pos[24];   // xy: 画面UV, z: 半径(画面の高さ単位)
uniform vec4 L_col[24];   // rgb: 色, a: 強さ

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - vec2(0.5);
	float r = length(d);
	vec2 off = d * (ca + r * r * 0.012);
	vec3 c;
	c.r = texture(screen_tex, uv + off).r;
	c.g = texture(screen_tex, uv).g;
	c.b = texture(screen_tex, uv - off).b;
	vec3 lit = vec3(ambient);
	for (int i = 0; i < 24; i++) {
		float rad = L_pos[i].z;
		float k = L_col[i].a;
		if (k <= 0.0) { continue; }
		float dd = length((uv - L_pos[i].xy) * vec2(aspect, 1.0)) / rad;
		float f = clamp(1.0 - dd, 0.0, 1.0);
		f = f * f * (3.0 - 2.0 * f);
		lit += L_col[i].rgb * k * f;
	}
	c *= min(lit, vec3(1.25));
	c *= 1.0 - smoothstep(0.38, 0.98, r) * vig;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 1.12);
	c = mix(c, flash.rgb, flash.a);
	COLOR = vec4(c, 1.0);
}
