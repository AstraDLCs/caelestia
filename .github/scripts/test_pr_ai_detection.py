#!/usr/bin/env python3
"""Unit tests for pull request AI-generated label detection."""

from __future__ import annotations

import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import pr_ai_detection

LABEL = pr_ai_detection.LABEL


class FakeLabelClient:
    def __init__(self, labels: set[str] | None = None) -> None:
        self._labels = labels or set()
        self.added: list[tuple[int, str]] = []

    def labels(self, number: int) -> set[str]:
        return set(self._labels)

    def add_label(self, number: int, label: str) -> None:
        self.added.append((number, label))
        self._labels.add(label)


class FakeModel:
    def __init__(self, is_ai: bool) -> None:
        self.is_ai = is_ai
        self.seen: list[str] = []

    def classify(self, text: str) -> bool:
        self.seen.append(text)
        return self.is_ai


def quiet_sync(client: FakeLabelClient, model: FakeModel, number: int, title: str, body: str) -> bool:
    with contextlib.redirect_stdout(io.StringIO()):
        return pr_ai_detection.sync_pull(client, model, number, title, body)


class VerdictParsingTests(unittest.TestCase):
    def test_true_flag_is_read(self) -> None:
        response = {"choices": [{"message": {"content": '{"reasoning": "x", "is_ai_generated": true}'}}]}
        self.assertTrue(pr_ai_detection.parse_verdict(response))

    def test_false_flag_is_read(self) -> None:
        response = {"choices": [{"message": {"content": '{"reasoning": "x", "is_ai_generated": false}'}}]}
        self.assertFalse(pr_ai_detection.parse_verdict(response))

    def test_unparseable_content_is_not_flagged(self) -> None:
        self.assertFalse(pr_ai_detection.parse_verdict({"choices": [{"message": {"content": "not json"}}]}))
        self.assertFalse(pr_ai_detection.parse_verdict({}))

    def test_title_and_body_are_combined_without_empty_sections(self) -> None:
        self.assertEqual("fix: thing\n\nSome body", pr_ai_detection.title_and_body("fix: thing", "Some body"))
        self.assertEqual("fix: thing", pr_ai_detection.title_and_body("fix: thing", "   "))

    def test_json_object_body_is_decoded(self) -> None:
        self.assertEqual({"choices": []}, pr_ai_detection.decode_response('{"choices": []}'))

    def test_non_json_body_is_reported_as_a_runtime_error(self) -> None:
        for body in ("", "OK", "<html>unavailable</html>", "[1, 2]"):
            with self.subTest(body=body):
                with self.assertRaises(RuntimeError):
                    pr_ai_detection.decode_response(body)


class FailingModel:
    def classify(self, text: str) -> bool:
        raise RuntimeError("GitHub Models returned a non-JSON response: 'OK'")


class MainTests(unittest.TestCase):
    def test_classifier_failure_does_not_fail_the_run(self) -> None:
        client = FakeLabelClient()
        with tempfile.TemporaryDirectory() as tmp:
            event = Path(tmp) / "event.json"
            event.write_text(
                json.dumps({"pull_request": {"number": 7, "title": "feat: thing", "body": "Body"}}),
                encoding="utf-8",
            )
            with (
                mock.patch.object(pr_ai_detection, "GitHub", return_value=client),
                mock.patch.object(pr_ai_detection, "GitHubModels", return_value=FailingModel()),
                contextlib.redirect_stdout(io.StringIO()),
                contextlib.redirect_stderr(io.StringIO()) as stderr,
            ):
                status = pr_ai_detection.main(["--event", str(event), "--repo", "o/r"])

        self.assertEqual(0, status)
        self.assertEqual([], client.added)
        self.assertIn("skipping AI-generated detection for #7", stderr.getvalue())


class SyncTests(unittest.TestCase):
    def test_ai_detection_adds_the_label(self) -> None:
        client = FakeLabelClient()
        model = FakeModel(True)
        added = quiet_sync(client, model, 12, "feat: thing", "Body")
        self.assertTrue(added)
        self.assertEqual([(12, LABEL)], client.added)
        self.assertEqual(["feat: thing\n\nBody"], model.seen)

    def test_human_content_is_left_alone(self) -> None:
        client = FakeLabelClient()
        added = quiet_sync(client, FakeModel(False), 12, "fix: thing", "Body")
        self.assertFalse(added)
        self.assertEqual([], client.added)

    def test_existing_label_is_not_reapplied(self) -> None:
        client = FakeLabelClient({LABEL})
        model = FakeModel(True)
        added = quiet_sync(client, model, 12, "feat: thing", "Body")
        self.assertFalse(added)
        self.assertEqual([], client.added)
        self.assertEqual([], model.seen)

    def test_empty_text_is_not_classified(self) -> None:
        client = FakeLabelClient()
        model = FakeModel(True)
        added = quiet_sync(client, model, 12, "", "   ")
        self.assertFalse(added)
        self.assertEqual([], client.added)
        self.assertEqual([], model.seen)


if __name__ == "__main__":
    unittest.main()
