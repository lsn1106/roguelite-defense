// One enemy per MultiMesh instance. The quad spans EXTENT enemy radii in each direction around the center.
// INSTANCE_CUSTOM: r = hp ratio, g = status flags (1 slowed, 2 poisoned, 4 elite), b = heal charge 0..1.
shader_type canvas_item;

const float EXTENT = 2.1;
const vec3 SLOW = vec3(0.35, 0.6, 1.0);
const vec3 POISON = vec3(0.75, 0.4, 0.95);
const vec3 HEAL = vec3(0.4, 1.0, 0.6);
const vec3 HP = vec3(0.9, 0.3, 0.3);
const vec3 HP_BACK = vec3(0.2, 0.2, 0.2);
const vec3 ELITE = vec3(1.0, 0.82, 0.25);

varying vec4 tint;
varying vec4 custom;

void vertex() {
	tint = COLOR;
	custom = INSTANCE_CUSTOM;
}

// Coverage (0..1) of the band between radii lo and hi, antialiased over aa.
float band(float d, float lo, float hi, float aa) {
	return smoothstep(lo - aa, lo, d) * (1.0 - smoothstep(hi, hi + aa, d));
}

// Clockwise fraction around the circle, starting at the top.
float turn(vec2 p) {
	float a = atan(p.x, -p.y);
	return (a < 0.0 ? a + TAU : a) / TAU;
}

vec4 over(vec4 dst, vec3 color, float alpha) {
	return vec4(mix(dst.rgb, color, alpha), max(dst.a, alpha));
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0 * EXTENT;
	float d = length(p);
	float aa = max(fwidth(d), 0.001);
	int flags = int(custom.g + 0.5);
	vec4 c = vec4(0.0);
	if ((flags & 4) != 0) {
		c = over(c, ELITE, 0.25 * (1.0 - smoothstep(2.0 - aa, 2.0, d)));
		c = over(c, ELITE, band(d, 1.25, 1.45, aa));
	}
	if (custom.r < 0.999) {
		float filled = step(turn(p), custom.r);
		c = over(c, mix(HP_BACK, HP, filled), band(d, 1.6, 1.85, aa));
	}
	if (custom.b > 0.0) {
		c = over(c, HEAL, band(d, 1.2, 1.4, aa) * step(turn(p), custom.b));
	}
	if ((flags & 1) != 0) {
		c = over(c, SLOW, band(d, 1.0, 1.18, aa));
	}
	c = over(c, tint.rgb, 1.0 - smoothstep(1.0 - aa, 1.0, d));
	if ((flags & 2) != 0) {
		c = over(c, POISON, 1.0 - smoothstep(0.4 - aa, 0.4, d));
	}
	COLOR = c;
}
