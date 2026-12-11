#!/usr/bin/env python3
"""Lightweight documentation drift, link, privacy and Package.swift exclusion guard."""
import argparse
import re
import sys
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]

LINE_LIMITS = {
    'AGENTS.md': 80,
    'DESIGN.md': 150,
    'CONTEXT.md': 80,
}

PRIVACY_PATTERNS = (
    (re.compile(r'[A-Za-z0-9._%+-]+@(?:qq|163|126|gmail|icloud|me|outlook|hotmail|foxmail|sina)\.[a-z]{2,}', re.I),
     'personal email address'),
    (re.compile(r'DEVELOPMENT_TEAM\s*=\s*(?!X{10}\b)[A-Z0-9]{10}\b'),
     'non-placeholder DEVELOPMENT_TEAM'),
    (re.compile(r'(?:Personal Team|Team\s*为)\s*`?(?!X{10}\b)(?=[A-Z0-9]*\d)(?=[A-Z0-9]*[A-Z])[A-Z0-9]{10}`?\b'),
     'personal Apple Team ID'),
    (re.compile(r'profile\s*(?:为|:)\s*`?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}`?'),
     'provisioning profile UUID'),
    (re.compile(r'https?://[^\s)"\']*(?:claude\.ai/artifacts|claude\.site|open-artifacts\.|open-design\.|workers\.dev)', re.I),
     'private service URL'),
    (re.compile(r'\b(?:sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}|lin_api_[A-Za-z0-9]{20,})\b'),
     'possible API secret/token'),
)

DOC_DRIFT_PATTERNS = (
    (re.compile(r'\bopendesign\b', re.I), 'stale OpenDesign reference'),
    (re.compile(r'第四[四五六七]轮|第四十[四五六七]轮'), 'obsolete round heading/wording'),
    (re.compile(r'V42-DELIVERY'), 'broken legacy delivery link'),
    (re.compile(r'现在／我／问余白|账本\s*/\s*洞察\s*/\s*我|现在\s*/\s*账本\s*/\s*余白'), 'obsolete navigation structure'),
    (re.compile(r'会回来的账单'), 'obsolete fixed-flow term (use 固定收支)'),
)

FENCE_RE = re.compile(r'```.*?```', re.S)
INLINE_CODE_RE = re.compile(r'`[^`\n]*`')
MD_LINK_RE = re.compile(r'!?\[[^\]]*\]\(([^)]+)\)')
HTML_SRC_RE = re.compile(r'<img\b[^>]*\bsrc=["\']([^"\']+)["\']', re.I)


def iter_docs(root: Path):
    skip = {'.git', '.build', '.swiftpm', 'build', 'DerivedData', '.claude', '.agents'}
    for path in sorted(root.rglob('*.md')):
        rel = path.relative_to(root)
        if skip.intersection(rel.parts):
            continue
        yield path


def strip_code(text: str) -> str:
    text = FENCE_RE.sub(lambda m: '\n' * m[0].count('\n'), text)
    return INLINE_CODE_RE.sub(lambda m: ' ' * len(m[0]), text)


def check_line_limits(root: Path):
    errors = []
    for rel, limit in LINE_LIMITS.items():
        path = root / rel
        if not path.exists():
            errors.append(f'{rel}: required governance document is missing')
            continue
        count = len(path.read_text().splitlines())
        if count > limit:
            errors.append(f'{rel}: {count} lines exceeds limit of {limit}')
    return errors


def check_links(root: Path):
    errors = []
    for path in iter_docs(root):
        rel = path.relative_to(root)
        cleaned = strip_code(path.read_text())
        for regex in (MD_LINK_RE, HTML_SRC_RE):
            for match in regex.finditer(cleaned):
                raw = match.group(1).strip().split()[0].strip('<>')
                if not raw or raw.startswith(('#', 'http://', 'https://', 'mailto:')):
                    continue
                target_part = unquote(raw.split('#', 1)[0].split('?', 1)[0])
                if not target_part:
                    continue
                resolved = (path.parent / target_part).resolve()
                if not resolved.exists():
                    line = cleaned.count('\n', 0, match.start()) + 1
                    errors.append(f'{rel}:{line}: broken local link -> {raw}')
    return errors


def check_privacy_and_drift(root: Path):
    errors = []
    doc_paths = list(iter_docs(root))
    extra_paths = []
    for folder in ('Config', '.github/workflows'):
        base = root / folder
        if base.exists():
            extra_paths.extend(sorted(p for p in base.rglob('*') if p.is_file()))

    for path in doc_paths + extra_paths:
        rel = path.relative_to(root)
        text = path.read_text()
        for pattern, reason in PRIVACY_PATTERNS:
            for match in pattern.finditer(text):
                line = text.count('\n', 0, match.start()) + 1
                errors.append(f'{rel}:{line}: public-repo privacy guard ({reason})')
        if path.suffix == '.md':
            for pattern, reason in DOC_DRIFT_PATTERNS:
                if rel.as_posix() == 'CONTEXT.md' and pattern.pattern == '会回来的账单':
                    continue
                for match in pattern.finditer(text):
                    line = text.count('\n', 0, match.start()) + 1
                    errors.append(f'{rel}:{line}: doc drift ({reason})')
        else:
            if re.search(r'\bopendesign\b', text, re.I):
                errors.append(f'{rel}: stale OpenDesign reference')
    return errors


def parse_package_targets(package_text: str):
    """Extract target name, path, and exclude entries from Package.swift."""
    targets = []
    for match in re.finditer(r'\.(target|executableTarget|testTarget)\s*\(', package_text):
        kind = match.group(1)
        start = match.end()
        depth, end = 1, start
        while end < len(package_text) and depth:
            depth += (package_text[end] == '(') - (package_text[end] == ')')
            end += 1
        body = package_text[start:end - 1]
        name_match = re.search(r'\bname\s*:\s*"([^"]+)"', body)
        if not name_match:
            continue
        name = name_match.group(1)
        path_match = re.search(r'\bpath\s*:\s*"([^"]+)"', body)
        default_dir = 'Tests' if kind == 'testTarget' else 'Sources'
        target_path = path_match.group(1) if path_match else f'{default_dir}/{name}'
        excludes = []
        excl_match = re.search(r'\bexclude\s*:\s*\[([^\]]*)\]', body, re.S)
        if excl_match:
            excludes = re.findall(r'"([^"]+)"', excl_match.group(1))
        targets.append((name, target_path, excludes))
    return targets


def check_package_exclusions(root: Path):
    pkg = root / 'Package.swift'
    if not pkg.exists():
        return ['Package.swift: missing']
    errors = []
    for name, target_path, excludes in parse_package_targets(pkg.read_text()):
        base = root / target_path
        if not base.exists():
            continue
        exclude_set = set(excludes)
        for md in sorted(base.rglob('*.md')):
            rel = md.relative_to(base).as_posix()
            if rel not in exclude_set:
                errors.append(f'Package.swift: target {name} missing exclude entry "{rel}"')
        for entry in excludes:
            if not (base / entry).exists():
                errors.append(f'Package.swift: target {name} excludes missing path "{entry}"')
    return errors


def check_all(root: Path):
    return (
        check_line_limits(root)
        + check_links(root)
        + check_privacy_and_drift(root)
        + check_package_exclusions(root)
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    args = parser.parse_args()
    errors = check_all(args.root.resolve())
    if errors:
        print('\n'.join(errors))
        raise SystemExit(1)
    print('Docs & governance check: PASS (line limits, links, privacy, drift, Package.swift excludes)')


if __name__ == '__main__':
    main()
