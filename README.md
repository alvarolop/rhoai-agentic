# RHOAI Agents

Demos and GitOps-friendly configuration for the agentic capabilities of Red Hat OpenShift AI 3.6 (OpenShell sandboxes, Kata isolation, MCP Gateway, AI Gateway and agent identity), built on top of the platform from [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops) and the models from [rhoai-serving](https://github.com/alvarolop/rhoai-serving).

> [!IMPORTANT]
> Everything in this repo assumes the cluster was installed with [ocp-on-aws](https://github.com/alvarolop/ocp-on-aws) and OpenShift AI was configured with [rhoai-gitops](https://github.com/alvarolop/rhoai-gitops).
>
> User and agent identity reuses the Keycloak that rhoai-gitops deploys (`INSTALL_KEYCLOAK=true`, from [keycloak-playground](https://github.com/alvarolop/keycloak-playground)). The realm for the agent demos is added there, in rhoai-gitops, not from this repo.
