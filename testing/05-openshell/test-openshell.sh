#!/bin/bash
# Sets up the OpenShell demo, then checks it. Each setup step runs only once, so a rerun only checks:
#   - registers the gateway in the openshell CLI as the admin service account openshell-automation
#   - creates providers "maas" (a MaaS API key) and "gemini" (GEMINI_API_KEY from .env): stored in the gateway, never in the sandbox
#   - adds agent-developer to workspace default (agent-admin needs nothing: the admin role covers every workspace)
#   - creates sandbox "opencode": OpenCode in a Kata VM, no network except those two, running "opencode serve" for good
# Then: Kata, credential placeholder, OpenCode answers, a request to GitHub is denied and logged.
# Needs: oc (logged in), curl, jq, .env, and the openshell CLI 0.1.3 (same version as the gateway chart):
#   https://github.com/NVIDIA/OpenShell/releases/tag/v0.1.3

set -uo pipefail

NS=rhoai-openshell; FAILS=0
DIR=$(cd "$(dirname "$0")/../../05-openshell/sandbox" && pwd)
ok()  { echo "  ✅ $*"; }
bad() { echo "  ❌ $*"; FAILS=$((FAILS+1)); }

set -a; . "$DIR/../../.env"; set +a
oc whoami &> /dev/null || { echo "❌ You are not logged in. Please log in and run the script again." >&2; exit 1; }
echo "🐚 Setup"
. "$DIR/../cli-login.sh"
MAAS_HOST=maas.$DOMAIN

if ! openshell profile list 2>/dev/null | grep -qw maas-openai; then
    sed "s/maas.example.com/$MAAS_HOST/" "$DIR/provider-maas.yaml" > "$CA_DIR/../provider-maas.yaml"
    openshell profile import -f "$CA_DIR/../provider-maas.yaml"
fi

if ! openshell provider list 2>/dev/null | grep -qw '^maas'; then
    OPENAI_API_KEY=$(curl -sS -X POST "https://$MAAS_HOST/maas-api/v1/api-keys" \
        -H "Authorization: Bearer $(oc whoami -t)" -H "Content-Type: application/json" \
        -d '{"name": "openshell", "subscription": "agents", "expiresIn": "90d"}' | jq -r '.key // empty')
    [[ -n "$OPENAI_API_KEY" ]] || { echo "❌ Could not get a MaaS API key (subscription agents, from 02-agent-models)." >&2; exit 1; }
    # The CLI reads the value from the environment, so the key is never in a command line
    OPENAI_API_KEY=$OPENAI_API_KEY openshell provider create --name maas --type maas-openai --credential OPENAI_API_KEY
fi

if ! openshell profile list 2>/dev/null | grep -qw gemini-openai; then
    openshell profile import -f "$DIR/provider-gemini.yaml"
fi

if ! openshell provider list 2>/dev/null | grep -qw '^gemini'; then
    [[ -n "${GEMINI_API_KEY:-}" ]] || { echo "❌ GEMINI_API_KEY is empty. Fill it in .env." >&2; exit 1; }
    openshell provider create --name gemini --type gemini-openai --credential GEMINI_API_KEY
fi

# Role openshell-user is not enough: a non-admin user also needs workspace membership, keyed by its Keycloak user id
KC=https://keycloak-ingress-keycloak.$DOMAIN
KC_TOKEN=$(curl -s "$KC/realms/master/protocol/openid-connect/token" -d grant_type=password -d client_id=admin-cli \
    --data-urlencode username="$(oc get secret keycloak-admin -n keycloak -o jsonpath='{.data.username}' | base64 -d)" \
    --data-urlencode password="$(oc get secret keycloak-admin -n keycloak -o jsonpath='{.data.password}' | base64 -d)" | jq -r .access_token)
DEVELOPER_ID=$(curl -s -H "Authorization: Bearer $KC_TOKEN" "$KC/admin/realms/openshell/users?username=agent-developer&exact=true" | jq -r '.[0].id')
if ! openshell workspace member list --workspace default 2>/dev/null | grep -q "$DEVELOPER_ID"; then
    openshell workspace member add --workspace default --subject "$DEVELOPER_ID" --role user
fi

