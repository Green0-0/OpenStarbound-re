#pragma once

#include "StarDebugScenario.hpp"

namespace Star {

// The "worldgen" native binding for debug scenarios (registered by
// StarDebugScenario.cpp). Lets scenario scripts and panes list worldgen
// options from the loaded assets, build / edit / validate world parameters,
// create and warp to a fresh world from them (local singleplayer server only),
// and render zoomed-out maps of the generated world into "runtime:" canvas
// images. See assets/sandbox/debugscenarios/worldgen/ for the user.
LuaCallbacks makeDebugWorldgenCallbacks(DebugScenarioContext const& ctx);

}
