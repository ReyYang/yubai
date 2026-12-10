#!/usr/bin/env python3
"""Round-47 revision source contracts. Run on Linux before the Apple SDK build."""
import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# Only the shared design system implements input, navigation and geometry.
# Domain/fixture/page files receive no blanket exceptions.
# The design-system module (Sources/YubaiDesignSystem) is checked by path,
# e.g. 'YubaiDesignSystem/Tokens/DSTheme.swift'; app files by name.
DS_MODULE = 'YubaiDesignSystem/'
# Hex lives only in the generated tokens and the legacy palette.
DS_HEX_FILES = {'Tokens/DSTheme.swift', 'Tokens/YubaiColor.swift', 'Tokens/YubaiShadow.swift'}
# Design-system fields with their own native text input; every other module
# input goes through RowTextInput / NativeRowInput.
DS_INPUT_FILES = {'Components/DSAskField.swift', 'Components/DSFormTextField.swift', 'Components/DSHomeSearchField.swift', 'Components/DSInlineTextField.swift', 'Components/DSRowField.swift', 'Components/DSSearchField.swift'}
# Shared components that read AppStore or the root shell, so they stay in the
# app. They keep the design-system rules they had inside DesignSystem.swift.
SHARED_APP_FILES = {'AmountEntrySheet.swift', 'AppErrorPresenter.swift', 'ConfirmationSheet.swift', 'DestinationGlyph.swift',
                    'EntryDateChip.swift', 'EntryRow.swift', 'LedgerCategoryIcon.swift', 'LocalSourcePill.swift',
                    'Page.swift', 'ProposalCard.swift', 'SurfacePresentations.swift'}
DS_FILES = {'DesignSystemGalleryView.swift', 'SettingsComponents.swift'}
SPEC_FILES = {'AskSpec.swift', 'EntrySpec.swift', 'HomeSpec.swift', 'OverviewSpec.swift', 'SettingsSpec.swift'}
# Sample names for the self-test.
SHARED = DS_MODULE + 'Components/Example.swift'
THEME = DS_MODULE + 'Tokens/DSTheme.swift'
OLD_NAMES = ('\u6211\u7684\u6d88\u8d39\u89c2', '\u5e38\u8bb0\u7684\u51e0\u7b14', '\u8fdb\u51fa\u8bb0\u5f55',
             '\u85cf\u8d77\u6765\u7684', '\u5206\u4e00\u5206', '\u4e00\u4e2a\u4e2a\u5206', '\u6309\u5bf9\u65b9\u5206',
             '\u4f59\u767d\u60f3\u8fd9\u6837\u6539', '\u6574\u7406\u597d\u4e86', '\u5f85\u5904\u7406')
