{{- define "mcp-template.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "mcp-template.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "mcp-template.labels" -}}
app.kubernetes.io/name: {{ include "mcp-template.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- /* trimAll: the 63-character cut of a long version can end on ".", "_" (from "+") or a run like "--.", and a label value must end alphanumeric. */}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimAll "-._" }}
{{- end -}}

{{- define "mcp-template.selectorLabels" -}}
app.kubernetes.io/name: {{ include "mcp-template.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "mcp-template.serviceAccountName" -}}
{{- $sa := (default dict .Values.serviceAccount) -}}
{{- if $sa.create -}}
{{- default (include "mcp-template.fullname" .) $sa.name -}}
{{- else -}}
{{- default "default" $sa.name -}}
{{- end -}}
{{- end -}}

{{- define "mcp-template.image" -}}
{{- $tag := default .Chart.AppVersion .Values.image.tag -}}
{{- printf "%s:%s" .Values.image.repository $tag -}}
{{- end -}}

{{/*
The platform identity contract (global.identity), an empty dict when absent.
*/}}
{{- define "mcp-template.globalIdentity" -}}
{{- dig "identity" (dict) (.Values.global | default dict) | toJson }}
{{- end -}}

{{/*
The provider people sign in with: authorizationServer.upstream.type, else
global.identity.type, else dex.
*/}}
{{- define "mcp-template.oauthProvider" -}}
{{- $g := include "mcp-template.globalIdentity" . | fromJson -}}
{{- .Values.oauth.authorizationServer.upstream.type | default (dig "type" "" $g) | default "dex" }}
{{- end -}}

{{/*
The OAuth settings the Deployment renders, as JSON. Each comes from the
mcp-oauth values layout (oauth.resourceServer, oauth.authorizationServer),
else from global.identity:
  issuer          authorizationServer.issuer, https://<fullname>.<global.domain>
  provider        authorizationServer.upstream.type, global.identity.type, dex
  upstreamIssuer  authorizationServer.upstream.issuer, global.identity.issuerUrl (dex)
  clientID        authorizationServer.upstream.client.id, global.identity.clientId (dex)
  clientSecret    authorizationServer.upstream.client.secretKeyRef,
                  global.identity.existingSecret (key <provider>-client-secret)
  upstreamCA      authorizationServer.upstream.certificateAuthority.secretKeyRef,
                  global.identity.ca
  trustedIssuers  resourceServer.trustedIssuers, else one entry for the
                  provider people sign in with (openIDProvider), accepting its
                  ID tokens for clientID and global.identity.kubernetes.audiences
A CA is a mount: {volume, secret or configMap, key, dir}; caFile is dir/key.
*/}}
{{- define "mcp-template.oauth" -}}
{{- $o := .Values.oauth -}}
{{- $as := $o.authorizationServer -}}
{{- $up := $as.upstream -}}
{{- $rs := $o.resourceServer -}}
{{- $g := include "mcp-template.globalIdentity" . | fromJson -}}
{{- $domain := dig "domain" "" (.Values.global | default dict) -}}
{{- $derived := "" -}}
{{- if $domain }}{{ $derived = printf "https://%s.%s" (include "mcp-template.fullname" .) $domain }}{{ end -}}
{{- $r := dict "authorizationServer" $as.enabled "mounts" list -}}
{{- $_ := set $r "issuer" (required "oauth.authorizationServer.issuer is required when oauth.enabled (or set global.domain)" ($as.issuer | default $derived)) -}}
{{- $provider := include "mcp-template.oauthProvider" . -}}
{{- $_ = set $r "provider" $provider -}}
{{- $upstreamIssuer := "" -}}
{{- $clientID := $up.client.id -}}
{{- if eq $provider "dex" -}}
{{- $upstreamIssuer = $up.issuer | default (dig "issuerUrl" "" $g) -}}
{{- $clientID = $clientID | default (dig "clientId" "" $g) -}}
{{- else -}}
{{- $upstreamIssuer = "https://accounts.google.com" -}}
{{- end -}}
{{- $_ = set $r "upstreamIssuer" $upstreamIssuer -}}
{{- $_ = set $r "clientID" $clientID -}}
{{- if $up.client.secretKeyRef.name -}}
{{- $_ = set $r "clientSecret" (dict "name" $up.client.secretKeyRef.name "key" (required "oauth.authorizationServer.upstream.client.secretKeyRef.key is required with its name" $up.client.secretKeyRef.key)) -}}
{{- else if dig "existingSecret" "" $g -}}
{{- $_ = set $r "clientSecret" (dict "name" (dig "existingSecret" "" $g) "key" (printf "%s-client-secret" $provider)) -}}
{{- end -}}
{{- if eq $provider "dex" -}}
{{- $ca := dict -}}
{{- if $up.certificateAuthority.secretKeyRef.name -}}
{{- $ca = dict "secret" $up.certificateAuthority.secretKeyRef.name "key" ($up.certificateAuthority.secretKeyRef.key | default "ca.crt") -}}
{{- else if dig "ca" "secretName" "" $g -}}
{{- $ca = dict "secret" (dig "ca" "secretName" "" $g) "key" (dig "ca" "key" "" $g | default "ca.crt") -}}
{{- end -}}
{{- if $ca.secret -}}
{{- $_ = set $ca "volume" "idp-ca" -}}
{{- $_ = set $ca "dir" "/etc/mcp-server/idp-ca" -}}
{{- $_ = set $r "upstreamCA" $ca -}}
{{- $_ = set $r "mounts" (append $r.mounts $ca) -}}
{{- end -}}
{{- end -}}
{{- $issuers := list -}}
{{- range $i, $entry := $rs.trustedIssuers -}}
{{- $out := omit $entry "certificateAuthority" -}}
{{- with $entry.certificateAuthority -}}
{{- $ca := dict "volume" (printf "trusted-issuer-ca-%d" $i) "dir" (printf "/etc/mcp-server/trusted-issuer-ca/%d" $i) -}}
{{- if .secretKeyRef -}}
{{- $_ := set $ca "secret" (required (printf "oauth.resourceServer.trustedIssuers[%d].certificateAuthority.secretKeyRef.name is required" $i) .secretKeyRef.name) -}}
{{- $_ = set $ca "key" (.secretKeyRef.key | default "ca.crt") -}}
{{- else -}}
{{- $_ := set $ca "configMap" (required (printf "oauth.resourceServer.trustedIssuers[%d].certificateAuthority needs secretKeyRef or configMapKeyRef" $i) (dig "configMapKeyRef" "name" "" .)) -}}
{{- $_ = set $ca "key" (dig "configMapKeyRef" "key" "" . | default "ca.crt") -}}
{{- end -}}
{{- $_ := set $out "caFile" (printf "%s/%s" $ca.dir $ca.key) -}}
{{- $_ = set $r "mounts" (append $r.mounts $ca) -}}
{{- end -}}
{{- $issuers = append $issuers $out -}}
{{- end -}}
{{- if not $issuers -}}
{{- $audiences := list -}}
{{- range concat (list $clientID) (dig "kubernetes" "audiences" list $g) -}}
{{- if and . (not (has . $audiences)) }}{{ $audiences = append $audiences . }}{{ end -}}
{{- end -}}
{{- if and $audiences $upstreamIssuer -}}
{{- $entry := dict "issuer" $upstreamIssuer "audiences" $audiences "openIDProvider" true -}}
{{- if eq $provider "dex" -}}
{{- /* Dex serves its JWKS at <issuer>/keys and signs ID tokens without a typ header. mcp-oauth does not imply the issuer host for private JWKS addresses, so it is listed. */ -}}
{{- $_ := set $entry "jwksURI" (printf "%s/keys" (trimSuffix "/" $upstreamIssuer)) -}}
{{- $_ = set $entry "acceptedTypHeaders" (list "" "JWT") -}}
{{- $_ = set $entry "allowPrivateIPJWKSHosts" (list (urlParse $upstreamIssuer).hostname) -}}
{{- with $r.upstreamCA }}{{ $_ = set $entry "caFile" (printf "%s/%s" .dir .key) }}{{ end -}}
{{- else -}}
{{- $_ := set $entry "jwksURI" "https://www.googleapis.com/oauth2/v3/certs" -}}
{{- $_ = set $entry "acceptedTypHeaders" (list "JWT") -}}
{{- end -}}
{{- $issuers = list $entry -}}
{{- end -}}
{{- end -}}
{{- if $as.enabled -}}
{{- if not $r.clientSecret -}}
{{- fail "oauth.authorizationServer.upstream.client.secretKeyRef.name (or global.identity.existingSecret) is required with oauth.authorizationServer.enabled" -}}
{{- end -}}
{{- else -}}
{{- if not $issuers -}}
{{- fail "oauth.authorizationServer.enabled false accepts only trusted issuer tokens: set oauth.resourceServer.trustedIssuers, or the upstream issuer and client ID it is derived from" -}}
{{- end -}}
{{- if not $rs.authorizationServers -}}
{{- fail "oauth.authorizationServer.enabled false needs oauth.resourceServer.authorizationServers: MCP clients discover the authorization server from the protected resource metadata (RFC 9728), and this server then runs none" -}}
{{- end -}}
{{- end -}}
{{- $_ = set $r "trustedIssuers" $issuers -}}
{{- toJson $r -}}
{{- end -}}
