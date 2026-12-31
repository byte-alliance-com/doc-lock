#!/usr/bin/env python3
# Copyright 2026 Byte Alliance
# SPDX-License-Identifier: Apache-2.0
"""Checks the translations in Resources against the words in the code.

    Scripts/strings.py              check; say what each language still lacks
    Scripts/strings.py --complete   as above, and fail if any language lacks anything
    Scripts/strings.py --list       print the English, one line each, and stop

Everything Doc Lock says is written in the code in English, as the first
argument of say("...") or Words.key("..."), and that English is what a
translation is looked up by (see Sources/DocLock/Words.swift). A language's
table is Resources/<language>.lproj/Localizable.strings.

The code fails the check if words are handed to one of those any other way
than as one plain piece of text, since they could not be found here, or if
the parts handed over with them are not as many as their %1, %2 and so on.
So it does if one of those names is used in any way but to call it by that
name, as say(...), Words.say(...) or Words.key(...): handed on as a function,
for one, or reached through something else. A part with a comma of its own
that is not inside brackets, as in the name of a generic type, counts as two
parts here: give it a name first.

A table fails the check if it has words the code no longer says, an empty
translation, or a translation whose %1, %2 and so on are not the ones its
English has. Words a table lacks are said in English, which is only a
warning unless --complete is given.
"""

import glob
import json
import os
import re
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# The names say and key wherever they stand in the code, each with whatever
# it is reached through written before it, as Words is in Words.say.
NAMED = re.compile(r'(?<![A-Za-z0-9_])((?:[A-Za-z_][A-Za-z0-9_]*\s*\.\s*)*)(say|key)(?![A-Za-z0-9_])')
# The ways words are handed over that can be followed here.
KINDS = ('say', 'Words.say', 'Words.key')
# One whole string literal and nothing else.
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
# What a literal is made of: a character, or a backslash and what follows it.
TOKEN = re.compile(r'\\.|[^\\]')
PLACE = re.compile(r'%[1-9]')
ESCAPES = {'\\"': '"', '\\\\': '\\', '\\n': '\n', '\\t': '\t', '\\r': '\r', '\\0': '\0', "\\'": "'"}
# The calls that hand on words written somewhere else. Those words are
# marked with Words.key where they are written, which is where they are
# found. Each is a file and the call as it stands there. One that is no
# longer made is an error, so this cannot fall behind the code.
HANDED_ON = {
    ('Words.swift', 'Words.say(english, parts)'),
    ('Zones.swift', 'say(name)'),
}


def literal_end(source, i):
    """Where the string that opens at `i` ends: just past its closing quote,
    or past the end of its line if it has none. What is worked out inside
    it, between a backslash with a bracket and the bracket that closes it,
    may hold strings of its own."""
    i += 1
    while i < len(source) and source[i] not in '"\n':
        if source.startswith('\\(', i):
            i = worked_out_end(source, i + 2)
        elif source[i] == '\\':
            i += 2
        else:
            i += 1
    return min(i + 1, len(source))


def worked_out_end(source, i):
    """Where what is worked out inside a string ends, having begun at `i`:
    just past the bracket that closes it, or at the end of its line."""
    depth = 0
    while i < len(source) and source[i] != '\n':
        if source[i] == '"':
            i = literal_end(source, i)
            continue
        if source[i] == '(':
            depth += 1
        elif source[i] == ')':
            if depth == 0:
                return i + 1
            depth -= 1
        i += 1
    return i


