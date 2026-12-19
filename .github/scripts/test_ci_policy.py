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

        for name, doc, _ in self.actions:
            for index, step in enumerate(doc.get("runs", {}).get("steps") or []):
                uses = step.get("uses", "")
                if not str(uses).startswith("actions/checkout@"):
                    continue
                with self.subTest(file=name, step=index):
                    self.assertIs(
                        (step.get("with") or {}).get("persist-credentials"),
                        False,
                        f"{name}: persist-credentials must be false",
                    )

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

    def _workflow(self, filename: str) -> dict:
        for name, doc, _ in self.workflows:
            if Path(name).name == filename:
                return doc
        self.fail(f"workflow not found: {filename}")

    def _action(self, relative: str) -> dict:
        for name, doc, _ in self.actions:
            if name.endswith(relative):
                return doc
        self.fail(f"action not found: {relative}")

    @staticmethod
    def _trigger(doc: dict, name: str) -> dict:
        triggers = doc.get("on")
        if triggers is None:
            triggers = doc.get(True)
        return (triggers or {}).get(name) or {}

    @staticmethod
    def _step_inputs(job: dict, uses: str) -> list[dict]:
        return [
            step.get("with") or {}
            for step in job.get("steps") or []
            if step.get("uses") == uses
        ]

    def test_version_release_dry_run_cannot_publish(self) -> None:
        release = self._workflow("version-release.yml")
        dispatch = self._trigger(release, "workflow_dispatch")
        dry_run_input = (dispatch.get("inputs") or {}).get("dry_run") or {}
        self.assertEqual(dry_run_input.get("type"), "boolean")
        self.assertIs(
            dry_run_input.get("default"),
            False,
            "manual dispatch must stay a real publish unless dry_run is opted into",
        )

        jobs = release.get("jobs") or {}
        guard = jobs.get("guard") or {}
        self.assertIn("dry_run", guard.get("outputs") or {}, "the guard must expose the run mode")

        prepare = "./.github/actions/release-prepare"
        publish = jobs.get("publish") or {}
        self.assertEqual(publish.get("environment"), "release")
        self.assertIn("dry_run", str(publish.get("if", "")), "publish must be gated off for dry runs")
        publish_prepare = self._step_inputs(publish, prepare)
        self.assertEqual(len(publish_prepare), 1, "publish must run the shared release preparation")
        self.assertIs(publish_prepare[0].get("create_tag"), True, "publish must create the tag")
        publish_runs = "\n".join(str(step.get("run", "")) for step in publish.get("steps") or [])
        for command in ("gh release create", "gh pr create"):
            self.assertIn(command, publish_runs, f"publish should own the {command} mutation")

        dry_run = jobs.get("dry-run") or {}
        self.assertIn("dry_run", str(dry_run.get("if", "")))
        self.assertIn("build", dry_run.get("needs") or [])
        self.assertNotIn("environment", dry_run, "a dry run must not enter the release environment")
        dry_run_prepare = self._step_inputs(dry_run, prepare)
        self.assertEqual(len(dry_run_prepare), 1, "dry-run must run the same release preparation")
        self.assertIs(dry_run_prepare[0].get("create_tag"), False, "a dry run must not create tags")
        dry_run_runs = "\n".join(str(step.get("run", "")) for step in dry_run.get("steps") or [])
        for command in ("gh release create", "gh pr create", "git/refs", "--create-tag"):
            self.assertNotIn(command, dry_run_runs, f"dry-run job must not run {command}")

        action = self._action("release-prepare/action.yml")
        self.assertEqual(
            action.get("inputs", {}).get("create_tag", {}).get("default"),
            "false",
            "the shared release preparation must default to not creating tags",
        )
        action_steps = action.get("runs", {}).get("steps") or []
        action_uses = [str(step.get("uses", "")) for step in action_steps]
        self.assertTrue(any(uses.startswith("actions/checkout@") for uses in action_uses))
        self.assertTrue(any(uses.startswith("actions/download-artifact@") for uses in action_uses))
        action_runs = "\n".join(str(step.get("run", "")) for step in action_steps)
        for script in (
            "verify_release_artifacts.sh",
            "release_state.sh",
            "generate_release_notes.sh",
        ):
            self.assertIn(script, action_runs, f"release preparation should run {script}")
        for command in ("gh release create", "gh pr create", "git/refs"):
            self.assertNotIn(command, action_runs, f"release preparation must not run {command}")

        state_helper = (ROOT / ".github" / "scripts" / "release_state.sh").read_text(encoding="utf-8")
        self.assertIn("git/refs", state_helper, "the state helper should own tag creation")
        self.assertIn("--create-tag", state_helper, "tag creation must be an explicit opt-in")

    def test_release_build_skips_attestations_on_dry_run(self) -> None:
        build = self._workflow("release-build.yml")
        inputs = (self._trigger(build, "workflow_call").get("inputs") or {})
        dry_run_input = inputs.get("dry_run") or {}
        self.assertEqual(dry_run_input.get("type"), "boolean")
        self.assertIs(dry_run_input.get("default"), False)

        attest_steps = []
        for job_id, job in (build.get("jobs") or {}).items():
            for step in job.get("steps") or []:
                if "attest-build-provenance" in str(step.get("uses", "")):
                    attest_steps.append((job_id, step))
        self.assertTrue(attest_steps, "expected provenance attestation steps in release-build.yml")
        for job_id, step in attest_steps:
            self.assertIn(
                "inputs.dry_run",
                str(step.get("if", "")),
                f"{job_id}: attestation must be skipped on dry runs",
            )


if __name__ == "__main__":
    unittest.main()
