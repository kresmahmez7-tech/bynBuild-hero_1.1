shader_type canvas_item;

uniform float danger = 0.0;
uniform float hurt = 0.0;

void fragment() {
	vec2 uv = UV - 0.5;
	float d = dot(uv, uv) * 2.0;
	float pulse = 0.5 + 0.5 * sin(TIME * (4.0 + danger * 5.0));
	float edge = smoothstep(0.22, 0.95, d);
	float grain = fract(sin(dot(floor(FRAGCOORD.xy * 0.5) + floor(TIME * 24.0), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = vec3(0.22, 0.0, 0.0) * max(danger * (0.5 + pulse * 0.5), hurt);
	col += vec3(grain) * 0.09;
	float a = edge * (0.6 + 0.3 * max(danger, hurt)) + grain * 0.025;
	COLOR = vec4(col, clamp(a, 0.0, 0.92));
}
