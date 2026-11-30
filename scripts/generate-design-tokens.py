#!/usr/bin/env python3
"""Generate the native design tokens. Python stdlib only; --check never writes."""
import argparse
import difflib
import json
import re
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
# Generated Swift lives with the design-system module that owns the tokens.
OUTPUT_DIR = 'Sources/YubaiDesignSystem/Tokens'
OUTPUT = ROOT / OUTPUT_DIR
HEADER = '// 由 scripts/generate-design-tokens.py 从 design-tokens.json 生成，不要手改。\n'


def items(section):
    return ((key, value) for key, value in section.items() if not key.startswith('$'))


def camel(name):
    head, *tail = name.split('-')
    return head + ''.join(word[:1].upper() + word[1:] for word in tail)


def literal(value):
    return json.dumps(value, ensure_ascii=False)


def rgba(value):
    value = value.removeprefix('#')
    if len(value) not in (6, 8):
        raise ValueError(f'Invalid sRGB hex: {value}')
    return f'0x{value[:6]}', (str(int(value[6:], 16)) + ' / 255.0' if len(value) == 8 else '1')


def theme(data):
    lines = [HEADER.rstrip(), 'import SwiftUI', '#if os(iOS)', 'import UIKit', '#elseif os(macOS)', 'import AppKit', '#endif', '',
             'public enum DS {', '    public enum Color {']
    for name, token in items(data['color']):
        light, la = rgba(token['light'])
        dark, da = rgba(token['dark'])
        contrast = ''
        if 'contrast' in token:
            for scheme in ('light', 'dark'):
                if len(token['contrast'][scheme].removeprefix('#')) != 6:
                    raise ValueError(f'color.{name}.contrast.{scheme} must be opaque #RRGGBB; alpha comes from {scheme}')
            high_light, _ = rgba(token['contrast']['light'])
            high_dark, _ = rgba(token['contrast']['dark'])
            contrast = f', contrast: ({high_light}, {high_dark})'
        lines += [f"        /// {token['usage']}",
                  f'        public static let {camel(name)}: SwiftUI.Color = DS.adaptive({light}, {dark}, lightAlpha: {la}, darkAlpha: {da}{contrast})']
    lines += ['', '        public struct Sample: Identifiable {', '            public let name: String', '            public let lightHex: String', '            public let darkHex: String', '            public let color: SwiftUI.Color', '            public var id: String { name }', '        }', '        public static let all: [Sample] = [']
    for name, token in items(data['color']):
        lines += [f'            Sample(name: {literal(name)}, lightHex: {literal(token["light"])}, darkHex: {literal(token["dark"])}, color: {camel(name)}),']
    lines += ['        ]', '    }', '', '    public struct TextStyle {', '        public enum Family: Equatable {', '            case text, num', '            public var design: SwiftUI.Font.Design {', '                switch self {', f'                case .text: .{data["typography"]["families"]["text"]["swift"]}', f'                case .num: .{data["typography"]["families"]["num"]["swift"]}', '                }', '            }', '        }', '        public let size: CGFloat', '        public let lineHeight: CGFloat', '        public let weight: SwiftUI.Font.Weight', '        public let tracking: CGFloat', '        public let family: Family', '        public let relativeTo: SwiftUI.Font.TextStyle', '        public let monospacedDigit: Bool', '        public var design: SwiftUI.Font.Design { family.design }', '        public init(size: CGFloat, lineHeight: CGFloat, weight: SwiftUI.Font.Weight, tracking: CGFloat, family: Family, relativeTo: SwiftUI.Font.TextStyle, monospacedDigit: Bool) {', '            self.size = size; self.lineHeight = lineHeight; self.weight = weight; self.tracking = tracking', '            self.family = family; self.relativeTo = relativeTo; self.monospacedDigit = monospacedDigit', '        }', '    }', '', '    public enum Font {']
    for name, token in items(data['typography']['styles']):
        family = data['typography']['families'][token['family']]
        mono = str(family.get('monospacedDigit', False)).lower()
        lines += [f"        /// {token['usage']}", f'        public static let {camel(name)} = TextStyle(size: {token["size"]}, lineHeight: {token["lineHeight"]}, weight: .{token["weight"]}, tracking: {token["tracking"]}, family: .{token["family"]}, relativeTo: .{token["relativeTo"]}, monospacedDigit: {mono})']
    lines += ['', '        public struct Sample: Identifiable {', '            public let name: String', '            public let style: TextStyle', '            public var id: String { name }', '        }', '        public static let all: [Sample] = [']
    for name, _ in items(data['typography']['styles']):
        lines += [f'            Sample(name: {literal(name)}, style: {camel(name)}),']
    lines += ['        ]', '    }']
    for section, namespace in [('spacing', 'Space'), ('radius', 'Radius'), ('stroke', 'Stroke'), ('size', 'Size')]:
        lines += ['', f'    public enum {namespace} {{']
        for name, token in items(data[section]):
            member = 's' + name.removeprefix('space-') if section == 'spacing' else camel(name.removeprefix('radius-')) if section == 'radius' else camel(name)
            lines += [f"        /// {token['usage']}"]
            if token['value'] == 'capsule':
                lines += ['        public static let isPill = true']
            else:
                lines += [f'        public static let {member}: CGFloat = {token["value"]}']
        lines += ['    }']
    lines += ['', '    public enum Shape {', '        public static var pill: Capsule { Capsule(style: .continuous) }', '    }', '', '    /// Exactly the four SwiftUI shadow arguments. No spread or inset.', '    public struct Shadow {', '        public let color: SwiftUI.Color', '        public let radius: CGFloat', '        public let x: CGFloat', '        public let y: CGFloat']
    for name, token in items(data['shadow']):
        light, dark = token['light'], token['dark']
        if any(light[k] != dark[k] for k in ('radius', 'x', 'y')):
            raise ValueError(f'{name}: scheme-dependent geometry needs a new schema')
        light_hex, _ = rgba(data['color'][light['color']]['light'])
        dark_hex, _ = rgba(data['color'][dark['color']]['dark'])
        lines += [f"        /// {token['usage']}", f'        public static let {camel(name.removeprefix("shadow-"))} = Shadow(color: DS.adaptive({light_hex}, {dark_hex}, lightAlpha: {light["opacity"]}, darkAlpha: {dark["opacity"]}), radius: {light["radius"]}, x: {light["x"]}, y: {light["y"]})']
    lines += ['    }', '', '    public enum Icon: String, CaseIterable, Identifiable, Sendable {']
    glyphs = list(items(data['icon']['glyphs']))
    for name, _ in glyphs:
        lines += [f'        case {camel(name)} = {literal(name)}']
    lines += ['', '        public var id: String { rawValue }',
              f'        public static let grid: CGFloat = {data["icon"]["grid"]}',
              '', '        /// Remix Icon name, or the custom 余白 glyph name.', '        public var source: String {', '            switch self {']
    for name, token in glyphs:
        lines += [f'            case .{camel(name)}: {literal(token.get("remix") or "custom:" + token["custom"])}']
    lines += ['            }', '        }', '', '        /// Filled outline on the 24 grid (nonzero).', '        public var pathData: String {', '            switch self {']
    for name, token in glyphs:
        lines += [f'            case .{camel(name)}: {literal(token["d"])}']
    stroke_glyphs = [(name, token) for name, token in glyphs if 'stroke' in token]
    lines += ['            }', '        }', '',
              '        /// Extra stroked line for custom glyphs, width on the 24 grid. Nil for Remix glyphs.',
              '        public var stroke: (pathData: String, width: CGFloat)? {', '            switch self {']
    for name, token in stroke_glyphs:
        lines += [f'            case .{camel(name)}: ({literal(token["stroke"]["d"])}, {token["stroke"]["width"]})']
    lines += ['            default: nil', '            }', '        }', '    }', '',
              '    /// `contrast` replaces light / dark when the system Increase Contrast setting is on.',
              '    private static func adaptive(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1, contrast: (light: UInt32, dark: UInt32)? = nil) -> SwiftUI.Color {',
              '        #if os(iOS)',
              '        return SwiftUI.Color(uiColor: UIColor(dynamicProvider: { traits in',
              '            let isDark = traits.userInterfaceStyle == .dark',
              '            let high = traits.accessibilityContrast == .high ? contrast : nil',
              '            let hex = isDark ? (high?.dark ?? dark) : (high?.light ?? light)',
              '            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)',
              '        }))', '        #elseif os(macOS)',
              '        return SwiftUI.Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in',
              '            let match = appearance.bestMatch(from: [.darkAqua, .aqua, .accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua])',
              '            let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua',
              '            let high = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua ? contrast : nil',
              '            let hex = isDark ? (high?.dark ?? dark) : (high?.light ?? light)',
              '            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)',
              '        }))', '        #endif', '    }', '}', '']
    return '\n'.join(lines)


