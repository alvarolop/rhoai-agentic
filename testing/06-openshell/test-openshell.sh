#!/bin/bash
# Creates the demo agent "opencode" with 06-openshell/new-agent.sh (only once), then checks it:
# Kata, credential placeholders, OpenCode answers, serve is up, a request to GitHub is denied and logged.
# Needs: oc (logged in), curl, jq, and the openshell CLI 0.1.3 (same version as the gateway chart):
#   https://github.com/NVIDIA/OpenShell/releases/tag/v0.1.3

set -uo pipefail

NS=rhoai-openshell; FAILS=0
DIR=$(cd "$(dirname "$0")/../../06-openshell" && pwd)
ok()  { echo "  ✅ $*"; }
bad() { echo "  ❌ $*"; FAILS=$((FAILS+1)); }

echo "🐚 Setup"
"$DIR/new-agent.sh" opencode 4096 || exit 1
# Log in again: the token lasts 5 minutes with no refresh, and new-agent.sh may have used most of it
. "$DIR/cli-login.sh"

echo "🔬 Checks"
openshell status 2>/dev/null | grep -q 'Status: Connected' && ok "CLI connected to the gateway" || bad "CLI cannot reach the gateway"

[[ $(oc get pod default--opencode -n rhoai-agents -o jsonpath='{.spec.runtimeClassName}') == kata ]] && ok "sandbox pod runs with runtimeClass kata" || bad "sandbox pod is not on kata"

openshell sandbox exec opencode -- sh -c 'case "$OPENAI_API_KEY" in openshell:resolve:*) echo placeholder;; esac' 2>/dev/null | grep -q placeholder \
    && ok "the sandbox only sees credential placeholders" || bad "the sandbox sees a real key"

OUT=$(openshell sandbox exec opencode -- sh -c 'cd /tmp && timeout 120 opencode run --standalone "Reply with exactly: OK" </dev/null 2>&1')
[[ $OUT == *OK* ]] && ok "OpenCode answers through MaaS" || bad "OpenCode did not answer: ${OUT: -200}"

openshell sandbox exec opencode -- node -e 'fetch("http://127.0.0.1:4096/doc").then(r=>console.log(r.status))' 2>/dev/null | grep -q 200 \
    && ok "opencode serve is up on port 4096" || bad "opencode serve does not answer"

openshell sandbox exec opencode -- node -e 'fetch("https://api.github.com/zen").then(()=>console.log("open"),()=>console.log("blocked"))' 2>/dev/null | grep -q blocked \
    && ok "node cannot reach api.github.com" || bad "node reached api.github.com"
sleep 3
openshell logs opencode --source sandbox -n 200 2>/dev/null | grep -q 'DENIED .*api.github.com' \
    && ok "the denial is in the OCSF log (openshell logs opencode --source sandbox)" || bad "no OCSF denial for api.github.com"

echo "💻 OpenCode web UI: ./06-openshell/connect.sh"
echo "🌐 https://dashboard-$NS.$DOMAIN (users agent-admin, agent-developer; password DEMO_USERS_PASSWORD in .env)"
[[ $FAILS -eq 0 ]] && echo "🎊 All good" || { echo "❌ $FAILS failures"; exit 1; }
