#pragma once

// Evaluate four independent distances, without changing the operation order of Vector2.
// No approximation and no fused multiply-add. The caller still ranks exact body gaps.
#if defined(__aarch64__) || defined(__ARM_NEON)
#include <arm_neon.h>
#elif defined(__SSE2__) || defined(_M_X64)
#include <emmintrin.h>
#endif

namespace blackday {
inline bool target_simd_available() {
#if defined(__aarch64__) || defined(__ARM_NEON) || defined(__SSE2__) || defined(_M_X64)
	return true;
#else
	return false;
#endif
}

inline void target_distances4(float x, float y, const float *xs, const float *ys, float *out) {
#if defined(__aarch64__) || defined(__ARM_NEON)
	const auto dx = vsubq_f32(vdupq_n_f32(x), vld1q_f32(xs));
	const auto dy = vsubq_f32(vdupq_n_f32(y), vld1q_f32(ys));
	vst1q_f32(out, vaddq_f32(vmulq_f32(dx, dx), vmulq_f32(dy, dy)));
#elif defined(__SSE2__) || defined(_M_X64)
	const auto dx = _mm_sub_ps(_mm_set1_ps(x), _mm_loadu_ps(xs));
	const auto dy = _mm_sub_ps(_mm_set1_ps(y), _mm_loadu_ps(ys));
	_mm_storeu_ps(out, _mm_add_ps(_mm_mul_ps(dx, dx), _mm_mul_ps(dy, dy)));
#else
	for (int i = 0; i < 4; ++i) {
		const float dx = x - xs[i];
		const float dy = y - ys[i];
		out[i] = dx * dx + dy * dy;
	}
#endif
}
} // namespace blackday
