#!/bin/bash
# Creates an OpenCode agent in OpenShell, or starts it if it is Stopped. Sandboxes are not manifests: the gateway API creates them.
#   ./06-openshell/new-agent.sh [name] [port]     defaults: opencode 4096. Open it with: PORT=<port> ./06-openshell/connect.sh <name>
# Agent: OpenCode in a Kata VM, no network except its two model providers, running "opencode serve" on <port> for good.
# Once per gateway it also creates what every agent shares:
#   - providers "maas" (a MaaS API key) and "gemini" (GEMINI_API_KEY from .env): stored in the gateway, never in the sandbox
#   - agent-developer as a member of workspace default (agent-admin needs nothing: the admin role covers every workspace)
# Needs: oc (logged in), curl, jq, .env, and the openshell CLI 0.1.3 (same version as the gateway chart):
#   https://github.com/NVIDIA/OpenShell/releases/tag/v0.1.3

set -euo pipefail

NAME=${1:-opencode}; PORT=${2:-4096}; NS=rhoai-openshell
DIR=$(cd "$(dirname "$0")" && pwd)

set -a; . "$DIR/../.env"; set +a
oc whoami &> /dev/null || { echo "❌ You are not logged in. Please log in and run the script again." >&2; exit 1; }
. "$DIR/cli-login.sh"
MAAS_HOST=maas.$DOMAIN

if ! openshell profile list 2>/dev/null | grep -qw maas-openai; then
    sed "s/maas.example.com/$MAAS_HOST/" "$DIR/sandbox/provider-maas.yaml" > "$CA_DIR/../provider-maas.yaml"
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
    openshell profile import -f "$DIR/sandbox/provider-gemini.yaml"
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

if ! openshell sandbox list 2>/dev/null | grep -q "^$NAME "; then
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
    # The port is the same inside and on your machine (openshell forward), so two agents open at once need different ports
    openshell sandbox create --name "$NAME" --from quay.io/aipcc/base-images/agentic/opencode:2.4.3 \
        --provider maas --provider gemini --policy "$DIR/sandbox/policy-deny-network.yaml" \
        --env "OPENCODE_CONFIG_CONTENT=$OPENCODE_CONFIG" --env OPENCODE_DISABLE_MODELS_FETCH=1 --env OPENCODE_DISABLE_AUTOUPDATE=1 \
        --restart-policy always --expose "$PORT" --no-tty --detach -- opencode serve --service --hostname 127.0.0.1 --port "$PORT"
fi
# A cluster shutdown ends the pod and OpenShell keeps the sandbox Stopped (workspace kept) until someone starts it
openshell sandbox list 2>/dev/null | grep -q "^$NAME .*Stopped" && openshell sandbox start "$NAME"
for _ in $(seq 36); do openshell sandbox list 2>/dev/null | grep -q "^$NAME .*Ready" && break; sleep 5; done
openshell sandbox list 2>/dev/null | grep -q "^$NAME .*Ready" || { echo "❌ Sandbox $NAME is not Ready: openshell sandbox list" >&2; exit 1; }

echo "✅ Agent $NAME is Ready. Open it with: PORT=$PORT ./06-openshell/connect.sh $NAME"
