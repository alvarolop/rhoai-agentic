{{- define "openshell.dashboardHost" -}}dashboard-{{ .Values.namespace }}.{{ required "clusterDomain is required" .Values.clusterDomain }}{{- end }}
{{- /* Token audience the gateway checks; the dashboard, CLI and automation clients add it with a mapper */ -}}
{{- define "openshell.audienceMapper" -}}
- name: openshell-api-audience
  protocol: openid-connect
  protocolMapper: oidc-audience-mapper
  config:
    included.client.audience: openshell-api-{{ .Values.namespace }}
    access.token.claim: "true"
    id.token.claim: "false"
{{- end }}
