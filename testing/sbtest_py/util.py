"""Small shared helpers (no project knowledge here)."""
import fnmatch
import json
import os
import re
import sys
import time

_COLOR = sys.stderr.isatty() and os.environ.get("NO_COLOR") is None


def color(text, code):
    return "\033[%sm%s\033[0m" % (code, text) if _COLOR else text


def red(t):
    return color(t, "31;1")


def green(t):
    return color(t, "32")


def yellow(t):
    return color(t, "33")


def dim(t):
    return color(t, "2")


_quiet = False


def set_quiet(q):
    global _quiet
    _quiet = q


def out(*a):
    """Console output (stderr when --json so stdout stays machine readable)."""
    print(*a, file=sys.stderr if _quiet else sys.stdout, flush=True)


def err(*a):
    print(*a, file=sys.stderr, flush=True)


def fmt_secs(s):
    if s is None:
        return "-"
    if s < 60:
        return "%.1fs" % s
    return "%dm%02ds" % (int(s // 60), int(s % 60))


def read_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json(path, data):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, sort_keys=False, default=str)
        f.write("\n")
    os.replace(tmp, path)


def tail_file(path, lines=40, max_bytes=256 * 1024):
    try:
        with open(path, "rb") as f:
            f.seek(0, 2)
            size = f.tell()
            f.seek(max(0, size - max_bytes))
            data = f.read().decode("utf-8", errors="replace")
    except OSError:
        return []
    return data.splitlines()[-lines:]


_glob_cache = {}


def glob_to_regex(pattern):
    """Path glob with ** (any depth), * (no slash), ? and {a,b} alternation."""
    if pattern in _glob_cache:
        return _glob_cache[pattern]
    i, n, res = 0, len(pattern), ""
    while i < n:
        c = pattern[i]
        if pattern.startswith("**/", i):
            res += "(?:.*/)?"
            i += 3
            continue
        if pattern.startswith("**", i):
            res += ".*"
            i += 2
            continue
        if c == "*":
            res += "[^/]*"
        elif c == "?":
            res += "[^/]"
        elif c == "{":
            j = pattern.find("}", i)
            if j > 0:
                res += "(?:" + "|".join(re.escape(x) for x in pattern[i + 1:j].split(",")) + ")"
                i = j + 1
                continue
            res += re.escape(c)
        else:
            res += re.escape(c)
        i += 1
    rx = re.compile("^" + res + "$")
    _glob_cache[pattern] = rx
    return rx


def path_matches(path, pattern):
    return bool(glob_to_regex(pattern).match(path))


def id_matches(sid, pattern):
    """Scenario id filter: glob if it has wildcards, else exact id or id prefix (folder)."""
    if any(c in pattern for c in "*?["):
        return fnmatch.fnmatchcase(sid, pattern)
    p = pattern.strip("/")
    return sid == p or sid.startswith(p + "/")


def meminfo():
    info = {}
    try:
        with open("/proc/meminfo") as f:
            for line in f:
                k, v = line.split(":", 1)
                info[k] = int(v.split()[0]) // 1024  # MB
    except OSError:
        pass
    return info


def mem_available_mb():
    return meminfo().get("MemAvailable", 4096)


def now_id():
    return time.strftime("%Y%m%d-%H%M%S")


def safe_name(sid):
    return re.sub(r"[^A-Za-z0-9_.-]+", "__", sid.strip("/"))


def parse_param_value(v):
    """--param values: JSON if valid, else the raw string (DESIGN.md section 3)."""
    try:
        return json.loads(v)
    except ValueError:
        return v
