#!/usr/bin/env python3
"""Unit tests for the change classifier and gate aggregator."""

import os
import unittest
from unittest import mock

import check_gate
import ci_changes
import ci_diff_base

AREA_MAP = {
    "qml-finals": "qml",
    "cpp-tidy": "cpp",
    "shell-sanitizers": "cpp",
    "build-parity": "shell",
    "runtime-smoke": "shell",
    "installer": "installer",
}


class DiffBaseTests(unittest.TestCase):
    def test_prepared_base_uses_two_dot(self) -> None:
        with mock.patch.dict(os.environ, {"CAELESTIA_DIFF_BASE": "origin/ci-base"}, clear=True):
            self.assertEqual(ci_diff_base.base_spec(), ("origin/ci-base", ".."))

    def test_raw_base_ref_uses_three_dot(self) -> None:
        with mock.patch.dict(os.environ, {"GITHUB_BASE_REF": "dev"}, clear=True):
            self.assertEqual(ci_diff_base.base_spec(), ("origin/dev", "..."))

    def test_push_uses_previous_commit(self) -> None:
        with mock.patch.dict(os.environ, {"GITHUB_EVENT_NAME": "push"}, clear=True):
            self.assertEqual(ci_diff_base.base_spec(), ("HEAD^", ".."))

    def test_no_context_returns_none(self) -> None:
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertIsNone(ci_diff_base.base_spec())


class ChangeClassifierTests(unittest.TestCase):
    def test_unavailable_diff_runs_everything(self) -> None:
        self.assertEqual(ci_changes.classify(None), {area: True for area in ci_changes.AREAS})

    def test_empty_diff_runs_nothing_heavy(self) -> None:
        self.assertEqual(ci_changes.classify([]), {area: False for area in ci_changes.AREAS})

    def test_docs_only_runs_nothing_heavy(self) -> None:
        self.assertEqual(ci_changes.classify(["README.md", "docs/TROUBLESHOOTING.md"]), {
            "shell": False, "cpp": False, "qml": False, "installer": False,
        })

    def test_qml_change_selected(self) -> None:
        areas = ci_changes.classify(["shell/modules/bar/Bar.qml"])
        self.assertTrue(areas["shell"])
        self.assertTrue(areas["qml"])
        self.assertFalse(areas["cpp"])
        self.assertFalse(areas["installer"])

    def test_cpp_change_selects_cpp_and_shell(self) -> None:
        areas = ci_changes.classify(["shell/plugin/src/plugin.cpp"])
        self.assertTrue(areas["shell"])
        self.assertTrue(areas["cpp"])
        self.assertFalse(areas["qml"])
        self.assertFalse(areas["installer"])

    def test_installer_change_selects_installer_only(self) -> None:
        areas = ci_changes.classify(["installer/tui/main.cpp"])
        self.assertTrue(areas["installer"])
        self.assertFalse(areas["shell"])
        self.assertFalse(areas["cpp"])

    def test_ci_change_runs_everything(self) -> None:
        self.assertEqual(ci_changes.classify([".github/workflows/validate.yml"]), {
            "shell": True, "cpp": True, "qml": True, "installer": True,
        })


class GateTests(unittest.TestCase):
    def evaluate(self, needs, changes, event_name, base_ref):
        return check_gate.evaluate(needs, changes, event_name, base_ref, AREA_MAP)

    def test_all_success(self) -> None:
        needs = {"changes": {"result": "success"}, "lint-python": {"result": "success"}}
        failures, _, ok = self.evaluate(needs, {}, "pull_request", "dev")
        self.assertTrue(ok)
        self.assertEqual(failures, [])

    def test_failure_fails_gate(self) -> None:
        needs = {"changes": {"result": "success"}, "lint-python": {"result": "failure"}}
        failures, _, ok = self.evaluate(needs, {}, "pull_request", "dev")
        self.assertFalse(ok)
        self.assertEqual(failures, ["lint-python"])

    def test_expected_area_skip_passes(self) -> None:
        needs = {"changes": {"result": "success"}, "build-parity": {"result": "skipped"}}
        failures, _, ok = self.evaluate(needs, {"shell": "false"}, "pull_request", "dev")
        self.assertTrue(ok)
        self.assertEqual(failures, [])

    def test_area_needed_but_skipped_fails(self) -> None:
        needs = {"changes": {"result": "success"}, "build-parity": {"result": "skipped"}}
        failures, _, ok = self.evaluate(needs, {"shell": "true"}, "pull_request", "dev")
        self.assertFalse(ok)
        self.assertEqual(failures, ["build-parity"])

    def test_missing_area_output_does_not_allow_skip(self) -> None:
        needs = {"changes": {"result": "success"}, "build-parity": {"result": "skipped"}}
        failures, _, ok = self.evaluate(needs, {}, "pull_request", "dev")
        self.assertFalse(ok)
        self.assertEqual(failures, ["build-parity"])

    def test_unfiltered_skip_fails(self) -> None:
        needs = {"changes": {"result": "success"}, "lint-python": {"result": "skipped"}}
        failures, _, ok = self.evaluate(needs, {"shell": "true"}, "pull_request", "dev")
        self.assertFalse(ok)
        self.assertEqual(failures, ["lint-python"])

    def test_release_check_skip_allowed_off_main(self) -> None:
        needs = {"release-update-safety": {"result": "skipped"}}
        _, _, ok = self.evaluate(needs, {}, "pull_request", "dev")
        self.assertTrue(ok)

    def test_release_check_skip_fails_on_main_pr(self) -> None:
        needs = {"release-update-safety": {"result": "skipped"}}
        failures, _, ok = self.evaluate(needs, {}, "pull_request", "main")
        self.assertFalse(ok)
        self.assertEqual(failures, ["release-update-safety"])

    def test_release_check_skip_allowed_on_push(self) -> None:
        needs = {"release-update-safety": {"result": "skipped"}}
        _, _, ok = self.evaluate(needs, {}, "push", "main")
        self.assertTrue(ok)


if __name__ == "__main__":
    unittest.main()
