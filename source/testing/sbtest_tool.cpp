// sbtest_tool: headless driver for the sbtest framework (testing/DESIGN.md).
//
//   sbtest_tool validate-assets -bootconfig B --json OUT [--kinds a,b] [--fast] [--baseline F --profile P]
//   sbtest_tool check-lua       -bootconfig B --json OUT [--prefix /scripts/]
//   sbtest_tool sim             -bootconfig B --scenario PATH --out DIR [--seed N] [--param k=v ...]
//                               [--timeout TICKS] [--realtime] [--wall-timeout SECONDS]
//
// Exit codes: 0 pass/skip, 1 fail, 2 error/timeout, 3 setup error.

#include "SbtestCommon.hpp"

namespace Star {
namespace Sbtest {
int runValidateAssets(ToolArgs const& args);
int runCheckLua(ToolArgs const& args);
int runSim(ToolArgs const& args);
}
}

using namespace Star;
using namespace Star::Sbtest;

static void usage() {
  coutf("usage:\n"
        "  sbtest_tool validate-assets -bootconfig B --json OUT [--kinds items,monsters,...] [--fast] [--baseline FILE --profile NAME]\n"
        "  sbtest_tool check-lua       -bootconfig B --json OUT [--prefix /scripts/]\n"
        "  sbtest_tool sim             -bootconfig B --scenario PATH --out DIR [--seed N] [--param k=v ...]\n"
        "                              [--timeout TICKS] [--realtime] [--wall-timeout SECONDS]\n"
        "exit codes: 0 pass/skip, 1 fail, 2 error/timeout, 3 setup error\n");
}

int main(int argc, char** argv) {
  try {
    ToolArgs args = parseArgs(argc, argv, {"fast", "realtime", "help"});
    if (args.command.empty() || args.has("help") || args.command == "help") {
      usage();
      return args.command.empty() ? ExitSetup : ExitPass;
    }
    if (args.command == "validate-assets")
      return runValidateAssets(args);
    if (args.command == "check-lua")
      return runCheckLua(args);
    if (args.command == "sim")
      return runSim(args);
    coutf("unknown command '{}'\n", args.command);
    usage();
    return ExitSetup;
  } catch (std::exception const& e) {
    coutf("sbtest_tool: fatal: {}\n", outputException(e, true));
    return ExitError;
  }
}