OLD_NAMES += ('\u5b58\u7740\u4e0d\u52a8', '\u5907\u7528\u91d1')
TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', re.S)
NUMBER = r'-?\d+(?:\.\d+)?(?![\w.])'
GEOMETRY = re.compile(r'\b(?:spacing|rowSpacing|topPadding|minLength|minimumDistance|lineHeight|topLeadingRadius|topTrailingRadius|bottomLeadingRadius|bottomTrailingRadius|min|ideal|max|width|height|minWidth|maxWidth|minHeight|maxHeight|idealWidth|idealHeight|cornerRadius|radius|size|minimum|maximum|lineWidth|top|bottom|leading|trailing|x|y):\s*' + NUMBER)
PADDING = re.compile(r'\.padding\(\s*(?:\.[A-Za-z]+,\s*)?' + NUMBER)
DETENT = re.compile(r'\.(?:height|presentationCornerRadius)\(\s*' + NUMBER)
DS_GEOMETRY_TOKEN = re.compile(r'\bDS\.(Space|Size|Stroke|Radius)\.\w+\b')
# Arithmetic chains stop at argument/statement boundaries, but permit wrapping
# parentheses, scalar variables, conversions and line breaks between operands.
DS_MATH_VALUE = r'(?:(?:CGFloat|Double)\s*\(\s*)*(?:\b[A-Za-z_]\w*(?:\.\w+)*|\b\d+(?:\.\d+)?)'
DS_ARITHMETIC = re.compile(DS_MATH_VALUE + r'(?:\s*\)*\s*[+*/-]\s*\(*\s*' + DS_MATH_VALUE + r')+')
# Explicit layout relationships, matched as whole expressions after removing
# whitespace/parentheses. No file or enum is exempt from token arithmetic rules.
DS_ARITHMETIC_EXCEPTIONS = (
    r'DS\.Radius\.\w+-DS\.Size\.segmentedInset',  # concentric inner radius
    r'DS\.Size\.icon\+DS\.Space\.s12',  # list separator inset
    r'DS\.Space\.s12\+DS\.Size\.iconTile\+DS\.Space\.s12',  # accordion separator inset
    r'DS\.Space\.s16\+DS\.Size\.iconTile\+DS\.Space\.s12',  # card separator inset past an icon tile
    r'-?DS\.Size\.tapMin-DS\.Size\.pillH/2',  # a pill drawn inside its 44 pt target
    r'-?DS\.Size\.tapMin-DS\.Size\.iconTile/2',  # an icon tile inside its 44 pt target
)
PRESENTATION = re.compile(r'\.(?:sheet|fullScreenCover|popover|confirmationDialog|alert|navigationDestination|surfacePresentations|surfaceNavigation)\s*\(|\.modifier\(\s*(?:FixedFlowStopConfirmation|AppErrorPresenter)\s*\(')
# Reusable row controls must route requests to a stable page host. Explicit
# entries cover composite row types whose names do not end in a row noun.
PRESENTATION_FREE_TYPES = {'BillRowMenuModifier', 'CategoryPicker', 'WishlistCooldownCards', 'ProfileChatEntry'}
ROW_TYPE = re.compile(r'(?:Row|Rows|Card|Cards|Chip|Chips|Pill|Field|Menu|Link|Button)$')


def brace_end(code, opening):
    depth = 1
    end = opening + 1
    while end < len(code) and depth:
        depth += (code[end] == '{') - (code[end] == '}')
        end += 1
    return end


def row_presentations(name, code):
    """Check masked Swift: row types plus directly nested lazy row builders.

    This deliberately does not infer a cross-file view call graph. The naming
    rule and the audited composite list cover extracted row implementations;
    the closure rule covers anonymous rows. Native Menu/contextMenu anchors
    have no app-owned presentation binding and remain attached to their row.
    """
    ranges = []
    for declaration in re.finditer(r'\b(?:struct|class)\s+(\w+)[^{]*\{', code):
        owner = declaration[1]
        if ROW_TYPE.search(owner) or owner in PRESENTATION_FREE_TYPES:
            ranges.append((declaration.end(), brace_end(code, declaration.end() - 1), owner))
    for builder in re.finditer(r'\b(?:List|ForEach|LazyVStack|LazyHStack|LazyVGrid|LazyHGrid|CardRows|NativeCardRows)\s*(?:\([^{}]*\))?\s*\{', code):
        ranges.append((builder.end(), brace_end(code, builder.end() - 1), 'dynamic row builder'))
    found = []
    for match in PRESENTATION.finditer(code):
        owner = next((owner for start, end, owner in ranges if start <= match.start() < end), None)
        if owner:
            found.append(f'{name}:{code.count(chr(10), 0, match.start()) + 1}: presentation in {owner}: move state and presenter to a stable surface')
    return found


def masks(source):
    """Ignore quoted examples and comments in code checks; retain strings for names."""
    def mask(m):
        return ''.join('\n' if ch == '\n' else ' ' for ch in m[0])
    code = TOKEN.sub(mask, source)
    comments = TOKEN.sub(lambda m: m[0] if m[0].startswith('"') else mask(m), source)
    return code, comments


