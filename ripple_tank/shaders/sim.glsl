#[compute]
#version 450
// Height-field water. r = height, g = velocity, ba = normal.xz
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D src;
layout(set = 0, binding = 1, rgba16f) uniform restrict writeonly image2D dst;

// DROP: a = (x, z, radius, strength)
// BALL: a = (old position, radius), b = (new position, 0)
// STEP: a = (damping)
layout(push_constant, std430) uniform Params {
	vec4 a;
	vec4 b;
	ivec4 mode;
} pc;

const int DROP = 0;
const int BALL = 1;
const int STEP = 2;
const int NORMALS = 3;

// How much of the water column at uv the ball displaces.
float displaced(vec2 uv, vec3 c, float r) {
	vec2 q = uv * 2.0 - 1.0 - c.xz;
	float d2 = r * r - dot(q, q);
	if (d2 <= 0.0) return 0.0;
	float h = sqrt(d2);
	return max(0.0, min(0.0, c.y + h) - (c.y - h));
}

float height(vec2 uv) {
	return textureLod(src, uv, 0.0).r;
}

void main() {
	ivec2 size = imageSize(dst);
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(id, size))) return;
	vec2 e = 1.0 / vec2(size);
	vec2 uv = (vec2(id) + 0.5) * e;
	vec4 o = textureLod(src, uv, 0.0);

	if (pc.mode.x == DROP) {
		float d = max(0.0, 1.0 - length(uv * 2.0 - 1.0 - pc.a.xy) / pc.a.z);
		o.r += (0.5 - 0.5 * cos(d * 3.14159265)) * pc.a.w;
	} else if (pc.mode.x == BALL) {
		o.r += (displaced(uv, pc.a.xyz, pc.a.w) - displaced(uv, pc.b.xyz, pc.a.w)) * 0.11;
	} else if (pc.mode.x == STEP) {
		float avg = 0.25 * (height(uv - vec2(e.x, 0)) + height(uv + vec2(e.x, 0))
				+ height(uv - vec2(0, e.y)) + height(uv + vec2(0, e.y)));
		o.g += (avg - o.r) * 1.9;
		o.g *= pc.a.x;
		o.r += o.g;
		o.r *= 0.9995;
	} else if (pc.mode.x == NORMALS) {
		float dx = height(uv + vec2(e.x, 0)) - height(uv - vec2(e.x, 0));
		float dz = height(uv + vec2(0, e.y)) - height(uv - vec2(0, e.y));
		o.ba = normalize(vec3(-dx, 4.0 * e.x, -dz)).xz;
	}
	imageStore(dst, id, o);
}
