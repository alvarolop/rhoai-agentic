# rhoai-agents

Demos and GitOps configuration for the agentic features of RHOAI 3.6 (OpenShell, Kata, MCP Gateway, AI Gateway). Everything in the repo is written in English.

## Reference clones: `docs/repos/`

`docs/repos/` holds upstream repos cloned for reference. It is git-ignored and read-only.

- **Do not read, search or analyse `docs/repos/` by default.** Exclude it from repo-wide greps and globs. Open it only when a task needs a specific upstream file. The notes in `docs/NNN-*.md` already summarise each clone; start there.
- Never edit, commit or vendor anything from it. To reuse a piece, copy it into this repo and cite the upstream commit.
- Refresh a clone with `git -C docs/repos/<repo> pull`, then update the snapshot commit in its notes.

| Clone | Notes |
|---|---|
| [opendatahub-io/agent-ops](https://github.com/opendatahub-io/agent-ops) | [001](docs/001-openshell-on-openshift.md) |
| [red-hat-data-services/agentic-starter-kits](https://github.com/red-hat-data-services/agentic-starter-kits) | [002](docs/002-agentic-starter-kits.md) |
| [opendatahub-io/praxis-agentic-apis](https://github.com/opendatahub-io/praxis-agentic-apis) | [004](docs/004-praxis-agentic-apis.md) |

Upstream Helm chart snapshots are a different thing: they live in `docs/helm-chart-backup/` and **are** committed.

## Rules

- Never commit PDFs (`*.pdf` is ignored). The RHOAI agentic deck is confidential.
- Do not touch rhoai-gitops (Keycloak realm, DSC flags) unless asked.
- OGX is out of scope.
