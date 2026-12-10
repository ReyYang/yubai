#!/usr/bin/env python3
"""High-signal SwiftUI crash, color/cornerRadius, vocabulary, token-sync and public-repo leak guard."""
import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', re.S)
PRESENTATION = re.compile(
    r'\.(?:sheet|dsSheet|fullScreenCover|popover|confirmationDialog|alert|navigationDestination'
    r'|surfacePresentations|surfaceNavigation)\s*\('
    r'|\.modifier\(\s*(?:FixedFlowStopConfirmation|AppErrorPresenter)\s*\('
)
PRESENTATION_FREE_TYPES = {'BillRowMenuModifier', 'CategoryPicker', 'WishlistCooldownCards', 'ProfileChatEntry'}
ROW_TYPE = re.compile(r'(?:Row|Rows|Card|Cards|Chip|Chips|Pill|Field|Menu|Link|Button)$')
DEPRECATED_CORNER_RADIUS = re.compile(r'\.cornerRadius\s*\(')
RAW_COLOR = re.compile(
    r'\b(?:(?:SwiftUI\.)?Color\s*\(\s*(?:\.[A-Za-z]+\s*,\s*)?(?:red|hex)\s*:'
    r'|(?:UIKit\.)?UIColor\s*\(\s*red\s*:)'
)
TOKEN_COLOR_FILES = ('Tokens/DSTheme.swift', 'Tokens/YubaiColor.swift', 'Tokens/YubaiShadow.swift')
BRAND_COLOR_TYPES = {'DSBrandCatalog'}
OLD_NAMES = (
    '我的消费观', '常记的几笔', '进出记录', '藏起来的', '分一分', '一个个分',
    '按对方分', '余白想这样改', '整理好了', '待处理', '存着不动', '备用金',
)
REMOVED_COPY = ('日均', '年付每月先留')
SENSITIVE_PATTERNS = (
    (re.compile(r'[A-Za-z0-9._%+-]+@(?:qq|163|126|gmail|icloud|me|outlook|hotmail|foxmail|sina)\.[a-z]{2,}', re.I),
     'personal email address in public source'),
    (re.compile(r'\b(?:sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}|lin_api_[A-Za-z0-9]{20,})\b'),
     'possible API token/secret in public source'),
    (re.compile(r'https?://[^\s"\']*(?:claude\.ai/artifacts|claude\.site|open-artifacts\.|open-design\.|workers\.dev)', re.I),
     'private service URL in public source'),
)


def masks(source):
    """Strip comments & strings for code checks; retain strings for literal checks."""
    def blank(match):
        return ''.join('\n' if ch == '\n' else ' ' for ch in match[0])
    code = TOKEN.sub(blank, source)
    literals = TOKEN.sub(lambda m: m[0] if m[0].startswith('"') else blank(m), source)
    return code, literals


def brace_end(code, opening):
    depth, end = 1, opening + 1
    while end < len(code) and depth:
        depth += (code[end] == '{') - (code[end] == '}')
        end += 1
    return end


def color_exempt_ranges(code):
    """Exempt #Preview blocks and fixed-flow brand data color mapping types."""
    ranges = []
    for match in re.finditer(r'#Preview\b[^{]*\{', code):
        ranges.append((match.start(), brace_end(code, match.end() - 1)))
    for decl in re.finditer(r'\b(?:enum|struct|class)\s+(\w+)[^{]*\{', code):
        if decl[1] in BRAND_COLOR_TYPES:
            ranges.append((decl.start(), brace_end(code, decl.end() - 1)))
    return ranges


def row_presentations(name, code):
    """Forbid presentation modifiers inside reusable row types and lazy row builders."""
    ranges = []
    for decl in re.finditer(r'\b(?:struct|class)\s+(\w+)[^{]*\{', code):
        owner = decl[1]
        if ROW_TYPE.search(owner) or owner in PRESENTATION_FREE_TYPES:
            ranges.append((decl.end(), brace_end(code, decl.end() - 1), owner))
    for builder in re.finditer(
        r'\b(?:List|ForEach|LazyVStack|LazyHStack|LazyVGrid|LazyHGrid|CardRows|NativeCardRows)\s*(?:\([^{}]*\))?\s*\{',
        code,
    ):
        ranges.append((builder.end(), brace_end(code, builder.end() - 1), 'dynamic row builder'))
    found = []
    for match in PRESENTATION.finditer(code):
        owner = next((o for s, e, o in ranges if s <= match.start() < e), None)
        if owner:
            line = code.count('\n', 0, match.start()) + 1
            found.append(f'{name}:{line}: presentation in {owner}: hoist state and presenter to a stable surface')
    return found


def hardcoded_colors(name, code):
    """Reject hardcoded Color(red:)/Color(hex:)/UIColor(red:) outside token & brand-data exemptions."""
    if name.endswith(TOKEN_COLOR_FILES):
        return []
    exempt = color_exempt_ranges(code)
    found = []
    for match in RAW_COLOR.finditer(code):
        if any(s <= match.start() < e for s, e in exempt):
            continue
        line = code.count('\n', 0, match.start()) + 1
        found.append(f'{name}:{line}: hardcoded color: use DS.Color.* token (exempt: #Preview, system/clear, tokens, DSBrandCatalog)')
    return found


