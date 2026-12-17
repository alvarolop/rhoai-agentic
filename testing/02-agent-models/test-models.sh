#!/bin/bash
# Mints a 1 h MaaS API key on the "agents" subscription and sends, to every model of agent-models, a plain chat and a
# tool-calling request. Needs: oc (logged in), curl, jq. See docs/005-gemini-models.md.
#
#   testing/02-agent-models/test-models.sh                     # every model of the subscription
#   testing/02-agent-models/test-models.sh gemini-flash-lite   # only this one (saves the 20/day of gemini-hydrogen)

set -uo pipefail

NS=models-as-a-service; SUB=agents; FAILS=0
ok()  { echo "  ✅ $*"; }
bad() { echo "  ❌ $*"; FAILS=$((FAILS+1)); }

oc whoami &> /dev/null || { echo "❌ You are not logged in. Please log in and run the script again." >&2; exit 1; }
HOST=$(oc get route -n openshift-ingress -l gateway.networking.k8s.io/gateway-name=maas-default-gateway -o jsonpath='{.items[0].spec.host}')
MODELS=("$@"); [[ ${#MODELS[@]} -gt 0 ]] || mapfile -t MODELS < <(oc get maassubscription "$SUB" -n "$NS" -o jsonpath='{range .spec.modelRefs[*]}{.name}{"\n"}{end}')

KEY=$(curl -sS -X POST "https://$HOST/maas-api/v1/api-keys" -H "Authorization: Bearer $(oc whoami -t)" -H "Content-Type: application/json" \
    -d "$(jq -n --arg s "$SUB" '{name:"test-agent-models", description:"Created by testing/02-agent-models/test-models.sh", subscription:$s, expiresIn:"1h"}')" | jq -r '.key // empty')
[[ -n "$KEY" ]] || { echo "❌ Could not mint a MaaS API key on subscription $SUB" >&2; exit 1; }

TOOLS='[{"type":"function","function":{"name":"get_weather","description":"Current weather of a city",
  "parameters":{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]}}}]'

for M in "${MODELS[@]}"; do
    echo "== $M"
    URL="https://$HOST/$NS/$M/v1/chat/completions"
    R=$(curl -sS "$URL" -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
        -d "$(jq -n --arg m "$M" '{model:$m, messages:[{role:"user",content:"Say hi in three words"}]}')")
    C=$(jq -r '.choices[0].message.content // empty' <<< "$R" 2>/dev/null)
    [[ -n "$C" ]] && ok "chat: $C" || bad "chat: $R"

    R=$(curl -sS "$URL" -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
        -d "$(jq -n --arg m "$M" --argjson t "$TOOLS" '{model:$m, tools:$t, messages:[{role:"user",content:"What is the weather in Madrid?"}]}')")
    T=$(jq -r '.choices[0].message.tool_calls[0].function | "\(.name)(\(.arguments))"' <<< "$R" 2>/dev/null)
    [[ "$T" == get_weather* ]] && ok "tool call: $T" || bad "tool call: $R"
done

[[ $FAILS -eq 0 ]] && echo "🎊 All good" || { echo "❌ $FAILS failures"; exit 1; }
