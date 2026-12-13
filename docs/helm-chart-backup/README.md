# Helm chart backup

Untouched snapshots of the upstream charts this repo deploys. The Argo CD Applications always point to the upstream chart at a pinned version; these copies exist only in case upstream deletes or moves a chart. Do not edit them and do not deploy from here unless upstream is gone.

| Chart | Upstream | Version | Taken |
|---|---|---|---|
| [openshell-0.1.3](openshell-0.1.3/) | `oci://ghcr.io/nvidia/openshell/helm-chart` (digest `sha256:44ec11bb…855a434b`) | 0.1.3 | 2026-12-14 |
| [console-0.1.5](console-0.1.5/) | `oci://quay.io/ai-openshell/charts/console` (digest `sha256:846dcc5f…68eba63e`) | 0.1.5 | 2026-12-14 |
| [openshell-0.1.7](openshell-0.1.7/) | `oci://ghcr.io/nvidia/openshell/helm-chart` (digest `sha256:3e5998c7…1e18901`) | 0.1.7 | 2026-12-12 |

**RHOAI 3.6 GA uses gateway chart 0.1.3 and console (dashboard) chart 0.1.5**, with `registry.redhat.io/rhoai/odh-openshell-*-rhel9` images pinned by digest. `openshell-0.1.3/rhoai-3.6-installer-config.json` is the installer example from [opendatahub-io/openshell](https://github.com/opendatahub-io/openshell/blob/f4fc41facd47f7f4746a05c4f2809abfd279cad6/deploy/rhoai/config-examples/config.example-rhoai-3.6-postgresql-keycloak.json) (`deploy/rhoai`, commit `f4fc41f`) that holds those pins.

`openshell-0.1.7/values-odh.yaml` comes from [opendatahub-io/agent-ops](https://github.com/opendatahub-io/agent-ops/blob/v0.1.7/examples/openshift/values-odh.yaml) at tag `v0.1.7`: the OpenShift settings and the ODH images (`v0.1.7-rhaiv.0`) for that chart.

To add a new snapshot:

```bash
helm pull oci://ghcr.io/nvidia/openshell/helm-chart --version <X.Y.Z> --untar --untardir /tmp/openshell
mv /tmp/openshell/helm-chart docs/helm-chart-backup/openshell-<X.Y.Z>
```
