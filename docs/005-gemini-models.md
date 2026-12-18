# Gemini models for the demos (Google AI Studio)

**TL;DR:** use **Gemini 3.5 Flash Lite** for everyday runs (500 requests/day) and save **Gemini 4 Hydrogen** for the runs we show (20/day). All of them work through the OpenAI-compatible endpoint, with tool calling. The daily quota, not model quality, is the limit: a coding agent makes 20–50 calls per task, and every agent shares one project quota.

Sources: the AI Studio quota page for this account (2026-12-14) and the docs at `aistudio.google.com/docs/{models,openai,rate-limits}` (the old `ai.google.dev` URLs redirect there).

## Selection

Limits are per project: requests/minute, input tokens/minute, requests/day (RPD resets at midnight Pacific).

| Use | Model id | RPM / TPM / RPD | Why |
|---|---|---|---|
| Default for framework agents and harness practice | `gemini-3.5-flash-lite` | 15 / 250K / 500 | Highest RPD with a full context window. Stable. |
| Fallback default | `gemini-3.1-flash-lite` | 15 / 250K / 500 | Separate quota bucket with the same limits. Use it when the first runs out. |
| Demo runs, hard tool-calling tasks | `gemini-4-hydrogen` | 5 / 250K / 20 | Strongest model we can use. 1M context, function calling, structured output, thinking levels up to `xhigh`. |
| Second tier for demos | `gemini-3.8-flash`, `gemini-3.6-flash` | 5 / 250K / 20 each | Separate quota buckets. 3.8 Flash supports function calling and thinking (`minimal` returns an error). |
| Short-prompt agents, many calls | Gemma 4 31B / 26B | 30 / **16K** / 14.4K | Many requests per day, but 16K tokens/minute: one coding-harness prompt fills it. Open weights, so the same model can later run on RHOAI behind MaaS. Its id is not on the models page; get it from `GET /models`. |
| Embeddings, only if our own MCP server needs them | `gemini-embedding-2` | 100 / 30K / 1K | Multimodal. Available on the OpenAI `embeddings` endpoint. |

Not worth it:
- Not usable on this account (quota 0): Gemini 4 Neon, Gemini 4 Carbon, Gemini 3.1 Pro, Gemini 2 Flash, and the image and music models.
- Deprecated or shut down: Gemini 4 Argon (deprecated, routes to Carbon from 2026-12-15) and Computer Use Preview (shut down).
- Weaker than the Flash Lite models with the same daily cap: Gemini 2.5 Flash Lite (20 RPD) and `gemini-3-flash-preview` (a preview).
- Outside our scope:
  - Live, TTS, Transcribe and Lyria are audio and music models.
  - Robotics ER is for robotics.
  - Decision 1 uses its own API.
  - Antigravity and Deep Research are Google-hosted agents, so they don't run in OpenShell.

## Endpoint and tool calling

- Base URL: `https://generativelanguage.googleapis.com/v1beta/openai/`, with the header `Authorization: Bearer $GEMINI_API_KEY`.
- Works: `chat/completions` (streaming, tools, `tool_choice: auto`, structured output through `parse`), `embeddings`, `models`.
- **Missing: the Responses API and an Anthropic Messages endpoint.**
- Traps:
  - Reasoning can't be turned off on Gemini 3 and 4.
  - `reasoning_effort` can't be combined with `thinking_level` in the same request.
  - Google calls the compat layer beta.
  - If both `GOOGLE_API_KEY` and `GEMINI_API_KEY` are set, Google SDKs use `GOOGLE_API_KEY`. Set only one.
- AI Studio keys created after 2026-05-28 are bound to a service account.

## One model API, many agent APIs

[![AI Gateway translating agent APIs](diagrams/ai-gateway.svg)](diagrams/ai-gateway.html)

*Interactive version: open [`diagrams/ai-gateway.html`](diagrams/ai-gateway.html) locally (GitHub shows HTML as source).*

If the gateway falls short, OGX is the local fallback (out of scope for now):

