#!/bin/bash

set -e

#####################################
# Set your environment variables here
#####################################

INSTALL_AGENT_MODELS=true   # Gemini (AI Studio) as MaaS external models: needs GEMINI_API_KEY in .env
ARGOCD_NAMESPACE=openshift-gitops

#####################################
## Do not modify anything from this line
#####################################

is_true() { [[ "$1" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; }

# Wait up to N seconds; return 0 if user presses 'q' (skip), 1 when full wait completed. Usage: wait_with_skip <seconds>
wait_with_skip() {
  local n=$1
  local i=0 key
  while [[ $i -lt $n ]]; do
    read -t 1 -n 1 key 2>/dev/null || true
    [[ "${key,,}" == "q" ]] && return 0
    sleep 1
    i=$((i + 1))
  done
  return 1
}

# Wait until an Argo CD Application is Synced and Healthy. Usage: wait_for_application <name>
wait_for_application() {
  local app=$1
  echo -e "⏳ Waiting until the application $app is Synced and Healthy"
  while true; do
    local sync health
    sync=$(oc get application "$app" -n "$ARGOCD_NAMESPACE" -o jsonpath='{.status.sync.status}' 2>/dev/null || true)
    health=$(oc get application "$app" -n "$ARGOCD_NAMESPACE" -o jsonpath='{.status.health.status}' 2>/dev/null || true)
    [[ "$sync" == "Synced" && "$health" == "Healthy" ]] && break
    echo "⏳ $app: sync=${sync:-unknown} health=${health:-unknown}... (press q to skip)"
    wait_with_skip 10 && break
  done
}

# Secrets and model names: from the environment or from the git-ignored .env (see .env.example)
if [[ -f ./.env ]]; then set -a; source ./.env; set +a; fi

# Print feature toggles
echo -e "\n===================="
echo -e "FEATURE TOGGLES & CONFIG:"
echo -e " * INSTALL_AGENT_MODELS: $INSTALL_AGENT_MODELS"
echo -e "====================\n"

# Check if the user is logged in
if ! oc whoami &> /dev/null; then
    echo -e "❌ Check. You are not logged in. Please log in and run the script again."
    exit 1
else
    echo -e "✅ Check. You are correctly logged in. Continue..."
fi

echo -e "\n🧠 ======================"
echo -e "🧠 =    Agent models     ="
echo -e "🧠 ======================\n"

if is_true "$INSTALL_AGENT_MODELS"; then
    if [[ -z "$GEMINI_API_KEY" ]]; then
        echo -e "❌ GEMINI_API_KEY is empty. Export it or fill it in .env."
        exit 1
    fi

    echo -e "🚀 Trigger the ArgoCD application of the agent models (Gemini via MaaS)"
    cat application-agent-models.yaml | \
    GEMINI_API_KEY=$GEMINI_API_KEY \
    envsubst '$GEMINI_API_KEY' | oc apply -f -

    wait_for_application agent-models
else
    echo "⏭️  Skip installation of the agent models..."
fi

echo "🎊 That's all!! :)"
