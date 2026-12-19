#!/usr/bin/env bash
# suite: fast
#
# Exercises the shared release scripts with stubbed git/gh so the dry-run path is
# proven to verify artifacts and never mutate tags or releases.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERIFY="$REPO_ROOT/.github/scripts/verify_release_artifacts.sh"
STATE="$REPO_ROOT/.github/scripts/release_state.sh"
SUMMARY="$REPO_ROOT/.github/scripts/release_dry_run_summary.sh"
NOTES="$REPO_ROOT/.github/scripts/generate_release_notes.sh"

make_artifact_bundle() {
    local dist="$1"
    mkdir -p "$dist"
    printf 'shell\n' > "$dist/caelestia-kde-x86_64-qt6.10.tar.gz"
    printf 'installer\n' > "$dist/caelestia-install-x86_64-v1"
    (cd "$dist" \
        && sha256sum "caelestia-kde-x86_64-qt6.10.tar.gz" > "caelestia-kde-x86_64-qt6.10.tar.gz.sha256" \
        && sha256sum "caelestia-install-x86_64-v1" > "caelestia-install-x86_64-v1.sha256")
}

make_gh_stub() {
    local bin="$1"
    mkdir -p "$bin"
    cat > "$bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_LOG"
not_found() {
    printf 'gh: Not Found (HTTP 404)\n' >&2
    exit 1
}
case "$1" in
    api)
        case "$*" in
            *"/releases/generate-notes"*)
                if [[ -n "${NOTES_BODY:-}" ]]; then
                    printf '%s\n' "$NOTES_BODY"
                    exit 0
                fi
                not_found
                ;;
            *"/git/refs"*)
                exit 0
                ;;
            *"/git/ref/tags/"*)
                if [[ -n "${TAG_SHA:-}" ]]; then
                    printf '%s\n' "$TAG_SHA"
                    exit 0
                fi
                if [[ -n "${TAG_ERROR:-}" ]]; then
                    printf '%s\n' "$TAG_ERROR" >&2
                    exit 1
                fi
                not_found
                ;;
            *"/releases/tags/"*)
                if [[ "${RELEASE_PRESENT:-false}" == "true" ]]; then
                    printf '%s\n' "${VERSION}"
                    exit 0
                fi
                if [[ -n "${RELEASE_ERROR:-}" ]]; then
                    printf '%s\n' "$RELEASE_ERROR" >&2
                    exit 1
                fi
                not_found
                ;;
        esac
        exit 0
        ;;
esac
exit 0
EOF
    chmod +x "$bin/gh"
}

make_state_fixture() {
    local tmp="$1"
    local bin="$tmp/bin"
    make_gh_stub "$bin"
    stub_bin "$bin" git "printf 'v2.8.0\n'"
    printf '' > "$tmp/output"
    printf '' > "$tmp/gh.log"
}

run_state() {
    local tmp="$1"
    shift
    env \
        PATH="$tmp/bin:$PATH" \
        GH_LOG="$tmp/gh.log" \
        GITHUB_OUTPUT="$tmp/output" \
        VERSION="v3.0.0" \
        GITHUB_REPOSITORY="caelestia-kde/caelestia" \
        GITHUB_SHA="abc123" \
        TAG_SHA="${TAG_SHA:-}" \
        TAG_ERROR="${TAG_ERROR:-}" \
        RELEASE_PRESENT="${RELEASE_PRESENT:-false}" \
        RELEASE_ERROR="${RELEASE_ERROR:-}" \
        bash "$STATE" "$@" 2>&1
}

run_summary() {
    local tmp="$1"
    shift
    env \
        VERSION="v3.0.0" \
        GITHUB_SHA="abc123" \
        LAST_TAG="${LAST_TAG-v2.8.0}" \
        TAG_EXISTS="${TAG_EXISTS:-false}" \
        RELEASE_EXISTS="${RELEASE_EXISTS:-false}" \
        GITHUB_STEP_SUMMARY="$tmp/summary.md" \
        bash "$SUMMARY" "$@" 2>&1
}

make_notes_fixture() {
    local tmp="$1"
    local bin="$tmp/bin"
    make_gh_stub "$bin"
    cat > "$bin/git" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GIT_LOG"
exit 0
EOF
    chmod +x "$bin/git"
    printf '' > "$tmp/gh.log"
    printf '' > "$tmp/git.log"
}

