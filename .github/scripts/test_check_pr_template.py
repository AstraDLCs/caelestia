import unittest
from pathlib import Path

import yaml

import check_pr_template

ROOT = Path(__file__).resolve().parents[2]


def body(description="Description that is long enough to pass.", testing="Ran the relevant tests locally.", issue="Refs #123"):
    return f"""## What does this change?

{description}

## Related issue

{issue}

## How did you test it?

{testing}

## Type

- [x] Bug fix (`fix`)
- [ ] New feature (`feat`)
"""


class CheckPrTemplateTests(unittest.TestCase):
    def test_valid_pr_passes(self) -> None:
        self.assertEqual([], check_pr_template.check_pr("fix(bar): stop flicker", body(), "dev"))

    def test_invalid_title_is_rejected(self) -> None:
        errors = check_pr_template.check_pr("Stop flicker", body(), "dev")
        self.assertTrue(any("conventional prefix" in error for error in errors))

    def test_scoped_conventional_title_is_accepted(self) -> None:
        self.assertEqual([], check_pr_template.check_pr("feat(launcher): add filter", body(), "dev"))

    def test_crlf_body_is_accepted(self) -> None:
        self.assertEqual(
            [],
            check_pr_template.check_pr("fix(bar): stop flicker", body().replace("\n", "\r\n"), "dev"),
        )

    def test_issue_reference_is_required(self) -> None:
        errors = check_pr_template.check_pr("fix: stop flicker", body(issue=""), "dev")
        self.assertTrue(any("Link the related issue" in error for error in errors))

    def test_no_issue_checkbox_satisfies_issue_rule(self) -> None:
        errors = check_pr_template.check_pr(
            "refactor: simplify helper",
            body(issue="- [x] No issue applies (small fix or maintenance)"),
            "dev",
        )
        self.assertEqual([], errors)

    def test_issue_url_satisfies_issue_rule(self) -> None:
        errors = check_pr_template.check_pr(
            "fix: stop flicker",
            body(issue="https://github.com/caelestia-kde/caelestia/issues/42"),
            "dev",
        )
        self.assertEqual([], errors)

    def test_placeholder_sections_are_rejected(self) -> None:
        errors = check_pr_template.check_pr(
            "fix: stop flicker",
            body(
                description="Describe the change and why it is needed.",
                testing="Describe how you verified the change.",
            ),
            "dev",
        )
        self.assertTrue(any("What does this change?" in error for error in errors))
        self.assertTrue(any("How did you test it?" in error for error in errors))

    def test_type_checkbox_is_required(self) -> None:
        text = body().replace("- [x] Bug fix", "- [ ] Bug fix")
        errors = check_pr_template.check_pr("fix: stop flicker", text, "dev")
        self.assertTrue(any("Type" in error for error in errors))

    def test_maintenance_pr_skips_title_and_body_checks(self) -> None:
        self.assertEqual([], check_pr_template.check_pr("Release/2.8.0", "Version update from 2.7.6 to 2.8.0.", "main"))

    def test_release_pr_still_needs_a_description(self) -> None:
        errors = check_pr_template.check_pr("Release/2.8.0", "", "main")
        self.assertEqual(1, len(errors))

    def test_dependabot_pr_skips_body_checks(self) -> None:
        for author in ("app/dependabot", "dependabot[bot]"):
            with self.subTest(author=author):
                errors = check_pr_template.check_pr(
                    "chore(deps): bump clang-format from 22.1.8 to 23.1.8 in the python-ci group",
                    "Bumps the python-ci group with 1 update: clang-format.",
                    "dev",
                    author,
                )
                self.assertEqual([], errors)

    def test_dependabot_pr_still_needs_a_conventional_title(self) -> None:
        errors = check_pr_template.check_pr(
            "Bump clang-format from 22.1.8 to 23.1.8",
            "Bumps the python-ci group with 1 update: clang-format.",
            "dev",
            "dependabot[bot]",
        )
        self.assertTrue(any("conventional prefix" in error for error in errors))


class CrowdinWorkflowMetadataTests(unittest.TestCase):
    def test_crowdin_generated_pr_passes_template_checks(self) -> None:
        workflow = yaml.safe_load(
            (ROOT / ".github" / "workflows" / "crowdin.yml").read_text(encoding="utf-8")
        )
        steps = workflow["jobs"]["synchronize"]["steps"]
        sync = next(
            step for step in steps
            if str(step.get("uses", "")).startswith("crowdin/github-action@")
        )
        inputs = sync["with"]
        errors = check_pr_template.check_pr(
            inputs["pull_request_title"], inputs["pull_request_body"], "dev"
        )
        self.assertEqual([], errors)


class ReleaseSyncWorkflowMetadataTests(unittest.TestCase):
    def test_release_sync_pr_passes_template_checks(self) -> None:
        workflow = yaml.safe_load(
            (ROOT / ".github" / "workflows" / "version-release.yml").read_text(encoding="utf-8")
        )
        steps = workflow["jobs"]["publish"]["steps"]
        sync = next(step for step in steps if step.get("name") == "Open Sync PR to dev")
        env = sync["env"]
        errors = check_pr_template.check_pr(env["PR_TITLE"], env["PR_BODY"], "dev")
        self.assertEqual([], errors)


if __name__ == "__main__":
    unittest.main()