[![OGX as an API bridge](diagrams/ogx-api-bridge.svg)](diagrams/ogx-api-bridge.html)

*Interactive version: open [`diagrams/ogx-api-bridge.html`](diagrams/ogx-api-bridge.html) locally (GitHub shows HTML as source).*


Each agent expects a particular wire API. The only thing Gemini serves is OpenAI `chat/completions`.

| Agent | Expects | With Gemini |
|---|---|---|
| Framework agents (LangGraph, ADK, plain OpenAI SDK) | `chat/completions` | Direct, or through `inference.local` |
| OpenCode, goose, pi, OpenClaw | Configurable provider, Google among them | Direct |
| Codex | Responses API (to verify for 0.172) | Needs a translator: Praxis serves Responses on top of a `chat/completions` backend ([004](004-praxis-agentic-apis.md)) |
| Claude Code | Anthropic Messages | No. Only Anthropic, Vertex or Bedrock |

How we handle it, from simple to complete:

1. **Local:** `.env` holds the key. Each agent reads `GEMINI_API_KEY`, plus `OPENAI_BASE_URL` for OpenAI SDK clients.
2. **In OpenShell:** the key goes into an OpenShell **provider**, never into the sandbox. Copy agent-ops' `examples/rhoai/openai-compatible.yaml`, changing:
   - host to `generativelanguage.googleapis.com`;
   - paths to `/v1beta/openai/models` and `/v1beta/openai/chat/completions`.
   
   Agents then call `inference.local`, and the supervisor injects the key ([001](001-openshell-on-openshift.md#models-rhoai-or-maas-behind-a-provider)). Still unverified: whether `inference.local` accepts the `/v1beta/openai` prefix or only `/v1`.
3. **On the cluster:** the AI Gateway (MaaS + Praxis) gives every agent one endpoint. MaaS serves `chat/completions` for in-cluster models such as Gemma, and Praxis adds Responses on top. Gemini becomes one more backend, and swapping models never touches the agents.

Open questions:
- Whether the Codex version in the AIPCC image still accepts `wire_api = "chat"`.

## Deploy (step 3, on RHOAI 3.5.6)

`02-agent-models/` (Argo CD app `agent-models`, toggle `INSTALL_AGENT_MODELS` in `auto-install.sh`, key from `.env`) registers each AI Studio model as a MaaS external model in `models-as-a-service`, with its own `agents` subscription and auth policy. Clients call `https://maas.<domain>/models-as-a-service/<name>/v1/chat/completions` with a MaaS key and `"model": "<name>"`. Test: `testing/02-agent-models/test-models.sh` (chat + tool call).

Traps (MaaS and IPP `rhoai-3.5` branches):
- **RHOAI 3.6: AI Gateway guardrails on any model break the external models of the same gateway** (checked 2026-12-18). With an `AIGuardrails` (NeMo) on `tinyllama-1b`, every Gemini call returned 400 "Missing or invalid Authorization header" from Google; without it, 200. The external-model processor injects the key, and with guardrails the `ipp` processor after it removes it. The filter order is the same either way: only the `ipp` config changes. Meanwhile the OpenShell agent calls AI Studio directly (provider [`provider-gemini.yaml`](../05-openshell/sandbox/provider-gemini.yaml)); the `maas` provider stays in its config.
- External models only work in the **default tenant** (`models-as-a-service`), not in `maas-keycloak`.
- **RHOAI 3.6:** `path` and `targetModel` are only applied when the tenant has `MaasTenantConfig.spec.apiTranslation.enabled: true` (default off; set in rhoai-gitops `MaasTenantConfig-default-tenant.yaml`). Without it the gateway sends `/v1/chat/completions` with `"model": "<name>"` and AI Studio answers 404.
- Use `inference.opendatahub.io` `ExternalProvider` + `ExternalModel`, not the `maas.opendatahub.io` `ExternalModel` of the MaaS install guide. Only the former takes a `path` (AI Studio needs `/v1beta/openai/chat/completions`), and `MaaSModelRef` reads it first; the MaaS one is legacy and gets migrated with `/v1/chat/completions`.
