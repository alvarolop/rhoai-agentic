# RHOAI Agentic

Demos and GitOps-friendly configuration for the agentic capabilities of Red Hat OpenShift AI 3.6 (OpenShell sandboxes, Kata isolation, MCP Gateway, AI Gateway and agent identity), built on top of the platform from [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops) and the models from [rhoai-serving](https://github.com/alvarolop/rhoai-serving).

> [!IMPORTANT]
> Everything in this repo assumes the cluster was installed with [ocp-on-aws](https://github.com/alvarolop/ocp-on-aws) and OpenShift AI was configured with [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops).
>
> User and agent identity reuses the Keycloak that rhoai-gitops deploys (`INSTALL_KEYCLOAK=true`, from [keycloak-playground](https://github.com/alvarolop/keycloak-playground)). This repo only imports its own realms into it (`mcp`, `openshell`).

## What gets installed

`./auto-install.sh` installs these in order. Each step has an `INSTALL_*` toggle at the top of the script, a folder and, where it makes sense, a test.

| # | Folder | What | Test | Notes |
|---|---|---|---|---|
| 01 | [`01-kata`](01-kata) | Kata on the AWS workers: EC2 nested virtualization plus the `KataConfig` | `oc get runtimeclass kata` | [001](docs/001-openshell-on-openshift.md#kata-openshift-sandboxed-containers) |
| 02 | [`02-agent-models`](02-agent-models) | Gemini (AI Studio) as MaaS external models, subscription `agents` | [`testing/02-agent-models`](testing/02-agent-models) | [005](docs/005-gemini-models.md) |
| 03 | [`03-mcp-gateway`](03-mcp-gateway) | MCP gateway with Keycloak login and per-tool access by group | [`testing/03-mcp-gateway`](testing/03-mcp-gateway) | [003](docs/003-mcp-on-openshift.md) |
| 04 | [`04-mcp-server`](04-mcp-server) | OpenShift MCP server, read-only, registered in the gateway | the 03 test | [003](docs/003-mcp-on-openshift.md) |
| 05 | [`05-agent-sandbox`](05-agent-sandbox) | OpenCode in a Kata `Sandbox` (project `rhoai-agents`), shown in AI hub > Agents | [`testing/05-agent-sandbox`](testing/05-agent-sandbox) | [001](docs/001-openshell-on-openshift.md#how-agents-get-created-affects-the-chart-design) |
| 06 | [`06-openshell`](06-openshell) | OpenShell gateway and dashboard (project `rhoai-openshell`); its agents run in Kata in `rhoai-agents`, next to the plain one. The test also creates the demo agent | [`testing/06-openshell`](testing/06-openshell) | [001](docs/001-openshell-on-openshift.md#our-install-06-openshell-checked-2026-12-17) |

Before running it:
- Copy `.env.example` to `.env` and fill in `GEMINI_API_KEY` and `DEMO_USERS_PASSWORD`.
- For step 01, link your ocp-on-aws AWS vars file: `ln -s <path> aws-env-vars`.

The notes behind each step live in [`docs/`](docs/README.md).

## The demo

Each chapter builds on the one before. Run its test first: it also leaves the demo ready.

1. **Models as a service.** Gemini behind MaaS, with an API key per subscription. `testing/02-agent-models/test-models.sh`
2. **Tools by group.** The same MCP endpoint gives `mcp-user` two tools and `mcp-operator` three. `testing/03-mcp-gateway/test-mcp-gateway.sh`
3. **An agent in a VM.** OpenCode runs in a Kata `Sandbox` and appears in AI hub > Agents. Open its Route, ask for some code, and watch it write and run it.
4. **A governed agent.** The same OpenCode under OpenShell, created by [`06-openshell/new-agent.sh`](06-openshell/new-agent.sh) (the test runs it: `testing/06-openshell/test-openshell.sh`):
   - It only sees placeholders for its model keys; the supervisor injects the real ones, and only for the `opencode` binary. For now it calls Gemini directly instead of through MaaS ([why](docs/005-gemini-models.md)).
   - Ask it to fetch any website: the request is denied.
   - See every allow and deny with `openshell logs opencode --source sandbox`, or in the OpenShell dashboard (`agent-admin`).
   - It runs for good (`opencode serve`, restarted if it dies). Open its web UI with `./06-openshell/connect.sh` (tunnel plus OpenCode pairing link; Ctrl+C closes it).
   - More agents: `./06-openshell/new-agent.sh <name> <port>`, then `PORT=<port> ./06-openshell/connect.sh <name>`. Agents are created through the gateway API, not as manifests.

## Architecture

Click a box with a corner mark in the interactive overview to open the detailed diagram.

[![RHOAI 3.6 agentic platform overview](docs/diagrams/platform-overview.svg)](docs/diagrams/platform-overview.html)

*Interactive version: open [`docs/diagrams/platform-overview.html`](docs/diagrams/platform-overview.html) locally (GitHub shows HTML as source).*

### Four ways to run an agent

OpenShell decides what the agent may touch, Agent Sandbox turns the request into a pod, and Kata puts that pod in a VM. They are independent layers.

[![OpenShell or not, Kata or not](docs/diagrams/sandbox-options.svg)](docs/diagrams/sandbox-options.html)

*Interactive version: open [`docs/diagrams/sandbox-options.html`](docs/diagrams/sandbox-options.html) locally (GitHub shows HTML as source).*
