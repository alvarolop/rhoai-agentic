# Praxis agentic APIs: what is worth it

[opendatahub-io/praxis-agentic-apis](https://github.com/opendatahub-io/praxis-agentic-apis) is cloned into `docs/repos/praxis-agentic-apis/` (git-ignored, read-only). Snapshot reviewed: commit `bcd5801` (2026-11-13), chart `0.1.0`, no releases.

## What Praxis is

[Praxis](https://github.com/praxis-proxy/praxis) is an Apache-2.0 proxy written in Rust (Pingora-based) and built from chained filters. [praxis-proxy/ai](https://github.com/praxis-proxy/ai) adds the AI filters. In the RHOAI agentic story it is the "agentic APIs" half of the **AI Gateway**: MaaS handles models and keys, Praxis serves the OpenAI **Responses** and **Conversations** APIs on top of any Chat Completions backend.

The point is that the **tool loop runs server-side**. A client sends one `POST /v1/responses` with `tools: [...]`. Praxis then calls the model, executes the tool calls, feeds the results back, and repeats (up to `max_infer_iters`) until it has a final answer. Hosted tools:

| Tool | Request | Backend |
|---|---|---|
| MCP | `{"type":"mcp","server_label":"x","connector_id":"mcp-server","require_approval":"never"}` | One connector per pipeline (`openai_mcp_tool_resolve`) |
| Web search | `{"type":"web_search"}` | Brave, key in a Secret |
| File search | `{"type":"file_search", ...}` | **OGX** Files and Vector Stores |

Responses and Conversations are stored in PostgreSQL (`previous_response_id` works, and data survives restarts).

## The chart

`charts/praxis-agentic-apis` wraps the upstream `praxis-gateway` chart (`0.3.0`, `oci://ghcr.io/praxis-proxy/charts`) and adds:
- PostgreSQL 16, in-chart or external;
- NetworkPolicies;
- an OpenShift MCP server declared as an `MCPServer` CR.

The whole Praxis pipeline is one templated YAML (`praxis-gateway.praxisConfig.byo.inline`), with three chains: `ingress` → `responses` → `execution` (iterative router plus agentic loop). Swapping the pipeline means supplying a values file.

## Worth reusing

- **The `MCPServer` CR, the GitOps way to run an MCP server.** It's a working example of the lifecycle operator path: `config.toml` in a ConfigMap, a ServiceAccount bound to `view`, `enabled_tools` cut down to read tools plus `pods_delete`, and `network.ingressFrom`. The operator creates the Deployment, Service and NetworkPolicy. **Note the API group: `mcp.x-k8s.io/v1beta1`**, not the `mcp.openshift.io/v1alpha1` in the OCP 5 docs ([003](003-mcp-on-openshift.md)). The chart says operators serving only `v1alpha1` are not supported. Check what the cluster actually serves.
- **Enabling the operator:** `oc patch datasciencecluster default-dsc --type=merge -p '{"spec":{"components":{"mcplifecycleoperator":{"managementState":"Managed"}}}}'`. rhoai-gitops already sets this with `agentic.enabled`.
- **The demo, `demos/shop-outage`.** An SRE assistant finds a broken shop through MCP (a rotated DB password leaves checkout NotReady), checks runbooks with file search, restarts the pods after asking for approval, and writes an incident report. It has a good story and an animated [flow diagram](https://opendatahub-io.github.io/praxis-agentic-apis/demos/shop-outage/flow.html). We could port it if we drop file search (OGX).
- **Point `global.inference.host` at MaaS** instead of `api.openai.com`. The pipeline injects the bearer from a Secret, so a MaaS API key fits.
- **Clients:** any agent that uses the Responses API (Codex, the OpenAI SDK, LangChain) can use Praxis as its model endpoint and get MCP tools without wiring MCP itself. That's a nice OpenShell story: the sandbox egress policy only needs to allow Praxis.

## Caveats

- **It's a preview with no authentication.** Every request shares one fixed owner (`praxis-standalone`), there is no Route, and it is reachable from the same namespace or by port-forward. `require_approval` is chosen by the caller, so RBAC on the MCP ServiceAccount is the only real limit.
- **The image is experimental.** It needs `ghcr.io/praxis-proxy/ai:latest-experimental` (praxis-ai `0.9.0-experimental`), pinned by digest; stable images since 0.8.0 lack the Responses and agentic-loop filters. Schema upgrades are recreate-only.
- **OGX is required for Files, Vector Stores and file search,** and by default the chart creates a NetworkPolicy in the OGX namespace. Our OGX-free use means: no file search, and `global.ogx.networkPolicy.enabled=false`.
- **One MCP connector per pipeline.** To reach several MCP servers, point it at the **MCP Gateway** instead of a single server. Not tested here; it's the obvious next step, and the TODO lists "Integrate with the RHOAI MCP catalogue".
- The TODO also lists "validate a real client/harness end to end" as open.
