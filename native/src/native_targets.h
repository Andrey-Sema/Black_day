#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace blackday {

// Owned by one world. Only its simulation owner reads/writes this mirror.
class NativeTargets : public godot::RefCounted {
	GDCLASS(NativeTargets, godot::RefCounted)

public:
	static constexpr int64_t kFallback = -2;
	int64_t version() const { return 1; }
	bool configure(double cell_size);
	bool configure_window(int64_t left, int64_t top, int64_t columns, int64_t rows);
	void set_simd(bool enable);
	bool move_body(int64_t id, const godot::Vector2 &position);
	bool sync(const godot::PackedInt64Array &ids, const godot::PackedVector2Array &positions,
			const godot::PackedFloat64Array &radii, const godot::PackedFloat64Array &heights,
			const godot::PackedInt64Array &teams, const godot::PackedByteArray &flags);
	int64_t nearest(const godot::Vector2 &position, double radius, double reach,
			double max_radius, int64_t team, bool prioritize_saboteur) const;

protected:
	static void _bind_methods();

private:
	using Slot = uint32_t;
	using Bucket = std::vector<Slot>;

	double cell_size_ = 0.0;
	bool simd_ = false;
	std::vector<float> x_;
	std::vector<float> y_;
	std::vector<double> radii_;
	std::vector<double> heights_;
	std::vector<int64_t> ids_;
	std::vector<int64_t> teams_;
	std::vector<uint8_t> flags_;
	std::vector<uint64_t> cells_;
	std::vector<size_t> bucket_indices_;
	std::vector<Slot> free_;
	std::unordered_map<int64_t, Slot> slots_;
	std::unordered_map<uint64_t, Bucket> buckets_;
	int64_t left_ = 0;
	int64_t top_ = 0;
	int64_t columns_ = 0;
	int64_t rows_ = 0;
	std::vector<Bucket> dense_;

	size_t dense_index(int64_t x, int64_t y) const;
	Bucket &insert_bucket(uint64_t cell, int64_t x, int64_t y);
	const Bucket *find_bucket(int64_t x, int64_t y) const;

	static uint64_t key(int64_t x, int64_t y);
	bool coordinate(float position, int64_t &out) const;
	void unlink(Slot slot);
	Slot add_slot();
};

} // namespace blackday
