#[vertex]
#version 450
// Refract a grid of light rays onto the floor plane.
// Brightness = patch area before refraction / area after.
layout(set = 0, binding = 0) uniform sampler2D water;

layout(push_constant, std430) uniform Params {
	vec4 light; // xyz = direction to the sun, w = water depth
	ivec4 grid; // x = grid resolution
} pc;

layout(location = 0) out vec3 flat_hit;
layout(location = 1) out vec3 wave_hit;

vec3 floor_hit(vec3 p, vec3 d) {
	return p + d * ((-pc.light.w - p.y) / d.y);
}

void main() {
	const ivec2 corner[6] = ivec2[](ivec2(0, 0), ivec2(1, 0), ivec2(0, 1), ivec2(0, 1), ivec2(1, 0), ivec2(1, 1));
	int n_cells = pc.grid.x;
	int q = gl_VertexIndex / 6;
	vec2 g = vec2(ivec2(q % n_cells, q / n_cells) + corner[gl_VertexIndex % 6]) / float(n_cells);
	vec4 w = textureLod(water, g, 0.0);
	vec2 xz = g * 2.0 - 1.0;
	vec3 n = vec3(w.b, sqrt(max(0.0, 1.0 - dot(w.ba, w.ba))), w.a);
	vec3 L = pc.light.xyz;
	flat_hit = floor_hit(vec3(xz.x, 0, xz.y), refract(-L, vec3(0, 1, 0), 0.75));
	wave_hit = floor_hit(vec3(xz.x, w.r, xz.y), refract(-L, n, 0.75));
	gl_Position = vec4(wave_hit.xz * 0.5, 0, 1);
}

#[fragment]
#version 450
layout(location = 0) in vec3 flat_hit;
layout(location = 1) in vec3 wave_hit;
layout(location = 0) out vec4 o;

void main() {
	float before = length(cross(dFdx(flat_hit), dFdy(flat_hit)));
	float after = length(cross(dFdx(wave_hit), dFdy(wave_hit)));
	o = vec4(min(before / max(after, 1e-9), 8.0), 0, 0, 1);
}
