#!/usr/bin/env python3
"""Report production Dart size, clone candidates, and feature dependencies."""
import argparse
import json
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / 'apps/client/lib'
BASELINE = ROOT / 'docs/code-metrics-baseline.json'
DIRECTIVE = re.compile(r'^\s*(?:import|export)\s+([^;]+);', re.MULTILINE)
URI = re.compile(r'''['"]([^'"]+)['"]''')
PLATFORM = re.compile(r'\b(?:Platform\.|defaultTargetPlatform\b|TargetPlatform\.)')


def normalized(line):
    line = re.sub(r'''(['"])(?:\\.|(?!\1).)*\1''', 'STR', line)
    line = re.sub(r'\b\d+(?:\.\d+)?\b', 'NUM', line)
    return re.sub(r'\b_\w+', 'PRIVATE', line)


def feature(path):
    return path.parts[1] if len(path.parts) >= 3 and path.parts[0] == 'features' else None


def dependency_targets(source, text, known_files):
    for directive in DIRECTIVE.findall(text):
        for uri in URI.findall(directive):
            if uri.startswith('package:reelnest/'):
                target = LIB / uri.removeprefix('package:reelnest/')
            elif uri.startswith('.') or ':' not in uri:
                target = LIB / source.parent / uri
            else:
                continue
            target = target.resolve()
            if target in known_files:
                yield target.relative_to(LIB)


def measure():
    texts = {path.relative_to(LIB): path.read_text(encoding='utf-8')
             for path in sorted(LIB.rglob('*.dart'))}
    known_files = {LIB / path for path in texts}
    sizes = {}
    blocks = defaultdict(list)
    dependencies = Counter()
    presentation_edges = set()
    platform_files = []
    for path, text in texts.items():
        lines = text.splitlines()
        sizes[path.as_posix()] = len(lines)
        owner = feature(path)
        rows = [(index, normalized(line.strip())) for index, line in enumerate(lines, 1)
                if line.strip() and not line.lstrip().startswith(('//', 'import ', 'export '))]
        for offset in range(len(rows) - 9):
            window = rows[offset:offset + 10]
            key = tuple(value for _, value in window)
            if len(set(key)) >= 6:
                blocks[key].append((path, window[0][0], window[-1][0]))
        if owner and PLATFORM.search(text):
            platform_files.append(path.as_posix())
        for target in set(dependency_targets(path, text, known_files)):
            destination = feature(target)
            if owner and destination and owner != destination:
                dependencies[owner, destination] += 1
            if (owner and path.parts[2] in {'domain', 'application', 'data'}
                    and destination and target.parts[2] == 'presentation'):
                presentation_edges.add(f'{path.as_posix()} -> {target.as_posix()}')

    secondary = set()
    cross_file = set()
    for matches in blocks.values():
        across_files = len({path for path, _, _ in matches}) > 1
        for path, start, end in matches[1:]:
            candidate_lines = {(path, line) for line in range(start, end + 1)}
            secondary.update(candidate_lines)
            if across_files:
                cross_file.update(candidate_lines)

    total = sum(sizes.values())
    return {
        'production_files': len(sizes),
        'production_lines': total,
        'duplicate_lines': len(secondary),
        'cross_file_duplicate_lines': len(cross_file),
        'duplicate_percent': round(100 * len(secondary) / total, 2) if total else 0,
        'large_files': {path: size for path, size in sizes.items() if size >= 500},
        'module_dependencies': {f'{a}->{b}': count for (a, b), count in sorted(dependencies.items())},
        'bidirectional_dependencies': [f'{a}<->{b}' for a, b in sorted(dependencies)
                                       if a < b and (b, a) in dependencies],
        'dependencies_on_presentation': sorted(presentation_edges),
        'feature_platform_references': platform_files,
    }


def print_report(current, baseline):
    print('### ReelNest Dart code metrics\n')
    for key, label in (
        ('production_files', 'Production Dart files'),
        ('production_lines', 'Production Dart lines'),
        ('duplicate_lines', 'Potential duplicate lines'),
        ('duplicate_percent', 'Potential duplicate percentage points'),
        ('cross_file_duplicate_lines', 'Potential duplicate lines across files'),
    ):
        value = current[key]
        previous = baseline[key]
        print(f'- {label}: {value} ({value - previous:+.2f} vs baseline)' if isinstance(value, float)
              else f'- {label}: {value:,} ({value - previous:+,} vs baseline)')
    for key, label in (
        ('bidirectional_dependencies', 'Bidirectional feature pairs'),
        ('dependencies_on_presentation', 'Feature business-layer references to presentation'),
        ('feature_platform_references', 'Feature files mentioning platform APIs'),
    ):
        before, after = set(baseline[key]), set(current[key])
        print(f'- {label}: {len(after)} ({len(after) - len(before):+} vs baseline)')
        for entry in sorted(after - before):
            print(f'  - Added `{entry}`')
        for entry in sorted(before - after):
            print(f'  - Removed `{entry}`')
    print('\nFeature dependency changes against baseline')
    before, after = baseline['module_dependencies'], current['module_dependencies']
    for edge in sorted(before.keys() | after.keys()):
        old, new = before.get(edge, 0), after.get(edge, 0)
        if old != new:
            print(f'- `{edge}` {old} → {new}')
    print('\nFiles with at least 1,000 lines')
    for path, size in sorted(current['large_files'].items(), key=lambda item: -item[1]):
        if size >= 1000:
            print(f'- `{path}` {size:,}')
    for path, size in current['large_files'].items():
        if path not in baseline['large_files'] and size < 1000:
            print(f'- Newly at 500 lines or more `{path}` {size:,}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--json', action='store_true', help='Print the current snapshot as JSON')
    parser.add_argument('--baseline', type=Path, default=BASELINE, help='Baseline for the text report')
    args = parser.parse_args()
    current = measure()
    if args.json:
        print(json.dumps(current, ensure_ascii=False, indent=2))
    else:
        print_report(current, json.loads(args.baseline.read_text(encoding='utf-8')))


if __name__ == '__main__':
    main()
