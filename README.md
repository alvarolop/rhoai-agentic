# RHOAI Agentic

Demos and GitOps-friendly configuration for the agentic capabilities of Red Hat OpenShift AI 3.6 (OpenShell sandboxes, Kata isolation, MCP Gateway, AI Gateway and agent identity), built on top of the platform from [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops) and the models from [rhoai-serving](https://github.com/alvarolop/rhoai-serving).

> [!IMPORTANT]
> Everything in this repo assumes the cluster was installed with [ocp-on-aws](https://github.com/alvarolop/ocp-on-aws) and OpenShift AI was configured with [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops).
>
> User and agent identity reuses the Keycloak that rhoai-gitops deploys (`INSTALL_KEYCLOAK=true`, from [keycloak-playground](https://github.com/alvarolop/keycloak-playground)). The realm for the agent demos is added there, in rhoai-gitops, not from this repo.

## Architecture

Click a box with a corner mark in the interactive overview to open the detailed diagram.

[![RHOAI 3.6 agentic platform overview](docs/diagrams/platform-overview.svg)](docs/diagrams/platform-overview.html)

*Interactive version: open [`docs/diagrams/platform-overview.html`](docs/diagrams/platform-overview.html) locally (GitHub shows HTML as source).*

### Four ways to run an agent

OpenShell decides what the agent may touch, Agent Sandbox turns the request into a pod, and Kata puts that pod in a VM. They are independent layers.

[![OpenShell or not, Kata or not](docs/diagrams/sandbox-options.svg)](docs/diagrams/sandbox-options.html)

*Interactive version: open [`docs/diagrams/sandbox-options.html`](docs/diagrams/sandbox-options.html) locally (GitHub shows HTML as source).*
