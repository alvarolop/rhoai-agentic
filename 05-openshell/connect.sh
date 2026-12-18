#!/bin/bash
# Opens a sandbox's web UI on this machine until you press Ctrl+C.
#   ./05-openshell/connect.sh [sandbox] [namespace]     defaults: opencode rhoai-openshell (PORT=4096)
# The tunnel goes through the OpenShell gateway Route, not a port-forward (Kata pods cannot be port-forwarded).
# For an OpenCode sandbox it also prints a one-time pairing link (OpenCode asks for it in a new browser).
# Needs: oc (logged in) and the openshell CLI 0.1.3, registered by testing/05-openshell/test-openshell.sh.

set -uo pipefail

SANDBOX=${1:-opencode}; NS=${2:-rhoai-openshell}; PORT=${PORT:-4096}

oc whoami &> /dev/null || { echo "❌ You are not logged in. Please log in and run the script again." >&2; exit 1; }

# The gateway of namespace X is registered in the CLI under the name X, logged in as the service account
export OPENSHELL_GATEWAY=$NS
export OPENSHELL_OIDC_CLIENT_SECRET=$(oc get secret openshell-realm -n keycloak -o jsonpath='{.data.automation-client-secret}' | base64 -d)
openshell gateway login $NS > /dev/null || exit 1

openshell sandbox list 2>/dev/null | grep -q "^$SANDBOX .*Ready" || { echo "❌ Sandbox $SANDBOX is not Ready: openshell sandbox list" >&2; exit 1; }

# Own process group: the CLI leaves its ssh child detached, so killing only the CLI would keep the port open
setsid openshell forward start $PORT $SANDBOX &
FORWARD=$!
trap 'kill -- -$FORWARD 2> /dev/null; echo -e "\n🔒 Tunnel closed"' EXIT
sleep 5

echo -e "\n🌐 http://127.0.0.1:$PORT"
if openshell sandbox exec $SANDBOX -- sh -c 'command -v opencode' &> /dev/null; then
    openshell sandbox exec $SANDBOX -- opencode pair --url http://127.0.0.1:$PORT 2>/dev/null | grep -o 'http[^ ]*/auth/connect/[^ ]*' | sed 's/^/🔑 Pairing link (once, 5 minutes): /'
fi
echo "Press Ctrl+C to close the tunnel"
wait $FORWARD
