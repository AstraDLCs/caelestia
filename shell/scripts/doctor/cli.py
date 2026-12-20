"""Command-line rendering, argument parsing and orchestration."""

from __future__ import annotations

import argparse
import json
import sys
import time

from .context import Context
from .engine import apply_fix, build_summary, record_for, report_exit, run_checks
from .model import (
    CATEGORY_ORDER,
    CHECKS,
    CHECK_BY_ID,
    SCHEMA,
    CheckSpec,
    Outcome,
    plural,
)

RESET = "\033[0m"
COLOURS = {
    "ok": "\033[32m",
    "info": "\033[36m",
    "warning": "\033[33m",
    "error": "\033[31m",
    "skipped": "\033[2m",
}
SYMBOLS = {"ok": "✓", "info": "·", "warning": "!", "error": "✗", "skipped": "–"}


def render_text(
    results: list[tuple[CheckSpec, Outcome]],
    summary: dict[str, int],
    actions: list[dict],
    notes: list[str],
    verbose: bool,
    colour: bool,
) -> str:
    lines: list[str] = ["Caelestia doctor"]
    last_category = None
    for spec, outcome in results:
        if spec.category != last_category:
            if last_category is not None:
                lines.append("")
            lines.append(spec.category)
            last_category = spec.category
        symbol = SYMBOLS.get(outcome.status, "?")
        if colour:
            symbol = f"{COLOURS.get(outcome.status, '')}{symbol}{RESET}"
        suffix = " (fixed)" if outcome.fixed else ""
        lines.append(f"  {symbol} {outcome.title}{suffix}")
        show_detail = verbose or outcome.status not in ("ok",)
        if outcome.detail and show_detail:
            lines.append(f"      {outcome.detail}")
        if outcome.fix and outcome.status not in ("ok", "info", "skipped"):
            label = outcome.fix.label
            if outcome.fix.command:
                label += f" — {outcome.fix.command}"
            lines.append(f"      Fix: {label}")
        if outcome.blocked_by:
            lines.append(f"      Blocked by: {', '.join(outcome.blocked_by)}")
        if verbose:
            for item in outcome.evidence:
                lines.append(f"      · {item}")
    if actions:
        lines.append("")
        for action in actions:
            marker = "would" if action.get("dryRun") else ("fixed" if action.get("changed") else "note")
            lines.append(f"  {action['id']}: {marker}: {action['message']}")
    if notes:
        lines.append("")
        lines.extend(f"  {note}" for note in notes)
    lines.append("")
    parts = [
        plural(summary["error"], "error"),
        plural(summary["warning"], "warning"),
        f"{summary['ok']} ok",
    ]
    if summary["info"]:
        parts.append(f"{summary['info']} note" + ("s" if summary["info"] != 1 else ""))
    if summary["skipped"]:
        parts.append(f"{summary['skipped']} skipped")
    if summary["fixed"]:
        parts.append(f"{summary['fixed']} fixed")
    lines.append("Summary: " + ", ".join(parts))
    return "\n".join(lines) + "\n"


def render_list() -> str:
    lines = ["Caelestia doctor checks"]
    for category in CATEGORY_ORDER:
        specs = [spec for spec in CHECKS if spec.category == category]
        if not specs:
            continue
        lines.append(category)
        for spec in specs:
            details = []
            if spec.fix_kinds:
                details.append("fix: " + "/".join(spec.fix_kinds))
            if spec.requires:
                details.append("after: " + ", ".join(spec.requires))
            suffix = f"  ({'; '.join(details)})" if details else ""
            lines.append(f"  {spec.id}{suffix}")
    return "\n".join(lines) + "\n"


# ── CLI ──────────────────────────────────────────────────────────────────────────


def select_specs(tokens: list[str], categories: list[str]) -> tuple[list[CheckSpec], str]:
    if not tokens and not categories:
        return list(CHECKS), ""
    selected: list[CheckSpec] = []
    for token in tokens:
        matched = [
            spec
            for spec in CHECKS
            if spec.id == token
            or spec.id.startswith(token + ".")
            or token.lower() == spec.category.lower()
        ]
        if not matched:
            return [], f"Unknown check or category: {token}"
        for spec in matched:
            if spec not in selected:
                selected.append(spec)
    for category in categories:
        matched = [spec for spec in CHECKS if spec.category.lower() == category.lower()]
        if not matched:
            return [], f"Unknown category: {category}"
        for spec in matched:
            if spec not in selected:
                selected.append(spec)
    order = {spec.id: index for index, spec in enumerate(CHECKS)}
    selected.sort(key=lambda spec: order[spec.id])
    return selected, ""


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="caelestia doctor",
        description="Diagnose the Caelestia shell and fix the problems the shell owns.",
        epilog="Exit codes: 0 healthy (or every requested fix resolved), 1 errors remain "
        "(warnings fail with --strict), 2 usage or engine failure.",
    )
    parser.add_argument("checks", nargs="*", help="check ids or category names to run (default: all)")
    parser.add_argument("--category", action="append", default=[], metavar="CAT", help="limit to a category")
    parser.add_argument("--json", action="store_true", help="emit one JSON document on stdout")
    parser.add_argument("--verbose", "-v", action="store_true", help="include evidence for every check")
    parser.add_argument("--list", action="store_true", help="list checks and exit")
    parser.add_argument("--fix", action="extend", nargs="+", metavar="ID", default=[],
                        help="apply the named check's fix, then re-check it")
    parser.add_argument("--auto-fix", action="store_true", help="apply the safe automatic fixes")
    parser.add_argument("--no-auto-fix", action="store_true", help="skip automatic fixes")
    parser.add_argument("--dry-run", action="store_true", help="show what a fix would do without changing anything")
    parser.add_argument("--strict", action="store_true", help="treat warnings as failures in the exit code")
    parser.add_argument("--no-color", action="store_true", help="never colour human output")
    parser.add_argument("--live", metavar="PATH", help="read live shell facts from PATH")
    return parser


