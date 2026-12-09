// The whole scene is ray traced in this one full-screen shader.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D water : filter_linear, repeat_disable;
uniform sampler2D caus : filter_linear, repeat_disable;
uniform vec3 eye;
uniform vec3 fw;
uniform vec3 rt;
uniform vec3 up;
uniform vec3 L;
uniform vec3 ball;
uniform vec2 off;
uniform vec2 tanF;
uniform float depth;
uniform float tint;
uniform float rad;
uniform float time;
uniform int view;

const float RIM = 0.16;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + 1.0), f.x), f.y);
}

vec3 sky(vec3 d) {
	float y = max(d.y, 0.0);
	vec3 c = mix(vec3(0.72, 0.83, 0.9), vec3(0.16, 0.37, 0.68), pow(y, 0.55));
	vec2 p = d.xz / (y + 0.25) * 2.0 + time * 0.015;
	float cl = noise(p) * 0.55 + noise(p * 2.3) * 0.3 + noise(p * 5.1) * 0.15;
	c = mix(c, vec3(0.97), smoothstep(0.52, 0.8, cl) * 0.8);
	float s = max(dot(d, L), 0.0);
	return c + vec3(1.0, 0.9, 0.7) * (pow(s, 900.0) * 14.0 + pow(s, 60.0) * 0.35);
}

float sphere(vec3 ro, vec3 rd) {
	vec3 q = ro - ball;
	float b = dot(q, rd);
	float h = b * b - dot(q, q) + rad * rad;
	if (h < 0.0) {
		return 1e9;
	}
	float t = -b - sqrt(h);
	return t > 0.0 ? t : 1e9;
}

vec3 tile(vec2 p) {
	vec2 g = p * 8.0;
	vec2 id = floor(g);
	vec2 f = abs(fract(g) - 0.5);
	float grout = smoothstep(0.455, 0.49, max(f.x, f.y));
	vec3 c = mix(vec3(0.50, 0.74, 0.76), vec3(0.64, 0.84, 0.82), hash(id));
	if (hash(id + 17.0) > 0.9) {
		c = vec3(0.22, 0.50, 0.60);
	}
	return mix(c, vec3(0.86, 0.88, 0.84), grout);
}

// Sunlight reaching a point under (or above) the water.
float light_at(vec3 p, vec3 n) {
	bool wet = p.y < texture(water, p.xz * 0.5 + 0.5).r;
	vec3 l = wet ? -refract(-L, vec3(0.0, 1.0, 0.0), 0.75) : L;
	float top_y = wet ? 0.0 : RIM;
	vec3 hit = p + l * ((top_y - p.y) / l.y);
	if (wet) {
		hit += L * (RIM / L.y);
	}
	float lit = smoothstep(-0.015, 0.015, 1.0 - max(abs(hit.x), abs(hit.z)));
	vec3 q = ball - p;
	float along = dot(q, l);
	if (along > 0.0) {
		lit *= mix(0.3, 1.0, smoothstep(rad * 0.7, rad * 1.25 + along * 0.08, length(q - l * along)));
	}
	float k = 1.0;
	if (wet) {
		vec2 fp = p.xz - l.xz * ((p.y + depth) / l.y);
		k = texture(caus, fp * 0.25 + 0.5).r;
	}
	return max(dot(n, l), 0.0) * lit * k;
}

vec3 pool_shade(vec3 p) {
	vec3 n;
	vec2 t;
	if (p.y <= -depth + 0.002) {
		n = vec3(0.0, 1.0, 0.0);
		t = p.xz;
	} else if (abs(p.x) > abs(p.z)) {
		n = vec3(-sign(p.x), 0.0, 0.0);
		t = p.zy;
	} else {
		n = vec3(0.0, 0.0, -sign(p.z));
		t = p.xy;
	}
	float edge = n.y > 0.5
			? min(1.0 - abs(p.x), 1.0 - abs(p.z))
			: max(1.0 - abs(p.x), 1.0 - abs(p.z)) + p.y + depth;
	float ao = mix(0.62, 1.0, smoothstep(0.0, 0.3, edge));
	ao *= mix(0.55, 1.0, smoothstep(rad * 0.6, rad * 2.2, length(p - ball)));
	return tile(t) * (0.38 * ao + 0.74 * light_at(p, n));
}

vec3 ball_shade(vec3 p) {
	vec3 n = normalize(p - ball);
	float seg = floor((atan(n.z, n.x) / 6.2831853 + 0.5) * 8.0);
	vec3 c = mod(seg, 2.0) < 1.0 ? vec3(0.95, 0.36, 0.22) : vec3(0.96, 0.93, 0.85);
	float d = light_at(p + n * 0.002, n);
	return c * (0.28 + 0.16 * n.y + 0.75 * min(d, 1.8))
			+ pow(max(dot(reflect(-L, n), normalize(eye - p)), 0.0), 50.0) * 0.35;
}

