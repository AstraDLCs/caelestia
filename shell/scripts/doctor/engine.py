"""Check execution, fix application and the report model."""

from __future__ import annotations

import concurrent.futures
import time

from .context import Context
from .fixes import DOCTOR_ACTIONS, SHELL_ACTIONS
from .model import CheckSpec, Outcome


def check_failed(spec: CheckSpec, exc: BaseException) -> Outcome:
    return Outcome(
        "error",
        f"{spec.id} failed to run",
        f"The check raised {type(exc).__name__}: {exc}",
    )


def eval_check(spec: CheckSpec, ctx: Context) -> Outcome:
    try:
        result = spec.func(ctx)
        if not isinstance(result, Outcome):
            return Outcome("error", f"{spec.id} returned no result")
        return result
    except Exception as exc:  # a broken check must not take the run down
        return check_failed(spec, exc)


def _run_level(ctx: Context, specs: list[CheckSpec]) -> dict[str, Outcome]:
    results: dict[str, Outcome] = {}
    if not specs:
        return results
    started = time.monotonic()
    deadlines = {spec.id: started + spec.timeout for spec in specs}
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=max(1, min(8, len(specs))))
    futures = {pool.submit(eval_check, spec, ctx): spec for spec in specs}
    try:
        for future, spec in futures.items():
            remaining = max(0.0, deadlines[spec.id] - time.monotonic())
            try:
                results[spec.id] = future.result(timeout=remaining)
            except concurrent.futures.TimeoutError:
                results[spec.id] = Outcome(
                    "error",
                    f"{spec.id} timed out",
                    f"The check did not finish within {spec.timeout:g}s.",
                )
            except Exception as exc:
                results[spec.id] = check_failed(spec, exc)
    finally:
        pool.shutdown(wait=False, cancel_futures=True)
    return results


def run_checks(ctx: Context, specs: list[CheckSpec]) -> list[tuple[CheckSpec, Outcome]]:
    results: dict[str, Outcome] = {}
    remaining = list(specs)
    selected_ids = {spec.id for spec in specs}
    while remaining:
        ready = [
            spec
            for spec in remaining
            if all(req in results or req not in selected_ids for req in spec.requires)
        ]
        if not ready:
            ready = [remaining[0]]
        level = _run_level(ctx, ready)
        for spec in ready:
            outcome = level[spec.id]
            blockers = [
                req
                for req in spec.requires
                if req in results and results[req].status in ("error", "warning")
            ]
            if blockers:
                outcome = Outcome(
                    status="skipped",
                    title=f"Blocked by {', '.join(blockers)}",
                    detail=f"Fix {', '.join(blockers)} first; this check is a symptom of it.",
                    evidence=outcome.evidence,
                    blocked_by=blockers,
                    docs=outcome.docs,
                )
            results[spec.id] = outcome
        remaining = [spec for spec in remaining if spec.id not in results]
    return [(spec, results[spec.id]) for spec in specs]


def apply_fix(ctx: Context, spec: CheckSpec, outcome: Outcome, dry_run: bool = False) -> tuple[bool, str, Outcome]:
    if outcome.status in ("ok", "info"):
        return False, f"{spec.id} is already ok", outcome
    fix = outcome.fix
    if fix is None:
        return False, f"No fix is available for {spec.id}", outcome
    if fix.kind == "manual":
        hint = f"; run: {fix.command}" if fix.command else ""
        return False, f"{spec.id} needs a manual fix{hint}", outcome
    if fix.kind not in ("auto", "explicit"):
        return False, f"Refusing unknown fix kind: {fix.kind}", outcome
    handlers = {"doctor": DOCTOR_ACTIONS, "shell": SHELL_ACTIONS}.get(fix.route)
    handler = handlers.get(fix.action) if handlers else None
    if handler is None:
        return False, f"Refusing unknown fix action for {spec.id}: {fix.route}/{fix.action}", outcome
    if dry_run:
        return True, f"Would apply: {fix.label}", outcome
    try:
        changed, message = handler(ctx, fix.target)
    except Exception as exc:
        changed, message = False, f"{type(exc).__name__}: {exc}"
    if not changed:
        return False, message, outcome
    waits_for_shell = fix.route == "shell" or fix.action == "remove_config_options"
    rechecked = _recheck(ctx, spec, waits_for_shell)
    if waits_for_shell and rechecked.status in ("error", "warning"):
        # The shell writes its live facts on its own event loop; give that write a moment
        # to land before deciding the fix did not take.
        for _ in range(10):
            time.sleep(0.1)
            rechecked = _recheck(ctx, spec, True)
            if rechecked.status not in ("error", "warning"):
                break
    if rechecked.status in ("ok", "info"):
        rechecked.fixed = True
    return True, message, rechecked


def _recheck(ctx: Context, spec: CheckSpec, drop_inline_live: bool) -> Outcome:
    fresh = Context(ctx.args)
    if drop_inline_live:
        # The shell updates its live facts file; do not re-read the snapshot taken before
        # the fix from this process's environment.
        fresh.env.pop("CAELESTIA_DOCTOR_LIVE", None)
    return eval_check(spec, fresh)


def build_summary(results: list[tuple[CheckSpec, Outcome]]) -> dict[str, int]:
    summary = {"ok": 0, "info": 0, "warning": 0, "error": 0, "skipped": 0, "fixed": 0}
    for _, outcome in results:
        summary[outcome.status] = summary.get(outcome.status, 0) + 1
        if outcome.fixed:
            summary["fixed"] += 1
    return summary


def record_for(spec: CheckSpec, outcome: Outcome) -> dict:
    return {
        "id": spec.id,
        "category": spec.category,
        "title": outcome.title,
        "status": outcome.status,
        "detail": outcome.detail,
        "evidence": outcome.evidence,
        "blockedBy": outcome.blocked_by,
        "fix": outcome.fix.as_dict() if outcome.fix else None,
        "fixed": outcome.fixed,
        "docs": outcome.docs,
    }


def report_exit(results: list[tuple[CheckSpec, Outcome]], fix_targets: list[str], strict: bool) -> int:
    if fix_targets:
        by_id = {spec.id: outcome for spec, outcome in results}
        resolved = all(
            target in by_id and by_id[target].status in ("ok", "info")
            for target in fix_targets
        )
        return 0 if resolved else 1
    has_error = any(outcome.status == "error" for _, outcome in results)
    has_warning = any(outcome.status == "warning" for _, outcome in results)
    if has_error or (strict and has_warning):
        return 1
    return 0
