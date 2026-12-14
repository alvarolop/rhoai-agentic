# RHOAI 3.5 → 3.6 → 3.7: what changes for the agentic stack

Source: [opendatahub-io/architecture-context](https://github.com/opendatahub-io/architecture-context), the architecture corpus behind RHOAI planning, one folder per release. Snapshot `04d189c7` (2026-12-14), cloned in `docs/repos/architecture-context/` (2.1 GB). The component docs are **LLM-generated** (the 3.6 corpus is from 2026-10-08) from the release branches. Use them to know where to look, and confirm on the cluster. The `overlays/` folder holds hand-written corrections.

**TL;DR:**
- **We target 3.6** (GA the week of 2026-12-21). 3.7 is not expected before February 2027, so its column is only a watch list.
- 3.6 is the release where the agentic pieces arrive: OpenShell, its dashboard, Praxis, the AI Gateway controller and the MCP lifecycle operator.
- OpenShell is **Helm-only**: its operator was dropped.
- The MCP API group is `mcp.x-k8s.io`.
- The AI Gateway already translates Anthropic Messages ⇄ Chat Completions, which takes care of the OGX question in [005](005-gemini-models.md).

[![AI Gateway translating agent APIs](diagrams/ai-gateway.svg)](diagrams/ai-gateway.html)

*Interactive version: open [`diagrams/ai-gateway.html`](diagrams/ai-gateway.html) locally (GitHub shows HTML as source).*

## Agentic components per release

| Component | 3.5 | 3.6 | 3.7 |
|---|---|---|---|
| OpenShell gateway + dashboard | – (Dev Preview, CLI/SDK) | ✅ new | ✅ |
| AI Gateway: `AIGateway` DSC module (MaaS, batch gateway) | ✅ | ✅ | ✅, plus AI Grid |
| `ai-gateway-controller` (external models, guardrails) | – | ✅ new | ✅ |
| Praxis (`praxis-ai`, `praxis-extproc`, grid, policy) | – | ✅ new | ✅, but the `praxis-extproc` repo is gone (the controller now vendors its manifests) |
| MCP lifecycle operator (DSC module) | ✅ | ✅ | ✅ |
| `agentic-starter-kits` as a component | – | ✅ | removed |
| OpenClaw Enterprise (OCE) | – | – | Tech Preview, Helm |

## What it settles

- **OpenShell install: Helm, not an operator or DSC, in both 3.6 and 3.7.** The 3.7 corpus still calls the operator "planned", installed through `deploy/rhoai/install.py` plus the Helm charts. An operator was targeted as Technology Preview for 3.6, but RHOAIENG-94473 and RHOAIENG-94467 were closed "Won't Do" (overlays 0015 and 0034). The rhods-operator module list (`aigateway`, `mcplifecycleoperator`, `ogx`, …) has no OpenShell in 3.6 or 3.7. This answers the open question in [001](001-openshell-on-openshift.md).
- **The `MCPServer` API group is `mcp.x-k8s.io`.** 3.6 serves `v1alpha1` and `v1beta1` (storage), plus `MCPGatewayBinding` (`v1alpha1`). 3.7 moves to `v1` (storage); `v1alpha1` is still defined but no longer served. The OCP 5 docs' `mcp.openshift.io` doesn't appear anywhere ([003](003-mcp-on-openshift.md)).
- **External models in the AI Gateway (3.6):**
  - `ExternalProvider` and `ExternalModel` (`inference.opendatahub.io/v1alpha1`) add weighted routing and a per-provider `apiFormat`.
  - They replace MaaS's own `ExternalModel` from [005](005-gemini-models.md).
  - The payload processor authenticates to Vertex with GCP OAuth2.
- **Translation in the gateway:** Praxis classifies OpenAI Chat, OpenAI Responses and Anthropic Messages, and **translates Anthropic Messages ⇄ Chat Completions**. 3.7 adds Responses → Chat, and Chat → Azure, Bedrock and Vertex Gemini.
  - So Claude Code against a non-Anthropic model goes through the AI Gateway, without OGX.
  - Caveat: the 3.6 product build of `praxis-extproc` is the FIPS one. It has the `responses` feature but **not `responses-store`**, so there's no stored Responses or Conversations state. Stateful Responses stays in the experimental image ([004](004-praxis-agentic-apis.md)).
- **Guardrails in the gateway:** the `AIGuardrail` CR (`aigateway.opendatahub.io/v1alpha1`, new in 3.6) points at a TrustyAI `NemoGuardrails` and compiles input and output checks into the tenant's ExtProc. This is the product version of agentops-showcase's "switch inference to NeMo" trick ([006](006-agentops-showcase.md)): attach a guardrail to the model instead of swapping OpenShell providers.
- **MaaS auth with external OIDC is enforced at the gateway** (overlay 0032):
  - MaaS turns the tenant's OIDC settings into a Kuadrant `AuthPolicy`, and Authorino validates the JWT.
  - It checks three things in order: `sk-oai-*` API keys, external OIDC JWTs, then OpenShift `TokenReview`.
  - The token's `azp` must equal the configured `clientId`. This matters for the Keycloak realm.

## Direction from the ADRs

[opendatahub-io/architecture-decision-records](https://github.com/opendatahub-io/architecture-decision-records), snapshot `0dd0fb7` (2026-12-10), cloned in `docs/repos/architecture-decision-records/`. **No ADR covers OpenShell, Kata, Agent Sandbox or the MCP Gateway.** What touches us is direction, not tied to a release:

- **ML-0001 (Approved, 2026-09):** MLflow becomes the single registry for every AI asset: models, **MCP servers**, skills, **agents**, prompts and guardrails, following upstream MLflow's MCP Registry RFC. The MCP registry we planned around will live in MLflow.
- **ODH-ADR-0008 (Draft):** separates catalogs (AI Hub: discovery and curation) from registries (MLflow: what is approved). It replaces today's Model Catalog, MCP Catalog and AI Hub overlap.
- **AI Gateway Tokenomics (Approved, 2026-12):** a Metering Service decides budgets; Praxis only asks for an admission state per identity. Rate limits stay in `MaaSSubscription`.
- **MS-0008 (Approved):** the MaaS consumer portal sits behind the Gateway with OIDC through `kube-auth-proxy`, with a path to native Praxis OIDC later.

## Not checked

- What changes inside OpenShell between 3.6 and 3.7 (chart version, Kata, auth).
- How the OpenShell dashboard finds our gateway.
- Why the operator was dropped: the Jira issues aren't public. Overlay 0015 only says that the CRD design was "under active discussion in the community".