// A ray that starts inside the pool volume.
vec3 trace(vec3 ro, vec3 rd, out float dist) {
	vec3 d = rd;
	if (d.x == 0.0) { d.x = 1e-6; }
	if (d.y == 0.0) { d.y = 1e-6; }
	if (d.z == 0.0) { d.z = 1e-6; }
	vec3 tm = (vec3(d.x > 0.0 ? 1.0 : -1.0, d.y > 0.0 ? RIM : -depth, d.z > 0.0 ? 1.0 : -1.0) - ro) / d;
	float tb = max(0.0, min(tm.x, min(tm.y, tm.z)));
	float ts = sphere(ro, rd);
	if (ts < tb) {
		dist = ts;
		return ball_shade(ro + rd * ts);
	}
	dist = tb;
	if (d.y > 0.0 && tm.y <= min(tm.x, tm.z)) {
		return sky(rd);
	}
	return pool_shade(ro + rd * tb);
}

vec3 deck(vec3 p) {
	float m = max(abs(p.x), abs(p.z));
	vec2 g = p.xz * 3.5;
	vec2 f = abs(fract(g) - 0.5);
	vec3 c = vec3(0.66, 0.60, 0.50) * (0.88 + 0.16 * hash(floor(g)) + 0.1 * noise(p.xz * 60.0));
	c *= 1.0 - 0.3 * smoothstep(0.465, 0.495, max(f.x, f.y));
	if (m < 1.09) {
		c = vec3(0.86, 0.84, 0.78) * (0.94 + 0.08 * noise(p.xz * 45.0)) * (0.85 + 0.15 * smoothstep(1.0, 1.025, m));
	}
	float s = 1.0;
	vec3 q = ball - p;
	float al = dot(q, L);
	if (al > 0.0) {
		s = mix(0.5, 1.0, smoothstep(rad * 0.8, rad * 1.3, length(q - L * al)));
	}
	c *= 0.45 + 0.7 * max(L.y, 0.0) * s;
	return mix(c, vec3(0.03, 0.09, 0.11), smoothstep(1.7, 4.5, length(p.xz)));
}

void fragment() {
	vec2 uv = vec2(UV.x, 1.0 - UV.y); // y up
	vec2 nd = uv * 2.0 - 1.0 - off;
	vec3 rd = normalize(fw + rt * nd.x * tanF.x + up * nd.y * tanF.y);
	vec3 col = vec3(0.03, 0.09, 0.11);

	if (view > 0) {
		// Debug views: the simulation textures seen from above.
		float a = tanF.x / tanF.y;
		vec2 p = (uv * 2.0 - 1.0) * vec2(max(a, 1.0), max(1.0 / a, 1.0)) / 0.85;
		if (max(abs(p.x), abs(p.y)) > 1.0) {
			col = vec3(0.03, 0.08, 0.1);
		} else {
			p.y = -p.y;
			vec4 w = texture(water, p * 0.5 + 0.5);
			if (view == 1) {
				col = vec3(0.5 + w.b * 1.6, 0.9, 0.5 + w.a * 1.6);
			} else if (view == 2) {
				col = vec3(0.5 + w.r * 14.0);
			} else {
				col = vec3(texture(caus, p * 0.25 + 0.5).r * 0.4);
			}
		}
	} else {
		float ts = sphere(eye, rd);
		float dist;
		float tr = rd.y < -1e-4 ? (RIM - eye.y) / rd.y : -1.0;
		vec3 pr = eye + rd * tr;
		if (tr >= 0.0) {
			if (max(abs(pr.x), abs(pr.z)) > 1.0) {
				col = ts < tr ? ball_shade(eye + rd * ts) : deck(pr);
			} else {
				// March to the wavy surface.
				float tw = -eye.y / rd.y;
				for (int i = 0; i < 5; i++) {
					vec3 s = eye + rd * tw;
					tw = (texture(water, clamp(s.xz * 0.5 + 0.5, 0.0, 1.0)).r - eye.y) / rd.y;
				}
				vec3 p = eye + rd * tw;
				if (ts < tw && ts < 1e8) {
					col = ball_shade(eye + rd * ts);
				} else if (max(abs(p.x), abs(p.z)) > 1.0) {
					col = trace(pr, rd, dist);
				} else {
					vec4 w = texture(water, p.xz * 0.5 + 0.5);
					vec3 n = vec3(w.b, sqrt(max(0.0, 1.0 - dot(w.ba, w.ba))), w.a);
					vec3 rl = reflect(rd, n);
					rl.y = abs(rl.y);
					vec3 rr = refract(rd, n, 0.75);
					float F = 0.02 + 0.98 * pow(1.0 - max(dot(-rd, n), 0.0), 5.0);
					vec3 below = trace(p, rr, dist);
					vec3 absorb = exp(-vec3(0.55, 0.14, 0.09) * tint * dist);
					below = below * absorb + vec3(0.01, 0.16, 0.2) * (1.0 - absorb.g) * 1.2;
					float d2;
					vec3 above = trace(p, rl, d2);
					col = mix(below, above, F) + vec3(1.0, 0.92, 0.75) * pow(max(dot(rl, L), 0.0), 700.0) * 5.0;
				}
			}
		}
		col = col * (1.0 + col / 6.0) / (1.0 + col * 0.35) * 1.12;
		col += (hash(FRAGCOORD.xy) - 0.5) / 255.0;
	}
	COLOR = vec4(col, 1.0);
}
