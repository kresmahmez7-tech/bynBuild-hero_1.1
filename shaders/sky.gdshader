shader_type sky;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

void sky() {
	float h = clamp(EYEDIR.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.055, 0.075, 0.11), vec3(0.008, 0.012, 0.028), pow(h, 0.45));
	vec3 moon_dir = normalize(vec3(-0.25, 0.42, -0.87));
	float d = dot(EYEDIR, moon_dir);
	col += vec3(0.16, 0.2, 0.3) * pow(max(d, 0.0), 40.0);
	float disc = smoothstep(0.99935, 0.99955, d);
	float spots = hash(floor(EYEDIR * 160.0));
	col = mix(col, vec3(0.85, 0.87, 0.92) * (0.82 + spots * 0.18), disc);
	vec3 cell = floor(EYEDIR * 230.0);
	col += vec3(step(0.9972, hash(cell))) * 0.45 * h;
	COLOR = col;
}
