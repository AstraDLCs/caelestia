#!/usr/bin/env python3
"""Unit tests for explicit PR dependency label syncing."""

from __future__ import annotations

import contextlib
import io
import unittest

import pr_dependencies

LABEL = pr_dependencies.LABEL


class FakeClient:
    def __init__(self, states: dict[int, str] | None = None, pulls: list[dict] | None = None) -> None:
        self.states = states or {}
        self.pulls = pulls or []
        self.added: list[int] = []
        self.removed: list[int] = []

    def pull_state(self, number: int) -> str:
        return self.states.get(number, "missing")

    def open_pulls(self) -> list[dict]:
        return self.pulls

    def labels(self, number: int) -> set[str]:
        for pull in self.pulls:
            if pull.get("number") == number:
                return {
                    str(label.get("name", ""))
                    for label in pull.get("labels") or []
                    if isinstance(label, dict)
                }
        return set()

    def add_label(self, number: int) -> None:
        self.added.append(number)

    def remove_label(self, number: int) -> None:
        self.removed.append(number)


def quiet_sync(client: FakeClient, number: int, body: str, labels: set[str] | None = None) -> None:
    with contextlib.redirect_stdout(io.StringIO()):
        pr_dependencies.sync_pull(client, number, body, labels or set())


class DependencyParserTests(unittest.TestCase):
    def test_reads_depends_on_and_blocked_by_lines(self) -> None:
        body = "## Related issue\n\nRefs #7\nDepends on: #12\n- Blocked by: #34, #56\n"
        self.assertEqual([12, 34, 56], pr_dependencies.dependency_numbers(body))

    def test_ignores_plain_references(self) -> None:
        body = "Refs #12\nRelated work in #34\nThis depends on #56 in prose.\n"
        self.assertEqual([], pr_dependencies.dependency_numbers(body))

    def test_deduplicates_and_skips_self(self) -> None:
        body = "Depends on: #12, #34\nBlocked by: #34\n"
        self.assertEqual([34], pr_dependencies.dependency_numbers(body, self_number=12))

    def test_label_is_case_insensitive(self) -> None:
        self.assertEqual([9], pr_dependencies.dependency_numbers("BLOCKED BY #9"))


class SyncPullTests(unittest.TestCase):
    def test_open_dependency_adds_the_label(self) -> None:
        client = FakeClient({42: "open"})
        quiet_sync(client, 12, "Depends on: #42")
        self.assertEqual([12], client.added)
        self.assertEqual([], client.removed)

    def test_open_dependency_with_label_is_untouched(self) -> None:
        client = FakeClient({42: "open"})
        quiet_sync(client, 12, "Depends on: #42", {LABEL})
        self.assertEqual([], client.added)
        self.assertEqual([], client.removed)

    def test_closed_dependency_removes_the_label(self) -> None:
        client = FakeClient({42: "closed"})
        quiet_sync(client, 12, "Depends on: #42", {LABEL})
        self.assertEqual([], client.added)
        self.assertEqual([12], client.removed)

    def test_non_pull_request_reference_does_not_block(self) -> None:
        client = FakeClient()
        quiet_sync(client, 12, "Depends on: #42")
        self.assertEqual([], client.added)

    def test_any_open_dependency_keeps_the_label(self) -> None:
        client = FakeClient({42: "closed", 43: "open"})
        quiet_sync(client, 12, "Depends on: #42, #43", {LABEL})
        self.assertEqual([], client.added)
        self.assertEqual([], client.removed)


class RefreshDependentsTests(unittest.TestCase):
    def test_changed_dependency_updates_only_prs_that_name_it(self) -> None:
        pulls = [
            {"number": 10, "body": "Depends on: #5", "labels": []},
            {"number": 11, "body": "Blocked by: #5", "labels": [{"name": LABEL}]},
            {"number": 12, "body": "Depends on: #6", "labels": []},
            {"number": 13, "body": "Refs #5", "labels": []},
            {"number": 5, "body": "Depends on: #5", "labels": []},
        ]
        client = FakeClient({5: "open", 6: "open"}, pulls)
        with contextlib.redirect_stdout(io.StringIO()):
            pr_dependencies.refresh_dependents(client, 5)
        self.assertEqual([10], client.added)
        self.assertEqual([], client.removed)

    def test_closed_dependency_removes_the_label(self) -> None:
        pulls = [{"number": 11, "body": "Depends on: #5", "labels": [{"name": LABEL}]}]
        client = FakeClient({5: "closed"}, pulls)
        with contextlib.redirect_stdout(io.StringIO()):
            pr_dependencies.refresh_dependents(client, 5)
        self.assertEqual([], client.added)
        self.assertEqual([11], client.removed)


class JsonStreamTests(unittest.TestCase):
    def test_decodes_concatenated_pages(self) -> None:
        text = '[{"number": 1}]\n[{"number": 2}, {"number": 3}]'
        self.assertEqual(
            [{"number": 1}, {"number": 2}, {"number": 3}],
            pr_dependencies.decode_json_stream(text),
        )

    def test_empty_output_is_empty(self) -> None:
        self.assertEqual([], pr_dependencies.decode_json_stream("  \n"))


if __name__ == "__main__":
    unittest.main()
