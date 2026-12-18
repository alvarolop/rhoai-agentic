#!/bin/bash
# Checks the MCP gateway end to end: no token -> 401; mcp-user may list pods but not read logs; mcp-operator may do both.
# Needs: oc (logged in), curl, jq, and DEMO_USERS_PASSWORD (from .env, as auto-install.sh).
#
#   testing/03-mcp-gateway/test-mcp-gateway.sh

set -uo pipefail
cd "$(dirname "$0")/../.." && [[ -f .env ]] && { set -a; source .env; set +a; }

NS=rhoai-agents; SERVER=mcp-openshift; PREFIX=openshift; FAILS=0
ok()  { echo "  ✅ $*"; }
bad() { echo "  ❌ $*"; FAILS=$((FAILS+1)); }

oc whoami &> /dev/null || { echo "❌ You are not logged in. Please log in and run the script again." >&2; exit 1; }
[[ -n "${DEMO_USERS_PASSWORD:-}" ]] || { echo "❌ DEMO_USERS_PASSWORD is empty. Export it or fill it in .env." >&2; exit 1; }
MCP="https://$(oc get route mcp-gateway -n openshift-ingress -o jsonpath='{.spec.host}')/mcp"
ISSUER=$(oc get mcpgatewayextension mcp-gateway -n mcp-system -o jsonpath='{.spec.oauthProtectedResource.authorizationServers[0]}')
POD=$(oc get pods -n "$NS" -l mcp-server=$SERVER -o jsonpath='{.items[0].metadata.name}')

token() {
    curl -sS "$ISSUER/protocol/openid-connect/token" -d grant_type=password -d client_id=mcp-client \
        -d username="$1" --data-urlencode password="$DEMO_USERS_PASSWORD" | jq -r '.access_token // empty'
}

session() {
    curl -sS -D - -o /dev/null "$MCP" -H "Authorization: Bearer $1" -H "Content-Type: application/json" \
        -H "Accept: application/json, text/event-stream" \
        -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"0"}}}' \
        | tr -d '\r' | sed -n 's/^[Mm]cp-[Ss]ession-[Ii]d: //p'
}

# call <token> <tool> <args-json>: prints the HTTP code and the first text of the result (or the error)
call() {
    local s; s=$(session "$1")
    curl -sS -o /dev/null "$MCP" -H "Authorization: Bearer $1" -H "Mcp-Session-Id: $s" -H "Content-Type: application/json" \
        -H "Accept: application/json, text/event-stream" -d '{"jsonrpc":"2.0","method":"notifications/initialized"}'
    curl -sS -w '\n%{http_code}' "$MCP" -H "Authorization: Bearer $1" -H "Mcp-Session-Id: $s" -H "Content-Type: application/json" \
        -H "Accept: application/json, text/event-stream" \
        -d "$(jq -cn --arg t "$2" --argjson a "$3" '{jsonrpc:"2.0",id:2,method:"tools/call",params:{name:$t,arguments:$a}}')"
}

# expect <label> <token> <tool> <args> <allowed: yes|no>
expect() {
    local out code body
    out=$(call "$2" "$3" "$4"); code=$(tail -1 <<< "$out"); body=$(sed '$d' <<< "$out" | sed -n 's/^data: //p; /^{/p' | head -1)
    if [[ "$5" == yes ]]; then
        [[ "$code" == 200 && $(jq -r '.result.isError // false' <<< "$body" 2>/dev/null) == false ]] \
            && ok "$1: allowed ($(jq -r '.result.content[0].text' <<< "$body" | head -c 80 | tr '\n' ' ')...)" || bad "$1: expected allowed, got $code $body"
    else
        [[ "$code" != 200 || $(jq -r '.result.isError // .error // false' <<< "$body" 2>/dev/null) != false ]] \
            && ok "$1: denied ($code)" || bad "$1: expected denied, got $code $body"
    fi
}

echo "== Gateway $MCP"
CODE=$(curl -sS -o /dev/null -w '%{http_code}' "$MCP" -H "Content-Type: application/json" -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}')
[[ "$CODE" == 401 ]] && ok "no token: 401" || bad "no token: expected 401, got $CODE"

LIST='{"namespace":"'$NS'"}'; LOG='{"namespace":"'$NS'","name":"'$POD'","tail":3}'
for U in mcp-user mcp-operator; do
    echo "== $U"
    T=$(token "$U"); [[ -n "$T" ]] || { bad "no token from Keycloak"; continue; }
    expect "${PREFIX}_pods_list_in_namespace" "$T" "${PREFIX}_pods_list_in_namespace" "$LIST" yes
    expect "${PREFIX}_pods_log" "$T" "${PREFIX}_pods_log" "$LOG" "$([[ $U == mcp-operator ]] && echo yes || echo no)"
done

[[ $FAILS -eq 0 ]] && echo "🎊 All good" || { echo "❌ $FAILS failures"; exit 1; }
