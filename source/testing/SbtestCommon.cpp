#include "SbtestCommon.hpp"
#include "StarRootLoader.hpp"
#include "StarFile.hpp"
#include "StarTime.hpp"
#include <cstring>

namespace Star {
namespace Sbtest {

static double const s_startTime = Time::monotonicTime();

Maybe<String> ToolArgs::opt(String const& name) const {
  if (auto p = options.ptr(name)) {
    if (!p->empty())
      return p->last();
  }
  return {};
}

StringList ToolArgs::optAll(String const& name) const {
  return options.value(name);
}

bool ToolArgs::has(String const& name) const {
  return switches.contains(name) || options.contains(name);
}

ToolArgs parseArgs(int argc, char** argv, StringSet const& switchNames) {
  ToolArgs args;
  int i = 1;
  if (argc > 1 && argv[1][0] != '-') {
    args.command = argv[1];
    i = 2;
  }
  for (; i < argc; ++i) {
    String a = argv[i];
    if (a.beginsWith("--") && a.size() > 2) {
      String name = a.substr(2);
      // allow --name=value
      if (auto eq = name.find('='); eq != NPos) {
        args.options[name.substr(0, eq)].append(name.substr(eq + 1));
        continue;
      }
      if (switchNames.contains(name)) {
        args.switches.add(name);
      } else if (i + 1 < argc) {
        args.options[name].append(argv[++i]);
      } else {
        args.switches.add(name);
      }
    } else {
      args.rootArgs.append(a);
    }
  }
  return args;
}

CaptureLogSink::CaptureLogSink() {
  setLevel(LogLevel::Warn);
}

void CaptureLogSink::log(char const* msg, LogLevel level) {
  // Lines from sbtest.lua itself (failed checks etc.) are not engine problems.
  if (strncmp(msg, "[sbtest]", 8) == 0)
    return;
  MutexLocker locker(m_mutex);
  if (level == LogLevel::Error) {
    ++m_errors;
    if (m_firstErrors.size() < 50)
      m_firstErrors.append(oneLine(msg, 1000));
    if (m_capturing && m_captured.size() < 200)
      m_captured.append(oneLine(msg));
  } else if (level == LogLevel::Warn) {
    ++m_warnings;
    if (m_firstWarnings.size() < 50)
      m_firstWarnings.append(oneLine(msg, 1000));
  }
}

uint64_t CaptureLogSink::errors() const {
  MutexLocker locker(m_mutex);
  return m_errors;
}

uint64_t CaptureLogSink::warnings() const {
  MutexLocker locker(m_mutex);
  return m_warnings;
}

void CaptureLogSink::beginCapture() {
  MutexLocker locker(m_mutex);
  m_capturing = true;
  m_captured.clear();
}

StringList CaptureLogSink::endCapture() {
  MutexLocker locker(m_mutex);
  m_capturing = false;
  return take(m_captured);
}

StringList CaptureLogSink::firstErrors() const {
  MutexLocker locker(m_mutex);
  return m_firstErrors;
}

StringList CaptureLogSink::firstWarnings() const {
  MutexLocker locker(m_mutex);
  return m_firstWarnings;
}

void CaptureLogSink::resetCounts() {
  MutexLocker locker(m_mutex);
  m_errors = 0;
  m_warnings = 0;
  m_firstErrors.clear();
  m_firstWarnings.clear();
}

CaptureLogSinkPtr captureSink() {
  static CaptureLogSinkPtr sink;
  if (!sink) {
    sink = make_shared<CaptureLogSink>();
    Logger::addSink(sink);
  }
  return sink;
}

double wallClock() {
  return Time::monotonicTime() - s_startTime;
}

RootUPtr makeRoot(ToolArgs const& args) {
  RootLoader rootLoader({{}, {}, String("starbound.log"), LogLevel::Info, true, {}});
  auto parsed = rootLoader.parseOptions(args.rootArgs);
  if (!parsed.second.empty())
    throw StarException(strf("bad command line: {}", parsed.second.join("; ")));
  String bootConfig = parsed.first.parameters.value("bootconfig").maybeFirst().value("sbinit.config");
  if (!File::isFile(bootConfig))
    throw StarException(strf("bootconfig '{}' does not exist", bootConfig));
  // Install the capture sink before Root so asset load errors are counted.
  captureSink();
  return rootLoader.initOrDie(args.rootArgs).first;
}

void writeJsonFile(Json const& json, String const& path, int pretty) {
  String dir = File::dirName(path);
  if (!dir.empty() && !File::isDirectory(dir))
    File::makeDirectoryRecursive(dir);
  File::overwriteFileWithRename(json.printJson(pretty, true) + "\n", path);
}

String oneLine(String const& s, size_t maxLen) {
  String r = s.trim();
  r = r.replace("\r", "").replace("\n", " | ");
  if (r.size() > maxLen)
    r = r.substr(0, maxLen) + "...";
  return r;
}

}
}
