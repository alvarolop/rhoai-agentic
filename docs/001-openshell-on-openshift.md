# 001 — OpenShell on OpenShift: what to know before implementing

**TL;DR:** for RHOAI 3.6, install OpenShell gateway chart `0.1.3` and the console (dashboard) chart `0.1.5` with the `registry.redhat.io` images pinned by digest, behind OIDC against our Keycloak. Kata works today as a gateway-wide RuntimeClass. Agents are created through the OpenShell API or CLI, not as Kubernetes manifests.

Sources, checked 2026-12-14: the [Agent Ops wayfinder](https://opendatahub-io.github.io/agent-ops/wayfinder/#openshell), [opendatahub-io/agent-ops](https://github.com/opendatahub-io/agent-ops) (guides), [opendatahub-io/openshell](https://github.com/opendatahub-io/openshell) (`deploy/rhoai`, the midstream) and [agent-ops PR #15](https://github.com/opendatahub-io/agent-ops/pull/15) (Keycloak guides, still open).

## Support status (RHOAI 3.6, checked 2026-12-18)

OpenShell is **Technology Preview**: no production SLA ([install chapter](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-install_and_enable_openshell)). The OpenShift AI Operator does not manage it; the installer deploys it as two Helm releases, gateway and dashboard, in one namespace ([topology](https://docs.redhat.com/en/documentation/red_hat_openshift_ai/3.6/install-openshell_deployment_topology)). Where our demo stands:

| Piece | Status |
|---|---|
| OpenShell 0.1.3, `registry.redhat.io` images | Technology Preview, as RHOAI 3.6 ships it |
| Installed by Argo CD from the same charts, not by the installer | Same Helm releases; the RHOAI docs only describe the installer |
| Sandboxes in Kata | **Experimental** per the RHOAI docs, which point to the ODH guide ([agent-ops `openshell-with-osc.md`](https://github.com/opendatahub-io/agent-ops/blob/v0.1.3/guides/openshell-with-osc.md)) |
| Sandboxes in `rhoai-agents`, away from the gateway | Only in the upstream docs (shared workspace mode, `server.sandboxNamespace`); the RHOAI docs do not cover it |
| Agent Sandbox Operator, OpenShift sandboxed containers | Separate products with their own support |

Say it this way in a customer demo: OpenShell is a preview; Kata and the separate agent namespace are our choices, backed by the ODH and upstream docs.

## Versions: pin everything

| What | RHOAI 3.6 | agent-ops guides | Latest ODH build |
|---|---|---|---|
| Gateway chart (`oci://ghcr.io/nvidia/openshell/helm-chart`) | `0.1.3` | `0.1.7` | `0.1.12` |
| Console chart (`oci://quay.io/ai-openshell/charts/console`) | `0.1.5` | — | — |
| Images | `registry.redhat.io/rhoai/odh-openshell-{gateway,supervisor,sandbox,dashboard}-rhel9@sha256:…` | `quay.io/opendatahub/odh-openshell-*:v0.1.7-rhaiv.0` | `v0.1.12-rhaiv.0` |
| CLI | matches the gateway chart (`0.1.3`) | `0.1.7` | — |

- ODH published about 24 `vX.Y.Z-rhaiv.N` builds between 2026-11-03 and 2026-12-10. Z-streams move weekly, so never use `odh-stable` or a floating tag.
- **The digests in `deploy/rhoai/config-examples/config.example-rhoai-3.6-postgresql-keycloak.json` do not exist in `registry.redhat.io`** (`manifest unknown`, 2026-12-17). Pin the digests of the published `v3.6.0` tags instead (`skopeo inspect --raw docker://registry.redhat.io/rhoai/odh-openshell-gateway-rhel9:v3.6.0 | sha256sum`); [`values-gateway.yaml`](../06-openshell/values-gateway.yaml) has them. A copy of the example is in [helm-chart-backup](helm-chart-backup/).
- `deploy/rhoai/install.py` is an interim installer "until an OpenShift Operator deploys OpenShell". It first ships with 3.6 GA. Its README also documents the plain Helm path (gateway values plus dashboard values), which is the one that fits Argo CD.

## Prerequisites on the cluster

- **Red Hat build of Agent Sandbox** operator (0.9.0 in the guides), from the Software Catalog. OpenShell creates its `Sandbox` CRs.
- OpenShift 4.20 or later, amd64 nodes, OVN-Kubernetes, and a default StorageClass (workspace PVCs).
- **PostgreSQL 15 or later** for the gateway. SQLite only for a quick test, and it forces a StatefulSet with a single replica. Back up the `openshell-credential-storage-key-encryption-key` Secret together with the database: without it, the stored provider credentials cannot be decrypted.
- Reruns of the installer refuse namespaces holding gateway key material unless you pass `--adopt-existing`. Never install into an existing Data Science Project, because anyone with edit access there could plant keys.

## How agents get created (affects the chart design)

[![OpenShell sandbox create, inference and denied egress](diagrams/openshell-sandbox-create.svg)](diagrams/openshell-sandbox-create.html)

*Interactive version: open [`diagrams/openshell-sandbox-create.html`](diagrams/openshell-sandbox-create.html) locally (GitHub shows HTML as source).*


- A sandbox is created with `openshell sandbox create --from <image> --provider <p> --policy <file>`, or with the Python SDK (`uv add openshell`), through the gateway's gRPC API. The gateway then creates the Agent Sandbox CR and the pods: one workload pod plus one supervisor pod.
- So an agent is **not** a manifest we can `oc apply`. Declaring agents in Git needs something that calls the gateway, such as a Job or an Argo CD hook running the CLI with a gateway token. Writing `Sandbox` CRs directly would bypass the gateway, its policy and its audit. We create ours with [`new-agent.sh`](../06-openshell/new-agent.sh).
- Profiles and providers are also created through the API: `openshell profile import`, then `openshell provider create`.
- **The dashboard (AI hub > Agents) only lists OpenShell sandboxes:** agent-ops BFF keeps `Sandbox`es labelled `openshell.ai/managed-by=openshell` (upstream `odh-dashboard` `packages/agent-ops/bff/internal/integrations/agents/metadata.go`). It shows `openshift.io/display-name` and `openshift.io/description`. Our plain `Sandbox` for OpenCode (`05-agent-sandbox/`) carries that label to show up there.
- **Changing a plain `Sandbox` does not roll its pod** (Agent Sandbox 0.9): after a new image or args, delete the pod and the controller recreates it from the new template.
- **Use the AIPCC harness images instead of bring-your-own-container.** The OpenShell team says to start from the images they build for each harness; the generic sandbox image only has some default binaries. Shared by a colleague in September 2026, still published as of 2026-12-09 (rebuilt together, pin the tag):

  | Harness | Image | Latest tag (2026-12-09) |
  |---|---|---|
  | Codex | `quay.io/aipcc/base-images/agentic/codex` | `0.172.0` |
  | Goose | `quay.io/aipcc/base-images/agentic/goose` | `1.61.1` |
  | OpenClaw | `quay.io/aipcc/base-images/agentic/openclaw` | `2026.12.1-beta.4` |
  | OpenCode | `quay.io/aipcc/base-images/agentic/opencode` | `2.4.3` |
  | Pi | `quay.io/aipcc/base-images/agentic/pi` | `1.7.0` |

  **Claude Code** has no public `base-images/agentic/claude-code` (Quay asks for a login). But its labels say it exists: component `agentic/claude-code-container`, CPE `openshift_ai:3.6`, same GitLab source as the others. So it probably ships with RHOAI 3.6 through registry.redhat.io. Until then there are two public images from the AIPCC agentic CI (checked 2026-12-14, tag `0.5.20.dev0`, rebuilt daily, pin by digest):

  | Image | What it is | Use |
  |---|---|---|
  | `quay.io/aipcc/agentic-ci/claude-sandbox` | The Red Hat `agentic/claude-code` image (Hummingbird Node.js 26, Claude Code 2.1.316, user `sandbox`, home `/sandbox`, label `io.openshell.sandbox.harness=claude-code`) plus CI tooling: `gh`, `glab`, `uv`, `shellcheck`, `shfmt`, the `agentic-ci` package, and a baked `/sandbox/AGENTS.md` | Claude Code inside OpenShell, today |
  | `quay.io/aipcc/agentic-ci/claude-runner` | UBI 10 minimal plus the native `claude` 2.1.251, pinned by SHA-256, user `agent-ci`, same CI tooling | Plain pod or CI job, **not** OpenShell-shaped |

  **`base-images/agentic/<harness>` vs `agentic-ci/<harness>-sandbox`** (checked 2026-12-14): the second is built by [opendatahub-io/agentic-ci](https://github.com/opendatahub-io/agentic-ci) (`images/runner/<harness>/Containerfile.openshell`). It does `FROM quay.io/aipcc/base-images/agentic/<harness>:<older pinned version>@sha256` and adds a static setup shim, the CI tooling (`gh`, `glab`, `uv`, `shellcheck`, `shfmt`, the `agentic-ci` package) and a baked `AGENTS.md`. So:

  | | `base-images/agentic/<harness>` | `agentic-ci/<harness>-sandbox` |
  |---|---|---|
  | Purpose | Product image for RHOAI 3.6 (CPE `openshift_ai:3.6`), hardened Hummingbird base, squashed single layer | CI runner image for agentic-ci (agents fixing PRs, Jira and so on) |
  | Harness version | Latest (codex 0.172.0 on 2026-12-09) | Older pin (codex 0.166.0, opencode 1.19.0) |
  | Published | codex, goose, openclaw, opencode, pi (claude-code private) | codex, opencode, claude (cursor, pi, goose, openclaw repos empty) |
  | Use here | **Default** | Claude Code only, until a public `agentic/claude-code` exists |

  The plain `agentic-ci/claude-runner` (and `images/runner/*/Containerfile`) is for the Podman/local backends, not OpenShell. agentic-ci itself pins OpenShell `v0.1.12-rhaiv.0` (ODH builds) in its CI image.

  Caveats: the `agentic-ci` builds are for Red Hat's own CI, not a product. The baked `AGENTS.md` steers the agent, so override it. If neither fits, build our own with the native binary rather than the Node.js one, so that a policy can name a single binary. The `Containerfile.openshell` files in agentic-starter-kits ([002](002-agentic-starter-kits.md)) are a fallback, not the default.

## Kata (OpenShift sandboxed containers)

[![OpenShell or not, Kata or not](diagrams/sandbox-options.svg)](diagrams/sandbox-options.html)

*Interactive version: open [`diagrams/sandbox-options.html`](diagrams/sandbox-options.html) locally (GitHub shows HTML as source).*


- It works today, validated on OCP 4.22.22, OSC 1.13.1 and Agent Sandbox 0.9.0 with the `kata` RuntimeClass, under `restricted-v2` with no added capabilities. See the guide `openshell-with-osc.md`.
- Two steps:
  1. Approve the RuntimeClass with the label `openshell.ai/sandbox-attachable=true`.
  2. Set `server.defaultRuntimeClassName=kata` on the gateway chart.
- The setting is **gateway-wide**: selecting a RuntimeClass per sandbox needs separate driver configuration. One gateway with Kata and another without is the simple way to compare them.
- Only the workload pod runs in the microVM; the supervisor pod keeps its own runtime. Landlock and seccomp rely on the guest kernel.
- Not validated: peer pods (`kata-remote`) and GPU runtimes. The nftables initramfs patch is only for the old sidecar topology (0.0.116). Since 0.1.x the supervisor is a separate pod and does not need it.

### Kata on AWS without metal nodes (checked 2026-12-17)

- [OSC 1.14](https://docs.redhat.com/en/documentation/openshift_sandboxed_containers/1.14/plan-con_compatibility_with_openshift_osc) lists **AWS nested virtualization as GA** (OCP 4.21.46+, 4.22.26+, 5.0.5+), next to AWS peer pods. A VM worker with nested virtualization runs the plain `kata` RuntimeClass, the one the OpenShell guide validated: set `enableMixedCluster: true` in the `KataConfig` and install NFD ([mixed-node clusters](https://docs.redhat.com/en/documentation/openshift_sandboxed_containers/1.14/plan-con_plan_your_mixed_node_cluster_deployment)). Nested virtualization costs performance.
- Trap: the [Agent Sandbox matrix](https://docs.redhat.com/en/documentation/openshift_sandboxed_containers/1.14/plan-con_compatibility_with_openshift_agent_sandbox) lists only `runc` and `kata-remote` for AWS (`kata-runtime` only on bare metal). Agent Sandbox with Kata on a nested VM is not listed; ask the OSC team before promising it.
- EC2 nested virtualization (AWS, 2026-02): Intel 8th gen (`c8i`, `m8i`, `r8i` and flex). It is off by default, even on `m8i`; enable it on a stopped instance with `aws ec2 modify-instance-cpu-options --instance-id <id> --nested-virtualization enabled`. Check with `oc debug node/<node> -- chroot /host sh -c 'grep -c -w vmx /proc/cpuinfo; ls /dev/kvm'`. `auto-install.sh` (`INSTALL_KATA`) does it on the non-GPU workers, labels them `rhoai-agentic/kata=true` and applies [`01-kata/KataConfig.yaml`](../01-kata/KataConfig.yaml) (`enableMixedCluster`), with one drain per node.
- Up to OCP 5.0, the Machine API cannot set it (AWS `cpuOptions` only has `confidentialCompute`), so a replaced or scaled node comes up without it. Use a dedicated, tainted MachineSet and enable it by hand after scale-up.
- OCP 5.1 adds day-0 support: `compute[].platform.aws.cpuOptions.nestedVirtualization: Enabled` in `install-config.yaml`, through Cluster API, compute pools only ([openshift/installer#11050](https://github.com/openshift/installer/pull/11050)).

## Identity: our Keycloak

- The gateway and the dashboard accept any OIDC issuer: S256 PKCE, an HTTPS issuer, and asymmetric signing.
- PR #15 is the bring-your-own-Keycloak design: one realm shared by several isolated gateways, one per team or namespace. Per gateway it needs:
  - **API client** `openshell-api-<x>`: no login flows, only client roles `users-<x>` and `administrators-<x>`. Its client ID becomes the token audience.
  - **Dashboard client** `openshell-dashboard-<x>`: confidential, PKCE S256, redirect `https://dashboard-<ns>.<apps>/oauth2/callback`, used by oauth2-proxy.
  - **CLI client** `openshell-cli-<x>`: public, PKCE plus device code, redirect `http://127.0.0.1/*`.
  - Groups mapped to the API client roles. Turn "Full Scope Allowed" off on the dashboard and CLI clients.
  - Gateway values: `oidc.audience=openshell-api-<x>`, `rolesClaim=resource_access.openshell-api-<x>.roles`, `adminRole` and `userRole`.
- After login, every user without the admin role still needs **workspace membership**: `openshell workspace member add --workspace default --subject <id> --role user`. Without it every call fails with `not a member of workspace 'default'`.
- Separate gateways are still needed to isolate teams: provider and sandbox records are global to a gateway, not per user. That maps onto the banking demo (one gateway per business unit).
- SPIFFE per sandbox: the guide `agent-identity-openshift.md` uses upstream SPIRE charts (`spire-crds` 0.5.0, `spire` 0.29.0) with a `ClusterSPIFFEID` that selects supervisor pods, plus `server.providerTokenGrants.spiffe.enabled=true`. The deck points to ZTWIM, the OpenShift operator, instead; check which one 3.6 documents.

## Models: RHOAI or MaaS behind a provider

- The guide `inference-routing-rhoai.md` defines a provider profile (`examples/rhoai/openai-compatible.yaml`) that:
  - allows `GET /v1/models` and `POST /v1/chat/completions` on the model Route;
  - grants that only to the listed binaries, by canonical path;
  - injects `OPENAI_API_KEY` as a bearer token.
- The sandbox only sees `openshell:resolve:*` placeholders; the supervisor swaps in the real token.
- The guide uses a ServiceAccount token that lasts 1 hour, refreshed with `openshell provider update`. A **MaaS API key** (rhoai-serving `maas/2-api-key.sh`) lives longer and is the better fit for demos.
- A private CA on the model Route needs `supervisor.network.additionalCaConfigMapName`.

## Observability

- Every allow or deny is an OCSF event: `openshell logs <sandbox> --source sandbox`.
- `demos/mlflow-openshell-tracing` in agent-ops sends agent traces to MLflow on RHOAI.

## Our install: `06-openshell` (checked 2026-12-17)

Argo CD app with three Helm sources: our chart (namespace `rhoai-openshell`, PostgreSQL, realm `openshell`; the sandboxes go to `rhoai-agents` with `server.sandboxNamespace`) plus the gateway and dashboard charts with [`values-gateway.yaml`](../06-openshell/values-gateway.yaml) and [`values-dashboard.yaml`](../06-openshell/values-dashboard.yaml). Traps on the way:

- **A separate sandbox namespace needs the client certificate copied there.** The chart's PKI job writes `openshell-client-tls` only in its own namespace, but each agent's supervisor pod mounts it in the sandbox namespace: without it the supervisor stays Pending (`secret "openshell-client-tls" not found`) and `sandbox create` times out at `ConfigurationPending`. `auto-install.sh` copies it; the job does not regenerate it on later syncs.
- **Argo CD and the gateway chart:** the encryption key Secret is generated with `lookup` + `randBytes`, so every render makes a new one and the stored credentials die. Create it once (`server.credentialStorage.existingSecret`, key `key-encryption-key`, `openssl rand -base64 32`). Also set `agentSandbox.preflight.enabled: false`.
- **RuntimeClass admission:** with `defaultRuntimeClassName: kata`, sandbox creation fails with `RuntimeClass 'kata': external resource not admitted by required labels` until the RuntimeClass carries `openshell.ai/sandbox-attachable=true` and `openshell.ai/sandbox-attachable-workspace=default`. OSC owns it, so `auto-install.sh` labels it.
- **Roles:** we use realm roles (`rolesClaim: realm_access.roles`) instead of PR #15's per-client roles: one gateway, so simpler.
  - `openshell-admin` (`agent-admin`, the automation client) sees every workspace.
  - `openshell-user` alone gets 403 everywhere: the user also needs `openshell workspace member add --workspace default --subject <Keycloak user id> --role user`. The test does it for `agent-developer`. In the dashboard API it then sees `/api/v1/workspaces/default/sandboxes`, not `/api/v1/sandboxes` (admins only).
- **CLI as a service account:** with `OPENSHELL_OIDC_CLIENT_SECRET` set, `gateway add` and `gateway login` use client credentials (client `openshell-automation`). There is no refresh token, so log in again on each run. The CLI also needs the gateway CA: `openshell-client-tls` key `ca.crt` into `~/.config/openshell/gateways/<name>/mtls/ca.crt`.
- **OpenCode image** (`quay.io/aipcc/base-images/agentic/opencode:2.4.3`): the binary is `/usr/local/bin/opencode` (that path goes in the provider profile), and there is no curl. Pass the config as `OPENCODE_CONFIG_CONTENT`. A profile path accepts `*` (`/models-as-a-service/*/v1/chat/completions`).
- **A permanent agent:** make the agent the main process (`-- opencode serve …`) with `--restart-policy always`. Checked on 0.1.3:
  - if the process dies, it restarts in about 15 s and keeps the workspace;
  - a cluster shutdown leaves the sandbox `Stopped`, and `openshell sandbox start` brings it back with its disk;
  - a pod deleted or replaced from outside ends in `Error` (the gateway logs `workload generation changed; suspending stale boundary`). `start` and `stop` both refuse it, so the only way out is to delete and recreate it.
- **Opening a sandbox port** ([`connect.sh`](../06-openshell/connect.sh) does all of this):
  - `--expose 4096` publishes it at `<workspace>--<sandbox>.openshell.localhost`, which does not resolve outside. A public URL needs a wildcard SAN on the gateway certificate, DNS and a wildcard Route.
  - `openshell forward start 4096 <sandbox>` opens it on `127.0.0.1:4096`, through the gateway Route. Same port number on both sides. The CLI leaves its ssh child detached, so kill the whole process group to close it.
  - OpenCode 2.4.3's web UI asks a new browser for a one-time pairing link (5 minutes): `opencode pair --url http://127.0.0.1:4096` inside the sandbox. Run the server as `opencode serve --service …`: without `--service`, `pair` starts a second hidden server and its links fail with "expired or already used".
- **Not on 3.6:** the gateway's MLflow trace relay needs 0.1.6-rhaiv.3 or later (RHOAI 3.7).

## Open questions

- ~~Operator or DSC in 3.6?~~ Helm only: the operator was dropped ([007](007-rhoai-3.5-to-3.7.md)).
- ~~Does AI hub > Agents show OpenShell sandboxes?~~ Yes, any `Sandbox` labelled `openshell.ai/managed-by=openshell`, in any project with the dashboard label. The gateway names them `<workspace>--<name>` and sets no display name.
- SPIRE (upstream Helm) or ZTWIM for SPIFFE on 3.6.

## More from agent-ops (clone in `docs/repos/agent-ops`, commit `d142bae`, 2026-12-10)

- **Provider profile examples to copy:** `examples/rhoai/openai-compatible.yaml` (our MaaS case) and `examples/claude-vertex/google-vertex-ai.yaml`. The Vertex one shows credential **refresh at the gateway** (`refresh.strategy: google_service_account_jwt`), so the sandbox never sees the service-account key. `examples/policies/deny-network.yaml` is the minimal deny-all base policy.
- **`inference.local`:** agent code points the OpenAI SDK at `https://inference.local`. The OpenShell proxy routes it to the configured provider and adds the credential. That's the cleanest way for framework agents to reach MaaS (see `demos/mlflow-openshell-tracing`, which also sends traces to the RHOAI-managed MLflow through a reencrypt Route, passing `MLFLOW_TRACKING_URI` with `--env`).
- **`scripts/setup-rhbk-realm.sh`** creates a test `openshell` realm (realm roles). PR #15's design, with client roles per gateway, is the one to follow for the banking realm.
- **Open PRs to watch** (not merged on 2026-12-14):
  - #15: Keycloak user authentication (manual OIDC setup and workspace membership).
  - #18: **ZTWIM** demo (SPIFFE token grant and token exchange). This is the Red Hat-supported path for the SPIRE vs ZTWIM question.
  - #19: **Red Compass**, a full demo with a fictional company, policies, the OpenShell dashboard and live MLflow tracing. A good model for our banking demo.
  - #14 and #17: move to the OpenShell `0.1.2` Red Hat build. **Z-stream trap:** chart 0.1.x renamed `image.*` to `gateway.image.*` and puts `ghcr.io/nvidia` in front of any repository without a registry. Old values silently pull NVIDIA's gateway and an unpullable supervisor.
- `scc-requirements.md` is about v0.0.85 and is stale.

