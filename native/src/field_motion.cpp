// Experimental complete open-field settlement phase (see docs/performance/).
#include "native_kernels.h"

#include <algorithm>
#include <cmath>
#include <limits>

using namespace godot;

namespace blackday {

namespace {

// Additional flag for the field batch. Separation ignores this bit.
constexpr uint8_t kEngaged = 16;
constexpr int64_t kVectorStride = 3;
constexpr int64_t kCounterStride = 2;
constexpr double kMaxGeometry = static_cast<double>(int64_t{1} << 40);

bool valid_scalar(double value) {
	return std::abs(value) <= kMaxGeometry;
}

bool valid_vector(const Vector2 &value) {
	return valid_scalar(value.x) && valid_scalar(value.y);
}

bool check_small_integer(double value, int64_t low, int64_t &out) {
	if (!(value >= static_cast<double>(low) && value <= 65535.0)) {
		return false;
	}
	out = static_cast<int64_t>(value);
	return value == static_cast<double>(out);
}

} // namespace

Array NativeKernels::field_motion(const PackedVector2Array &positions,
		const PackedFloat64Array &radii, const PackedFloat64Array &heights,
		const PackedInt64Array &ids, const PackedByteArray &flags,
		const PackedVector2Array &previous_positions, const PackedFloat64Array &speeds,
		const PackedInt64Array &counters, const Rect2 &bounds, const PackedFloat64Array &rules,
		double max_body_radius, int64_t epoch) {
	const int64_t count = positions.size();
	if (count > std::numeric_limits<int32_t>::max() / kVectorStride ||
			radii.size() != count || heights.size() != count || ids.size() != count ||
			flags.size() != count || previous_positions.size() != count || speeds.size() != count ||
			counters.size() != kCounterStride * count || rules.size() != 8 ||
			epoch <= field_epoch_ || epoch - field_epoch_ != 1) {
		return {};
	}

	// Contract: overlap tolerance, max pushes, smoothing ticks, tick rate, standing share,
	// running share, decay step, counter cap. These are sent by the script reference.
	const double *param = rules.ptr();
	const Vector2 lo = bounds.position;
	const Vector2 hi = bounds.get_end();
	int64_t max_pushes = 0;
	int64_t push_ticks = 0;
	int64_t tick_rate = 0;
	int64_t decay = 0;
	int64_t cap = 0;
	if (!valid_vector(lo) || !valid_vector(hi) || lo.x > hi.x || lo.y > hi.y ||
			!valid_scalar(param[0]) || param[0] < 0.0 ||
			!check_small_integer(param[1], 0, max_pushes) ||
			!check_small_integer(param[2], 1, push_ticks) ||
			!check_small_integer(param[3], 1, tick_rate) ||
			!(param[4] >= 0.0 && param[4] <= param[5] && param[5] <= 1.0) ||
			!check_small_integer(param[6], 0, decay) ||
			!check_small_integer(param[7], 1, cap) ||
			!valid_scalar(max_body_radius) || max_body_radius < 0.0) {
		return {};
	}

	Array result;
	if (result.resize(3) != 0 || field_vectors_.resize(kVectorStride * count) != 0 ||
			field_counters_.resize(kCounterStride * count) != 0) {
		return {};
	}
	const PackedVector2Array raw_pushes =
			separation_pushes(positions, radii, heights, ids, flags, max_body_radius, param[0],
					max_pushes);
	if (raw_pushes.size() != count) {
		return {};
	}

	const Vector2 *pos = positions.ptr();
	const Vector2 *prev = previous_positions.ptr();
	const Vector2 *raw = raw_pushes.ptr();
	const int64_t *id = ids.ptr();
	const uint8_t *flag = flags.ptr();
	const double *speed = speeds.ptr();
	const int64_t *in_counters = counters.ptr();
	// Validate before writing reusable generation storage; a rejection does not affect
	// either the latest or the preceding acknowledged history.
	for (int64_t i = 0; i < count; ++i) {
		const int64_t counter = kCounterStride * i;
		const int64_t old_run = in_counters[counter];
		const int64_t old_still = in_counters[counter + 1];
		if (id[i] < 1 || (i > 0 && id[i - 1] >= id[i]) || !valid_vector(pos[i]) ||
				!valid_vector(prev[i]) || !valid_scalar(speed[i]) || speed[i] < 0.0 ||
				old_run < 0 || old_run > cap || old_still < 0 || old_still > cap) {
			return {};
		}
	}
	Vector2 *out = field_vectors_.ptrw();
	int64_t *out_counters = field_counters_.ptrw();
	size_t from = 0;
	field_scratch_.resize(static_cast<size_t>(count));
	for (int64_t i = 0; i < count; ++i) {
		const int64_t counter = kCounterStride * i;
		const int64_t old_run = in_counters[counter];
		const int64_t old_still = in_counters[counter + 1];

		// Identical creation-order scan: surviving ids already match a sorted stable row.
		// Newly hired fighters start from zero history. Dead/despawned rows are skipped.
		while (from < field_history_.size() && field_history_[from].id < id[i]) {
			++from;
		}
		const FieldHistory history = from < field_history_.size() &&
						field_history_[from].id == id[i] ?
				field_history_[from] :
				FieldHistory{};
		const Vector2 share = raw[i] / static_cast<real_t>(push_ticks);
		const Vector2 push = share + history.carry;
		field_scratch_[static_cast<size_t>(i)] = FieldHistory{
			id[i], history.later + share, history.last + share, share
		};

		// This geometric step is only valid in the open field. Walls and gates stay script.
		const Vector2 next = push != Vector2() ? (pos[i] + push).clamp(lo, hi) : pos[i];
		const Vector2 moved = next - prev[i];
		const int64_t vec = kVectorStride * i;
		out[vec] = next;
		out[vec + 1] = moved * static_cast<real_t>(tick_rate);
		out[vec + 2] = push;
		const double full = speed[i] / static_cast<double>(tick_rate);
		const double dist_sq = static_cast<double>(moved.length_squared());
		const double still = full * param[4];
		const double run = full * param[5];
		out_counters[counter] = (flag[i] & kEngaged) != 0 ? 0 :
				(dist_sq >= run * run ? std::min(old_run + 1, cap) :
									   std::max(int64_t{0}, old_run - decay));
		out_counters[counter + 1] =
				dist_sq >= still * still ? 0 : std::min(old_still + 1, cap);
	}

	// Swap only after validating the complete input and producing the full output. This
	// generation is private until the script publishes it; the last one remains recoverable.
	field_history_.swap(field_scratch_);
	field_older_epoch_ = field_epoch_;
	field_epoch_ = epoch;
	result[0] = epoch;
	result[1] = field_vectors_;
	result[2] = field_counters_;
	return result;
}

Array NativeKernels::field_motion_history(int64_t epoch) const {
	if (epoch <= 0 || (epoch != field_epoch_ && epoch != field_older_epoch_)) {
		return {};
	}
	const auto &history = epoch == field_epoch_ ? field_history_ : field_scratch_;
	const auto count = static_cast<int64_t>(history.size());
	PackedInt64Array ids;
	PackedVector2Array pending;
	Array result;
	if (ids.resize(count) != 0 || pending.resize(kVectorStride * count) != 0 ||
			result.resize(2) != 0) {
		return {};
	}
	int64_t *id = ids.ptrw();
	Vector2 *out = pending.ptrw();
	for (int64_t i = 0; i < count; ++i) {
		const auto &row = history[static_cast<size_t>(i)];
		id[i] = row.id;
		out[kVectorStride * i] = row.carry;
		out[kVectorStride * i + 1] = row.later;
		out[kVectorStride * i + 2] = row.last;
	}
	result[0] = ids;
	result[1] = pending;
	return result;
}

} // namespace blackday
