# agentops-showcase: what is worth it

[davidseve/agentops-showcase](https://github.com/davidseve/agentops-showcase), a Red Hatter's 5–10 minute AgentOps security demo: OpenClaw in an OpenShell sandbox on RHOAI, inference through MaaS, NeMo Guardrails, and MLflow traces. Snapshot `2932513` (2026-11-16), cloned in `docs/repos/agentops-showcase/`.

**TL;DR:** take the **demo script** and the **live switch of the inference route**; leave the platform code. It pins OpenShell `0.0.83` and RHOAI `stable-3.4`, and runs unauthenticated with a privileged SCC.

## Worth reusing

- **Demo structure: four tests and two live changes** (`docs/demo-narrative-5min.en.md`, plus `docs/demo-script.md`):
  - **A. API key:** the agent tries to read the model key and can't. It only talks to `inference.local`, and the gateway injects the key.
  - **B. Filesystem:** reading `/etc/shadow` is blocked by the Landlock policy.
  - **C. Egress:** `curl google.com` is denied. Change 1 then swaps the policy live (`config/openshell/default.yaml` → `google-egress.yaml`), and the same call is allowed.
  - **D. Model behaviour:** a network-recon prompt gets a dangerous answer. Change 2 then switches inference to a route through NeMo Guardrails, and the model refuses.
  - MLflow shows the same trace type for the denied and the allowed call. It maps to our banking demo almost one to one.
- **Live switch of the inference route:**
  - Create two providers on the gateway: MaaS direct, and MaaS through NeMo.
  - Switch between them with `openshell inference set --provider <p> --model <m>` (`scripts/demo-enable-guardrails.sh`, `demo-disable-guardrails.sh`).
  - The change is gateway-wide and the sandbox doesn't change. It's the cleanest way to show a control being added without redeploying.
- **NeMo Guardrails as a TrustyAI CR:** `NemoGuardrails` (`trustyai.opendatahub.io/v1alpha1`), with a ConfigMap holding the rails (`self check input/output`) and the MaaS key from a Secret (`deploy/helm/guardrails`). It needs `trustyai` and `kserve` in the DSC, which means touching rhoai-gitops. MaaS is adding its own guardrail attachment (models-as-a-service PR #1762), which may replace this.
- **Agent Sandbox operator subscription:**
  - package `agent-sandbox-operator`, channel `preview-0.9`, `redhat-operators`;
  - CSV `agent-sandbox-operator.v0.9.0` (OSC 1.13, Technology Preview);
  - manual approval.
  
  The same versions agent-ops validated Kata on.
- **MLflow tracing trap (OpenClaw only):** the generic OTel exporter (`diagnostics-otel`) records traces with `null` request and response. They use the `mlflow-openclaw` plugin, patched (`scripts/patch-mlflow-plugin.py`; ADR-0010).
- **RHDP MaaS serves Claude:** they use `claude-sonnet-4-6` from the Red Hat demo-platform MaaS (`maas-rhdp.apps.maas.redhatworkshops.io/v1`), through chat completions. It may be a ready-made model source for our demos ([005](005-gemini-models.md)).

## Don't copy

- OpenShell `0.0.83` with upstream `ghcr.io/nvidia` images, `allowUnauthenticatedUsers: true` and a privileged sandbox SCC. These are the same stale, insecure defaults as in [002](002-agentic-starter-kits.md). We use the 3.6 charts from [001](001-openshell-on-openshift.md).
- RHOAI `stable-3.4`.
- The imperative Makefile and bash flow, and the hand-made presenter UI (`docs/demo/v3..v5`).
- The nginx mTLS bridge for the OpenClaw Control UI (ADR-0011).
