#!/bin/bash

set -e

#####################################
# Set your environment variables here
#####################################

INSTALL_KATA=true           # Kata on the AWS workers (drains and reboots each worker once)
INSTALL_AGENT_MODELS=true   # Gemini as MaaS external models (needs GEMINI_API_KEY in .env)
INSTALL_MCP_GATEWAY=true    # MCP gateway with Keycloak login and per-tool access (needs DEMO_USERS_PASSWORD in .env)
INSTALL_MCP_SERVER=true     # OpenShift MCP server, registered in the MCP gateway
INSTALL_AGENT_SANDBOX=true  # OpenCode in a Kata sandbox, using Gemini through MaaS
INSTALL_OPENSHELL=true      # OpenShell gateway and dashboard, sandboxes in Kata (needs DEMO_USERS_PASSWORD in .env)
ARGOCD_NAMESPACE=openshift-gitops

#####################################
## Do not modify anything from this line
#####################################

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
  local app=$1 sync health
  echo -e "\t⏳ Waiting until the application $app is Synced and Healthy"
  while true; do
    sync=$(oc get applications.argoproj.io "$app" -n "$ARGOCD_NAMESPACE" -o jsonpath='{.status.sync.status}' 2>/dev/null || true)
    health=$(oc get applications.argoproj.io "$app" -n "$ARGOCD_NAMESPACE" -o jsonpath='{.status.health.status}' 2>/dev/null || true)
    [[ "$sync" == "Synced" && "$health" == "Healthy" ]] && break
    echo -e "\t⏳ $app: sync=${sync:-unknown} health=${health:-unknown}... (press q to skip)"
    wait_with_skip 10 && break
  done
}

# Secrets: from the git-ignored .env (see .env.example)
if [[ -f ./.env ]]; then set -a; source ./.env; set +a; fi

# Print feature toggles
echo -e "\n===================="
echo -e "FEATURE TOGGLES & CONFIG:"
echo -e " * INSTALL_KATA: $INSTALL_KATA"
echo -e " * INSTALL_AGENT_MODELS: $INSTALL_AGENT_MODELS"
echo -e " * INSTALL_MCP_GATEWAY: $INSTALL_MCP_GATEWAY"
echo -e " * INSTALL_MCP_SERVER: $INSTALL_MCP_SERVER"
echo -e " * INSTALL_AGENT_SANDBOX: $INSTALL_AGENT_SANDBOX"
echo -e " * INSTALL_OPENSHELL: $INSTALL_OPENSHELL"
echo -e "====================\n"

# Check if the user is logged in
if ! oc whoami &> /dev/null; then
    echo -e "❌ Check. You are not logged in. Please log in and run the script again."
    exit 1
else
    echo -e "✅ Check. You are correctly logged in. Continue..."
fi

CLUSTER_DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}')

# Every agent and MCP server goes here, whatever the toggles say
echo -e "\n🏠 Create the namespace rhoai-agents"
oc apply -f ns-rhoai-agents.yaml


echo -e "\n📦 ======================"
echo -e "📦 =   Kata (AWS VMs)    ="
echo -e "📦 ======================\n"

# Kata needs nested virtualization, an EC2 setting that can only change with the instance stopped.
# Each worker is drained once: stop, enable nested virtualization, start, then the Kata MachineConfig reboots it.
# Note: the Machine API cannot set nested virtualization yet, so a new or replaced worker needs this step again.

