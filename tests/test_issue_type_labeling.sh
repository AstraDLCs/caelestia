#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLASSIFY="$REPO_ROOT/.github/scripts/classify_issue_type.sh"
TEMPLATE_DIR="$REPO_ROOT/.github/ISSUE_TEMPLATE"
WORKFLOW="$REPO_ROOT/.github/workflows/label-issue-type.yml"

classify() {
    local title="$1" body="${2:-}"
    printf '%s\n' "$body" | bash "$CLASSIFY" "$title" 2>/dev/null
}

TYPED_TYPES=("bug" "feature" "task")

assert_typed() {
    local type="$1" title="$2"
    local known
    for known in "${TYPED_TYPES[@]}"; do
        [[ "$type" == "$known" ]] && return 0
    done
    fail "issue was left without a type (title: $(printf '%q' "$title"))"
}

test_issue_forms_carry_type_and_triage_labels() {
    local form

    form="$(cat "$TEMPLATE_DIR/1-bug.yml")"
    assert_contains "$form" 'labels: ["needs triage"]' "bug form must apply needs triage without a type label"
    assert_contains "$form" 'type: bug' "bug form must set the Bug type"
    assert_contains "$form" 'title: "[Bug]: "' "bug form must set a default title"

    form="$(cat "$TEMPLATE_DIR/2-help.yml")"
    assert_contains "$form" 'labels: ["needs triage"]' "help form must apply needs triage without a type label"
    assert_contains "$form" 'type: task' "help form must set the Task type"
    assert_contains "$form" 'title: "[Help]: "' "help form must set a default title"

    form="$(cat "$TEMPLATE_DIR/3-feature.yml")"
    assert_contains "$form" 'labels: ["needs triage"]' "feature form must apply needs triage without a type label"
    assert_contains "$form" 'type: feature' "feature form must set the Feature type"
    assert_contains "$form" 'title: "[Feature]: "' "feature form must set a default title"

    form="$(cat "$TEMPLATE_DIR/crash.yml")"
    assert_contains "$form" 'labels: ["needs triage"]' "crash form must apply needs triage without a type label"
    assert_contains "$form" 'type: bug' "crash form must set the Bug type"
    assert_contains "$form" 'title: "[Crash]: "' "crash form must set a default title"
}

test_old_combined_template_is_removed() {
    [[ ! -e "$TEMPLATE_DIR/1-issue.yml" ]] || fail "the old combined bug/help form should be removed"
    [[ ! -e "$TEMPLATE_DIR/2-feature_request.yml" ]] || fail "the old feature request form should be removed"
}

test_title_prefix_is_case_insensitive() {
    assert_eq "bug" "$(classify "[BUG] Lock screen stays black" "")" "[BUG] should match"
    assert_eq "feature" "$(classify "[Feature] Add Russian language support" "")" "[Feature] should match"
    assert_eq "task" "$(classify "[HELP] KDE native shortcuts editing" "")" "[HELP] should match"
}

test_free_form_bug_report_with_a_title_prefix_is_given_the_bug_type() {
    local body type

    body='## Symptom

The Show Desktop button in the bar intermittently does nothing.

## Root cause

`ShowDesktop.qml` triggers it through a subprocess.'

    type="$(classify "[Bug] Show Desktop bar button unreliable" "$body")"
    assert_eq "bug" "$type" "a [Bug] title should be enough without the form"
}

test_feature_request_title_prefix_gives_the_feature_type() {
    assert_eq "feature" "$(classify "[Feature request] lock.enableWeather config toggle" "")" \
        "[Feature request] should match"
    assert_eq "feature" "$(classify "[Enhancement] Per monitor task bar position" "")" \
        "[Enhancement] should match"
}

test_conventional_commit_prefixes_are_recognized() {
    assert_eq "bug" "$(classify "fix: dock icon leaves the window hidden" "")" "fix: should match"
    assert_eq "feature" "$(classify "feat: add a YAML config exporter" "")" "feat: should match"
    assert_eq "feature" "$(classify "feat(bar): per monitor positioning" "")" "feat(scope): should match"
}

test_unmappable_title_tag_falls_through_to_keywords() {
    assert_eq "bug" "$(classify "[CRITICAL] Shell crashes on login" "")" \
        "an unmapped tag should fall through to the keyword pass"
}

