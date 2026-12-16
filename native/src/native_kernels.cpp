#include "native_kernels.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <algorithm>
#include <cmath>
#include <limits>

using namespace godot;

// Set by native/SConstruct from blackday_commit=<full sha>; empty in an unstamped build.
#ifndef BLACKDAY_BUILD_COMMIT
#define BLACKDAY_BUILD_COMMIT ""
#endif

namespace blackday {

namespace {
// One marker in the file: "blackday-build-commit:" followed by the SHA (or nothing) and NUL.
constexpr char BUILD_MARK[] = "blackday-build-commit:" BLACKDAY_BUILD_COMMIT;
constexpr size_t BUILD_PREFIX = sizeof("blackday-build-commit:") - 1;
} // namespace

String NativeKernels::build_commit() const {
	return String(BUILD_MARK + BUILD_PREFIX);
}

void NativeKernels::_bind_methods() {
	ClassDB::bind_method(D_METHOD("separation_pushes", "positions", "radii", "heights", "ids",
								 "flags", "max_body_radius", "overlap_tolerance", "max_pushes"),
			&NativeKernels::separation_pushes);
	ClassDB::bind_method(D_METHOD("version"), &NativeKernels::version);
	ClassDB::bind_method(D_METHOD("build_commit"), &NativeKernels::build_commit);
	ClassDB::bind_method(D_METHOD("set_execution", "mode"), &NativeKernels::set_execution);
	ClassDB::bind_method(D_METHOD("worker_count"), &NativeKernels::worker_count);
}

void NativeKernels::set_execution(int64_t mode) {
	execution_ = mode >= 0 && mode <= 2 ? mode : 0;
}

PackedVector2Array NativeKernels::separation_pushes(const PackedVector2Array &positions,
		const PackedFloat64Array &radii, const PackedFloat64Array &heights,
		const PackedInt64Array &ids, const PackedByteArray &flags, double max_body_radius,
		double overlap_tolerance, int64_t max_pushes) {
	used_two_ = false;
	const int64_t count = positions.size();
	PackedVector2Array result;
	ERR_FAIL_COND_V_MSG(radii.size() != count || heights.size() != count ||
					ids.size() != count || flags.size() != count,
			result, "separation_pushes: arrays of different lengths");
	ERR_FAIL_COND_V_MSG(count > std::numeric_limits<int32_t>::max(), result,
			"separation_pushes: too many bodies for the grid indices");
	ERR_FAIL_COND_V(max_pushes < 0, result);
	ERR_FAIL_COND_V_MSG(!separation::valid_length(max_body_radius) || max_body_radius < 0.0 ||
					!separation::valid_length(overlap_tolerance),
			result, "separation_pushes: invalid search lengths");
	ERR_FAIL_COND_V_MSG(result.resize(count) != 0, PackedVector2Array(),
			"separation_pushes: could not allocate the result");
	Vector2 *out = result.ptrw();
	const Vector2 *pos = positions.ptr();
	const double *radius = radii.ptr();
	const double *height = heights.ptr();
	const int64_t *id = ids.ptr();
	const uint8_t *flag = flags.ptr();

	auto dispatch = [&](const auto &solve, std::vector<int32_t> &touching,
			const std::vector<int32_t> &cell_start, size_t cells) {
		// Low-population and dispersed fights do not justify waking a second worker.
		// This mode is opt-in until end-to-end device measurements justify it.
		bool parallel = execution_ == 1 && count >= 2;
		if (execution_ == 2 && count >= 512 && std::thread::hardware_concurrency() > 2) {
			int64_t rough_work = 0;
			for (size_t c = 0; c < cells && rough_work < 14000; ++c) {
				const int64_t n = cell_start[c + 1] - cell_start[c];
				rough_work += n * n;
			}
			parallel = rough_work >= 14000;
		}
		if (parallel) {
			const int64_t split = count / 2;
			auto second = [&] { solve(split, count, worker_touching_); };
			if (worker_.submit(second)) {
				used_two_ = true;
				solve(0, split, touching);
				worker_.wait();
				return;
			}
		}
		solve(0, count, touching);
	};
	const bool ok = scratch_.find(count, [pos](int64_t i) { return pos[i]; },
			[radius](int64_t i) { return radius[i]; }, [height](int64_t i) { return height[i]; },
			[id](int64_t i) { return id[i]; }, [flag](int64_t i) { return flag[i]; },
			max_body_radius, overlap_tolerance, max_pushes, out, dispatch);
	ERR_FAIL_COND_V_MSG(!ok, PackedVector2Array(), "separation_pushes: invalid body geometry or grid");
	return result;
}

} // namespace blackday