if [[ "$INSTALL_KATA" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; then

    echo -e "1️⃣ Load the AWS credentials from ./aws-env-vars (a symlink to your ocp-on-aws vars file)"
    source ./aws-env-vars
    if [[ -z "$AWS_ACCESS_KEY_ID" || -z "$AWS_SECRET_ACCESS_KEY" ]]; then
        echo -e "❌ aws-env-vars must define AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY."
        exit 1
    fi
    export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
    if ! aws ec2 modify-instance-cpu-options help | grep -q -- '--nested-virtualization'; then
        echo -e "❌ Your AWS CLI is too old to enable nested virtualization. Update it."
        exit 1
    fi
    REGION=$(oc get infrastructure cluster -o jsonpath='{.status.platformStatus.aws.region}')

    # Kata goes on plain workers only: not on the control plane and not on GPU nodes
    WORKERS='node-role.kubernetes.io/worker,!node-role.kubernetes.io/control-plane,!feature.node.kubernetes.io/pci-10de.present'
    if [[ -z $(oc get nodes -l "$WORKERS" -o name) ]]; then
        # Without workers, the operator would put Kata on the control plane
        MACHINESET="$(oc get infrastructure cluster -o jsonpath='{.status.infrastructureName}')-worker-${REGION}a"
        echo -e "\t🎯 No plain worker nodes: scaling $MACHINESET to 1"
        oc scale machineset "$MACHINESET" -n openshift-machine-api --replicas=1
        oc wait machineset "$MACHINESET" -n openshift-machine-api --for=jsonpath='{.status.readyReplicas}'=1 --timeout=20m
    fi

    echo -e "\n2️⃣ Create the KataConfig (it only acts on nodes labelled rhoai-agentic/kata=true)"
    oc apply -f 01-kata/KataConfig.yaml

    echo -e "\n3️⃣ Enable Kata on each worker, one at a time"
    for NODE in $(oc get nodes -l "$WORKERS" -o jsonpath='{.items[*].metadata.name}'); do
        if [[ $(oc get node "$NODE" -o jsonpath='{.metadata.labels.rhoai-agentic/kata}') == "true" ]]; then
            echo -e "\t✅ $NODE already has Kata"
            continue
        fi
        INSTANCE_ID=$(oc get node "$NODE" -o jsonpath='{.spec.providerID}'); INSTANCE_ID=${INSTANCE_ID##*/}
        NESTED_VIRT=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$INSTANCE_ID" \
            --query 'Reservations[0].Instances[0].CpuOptions.NestedVirtualization' --output text)

        echo -e "\t🔄 $NODE: drain"
        oc adm drain "$NODE" --ignore-daemonsets --delete-emptydir-data --force --timeout=15m

        if [[ "$NESTED_VIRT" != "enabled" ]]; then
            echo -e "\t🔄 $NODE: stop the EC2 instance, enable nested virtualization and start it"
            aws ec2 stop-instances --region "$REGION" --instance-ids "$INSTANCE_ID" > /dev/null
            aws ec2 wait instance-stopped --region "$REGION" --instance-ids "$INSTANCE_ID"
            aws ec2 modify-instance-cpu-options --region "$REGION" --instance-id "$INSTANCE_ID" --nested-virtualization enabled > /dev/null
            aws ec2 start-instances --region "$REGION" --instance-ids "$INSTANCE_ID" > /dev/null
            aws ec2 wait instance-running --region "$REGION" --instance-ids "$INSTANCE_ID"
            sleep 60  # give the node time to go NotReady, so the wait below sees it come back
            oc wait node "$NODE" --for=condition=Ready --timeout=20m
        fi

        # Uncordon before labelling: the MachineConfig operator skips unschedulable nodes
        echo -e "\t🔄 $NODE: label it for Kata and wait for the MachineConfig reboot (about 10 min)"
        oc adm uncordon "$NODE"
        oc label node "$NODE" rhoai-agentic/kata=true
        until [[ $(oc get node "$NODE" -o jsonpath='{.metadata.annotations.machineconfiguration\.openshift\.io/currentConfig}') == rendered-kata-oc-* ]]; do
            echo -e "\t⏳ $NODE: still updating (oc get mcp kata-oc)"
            sleep 30
        done
        echo -e "\t✅ $NODE has Kata"
    done
else
    echo "⏭️  Skip Kata on the workers..."
fi


echo -e "\n🧠 ======================"
echo -e "🧠 =    Agent models     ="
echo -e "🧠 ======================\n"

if [[ "$INSTALL_AGENT_MODELS" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; then
    if [[ -z "$GEMINI_API_KEY" ]]; then
        echo -e "❌ GEMINI_API_KEY is empty. Fill it in .env."
        exit 1
    fi

    echo -e "🚀 Trigger the ArgoCD application of the agent models (Gemini via MaaS)"
    cat application-agent-models.yaml | \
        GEMINI_API_KEY=$GEMINI_API_KEY envsubst '$GEMINI_API_KEY' | oc apply -f -
    wait_for_application agent-models
else
    echo "⏭️  Skip installation of the agent models..."
fi


echo -e "\n🔌 ======================"
echo -e "🔌 =     MCP gateway     ="
echo -e "🔌 ======================\n"

if [[ "$INSTALL_MCP_GATEWAY" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; then
    if [[ -z "$DEMO_USERS_PASSWORD" ]]; then
        echo -e "❌ DEMO_USERS_PASSWORD is empty. Fill it in .env."
        exit 1
    fi

    echo -e "🚀 Trigger the ArgoCD application of the MCP gateway"
    cat application-mcp-gateway.yaml | \
        CLUSTER_DOMAIN=$CLUSTER_DOMAIN DEMO_USERS_PASSWORD=$DEMO_USERS_PASSWORD \
        envsubst '$CLUSTER_DOMAIN $DEMO_USERS_PASSWORD' | oc apply -f -
    wait_for_application mcp-gateway
else
    echo "⏭️  Skip installation of the MCP gateway..."
fi


echo -e "\n🔌 ======================"
echo -e "🔌 =     MCP server      ="
echo -e "🔌 ======================\n"

if [[ "$INSTALL_MCP_SERVER" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; then
    echo -e "🚀 Trigger the ArgoCD application of the OpenShift MCP server"
    oc apply -f application-mcp-server.yaml
    wait_for_application mcp-server
else
    echo "⏭️  Skip installation of the MCP server..."
fi


echo -e "\n🤖 ======================"
echo -e "🤖 =    Agent sandbox    ="
echo -e "🤖 ======================\n"

if [[ "$INSTALL_AGENT_SANDBOX" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; then

    echo -e "1️⃣ Create the OpenCode secret: a MaaS API key (90 days) and the web UI password"
    if oc get secret opencode -n rhoai-agents &> /dev/null; then
        echo -e "\t✅ Already there. Delete it and rerun to get a new key"
    else
        MAAS_HOST=$(oc get route -n openshift-ingress -l gateway.networking.k8s.io/gateway-name=maas-default-gateway -o jsonpath='{.items[0].spec.host}')
        MAAS_API_KEY=$(curl -sS -X POST "https://$MAAS_HOST/maas-api/v1/api-keys" \
            -H "Authorization: Bearer $(oc whoami -t)" -H "Content-Type: application/json" \
            -d '{"name": "opencode", "subscription": "agents", "expiresIn": "90d"}' | jq -r '.key // empty')
        if [[ -z "$MAAS_API_KEY" ]]; then
            echo -e "❌ Could not get a MaaS API key. The subscription agents comes with INSTALL_AGENT_MODELS."
            exit 1
        fi
        oc create secret generic opencode -n rhoai-agents \
            --from-literal=MAAS_API_KEY="$MAAS_API_KEY" \
            --from-literal=OPENCODE_PASSWORD="$(openssl rand -hex 16)"
    fi

    echo -e "\n2️⃣ Trigger the ArgoCD application of the agent sandbox (OpenCode)"
    cat application-agent-sandbox.yaml | \
        CLUSTER_DOMAIN=$CLUSTER_DOMAIN envsubst '$CLUSTER_DOMAIN' | oc apply -f -
    wait_for_application agent-sandbox

    echo -e "\n\t🌐 OpenCode: https://$(oc get route opencode -n rhoai-agents -o jsonpath='{.spec.host}') (user opencode)"
    echo -e "\t🔑 Password: oc get secret opencode -n rhoai-agents -o jsonpath='{.data.OPENCODE_PASSWORD}' | base64 -d"
else
    echo "⏭️  Skip installation of the agent sandbox..."
fi


echo -e "\n🐚 ======================"
echo -e "🐚 =      OpenShell      ="
echo -e "🐚 ======================\n"

if [[ "$INSTALL_OPENSHELL" =~ ^([Tt]rue|[Yy]es|[1])$ ]]; then
    if [[ -z "$DEMO_USERS_PASSWORD" ]]; then
        echo -e "❌ DEMO_USERS_PASSWORD is empty. Fill it in .env."
        exit 1
    fi

    # Random secrets, created once. Never recreate openshell-kek: it encrypts the provider credentials stored in the database.
    echo -e "1️⃣ Create the OpenShell secrets (database, credential encryption key, Keycloak clients)"
    oc create namespace rhoai-openshell --dry-run=client -o yaml | oc apply -f -
    if ! oc get secret openshell-db -n rhoai-openshell &> /dev/null; then
        DB_PASSWORD=$(openssl rand -hex 16)
        oc create secret generic openshell-db -n rhoai-openshell \
            --from-literal=password="$DB_PASSWORD" \
            --from-literal=uri="postgresql://openshell:$DB_PASSWORD@openshell-db.rhoai-openshell.svc.cluster.local:5432/openshell"
    fi
    if ! oc get secret openshell-kek -n rhoai-openshell &> /dev/null; then
        oc create secret generic openshell-kek -n rhoai-openshell --from-literal=key-encryption-key="$(openssl rand -base64 32)"
    fi
    if ! oc get secret openshell-realm -n keycloak &> /dev/null; then
        oc create secret generic openshell-realm -n keycloak \
            --from-literal=dashboard-client-secret="$(openssl rand -hex 24)" \
            --from-literal=automation-client-secret="$(openssl rand -hex 24)" \
            --from-literal=users-password="$DEMO_USERS_PASSWORD"
    fi
    # Separate check: the realm Secret outlives a deleted rhoai-openshell, so take the client secret from it
    if ! oc get secret openshell-dashboard-oidc -n rhoai-openshell &> /dev/null; then
        oc create secret generic openshell-dashboard-oidc -n rhoai-openshell \
            --from-literal=client-secret="$(oc get secret openshell-realm -n keycloak -o jsonpath='{.data.dashboard-client-secret}' | base64 -d)" \
            --from-literal=cookie-secret="$(openssl rand -base64 32 | tr '+/' '-_' | tr -d '=')"
    fi

    # The gateway only schedules sandboxes on a RuntimeClass that carries these approval labels. OSC owns the object.
    echo -e "\n2️⃣ Approve the kata RuntimeClass for OpenShell sandboxes"
    oc label runtimeclass kata openshell.ai/sandbox-attachable=true openshell.ai/sandbox-attachable-workspace=default --overwrite

    echo -e "\n3️⃣ Trigger the ArgoCD application of OpenShell"
    cat application-openshell.yaml | \
        CLUSTER_DOMAIN=$CLUSTER_DOMAIN envsubst '$CLUSTER_DOMAIN' | oc apply -f -
    wait_for_application openshell

    # The chart creates the client certificate only in its own namespace; the agents' supervisors mount it where they run
    echo -e "\n4️⃣ Copy the gateway client certificate to rhoai-agents, where the OpenShell agents run"
    oc get secret openshell-client-tls -n rhoai-openshell -o json | \
        jq '{apiVersion, kind, type, data, metadata: {name: .metadata.name, namespace: "rhoai-agents"}}' | oc apply -f -

    echo -e "\n\t🌐 Dashboard: https://$(oc get route openshell-dashboard -n rhoai-openshell -o jsonpath='{.spec.host}') (users agent-admin, agent-developer)"
else
    echo "⏭️  Skip installation of OpenShell..."
fi

echo -e "\n🎊 That's all!! :)"
