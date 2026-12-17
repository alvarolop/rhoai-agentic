{{- define "mcp.host" -}}mcp.{{ required "clusterDomain is required" .Values.clusterDomain }}{{- end }}
{{- define "mcp.issuer" -}}https://{{ .Values.keycloak.host | default (printf "keycloak-ingress-keycloak.%s" .Values.clusterDomain) }}/realms/{{ .Values.keycloak.realm }}{{- end }}
{{- /* Keycloak client = namespaced name of the MCPServerRegistration (x-mcp-servername); the kuadrant provider names it <MCPServer>-gateway-binding */ -}}
{{- define "mcp.serverClient" -}}{{ .Values.server.namespace }}/{{ .Values.server.name }}-gateway-binding{{- end }}
