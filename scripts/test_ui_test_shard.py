#!/usr/bin/env python3
"""Tests for scripts/ci/ui-test-shard.py without running Xcode or simulators."""

import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/ci/ui-test-shard.py"

SPEC = importlib.util.spec_from_file_location("ui_test_shard", SCRIPT)
assert SPEC is not None and SPEC.loader is not None
SHARD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SHARD)


class UiTestShardTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="clove-ui-shard-test-")
        self.addCleanup(self.temporary.cleanup)
        self.tests_dir = Path(self.temporary.name) / "CloveUITests"
        self.tests_dir.mkdir()

    def write_swift(self, relative_path: str, content: str) -> None:
        path = self.tests_dir / relative_path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")

    def test_discovers_classes_and_extensions_while_ignoring_non_test_constructs(self):
        self.write_swift(
            "CloveSmokeTests.swift",
            """
            import XCTest
            final class CloveSmokeTests: XCTestCase {
                @MainActor
                func testMainScreensOpen() {}
            }
            """,
        )
        self.write_swift(
            "BrowsingRegressionTests.swift",
            """
            import XCTest
            extension CloveFlowTests {
                @MainActor @objc
                func testAlpha() {
                    let msg = "fake func testInString() \\(helper("inner") { func testNested() {} })"
                    // func testCommentedOut() {}
                    /*
                       /* nested comment */
                       func testInBlockComment() {}
                    */
                    func testLocalFunctionInsideTest() {}
                    _ = msg
                }

                private var helperFlag: Bool { true }
                func testBeta() async throws {}
            }
            """,
        )
        self.write_swift(
            "CloveFlowTests.swift",
            """
            import XCTest
            final class CloveFlowTests: XCTestCase {
                private let someFlag = true
                func testGamma() throws {}
                private func testPrivateHelper() {}
                fileprivate func testFileprivateHelper() {}
                static func testStaticHelper() {}
                func testWithArg(_ value: Int) {}
                func testReturningBool() -> Bool { true }
            }
            """,
        )
        self.write_swift(
            "SubclassUITests.swift",
            """
            import XCTest
            class BaseUITestCase: XCTestCase {}
            final class SubclassUITests: BaseUITestCase {
                func testDelta() {}
            }
            private extension CloveFlowTests {
                func testPrivateExtensionShouldSkip() {}
            }
            """,
        )

        discovered = SHARD.discover_ui_tests(self.tests_dir, {"CloveSmokeTests"})
        self.assertEqual(
            discovered,
            [
                ("CloveFlowTests", "testAlpha"),
                ("CloveFlowTests", "testBeta"),
                ("CloveFlowTests", "testGamma"),
                ("SubclassUITests", "testDelta"),
            ],
        )

    def test_raw_and_multiline_strings_do_not_corrupt_brace_depth(self):
        self.write_swift(
            "FlowTests.swift",
            '''
            import XCTest
            final class FlowTests: XCTestCase {
                func testOne() {
                    let raw = #"class Fake: XCTestCase { func testFake() {} } \\#(1 + 2)"#
                    let multi = """
                    func testInsideMultiline() {}
                    }
                    """
                    _ = (raw, multi)
                }

                func testTwo() {}
            }
            ''',
        )
        discovered = SHARD.discover_ui_tests(self.tests_dir, set())
        self.assertEqual(
            discovered,
            [("FlowTests", "testOne"), ("FlowTests", "testTwo")],
        )

    def test_extended_regex_literals_do_not_corrupt_brace_depth(self):
        self.write_swift(
            "RegexFlowTests.swift",
            r"""
            import XCTest
            final class RegexFlowTests: XCTestCase {
                func testWithRegexBraces() {
                    let single = #/[}]/#
                    let escaped = #/\/#[}]/#
                    let double = ##/[}/#]/##
                    let escapedDouble = ##/\/##[}]/##
                    let multi = #/
                        [}] # comment
                        [a-z]+
                    /#
                    _ = (single, escaped, double, escapedDouble, multi)
                }

                func testAfterRegex() {}
            }
            """.replace("let multi = #/\n", "let multi = #/   \n"),
        )
        discovered = SHARD.discover_ui_tests(self.tests_dir, set())
        self.assertEqual(
            discovered,
            [
                ("RegexFlowTests", "testAfterRegex"),
                ("RegexFlowTests", "testWithRegexBraces"),
            ],
        )

    def test_shards_partition_real_clove_ui_tests_with_no_duplicates_or_omissions(self):
        real_dir = ROOT / "CloveUITests"
        all_tests = SHARD.discover_ui_tests(real_dir, {"CloveSmokeTests"})
        self.assertGreaterEqual(len(all_tests), 60)
        self.assertNotIn(("CloveSmokeTests", "testMainScreensOpen"), all_tests)
        # Verify extension files with different filenames map to CloveFlowTests.
        self.assertIn(("CloveFlowTests", "testBrowsingFlowFromEntryToSettings"), all_tests)
        self.assertIn(("CloveFlowTests", "testBatchRenameOrdersChecksAndRenamesSelection"), all_tests)

        collected: list[str] = []
        shard_counts: list[int] = []
        for shard in range(1, 5):
            proc = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--shard",
                    str(shard),
                    "--total",
                    "4",
                    "--tests-dir",
                    str(real_dir),
                ],
                cwd=ROOT,
                text=True,
                capture_output=True,
                check=True,
            )
            lines = [line for line in proc.stdout.splitlines() if line.strip()]
            self.assertTrue(
                all(line.startswith("-only-testing:CloveUITests/") for line in lines),
                lines,
            )
            shard_counts.append(len(lines))
            collected.extend(lines)

        expected = SHARD.format_only_testing("CloveUITests", all_tests)
        self.assertEqual(len(collected), len(set(collected)))
        self.assertEqual(set(collected), set(expected))
        self.assertLessEqual(max(shard_counts) - min(shard_counts), 1)

    def test_invalid_shard_bounds_fail_nonzero(self):
        self.write_swift(
            "FlowTests.swift",
            "final class FlowTests: XCTestCase { func testOne() {} }\n",
        )
        for bad_shard in ("0", "5"):
            proc = subprocess.run(
                [
                    sys.executable,
                    str(SCRIPT),
                    "--shard",
                    bad_shard,
                    "--total",
                    "4",
                    "--tests-dir",
                    str(self.tests_dir),
                ],
                text=True,
                capture_output=True,
            )
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("--shard must be between 1 and 4", proc.stderr)


if __name__ == "__main__":
    unittest.main()