test_bug_keywords_in_the_title_give_the_bug_type() {
    local title
    while IFS= read -r title; do
        assert_eq "bug" "$(classify "$title" "")" "expected bug for: $title"
    done <<'TITLES'
The launcher freezes when I type "terminal"
Update fails halfway through the download
Wallpaper is broken after the update
Speech dispatcher is no longer started on login
The dock is stuck behind a fullscreen window
TITLES
}

test_words_in_the_body_do_not_decide_the_type() {
    local type

    type="$(classify "Ambient color mode" 'Stack trace:
error: the module crashed while loading
this is broken and it fails')"

    assert_typed "$type" "Ambient color mode"
    assert_ne "bug" "$type" "a body full of error text should not decide the type"
}

test_every_issue_gets_a_type() {
    local title type

    while IFS= read -r title; do
        type="$(classify "$title" "")"
        assert_typed "$type" "$title"
    done <<'TITLES'
Help
Ambient color mode
Lock Screen Issue
i18n: shortcut names are not localized
Sidebar disappearing on second monitor when playing videos
[Refactor] Move the bar into its own service
[CRITICAL] libcava not compiled in pre-built shell asset
Community discord at 1k!
Create a website for the kde port
TITLES
}

test_workflow_uses_the_classifier_and_adds_needs_triage() {
    local workflow
    workflow="$(cat "$WORKFLOW")"

    assert_contains "$workflow" "classify_issue_type.sh" \
        "the workflow should classify through .github/scripts/classify_issue_type.sh"
    assert_contains "$workflow" "--type" "the workflow should set the issue type"
    assert_not_contains "$workflow" '--add-label "$' "the workflow should not apply type labels"
    assert_contains "$workflow" "needs triage" "the workflow should apply needs triage"
    assert_contains "$workflow" "types: [opened, edited]" \
        "issues filed through the API are edited into shape after the fact"
}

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

run_issue_workflow() {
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
        ISSUE_NUMBER="7" \
        GITHUB_TOKEN="test-token" \
        bash "$script" 2>&1
    )" || WORKFLOW_STATUS=$?
    WORKFLOW_CALLS="$(cat "$gh_log")"
    rm -rf "$tmp"
}

test_editing_a_triaged_issue_does_not_restore_needs_triage() {
    run_issue_workflow '{"action":"edited","issue":{"number":7,"title":"Launcher freezes","body":"","type":{"name":"bug"},"labels":[{"name":"needs triage"}]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "edited issue workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "" "$WORKFLOW_CALLS" "an edit must not put needs triage back"
}

test_editing_a_typed_issue_does_not_overwrite_its_type() {
    run_issue_workflow '{"action":"edited","issue":{"number":7,"title":"Launcher freezes","body":"","type":{"name":"task"},"labels":[]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "edited issue workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "" "$WORKFLOW_CALLS" "an edit must leave the issue type to the maintainers"
}

test_opened_issue_with_type_still_gets_needs_triage() {
    run_issue_workflow '{"action":"opened","issue":{"number":7,"title":"Launcher freezes","body":"","type":{"name":"bug"},"labels":[]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "opened issue workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "issue edit 7 --repo owner/repo --add-label needs triage" "$WORKFLOW_CALLS" \
        "a newly opened typed issue without the triage label should get needs triage"
}

test_edited_untyped_issue_only_gets_a_type() {
    run_issue_workflow '{"action":"edited","issue":{"number":7,"title":"fix: dock icon left behind","body":"","type":null,"labels":[]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "edited issue workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "issue edit 7 --repo owner/repo --type bug" "$WORKFLOW_CALLS" \
        "an edited untyped issue should get a type without needs triage"
}

test_opened_untyped_issue_gets_type_and_needs_triage() {
    run_issue_workflow '{"action":"opened","issue":{"number":7,"title":"crash on login","body":"","type":null,"labels":[]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "opened issue workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "issue edit 7 --repo owner/repo --type bug --add-label needs triage" "$WORKFLOW_CALLS" \
        "a newly opened untyped issue should get a type and needs triage"
}

test_opened_issue_with_type_and_needs_triage_is_left_alone() {
    run_issue_workflow '{"action":"opened","issue":{"number":7,"title":"[Bug]: Launcher freezes","body":"","type":{"name":"bug"},"labels":[{"name":"needs triage"}]}}'

    assert_eq "0" "$WORKFLOW_STATUS" "opened issue workflow failed: $WORKFLOW_OUTPUT"
    assert_eq "" "$WORKFLOW_CALLS" "a form-filed issue that already has its type should not be edited"
}

run_tests
