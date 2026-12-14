#include "../src/siege_map_io.hpp"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

namespace siege_shadow {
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
