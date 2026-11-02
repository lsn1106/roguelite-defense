#include "register_types.h"

#include <gdextension_interface.h>
#include <godot_cpp/godot.hpp>

#include "enemy.h"
#include "swarm_core.h"

using namespace godot;

void initialize_rogue_native(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(Enemy);
	GDREGISTER_CLASS(SwarmCore);
}

void uninitialize_rogue_native(ModuleInitializationLevel p_level) {}

extern "C" {
GDExtensionBool GDE_EXPORT rogue_native_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_rogue_native);
	init_obj.register_terminator(uninitialize_rogue_native);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