def motion(data):
    tokens = data['motion']
    lines = [HEADER.rstrip(), 'import SwiftUI', '', 'public enum DSMotion {', '    public struct SpringToken {', '        public let mass: Double', '        public let stiffness: Double', '        public let damping: Double', '        public var spring: Spring { Spring(mass: mass, stiffness: stiffness, damping: damping) }', '    }']
    for name, token in items(tokens['springs']):
        lines += [f"    /// {token['usage']}", f'    public static let {name} = Spring(mass: {token["mass"]}, stiffness: {token["stiffness"]}, damping: {token["damping"]})', f'    public static let {name}Token = SpringToken(mass: {token["mass"]}, stiffness: {token["stiffness"]}, damping: {token["damping"]})', f'    public static let {name}Animation: Animation = .spring({name})']
    lines += ['', '    public static func interpolating(_ s: SpringToken) -> Animation {', '        .interpolatingSpring(mass: s.mass, stiffness: s.stiffness, damping: s.damping, initialVelocity: 0)', '    }', '', '    public enum Press {', f'        public static let scale: CGFloat = {tokens["press"]["scale"]}', f'        public static let haptic: SensoryFeedback = .impact(weight: .{tokens["press"]["haptic"].removeprefix("impact-")})', '    }', '', '    public enum Role: CaseIterable {']
    for name, token in items(tokens['roles']):
        lines += [f"        /// {token['usage']}", f'        case {camel(name)}']
    lines += ['', '        public var animation: Animation? {', '            switch self {']
    for name, token in items(tokens['roles']):
        value = 'nil' if token['spring'] == 'system' else f'{token["spring"]}Animation'
        lines += [f'            case .{camel(name)}: {value}']
    lines += ['            }', '        }']
    for prop, swift_type in [('staggerDelay', 'Double'), ('offsetY', 'CGFloat')]:
        lines += [f'        public var {prop}: {swift_type} {{', '            switch self {']
        for name, token in items(tokens['roles']):
            if prop in token:
                lines += [f'            case .{camel(name)}: {token[prop]}']
        lines += ['            default: 0', '            }', '        }']
    # The existing schema stores the float appearance scale in the role usage.
    # Preserve that source value instead of inventing or modifying a JSON token.
    float_scale = re.search(r'缩放 ([0-9.]+)', tokens['roles']['float-card']['usage'])
    if not float_scale:
        raise ValueError('motion.roles.float-card.usage must specify its appearance scale')
    lines += ['        public var initialScale: CGFloat {', '            switch self {', f'            case .floatCard: {float_scale[1]}', '            default: 1', '            }', '        }']
    lines += ['    }', '', '    public enum Property { case movement, opacity }', f'    public static let reduceMotionAnimation: Animation = .spring({tokens["reduceMotion"]["spring"]})', 
              '    /// The one entry for every animation: name the change by its role where the state changes.',
              '    /// Normal motion: the role\'s spring (sheet is nil: the native presenter owns its spring).',
              '    /// Reduced motion is decided here and nowhere else. `property` says what the change still does then:',
              '    /// `.movement` (offset, scale, rotation, size, scroll, numeric replacement) jumps to its end state;',
              '    /// `.opacity` (opacity, color, a crossfade between contents) crossfades with `reduceMotionAnimation`.',
              '    /// Where the state changes, pass `.movement`: a crossfading transaction would drag layout along.',
              '    /// A view that should still fade carries it on its own transition:',
              '    /// `.transition(t.animation(DSMotion.animation(role, reduceMotion:, property: .opacity)))`.',
              '    /// `.opacity` on `.animation(_:value:)` is only for a single view whose change is colour or opacity alone.',
              '    public static func animation(_ role: Role, reduceMotion: Bool) -> Animation? {', '        animation(role, reduceMotion: reduceMotion, property: .movement)', '    }', '    public static func animation(_ role: Role, reduceMotion: Bool, property: Property) -> Animation? {',
              '        if reduceMotion { return property == .opacity ? reduceMotionAnimation : nil }', '        return role.animation', '    }', '', '    public enum Haptic {']
    for name, value in items(tokens['haptics']):
        lines += [f'        public static let {camel(name)}: SensoryFeedback = .{value}']
    lines += ['    }', '', '    public struct LoopToken {', '        public let phases: [Double]', '        public let property: String', '        public let spring: Spring', '        public let hold: Double', '        public var animation: Animation { .spring(spring).delay(hold) }', '    }', '    public enum Loop {']
    for name, token in items(tokens['loops']):
        lines += [f"        /// {token['usage']}", f'        public static let {camel(name)} = LoopToken(phases: {literal(token["phases"])}, property: {literal(token["property"])}, spring: {token["spring"]}, hold: {token["hold"]})']
    lines += ['    }', '}', '']
    return '\n'.join(lines)


def outputs(data):
    return {'DSTheme.swift': theme(data), 'DSMotion.swift': motion(data)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    data = json.loads((ROOT / 'design-tokens.json').read_text(encoding='utf-8'))
    stale = False
    for name, expected in outputs(data).items():
        path = OUTPUT / name
        actual = path.read_text(encoding='utf-8') if path.exists() else ''
        if args.check:
            if actual != expected:
                stale = True
                sys.stdout.writelines(difflib.unified_diff(actual.splitlines(keepends=True), expected.splitlines(keepends=True), fromfile=str(path.relative_to(ROOT)), tofile=f'{name} (generated)'))
        else:
            path.write_text(expected, encoding='utf-8')
            print(path.relative_to(ROOT))
    if stale:
        raise SystemExit(1)
    if args.check:
        print('Design tokens: PASS (generated Swift matches design-tokens.json)')


if __name__ == '__main__':
    main()