def code(source, name):
    """The source less its comments, and the same again with what its strings
    hold blanked out. Both may speak of such calls without making them. The
    two are as long as each other, so a place in one is that place in the
    other."""
    kept = []
    bare = []
    i = 0
    while i < len(source):
        # Strings of these kinds are not told from the code around them
        # here. Inside a string of the usual kind, or a comment, the same
        # marks are only what that says.
        for mark in ('"""', '#"'):
            if source.startswith(mark, i) or (mark == '#"' and source[i] == '#' and source[i:].lstrip('#').startswith('"')):
                sys.exit('%s: text written with %s cannot be checked' % (name, mark))
        if source[i] == '"':
            # A string, in which two slashes are not a comment.
            end = literal_end(source, i)
            kept.append(source[i:end])
            bare.append(source[i] + ' ' * (end - i - 2) + source[end - 1] if end - i > 1 else source[i])
            i = end
        elif source.startswith('//', i):
            while i < len(source) and source[i] != '\n':
                i += 1
        elif source.startswith('/*', i):
            # Comments of this kind may hold more of their kind.
            depth = 1
            i += 2
            while i < len(source) and depth:
                if source.startswith('/*', i):
                    depth += 1
                    i += 2
                elif source.startswith('*/', i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
        else:
            kept.append(source[i])
            bare.append(source[i])
            i += 1
    return ''.join(kept), ''.join(bare)


def uses(text, bare, name):
    """Where the code hands words over: for each such call its kind, where it
    begins, and where what it is handed begins. `bare` is the code with its
    strings blanked out, and `text` with them as they are. Anything else done
    with those names stops the check: the words would go where they cannot be
    followed from here."""
    found = []
    for match in NAMED.finditer(bare):
        through = re.sub(r'\s+', '', match.group(1))
        before = bare[:match.start()].rstrip()
        if match.group(2) == 'key':
            # Many things have a key. Only that of Words marks words.
            if not through.endswith('Words.'):
                continue
        elif not through and re.search(r'(?<![A-Za-z0-9_])func$', before):
            # Where say is declared, not where it is called.
            continue
        kind = through + match.group(2)
        opening = re.match(r'\s*\(', bare[match.end():])
        if kind not in KINDS or before.endswith('.') or not opening:
            line = text[text.rfind('\n', 0, match.start()) + 1:].split('\n')[0].strip()
            sys.exit('%s: %s is used in a way that cannot be checked here, and has to be called as one of %s: %s'
                     % (name, kind, ', '.join(k + '(...)' for k in KINDS), line))
        found.append((kind, match.start(), match.end() + opening.end()))
    return found


def arguments(text, start):
    """What is handed to a call whose opening bracket ends at `start`, piece
    by piece, and where its closing bracket is. None if it has none."""
    pieces = []
    depth = 0
    piece = i = start
    while i < len(text):
        if text[i] == '"':
            i = literal_end(text, i)
            continue
        if text[i] in '([{':
            depth += 1
        elif text[i] in ')]}':
            if depth == 0:
                return pieces + [text[piece:i]], i
            depth -= 1
        elif text[i] == ',' and depth == 0:
            pieces.append(text[piece:i])
            piece = i + 1
        i += 1
    return None, len(text)


def english():
    """The English in the code, with the files each piece is said in."""
    found = {}
    handed_on = set()
    for path in sorted(glob.glob(os.path.join(REPO, 'Sources', 'DocLock', '*.swift'))):
        name = os.path.basename(path)
        text, bare = code(open(path, encoding='utf-8').read(), name)
        for kind, start, opening in uses(text, bare, name):
            pieces, end = arguments(text, opening)
            call = re.sub(r'\s+', ' ', text[start:end + 1])
            if (name, call) in HANDED_ON:
                handed_on.add((name, call))
                continue
            # One whole literal and nothing else: not two joined with a +, not
            # one with something worked out inside it, not one chosen from
            # two. Anything else would be looked up by words this cannot see.
            literal = LITERAL.fullmatch(pieces[0].strip()) if pieces else None
            tokens = TOKEN.findall(literal.group(1)) if literal else []
            if not tokens or '\\(' in tokens or '\\u' in tokens:
                sys.exit('%s: words to be translated must be one plain piece of text: %s' % (name, call))
            # As many parts as the words have places for, counting up to the
            # highest. Only say is handed its parts one by one: Words.say
            # takes them as a list, and Words.key marks words whose parts
            # come where they are said.
            places = max([int(place[1]) for place in PLACE.findall(literal.group(1))] or [0])
            parts = len(pieces) - 1
            if kind == 'say' and parts != places:
                sys.exit('%s: the words have places for %d parts and are handed %d: %s' % (name, places, parts, call))
            words = ''.join(ESCAPES.get(token, token) for token in tokens)
            found.setdefault(words, []).append(name)
    for name, call in sorted(HANDED_ON - handed_on):
        sys.exit('%s no longer has the call %s, which Scripts/strings.py lets pass' % (name, call))
    return found


def table(path):
    """A Localizable.strings file as a dictionary. plutil reads its format."""
    done = subprocess.run(['plutil', '-convert', 'json', '-o', '-', path], capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit('%s cannot be read: %s' % (os.path.relpath(path, REPO), (done.stdout + done.stderr).strip()))
    contents = json.loads(done.stdout)
    if not isinstance(contents, dict) or not all(isinstance(v, str) for v in contents.values()):
        sys.exit('%s is not a table of words' % os.path.relpath(path, REPO))
    return contents


def main():
    words = english()
    if '--list' in sys.argv:
        for text in sorted(words):
            print(json.dumps(text, ensure_ascii=False))
        return 0
    complete = '--complete' in sys.argv
    paths = sorted(glob.glob(os.path.join(REPO, 'Resources', '*.lproj', 'Localizable.strings')))
    errors = warnings = 0
    for path in paths:
        language = os.path.basename(os.path.dirname(path))[:-len('.lproj')]
        translations = table(path)
        for key, value in sorted(translations.items()):
            if key not in words:
                print('%s: says nothing the code says any more: "%s"' % (language, key))
                errors += 1
            elif not value.strip():
                print('%s: an empty translation of "%s"' % (language, key))
                errors += 1
            elif sorted(set(PLACE.findall(key))) != sorted(set(PLACE.findall(value))):
                print('%s: the places in "%s" are not those of its English, "%s"' % (language, value, key))
                errors += 1
        # English is what the code says, so its table need hold nothing.
        missing = [] if language == 'en' else sorted(set(words) - set(translations))
        if missing:
            print('%s: %d of %d not translated, and said in English%s' % (
                language, len(missing), len(words), ':' if complete else '; --complete lists them'))
            if complete:
                for key in missing:
                    print('    %s' % json.dumps(key, ensure_ascii=False))
                errors += 1
            else:
                warnings += 1
    if 'en' not in [os.path.basename(os.path.dirname(p))[:-len('.lproj')] for p in paths]:
        print('Resources/en.lproj/Localizable.strings is missing. Without it macOS may pick another language for English.')
        errors += 1
    print('%d languages, %d pieces of English: %s.' % (
        len(paths), len(words), 'failed' if errors else 'in order, with something left in English' if warnings else 'in order'))
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
