# rhoai-agentic

Demos and GitOps configuration for the agentic features of RHOAI 3.6 (OpenShell, Kata, MCP Gateway, AI Gateway). Everything in the repo is written in English.

## Reference clones: `docs/repos/`

`docs/repos/` holds upstream repos cloned for reference. It is git-ignored and read-only.

- **Do not read, search or analyse `docs/repos/` by default.** Exclude it from repo-wide greps and globs. Open it only when a task needs a specific upstream file. The notes in `docs/NNN-*.md` already summarise each clone; start there.
- Never edit, commit or vendor anything from it. To reuse a piece, copy it into this repo and cite the upstream commit.
- Refresh a clone with `git -C docs/repos/<repo> pull`, then update the snapshot commit in its notes.

| Clone | Notes |
|---|---|
| [opendatahub-io/agent-ops](https://github.com/opendatahub-io/agent-ops) | [001](docs/001-openshell-on-openshift.md) |
| [opendatahub-io/openshell](https://github.com/opendatahub-io/openshell) | [001](docs/001-openshell-on-openshift.md) |
| [red-hat-data-services/agentic-starter-kits](https://github.com/red-hat-data-services/agentic-starter-kits) | [002](docs/002-agentic-starter-kits.md) |
| [opendatahub-io/praxis-agentic-apis](https://github.com/opendatahub-io/praxis-agentic-apis) | [004](docs/004-praxis-agentic-apis.md) |
| [davidseve/agentops-showcase](https://github.com/davidseve/agentops-showcase) | [006](docs/006-agentops-showcase.md) |
| [opendatahub-io/architecture-context](https://github.com/opendatahub-io/architecture-context) | [007](docs/007-rhoai-3.5-to-3.7.md) |
| [opendatahub-io/architecture-decision-records](https://github.com/opendatahub-io/architecture-decision-records) | [007](docs/007-rhoai-3.5-to-3.7.md#direction-from-the-adrs) |

Upstream Helm chart snapshots are a different thing: they live in `docs/helm-chart-backup/` and **are** committed.

## Layout (same pattern as rhoai-nim / rhoai-serving)

- `auto-install.sh`: one `INSTALL_<FEATURE>` toggle per feature; applies `application-<feature>.yaml` with `envsubst` (secrets from `.env`) and waits for the Argo CD app.
- `NN-<feature>/`: Helm chart (or manifests) per feature, numbered in install order (the order of `auto-install.sh`), templates named `<Kind>-<name>.yaml`; variants as `values-<x>.yaml`.
- `testing/NN-<feature>/`: one test script per feature, same number as its folder.
- Operators (Agent Sandbox, sandboxed containers) live in rhoai-gitops `rhoai-dependencies`, not here.

## How we work here

- **Ponytail (full) is the default** for code and docs: the smallest change that fully solves the task. No code, chart, template or option that the demos do not use; no notes that restate upstream docs or say nothing new. Keep a fact only if it changes a decision or saves a trap.
- **Diagrams are made with the archify skill**, never hand-drawn Mermaid or ASCII. Commit both `docs/diagrams/<slug>.html` (interactive, open locally) and `docs/diagrams/<slug>.svg` (exported with archify's `export-svg.mjs`, theme `auto`), because GitHub shows HTML as source. Notes embed the SVG and link the HTML; the archify source of each diagram lives in `docs/diagrams/src/<slug>.json` (edit it, rerun `finalize`, re-export the SVG). Style: `classic` (white, clean). archify's `.archify/` work folders and the `docs/diagrams/*.json` receipts are git-ignored.
- **`docs/000-links.md` is the curated link list, in three tiers.** When a new link proves useful, or one gets used a lot more or less, add it or move it there.
- `[archify explainer: on-demand]`: no explainer pages unless asked.

## Rules

- Never commit PDFs (`*.pdf` is ignored). The RHOAI agentic deck is confidential.
- Do not touch rhoai-gitops (Keycloak realm, DSC flags) unless asked.
- OGX is out of scope.