run_notes() {
    local tmp="$1"
    shift
    env \
        PATH="$tmp/bin:$PATH" \
        GH_LOG="$tmp/gh.log" \
        GIT_LOG="$tmp/git.log" \
        VERSION="v3.0.0" \
        GITHUB_REPOSITORY="caelestia-kde/caelestia" \
        GITHUB_SHA="abc123" \
        LAST_TAG="v2.8.0" \
        NOTES_BODY="${NOTES_BODY:-}" \
        bash "$NOTES" "$@" 2>&1
}

test_verify_release_artifacts_accepts_valid_bundle() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_artifact_bundle "$tmp/dist"
    out="$(bash "$VERIFY" "$tmp/dist" 2>&1)"; status=$?
    assert_status 0 "$status" "a complete checksummed bundle should verify"
    assert_contains "$out" "Verified release artifacts" "verification should report success"
}

test_verify_release_artifacts_rejects_corrupt_artifact() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_artifact_bundle "$tmp/dist"
    printf 'tampered\n' > "$tmp/dist/caelestia-kde-x86_64-qt6.10.tar.gz"
    out="$(bash "$VERIFY" "$tmp/dist" 2>&1)"; status=$?
    assert_status 1 "$status" "a corrupt artifact should fail verification"
    assert_contains "$out" "FAILED" "sha256sum should report the mismatch"
}

test_verify_release_artifacts_rejects_incomplete_bundle() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_artifact_bundle "$tmp/dist"
    rm "$tmp/dist/caelestia-install-x86_64-v1" "$tmp/dist/caelestia-install-x86_64-v1.sha256"
    out="$(bash "$VERIFY" "$tmp/dist" 2>&1)"; status=$?
    assert_status 1 "$status" "a bundle without an installer should fail verification"
    assert_contains "$out" "no prebuilt installer" "the error should name the missing artifact kind"
}

test_verify_release_artifacts_rejects_missing_checksum() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_artifact_bundle "$tmp/dist"
    rm "$tmp/dist/caelestia-kde-x86_64-qt6.10.tar.gz.sha256"
    out="$(bash "$VERIFY" "$tmp/dist" 2>&1)"; status=$?
    assert_status 1 "$status" "an artifact without a checksum should fail verification"
    assert_contains "$out" "missing its checksum" "the error should name the unchecksummed artifact"
}

test_release_state_query_never_creates_a_tag() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_state_fixture "$tmp"
    out="$(TAG_SHA="" RELEASE_PRESENT=false run_state "$tmp")"; status=$?
    assert_status 0 "$status" "the default read-only query should succeed when the tag does not exist"
    assert_contains "$out" "Tag v3.0.0 does not exist" "the query should report the missing tag"
    assert_file_contains "$tmp/output" "last_tag=v2.8.0" "the previous tag should still be resolved"
    assert_file_contains "$tmp/output" "tag_exists=false"
    assert_file_contains "$tmp/output" "exists=false"
    assert_not_contains "$(cat "$tmp/gh.log")" "git/refs" "the query must not create a tag"
}

test_release_state_create_tag_creates_missing_tag() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_state_fixture "$tmp"
    out="$(TAG_SHA="" RELEASE_PRESENT=false run_state "$tmp" --create-tag)"; status=$?
    assert_status 0 "$status" "--create-tag should succeed when the tag is absent"
    assert_contains "$out" "Created tag v3.0.0" "--create-tag should create the tag"
    assert_file_contains "$tmp/output" "tag_exists=true"
    assert_contains "$(cat "$tmp/gh.log")" "git/refs" "--create-tag should call the tag creation API"
}

test_release_state_refuses_to_move_existing_tag() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_state_fixture "$tmp"
    out="$(TAG_SHA="deadbeef" RELEASE_PRESENT=false run_state "$tmp")"; status=$?
    assert_status 1 "$status" "a tag pointing at another commit must fail"
    assert_contains "$out" "refusing to move it" "the failure should explain the tag conflict"
    assert_not_contains "$(cat "$tmp/gh.log")" "git/refs" "the tag must never be moved"
}

test_release_state_reports_existing_release() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_state_fixture "$tmp"
    out="$(TAG_SHA="abc123" RELEASE_PRESENT=true run_state "$tmp")"; status=$?
    assert_status 0 "$status" "an existing tag and release should succeed"
    assert_contains "$out" "Tag v3.0.0 already exists at abc123" "the existing tag should be reported"
    assert_contains "$out" "Release v3.0.0 already exists" "the existing release should be reported"
    assert_file_contains "$tmp/output" "tag_exists=true"
    assert_file_contains "$tmp/output" "exists=true"
    assert_not_contains "$(cat "$tmp/gh.log")" "git/refs" "an existing tag must not be recreated"
}

