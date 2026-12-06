#pragma once

// sbtest (testing/DESIGN.md): server-world test callbacks shared by every test host.
// The headless sim tool (source/testing) and the client test mode's in-process
// world bridge (source/client/StarClientTestMode) both expose these as part of the
// `testing` Lua table, so /sbtest/lua/sbtest_world.lua behaves identically in the
// sim and client tiers. Never registered in normal play.

#include "StarLua.hpp"
#include "StarTileSectorArray.hpp"
#include "StarGameTypes.hpp"

namespace Star {

STAR_CLASS(WorldServer);

// Sets one tile on a server world. material: name, numeric id, or ""/"empty"/null to clear.
bool sbtestSetTile(WorldServer* world, Vec2I const& pos, TileLayer layer, Json const& material);

// Forces one weather type (or none, for "" / "clear") in every weather domain of the
// world. WorldServer::setWeather(name) only touches the "surface" domain, but layers
// such as caves or space can carry their own weather.
void sbtestForceWeather(WorldServer* world, String const& weatherName);

// World-level callbacks: entityCount, damage, removeEntity, setTile, fillRect, setLiquid,
// setTimeOfDay, setGravity, setWeather, placeDungeon, keepAlive, trackEntity, applyStatusEffect, stat,
// resource, statusEffects, worldInfo (basic fields). getWorld is called on every use so
// callers may swap worlds. Hosts may removeCallback()/re-register any of them to extend.
LuaCallbacks makeSbtestWorldCallbacks(function<WorldServer*()> getWorld);

}
