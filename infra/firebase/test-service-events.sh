#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
workspace="$(mktemp -d "${TMPDIR:-/tmp}/vehicle-service-emulators.XXXXXX")"
trap 'rm -rf -- "$workspace"' EXIT
cp "$root/infra/firebase/firestore.rules" "$workspace/firestore.rules"
cat > "$workspace/firebase.json" <<'CONFIG'
{"firestore":{"rules":"firestore.rules"},"emulators":{"auth":{"host":"127.0.0.1","port":19099},"firestore":{"host":"127.0.0.1","port":18080},"hub":{"host":"127.0.0.1","port":14400},"logging":{"host":"127.0.0.1","port":14500},"ui":{"enabled":false},"singleProjectMode":true}}
CONFIG
export VEHICLE_SERVICE_TEST_PROJECT=demo-vehiclelogbook-service-ci
export VEHICLE_SERVICE_TEST_SCRIPT="$root/apps/admin/scripts/test-vehicle-service-events.mjs"
cd "$workspace"
firebase emulators:exec --project "$VEHICLE_SERVICE_TEST_PROJECT" --only auth,firestore 'node "$VEHICLE_SERVICE_TEST_SCRIPT"'
