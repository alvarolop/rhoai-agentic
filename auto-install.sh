#!/bin/bash

set -e

#####################################
# Set your environment variables here
#####################################

INSTALL_KATA=true           # AWS only: Kata via EC2 nested virtualization on the non-GPU workers (adds one worker if none). Drains and reboots each worker once (needs the OSC operator)
INSTALL_AGENT_MODELS=true   # Gemini (AI Studio) as MaaS external models: needs GEMINI_API_KEY in .env
INSTALL_MCP_GATEWAY=true    # MCP gateway + Keycloak realm mcp + OpenShift MCP server: needs MCP_USERS_PASSWORD in .env
INSTALL_AGENT_SANDBOX=true  # OpenCode as an Agent Sandbox (Kata) using Gemini through MaaS: needs the agent models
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

# Kata on the workers that are neither control-plane nor GPU nodes, one at a time and with a single drain each:
# drain, turn on EC2 nested virtualization (stop/start), label the node so the KataConfig adds it (MCO reboot), uncordon.
# shortcut: the Machine API cannot set nested virtualization until OCP 5.1 (install-config day 0), so a replaced or scaled worker comes up without it; rerun this
install_kata() {
  local region node id type state nodes
  oc get crd kataconfigs.kataconfiguration.openshift.io >/dev/null 2>&1 || {
    echo "❌ No KataConfig CRD. Install the sandboxed containers operator first (rhoai-gitops rhoai-dependencies)."; exit 1; }
  aws ec2 modify-instance-cpu-options help 2>/dev/null | grep -q -- '--nested-virtualization' || {
    echo "❌ Your AWS CLI does not know --nested-virtualization. Update it (aws-cli 2 from 2026-02 or later)."; exit 1; }
  # AWS credentials: git-ignored aws-env-vars in the repo root (a symlink to your ocp-on-aws vars file, as in rhoai-gitops)
  [[ -f ./aws-env-vars ]] || { echo "❌ No ./aws-env-vars. Link it: ln -s <path-to-your-aws-vars-file> aws-env-vars"; exit 1; }
  source ./aws-env-vars
  [[ -n "${AWS_ACCESS_KEY_ID:-}" && -n "${AWS_SECRET_ACCESS_KEY:-}" ]] || {
    echo "❌ aws-env-vars must define AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY."; exit 1; }
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  aws sts get-caller-identity --query Account --output text >/dev/null || { echo "❌ Those AWS credentials do not work."; exit 1; }
  region=$(oc get infrastructure cluster -o jsonpath='{.status.platformStatus.aws.region}')
  [[ -n "$region" ]] || { echo "❌ This is not an AWS cluster."; exit 1; }

  local selector='node-role.kubernetes.io/worker,!node-role.kubernetes.io/control-plane,!feature.node.kubernetes.io/pci-10de.present'
  nodes=$(oc get nodes -l "$selector" -o name)
  # With no worker nodes the operator sees a converged cluster and would put Kata on the control plane: add one installer worker (AZ a)
  if [[ -z "$nodes" ]]; then
    local ms
    ms="$(oc get infrastructure cluster -o jsonpath='{.status.infrastructureName}')-worker-${region}a"
    echo "🎯 No worker nodes for Kata: scaling $ms to 1"
    oc scale machineset "$ms" -n openshift-machine-api --replicas=1
    oc wait machineset "$ms" -n openshift-machine-api --for=jsonpath='{.status.readyReplicas}'=1 --timeout=20m
    nodes=$(oc get nodes -l "$selector" -o name)
  fi
  oc apply -f kata/KataConfig.yaml

  for node in $nodes; do
    node=${node#node/}
    id=$(oc get node "$node" -o jsonpath='{.spec.providerID}'); id=${id##*/}
    type=$(oc get node "$node" -o jsonpath='{.metadata.labels.node\.kubernetes\.io/instance-type}')
    state=$(aws ec2 describe-instances --region "$region" --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].CpuOptions.NestedVirtualization' --output text)
    if [[ "$state" == "enabled" && $(oc get node "$node" -o jsonpath='{.metadata.labels.rhoai-agentic/kata}') == "true" ]]; then
      echo "✅ $node ($type): nested virtualization and Kata already on"; continue
    fi
    if [[ "$state" != "enabled" && -z $(aws ec2 describe-instance-types --region "$region" --instance-types "$type" \
        --filters Name=processor-info.supported-features,Values=nested-virtualization --query 'InstanceTypes[0].InstanceType' --output text | grep -v None) ]]; then
      echo "⚠️  $node ($type): this instance type does not support nested virtualization, skipped"; continue
    fi

    echo "🔄 $node ($id, $type): drain once, then nested virtualization and Kata"
    oc adm cordon "$node"
    if ! oc adm drain "$node" --ignore-daemonsets --delete-emptydir-data --force --timeout=15m; then
      oc adm uncordon "$node"; echo "❌ Could not drain $node. Nothing was stopped."; exit 1
    fi
    if [[ "$state" != "enabled" ]]; then
      aws ec2 stop-instances --region "$region" --instance-ids "$id" >/dev/null
      aws ec2 wait instance-stopped --region "$region" --instance-ids "$id"
      aws ec2 modify-instance-cpu-options --region "$region" --instance-id "$id" --nested-virtualization enabled >/dev/null
      aws ec2 start-instances --region "$region" --instance-ids "$id" >/dev/null
      aws ec2 wait instance-running --region "$region" --instance-ids "$id"
      sleep 60  # let the kubelet report NotReady first, so the wait below sees the restart
      oc wait node "$node" --for=condition=Ready --timeout=20m
    fi
    # The operator moves labelled nodes to the kata-oc pool; the MCO installs Kata and reboots the (still empty) node.
    # Uncordon first: the MCO skips unschedulable nodes, so a cordoned node would wait forever. It drains again itself.
    oc adm uncordon "$node"
    oc label node "$node" rhoai-agentic/kata=true --overwrite
    echo "⏳ $node: waiting for the kata-oc MachineConfig (reboot, up to 60 min)"
    for _ in $(seq 1 120); do
      local cur des st
      cur=$(oc get node "$node" -o jsonpath='{.metadata.annotations.machineconfiguration\.openshift\.io/currentConfig}')
      des=$(oc get node "$node" -o jsonpath='{.metadata.annotations.machineconfiguration\.openshift\.io/desiredConfig}')
      st=$(oc get node "$node" -o jsonpath='{.metadata.annotations.machineconfiguration\.openshift\.io/state}')
      [[ "$des" == rendered-kata-oc-* && "$cur" == "$des" && "$st" == "Done" ]] && break
      sleep 30
    done
    [[ "$des" == rendered-kata-oc-* && "$cur" == "$des" && "$st" == "Done" ]] || {
      echo "❌ $node did not finish the kata-oc update in 60 min. Check: oc get mcp kata-oc"; exit 1; }
    echo "✅ $node: nested virtualization and Kata on"
  done
  oc get runtimeclass kata
}

# Secrets and model names: from the environment or from the git-ignored .env (see .env.example)
if [[ -f ./.env ]]; then set -a; source ./.env; set +a; fi

# Print feature toggles
echo -e "\n===================="
echo -e "FEATURE TOGGLES & CONFIG:"
echo -e " * INSTALL_KATA: $INSTALL_KATA"
echo -e " * INSTALL_AGENT_MODELS: $INSTALL_AGENT_MODELS"
echo -e " * INSTALL_MCP_GATEWAY: $INSTALL_MCP_GATEWAY"
echo -e " * INSTALL_AGENT_SANDBOX: $INSTALL_AGENT_SANDBOX"
echo -e "====================\n"

# Check if the user is logged in
if ! oc whoami &> /dev/null; then
    echo -e "❌ Check. You are not logged in. Please log in and run the script again."
    exit 1
else
    echo -e "✅ Check. You are correctly logged in. Continue..."
fi

echo -e "\n📦 ======================"
echo -e "📦 =   Kata (AWS VMs)    ="
echo -e "📦 ======================\n"

if is_true "$INSTALL_KATA"; then
    install_kata
else
    echo "⏭️  Skip Kata on the workers..."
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

echo -e "\n🔌 ======================"
echo -e "🔌 =     MCP gateway     ="
echo -e "🔌 ======================\n"

if is_true "$INSTALL_MCP_GATEWAY"; then
    if [[ -z "$MCP_USERS_PASSWORD" ]]; then
        echo -e "❌ MCP_USERS_PASSWORD is empty. Export it or fill it in .env."
        exit 1
    fi

    echo -e "🚀 Trigger the ArgoCD application of the MCP gateway"
    cat application-mcp-gateway.yaml | \
    CLUSTER_DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}') \
    MCP_USERS_PASSWORD=$MCP_USERS_PASSWORD \
    envsubst '$CLUSTER_DOMAIN $MCP_USERS_PASSWORD' | oc apply -f -

    wait_for_application mcp-gateway
else
    echo "⏭️  Skip installation of the MCP gateway..."
fi

echo -e "\n🤖 ======================"
echo -e "🤖 =    Agent sandbox    ="
echo -e "🤖 ======================\n"

if is_true "$INSTALL_AGENT_SANDBOX"; then
    oc create namespace agents --dry-run=client -o yaml | oc apply -f -
    # shortcut: the MaaS key (90 days, minted as you on subscription "agents") is created once; delete the Secret and rerun to renew it
    if ! oc get secret opencode -n agents &> /dev/null; then
        echo -e "🔑 Mint a MaaS API key for OpenCode"
        MAAS_HOST=$(oc get route -n openshift-ingress -l gateway.networking.k8s.io/gateway-name=maas-default-gateway -o jsonpath='{.items[0].spec.host}')
        MAAS_API_KEY=$(curl -sS -X POST "https://$MAAS_HOST/maas-api/v1/api-keys" -H "Authorization: Bearer $(oc whoami -t)" \
            -H "Content-Type: application/json" -d '{"name":"opencode","description":"OpenCode agent sandbox (rhoai-agentic)","subscription":"agents","expiresIn":"90d"}' | jq -r '.key // empty')
        [[ -n "$MAAS_API_KEY" ]] || { echo "❌ Could not mint a MaaS API key on subscription agents (INSTALL_AGENT_MODELS first)."; exit 1; }
        oc create secret generic opencode -n agents --from-literal=MAAS_API_KEY="$MAAS_API_KEY" \
            --from-literal=OPENCODE_PASSWORD="$(openssl rand -base64 24 | tr -d '/+=')"
    fi

    echo -e "🚀 Trigger the ArgoCD application of the agent sandbox (OpenCode)"
    cat application-agent-sandbox.yaml | \
    CLUSTER_DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}') \
    envsubst '$CLUSTER_DOMAIN' | oc apply -f -

    wait_for_application agent-sandbox
else
    echo "⏭️  Skip installation of the agent sandbox..."
fi

echo "🎊 That's all!! :)"
