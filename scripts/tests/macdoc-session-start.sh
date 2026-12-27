#!/bin/bash
# The tests of the macdoc plugin's SessionStart hook live with the plugin.
# ci-gate.sh runs scripts/tests/*.sh only, so this file brings them in (#385).
# Cases that need a Developer ID signed macdoc are skipped where there is none.
set -euo pipefail
exec /bin/bash "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/plugins/macdoc/tests/session-start-reverify.sh"
