#!/usr/bin/env python3
"""Tolerant NeXTstep/old-style plist parser to locate pbxproj parse errors."""
import sys

SPECIAL = set("{}()=;,")

def tokenize(text):
    tokens = []
    i = 0
    n = len(text)
    line = 1
    while i < n:
        c = text[i]
        if c == '\n':
            line += 1
            i += 1
            continue
        if c in ' \t\r':
            i += 1
            continue
        # line comment
        if c == '/' and i + 1 < n and text[i+1] == '/':
            while i < n and text[i] != '\n':
                i += 1
            continue
        if c == '/' and i + 1 < n and text[i+1] == '*':
            i += 2
            while i + 1 < n and not (text[i] == '*' and text[i+1] == '/'):
                if text[i] == '\n':
                    line += 1
                i += 1
            i += 2
            continue
        # string
        if c == '"':
            j = i + 1
            buf = []
            while j < n:
                if text[j] == '\\':
                    buf.append(text[j])
                    buf.append(text[j+1])
                    j += 2
                    continue
                if text[j] == '"':
                    break
                if text[j] == '\n':
                    line += 1
                buf.append(text[j])
                j += 1
            tokens.append(('STRING', ''.join(buf), line))
            i = j + 1
            continue
        if c in SPECIAL:
            tokens.append((c, c, line))
            i += 1
            continue
        # number or identifier
        j = i
        buf = []
        while j < n and text[j] not in SPECIAL and text[j] not in ' \t\r\n' and text[j] != '"':
            buf.append(text[j])
            j += 1
        word = ''.join(buf)
        tokens.append(('WORD', word, line))
        i = j
    return tokens

class Parser:
    def __init__(self, tokens):
        self.tokens = tokens
        self.pos = 0

    def peek(self):
        return self.tokens[self.pos] if self.pos < len(self.tokens) else (None, None, 0)

    def next(self):
        t = self.peek()
        self.pos += 1
        return t

    def expect(self, kind):
        t = self.next()
        if t[0] != kind:
            raise SyntaxError(f"Expected '{kind}' but got token {t[0]!r} value={t[1]!r} at line {t[2]}")
        return t

    def parse_value(self):
        t = self.peek()
        kind, val, line = t
        if kind == '{':
            return self.parse_dict()
        if kind == '(':
            return self.parse_array()
        if kind == 'STRING':
            self.next()
            return ('str', val)
        if kind == 'WORD':
            self.next()
            if val in ('YES', 'NO'):
                return ('bool', val)
            return ('word', val)
        raise SyntaxError(f"Unexpected token {kind!r} value={val!r} at line {line}")

    def parse_dict(self):
        self.expect('{')
        d = {}
        while True:
            t = self.peek()
            if t[0] == '}':
                self.next()
                return ('dict', d)
            if t[0] is None:
                raise SyntaxError("Unexpected EOF inside dictionary (missing '}')")
            # key
            if t[0] not in ('WORD', 'STRING'):
                raise SyntaxError(f"Expected dict key but got {t[0]!r} value={t[1]!r} at line {t[2]}")
            key = t[1]
            self.next()
            self.expect('=')
            value = self.parse_value()
            # optional ; 
            tt = self.peek()
            if tt[0] == ';':
                self.next()
            else:
                raise SyntaxError(f"Expected ';' after value for key {key!r}, got {tt[0]!r} value={tt[1]!r} at line {tt[2]}")
            d[key] = value

    def parse_array(self):
        self.expect('(')
        arr = []
        while True:
            t = self.peek()
            if t[0] == ')':
                self.next()
                return ('array', arr)
            if t[0] is None:
                raise SyntaxError("Unexpected EOF inside array (missing ')')")
            value = self.parse_value()
            arr.append(value)
            tt = self.peek()
            if tt[0] == ',':
                self.next()
                continue
            # no comma: allowed, continue to next value or ')'

def main():
    path = sys.argv[1]
    with open(path, 'r', encoding='utf-8') as f:
        text = f.read()
    tokens = tokenize(text)
    p = Parser(tokens)
    try:
        value = p.parse_value()
    except SyntaxError as e:
        print("PARSE ERROR:", e)
        return
    print("OK: parsed successfully, top-level type:", value[0])
    if value[0] == 'dict':
        print("Top-level keys:", list(value[1].keys()))

if __name__ == '__main__':
    main()
