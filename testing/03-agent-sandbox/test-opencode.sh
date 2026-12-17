#!/bin/bash
# Checks the OpenCode Agent Sandbox: it runs in a Kata VM, answers through MaaS, and its Route asks for Basic auth.
# Needs: oc (logged in), curl.

set -uo pipefail

NS=rhoai-agents; FAILS=0
ok()  { echo "  ✅ $*"; }
bad() { echo "  ❌ $*"; FAILS=$((FAILS+1)); }

oc whoami &> /dev/null || { echo "❌ You are not logged in. Please log in and run the script again." >&2; exit 1; }

[[ $(oc get pod opencode -n $NS -o jsonpath='{.spec.runtimeClassName}') == kata ]] && ok "pod runs with runtimeClass kata" || bad "pod is not on kata"

# --standalone: without it, "opencode run" waits for a background service the container does not start
OUT=$(oc exec -n $NS opencode -- sh -c 'cd /workspace && timeout 120 opencode run --standalone "Reply with exactly: OK" </dev/null 2>&1')
[[ $OUT == *OK* ]] && ok "OpenCode answers through MaaS" || bad "OpenCode did not answer: ${OUT: -200}"

URL=https://$(oc get route opencode -n $NS -o jsonpath='{.spec.host}')
PASS=$(oc get secret opencode -n $NS -o jsonpath='{.data.OPENCODE_PASSWORD}' | base64 -d)
[[ $(curl -s -o /dev/null -w '%{http_code}' "$URL/api/session") == 401 ]] && ok "API without password: 401" || bad "API is open without a password"
[[ $(curl -s -o /dev/null -w '%{http_code}' -u "opencode:$PASS" "$URL/api/session") == 200 ]] && ok "API with password: 200" || bad "API refuses the password"

echo "🌐 $URL (user opencode, password: oc get secret opencode -n $NS -o jsonpath='{.data.OPENCODE_PASSWORD}' | base64 -d)"
[[ $FAILS -eq 0 ]] && echo "🎊 All good" || { echo "❌ $FAILS failures"; exit 1; }
