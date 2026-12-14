# Useful links

The links we keep coming back to, by tier. Tier 1: open it most weeks. Tier 2: open it when working on that area. Tier 3: background, or a one-off answer. Clones in `docs/repos/` are marked 📁.

## Tier 1: working references

| Link | Why |
|---|---|
| 📁 [opendatahub-io/agent-ops](https://github.com/opendatahub-io/agent-ops) ([wayfinder](https://opendatahub-io.github.io/agent-ops/wayfinder/#openshell)) | Red Hat's OpenShell-on-OpenShift guides: install, Kata, inference routing, identity. Open PRs #15 (Keycloak), #18 (ZTWIM), #19 (Red Compass demo). [001](001-openshell-on-openshift.md) |
| 📁 [opendatahub-io/architecture-context](https://github.com/opendatahub-io/architecture-context) | Generated architecture docs per RHOAI release (`architecture/rhoai-3.6/`) plus hand-written `overlays/`. The fastest way to answer "what ships in 3.6". [007](007-rhoai-3.5-to-3.7.md) |
| [NVIDIA/OpenShell](https://github.com/NVIDIA/OpenShell) → [opendatahub-io/openshell](https://github.com/opendatahub-io/openshell) | Upstream and midstream OpenShell: policy schema, CLI, chart source |
| [opendatahub-io/models-as-a-service](https://github.com/opendatahub-io/models-as-a-service) | MaaS and the AI Gateway: issues and PRs show what's landing (Praxis ExtProc, Codex harness test #1746, body limit #1792) |
| Charts: `oci://ghcr.io/nvidia/openshell/helm-chart`, `oci://quay.io/ai-openshell/charts/console` | Gateway and console charts. The 3.6 versions (0.1.3 / 0.1.5) are snapshotted in [`helm-chart-backup/`](helm-chart-backup/) |
| [quay.io/aipcc/base-images/agentic](https://quay.io/organization/aipcc) and `quay.io/aipcc/agentic-ci/claude-sandbox` | Harness images for sandboxes (codex, goose, openclaw, opencode, pi; Claude Code) |

## Tier 2: per area

| Link | Why |
|---|---|
| 📁 [opendatahub-io/praxis-agentic-apis](https://github.com/opendatahub-io/praxis-agentic-apis) | Praxis Responses/Conversations chart, `MCPServer` example, shop-outage demo ([flow](https://opendatahub-io.github.io/praxis-agentic-apis/demos/shop-outage/flow.html)). [004](004-praxis-agentic-apis.md) |
| [praxis-proxy/praxis](https://github.com/praxis-proxy/praxis), [praxis-proxy/ai](https://github.com/praxis-proxy/ai) | The proxy and its AI filters (API translation, guardrails, MCP) |
| 📁 [davidseve/agentops-showcase](https://github.com/davidseve/agentops-showcase) | 5-minute security demo script (tests A–D) and the live guardrails switch. [006](006-agentops-showcase.md) |
| 📁 [red-hat-data-services/agentic-starter-kits](https://github.com/red-hat-data-services/agentic-starter-kits) | Agent templates, generic agent chart, OpenShell Containerfiles. [002](002-agentic-starter-kits.md) |
| [kubernetes-sigs/agent-sandbox](https://github.com/kubernetes-sigs/agent-sandbox) | The `Sandbox` CRD OpenShell builds on. 60+ examples, including a plain Claude Code sandbox (`examples/claude-code-sandbox`) |
| [openshift/openshift-docs](https://github.com/openshift/openshift-docs) (branches `enterprise-4.22`, `enterprise-5.0`) | OCP docs as AsciiDoc. docs.redhat.com blocks automated reads, so read these instead. [003](003-mcp-on-openshift.md) |
| [containers/kubernetes-mcp-server](https://github.com/containers/kubernetes-mcp-server) | The OpenShift MCP server (`registry.redhat.io/openshift-mcp/openshift-mcp-server-rhel9`) |
| [opendatahub-io/agentic-ci](https://github.com/opendatahub-io/agentic-ci) | Builds the `agentic-ci/*-sandbox` images. Egress presets, sandbox profiles |
| [Gemini API docs](https://aistudio.google.com/docs/models) and [OpenAI compatibility](https://aistudio.google.com/docs/openai) | Model IDs, limits, compat endpoint. [005](005-gemini-models.md) |

## Tier 3: background

| Link | Why |
|---|---|
| [Red Hat build of Agent Sandbox (OSC 1.13)](https://docs.redhat.com/en/documentation/openshift_sandboxed_containers/1.13/html/deploying_red_hat_build_of_agent_sandbox/) | Product docs for the Agent Sandbox operator |
| [OpenShift 5.0 MCP server intro](https://docs.redhat.com/en/documentation/red_hat_openshift/5.0/integrate-ai_app_mcp_server_intro) | Where the OCP 5 MCP watch list came from |
| [ogx-ai/ogx](https://github.com/ogx-ai/ogx) | Formerly Llama Stack. API translation (OpenAI, Responses, Anthropic Messages). Out of scope unless the AI Gateway falls short |
| 📁 [opendatahub-io/architecture-decision-records](https://github.com/opendatahub-io/architecture-decision-records) | Approved and draft ADRs: MLflow as the registry for MCP servers and agents, AI Gateway tokenomics. Nothing on OpenShell. [007](007-rhoai-3.5-to-3.7.md#direction-from-the-adrs) |
| [fullsend-ai/architecture-context-agent](https://github.com/fullsend-ai/architecture-context-agent) | The pipeline that generates architecture-context |
| [Azure OpenAI v1 API](https://learn.microsoft.com/en-us/azure/ai-foundry/openai/api-version-lifecycle), [Claude in Foundry](https://learn.microsoft.com/en-us/azure/ai-foundry/foundry-models/how-to/use-foundry-models-claude) | Azure's chat, Responses and Anthropic Messages endpoints, if we use Azure |
| `gitlab.com/redhat/rhel-ai/core/base-images/agentic` | Source of the AIPCC harness images (Red Hat internal) |
