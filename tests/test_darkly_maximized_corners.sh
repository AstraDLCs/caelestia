#!/usr/bin/env bash
# suite: fast
#

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPLOY_KDE="$REPO_ROOT/scripts/04-deploy-kde.sh"

test_the_darkly_decoration_keeps_its_border_on_maximized_windows() {
    assert_file_contains "$DEPLOY_KDE" 'Darkly' "the installer is expected to configure Darkly"

    assert_file_contains "$DEPLOY_KDE" '--file darklyrc' \
        "the setting lives in Darkly's own config file"
    assert_file_contains "$DEPLOY_KDE" '--group "Windeco"' \
        "and in the group the decoration reads"
    assert_file_contains "$DEPLOY_KDE" '--key "DrawBorderOnMaximizedWindows" "true"' \
        "which is what rounds the top corners of a maximized window"
}

run_tests
