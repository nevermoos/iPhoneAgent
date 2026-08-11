#!/usr/bin/env python3
"""Normalize a pbxproj into canonical Xcode format and validate references.

- Adds commas between array elements (Xcode style, trailing comma included)
- Unquotes objectVersion / archiveVersion (must be integers)
- Reports duplicate object UUIDs and dangling references
"""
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
            line += 1; i += 1; continue
        if c in ' \t\r':
            i += 1; continue
        if c == '/' and i + 1 < n and text[i+1] == '/':
            while i < n and text[i] != '\n': i += 1
            continue
        if c == '/' and i + 1 < n and text[i+1] == '*':
            i += 2
            while i + 1 < n and not (text[i] == '*' and text[i+1] == '/'):
                if text[i] == '\n': line += 1
                i += 1
            i += 2; continue
        if c == '"':
            j = i + 1; buf = []
            while j < n:
                if text[j] == '\\':
                    buf.append(text[j]); buf.append(text[j+1]); j += 2; continue
                if text[j] == '"': break
                if text[j] == '\n': line += 1
                buf.append(text[j]); j += 1
            tokens.append(('STRING', ''.join(buf), line)); i = j + 1; continue
        if c in SPECIAL:
            tokens.append((c, c, line)); i += 1; continue
        j = i; buf = []
        while j < n and text[j] not in SPECIAL and text[j] not in ' \t\r\n' and text[j] != '"':
            buf.append(text[j]); j += 1
        tokens.append(('WORD', ''.join(buf), line)); i = j
    return tokens

class Parser:
    def __init__(self, tokens):
        self.tokens = tokens; self.pos = 0
    def peek(self):
        return self.tokens[self.pos] if self.pos < len(self.tokens) else (None, None, 0)
    def next(self):
        t = self.peek(); self.pos += 1; return t
    def expect(self, kind):
        t = self.next()
        if t[0] != kind:
            raise SyntaxError(f"Expected '{kind}' got {t[0]!r} {t[1]!r} line {t[2]}")
        return t
    def parse_value(self):
        t = self.peek(); kind, val, line = t
        if kind == '{': return self.parse_dict()
        if kind == '(': return self.parse_array()
        if kind == 'STRING':
            self.next(); return {'k':'str','v':val}
        if kind == 'WORD':
            self.next(); return {'k':'word','v':val}
        raise SyntaxError(f"Unexpected {kind!r} {val!r} line {line}")
    def parse_dict(self):
        self.expect('{'); d = []
        while True:
            t = self.peek()
            if t[0] == '}':
                self.next(); return {'k':'dict','items':d}
            if t[0] is None:
                raise SyntaxError("EOF inside dict")
            if t[0] not in ('WORD','STRING'):
                raise SyntaxError(f"Bad key {t[0]!r} {t[1]!r} line {t[2]}")
            key = t[1]; self.next(); self.expect('=')
            value = self.parse_value(); tt = self.peek()
            if tt[0] == ';': self.next()
            else: raise SyntaxError(f"Expected ';' after {key!r} line {tt[2]}")
            d.append((key, value))
    def parse_array(self):
        self.expect('('); arr = []
        while True:
            t = self.peek()
            if t[0] == ')':
                self.next(); return {'k':'array','items':arr}
            if t[0] is None:
                raise SyntaxError("EOF inside array")
            arr.append(self.parse_value())
            tt = self.peek()
            if tt[0] == ',': self.next()

ID_REF_KEYS = {'fileRef','buildConfigurationList','mainGroup','productRefGroup',
    'productReference','target','targetProxy','containerPortal','remoteGlobalIDString',
    'testTargetID'}

def collect_refs(node, refs):
    k = node.get('k')
    if k == 'dict':
        for key, val in node['items']:
            if key in ID_REF_KEYS and val['k'] == 'str' and _is_uuid(val['v']):
                refs.add(val['v'])
            elif key in ID_REF_KEYS and val['k'] == 'word' and _is_uuid(val['v']):
                refs.add(val['v'])
            else:
                collect_refs(val, refs)
    elif k == 'array':
        # elements may be UUID string refs (children/files/buildPhases/dependencies)
        for val in node['items']:
            if val['k'] == 'str' and _is_uuid(val['v']):
                refs.add(val['v'])
            elif val['k'] == 'word' and _is_uuid(val['v']):
                refs.add(val['v'])
            else:
                collect_refs(val, refs)

def _is_uuid(s):
    return len(s) == 24 and all(c in '0123456789ABCDEFabcdef' for c in s)

def serialize(node, indent=0):
    pad = '\t' * indent
    k = node.get('k')
    if k == 'str':
        return _quote(node['v'])
    if k == 'word':
        return node['v']
    if k == 'array':
        if not node['items']:
            return '( )'
        lines = []
        for item in node['items']:
            lines.append(pad + '\t' + serialize(item, indent+1) + ',')
        return '(\n' + '\n'.join(lines) + '\n' + pad + ')'
    if k == 'dict':
        if not node['items']:
            return '{ }'
        lines = []
        for key, val in node['items']:
            # objectVersion / archiveVersion must be integers, not quoted strings
            if key in ('objectVersion','archiveVersion') and val['k'] == 'str' and val['v'].isdigit():
                lines.append(pad + '\t' + key + ' = ' + val['v'] + ';')
            else:
                lines.append(pad + '\t' + key + ' = ' + serialize(val, indent+1) + ';')
        return '{\n' + '\n'.join(lines) + '\n' + pad + '}'
    raise ValueError("unknown node")

def _quote(s):
    # escape backslash and double quote
    esc = s.replace('\\', '\\\\').replace('"', '\\"')
    return '"' + esc + '"'

def main():
    path = sys.argv[1]
    with open(path, 'r', encoding='utf-8') as f:
        text = f.read()
    tokens = tokenize(text)
    p = Parser(tokens)
    try:
        top = p.parse_value()
    except SyntaxError as e:
        print("PARSE ERROR:", e); sys.exit(1)
    # validate
    objs = top['items'][3][1]  # objects dict
    defined = set()
    dup = []
    for uuid, val in objs['items']:
        if uuid in defined:
            dup.append(uuid)
        defined.add(uuid)
    refs = set()
    collect_refs(top, refs)
    dangling = sorted(r for r in refs if r not in defined)
    sys.stderr.write("objects defined: %d\n" % len(defined))
    sys.stderr.write("duplicate UUIDs: %s\n" % (dup if dup else "none"))
    sys.stderr.write("dangling references: %s\n" % (dangling if dangling else "none"))
    # reserialize
    out = '// !$*UTF8*$!\n' + serialize(top, 0) + '\n'
    sys.stdout.write(out)

if __name__ == '__main__':
    main()