def design_token_violations(name, code):
    """Check masked Swift in every source, including shared DS and fixtures."""
    found = []
    for match in re.finditer(r'\bInt\s*\(\s*\(*\s*(?:DS|DSInteraction)\s*\.', code):
        line = code.count('\n', 0, match.start()) + 1
        found.append(f'{name}:{line}: token cast to count: use DSLayout or a data count')
    for match in DS_ARITHMETIC.finditer(code):
        tokens = list(DS_GEOMETRY_TOKEN.finditer(match[0]))
        if len(tokens) < 2:
            continue
        expression = re.sub(r'[\s()]', '', match[0])
        if any(re.fullmatch(allowed, expression) for allowed in DS_ARITHMETIC_EXCEPTIONS):
            continue
        families = {token[1] for token in tokens}
        if len(families) > 1 or re.search(r'[*/]', match[0]):
            line = code.count('\n', 0, match.start()) + 1
            found.append(f'{name}:{line}: unrelated token arithmetic: use a dedicated design token')
    return found


def hidden_controls(name, code):
    """Direct control modifiers cannot substitute for conditional creation.

    Inspect only the control's own modifier chain, not decorative label children
    or an ancestor that retains a whole page/editor across focus or tab changes.
    Strings/comments are already masked; balanced arguments/closures keep a
    sibling control's modifiers from being attributed to this one.
    """
    def group_end(start):
        closing = {'(': ')', '{': '}', '[': ']'}
        stack = [closing[code[start]]]
        end = start + 1
        while end < len(code) and stack:
            char = code[end]
            if char in closing:
                stack.append(closing[char])
            elif char == stack[-1]:
                stack.pop()
            end += 1
        return end

    def space(start):
        while start < len(code) and code[start].isspace():
            start += 1
        return start

    def closures(start):
        end = space(start)
        if end < len(code) and code[end] == '{':
            end = space(group_end(end))
            while label := re.match(r'\w+\s*:\s*\{', code[end:]):
                end = space(group_end(end + label.end() - 1))
        return end

    controls = r'\b(?:Button|Menu|NavigationLink|TabNavigationLink|DisclosureGroup|MoreLink|HeaderIconButton|CategoryChoiceChip|IconGridCell)\s*(?=[({])'
    zero = r'(?:(?<![\w.])0(?:\.0+)?(?![\w.])|\.zero\b|\bYubaiSpace\.none\b)'
    found = []
    for control in re.finditer(controls, code):
        end = control.end()
        if code[end] == '(':
            end = group_end(end)
        end = closures(end)
        while modifier := re.match(r'\.(\w+)\s*(?=[({])', code[end:]):
            opening = end + modifier.end()
            argument_end = group_end(opening) if code[opening] == '(' else opening
            arguments = code[opening + 1:argument_end - 1] if code[opening] == '(' else ''
            method = modifier[1]
            hidden = method == 'hidden' or (method == 'accessibilityHidden' and arguments.strip() != 'false')
            hidden |= method == 'opacity' and bool(re.search(zero, arguments))
            hidden |= method == 'frame' and bool(re.search(r'\b(?:width|height|maxWidth|maxHeight)\s*:[^,]*' + zero, arguments))
            if hidden:
                line = code.count('\n', 0, end) + 1
                found.append(f'{name}:{line}: hidden interactive control: create it conditionally instead of .{method}')
            end = closures(argument_end)
    return found