def _action_record(check_id: str, changed: bool, message: str, dry_run: bool) -> dict:
    return {"id": check_id, "changed": changed, "dryRun": dry_run, "message": message}


def _run_auto_fix(
    ctx: Context,
    results: list[tuple[CheckSpec, Outcome]],
    args: argparse.Namespace,
    actions: list[dict],
    notes: list[str],
) -> list[tuple[CheckSpec, Outcome]]:
    candidates = [
        (spec, outcome)
        for spec, outcome in results
        if outcome.fix is not None
        and outcome.fix.kind == "auto"
        and outcome.status in ("warning", "error")
    ]
    if args.dry_run:
        for spec, outcome in candidates:
            changed, message, _ = apply_fix(ctx, spec, outcome, dry_run=True)
            actions.append(_action_record(spec.id, changed, message, True))
        return results
    if args.no_auto_fix or ctx.env.get("CAELESTIA_DOCTOR_AUTOFIX") == "0":
        notes.append("Auto-fix is disabled; nothing was changed.")
        return results
    if ctx.is_safe_mode():
        notes.append("Auto-fix is skipped in safe mode; nothing was changed.")
        return results
    updated = {spec.id: outcome for spec, outcome in results}
    for spec, outcome in candidates:
        changed, message, new_outcome = apply_fix(ctx, spec, outcome)
        if changed:
            updated[spec.id] = new_outcome
        actions.append(_action_record(spec.id, changed, message, False))
    return [(spec, updated[spec.id]) for spec, _ in results]


def _run_requested_fixes(
    ctx: Context,
    results: list[tuple[CheckSpec, Outcome]],
    targets: list[str],
    dry_run: bool,
    actions: list[dict],
) -> list[tuple[CheckSpec, Outcome]]:
    if not targets:
        return results
    by_id = {spec.id: (spec, outcome) for spec, outcome in results}
    for target in targets:
        spec, outcome = by_id[target]
        changed, message, new_outcome = apply_fix(ctx, spec, outcome, dry_run=dry_run)
        actions.append(_action_record(target, changed, message, dry_run))
        if changed and not dry_run:
            by_id[target] = (spec, new_outcome)
    return [(spec, by_id[spec.id][1]) for spec, _ in results]


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.list:
        sys.stdout.write(render_list())
        return 0
    specs, error = select_specs(args.checks, args.category)
    if error:
        print(f"caelestia doctor: {error}", file=sys.stderr)
        return 2
    for target in args.fix:
        if target not in CHECK_BY_ID:
            print(f"caelestia doctor: unknown check id for --fix: {target}", file=sys.stderr)
            return 2
    specs.extend(CHECK_BY_ID[target] for target in args.fix if CHECK_BY_ID[target] not in specs)
    ctx = Context(args)
    results = run_checks(ctx, specs)
    actions: list[dict] = []
    notes: list[str] = []
    if args.auto_fix:
        results = _run_auto_fix(ctx, results, args, actions, notes)
    results = _run_requested_fixes(ctx, results, args.fix, args.dry_run, actions)

    summary = build_summary(results)
    exit_code = report_exit(results, args.fix, args.strict)
    if args.json:
        document = {
            "schema": SCHEMA,
            "generatedAt": int(time.time()),
            "mode": "fix" if (args.fix or args.auto_fix) else "scan",
            "summary": summary,
            "checks": [record_for(spec, outcome) for spec, outcome in results],
        }
        if args.dry_run:
            document["dryRun"] = True
        if actions:
            document["actions"] = actions
        if notes:
            document["notes"] = notes
        sys.stdout.write(json.dumps(document, indent=2, sort_keys=False) + "\n")
        for action in actions:
            if not action["changed"]:
                print(f"{action['id']}: {action['message']}", file=sys.stderr)
        return exit_code
    colour = (not args.no_color) and sys.stdout.isatty()
    sys.stdout.write(render_text(results, summary, actions, notes, args.verbose, colour))
    return exit_code
