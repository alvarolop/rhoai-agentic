# Sourced by new-agent.sh, connect.sh and the test: logs the openshell CLI in to the gateway of namespace $NS as the service account
# openshell-automation (client credentials, no browser), registering the gateway first if this user has not yet.
# Sets DOMAIN, CA_DIR, OPENSHELL_GATEWAY and OPENSHELL_OIDC_CLIENT_SECRET.

command -v openshell &> /dev/null || { echo "❌ No openshell CLI 0.1.3: https://github.com/NVIDIA/OpenShell/releases/tag/v0.1.3" >&2; exit 1; }

DOMAIN=$(oc get ingresses.config.openshift.io cluster -o jsonpath='{.spec.domain}')
export OPENSHELL_GATEWAY=$NS
export OPENSHELL_OIDC_CLIENT_SECRET=$(oc get secret openshell-realm -n keycloak -o jsonpath='{.data.automation-client-secret}' | base64 -d)

if ! openshell gateway list 2>/dev/null | grep -qw "$NS"; then
    openshell gateway add --name $NS \
        --oidc-issuer https://keycloak-ingress-keycloak.$DOMAIN/realms/openshell \
        --oidc-client-id openshell-automation --oidc-audience openshell-api-$NS \
        https://gateway-$NS.$DOMAIN:443 > /dev/null
fi
# The gateway Route passes TLS through to a certificate signed by the chart's own CA
CA_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/openshell/gateways/$NS/mtls
mkdir -p "$CA_DIR" && oc get secret openshell-client-tls -n $NS -o jsonpath='{.data.ca\.crt}' | base64 -d > "$CA_DIR/ca.crt"
# Client credentials get no refresh token: log in again on every run
openshell gateway login $NS > /dev/null || exit 1
