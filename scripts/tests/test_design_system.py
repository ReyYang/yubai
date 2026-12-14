#!/usr/bin/env python3
"""Linux contracts for token regeneration, hosted targets and record-failure handling."""
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[2]


def module(name):
    spec = importlib.util.spec_from_file_location(name.replace('-', '_'), ROOT / 'scripts' / (name + '.py'))
    loaded = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(loaded)
    return loaded


GEN = module('generate-design-tokens')
RECORD = module('check-ds-snapshot-result')
DOCS = module('check_docs')


class SourceLintTests(unittest.TestCase):
    def test_lint_and_its_self_tests_pass(self):
        result = subprocess.run([sys.executable, str(ROOT / 'scripts/ui_consistency.py'), '--self-test'],
                                cwd=ROOT, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


class DocGuardTests(unittest.TestCase):
    def make_repo(self, directory):
        root = Path(directory)
        (root / 'AGENTS.md').write_text('# Map\nSee [DESIGN](DESIGN.md)\n')
        (root / 'DESIGN.md').write_text('# Design\nSee [CONTEXT](CONTEXT.md)\n')
        (root / 'CONTEXT.md').write_text('# Context\n| 旧词 | 改用 |\n|---|---|\n| 会回来的账单 | 固定收支 |\n')
        (root / 'Sources/YubaiCore').mkdir(parents=True)
        (root / 'Sources/YubaiCore/AGENTS.md').write_text('# Core\n')
        (root / 'Package.swift').write_text(
            'let p = Package(targets: [.target(name: "YubaiCore", exclude: ["AGENTS.md"])])\n'
        )
        return root

    def test_clean_repo_passes_all_doc_checks(self):
        with tempfile.TemporaryDirectory() as directory:
            root = self.make_repo(directory)
            self.assertEqual(DOCS.check_all(root), [])

    def test_line_limits_enforced(self):
        with tempfile.TemporaryDirectory() as directory:
            root = self.make_repo(directory)
            (root / 'DESIGN.md').write_text('\n'.join(f'line {i}' for i in range(150)) + '\n')
            (root / 'CONTEXT.md').write_text('\n'.join(f'line {i}' for i in range(80)) + '\n')
            self.assertEqual(DOCS.check_line_limits(root), [])
            (root / 'AGENTS.md').write_text('\n'.join(f'line {i}' for i in range(81)) + '\n')
            (root / 'DESIGN.md').write_text('\n'.join(f'line {i}' for i in range(151)) + '\n')
            (root / 'CONTEXT.md').write_text('\n'.join(f'line {i}' for i in range(81)) + '\n')
            errors = DOCS.check_line_limits(root)
            self.assertTrue(any('AGENTS.md' in e and 'exceeds limit of 80' in e for e in errors), errors)
            self.assertTrue(any('DESIGN.md' in e and 'exceeds limit of 150' in e for e in errors), errors)
            self.assertTrue(any('CONTEXT.md' in e and 'exceeds limit of 80' in e for e in errors), errors)

    def test_broken_links_detected_and_code_blocks_ignored(self):
        with tempfile.TemporaryDirectory() as directory:
            root = self.make_repo(directory)
            (root / 'DESIGN.md').write_text('```\n[ignored](missing.md)\n```\n[broken](does-not-exist.md#sec)\n')
            errors = DOCS.check_links(root)
            self.assertEqual(len(errors), 1, errors)
            self.assertIn('does-not-exist.md', errors[0])

    def test_privacy_opendesign_and_old_round_drift_detected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = self.make_repo(directory)
            (root / 'docs').mkdir()
            (root / 'docs/sample.md').write_text(
                'Mail: test123@qq.com\n'
                'Personal Team `AB12CD34EF`\n'
                'Legacy OpenDesign canvas\n'
                '第四十七轮返修口径\n'
                '会回来的账单\n'
            )
            errors = DOCS.check_privacy_and_drift(root)
            joined = '\n'.join(errors)
            self.assertIn('personal email', joined)
            self.assertIn('personal Apple Team ID', joined)
            self.assertIn('OpenDesign', joined)
            self.assertIn('obsolete round', joined)
            self.assertIn('obsolete fixed-flow term', joined)

    def test_package_exclusions_consistency_enforced(self):
        with tempfile.TemporaryDirectory() as directory:
            root = self.make_repo(directory)
            (root / 'Sources/YubaiCore/CLAUDE.md').write_text('@AGENTS.md\n')
            errors = DOCS.check_package_exclusions(root)
            self.assertTrue(any('missing exclude entry "CLAUDE.md"' in e for e in errors), errors)
            (root / 'Package.swift').write_text(
                'let p = Package(targets: [.target(name: "YubaiCore", exclude: ["AGENTS.md", "CLAUDE.md", "Ghost.md"])])\n'
            )
            errors = DOCS.check_package_exclusions(root)
            self.assertTrue(any('excludes missing path "Ghost.md"' in e for e in errors), errors)


class TokenGenerationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = json.loads((ROOT / 'design-tokens.json').read_text())
        cls.outputs = GEN.outputs(cls.data)

    def test_checked_in_files_are_exactly_reproducible(self):
        self.assertEqual(self.outputs, GEN.outputs(self.data))
        for name, content in self.outputs.items():
            self.assertTrue(content.startswith(GEN.HEADER))
            self.assertEqual((GEN.OUTPUT / name).read_text(), content)

    def test_rgba_keeps_srgb_channels_and_alpha(self):
        self.assertEqual(GEN.rgba('#112233'), ('0x112233', '1'))
        self.assertEqual(GEN.rgba('#11223380'), ('0x112233', '128 / 255.0'))
        self.assertIn('lightAlpha: 191 / 255.0, darkAlpha: 191 / 255.0', self.outputs['DSTheme.swift'])
        self.assertIn('lightAlpha: 82 / 255.0, darkAlpha: 128 / 255.0', self.outputs['DSTheme.swift'])
        with self.assertRaises(ValueError):
            GEN.rgba('#123')

    def test_every_spring_preserves_its_physical_parameters(self):
        motion = self.outputs['DSMotion.swift']
        for name, token in GEN.items(self.data['motion']['springs']):
            arguments = f'mass: {token["mass"]}, stiffness: {token["stiffness"]}, damping: {token["damping"]}'
            self.assertIn(f'static let {name} = Spring({arguments})', motion)
            self.assertIn(f'static let {name}Token = SpringToken({arguments})', motion)
            self.assertIn(f'static let {name}Animation: Animation = .spring({name})', motion)
        self.assertIn('initialVelocity: 0', motion)
        self.assertIn('case .floatCard: 0.96', motion)
        self.assertNotRegex(motion, r'\.(easeIn|easeOut|easeInOut|linear|timingCurve)\b')

    def test_families_are_read_from_json(self):
        changed = json.loads(json.dumps(self.data))
        changed['typography']['families']['num']['swift'] = 'monospaced'
        changed['typography']['families']['num']['monospacedDigit'] = False
        output = GEN.theme(changed)
        self.assertIn('case .num: .monospaced', output)
        self.assertIn('relativeTo: .largeTitle, monospacedDigit: false', output)

    def test_naming_and_negative_tracking(self):
        self.assertEqual([GEN.camel(value) for value in ('ink-2', 'accent-soft', 'n-spine-lg')], ['ink2', 'accentSoft', 'nSpineLg'])
        self.assertIn('static let s12: CGFloat = 12', self.outputs['DSTheme.swift'])
        self.assertIn('tracking: -0.3', self.outputs['DSTheme.swift'])
        self.assertIn('Capsule(style: .continuous)', self.outputs['DSTheme.swift'])

    def test_icons_emit_all_glyphs_with_path_data(self):
        theme = self.outputs['DSTheme.swift']
        self.assertIn('enum Icon: String, CaseIterable, Identifiable, Sendable', theme)
        self.assertIn('static let grid: CGFloat = 24', theme)
        self.assertNotIn('static let outline', theme)
        for name, token in GEN.items(self.data['icon']['glyphs']):
            self.assertIn(f'case {GEN.camel(name)} = {GEN.literal(name)}', theme)
            self.assertIn(GEN.literal(token['d']), theme)
            if 'stroke' in token:
                self.assertIn(GEN.literal(token['stroke']['d']), theme)

    def test_shadow_has_four_fields_and_separate_scheme_opacity(self):
        theme = self.outputs['DSTheme.swift']
        shadow = theme.split('struct Shadow {', 1)[1].split('enum Icon', 1)[0]
        self.assertEqual(re.findall(r'^        public let (\w+):', shadow, re.M), ['color', 'radius', 'x', 'y'])
        self.assertIn('lightAlpha: 0.22, darkAlpha: 0.55', shadow)
        self.assertNotIn('spread', shadow)

    def test_increase_contrast_values_switch_on_the_system_setting(self):
        theme = self.outputs['DSTheme.swift']
        self.assertIn('traits.accessibilityContrast == .high', theme)
        self.assertIn('static let ink3: SwiftUI.Color = DS.adaptive(0x6A604F, 0xA89D88, lightAlpha: 1, darkAlpha: 1, contrast: (0x534939, 0xC6BDA9))', theme)
        self.assertIn('contrast: (0x8E836D, 0x827865)', theme)
        self.assertIn('contrast: (0x8A8272, 0x817A6B)', theme)
        self.assertNotIn('enum Material', theme)
        self.assertIn('static let iconQuiet: SwiftUI.Color = DS.adaptive(0x6A604F, 0xA89D88, lightAlpha: 191 / 255.0, darkAlpha: 191 / 255.0, contrast: (0x534939, 0xC6BDA9))', theme)

    def test_contrast_values_must_be_opaque(self):
        data = json.loads(json.dumps(self.data))
        data['color']['ink-3']['contrast']['light'] = '#534939BF'
        with self.assertRaisesRegex(ValueError, 'ink-3.contrast.light must be opaque'):
            GEN.theme(data)

    def test_check_is_read_only_and_reports_missing_and_stale_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'scripts').mkdir()
            (root / GEN.OUTPUT_DIR).mkdir(parents=True)
            (root / 'scripts/generate-design-tokens.py').write_text((ROOT / 'scripts/generate-design-tokens.py').read_text())
            (root / 'design-tokens.json').write_text(json.dumps(self.data))
            command = [sys.executable, str(root / 'scripts/generate-design-tokens.py')]
            missing = subprocess.run(command + ['--check'], capture_output=True, text=True)
            self.assertEqual(missing.returncode, 1)
            self.assertFalse((root / GEN.OUTPUT_DIR / 'DSTheme.swift').exists())
            self.assertEqual(subprocess.run(command, capture_output=True).returncode, 0)
            self.assertEqual(subprocess.run(command + ['--check'], capture_output=True).returncode, 0)
            stale = root / GEN.OUTPUT_DIR / 'DSMotion.swift'
            stale.write_text(stale.read_text().replace('stiffness: 300', 'stiffness: 301'))
            before = stale.read_bytes()
            result = subprocess.run(command + ['--check'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn(f'--- {GEN.OUTPUT_DIR}/DSMotion.swift', result.stdout)
            self.assertIn('+    public static let snappy = Spring(mass: 1, stiffness: 300, damping: 22)', result.stdout)
            self.assertEqual(stale.read_bytes(), before)


class HostedProjectTests(unittest.TestCase):
    def test_generated_project_is_stable_and_snapshot_link_is_test_only(self):
        paths = [ROOT / 'Yubai.xcodeproj/project.pbxproj', ROOT / 'Yubai.xcodeproj/xcshareddata/xcschemes/Yubai.xcscheme']
        before = [path.read_bytes() for path in paths]
        resolved = (ROOT / 'Package.resolved').read_bytes()
        result = subprocess.run([sys.executable, str(ROOT / 'scripts/generate-project.py')], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([path.read_bytes() for path in paths], before)
        self.assertEqual((ROOT / 'Package.resolved').read_bytes(), resolved)
        pbx = paths[0].read_text()
        def ident(name):
            return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
        def obj(name):
            return re.search(r'^' + ident(name) + r' = (.*?)(?=\n[0-9A-F]{24} = |\n}; rootObject)', pbx, re.M | re.S)[1]
        self.assertIn('kind = exactVersion; version = 1.19.6;', obj('snapshot-package'))
        self.assertNotIn(ident('snapshot-package-product'), obj('target'))
        self.assertIn(ident('snapshot-package-product'), obj('snapshot-target'))
        self.assertNotIn(ident('snapshot-link'), obj('frameworks'))
        self.assertIn(ident('snapshot-link'), obj('snapshot-frameworks'))
        self.assertIn('BUNDLE_LOADER = "$(TEST_HOST)"', obj('snapshot-config:Debug'))
        self.assertIn('TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Yubai.app/Yubai"', obj('snapshot-config:Debug'))
        # Folder synchronized groups: the project names folders, never a Swift file.
        self.assertNotRegex(pbx, r'\.swift\b')
        synced = {name: obj(name) for name in ('app-group', 'widgets-group', 'ui-test-group', 'core-test-group', 'snapshot-group')}
        for name, value in synced.items():
            self.assertIn('isa = PBXFileSystemSynchronizedRootGroup;', value, name)
        self.assertIn('path = "Sources/YubaiApp";', synced['app-group'])
        self.assertIn('explicitFolders = ("Fixtures",);', synced['core-test-group'])
        self.assertIn('"App/State/AGENTS.md","App/State/CLAUDE.md",', obj('app-group-exceptions'))
        self.assertIn('"__Snapshots__",', obj('snapshot-group-exceptions'))
        for target, folder in (('target', 'app-group'), ('widget-target', 'widgets-group'), ('ui-target', 'ui-test-group'),
                               ('core-test-target', 'core-test-group'), ('snapshot-target', 'snapshot-group')):
            self.assertIn(f'fileSystemSynchronizedGroups = ({ident(folder)},);', obj(target), target)
        # Only the app's own target reads Sources/YubaiApp; the widget and UI tests share no App source.
        app_group_users = [t for t in ('target', 'widget-target', 'ui-target', 'core-test-target', 'snapshot-target') if ident('app-group') in obj(t)]
        self.assertEqual(app_group_users, ['target'])
        # Plists and entitlements sit outside every synchronized folder.
        self.assertIn('INFOPLIST_FILE = Config/App/Info.plist;', obj('target-config:Debug'))
        self.assertIn('INFOPLIST_FILE = Config/Widgets/Info.plist;', obj('widget-config:Debug'))
        for folder in ('Sources/YubaiApp', 'Sources/YubaiWidgets'):
            self.assertEqual(sorted(p.name for p in (ROOT / folder).rglob('*') if p.suffix in ('.plist', '.entitlements')), [])
        # YubaiWidgetSupport is linked by the app and the widget, never by the hosted snapshot bundle.
        support = set(re.findall(r'^([0-9A-F]{24}) = \{isa = XCSwiftPackageProductDependency; [^\n]*productName = YubaiWidgetSupport;', pbx, re.M))
        self.assertEqual(support, {ident('widget-support-dependency'), ident('widget-support')})
        self.assertIn(ident('widget-support-link'), obj('frameworks'))
        self.assertIn(ident('widget-support-link-extension'), obj('widget-frameworks'))
        support_links = {m for p in support for m in re.findall(r'^([0-9A-F]{24}) = \{isa = PBXBuildFile; productRef = ' + p + ';', pbx, re.M)}
        for ref in support | support_links:
            for name in ('snapshot-target', 'snapshot-frameworks', 'ui-target', 'ui-test-frameworks', 'core-test-target', 'core-test-frameworks'):
                self.assertNotIn(ref, obj(name), name)
        # The app and the widget link the design-system product; the hosted
        # snapshot bundle uses the host's copy instead of linking a second one.
        self.assertIn('productName = YubaiDesignSystem;', obj('design-system-dependency'))
        self.assertIn(ident('design-system-link'), obj('frameworks'))
        self.assertIn(ident('widget-design-system-link'), obj('widget-frameworks'))
        # Resolve by product name so any second YubaiDesignSystem reference is caught, not only the app's IDs.
        ds_products = set(re.findall(r'^([0-9A-F]{24}) = \{isa = XCSwiftPackageProductDependency; [^\n]*productName = YubaiDesignSystem;', pbx, re.M))
        ds_links = {m for p in ds_products for m in re.findall(r'^([0-9A-F]{24}) = \{isa = PBXBuildFile; productRef = ' + p + ';', pbx, re.M)}
        self.assertTrue(ds_products)
        for ref in ds_products | ds_links:
            self.assertNotIn(ref, obj('snapshot-target'))
            self.assertNotIn(ref, obj('snapshot-frameworks'))
        self.assertNotIn('Sources/YubaiDesignSystem', pbx)
        testables = ET.parse(paths[1]).findall('./TestAction/Testables/TestableReference/BuildableReference')
        self.assertIn('YubaiDesignSystemTests', [element.attrib['BlueprintName'] for element in testables])

    def test_adding_or_moving_swift_files_leaves_the_project_untouched(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'scripts').mkdir()
            shutil.copy(ROOT / 'scripts/generate-project.py', root / 'scripts')
            (root / 'Sources/YubaiApp/App/State').mkdir(parents=True)
            (root / 'Sources/YubaiApp/App/State/AGENTS.md').write_text('rules')
            def generate():
                subprocess.run([sys.executable, str(root / 'scripts/generate-project.py')], check=True, capture_output=True)
                return (root / 'Yubai.xcodeproj/project.pbxproj').read_bytes()
            before = generate()
            (root / 'Sources/YubaiApp/Features/Home').mkdir(parents=True)
            (root / 'Sources/YubaiApp/Features/Home/Added.swift').write_text('struct Added {}')
            (root / 'Tests/YubaiUITests').mkdir(parents=True)
            (root / 'Tests/YubaiUITests/AddedTests.swift').write_text('final class AddedTests {}')
            self.assertEqual(generate(), before)
            (root / 'Sources/YubaiApp/Features/Home/Added.swift').rename(root / 'Sources/YubaiApp/Moved.swift')
            self.assertEqual(generate(), before)
            (root / 'Sources/YubaiApp/Moved.swift').unlink()
            (root / 'Tests/YubaiUITests/AddedTests.swift').unlink()
            self.assertEqual(generate(), before)


class RecordingResultTests(unittest.TestCase):
    def summary(self, message='Record mode is on. Automatically recorded snapshot: /tmp/test.png'):
        return {'result': 'Failed', 'totalTestCount': 1, 'passedTests': 0, 'failedTests': 1,
                'skippedTests': 0, 'testFailures': [{'testName': 'DesignSystemSnapshotTests.testGallerySections', 'failureText': message}]}

    def test_expected_recording_assertions_are_accepted(self):
        self.assertTrue(RECORD.recording_only(self.summary(), 20))
        self.assertTrue(RECORD.recording_only(self.summary('No reference was found on disk. Automatically recorded snapshot: /tmp/image.png'), 20))

    def test_mismatches_and_export_errors_are_failures(self):
        for message in ('Snapshot does not match reference', 'PNG export failed', 'Application crashed', 'XCTAssertEqual failed', 'Timed out', ''):
            self.assertFalse(RECORD.recording_only(self.summary(message), 20), message)

    def test_incomplete_or_missing_runs_cannot_pass(self):
        for count in (0, 1, 14, 19, 21):
            self.assertFalse(RECORD.recording_only(self.summary(), count))
        for key, value in (('totalTestCount', 0), ('failedTests', 0), ('skippedTests', 1), ('testFailures', []), ('result', 'Stopped')):
            summary = self.summary(); summary[key] = value
            self.assertFalse(RECORD.recording_only(summary, 20), key)
        summary = self.summary()
        summary['testFailures'][0]['testName'] = 'OtherTests.testUnexpected'
        self.assertFalse(RECORD.recording_only(summary, 20))

    def test_a_second_unexpected_failure_stays_failing(self):
        summary = self.summary()
        summary['testFailures'].append({'testName': 'DesignSystemSnapshotTests.testGallerySections', 'failureText': 'PNG export failed'})
        self.assertFalse(RECORD.recording_only(summary, 20))


class PNGValidationTests(unittest.TestCase):
    @staticmethod
    def png(colour_type, scanlines, *, depth=8, interlace=0, transparency=None):
        """Build a 2×2 PNG from already-filtered bytes, with two IDAT chunks."""
        def chunk(kind, data):
            return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
        header = struct.pack('>IIBBBBB', 2, 2, depth, colour_type, 0, 0, interlace)
        compressed = zlib.compress(scanlines)
        middle = len(compressed) // 2
        return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
                + (chunk(b'tRNS', transparency) if transparency is not None else b'')
                + chunk(b'IDAT', compressed[:middle]) + chunk(b'IDAT', compressed[middle:])
                + chunk(b'IEND', b''))

    def test_single_flat_colour_is_rejected_for_all_supported_types_and_filters(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'flat.png'
            for depth, colour_type, pixel in (
                (8, 0, b'\x50'), (8, 2, b'\x50\x64\x78'),
                (8, 4, b'\x50\xff'), (8, 6, b'\x50\x64\x78\xff'),
                (16, 0, b'\x50\x13'), (16, 2, b'\x50\x13\x64\x27\x78\x39'),
                (16, 4, b'\x50\x13\xff\xff'), (16, 6, b'\x50\x13\x64\x27\x78\x39\xff\xff'),
            ):
                zero = bytes(len(pixel))
                half = bytes(value - value // 2 for value in pixel)
                # Known encodings of two identical rows of two identical pixels.
                scanlines = (
                    (b'\x00' + pixel * 2) * 2,                         # None
                    (b'\x01' + pixel + zero) * 2,                      # Sub
                    b'\x02' + pixel * 2 + b'\x02' + zero * 2,           # Up
                    b'\x03' + pixel + half + b'\x03' + half + zero,     # Average
                    b'\x04' + pixel + zero + b'\x04' + zero * 2,         # Paeth
                )
                for filter_type, encoded in enumerate(scanlines):
                    with self.subTest(depth=depth, colour_type=colour_type, filter_type=filter_type):
                        path.write_bytes(self.png(colour_type, encoded, depth=depth))
                        self.assertIn('flat colour', RECORD.png_blank_reason(path))

    def test_transparent_images_with_varying_hidden_colours_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'transparent.png'
            for colour_type, scanlines in (
                (4, b'\x00\x10\x00\x80\x00\x00\xc0\x00\xff\x00'),
                (6, b'\x00' + bytes((10, 20, 30, 0, 90, 80, 70, 0))
                    + b'\x00' + bytes((100, 120, 130, 0, 200, 210, 220, 0))),
            ):
                with self.subTest(colour_type=colour_type):
                    path.write_bytes(self.png(colour_type, scanlines))
                    self.assertIn('fully transparent', RECORD.png_blank_reason(path))

    def test_visible_variation_in_the_last_pixel_is_accepted(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'visible.png'
            for colour_type, pixel in ((0, b'\x50'), (2, b'\x50\x64\x78'),
                                       (4, b'\x00\xff'), (6, b'\x00\x00\x00\xff')):
                with self.subTest(colour_type=colour_type):
                    zero = bytes(len(pixel))
                    path.write_bytes(self.png(colour_type, b'\x00' + zero * 2 + b'\x00' + zero + pixel))
                    self.assertIsNone(RECORD.png_blank_reason(path))

    def test_16_bit_rgba_with_visible_variation_is_accepted(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'rgba16.png'
            for alpha in (1, 0x100, 0xffff):
                with self.subTest(alpha=alpha):
                    pixel = struct.pack('>4H', 0x1234, 0x5678, 0x9abc, alpha)
                    changed = struct.pack('>4H', 0x1234, 0x5678, 0x9abd, alpha)
                    scanlines = b'\x00' + pixel * 2 + b'\x00' + pixel + changed
                    path.write_bytes(self.png(6, scanlines, depth=16))
                    self.assertIsNone(RECORD.png_blank_reason(path))

    def test_16_bit_fully_transparent_images_with_varying_hidden_colours_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'transparent16.png'
            for colour_type, rows in (
                (4, ((0x1234, 0, 0x5678, 0), (0x9abc, 0, 0xdef0, 0))),
                (6, ((0x1234, 0x5678, 0x9abc, 0, 0xdef0, 0x2468, 0x1357, 0),
                     (0x9876, 0x5432, 0x10fe, 0, 0xdcba, 0x8642, 0x7531, 0))),
            ):
                with self.subTest(colour_type=colour_type):
                    scanlines = b''.join(b'\x00' + struct.pack('>' + 'H' * len(row), *row) for row in rows)
                    path.write_bytes(self.png(colour_type, scanlines, depth=16))
                    self.assertIn('fully transparent', RECORD.png_blank_reason(path))

    def test_transparency_keys_use_the_full_sample_depth(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'keyed.png'
            for depth in (8, 16):
                for colour_type, samples in ((0, (0x50,)), (2, (0x50, 0x64, 0x78))):
                    with self.subTest(depth=depth, colour_type=colour_type):
                        samples = tuple(value << (depth - 8) for value in samples)
                        transparency = struct.pack('>' + 'H' * len(samples), *samples)
                        pixel = bytes(samples) if depth == 8 else transparency
                        blank = (b'\x00' + pixel * 2) * 2
                        path.write_bytes(self.png(colour_type, blank, depth=depth, transparency=transparency))
                        self.assertIn('fully transparent', RECORD.png_blank_reason(path))
                        visible = blank[:-1] + bytes([blank[-1] + 1])
                        path.write_bytes(self.png(colour_type, visible, depth=depth, transparency=transparency))
                        self.assertIsNone(RECORD.png_blank_reason(path))

    def test_malformed_and_unsupported_images_are_rejected(self):
        valid = self.png(0, b'\x00\x10\x20\x00\x30\x40')
        images = (
            b'not a PNG', valid[:20], valid[:-12], valid[:-1] + bytes([valid[-1] ^ 1]),
            self.png(0, b'\x00\x10\x20\x00\x30\x40', depth=4),
            self.png(0, b'\x00\x10\x20\x00\x30\x40', depth=16),
            self.png(0, b'\x00\x10\x20\x00\x30\x40', interlace=1),
            self.png(3, b'\x00\x10\x20\x00\x30\x40'),
            self.png(0, b'\x05\x10\x20\x00\x30\x40'),
            self.png(0, b'\x00\x10\x20\x05\x30\x40'),
            self.png(0, b'\x00\x10\x20'),
        )
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'invalid.png'
            for index, data in enumerate(images):
                with self.subTest(image=index):
                    path.write_bytes(data)
                    with self.assertRaises(ValueError):
                        RECORD.png_blank_reason(path)

    def test_cli_rejects_blank_exports_even_when_recording_assertions_are_expected(self):
        valid = self.png(0, b'\x00\x10\x20\x00\x30\x40')
        blanks = (
            self.png(4, b'\x00\x10\x00\x80\x00\x00\xc0\x00\xff\x00'),
            self.png(2, (b'\x00' + bytes((50, 100, 150)) * 2) * 2),
        )
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            summary = root / 'summary.json'
            summary.write_text(json.dumps(RecordingResultTests().summary()))
            for index in range(19):
                (root / f'section-{index}.png').write_bytes(valid)
            path = root / 'components-skeleton-light.png'
            path.write_bytes(valid)
            # CI validates successful comparisons as well as expected record failures.
            for summary_args in ([], [str(summary)]):
                command = [sys.executable, str(ROOT / 'scripts/check-ds-snapshot-result.py'),
                           *summary_args, '--png-dir', str(root)]
                result = subprocess.run(command, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                for blank in blanks:
                    path.write_bytes(blank)
                    result = subprocess.run(command, capture_output=True, text=True)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f'Blank PNG {path.name}', result.stderr)
                path.unlink()
                result = subprocess.run(command, capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Expected 20 PNGs, found 19', result.stderr)
                path.write_bytes(valid)


if __name__ == '__main__':
    unittest.main()
