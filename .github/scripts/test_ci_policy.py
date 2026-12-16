#!/usr/bin/env python3
"""Policy-as-code checks for GitHub Actions workflows and composite actions."""

import re
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github" / "workflows"
ACTIONS = ROOT / ".github" / "actions"

PINNED_RE = re.compile(r"^[^@\s]+@[0-9a-f]{40}$")
DIGEST_RE = re.compile(r"@sha256:[0-9a-f]{64}$")
INLINE_CONTEXT_RE = re.compile(
    r"\$\{\{\s*github\.(?:base_ref|head_ref|ref_name|event\.[A-Za-z0-9_.-]+)"
)

# Jobs that legitimately push a branch need the checkout token persisted.
PERSIST_ALLOWLIST = {
    "crowdin.yml": {"synchronize", "compile"},
    "update-submodules.yml": {"update-submodules"},
}


def load_documents(directory: Path) -> list[tuple[str, dict, str]]:
    documents = []
    for path in sorted(directory.rglob("*.yml")):
        text = path.read_text(encoding="utf-8")
        doc = yaml.safe_load(text) or {}
        documents.append((path.relative_to(ROOT).as_posix(), doc, text))
    return documents


class WorkflowPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.workflows = load_documents(WORKFLOWS)
        cls.actions = []
        for path in sorted(ACTIONS.glob("*/action.yml")):
            text = path.read_text(encoding="utf-8")
            cls.actions.append((path.relative_to(ROOT).as_posix(), yaml.safe_load(text) or {}, text))

    def test_workflows_have_minimal_top_level_permissions(self) -> None:
        for name, doc, _ in self.workflows:
            with self.subTest(file=name):
                self.assertIn("permissions", doc, f"{name}: missing top-level permissions")
                self.assertEqual(doc["permissions"], {}, f"{name}: top-level permissions must be {{}}")

    def test_every_job_declares_permissions_and_timeout(self) -> None:
        for name, doc, _ in self.workflows:
            for job_id, job in (doc.get("jobs") or {}).items():
                with self.subTest(file=name, job=job_id):
                    self.assertIn("permissions", job, f"{name}:{job_id}: missing job permissions")
                    self.assertIsInstance(job["permissions"], dict)
                    if "steps" in job:
                        timeout = job.get("timeout-minutes")
                        self.assertIsInstance(timeout, int, f"{name}:{job_id}: missing timeout-minutes")
                        self.assertGreater(timeout, 0)

    def test_external_actions_are_sha_pinned(self) -> None:
        def check_step(owner: str, step: dict) -> None:
            uses = step.get("uses")
            if not isinstance(uses, str):
                return
            if uses.startswith("./") or uses.startswith("../"):
                return
            if uses.startswith("docker://"):
                self.assertRegex(uses, DIGEST_RE, f"{owner}: unpinned docker action {uses}")
                return
            self.assertRegex(uses, PINNED_RE, f"{owner}: unpinned action {uses}")

        for name, doc, _ in self.workflows:
            for job_id, job in (doc.get("jobs") or {}).items():
                if isinstance(job.get("uses"), str):
                    uses = job["uses"]
                    if not uses.startswith("./"):
                        self.assertRegex(uses, PINNED_RE, f"{name}:{job_id}: unpinned reusable workflow {uses}")
                for index, step in enumerate(job.get("steps") or []):
                    with self.subTest(file=name, job=job_id, step=index):
                        check_step(f"{name}:{job_id}", step)

        for name, doc, _ in self.actions:
            for index, step in enumerate(doc.get("runs", {}).get("steps") or []):
                with self.subTest(file=name, step=index):
                    check_step(name, step)

    def test_checkout_does_not_persist_credentials_unless_allowlisted(self) -> None:
        for name, doc, _ in self.workflows:
            filename = Path(name).name
            for job_id, job in (doc.get("jobs") or {}).items():
                for index, step in enumerate(job.get("steps") or []):
                    uses = step.get("uses", "")
                    if not str(uses).startswith("actions/checkout@"):
                        continue
                    with self.subTest(file=name, job=job_id, step=index):
                        value = (step.get("with") or {}).get("persist-credentials")
                        if job_id in PERSIST_ALLOWLIST.get(filename, set()):
                            self.assertIs(value, True, f"{name}:{job_id}: expected persisted credentials")
                        else:
                            self.assertIs(value, False, f"{name}:{job_id}: persist-credentials must be false")

    def test_no_context_interpolation_in_run_blocks(self) -> None:
        for name, doc, _ in self.workflows:
            for job_id, job in (doc.get("jobs") or {}).items():
                for index, step in enumerate(job.get("steps") or []):
                    run = step.get("run")
                    if not isinstance(run, str):
                        continue
                    with self.subTest(file=name, job=job_id, step=index):
                        self.assertIsNone(
                            INLINE_CONTEXT_RE.search(run),
                            f"{name}:{job_id}: pass context values through env, not into run:",
                        )

    def test_no_debug_context_dump_workflow(self) -> None:
        self.assertFalse((WORKFLOWS / "dump-github-context.yml").exists())
        for name, _, text in self.workflows:
            self.assertIsNone(re.search(r"toJSON\(\s*github\s*\)", text, re.IGNORECASE), name)

    def test_runners_and_containers_are_fixed(self) -> None:
        for name, doc, _ in self.workflows:
            for job_id, job in (doc.get("jobs") or {}).items():
                with self.subTest(file=name, job=job_id):
                    runs_on = job.get("runs-on")
                    if isinstance(runs_on, str) and "${{" not in runs_on:
                        self.assertNotIn("-latest", runs_on, f"{name}:{job_id}: mutable runner {runs_on}")
                    elif isinstance(runs_on, list):
                        for label in runs_on:
                            self.assertNotIn("-latest", str(label), f"{name}:{job_id}: mutable runner label")
                    matrix = (job.get("strategy") or {}).get("matrix") or {}
                    for entry in matrix.get("include") or []:
                        runner = entry.get("runner")
                        if runner:
                            self.assertNotIn("-latest", runner, f"{name}:{job_id}: mutable matrix runner {runner}")
                    container = job.get("container")
                    if isinstance(container, str):
                        self.assertRegex(container.split(" ", 1)[0], DIGEST_RE, f"{name}:{job_id}: unpinned container {container}")
                    elif isinstance(container, dict):
                        image = container.get("image")
                        if isinstance(image, str):
                            self.assertRegex(image, DIGEST_RE, f"{name}:{job_id}: unpinned container {image}")

    def test_workflows_have_concurrency_controls(self) -> None:
        for name, doc, _ in self.workflows:
            if Path(name).name == "release-build.yml":
                continue
            with self.subTest(file=name):
                self.assertIn("concurrency", doc, f"{name}: missing concurrency group")


if __name__ == "__main__":
    unittest.main()
