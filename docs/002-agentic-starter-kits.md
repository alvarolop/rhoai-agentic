# agentic-starter-kits: what to reuse

[red-hat-data-services/agentic-starter-kits](https://github.com/red-hat-data-services/agentic-starter-kits) is maintained by the RHOAI engineering team. It is cloned into `docs/repos/agentic-starter-kits/` (git-ignored) as a read-only reference: we take ideas and copy pieces, we never edit it in place. Snapshot reviewed: commit `14c85a9` (2026-12-01).

## Layout in one paragraph

Agent code lives in `agents/<framework>/templates/<agent>/`: a FastAPI app with `POST /chat/completions` and `GET /health`, a Makefile, a Dockerfile, an `agent.yaml` listing env vars, and a `values.yaml` overlay. Each framework has one generic Helm chart in `agents/<framework>/deployment/`, which is a near-identical copy across frameworks. Each agent's `values.yaml` overrides it. That is the "code in one place, shared chart in another" split we wanted, already done.

## Worth reusing

| Piece | Path | Why |
|---|---|---|
| Generic agent chart | `agents/langgraph/deployment/` | Deployment, Service, Route, optional SA-token auth. Good base for our shared chart (non-OpenShell path). |
| Coding harness sandbox images | `agents/{claude-code,codex,opencode,openclaw}/deployment/Containerfile.openshell` | Ready flavours on top of a shared OpenShell base image (`sandboxes/base`, UBI 10). Claude Code one solves the "we need our own image" gap. Never push the Claude Code image to a public registry (proprietary binary). |
| Base sandbox policy | `sandboxes/base/policy.yaml` | Minimal `version: 1` policy that 0.1.x accepts. |
| Framework agents in a sandbox | `agents/langgraph/templates/react_agent/OPENSHELL.md`, `agents/google/templates/adk/OPENSHELL.md` | `openshell sandbox create --from IMG --forward 8080 -- uvicorn ...`: the supervisor replaces the image entrypoint, so the command must be passed after `--`. |
| Agentic RAG behind a gateway URL | `docs/agentic-rag-openshell-sandbox.md` | Shows sandbox service URLs (`<ws>--<sandbox>--<svc>.openshell.<apps>`) exposed via a passthrough Route. |
| Custom MCP server | `agents/autogen/templates/mcp_agent/mcp_automl_template/` | FastMCP server with tools from YAML plus JSON Schema, with a Helm values file. Candidate for "our company MCP server" to register in the MCP Gateway. |
| Banking agent | `agents/langgraph/examples/guardrailed_agent/` | Banking agent with NeMo Guardrails. Fits the future banking realm. |
| SA token auth | `components/auth/` | TokenReview middleware. Useful until Keycloak/OIDC is in front. |
| MaaS gateway, llm-d | `infrastructure/llm-d/` | Already targets RHOAI 3.6, including the batch gateway. |

## Do not copy as is

- **OpenShell versions are stale.** The guides pin gateway `0.0.86` (OpenCode) and `0.0.99` (agentic RAG), CLI `0.0.58`, and `quay.io/aipcc/agentic-ci/openshell:0.3.27` (Codex). RHOAI 3.6 uses chart `0.1.3`; see [001](001-openshell-on-openshift.md).
- **The gateway setup is insecure on purpose.** It uses the `privileged` SCC, `allowUnauthenticatedUsers=true`, and patches `gateway.toml` to drop mTLS client certs. It is fine for a lab, but it is the opposite of our Keycloak plan.
- **Images come from personal registries** (`quay.io/hmoghani/openshell-base`). Rebuild into the internal registry or our own quay org.
- **OGX.** Most templates only take an OpenAI-compatible `BASE_URL`, so MaaS works. Agentic RAG and the ADK guide rely on OGX (vector stores, routing); skip them.
- **Agent creation is imperative**: Makefiles and CLI calls (`make deploy-openshell`). Nothing is GitOps. Our chart still needs the Job or hook approach.
- Repo conventions (Conventional Commits, `uv`, Makefiles) are theirs. Ours stay as they are.
