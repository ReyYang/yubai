import XCTest
import SwiftUI
import YubaiDesignSystem

/// The one motion entry: every role's spring, and the Reduce Motion rule decided in one place.
final class DSMotionRulesTests: XCTestCase {
    private let springs: [DSMotion.Role: Animation?] = [
        .segmentedThumb: DSMotion.smoothAnimation, .accordion: DSMotion.standardAnimation, .chevronRotate: DSMotion.snappyAnimation,
        .rowEnter: DSMotion.smoothAnimation, .barGrow: DSMotion.standardAnimation, .number: DSMotion.standardAnimation,
        .floatCard: DSMotion.bouncyAnimation, .sheet: nil,
        .press: DSMotion.snappyAnimation, .pressDim: DSMotion.standardAnimation, .control: DSMotion.snappyAnimation,
        .menu: DSMotion.snappyAnimation, .layout: DSMotion.smoothAnimation, .scroll: DSMotion.smoothAnimation,
        .progress: DSMotion.smoothAnimation, .stateChange: DSMotion.standardAnimation, .popIn: DSMotion.bouncyAnimation,
        .dismiss: DSMotion.smoothAnimation, .entrySheet: DSMotion.smoothAnimation,
    ]

    func testEveryRoleHasItsSpring() {
        XCTAssertEqual(Set(springs.keys), Set(DSMotion.Role.allCases))
        for role in DSMotion.Role.allCases { XCTAssertEqual(role.animation, springs[role] ?? nil, "\(role)") }
    }

    func testNormalMotionIgnoresProperty() {
        for role in DSMotion.Role.allCases {
            XCTAssertEqual(DSMotion.animation(role, reduceMotion: false), role.animation, "\(role)")
            XCTAssertEqual(DSMotion.animation(role, reduceMotion: false, property: .movement), role.animation, "\(role)")
            XCTAssertEqual(DSMotion.animation(role, reduceMotion: false, property: .opacity), role.animation, "\(role)")
        }
    }

    func testReducedMotionJumpsMovementAndCrossfadesOpacity() {
        XCTAssertEqual(DSMotion.reduceMotionAnimation, DSMotion.smoothAnimation)
        for role in DSMotion.Role.allCases {
            XCTAssertNil(DSMotion.animation(role, reduceMotion: true), "\(role)")
            XCTAssertNil(DSMotion.animation(role, reduceMotion: true, property: .movement), "\(role)")
            XCTAssertEqual(DSMotion.animation(role, reduceMotion: true, property: .opacity), DSMotion.reduceMotionAnimation, "\(role)")
        }
    }
}
