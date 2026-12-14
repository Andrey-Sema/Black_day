#include "geometry.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

namespace siege_shadow {
namespace {
struct Input {
	const double *p, *end;
	int count(int width) {
		if (p == end || *p < 0 || *p > 65536 || std::floor(*p) != *p) return -1;
		int n = int(*p++);
		return (end - p >= width * n) ? n : -1;
	}
	bool segments(std::vector<Segment> &out) {
		int n = count(6);
		if (n < 0) return false;
		for (int i = 0; i < n; ++i, p += 6) {
			if (p[1] <= p[0]) return false;
			for (int j = 2; j < 5; ++j)
				if (p[j] != 0 && p[j] != 1) return false;
			out.push_back({p[0], p[1], p[2] != 0, p[3] != 0, p[4] != 0, p[5]});
		}
		return true;
	}
	bool rects(std::vector<Rect> &out) {
		int n = count(4);
		if (n < 0) return false;
		for (int i = 0; i < n; ++i, p += 4) {
			if (p[2] < 0 || p[3] < 0) return false;
			out.emplace_back(p[0], p[1], p[2], p[3]);
		}
		return true;
	}
};
} // namespace

bool Map::load(const Array &data) {
	if (data.size() < 16 || data.size() > 2000000) return false;
	const double *p = data.ptr();
	for (int64_t i = 0; i < data.size(); ++i)
		if (!(abs(p[i]) < 1e6)) return false;
	if (p[0] != 1 || p[2] <= 0 || p[3] <= 0 || p[4] <= 0 || p[9] <= 0 || p[10] <= 0 ||
	    (p[11] != 0 && p[11] != 1) || p[14] < 1 || p[15] < 1)
		return false;
	x = p[1];
	half = p[2];
	height = p[3];
	opening = p[4];
	rear = p[5];
	north = p[6];
	south = p[7];
	span = p[8];
	clearance = p[9];
	detour_margin = p[10];
	west = p[11] != 0;
	bounds = Rect(p[12], p[13], p[14], p[15]);
	Input in{p + 16, p + data.size()};
	std::vector<Segment> top, bottom;
	if (!in.segments(front) || front.empty() || !in.segments(top) || !in.segments(back) ||
	    !in.segments(bottom) || !in.rects(bastions) || !in.rects(walls) || !in.rects(solids) ||
	    !in.rects(blocks) || in.p != in.end)
		return false;
	if (back.empty()) return !west && top.empty() && bottom.empty();
	if (span <= 0 || top.empty() || top.size() != bottom.size()) return false;
	for (const auto *row : {&top, &bottom}) {
		for (const auto &s : *row) {
			if (s.gate) return false;
			if (s.standing) ring.emplace_back(s.lo, s.line - half, s.hi - s.lo, 2 * half);
		}
	}
	for (const auto &s : back) {
		if (!s.standing) continue;
		auto add = [&](double lo, double hi) {
			ring.emplace_back(s.line - half, lo, 2 * half + rear - s.line, hi - lo);
		};
		if (s.open && s.gate) {
			V band = s.band(opening);
			add(s.lo, band.x);
			add(band.y, s.hi);
		} else
			add(s.lo, s.hi);
	}
	return true;
}

// One instance per world, within a diagnostic project; no dependency on the shipping ABI.
class SiegeShadow : public godot::RefCounted {
	GDCLASS(SiegeShadow, godot::RefCounted)
	Map map{};
	bool valid = false;

protected:
	static void _bind_methods() {
		godot::ClassDB::bind_method(godot::D_METHOD("install", "state"), &SiegeShadow::install);
		godot::ClassDB::bind_method(godot::D_METHOD("evaluate", "queries"), &SiegeShadow::evaluate);
	}

public:
	bool install(const Array &state) {
		map = Map{};
		valid = map.load(state);
		return valid;
	}
	Array evaluate(const Array &queries) const {
		Array result;
		if (!valid || queries.size() % stride || queries.size() > stride * 65536) return result;
		const int64_t n = queries.size() / stride;
		if (n == 0 || result.resize(n * 3) != 0) return result;
		const double *q = queries.ptr();
		double *r = result.ptrw();
		for (int64_t i = 0; i < n; ++i, q += stride, r += 3) {
			V answer(0, 0);
			r[0] = solve(map, q, answer);
			r[1] = answer.x;
			r[2] = answer.y;
		}
		return result;
	}
};

void init(godot::ModuleInitializationLevel level) {
	if (level == godot::MODULE_INITIALIZATION_LEVEL_SCENE) GDREGISTER_CLASS(SiegeShadow);
}
void finish(godot::ModuleInitializationLevel) {}
} // namespace siege_shadow

extern "C" GDExtensionBool GDE_EXPORT shadow_init(GDExtensionInterfaceGetProcAddress address,
                                                  GDExtensionClassLibraryPtr library,
                                                  GDExtensionInitialization *initialization) {
	godot::GDExtensionBinding::InitObject binding(address, library, initialization);
	binding.register_initializer(siege_shadow::init);
	binding.register_terminator(siege_shadow::finish);
	binding.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
	return binding.init();
}
