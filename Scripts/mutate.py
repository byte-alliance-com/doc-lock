#!/usr/bin/env python3
# Copyright 2026 Byte Alliance
# SPDX-License-Identifier: Apache-2.0
"""Checks that every condition in Doc Lock's logic is pinned down by a test.

Swift's coverage counts lines and regions, and has nothing finer: no branch
coverage and no MC/DC. So this asks the question MC/DC is there to answer in
another way. It changes one thing in a copy of the sources, builds the tests
against the copy and runs them. If no check fails, nothing tests what was
changed, and the change is said to have survived.

Two kinds of change are made:

  conditions  Each condition is made true, and made false, whatever it would
              have been: every clause of an if, guard or while, every operand
              of && and ||, every condition of ?: and every where clause.
              Also && for || and back, == for != and back, each comparison
              for its opposite, and each ! taken away. A condition whose two
              changes are both noticed has been shown to decide the outcome
              on its own, both ways round, which is what MC/DC asks for.

  values      Each comparison moved to take in, or leave out, the value it
              compares with, + for -, * for /, min for max, and true for
              false. These catch boundaries and sums that are off by a little.

Some changes cannot be noticed because they change nothing: which of two
equal things is sorted first, say. Those are listed, each with its reason, in
Scripts/mutation-allowed.txt. An entry there that no longer matches a change
that survives is an error, so the list cannot fall behind the code.

Only the logic is changed: the files with no AppKit in them. The tests are
built without the view tests, so nothing here needs a login session, and
without the tests of the layer that talks to macOS, which test none of the
logic and wait on other threads.
Nothing in the repository is touched; the copies are made in a temporary
folder. Works with the python3 that comes with the Xcode command line tools.

usage: Scripts/mutate.py [--list] [--jobs N] [File ...]

With file names (Zones, or Zones.swift) only those files are changed.
--list prints the changes without making them.
"""
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLOWED = os.path.join(REPO, 'Scripts', 'mutation-allowed.txt')
RESULTS = os.path.join(REPO, 'build', 'mutation')

# The files with no AppKit in them, which the tests are held to in full.
# build.sh has the same list, for coverage.
LOGIC = ['Geometry', 'RetryPolicy', 'Zones', 'ZoneLayoutStore', 'TapPolicy', 'DockGuard', 'Preferences',
         'DockKeeper', 'MenuModel', 'SnapTracker', 'SnapMemory', 'WindowSnapper', 'ZoneCanvasModel', 'ZoneEditorModel',
         'Words', 'Updates', 'Updater', 'Diagnostics', 'SetupModel', 'SettingsModel']
# The tests that are left out, and where Tests/main.swift calls each: those
# that draw, and those of the layer that talks to macOS.
LEFT_OUT = {'ViewTests.swift': 'runViewTests()\n', 'SystemTests.swift': 'runSystemTests()\n'}
# A test run takes under a second. One that takes this long is going round
# in circles, which counts as noticed.
TIMEOUT = 30

CONDITION, VALUE = 'condition', 'value'

SWAPS = [
    (r'&&', '||', 'and->or', CONDITION),
    (r'\|\|', '&&', 'or->and', CONDITION),
    (r'(?<![=!<>])==(?!=)', '!=', 'eq->ne', CONDITION),
    (r'!=(?!=)', '==', 'ne->eq', CONDITION),
    (r'(?<= )<=(?= )', '>', 'le->gt', CONDITION),
    (r'(?<= )>=(?= )', '<', 'ge->lt', CONDITION),
    (r'(?<= )<(?= )', '>=', 'lt->ge', CONDITION),
    (r'(?<= )>(?= )', '<=', 'gt->le', CONDITION),
    (r'(?<=[\s(,\[{])!(?=[A-Za-z_(.$])', '', 'drop-not', CONDITION),
    (r'(?<= )<=(?= )', '<', 'le->lt', VALUE),
    (r'(?<= )>=(?= )', '>', 'ge->gt', VALUE),
    (r'(?<= )<(?= )', '<=', 'lt->le', VALUE),
    (r'(?<= )>(?= )', '>=', 'gt->ge', VALUE),
    (r'\btrue\b', 'false', 'true->false', VALUE),
    (r'\bfalse\b', 'true', 'false->true', VALUE),
    (r'(?<= )\+(?= )', '-', 'plus->minus', VALUE),
    (r'(?<= )-(?= )', '+', 'minus->plus', VALUE),
    (r'(?<= )\*(?= )', '/', 'times->over', VALUE),
    (r'(?<= )/(?= )', '*', 'over->times', VALUE),
    (r'\+=', '-=', 'add->subtract', VALUE),
    (r'-=', '+=', 'subtract->add', VALUE),
    (r'\bmin\(', 'max(', 'min->max', VALUE),
    (r'\bmax\(', 'min(', 'max->min', VALUE),
]

