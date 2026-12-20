#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKFLOW="$REPO_ROOT/.github/workflows/label-pr-type.yml"

workflow_run_script() {
    awk '
        $0 == "        run: |" { capture = 1; next }
        capture {
            if (substr($0, 1, 10) == "          ") { print substr($0, 11); next }
            if ($0 ~ /^[[:space:]]*$/) { print ""; next }
            exit
        }
    ' "$1"
}

run_pr_workflow() {
    local event_json="$1"
    local tmp event_file gh_log script
    tmp="$(new_tmpdir)"
    event_file="$tmp/event.json"
    gh_log="$tmp/gh.log"
    script="$tmp/run.sh"
    printf '%s' "$event_json" > "$event_file"
    : > "$gh_log"
    mkdir -p "$tmp/bin"
    cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_LOG"
STUB
    chmod +x "$tmp/bin/gh"
    workflow_run_script "$WORKFLOW" > "$script"

    WORKFLOW_CALLS=""
    WORKFLOW_OUTPUT=""
    WORKFLOW_STATUS=0
    WORKFLOW_OUTPUT="$(
        cd "$REPO_ROOT" &&
        PATH="$tmp/bin:$PATH" \
        GH_LOG="$gh_log" \
        EVENT_PATH="$event_file" \
        REPO="owner/repo" \
        PR_NUMBER="12" \
        GITHUB_TOKEN="test-token" \
        bash "$script" 2>&1
    )" || WORKFLOW_STATUS=$?
    WORKFLOW_CALLS="$(cat "$gh_log")"
    rm -rf "$tmp"
}

test_fix_title_adds_the_bug_label() {
    run_pr_workflow '{"action":"opened","pull_request":{"number":12,"title":"fix(bar): stop flicker","labels":[]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "opened PR workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "pr edit 12 --repo owner/repo --add-label bug" "$WORKFLOW_CALLS" \
        "a fix PR should get the bug label"
}

test_retitled_pr_replaces_the_stale_label() {
    run_pr_workflow '{"action":"edited","pull_request":{"number":12,"title":"feat(launcher): add filter","labels":[{"name":"bug"}]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "edited PR workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "pr edit 12 --repo owner/repo --remove-label bug --add-label feature" "$WORKFLOW_CALLS" \
        "retitling from fix to feat should swap bug for feature"
}

test_docs_title_keeps_docs_and_drops_feature() {
    run_pr_workflow '{"action":"edited","pull_request":{"number":12,"title":"docs: update guide","labels":[{"name":"feature"},{"name":"docs"}]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "edited PR workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "pr edit 12 --repo owner/repo --remove-label feature" "$WORKFLOW_CALLS" \
        "a docs PR should keep docs and drop the old type label"
}

test_unmapped_title_clears_type_labels() {
    run_pr_workflow '{"action":"edited","pull_request":{"number":12,"title":"ci: tidy workflow","labels":[{"name":"bug"},{"name":"docs"}]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "edited PR workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "pr edit 12 --repo owner/repo --remove-label bug --remove-label docs" "$WORKFLOW_CALLS" \
        "a title without a mapped prefix should clear type labels"
}

test_matching_label_and_unrelated_labels_are_left_alone() {
    run_pr_workflow '{"action":"opened","pull_request":{"number":12,"title":"fix: stop flicker","labels":[{"name":"bug"},{"name":"blocked"}]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "opened PR workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "" "$WORKFLOW_CALLS" "matching and unrelated labels should not trigger an edit"
}

run_tests
