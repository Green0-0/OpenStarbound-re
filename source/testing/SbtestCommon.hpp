#pragma once

// Shared helpers for sbtest_tool (testing/DESIGN.md sections 8-9).

#include "StarJson.hpp"
#include "StarLogging.hpp"
#include "StarThread.hpp"
#include "StarRoot.hpp"

namespace Star {
namespace Sbtest {

// Exit codes, DESIGN.md section 8.
enum ExitCode : int {
  ExitPass = 0,
  ExitFail = 1,
  ExitError = 2,
  ExitSetup = 3
};

// Command line: `sbtest_tool <command> [--opt value] [--switch] [-bootconfig B ...]`
// Options starting with a double dash belong to sbtest_tool; everything else
// is forwarded to the normal Starbound RootLoader (-bootconfig, -loglevel, ...).
struct ToolArgs {
  String command;
  StringList rootArgs;
  StringMap<StringList> options;
  StringSet switches;

  Maybe<String> opt(String const& name) const;
  StringList optAll(String const& name) const;
  bool has(String const& name) const;
};

// switchNames: double-dash options that take no value.
ToolArgs parseArgs(int argc, char** argv, StringSet const& switchNames);

// Log sink that counts warnings / errors and can capture error lines emitted
// while a particular check runs (used to attribute engine errors to assets).
class CaptureLogSink : public LogSink {
public:
  CaptureLogSink();

  void log(char const* msg, LogLevel level) override;

  uint64_t errors() const;
  uint64_t warnings() const;

  // Start collecting Error level lines (from any thread) until endCapture.
  void beginCapture();
  StringList endCapture();

  // First N error / warning lines seen since construction (for reports).
  StringList firstErrors() const;
  StringList firstWarnings() const;

  // Reset counters (e.g. after Root load, if the caller wants scenario-only counts).
  void resetCounts();

private:
  mutable Mutex m_mutex;
  uint64_t m_errors = 0;
  uint64_t m_warnings = 0;
  bool m_capturing = false;
  StringList m_captured;
  StringList m_firstErrors;
  StringList m_firstWarnings;
};

typedef shared_ptr<CaptureLogSink> CaptureLogSinkPtr;

// Installs the capture sink (once) and returns it.
CaptureLogSinkPtr captureSink();

// Seconds since process start (monotonic).
double wallClock();

// Creates Root from forwarded root args. Throws on failure.
// Default log file is "starbound.log" in the bootconfig logDirectory
// (or storageDirectory when logDirectory is absent).
RootUPtr makeRoot(ToolArgs const& args);

void writeJsonFile(Json const& json, String const& path, int pretty = 2);

// Removes a leading/trailing whitespace and collapses the engine log line to one line.
String oneLine(String const& s, size_t maxLen = 2000);

}
}
