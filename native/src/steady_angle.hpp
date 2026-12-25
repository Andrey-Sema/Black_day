#pragma once

#include <cmath>
#include <cstdint>

#include <godot_cpp/variant/vector2.hpp>

// Sines and angles that are the same on every system. The C library may round the last bit
// its own way (atan2f changed in glibc 2.41), and one bit decides whether a squad has finished
// wheeling: the same battle then went differently on two machines, and a battle saved on one
// did not open on the other. Only + - * / of doubles here: IEEE fixes those.
namespace blackday::steady {

// atan of fdlibm (Sun Microsystems, freely distributable).
inline double atan(double x) {
	constexpr double at[] = { 3.33333333333329318027e-01, -1.99999999998764832476e-01,
		1.42857142725034663711e-01, -1.11111104054623557880e-01, 9.09088713343650656196e-02,
		-7.69187620504482999495e-02, 6.66107313738753120669e-02, -5.83357013379057348645e-02,
		4.97687799461593236017e-02, -3.65315727442169155270e-02, 1.62858201153657823623e-02 };
	const double sign = std::signbit(x) ? -1.0 : 1.0;
	double t = std::fabs(x);
	double high = 0.0;
	double low = 0.0;
	if (t >= 2.4375) {
		t = -1.0 / t;
		high = 1.57079632679489655800e+00;
		low = 6.12323399573676603587e-17;
	} else if (t >= 1.1875) {
		t = (t - 1.5) / (1.0 + 1.5 * t);
		high = 9.82793723247329054082e-01;
		low = 1.39033110312309984516e-17;
	} else if (t >= 0.6875) {
		t = (t - 1.0) / (t + 1.0);
		high = 7.85398163397448278999e-01;
		low = 3.06161699786838301793e-17;
	} else if (t >= 0.4375) {
		t = (2.0 * t - 1.0) / (2.0 + t);
		high = 4.63647609000806093515e-01;
		low = 2.26987774529616870924e-17;
	}
	const double z = t * t;
	double sum = 0.0;
	for (int i = 10; i >= 0; --i) {
		sum = sum * z + at[i];
	}
	return sign * (high - ((t * (z * sum) - low) - t));
}

inline float atan2(float y, float x) {
	constexpr double pi = 3.14159265358979311600e+00;
	const double side = std::signbit(y) ? -1.0 : 1.0;
	if (y == 0.0f) {
		return std::signbit(x) ? float(side * pi) : y;
	}
	if (x == 0.0f) {
		return float(side * pi * 0.5);
	}
	const double angle = atan(std::fabs(double(y) / double(x)));
	return float(side * (x < 0.0f ? pi - angle : angle));
}

// sinf and cosf of the Arm Optimized Routines (MIT), which glibc uses as well: the same bits.
inline godot::Vector2 direction(float angle) {
	constexpr double half_pi = 0x1.921FB54442D18p0;
	double x = double(angle);
	if (!std::isfinite(x)) {
		return godot::Vector2(NAN, NAN);
	}
	if (!(std::fabs(x) < 120.0)) {
		x = std::fmod(x, 4.0 * half_pi);
	}
	const int32_t quarter = (int32_t(x * 0x1.45F306DC9C883p+23) + 0x800000) >> 24;
	x -= double(quarter) * half_pi;
	const double x2 = x * x;
	const double x4 = x2 * x2;
	const double s = (x + x * x2 * -0x1.555545995a603p-3) +
			x * x2 * x2 * (0x1.1107605230bc4p-7 + x2 * -0x1.994eb3774cf24p-13);
	const double c = ((1.0 + x2 * -0x1.ffffffd0c621cp-2) + x4 * 0x1.55553e1068f19p-5) +
			x4 * x2 * (-0x1.6c087e89a359dp-10 + x2 * 0x1.99343027bf8c3p-16);
	switch (quarter & 3) {
		case 0:
			return godot::Vector2(float(c), float(s));
		case 1:
			return godot::Vector2(float(-s), float(c));
		case 2:
			return godot::Vector2(float(-c), float(-s));
		default:
			return godot::Vector2(float(s), float(-c));
	}
}

inline godot::Vector2 rotated(godot::Vector2 v, float angle) {
	const godot::Vector2 by = direction(angle);
	return godot::Vector2(v.x * by.x - v.y * by.y, v.x * by.y + v.y * by.x);
}

inline float angle_to(godot::Vector2 from, godot::Vector2 to) {
	return atan2(from.cross(to), from.dot(to));
}

} // namespace blackday::steady
