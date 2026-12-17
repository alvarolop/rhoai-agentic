# RHOAI Agentic

Demos and GitOps-friendly configuration for the agentic capabilities of Red Hat OpenShift AI 3.6 (OpenShell sandboxes, Kata isolation, MCP Gateway, AI Gateway and agent identity), built on top of the platform from [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops) and the models from [rhoai-serving](https://github.com/alvarolop/rhoai-serving).

> [!IMPORTANT]
> Everything in this repo assumes the cluster was installed with [ocp-on-aws](https://github.com/alvarolop/ocp-on-aws) and OpenShift AI was configured with [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops).
>
> User and agent identity reuses the Keycloak that rhoai-gitops deploys (`INSTALL_KEYCLOAK=true`, from [keycloak-playground](https://github.com/alvarolop/keycloak-playground)). The realm for the agent demos is added there, in rhoai-gitops, not from this repo.

## What gets installed

`./auto-install.sh` installs these in order. Each step has an `INSTALL_*` toggle at the top of the script, a folder and, where it makes sense, a test.

| # | Folder | What | Test | Notes |
|---|---|---|---|---|
| 01 | [`01-kata`](01-kata) | Kata on the AWS workers: EC2 nested virtualization plus the `KataConfig` | `oc get runtimeclass kata` | [001](docs/001-openshell-on-openshift.md#kata-openshift-sandboxed-containers) |
| 02 | [`02-agent-models`](02-agent-models) | Gemini (AI Studio) as MaaS external models, subscription `agents` | [`testing/02-agent-models`](testing/02-agent-models) | [005](docs/005-gemini-models.md) |
| 03 | [`03-mcp-gateway`](03-mcp-gateway) | MCP gateway with Keycloak, and the OpenShift MCP server with one tool per group | [`testing/03-mcp-gateway`](testing/03-mcp-gateway) | [003](docs/003-mcp-on-openshift.md) |
| 04 | [`04-agent-sandbox`](04-agent-sandbox) | OpenCode in a Kata `Sandbox` (project `rhoai-agents`), shown in AI hub > Agents | [`testing/04-agent-sandbox`](testing/04-agent-sandbox) | [001](docs/001-openshell-on-openshift.md#how-agents-get-created-affects-the-chart-design) |

Before running it:
- Copy `.env.example` to `.env` and fill in `GEMINI_API_KEY` and `DEMO_USERS_PASSWORD`.
- For step 01, link your ocp-on-aws AWS vars file: `ln -s <path> aws-env-vars`.

The notes behind each step live in [`docs/`](docs/README.md).

## Architecture

Click a box with a corner mark in the interactive overview to open the detailed diagram.

[![RHOAI 3.6 agentic platform overview](docs/diagrams/platform-overview.svg)](docs/diagrams/platform-overview.html)

*Interactive version: open [`docs/diagrams/platform-overview.html`](docs/diagrams/platform-overview.html) locally (GitHub shows HTML as source).*

### Four ways to run an agent

OpenShell decides what the agent may touch, Agent Sandbox turns the request into a pod, and Kata puts that pod in a VM. They are independent layers.

[![OpenShell or not, Kata or not](docs/diagrams/sandbox-options.svg)](docs/diagrams/sandbox-options.html)

*Interactive version: open [`docs/diagrams/sandbox-options.html`](docs/diagrams/sandbox-options.html) locally (GitHub shows HTML as source).*