def violations(name, source):
    code, literals = masks(source)
    found = row_presentations(name, code) + hardcoded_colors(name, code)

    def reject(pattern, reason, text=literals):
        for match in re.finditer(pattern, text):
            line = text.count('\n', 0, match.start()) + 1
            found.append(f'{name}:{line}: {reason}')

    reject(DEPRECATED_CORNER_RADIUS, 'deprecated .cornerRadius(): use .clipShape(.rect(..., style: .continuous))', text=code)
    reject(r'(?i)\bopendesign\b', 'stale OpenDesign reference')
    for pattern, reason in SENSITIVE_PATTERNS:
        reject(pattern, reason)
    for word in OLD_NAMES:
        reject(re.escape(word), f'obsolete UI term: {word}')
    for word in REMOVED_COPY:
        reject(re.escape(word), f'removed visible copy: {word}')
    return found


def self_test():
    # Crash guard: presentations inside dynamic rows / row types stay rejected.
    for mod in ('sheet', 'dsSheet', 'fullScreenCover', 'popover', 'confirmationDialog', 'alert', 'navigationDestination'):
        assert violations('Row.swift', f'struct ExampleRow: View {{ var body: some View {{ Button("x") {{}}.{mod}(isPresented: $s) {{ E() }} }} }}')
        assert violations('Page.swift', f'List {{ ForEach(items) {{ _ in Button("x") {{}}.{mod}(isPresented: $s) {{ E() }} }} }}')
    assert not violations('Page.swift', 'List { ForEach(items) { ItemRow(item: $0) } }.sheet(item: $editing) { Editor() }')
    # High-signal style guards: reject deprecated .cornerRadius() and business-page hardcoded colors.
    assert violations('ExamplePage.swift', 'Text("x").cornerRadius(12)')
    for raw_color in (
        'let c = Color(red: 0.1, green: 0.2, blue: 0.3)',
        'let c = Color(.sRGB, red: 0.1, green: 0.2, blue: 0.3)',
        'let c = Color(hex: 0x2F6F5E)',
        'let c = UIColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1)',
    ):
        assert violations('ExamplePage.swift', raw_color), raw_color
    # Explicit exemptions & non-brittle rules: #Preview, clear/semantic system colors, token files,
    # fixed-flow brand data mapping, native controls, spacing and token arithmetic are allowed.
    allowed = (
        'Text("x").clipShape(.rect(cornerRadius: DS.Radius.s, style: .continuous))',
        'Text("x").foregroundStyle(Color.primary).background(Color.clear)',
        '#Preview("Sample") { Text("x").foregroundStyle(Color(red: 0.1, green: 0.2, blue: 0.3)) }',
        'enum DSBrandCatalog { static let c = Color(.sRGB, red: 0.1, green: 0.2, blue: 0.3) }',
        'TextField("名称", text: $name)\nDatePicker("日期", selection: $date)',
        'VStack(spacing: 12) { Text("x").padding(.horizontal, 20).frame(height: 52) }',
        'let x = DS.Space.s4 + DS.Size.icon; let n = Int(DS.Space.s4)',
    )
    for sample in allowed:
        assert not violations('ExamplePage.swift', sample), sample
    assert not violations('Sources/YubaiDesignSystem/Tokens/DSTheme.swift', 'let c = Color(red: 0.1, green: 0.2, blue: 0.3)')
    assert not violations('Sources/YubaiDesignSystem/Tokens/YubaiColor.swift', 'let c = UIColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1)')
    # Public-repo leak & obsolete term guards stay enforced.
    assert violations('Leak.swift', 'let contact = "user@qq.com"')
    assert violations('Leak.swift', 'let url = "https://open-artifacts.example.invalid/x"')
    assert violations('Leak.swift', 'let title = "OpenDesign canvas"')
    assert violations('Leak.swift', 'let copy = "存着不动"')
    assert violations('Leak.swift', 'let copy = "日均"')
    print('UI consistency self-test: PASS')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args()
    if args.self_test:
        self_test()
    errors = []
    generated = subprocess.run(
        [sys.executable, str(ROOT / 'scripts/generate-design-tokens.py'), '--check'],
        cwd=ROOT, capture_output=True, text=True,
    )
    if generated.stdout:
        print(generated.stdout, end='')
    if generated.returncode:
        errors.append('Generated design tokens are stale: run python3 scripts/generate-design-tokens.py')
        if generated.stderr:
            errors.append(generated.stderr.strip())
    for directory in ('Sources/YubaiApp', 'Sources/YubaiDesignSystem'):
        for path in sorted((ROOT / directory).rglob('*.swift')):
            errors.extend(violations(str(path.relative_to(ROOT)), path.read_text()))
    for directory in ('Sources/YubaiCore', 'Sources/YubaiWidgets'):
        for path in sorted((ROOT / directory).rglob('*.swift')):
            _, literals = masks(path.read_text())
            if re.search(r'(?i)\bopendesign\b', literals):
                errors.append(f'{path.relative_to(ROOT)}: stale OpenDesign reference')
            for pattern, reason in SENSITIVE_PATTERNS:
                if pattern.search(literals):
                    errors.append(f'{path.relative_to(ROOT)}: {reason}')
    if errors:
        print('\n'.join(errors))
        raise SystemExit(1)
    print('UI consistency: PASS (token sync, row presentations, cornerRadius, raw colors, vocabulary, public-repo safety)')


if __name__ == '__main__':
    main()
