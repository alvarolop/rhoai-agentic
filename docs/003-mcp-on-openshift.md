# MCP on OpenShift: server, gateway, registration

Notes from the "MCP server for Red Hat OpenShift" chapter of the OpenShift docs, read from the source ([openshift/openshift-docs](https://github.com/openshift/openshift-docs), branches `enterprise-4.22` and `enterprise-5.0`, `ai_applications/mcp_server/` and `modules/ai-app-mcp-server-*`). docs.redhat.com blocks automated fetches.

## TL;DR

- **We do not need OpenShift 5 for MCP.** The 5.0 chapter's prerequisite is "Red Hat OpenShift AI v3.5 installed on an OpenShift v4.22 cluster". The lifecycle operator needs RHOAI `3.6.0-ae.2` (Early Access, `beta` channel), or 3.6 GA.
- **What changes between 4.22 and 5.0 is the install path.** In 4.22 the server is a Helm chart (`openshift-helm-charts/redhat-openshift-mcp-server`). In 5.0 it is a `MCPServer` CR deployed from the RHOAI MCP Catalog and reconciled by the MCP Lifecycle Operator. 5.0 also adds OIDC auth, token exchange, a metrics endpoint and more toolsets.
- **Registering our own MCP server is the gateway, not the Catalog.** Any server behind an `HTTPRoute` gets into the MCP Gateway with a `MCPServerRegistration`. That answers the "can a company add its own server" question.

[![MCP gateway with registered servers](diagrams/mcp-gateway.svg)](diagrams/mcp-gateway.html)

*Interactive version: open [`diagrams/mcp-gateway.html`](diagrams/mcp-gateway.html) locally (GitHub shows HTML as source).*

## Pieces and CRDs

| Piece | Owner | CRDs |
|---|---|---|
| MCP Gateway | Red Hat Connectivity Link (Kuadrant) | `MCPGatewayExtension`, `MCPServerRegistration` (`mcp.kuadrant.io/v1alpha1`, short name `mcpsr`) |
| MCP Lifecycle Operator | RHOAI 3.6 (Technology Preview) | `MCPServer` (`mcp.x-k8s.io/v1beta1` in 3.6, `v1` in 3.7; see [007](007-rhoai-3.5-to-3.7.md)) |
| MCP Catalog | RHOAI dashboard | creates `MCPServer` CRs |
| Auth | Kuadrant `AuthPolicy` plus Authorino | `kuadrant.io/v1` |
| OpenShift MCP server | upstream [containers/kubernetes-mcp-server](https://github.com/containers/kubernetes-mcp-server), image `registry.redhat.io/openshift-mcp/openshift-mcp-server-rhel9` | configured through `config.toml` in the `openshift-mcp-server` ConfigMap |

`MCPServer` spec: `source.containerImage.ref`, `version`, `toolsets`, `toolsetConfigs`, `replicas`. Status goes `Accepted` → `Available` → `Verified`; `Verified` means the MCP handshake worked.

## Registering a server (the flow we will reuse for our own)

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: { name: my-server-route, namespace: my-ns }
spec:
  parentRefs: [{ kind: Gateway, name: mcp-gateway, namespace: gateway-namespace, sectionName: mcp }]
  hostnames: [<mcp-gateway-host>]
  rules: [{ matches: [{ path: { type: PathPrefix, value: /mcp } }], backendRefs: [{ name: my-server, port: 8080 }] }]
---
apiVersion: mcp.kuadrant.io/v1alpha1
kind: MCPServerRegistration
metadata: { name: my-server, namespace: my-ns }
spec:
  prefix: "myserver_"          # tools show up as myserver_<tool>
  targetRef: { group: gateway.networking.k8s.io, kind: HTTPRoute, name: my-server-route, namespace: my-ns }
```

`oc get mcpsr -A` shows `READY` and the number of discovered `TOOLS`. Clients connect to `<gateway>/mcp`; for Claude Code that's `.mcp.json` with `"type": "http"`.

## Auth: fits our Keycloak plan

- **Gateway authentication:**
  - the broker gets `OAUTH_*` env vars, which serve `/.well-known/oauth-protected-resource`;
  - a Keycloak client scope `mcp-server` is added to the realm's dynamic client registration policy;
  - an `AuthPolicy` with `jwt.issuerUrl: https://<keycloak>/realms/<realm>`;
  - mount the Keycloak CA into Authorino if it is private.
- **Per-tool authorization:** client roles in the token, `resource_access["<ns>/<server>"].roles = [tool names]`. An `AuthPolicy` checks the `x-mcp-toolname` and `x-mcp-servername` headers. This maps directly onto the banking realm: one role per tool per user level.
- **Server to cluster:**
  - passthrough (default) needs the cluster to trust Keycloak as an **external OIDC provider**;
  - otherwise use RFC 8693 token exchange in `config.toml` (`[token_exchange] strategy = "rfc8693"`).
- Use `denied_resources` in `config.toml` to hide Secrets, ConfigMaps and RBAC objects from the agent.

## Our demo: `03-mcp-gateway/` and `04-mcp-server/` (working 2026-12-17, RHOAI 3.6 + RHCL 1.5.2)

`INSTALL_MCP_GATEWAY` (gateway, realm, AuthPolicies) and `INSTALL_MCP_SERVER` (the `MCPServer`) in `auto-install.sh`; test with `testing/03-mcp-gateway/test-mcp-gateway.sh`.

- **Shape:** Gateway `mcp-gateway` in `openshift-ingress` (listeners `mcp` and `mcps` on HTTP 8080, ClusterIP service, edge Route `mcp.<apps domain>`), `MCPGatewayExtension` in `mcp-system`, Keycloak realm `mcp` in the rhoai-gitops Keycloak, OpenShift MCP server from the catalog as `MCPServer` `rhoai-agents/mcp-openshift` (the namespace it shares with the agents) with `spec.gateway.provider: kuadrant`.
- **Access:** group `mcp-users` gets `pods_list_in_namespace` and `pods_get`; `mcp-operators` also gets `pods_log`. Users `mcp-user` and `mcp-operator`, password `DEMO_USERS_PASSWORD` in `.env`. The server's ServiceAccount only has `view` on `rhoai-agents`, so it sees the agents' pods and nothing else.
- **Traps we hit:**
  - The kuadrant provider names the `MCPServerRegistration` **`<MCPServer>-gateway-binding`**, so the Keycloak client holding the tool roles is `rhoai-agents/mcp-openshift-gateway-binding`, not `rhoai-agents/mcp-openshift`.
  - Every request returned **500** (`gRPC status code is not OK` in the gateway log) until the Gateway got `security.opendatahub.io/authorino-tls-bootstrap: "true"`: RHOAI runs Authorino with TLS, and odh-model-controller only adds the TLS EnvoyFilter (`<gateway>-authn-ssl`) to annotated gateways.
  - The gateway forwards the user's Keycloak token, and the server passes it to the Kubernetes API ("the server has asked for the client to provide credentials"). `cluster_auth_mode = "kubeconfig"` in `config.toml` makes it use its ServiceAccount.
  - Roles are `tool:<name>` (RHCL 1.5 and upstream main); the RHCL 1.3 docs used bare tool names.
  - A `KeycloakRealmImport` does not update an existing realm: delete realm `mcp` in Keycloak and the CR to re-import.

## OpenShift 5 watch list

Things that only exist in the 5.0 docs. None blocks us on 4.22 today; revisit when we upgrade.

- MCP server through the `MCPServer` CR and Catalog instead of Helm. The 5.0 doc still depends on RHOAI, so on 4.22 + RHOAI 3.6 we probably get the same.
- `ovn-kubernetes`/`cni-diagnostics` toolsets, and VM management through MCP (`kubevirt` toolset). Both are Technology Preview.
- OpenShift Lightspeed update assessments, run as an `AgenticRun` CR with results in an `AnalysisResult` CR (Technology Preview): OpenShift itself running agents as CRs.
- OCP 5.1: day-0 EC2 nested virtualization for AWS compute pools, so Kata runs on VM workers without a manual step ([001](001-openshell-on-openshift.md#kata-on-aws-without-metal-nodes-checked-2026-12-17)).
- The 4.22 toolset table lists `helm` and `metrics`; the 5.0 one doesn't. We'll have to check whether they were dropped or renamed.

## Open

- The `MCPServer` CRD fields are marked `// CONFIRM` in the 5.0 source, so they're still a draft. **API group conflict:** the docs say `mcp.openshift.io/v1alpha1`, but praxis-agentic-apis ([004](004-praxis-agentic-apis.md)) uses `mcp.x-k8s.io/v1beta1` with `spec.source.type: ContainerImage`, `spec.config` (port, path, arguments, storage), `spec.network.ingressFrom` and `spec.runtime.security.serviceAccountName`. **Settled by [007](007-rhoai-3.5-to-3.7.md):** RHOAI ships `mcp.x-k8s.io`; still confirm with `oc explain mcpserver`.
- The doc is inconsistent about the gateway namespace: `gateway-namespace` vs `mcp-system`. rhoai-gitops installs the operator in `mcp-gateway-system`.
- External OIDC on the cluster changes how all users log in. That's a decision for rhoai-gitops, not this repo. Token exchange avoids it.
