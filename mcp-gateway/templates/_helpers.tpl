{{- define "mcp.host" -}}mcp.{{ required "clusterDomain is required" .Values.clusterDomain }}{{- end }}
{{- define "mcp.issuer" -}}https://{{ .Values.keycloak.host | default (printf "keycloak-ingress-keycloak.%s" .Values.clusterDomain) }}/realms/{{ .Values.keycloak.realm }}{{- end }}
{{- /* Keycloak client = namespaced name of the MCPServerRegistration, which the kuadrant provider names after the MCPServer */ -}}
{{- define "mcp.serverClient" -}}{{ .Values.server.namespace }}/{{ .Values.server.name }}{{- end }}
