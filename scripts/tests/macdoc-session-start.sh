#!/bin/bash
# The tests of the macdoc plugin's SessionStart hook live with the plugin.
# ci-gate.sh runs scripts/tests/*.sh only, so this file brings them in (#385, #387).
# Cases that need a Developer ID signed macdoc are skipped where there is none.
set -euo pipefail
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/plugins/macdoc/tests"
/bin/bash "$TESTS/session-start-reverify.sh"
/bin/bash "$TESTS/session-start-download.sh"
