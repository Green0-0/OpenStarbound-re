r"""Starbound-compatible JSON parser (mirrors source/core/StarJsonParser.hpp + StarJsonBuilder.cpp).

Engine dialect, as implemented by the C++ parser used for every asset file
(inputUtf8Json(..., JsonParseType::Top)):
  * top level must be an object or an array
  * `// line` and `/* block */` comments are allowed wherever whitespace is
  * whitespace is space, tab, LF, CR and U+FEFF (so a UTF-8 BOM, or a stray ZWNBSP, is fine)
  * strings may contain raw control characters (raw newlines/tabs are accepted)
  * escapes: \" \\ \/ \b \f \n \r \t \uXXXX (a UTF-16 lead surrogate must be followed by \uXXXX)
  * numbers: -?(0|[1-9][0-9]*)(.[0-9]*)?([eE][+-]?[0-9]*)?  ("1." is accepted; an exponent without digits is a bad double);
    integers must fit int64
  * NO trailing commas, NO NaN/Infinity, NO single quotes, NO unquoted keys
  * DUPLICATE KEYS ARE A HARD ERROR ("Json object contains a duplicate entry for key")
  * invalid UTF-8 bytes are silently replaced by U+FFFD (we report a warning)
  * any non-whitespace after the top-level value is an error ("extra data at end of input")

parse(text) returns the Python value or raises JsonError(msg, line, col).
"""

import json as _json

INT64_MIN = -(2 ** 63)
INT64_MAX = 2 ** 63 - 1

_WS = {" ", "\t", "\n", "\r", "﻿"}
_ESC = {'"': '"', "\\": "\\", "/": "/", "b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t"}


class JsonError(Exception):
    def __init__(self, msg, line, col):
        super().__init__("%s at %d:%d" % (msg, line, col))
        self.msg = msg
        self.line = line
        self.col = col


