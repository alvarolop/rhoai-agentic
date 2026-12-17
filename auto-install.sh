#!/bin/bash

set -e

#####################################
# Set your environment variables here
#####################################

ENABLE_NESTED_VIRT=false    # AWS only: turn on EC2 nested virtualization on the workers (for Kata). Stops and restarts each worker that lacks it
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

# Turn on EC2 nested virtualization on every worker that is neither a control-plane nor a GPU node (NFD NVIDIA PCI label), one at a time.
# shortcut: the Machine API cannot set it until OCP 5.1 (install-config day 0), so a replaced or scaled worker comes up without it; rerun this
enable_nested_virt() {
  local region node id type state
  aws ec2 modify-instance-cpu-options help 2>/dev/null | grep -q -- '--nested-virtualization' || {
    echo "❌ Your AWS CLI does not know --nested-virtualization. Update it (aws-cli 2 from 2026-02 or later)."; exit 1; }
  region=$(oc get infrastructure cluster -o jsonpath='{.status.platformStatus.aws.region}')
  [[ -n "$region" ]] || { echo "❌ This is not an AWS cluster."; exit 1; }

  for node in $(oc get nodes -l 'node-role.kubernetes.io/worker,!node-role.kubernetes.io/control-plane,!feature.node.kubernetes.io/pci-10de.present' -o name); do
    node=${node#node/}
    id=$(oc get node "$node" -o jsonpath='{.spec.providerID}'); id=${id##*/}
    type=$(oc get node "$node" -o jsonpath='{.metadata.labels.node\.kubernetes\.io/instance-type}')
    state=$(aws ec2 describe-instances --region "$region" --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].CpuOptions.NestedVirtualization' --output text)
    if [[ "$state" == "enabled" ]]; then echo "✅ $node ($type): nested virtualization already on"; continue; fi
    if [[ -z $(aws ec2 describe-instance-types --region "$region" --instance-types "$type" \
        --filters Name=processor-info.supported-features,Values=nested-virtualization --query 'InstanceTypes[0].InstanceType' --output text | grep -v None) ]]; then
      echo "⚠️  $node ($type): this instance type does not support nested virtualization, skipped"; continue
    fi

    echo "🔄 $node ($id, $type): drain, stop, enable nested virtualization, start"
    oc adm cordon "$node"
    if ! oc adm drain "$node" --ignore-daemonsets --delete-emptydir-data --force --timeout=15m; then
      oc adm uncordon "$node"; echo "❌ Could not drain $node. Nothing was stopped."; exit 1
    fi
    aws ec2 stop-instances --region "$region" --instance-ids "$id" >/dev/null
    aws ec2 wait instance-stopped --region "$region" --instance-ids "$id"
    aws ec2 modify-instance-cpu-options --region "$region" --instance-id "$id" --nested-virtualization enabled >/dev/null
    aws ec2 start-instances --region "$region" --instance-ids "$id" >/dev/null
    aws ec2 wait instance-running --region "$region" --instance-ids "$id"
    sleep 60  # let the kubelet report NotReady first, so the wait below sees the restart
    oc wait node "$node" --for=condition=Ready --timeout=20m
    oc adm uncordon "$node"
    echo "✅ $node: nested virtualization on"
  done
}

# Secrets and model names: from the environment or from the git-ignored .env (see .env.example)
if [[ -f ./.env ]]; then set -a; source ./.env; set +a; fi

# Print feature toggles
echo -e "\n===================="
echo -e "FEATURE TOGGLES & CONFIG:"
echo -e " * ENABLE_NESTED_VIRT: $ENABLE_NESTED_VIRT"
echo -e " * INSTALL_AGENT_MODELS: $INSTALL_AGENT_MODELS"
echo -e "====================\n"

# Check if the user is logged in
if ! oc whoami &> /dev/null; then
    echo -e "❌ Check. You are not logged in. Please log in and run the script again."
    exit 1
else
    echo -e "✅ Check. You are correctly logged in. Continue..."
fi

echo -e "\n☁️ ======================"
echo -e "☁️ = Nested virt (AWS)  ="
echo -e "☁️ ======================\n"

if is_true "$ENABLE_NESTED_VIRT"; then
    enable_nested_virt
else
    echo "⏭️  Skip nested virtualization on the workers..."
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