if ! openshell sandbox list 2>/dev/null | grep -qw '^opencode'; then
    # shortcut: the default model skips MaaS while AI Gateway guardrails break its external models (docs/005); set maas/gemini-flash-lite back when fixed
    MODEL=google/gemini-3.5-flash-lite
    OPENCODE_CONFIG=$(jq -c -n --arg url "https://$MAAS_HOST/models-as-a-service/gemini-flash-lite/v1" --arg model "$MODEL" '{
        "$schema": "https://opencode.ai/config.json", model: $model, autoupdate: false, share: "disabled",
        providers: {
            maas: {name: "OpenShift AI MaaS", package: "@opencode/ai/providers/openai-compatible",
                settings: {baseURL: $url, apiKey: "{env:OPENAI_API_KEY}"},
                models: {"gemini-flash-lite": {modelID: "gemini-flash-lite", capabilities: {tools: true, input: ["text"], output: ["text"]},
                    limit: {context: 1000000, output: 65536}}}},
            google: {name: "Google AI Studio", package: "@opencode/ai/providers/openai-compatible",
                settings: {baseURL: "https://generativelanguage.googleapis.com/v1beta/openai", apiKey: "{env:GEMINI_API_KEY}"},
                models: {"gemini-3.5-flash-lite": {modelID: "gemini-3.5-flash-lite", capabilities: {tools: true, input: ["text"], output: ["text"]},
                    limit: {context: 1000000, output: 65536}}}}}}')
    openshell sandbox create --name opencode --from quay.io/aipcc/base-images/agentic/opencode:2.4.3 \
        --provider maas --provider gemini --policy "$DIR/policy-deny-network.yaml" \
        --env "OPENCODE_CONFIG_CONTENT=$OPENCODE_CONFIG" --env OPENCODE_DISABLE_MODELS_FETCH=1 --env OPENCODE_DISABLE_AUTOUPDATE=1 \
        --restart-policy always --expose 4096 --no-tty --detach -- opencode serve --service --hostname 127.0.0.1 --port 4096
fi
# A cluster shutdown ends the pod and OpenShell keeps the sandbox Stopped (workspace kept) until someone starts it
openshell sandbox list 2>/dev/null | grep -q '^opencode .*Stopped' && openshell sandbox start opencode
for _ in $(seq 36); do openshell sandbox list 2>/dev/null | grep -q '^opencode .*Ready' && break; sleep 5; done

echo "🔬 Checks"
openshell status 2>/dev/null | grep -q 'Status: Connected' && ok "CLI connected to the gateway" || bad "CLI cannot reach the gateway"

[[ $(oc get pod default--opencode -n $NS -o jsonpath='{.spec.runtimeClassName}') == kata ]] && ok "sandbox pod runs with runtimeClass kata" || bad "sandbox pod is not on kata"

openshell sandbox exec opencode -- sh -c 'case "$OPENAI_API_KEY$GEMINI_API_KEY" in openshell:resolve:*openshell:resolve:*) echo placeholder;; esac' 2>/dev/null | grep -q placeholder \
    && ok "the sandbox only sees credential placeholders" || bad "the sandbox sees a real key"

OUT=$(openshell sandbox exec opencode -- sh -c 'cd /tmp && timeout 120 opencode run --standalone "Reply with exactly: OK" </dev/null 2>&1')
[[ $OUT == *OK* ]] && ok "OpenCode answers through its model provider" || bad "OpenCode did not answer: ${OUT: -200}"

openshell sandbox exec opencode -- node -e 'fetch("http://127.0.0.1:4096/doc").then(r=>console.log(r.status))' 2>/dev/null | grep -q 200 \
    && ok "opencode serve is up on port 4096" || bad "opencode serve does not answer"

openshell sandbox exec opencode -- node -e 'fetch("https://api.github.com/zen").then(()=>console.log("open"),()=>console.log("blocked"))' 2>/dev/null | grep -q blocked \
    && ok "node cannot reach api.github.com" || bad "node reached api.github.com"
sleep 3
openshell logs opencode --source sandbox -n 200 2>/dev/null | grep -q 'DENIED .*api.github.com' \
    && ok "the denial is in the OCSF log (openshell logs opencode --source sandbox)" || bad "no OCSF denial for api.github.com"

echo "💻 OpenCode web UI: ./05-openshell/connect.sh"
echo "🌐 https://dashboard-$NS.$DOMAIN (users agent-admin, agent-developer; password DEMO_USERS_PASSWORD in .env)"
[[ $FAILS -eq 0 ]] && echo "🎊 All good" || { echo "❌ $FAILS failures"; exit 1; }