OPENERS, CLOSERS = '([{', ')]}'


def mask(text):
    """The text with comments and the insides of strings blanked out, at the same length."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if text.startswith('//', i):
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i))
            i = j
        elif text.startswith('/*', i):
            j = text.find('*/', i)
            j = n if j < 0 else j + 2
            out.append(re.sub(r'[^\n]', ' ', text[i:j]))
            i = j
        elif c == '"':
            j = i + 1
            depth = 0
            while j < n:
                if text[j] == '\\' and j + 1 < n:
                    if text[j + 1] == '(':
                        depth += 1
                    j += 2
                    continue
                if depth and text[j] == '(':
                    depth += 1
                elif depth and text[j] == ')':
                    depth -= 1
                elif not depth and text[j] == '"':
                    break
                j += 1
            out.append('"' + re.sub(r'[^\n]', ' ', text[i + 1:j]) + '"')
            i = j + 1
        else:
            out.append(c)
            i += 1
    return ''.join(out)


def is_word(masked, i):
    return 0 <= i < len(masked) and (masked[i].isalnum() or masked[i] == '_')


def ends_with_word(masked, j, words):
    """Whether one of `words` ends just before offset j."""
    for word in words:
        k = j - len(word)
        if k >= 0 and masked.startswith(word, k) and not is_word(masked, k - 1) and not is_word(masked, j):
            return True
    return False


def left_edge(masked, i, floor, through_logic=False):
    """Where the operand that ends at offset i begins, looking back no further than `floor`."""
    depth = 0
    j = i
    while j > floor:
        c = masked[j - 1]
        if c in CLOSERS:
            depth += 1
        elif c in OPENERS:
            if depth == 0:
                break
            depth -= 1
        elif depth == 0:
            before = masked[j - 2] if j >= 2 else ' '
            after = masked[j] if j < len(masked) else ' '
            if c == ',' or c == ':':
                break
            # An operand that begins its line begins there.
            if c == '\n' and masked[j:i].strip():
                break
            if not through_logic and masked[j - 2:j] in ('&&', '||'):
                break
            # An assignment, but not the = of ==, !=, <= or >=.
            if c == '=' and before not in '=!<>' and after != '=':
                break
            # The ? of ?: has a space either side; that of a?.b and a ?? b has not.
            if c == '?' and before == ' ' and after == ' ':
                break
            if ends_with_word(masked, j, ('return', 'if', 'guard', 'while', 'where', 'in', 'else')):
                break
        j -= 1
    return j


def right_edge(masked, i, ceiling, in_header, through_logic=False):
    """Where the operand that begins at offset i ends, looking no further than `ceiling`."""
    depth = 0
    j = i
    while j < ceiling:
        c = masked[j]
        if c in OPENERS:
            # In the conditions of a statement a brace opens the body. Elsewhere
            # it opens a closure handed to whatever came before it.
            if c == '{' and depth == 0 and in_header:
                break
            depth += 1
        elif c in CLOSERS:
            if depth == 0:
                break
            depth -= 1
        elif depth == 0:
            before = masked[j - 1] if j >= 1 else ' '
            after = masked[j + 1] if j + 1 < len(masked) else ' '
            if c == ',' or c == ':':
                break
            if c == '\n':
                # A line that begins with a member, as in a chain of calls, goes on.
                rest = masked[j + 1:j + 200].lstrip()
                if not rest.startswith('.') or rest.startswith('..'):
                    break
            if not through_logic and masked[j:j + 2] in ('&&', '||'):
                break
            if c == '?' and before == ' ' and after == ' ':
                break
            if masked.startswith('else', j) and not is_word(masked, j - 1) and not is_word(masked, j + 4):
                break
        j += 1
    return j


def trimmed(masked, a, b):
    text = masked[a:b]
    return a + len(text) - len(text.lstrip()), b - (len(text) - len(text.rstrip()))


def has_logic(masked, a, b):
    """Whether && or || joins operands directly between a and b, not inside brackets."""
    depth = 0
    for j in range(a, b):
        c = masked[j]
        if c in OPENERS:
            depth += 1
        elif c in CLOSERS:
            depth -= 1
        elif depth == 0 and masked[j:j + 2] in ('&&', '||'):
            return True
    return False


def headers(masked):
    """The conditions of each if, guard and while, as (start, end, [clauses])."""
    found = []
    for m in re.finditer(r'(?m)^[ \t]*(?:\} else )?(guard|if|while)\b', masked):
        keyword = m.group(1)
        i = m.end()
        depth = 0
        start = i
        clauses = []
        end = None
        while i < len(masked):
            c = masked[i]
            if c in '([':
                depth += 1
            elif c in ')]':
                depth -= 1
            elif c == '{':
                if depth == 0:
                    end = i
                    break
                depth += 1
            elif c == '}':
                depth -= 1
            elif c == ',' and depth == 0:
                clauses.append((start, i))
                start = i + 1
            elif depth == 0 and keyword == 'guard' and masked.startswith('else', i) \
                    and not is_word(masked, i - 1) and not is_word(masked, i + 4):
                end = i
                break
            i += 1
        if end is None:
            continue
        clauses.append((start, end))
        found.append((m.end(), end, clauses))
    return found


def where_clauses(masked):
    """Each where clause of a for or a case, as (start, end)."""
    found = []
    for m in re.finditer(r'\bwhere\b', masked):
        line_start = masked.rfind('\n', 0, m.start()) + 1
        line = masked[line_start:m.start()].lstrip()
        # The patterns of a case may be listed over several lines, each but
        # the last ending in a comma. The case begins with the first of them.
        while not re.match(r'(for|case|default)\b', line) and masked[:line_start].rstrip().endswith(','):
            line_start = masked.rfind('\n', 0, len(masked[:line_start].rstrip())) + 1
            line = masked[line_start:m.start()].lstrip()
        if not re.match(r'(for|case|default)\b', line):
            continue
        end = right_edge(masked, m.end(), len(masked), in_header=True, through_logic=True)
        found.append((m.end(), end))
    return found


def sites(masked):
    """Every condition that can be made true or false: (start, end, label)."""
    found = {}

    def add(a, b, label):
        a, b = trimmed(masked, a, b)
        if a < b and masked[a:b] not in ('true', 'false'):
            found.setdefault((a, b), label)

    statement = headers(masked)
    wheres = where_clauses(masked)
    regions = [(a, b) for a, b, _ in statement] + wheres

    for _, _, clauses in statement:
        for a, b in clauses:
            if not re.match(r'\s*(let|var|case)\b', masked[a:b]):
                add(a, b, 'clause')
    for a, b in wheres:
        add(a, b, 'where')
    for m in re.finditer(r'&&|\|\|', masked):
        region = next(((a, b) for a, b in regions if a <= m.start() < b), None)
        floor, ceiling = region or (0, len(masked))
        add(left_edge(masked, m.start(), floor), m.start(), 'operand')
        add(m.end(), right_edge(masked, m.end(), ceiling, in_header=region is not None), 'operand')
    for m in re.finditer(r'(?<= )\?(?= )', masked):
        a = left_edge(masked, m.start(), 0, through_logic=True)
        if not has_logic(masked, a, m.start()):
            add(a, m.start(), 'ternary')
    return sorted((a, b, label) for (a, b), label in found.items())


def mutants_for(name, text):
    masked = mask(text)
    lines = text.splitlines()
    found = []
    for pattern, replacement, label, kind in SWAPS:
        for m in re.finditer(pattern, masked):
            found.append((m.start(), m.end(), replacement, label, kind))
    for a, b, label in sites(masked):
        for value in ('true', 'false'):
            found.append((a, b, value, '%s->%s' % (label, value), CONDITION))
    result = []
    seen = {}
    for a, b, replacement, label, kind in sorted(found):
        line = text.count('\n', 0, a) + 1
        source = lines[line - 1].strip()
        # Which of its kind on the line this is, counting from 1.
        key = (label, line)
        seen[key] = seen.get(key, 0) + 1
        result.append({'file': name, 'line': line, 'label': label, 'kind': kind, 'nth': seen[key],
                       'start': a, 'end': b, 'was': text[a:b], 'now': replacement, 'source': source})
    return result


# MARK: The changes that are allowed to survive

def read_allowed():
    """Entries of mutation-allowed.txt, by (file, label, nth, source line)."""
    entries = {}
    if not os.path.exists(ALLOWED):
        return entries
    header = None
    record = {}

    def close(number):
        if header is None:
            return
        if 'line' not in record or not record.get('why'):
            sys.exit('%s:%d: the entry for %s needs a line: and a why:' % (ALLOWED, number, ' | '.join(header)))
        entries[(header[0], header[1], int(header[2]), record['line'])] = record['why']

    number = 0
    for number, raw in enumerate(open(ALLOWED, encoding='utf-8').read().splitlines(), 1):
        if not raw.strip() or raw.startswith('#'):
            continue
        if not raw.startswith(' '):
            close(number)
            header = [part.strip() for part in raw.split(' | ')]
            if len(header) != 3 or not header[2].isdigit():
                sys.exit('%s:%d: expected "File.swift | change | which on the line"' % (ALLOWED, number))
            record = {}
        elif raw.strip().startswith('line:'):
            record['line'] = raw.split('line:', 1)[1].strip()
        elif raw.strip().startswith('why:'):
            record['why'] = raw.split('why:', 1)[1].strip()
        elif 'why' in record:
            record['why'] += ' ' + raw.strip()
        else:
            sys.exit('%s:%d: expected line: or why:' % (ALLOWED, number))
    close(number)
    return entries


def allowed_key(mutant):
    return (mutant['file'] + '.swift', mutant['label'], mutant['nth'], mutant['source'])


# MARK: Building and running

def prepare(work):
    os.makedirs(os.path.join(work, 'Sources'))
    os.makedirs(os.path.join(work, 'Tests'))
    for f in sorted(os.listdir(os.path.join(REPO, 'Sources/DocLock'))):
        if f.endswith('.swift') and f != 'main.swift':
            shutil.copy(os.path.join(REPO, 'Sources/DocLock', f), os.path.join(work, 'Sources', f))
    for f in sorted(os.listdir(os.path.join(REPO, 'Tests'))):
        if f.endswith('.swift') and f not in LEFT_OUT:
            text = open(os.path.join(REPO, 'Tests', f), encoding='utf-8').read()
            if f == 'main.swift':
                for call in LEFT_OUT.values():
                    if call not in text:
                        sys.exit('Tests/main.swift no longer calls %s, which this leaves out' % call.strip())
                    text = text.replace(call, '')
            open(os.path.join(work, 'Tests', f), 'w', encoding='utf-8').write(text)


def build_and_test(work):
    sources = sorted(os.path.join(work, 'Sources', f) for f in os.listdir(os.path.join(work, 'Sources')))
    tests = sorted(os.path.join(work, 'Tests', f) for f in os.listdir(os.path.join(work, 'Tests')))
    # Not "tests": on a disk that ignores case that is the Tests folder.
    binary = os.path.join(work, 'run-tests')
    build = subprocess.run(['swiftc', '-swift-version', '5', '-target', os.uname().machine + '-apple-macos14.0']
                           + sources + tests + ['-o', binary], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           universal_newlines=True)
    if build.returncode != 0:
        errors = [line for line in build.stderr.splitlines() if 'error:' in line]
        return 'invalid', errors[:1] or build.stderr.strip().splitlines()[:1]
    try:
        run = subprocess.run([binary], stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True,
                             timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        return 'killed', ['went round in circles']
    if run.returncode == 0:
        return 'survived', []
    fails = [line for line in run.stdout.splitlines() if line.startswith('FAIL')]
    return 'killed', fails[:1] or ['stopped with %d' % run.returncode]


def run_one(job):
    root, mutant, original = job
    work = os.path.join(root, 'w%d' % os.getpid())
    if not os.path.exists(work):
        shutil.copytree(os.path.join(root, 'base'), work, ignore=shutil.ignore_patterns('run-tests'))
    path = os.path.join(work, 'Sources', mutant['file'] + '.swift')
    changed = original[:mutant['start']] + mutant['now'] + original[mutant['end']:]
    open(path, 'w', encoding='utf-8').write(changed)
    try:
        status, detail = build_and_test(work)
    finally:
        open(path, 'w', encoding='utf-8').write(original)
    return dict(mutant, status=status, detail=detail)


def describe(mutant):
    return '%s.swift:%d  %s  [%s -> %s]\n      %s' % (
        mutant['file'], mutant['line'], mutant['label'], mutant['was'], mutant['now'] or 'nothing', mutant['source'])


def main():
    args = sys.argv[1:]
    listing = '--list' in args
    jobs = max(2, (os.cpu_count() or 4) * 2 // 3)
    if '--jobs' in args:
        jobs = int(args[args.index('--jobs') + 1])
        del args[args.index('--jobs'):args.index('--jobs') + 2]
    files = [a[:-6] if a.endswith('.swift') else a for a in args if not a.startswith('--')] or LOGIC
    for f in files:
        if f not in LOGIC:
            sys.exit('%s is not one of the logic files: %s' % (f, ', '.join(LOGIC)))

    originals = {f: open(os.path.join(REPO, 'Sources/DocLock', f + '.swift'), encoding='utf-8').read() for f in files}
    mutants = [m for f in files for m in mutants_for(f, originals[f])]
    if listing:
        for m in mutants:
            print(describe(m))
        print('%d changes in %d files' % (len(mutants), len(files)))
        return

    allowed = {key: why for key, why in read_allowed().items() if key[0][:-6] in files}
    root = tempfile.mkdtemp(prefix='doclock-mutate-')
    try:
        base = os.path.join(root, 'base')
        prepare(base)
        status, detail = build_and_test(base)
        if status != 'survived':
            sys.exit('The tests do not pass as things are (%s): %s' % (status, ' '.join(detail)))
        print('%d changes to %d files, %d at a time…' % (len(mutants), len(files), jobs), flush=True)
        results = []
        with concurrent.futures.ProcessPoolExecutor(jobs) as pool:
            work = [(root, m, originals[m['file']]) for m in mutants]
            for done, result in enumerate(pool.map(run_one, work, chunksize=1), 1):
                results.append(result)
                if done % 100 == 0:
                    print('  %d of %d' % (done, len(mutants)), flush=True)
    finally:
        shutil.rmtree(root, ignore_errors=True)

    os.makedirs(RESULTS, exist_ok=True)
    json.dump(results, open(os.path.join(RESULTS, 'results.json'), 'w'), indent=1)

    survived = [r for r in results if r['status'] == 'survived']
    excused = [r for r in survived if allowed_key(r) in allowed]
    unexplained = [r for r in survived if allowed_key(r) not in allowed]
    stale = sorted(set(allowed) - {allowed_key(r) for r in survived})

    print()
    print('%-22s %21s %21s' % ('', 'conditions', 'values'))
    print('%-22s %10s %10s %10s %10s' % ('File', 'noticed', 'of', 'noticed', 'of'))
    totals = {}
    for f in files + ['TOTAL']:
        row = []
        for kind in (CONDITION, VALUE):
            mine = [r for r in results if (f == 'TOTAL' or r['file'] == f) and r['kind'] == kind
                    and r['status'] != 'invalid' and allowed_key(r) not in allowed]
            row += [sum(r['status'] == 'killed' for r in mine), len(mine)]
        totals[f] = row
        print('%-22s %10d %10d %10d %10d' % ((f if f == 'TOTAL' else f + '.swift',) + tuple(row)))
    invalid = sum(r['status'] == 'invalid' for r in results)
    print()
    print('%d changes made. %d would not compile and count for nothing. %d cannot be noticed, for the reasons '
          'given in Scripts/mutation-allowed.txt.' % (len(results), invalid, len(excused)))

    if unexplained:
        print()
        print('%d changes that no test noticed:' % len(unexplained))
        for r in unexplained:
            print()
            print('  ' + describe(r))
            print('      to allow it: %s.swift | %s | %d' % (r['file'], r['label'], r['nth']))
    if stale:
        print()
        print('%d entries in Scripts/mutation-allowed.txt match nothing that survives any more:' % len(stale))
        for file, label, nth, line in stale:
            print('  %s | %s | %d\n      %s' % (file, label, nth, line))
    if unexplained or stale:
        sys.exit(1)
    noticed, of = totals['TOTAL'][0] + totals['TOTAL'][2], totals['TOTAL'][1] + totals['TOTAL'][3]
    print('Every change that can be noticed was: %d of %d.' % (noticed, of))


if __name__ == '__main__':
    main()