test_release_state_fails_on_unexpected_api_errors() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_state_fixture "$tmp"
    out="$(TAG_ERROR="gh: Bad credentials (HTTP 401)" RELEASE_PRESENT=false run_state "$tmp")"; status=$?
    assert_status 1 "$status" "a tag lookup error other than 404 must fail instead of meaning 'missing'"
    assert_contains "$out" "could not query tag v3.0.0" "the failure should name the failed tag lookup"

    make_state_fixture "$tmp"
    out="$(TAG_SHA="abc123" RELEASE_ERROR="gh: Internal Server Error (HTTP 500)" run_state "$tmp")"; status=$?
    assert_status 1 "$status" "a release lookup error other than 404 must fail instead of meaning 'missing'"
    assert_contains "$out" "could not query release v3.0.0" "the failure should name the failed release lookup"
}

test_dry_run_summary_renders_state_and_notes() {
    local tmp out status summary
    tmp="$(new_tmpdir)"
    make_artifact_bundle "$tmp/dist"
    printf '### What'"'"'s New in v3.0.0\n' > "$tmp/notes.md"
    out="$(TAG_EXISTS=false RELEASE_EXISTS=false LAST_TAG="v2.8.0" run_summary "$tmp" "$tmp/dist" "$tmp/notes.md")"; status=$?
    assert_status 0 "$status" "the summary should render for a new release"
    summary="$(cat "$tmp/summary.md")"
    assert_contains "$summary" "## Release dry run — v3.0.0" "the summary should title the dry run"
    assert_contains "$summary" "No tag, release, or sync PR was created." "the summary must state nothing was created"
    assert_contains "$summary" "Tag \`v3.0.0\`: would be created at this commit." "the summary should predict tag creation"
    assert_contains "$summary" "Release \`v3.0.0\`: would be created." "the summary should predict release creation"
    assert_contains "$summary" "caelestia-kde-x86_64-qt6.10.tar.gz" "the summary should list the verified artifacts"
    assert_contains "$summary" "### Release notes preview" "the summary should preview the release notes"
    assert_contains "$summary" "What's New in v3.0.0" "the summary should embed the generated notes"
    assert_contains "$out" "What's New in v3.0.0" "the notes should also be printed to the log"
}

test_dry_run_summary_reports_existing_release_state() {
    local tmp status summary
    tmp="$(new_tmpdir)"
    make_artifact_bundle "$tmp/dist"
    printf 'notes\n' > "$tmp/notes.md"
    TAG_EXISTS=true RELEASE_EXISTS=true LAST_TAG="" run_summary "$tmp" "$tmp/dist" "$tmp/notes.md" >/dev/null; status=$?
    assert_status 0 "$status" "the summary should render for an existing release"
    summary="$(cat "$tmp/summary.md")"
    assert_contains "$summary" "Tag \`v3.0.0\`: already exists at this commit" "the summary should report tag reuse"
    assert_contains "$summary" "Release \`v3.0.0\`: already exists" "the summary should report the existing release"
    assert_contains "$summary" "Previous tag: \`<none>\`" "an empty previous tag should render as <none>"
}

test_generate_release_notes_targets_the_release_commit() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_notes_fixture "$tmp"
    out="$(NOTES_BODY="## New Contributors"$'\n'"* @alice made their first contribution" run_notes "$tmp" "$tmp/notes.md")"; status=$?
    assert_status 0 "$status" "notes generation should succeed"
    assert_contains "$(cat "$tmp/gh.log")" "target_commitish=abc123" \
        "the contributor notes must be generated for the release commit, not the default branch"
    assert_contains "$(cat "$tmp/notes.md")" "@alice made their first contribution" \
        "the contributor section should be included"
}

test_generate_release_notes_warns_when_contributors_fail() {
    local tmp out status
    tmp="$(new_tmpdir)"
    make_notes_fixture "$tmp"
    out="$(NOTES_BODY="" run_notes "$tmp" "$tmp/notes.md")"; status=$?
    assert_status 0 "$status" "a failed contributor lookup should not fail note generation"
    assert_contains "$out" "warning:" "the failure should surface a warning"
    assert_not_contains "$(cat "$tmp/notes.md")" "New Contributors" "no empty contributor section should be emitted"
}

run_tests