def violations(name, source):
    code, comments = masks(source)
    found = row_presentations(name, code) + hidden_controls(name, code) + design_token_violations(name, code)
    def reject(pattern, reason, text=code):
        for match in re.finditer(pattern, text):
            line = text.count('\n', 0, match.start()) + 1
            found.append(f'{name}:{line}: {reason}')
    # These contracts also apply to both generations of the shared DS.
    reject(r'\.cornerRadius\s*\(', 'cornerRadius modifier: clip a continuous DS shape')
    for match in re.finditer(r'\bRoundedRectangle\s*\(\s*cornerRadius\s*:', code):
        end, depth = match.end(), 1
        while end < len(code) and depth:
            depth += (code[end] == '(') - (code[end] == ')')
            end += 1
        if not re.search(r'\bstyle\s*:\s*\.continuous\b', code[match.end():end - 1]):
            found.append(f'{name}:{code.count(chr(10), 0, match.start()) + 1}: rounded rectangle must use style: .continuous')
    reject(r'\.(?:timingCurve|easeIn|easeOut|easeInOut|linear)\s*\(', 'animation curve: use DSMotion springs')
    reject(r'\bAnimation\s*\.\s*(?:easeIn|easeOut|easeInOut|linear)\b', 'animation curve: use DSMotion springs')
    reject(r'(?:\bwithAnimation|\.animation)\s*\(\s*\.(?:easeIn|easeOut|easeInOut|linear)\b', 'animation curve: use DSMotion springs')
    reject(r'\bAnimation\s*\??\s*=\s*\.(?:easeIn|easeOut|easeInOut|linear)\b', 'animation curve: use DSMotion springs')
    # Date range enum cases also use .custom. Font overloads take size: or fixedSize:.
    reject(r'\bFont\s*\.\s*custom\s*\(|\.\s*custom\s*\([^();]*\b(?:size|fixedSize)\s*:',
           'custom fonts: use the DS system font ramp')
    for match in re.finditer(r'\.blur\s*\(\s*radius\s*:', code):
        line = code.count('\n', 0, match.start())
        original = source.splitlines()[line]
        if not re.search(r'// ds-allow-blur:\s*\S.+', original):
            found.append(f'{name}:{line + 1}: arbitrary blur: use material or document decorative depth on this line')
    module = name.startswith(DS_MODULE)
    if (module and name.removeprefix(DS_MODULE) not in DS_HEX_FILES) or name in DS_FILES:
        reject(r'(?i)\b0x[0-9a-f]+\b', 'hex belongs only in generated DSTheme.swift')
        reject(r'#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?\b', 'hex belongs only in generated DSTheme.swift', comments)
    for old in OLD_NAMES:
        reject(re.escape(old), 'obsolete interface name', comments)
    reject(r'(?:日均|年付每月先留)', 'removed period allowance or annual reserve copy', comments)
    reject(r'\.serif\b', 'serif fonts are absent from the revision', comments)
    reject(r'\.serif\b', 'serif fonts are not part of the revision')
    reject(r'\b(?:NowView|HomeReceiptView|HomeSavingCardView)\b', 'removed home screen or receipt')
    reject(r'CashTimeline|PaceChart|LineMark|AreaMark|AnswerChart|ShowChartTool|show_chart|import\s+Charts', 'deleted line-chart code')
    reject(r'\b(?:ContentViewportTarget|ViewportButtonStyle|yubaiContentViewport)\b|\.contentViewportTarget\s*\(',
           'removed per-control viewport gate: bound the scroll view in layout')
    reject(r'\.buttonStyle\((?:PressButtonStyle|TextLinkStyle)\([^)]*\)\)\s*\.yubaiHitTarget\(',
           'external link hit target: put it inside the label or use TextLinkStyle')
    if (module and name.removeprefix(DS_MODULE) not in DS_INPUT_FILES) or name in SHARED_APP_FILES:
        # Card/search/chat must all reach the same full-height native editor.
        # A DS-only blanket exemption previously allowed a one-line AX node to
        # bypass the shared field row and its minimum hit area.
        input_ranges = []
        for declaration in re.finditer(r'\bstruct\s+(?:RowTextInput|NativeRowInput)\b[^\{]*\{', code):
            depth, end = 1, declaration.end()
            while end < len(code) and depth:
                depth += (code[end] == '{') - (code[end] == '}')
                end += 1
            input_ranges.append((declaration.start(), end))
        for match in re.finditer(r'\b(?:TextField|SecureField|TextEditor|UITextField|UITextView)\s*\(', code):
            if not any(start <= match.start() < end for start, end in input_ranges):
                found.append(f'{name}:{code.count(chr(10), 0, match.start()) + 1}: input bypasses shared RowTextInput')
        return found
    if module or name in DS_FILES or name in SPEC_FILES:
        return found
    reject(r'\b(?:TextField|SecureField|TextEditor|UITextField|UITextView|DatePicker)\s*\(', 'raw input: use a DS control')
    reject(r'"(?:chevron\.left|arrow\.left)"|navigationBarBackButtonHidden|struct\s+\w*BackButton\b', 'hand-made back button', comments)
    reject(r'struct\s+\w*(?:Toast|UndoBar)\b|accessibilityIdentifier\("toastMessage"\)', 'hand-made toast: use Toast', comments)
    reject(GEOMETRY, 'raw geometry: use a design token')
    reject(PADDING, 'raw padding: use a spacing token')
    reject(DETENT, 'raw sheet size: use a DS sheet')
    # Catch page-specific constants and ternary geometry, as well as direct literals.
    reject(r'\b(?:let|var)\s+\w*(?:Size|Height|Width|Spacing|Radius)\s*:\s*CGFloat\s*=\s*' + NUMBER, 'page geometry constant belongs in DS')
    for match in re.finditer(r'\.(?:padding|frame|offset)\([^\n;]*?\)', code):
        if '?' in match[0] and re.search(r'(?:\?|:)\s*' + NUMBER, match[0]):
            found.append(f'{name}:{code.count(chr(10), 0, match.start()) + 1}: raw conditional geometry')
    reject(r'(?:navigationTitle|manualSheetHeader)\("(?:一组|明细|分类对应)"', 'ambiguous page name', comments)
    return found


