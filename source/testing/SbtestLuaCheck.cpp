// sbtest_tool check-lua: syntax-compile every .lua asset without executing it.

#include "SbtestCommon.hpp"
#include "StarAssets.hpp"
#include "StarLua.hpp"

namespace Star {
namespace Sbtest {

int runCheckLua(ToolArgs const& args) {
  double t0 = wallClock();
  RootUPtr root;
  try {
    root = makeRoot(args);
  } catch (std::exception const& e) {
    coutf("check-lua: setup error: {}\n", outputException(e, false));
    return ExitSetup;
  }
  double loadSeconds = wallClock() - t0;

  auto assets = root->assets();
  StringList prefixes = args.optAll("prefix");

  StringList paths;
  for (auto const& p : assets->scanExtension("lua")) {
    if (prefixes.empty() || prefixes.any([&](String const& pre) { return p.beginsWith(pre, String::CaseInsensitive); }))
      paths.append(p);
  }
  paths.sort();

  auto engine = LuaEngine::create(true);
  JsonArray failures;
  size_t checked = 0;
  for (auto const& path : paths) {
    ++checked;
    String source;
    try {
      source = assets->assetSource(path);
    } catch (...) {}
    try {
      auto bytes = assets->bytes(path);
      engine->compile(bytes->ptr(), bytes->size(), path.utf8Ptr());
    } catch (std::exception const& e) {
      failures.append(JsonObject{
        {"kind", "lua"},
        {"id", path},
        {"path", path},
        {"source", source},
        {"error", oneLine(String(printException(e, false)))},
        {"key", strf("lua|{}", path)}
      });
    }
  }

  double total = wallClock() - t0;
  Json report = JsonObject{
    {"tool", "check-lua"},
    {"checked", checked},
    {"failed", failures.size()},
    {"failures", failures},
    {"rootLoadSeconds", loadSeconds},
    {"wallSeconds", total},
    {"engineLog", JsonObject{{"errors", captureSink()->errors()}, {"warnings", captureSink()->warnings()}}}
  };

  if (auto out = args.opt("json"))
    writeJsonFile(report, *out);

  coutf("check-lua: {} files, {} failures, {:.2f}s\n", checked, failures.size(), total);
  for (auto const& f : failures)
    coutf("  {}: {}\n", f.getString("path"), f.getString("error"));

  return failures.empty() ? ExitPass : ExitFail;
}

}
}