class _Parser:
    def __init__(self, text):
        self.s = text
        self.n = len(text)
        self.i = 0

    # position helpers -----------------------------------------------------
    def pos(self, i=None):
        i = self.i if i is None else i
        line = self.s.count("\n", 0, i) + 1
        col = i - (self.s.rfind("\n", 0, i) + 1) + 1
        return line, col

    def error(self, msg, i=None):
        line, col = self.pos(i)
        raise JsonError(msg, line, col)

    def ch(self):
        return self.s[self.i] if self.i < self.n else ""

    # grammar ----------------------------------------------------------------
    def white(self):
        s, n = self.s, self.n
        while self.i < n:
            c = s[self.i]
            if c in _WS:
                self.i += 1
            elif c == "/":
                if self.i + 1 < n and s[self.i + 1] == "/":
                    j = s.find("\n", self.i + 2)
                    self.i = n if j < 0 else j
                elif self.i + 1 < n and s[self.i + 1] == "*":
                    j = s.find("*/", self.i + 2)
                    if j < 0:
                        self.error("/* comment has no matching */")
                    self.i = j + 2
                else:
                    self.error("/ character in whitespace is not followed by '/' or '*', invalid comment")
            else:
                break

    def top(self):
        c = self.ch()
        if c == "{":
            return self.obj()
        if c == "[":
            return self.arr()
        self.error("expected JSON object or array at top level")

    def value(self):
        c = self.ch()
        if c == "{":
            return self.obj()
        if c == "[":
            return self.arr()
        if c == '"':
            return self.string()
        if c == "-" or ("0" <= c <= "9" and c != ""):
            return self.number()
        if c == "":
            self.error("unexpected end of stream parsing value")
        return self.word()

    def obj(self):
        self.i += 1
        out = {}
        self.white()
        if self.ch() == "}":
            self.i += 1
            return out
        while True:
            kpos = self.i
            k = self.string()
            self.white()
            if self.ch() != ":":
                self.error("bad object, should be ':'")
            self.i += 1
            self.white()
            v = self.value()
            if k in out:
                self.dup(k, kpos)
            out[k] = v
            self.white()
            c = self.ch()
            if c == "}":
                self.i += 1
                return out
            if c == ",":
                self.i += 1
                self.white()
                if self.ch() == "}":
                    self.error("bad string, should be '\"' (trailing comma before '}')")
            elif c == "":
                self.error("unexpected end of stream parsing object.")
            else:
                self.error("bad object, should be '}' or ','")

    def dup(self, k, kpos):
        line, col = self.pos(kpos)
        raise JsonError("Json object contains a duplicate entry for key '%s'" % k, line, col)

    def arr(self):
        self.i += 1
        out = []
        self.white()
        if self.ch() == "]":
            self.i += 1
            return out
        while True:
            out.append(self.value())
            self.white()
            c = self.ch()
            if c == "]":
                self.i += 1
                return out
            if c == ",":
                self.i += 1
                self.white()
                if self.ch() == "]":
                    self.error("unexpected character parsing word (trailing comma before ']')")
            elif c == "":
                self.error("unexpected end of stream parsing array.")
            else:
                self.error("bad array, should be ',' or ']'")

    def string(self):
        s = self.s
        if self.ch() != '"':
            self.error("bad string, should be '\"'")
        self.i += 1
        parts = []
        start = self.i
        while True:
            if self.i >= self.n:
                self.error("unexpected end of stream reading string!")
            c = s[self.i]
            if c == '"':
                parts.append(s[start:self.i])
                self.i += 1
                return "".join(parts)
            if c == "\\":
                parts.append(s[start:self.i])
                self.i += 1
                e = self.ch()
                if e == "u":
                    cp = self.hex4(self.i + 1)
                    self.i += 5
                    if 0xD800 <= cp <= 0xDBFF:
                        if s[self.i:self.i + 2] != "\\u":
                            self.error("unexpected character in word")
                        lo = self.hex4(self.i + 2)
                        self.i += 6
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00)
                    try:
                        parts.append(chr(cp))
                    except (ValueError, OverflowError):
                        parts.append("�")
                elif e in _ESC:
                    parts.append(_ESC[e])
                    self.i += 1
                else:
                    self.error("bad string escape character")
                start = self.i
            else:
                self.i += 1

    def hex4(self, i):
        h = self.s[i:i + 4]
        try:
            if len(h) != 4:
                raise ValueError
            return int(h, 16)
        except ValueError:
            self.error("bad \\u escape", i)

    def number(self):
        s, start = self.s, self.i
        is_double = False
        if self.ch() == "-":
            self.i += 1
        c = self.ch()
        if c == "0":
            self.i += 1
        elif c != "" and "1" <= c <= "9":
            while self.ch() != "" and "0" <= self.ch() <= "9":
                self.i += 1
        else:
            self.error("bad number, must start with digit")
        if self.ch() == ".":
            is_double = True
            self.i += 1
            while self.ch() != "" and "0" <= self.ch() <= "9":
                self.i += 1
        if self.ch() in ("e", "E") and self.ch() != "":
            is_double = True
            self.i += 1
            if self.ch() in ("-", "+") and self.ch() != "":
                self.i += 1
            while self.ch() != "" and "0" <= self.ch() <= "9":
                self.i += 1
        text = s[start:self.i]
        if is_double:
            try:
                return float(text[:-1] if text.endswith(".") else text.replace(".e", "e").replace(".E", "E"))
            except ValueError:
                self.error("bad double", start)
        v = int(text)
        if v < INT64_MIN or v > INT64_MAX:
            self.error("bad integer (out of int64 range)", start)
        return v

    def word(self):
        for w, v in (("true", True), ("false", False), ("null", None)):
            if self.ch() == w[0]:
                if self.s.startswith(w, self.i):
                    self.i += len(w)
                    return v
                self.error("unexpected character in word")
        self.error("unexpected character parsing word")


class _Reject(Exception):
    pass


def _pairs(pairs):
    d = dict(pairs)
    if len(d) != len(pairs):
        raise _Reject()
    return d


def _int(t):
    v = int(t)
    if v < INT64_MIN or v > INT64_MAX:
        raise _Reject()
    return v


def _const(t):
    raise _Reject()


def parse(text):
    """Parse engine-dialect JSON text (str). Raises JsonError.

    Fast path: the stdlib parser accepts a strict subset of the engine dialect once
    duplicate keys, NaN/Infinity, int64 overflow and scalar tops are rejected; anything it
    refuses goes through the exact engine-mirroring parser for the verdict and message."""
    if text[:1] in ("{", "["):
        try:
            v = _json.loads(text, strict=False, object_pairs_hook=_pairs, parse_int=_int,
                            parse_constant=_const)
            if isinstance(v, (dict, list)):
                return v
        except (ValueError, _Reject, RecursionError):
            pass
    p = _Parser(text)
    p.white()
    v = p.top()
    p.white()
    if p.i != p.n:
        p.error("Error extra data at end of input")
    return v


def parse_bytes(data):
    """Decode like the engine (UTF-8, invalid bytes -> U+FFFD) and parse.

    Returns (value, warnings). Raises JsonError."""
    warnings = []
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError as e:
        text = data.decode("utf-8", errors="replace")
        line = data.count(b"\n", 0, e.start) + 1
        warnings.append("invalid UTF-8 at byte %d (line %d); engine replaces it with U+FFFD" % (e.start, line))
    if data[:2] in (b"\xff\xfe", b"\xfe\xff"):
        warnings.append("file looks like UTF-16; the engine only reads UTF-8")
    return parse(text), warnings
