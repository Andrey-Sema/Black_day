#include "native_diagnostics.h"
#include "native_kernels.h"
#include "native_sprites.h"
#include "native_targets.h"
#include "native_battle.h"
#include "native_siege_session.h"
#include "native_seal.h"
#include "process_shield.hpp"
#include "projectile_angle.hpp"

#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

namespace {

void initialize_black_day(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(blackday::NativeKernels);
	GDREGISTER_CLASS(blackday::NativeSprites);
	GDREGISTER_CLASS(blackday::NativeTargets);
	GDREGISTER_CLASS(blackday::NativeDiagnostics);
	GDREGISTER_CLASS(blackday::NativeSeal);
#ifdef _WIN32
	blackday::process_shield::raise();
	ERR_FAIL_COND_MSG(!blackday::projectile_angle::bind(),
			"Black Day: the Godot Vector2.from_angle binding is unavailable; not registering native battle owners.");
#endif
	GDREGISTER_CLASS(blackday::NativeBattle);
	GDREGISTER_CLASS(blackday::NativeSiegeSession);
}

void uninitialize_black_day(ModuleInitializationLevel level) {
	(void)level;
}

} // namespace

extern "C" {

GDExtensionBool GDE_EXPORT black_day_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init_obj(get_proc_address, library, initialization);
	init_obj.register_initializer(initialize_black_day);
	init_obj.register_terminator(uninitialize_black_day);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