def self_test():
    invalid = ['struct ContentViewportTarget: ViewModifier {}',
               'TextField("名字", text: $name)', 'SecureField("密钥", text: $key)',
               'DatePicker("日期", selection: $date)',
               'Button { back() } label: { Image(systemName: "chevron.left") }',
               'struct HandmadeToast: View {}', 'VStack(spacing: 12) {}',
               'Text("x").frame(height: 52)', 'Text("x").padding(.horizontal, 20)',
               'Text("x").frame(height: large ? 48 : 44)',
               'Button("全部") {}.buttonStyle(PressButtonStyle()).yubaiHitTarget()',
               'Text("标题").font(.system(design: .serif))', 'NowView()']
    for sample in invalid:
        assert violations('ExamplePage.swift', sample), sample
    assert not violations('ExamplePage.swift', '// TextField("sample", text: $name)\nVStack(spacing: YubaiSpace.gapGroup) { CardTextFieldRow(title: "名字", text: $name) }')
    assert violations(SHARED, 'TextField("", text: $text).frame(height: 52)')
    assert violations(SHARED, 'UITextView()')
    assert not violations(SHARED, 'private struct RowTextInput: View { TextField("", text: $text) }')
    assert not violations(SHARED, 'private struct NativeRowInput { let field = UITextField() }')
    for modifier in ('sheet', 'fullScreenCover', 'popover', 'confirmationDialog', 'alert', 'navigationDestination'):
        assert violations('Row.swift', f'struct ExampleRow: View {{ var body: some View {{ Button("x") {{}}.{modifier}(isPresented: $show) {{ Editor() }} }} }}')
        assert violations(SHARED, f'struct ExampleChip: View {{ var body: some View {{ Button("x") {{}}.{modifier}(isPresented: $show) {{ Editor() }} }} }}')
        assert violations('ExamplePage.swift', f'List {{ ForEach(items) {{ item in Button("x") {{}}.{modifier}(isPresented: $show) {{ Editor() }} }} }}')
    assert violations('ExamplePage.swift', 'struct BillRowMenuModifier: ViewModifier { content.sheet(isPresented: $show) { Editor() } }')
    assert violations('ExamplePage.swift', 'struct BillRowMenuModifier: ViewModifier { content.modifier(FixedFlowStopConfirmation(isPresented: $show)) }')
    assert violations('ExamplePage.swift', 'struct ProfileChatEntry: View { content.sheet(isPresented: $show) { Editor() } }')
    assert not violations('ExamplePage.swift', 'List { ForEach(items) { ItemRow(item: $0) } }.sheet(item: $editing) { Editor() }')
    assert not violations('ExamplePage.swift', 'struct ItemRow: View { Button("x") { presentations.presentSheet { Editor() } }.contextMenu { Button("x") { edit() } } }')
    assert not violations('ExamplePage.swift', '// struct ItemRow { .sheet(isPresented: $show) {} }\nText(".popover(isPresented:)")')
    for control in ('Button', 'Menu', 'NavigationLink', 'DisclosureGroup', 'MoreLink', 'HeaderIconButton', 'CategoryChoiceChip'):
        for modifier in ('.hidden()', '.opacity(visible ? 1 : 0)', '.opacity(0.0)',
                         '.frame(height: visible ? nil : 0)', '.frame(maxWidth: .zero)',
                         '.frame(width: YubaiSpace.none)', '.accessibilityHidden(!visible)'):
            assert violations(SHARED, f'{control}("x") {{ act() }}.buttonStyle(.plain){modifier}')
    assert violations(SHARED, 'Button { expanded.toggle() } label: { Image(systemName: "chevron.down") }.frame(height: visible ? nil : 0).clipped().opacity(visible ? 1 : 0)')
    assert violations(SHARED, 'Button(role: .none, action: { act() }, label: { Text("more") }).accessibilityHidden(true)')
    assert violations(SHARED, 'Button("x") {}.contextMenu { Button("child") {} }.opacity(0)')
    assert violations(SHARED, 'Button("x") {}.onAppear { load() }.accessibilityHidden(true)')
    assert not violations(SHARED, 'Button("x") {}.accessibilityHidden(false).frame(height: 100.0)')
    assert not violations(SHARED, 'if visible { Button("more") { act() }.opacity(pressed ? 0.75 : 1) }')
    assert not violations(SHARED, 'Button { act() } label: { Image(systemName: "chevron.right").accessibilityHidden(true) }.opacity(enabled ? 1 : 0.4).disabled(!enabled)')
    assert not violations(SHARED, 'Text("measuring").hidden().accessibilityHidden(true).frame(width: 0, height: 0)')
    assert not violations(SHARED, 'Button("x") {}\nText("measuring").hidden()')
    assert not violations(SHARED, 'Page { Button("x") {} }.accessibilityHidden(inactive)')
    assert not violations(SHARED, '// Button("x") {}.hidden()\nText("Button {}.opacity(0)")')
    ds_invalid = [
        'Text("x").cornerRadius(DS.Radius.s)',
        'RoundedRectangle(cornerRadius: DS.Radius.s)',
        'RoundedRectangle(cornerRadius: max(DS.Radius.s, r), style: .circular)',
        'Animation.easeIn(duration: 1)', 'Animation.easeOut(duration: 1)',
        'Animation.easeInOut(duration: 1)', '.easeIn(duration: 1)', '.easeOut(duration: 1)',
        '.easeInOut(duration: 1)', '.linear(duration: 1)', 'Animation.linear',
        'withAnimation(.linear) {}', 'view.animation(.easeInOut, value: state)',
        'let animation: Animation = .linear', 'let animation: Animation? = .easeIn',
        '.timingCurve(0, 0, 1, 1)', 'Font.custom("Font", size: 16)',
        'Text("x").font(.custom("Font", size: 16))', 'view.blur(radius: radius)',
        'let count = Int(DS.Space.s4)',
        'let count = Int(DSInteraction.segmentedInset)',
        'let count = Int ( DS.Size.segmentedInset )',
        'let count = Int((DS.Space.s4))',
        'let inset = DS.Space.s4 - DS.Stroke.hairline',
        'let inset = DS.Stroke.hairline + DS.Space.s4',
        'let stroke = DS.Size.icon - DS.Stroke.hairline * 2',
        'let diameter = DS.Size.buttonH * 2 + DS.Size.iconTile',
        'let width = DS.Size.keyH * 4 + DS.Space.s16',
        'let height = DS.Space.s4 + DS.Space.s4 / 2',
        'let height = DS.Size.pillH - DS.Size.segmentedInset * 2',
        'let height = DS.Size.rowCat + DS.Space.s20',
        'let ratio = DS.Stroke.hairline / DS.Size.donut',
        'let height = (DS.Space.s4 + DS.Space.s8) / 2',
        'let height = DS.Space.s4 +\n    (DS.Space.s8 / 2)',
        'let height = DS.Space.s4 * scale + DS.Space.s8',
        'let height = CGFloat(DS.Space.s4) / Double(DS.Size.icon)',
        # An allowed subexpression must not whitelist a larger derivation.
        'let inset = (DS.Size.icon + DS.Space.s12) * 2',
        'let radius = DS.Radius.s - DS.Size.segmentedInset + DS.Stroke.hairline',
    ]
    for name in (SHARED, *sorted(DS_FILES), 'ExamplePage.swift'):
        for sample in ds_invalid:
            assert violations(name, sample), (name, sample)
        assert not violations(name, 'RoundedRectangle(cornerRadius: max(DS.Radius.s, r), style: .continuous)')
        assert not violations(name, 'view.blur(radius: depth) // ds-allow-blur: silhouette penumbra')
        assert violations(name, 'view.blur(radius: depth) // ds-allow-blur: ')
        assert not violations(name, '// .linear(duration: 1)\nText(".cornerRadius(10)")')
        for sample in (
            'let radius = DS.Radius.s - DS.Size.segmentedInset',
            'let radius = (DS.Radius.m - DS.Size.segmentedInset)',
            'let inset = DS.Size.icon + DS.Space.s12',
            'let inset = DS.Space.s12 + DS.Size.iconTile + DS.Space.s12',
            'let inset = DS.Space.s12 +\n    DS.Size.iconTile + DS.Space.s12',
            'let count = DSLayout.keypadColumns; let other = Int(items.count)',
            'let height = DS.Size.barAmber',
            'let padding = DS.Size.donutStroke / 2',
            'let width = geometry.size.width * DS.Size.icon',
            'Text("x").frame(width: DS.Size.icon, height: DS.Size.donutStroke / 2)',
            'private enum GallerySample { static let heights: [CGFloat] = [12, 14, 10, 22, 12, 8, 16, 16, 12, 26, 10, 12, 6, 3] }',
            '// Int(DS.Space.s4)\nText("DS.Space.s4 - DS.Stroke.hairline")',
            '/* DS.Size.buttonH * 2 + DS.Size.iconTile */',
        ):
            assert not violations(name, sample), (name, sample)
    for name in (SHARED, *DS_FILES):
        assert violations(name, 'let color = 0xAABBCC')
        assert violations(name, 'let color = "#AABBCCDD"')
        assert not violations(name, 'VStack(spacing: 8) {}')
    assert not violations(THEME, 'let color = 0xAABBCC')
    print('UI lint self-test: continuous shapes, spring-only motion, system fonts, annotated blur and generated hex enforced')
    print('UI lint self-test: token counts and unrelated arithmetic rejected; explicit layout relationships and fixture arrays accepted')
    print('UI lint self-test: raw inputs, back, toast, geometry rejected; tokens accepted')
    print('UI lint self-test: presentations rejected in reusable and anonymous dynamic rows; surface routing accepted')
    print('UI lint self-test: hidden control modifiers rejected; conditional controls, decorative labels and measurement accepted')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args()
    if args.self_test:
        self_test()
    errors = []
    generated = subprocess.run([sys.executable, str(ROOT / 'scripts/generate-design-tokens.py'), '--check'],
                               cwd=ROOT, capture_output=True, text=True)
    if generated.stdout:
        print(generated.stdout, end='')
    if generated.returncode:
        errors.append('Generated design tokens are stale: run python3 scripts/generate-design-tokens.py')
        if generated.stderr:
            errors.append(generated.stderr.strip())
    module_files = sorted((ROOT / 'Sources' / DS_MODULE).rglob('*.swift'))
    app_files = sorted((ROOT / 'Sources/YubaiApp').rglob('*.swift'))
    for path in app_files:
        errors.extend(violations(path.name, path.read_text()))
    for path in module_files:
        errors.extend(violations(str(path.relative_to(ROOT / 'Sources')), path.read_text()))
    # Apply the token rules to all other project Swift files as well. Build and
    # dependency output is not maintained source; App files were checked above.
    for path in sorted(ROOT.rglob('*.swift')):
        relative = path.relative_to(ROOT)
        if path in app_files or path in module_files or {'.git', '.build', '.swiftpm', 'DerivedData'}.intersection(relative.parts):
            continue
        code, _ = masks(path.read_text())
        errors.extend(design_token_violations(str(relative), code))
    for directory in ('Sources/YubaiCore', 'Tests'):
        for path in (ROOT / directory).rglob('*.swift'):
            code, _ = masks(path.read_text())
            if re.search(r'CashTimeline|PaceChart|LineMark|AreaMark|AnswerChart|ShowChartTool|show_chart|import\s+Charts', code):
                errors.append(str(path.relative_to(ROOT)) + ': deleted chart reference')
    ds = '\n'.join([p.read_text() for p in module_files] + [(ROOT / 'Sources/YubaiApp' / n).read_text() for n in sorted(SHARED_APP_FILES)])
    app_source = '\n'.join([p.read_text() for p in module_files] + [p.read_text() for p in app_files])
    for symbol in ('CardTextFieldRow', 'Toast', 'ManualSheetHeader', 'HeaderIconButton', 'ConfirmationSheet', 'KeypadSheet', 'AmountKeypad', 'EntryCalendarView', 'EntryDateChip', 'DSSegmented', 'DSSearchField', 'CategoryChoiceChip', 'EmptyState', 'DestructiveButtonStyle', 'TextLinkStyle', 'RowToggleStyle'):
        if len(re.findall(r'\bstruct ' + symbol + r'\b', ds)) != 1 or len(re.findall(r'\bstruct ' + symbol + r'\b', app_source)) != 1:
            errors.append('Expected one DS definition: ' + symbol)
    for path in [*module_files, *app_files]:
        code, literals = masks(path.read_text())
        if '我的消费观' in literals and path.name != 'YubaiTabView.swift':
            errors.append(str(path.relative_to(ROOT)) + ': use 消费观 outside the approved 余白 entry')
        for word in ('日均', '年付每月先留'):
            if word in literals:
                errors.append(str(path.relative_to(ROOT)) + ': removed visible copy: ' + word)
    # Names also occur in accessibility fixtures and documentation; forbid stale
    # presentation wording there. Escaped archived raw values remain compatible.
    text_files = list((ROOT / 'Sources').rglob('*.swift')) + list((ROOT / 'Tests').rglob('*.swift'))
    text_files += list((ROOT / 'docs').rglob('*.md')) + [ROOT / 'CONTEXT.md', ROOT / 'README.md']
    for path in text_files:
        for old in OLD_NAMES:
            if old in path.read_text():
                errors.append(str(path.relative_to(ROOT)) + ': obsolete name in source/test/docs')
    if errors:
        print('\n'.join(errors))
        raise SystemExit(1)
    print('UI consistency: PASS (shared inputs/back/toast, tokens/counts/arithmetic, continuous shapes, springs, fonts, blur, vocabulary, charts)')


if __name__ == '__main__':
    main()
