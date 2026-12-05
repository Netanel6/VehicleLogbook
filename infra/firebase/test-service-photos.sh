#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
workspace="$(mktemp -d "${TMPDIR:-/tmp}/vehicle-photo-emulators.XXXXXX")"
trap 'rm -rf -- "$workspace"' EXIT
cp "$root/infra/firebase/"{firestore,storage}.rules "$workspace/"
cat > "$workspace/firebase.json" <<'CONFIG'
{"firestore":{"rules":"firestore.rules"},"storage":{"rules":"storage.rules"},"emulators":{"auth":{"host":"127.0.0.1","port":29099},"firestore":{"host":"127.0.0.1","port":28080},"storage":{"host":"127.0.0.1","port":29199},"hub":{"host":"127.0.0.1","port":24400},"logging":{"host":"127.0.0.1","port":24500},"ui":{"enabled":false},"singleProjectMode":true}}
CONFIG
export VEHICLE_PHOTO_TEST_SCRIPT="$root/apps/admin/scripts/test-vehicle-service-photos.mjs"
cd "$workspace"
firebase emulators:exec --project demo-vehiclelogbook-photos-ci --only auth,firestore,storage 'node "$VEHICLE_PHOTO_TEST_SCRIPT"'
