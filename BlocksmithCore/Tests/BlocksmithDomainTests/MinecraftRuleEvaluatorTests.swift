import XCTest
@testable import BlocksmithDomain

final class MinecraftRuleEvaluatorTests: XCTestCase {
    func testNilAndEmptyRulesAllowByDefault() {
        XCTAssertTrue(MinecraftRuleEvaluator.isAllowed(rules: nil, in: .macOSAppleSilicon))
        XCTAssertTrue(MinecraftRuleEvaluator.isAllowed(rules: [], in: .macOSAppleSilicon))
    }

    func testMatchesMacOSAndArchitectureNormalization() {
        let arm64Rule = [
            MinecraftRule(
                action: .allow,
                os: .init(name: "osx", arch: "aarch64")
            ),
        ]
        XCTAssertTrue(MinecraftRuleEvaluator.isAllowed(rules: arm64Rule, in: .macOSAppleSilicon))
        XCTAssertFalse(MinecraftRuleEvaluator.isAllowed(rules: arm64Rule, in: .macOSIntel))

        let x86Rule = [
            MinecraftRule(
                action: .allow,
                os: .init(name: "osx", arch: "amd64")
            ),
        ]
        XCTAssertFalse(MinecraftRuleEvaluator.isAllowed(rules: x86Rule, in: .macOSAppleSilicon))
        XCTAssertTrue(MinecraftRuleEvaluator.isAllowed(rules: x86Rule, in: .macOSIntel))
    }

    func testLastMatchingRuleWinsAndRegexVersionMatches() {
        let rules = [
            MinecraftRule(action: .allow),
            MinecraftRule(action: .disallow, os: .init(name: "osx", version: "^14\\.")),
        ]

        XCTAssertFalse(
            MinecraftRuleEvaluator.isAllowed(
                rules: rules,
                in: EvaluationEnvironment(os: .osx, arch: .arm64, osVersion: "14.5")
            )
        )
        XCTAssertTrue(
            MinecraftRuleEvaluator.isAllowed(
                rules: rules,
                in: EvaluationEnvironment(os: .osx, arch: .arm64, osVersion: "15.1")
            )
        )
    }

    func testFeatureRulesCheckEnvironmentFeatures() {
        let customResRule = [
            MinecraftRule(
                action: .allow,
                features: ["has_custom_resolution": true]
            ),
        ]

        XCTAssertFalse(MinecraftRuleEvaluator.isAllowed(rules: customResRule, in: .macOSAppleSilicon))

        let enabledEnv = EvaluationEnvironment(
            os: .osx,
            arch: .arm64,
            features: ["has_custom_resolution": true]
        )
        XCTAssertTrue(MinecraftRuleEvaluator.isAllowed(rules: customResRule, in: enabledEnv))
    }
}
