# Helm chart backup

Untouched snapshots of the upstream charts this repo deploys. The Argo CD Applications always point to the upstream chart at a pinned version; these copies exist only in case upstream deletes or moves a chart. Do not edit them and do not deploy from here unless upstream is gone.

| Chart | Upstream | Version | Taken |
|---|---|---|---|
| [openshell-0.1.7](openshell-0.1.7/) | `oci://ghcr.io/nvidia/openshell/helm-chart` (digest `sha256:3e5998c7…1e18901`) | 0.1.7 | 2026-12-12 |

`openshell-0.1.7/values-odh.yaml` comes from [opendatahub-io/agent-ops](https://github.com/opendatahub-io/agent-ops/blob/v0.1.7/examples/openshift/values-odh.yaml) at tag `v0.1.7`: the OpenShift settings and the ODH images (`v0.1.7-rhaiv.0`) for that chart.

To add a new snapshot:

```bash
helm pull oci://ghcr.io/nvidia/openshell/helm-chart --version <X.Y.Z> --untar --untardir /tmp/openshell
mv /tmp/openshell/helm-chart docs/helm-chart-backup/openshell-<X.Y.Z>
```
