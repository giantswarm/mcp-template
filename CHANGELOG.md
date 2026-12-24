# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The chart runs as the image's own user, distroless `nonroot` (UID and GID 65532), instead of 65534.
- Bump `github.com/giantswarm/mcp-oauth` to `v1.25.0` and `github.com/giantswarm/mcp-toolkit/telemetry` to `v0.1.1`: a resource detector that fails at startup is reported through `otel.Handle` instead of failing telemetry setup.
- The OAuth resource server is built by mcp-oauth's `oauthconfig.SettingsFromEnv` and `oauthconfig.Setup`, so `OAUTH_TRUSTED_ISSUERS`, `OAUTH_RESOURCE`, `OAUTH_AUTHORIZATION_SERVERS` and the other `OAUTH_*` variables apply as mcp-oauth documents them.
- The streamable-HTTP endpoint is stateless: `initialize` hands out no `Mcp-Session-Id`, so any replica answers any request.
- Metrics come from mcp-toolkit's `telemetry/metrics`: with `OTEL_METRICS_EXPORTER=prometheus` (set by the chart) the exporter serves `/metrics` on `OTEL_EXPORTER_PROMETHEUS_PORT` (`observability.metrics.port`, 9464), now including `mcp_server_operation_duration_seconds` per tool. `/healthz` and `/readyz` moved to the MCP port, and `--metrics-addr` / `METRICS_ADDR` are removed.
- The example tools declare an output schema and return `structuredContent`; `things_list` answers `{"things": [...]}`, and `Thing` serializes as `id` and `name`. The server validates tool output against the schemas.
- The chart takes model-manager's values layout. OAuth follows mcp-oauth's layout, with empty values falling back to the platform's `global.identity` and `global.domain`: `oauth.provider` is `oauth.authorizationServer.upstream.type`, `oauth.issuerURL` is `oauth.authorizationServer.issuer`, `oauth.dex.issuerURL` is `oauth.authorizationServer.upstream.issuer`, the client ID is the value `oauth.authorizationServer.upstream.client.id` and the client secret `oauth.authorizationServer.upstream.client.secretKeyRef` (mounted as a file), `oauth.trustedAudiences` is an entry of `oauth.resourceServer.trustedIssuers`, `storage` is `oauth.authorizationServer.storage` (`kind` is `type`) and `oauth.encryptionKeySecretRef` is `oauth.authorizationServer.storage.encryptionKey.secretKeyRef`, required with Valkey. `replicas` is `replicaCount`, `otel` is `observability.otel`, `service.metricsPort` is `observability.metrics.{enabled,port}` and `serviceMonitor.labels` carries the `observability.giantswarm.io/tenant` label.
- Bump `github.com/giantswarm/mcp-toolkit` to `v0.17.0-rc.1` and add `github.com/giantswarm/mcp-toolkit/telemetry` `v0.1.0`. Tool calls go through `toolpolicy/mcpgo` with a 30 s deadline and a 128 KiB result limit, and now write an audit record per call to the server log. Logging and tracing come from the `telemetry` module.
- Bump `github.com/giantswarm/mcp-oauth` to `v1.16.0`.
- CIMD client registration is enabled by default. `OAUTH_ENABLE_CLIENT_ID_METADATA_DOCUMENTS=false` disables it; malformed values fail startup. DCR registration remains available under its existing access controls.
- Update github.com/giantswarm/mcp-toolkit to v0.22.0 (giantswarm/mcp-template#349)
- Update github.com/giantswarm/mcp-oauth to v1.44.0 (giantswarm/mcp-template#359)
- Update github.com/giantswarm/mcp-toolkit to v0.26.0 (giantswarm/mcp-template#360)

### Fixed

- A request whose `_meta` declares a protocol version the server does not know (`io.modelcontextprotocol/protocolVersion`) is answered with `UnsupportedProtocolVersionError` (`-32022`) and HTTP 400, as SEP-2575 requires, instead of a plain-text 400: `github.com/mark3labs/mcp-go` is bumped to `v1.8.0`, and the conformance baseline no longer expects `sep-2575-server-unsupported-version-error` to fail.
- `serve` logs an error returned by the MCP or observability server at shutdown instead of dropping it, so errcheck passes on golangci-lint v2.14 and v2.15.
- Every route on the MCP port refuses a request body larger than 1 MiB before it is read. CVE-2026-108859 affects mcp-go up to `v1.2.1`, and mcp-go bounds a POST body itself (4 MiB by default) since `v1.5.0`, so the scan no longer ignores the CVE. ([#187](https://github.com/giantswarm/mcp-template/issues/187))
- With tracing on, the span of a request no longer holds the values of credentials sent in the query string, such as the `code` and `state` of the sign-in callback: the routes are wrapped by mcp-toolkit's `tracing.HTTPHandler` (`github.com/giantswarm/mcp-toolkit/telemetry` `v0.3.1`), which writes `REDACTED` in their place.

### Removed

- The expired `.nancy-ignore` entries (mcp-go, pgx, goleveldb, tink-go): none of the ignored versions is in the build any more.
- Chart values `ingress` (use `httpRoute`), `oauth.audience`, `oauth.scopes`, `oauth.allowInsecureHTTP`, `oauth.allowLocalhostRedirectURIs`, `oauth.trustedRedirectSchemes`, `oauth.sessionIDHMACKeySecretRef` and `serviceMonitor.scrapeTimeout`. The `OAUTH_*` variables of the removed OAuth values can still be set with `extraEnv` or `extraEnvFromSecretRefs`.

### Added

- `UPGRADE.md` for the operator steps each release asks for; a pull request that needs one adds a `## Next` section.
- `MCP_ALLOWED_HOSTS` and `MCP_ALLOWED_ORIGINS` (chart values `mcp.allowedHosts` and `mcp.allowedOrigins`) accept the Host a proxy in the same pod forwards and the browser origins of a web application on another origin; the hosts also reach mcp-go's own DNS rebinding check.
- `httpRoute` renders a Gateway API HTTPRoute to the MCP port.
- The MCP endpoints refuse cross-origin browser requests (`httpx.ProtectOrigin`), the specification's DNS rebinding protection.
- The `MCP conformance` workflow runs mcp-toolkit's `conformance/run.sh` against the server, at the toolkit version in `go.mod`, with the expected failures in `.github/conformance/baseline.yml`.
- `TestToolConventions` holds the tools to the MCP tool name rules and the mcp-toolkit tool conventions.
- `networkPolicy.allowPublicHTTPS` permits public HTTPS egress with OAuth enabled and can be disabled for proxy-only or explicit allowlist deployments.

- The server advertises the Giant Swarm logo as its MCP icon (`serverInfo.icons`), so muster and the developer portal show it.
- The template repository has its own CircleCI pipeline: `.circleci/config.yml` builds, tests and nancy-scans the template's Go code (`go-build-mcp-template`), with nothing released. The generated repository's pipeline is `.circleci/config.derived.yml`, which `scripts/init.sh` fills in and moves over it, and the bootstrap gate checks that it names the generated repository. The `go-build` job of both pipelines runs in the `architect` context, which the orb needs to sign the binaries.
- `pkg/project` carries the build identifiers the generated Makefile and the architect `go-build` job stamp at link time (`version`, `gitSHA`, `buildTimestamp`); `main.go` injects `project.Version()` into the root command, so `version`, `--version`, the OTEL service version and the MCP server info report the release version instead of `dev`.
- `self-update` installs the latest GitHub release only after its cosign Sigstore bundle verifies for a CircleCI build of the repo (`github.com/giantswarm/selfupdate-cosign`); a release without a bundle or a download that does not match its signature is refused and the installed binary stays as it is. Needs the `cli` flavour in the repo's giantswarm/github team file (documented in the README); `scripts/init.sh` derives the GitHub slug from `--module`.
- Running the binary without a subcommand starts the server, same as `serve`; the root command carries a Long description and `SilenceUsage`, and `cmd/doc.go`, `cmd/root_test.go`, `cmd/version_test.go` and `cmd/selfupdate_test.go` cover the command surface.
- Chart unit tests (`helm/{MCP-NAME}/tests/deployment_test.yaml`, `make helm-test`), `.helmignore`, `.golangci.yml` goconst tuning, `.gitignore` entries for the CI scratch files that flip the VCS stamp to `+dirty` (`.ldflags`, `.platforms`, `bin-dist/`), `make test-vet`, and the `architecture.mdc` / `dev_workflow.mdc` cursor rules — the developer surface of mcp-kubernetes and mcp-timescale.
- The bootstrap gate builds the generated repo's binary, runs its tests and `version`, checks that a `dev` build refuses `self-update`, and runs the chart unit tests.
- Adopt `github.com/giantswarm/mcp-toolkit` v0.1.0 for cross-cutting plumbing. `cmd/serve.go` now imports `logging.New`, `tracing.Init`, `health.New`, `httpx.Run`, `responsecap.New`, and `timeout.New` instead of carrying inline copies. Per-tool middleware (`responsecap` with default 128 KiB cap, `timeout` with 30s default) is wired from day one so every MCP scaffolded from this template inherits both protections.


- The example tools are described with mcp-toolkit's `tooldesc.Describe` (summary line, then details), so a server generated from the template starts with the tool-description conventions ([giantswarm#38592](https://github.com/giantswarm/giantswarm/issues/38592)).
- The example tools declare all four annotations instead of reporting mcp-go's defaults: `things_list` and `things_get` are read-only, not destructive and idempotent (a `readOnly()` option); `things_create` is a write that is neither destructive nor idempotent; `openWorldHint` went from true to false on all three.
- `docs/tools.md` lists every tool as a model reads it (`make tools-doc`); `TestToolsDocIsCurrent` keeps it current, `TestToolDescriptionBudgets` holds the descriptions to `tooldesc.DefaultBudget` and `TestReadOnlyToolsAreNotDestructive` checks the read-only annotations.
- mcp-toolkit is bumped to v0.4.2.
- `Makefile.custom.mk` no longer overrides the generated `build`, `test`, `lint`, `fmt`, `vet` and `run` targets — the generated `build` is what stamps `pkg/project`; `make run` (stdio) is now `make run-stdio`.
- Bump `github.com/giantswarm/mcp-oauth` to v1.0.0.
- Bump `github.com/mark3labs/mcp-go` v0.49.0 → v0.52.0 to align with the rest of the Giant Swarm Go MCP fleet.
- `Config` no longer carries a `LogFormat` field. Format is auto-selected by `mcp-toolkit/logging` (JSON when `KUBERNETES_SERVICE_HOST` is set, text otherwise). The `LOG_FORMAT` env-var override is dropped — override at the call site in `cmd/serve.go` if a specific MCP needs a fixed format.
- Update github.com/giantswarm/mcp-oauth to v1.4.6 (giantswarm/mcp-template#150)
- Update github.com/giantswarm/mcp-oauth to v1.13.0, which accepts an ID token whose `aud` is in `TrustedAudiences` again.
- Update architect to v10.11.1 (giantswarm/mcp-template#155)
- Update architect to v10.12.1 (giantswarm/mcp-template#169)
- Update github.com/prometheus/client_golang to v1.25.0 (giantswarm/mcp-template#173)
- Update github.com/mark3labs/mcp-go to v1.2.1 (giantswarm/mcp-template#175)
- Update github.com/giantswarm/go-selfupdate to v1.6.3 (giantswarm/mcp-template#183)
- Update architect to v10.14.4 (giantswarm/mcp-template#208)
- Update architect to v10.14.10 (giantswarm/mcp-template#218)
- Update github.com/giantswarm/selfupdate-cosign to v0.3.13 (giantswarm/mcp-template#228)
- Update architect to v10.16.5 (giantswarm/mcp-template#244)
- Update github.com/giantswarm/mcp-toolkit to v0.4.12 (giantswarm/mcp-template#262)
- Update github.com/giantswarm/mcp-oauth to v1.10.2 (giantswarm/mcp-template#245)

### Removed

- `cmd.version`, `cmd.commit` and `cmd.date` — nothing stamped them, so every released binary printed `dev`.
- `internal/server/{health,logging,tracing}.go` — superseded by `mcp-toolkit/{health,logging,tracing}`.
- `Auth.IssuerHealthURL()` and the matching `oauth-issuer` readiness probe. The toolkit's `health` package follows the principle that `/readyz` should not probe shared downstreams: a transient Dex hiccup would otherwise flip every replica's `/readyz` simultaneously and the Service yanks its last endpoint. Token validation failures continue to surface to individual callers as 401/503.

### Fixed

- `self-update` replaces the binary, symbolic links resolved, with a single rename (`selfupdatecosign.Install`, selfupdate-cosign v0.3.0). go-selfupdate's own swap moved the binary aside before it moved the new one in, so a process started in between found none, and concurrent updates could lose it. Now a process started meanwhile runs the old binary or the new one, several updates may run at once, and the binary keeps its mode.
- The chart's `helm.sh/chart` label is valid for any chart version: the 63-character cut of a long version (a branch build, or the `<tag>+<digest>` helm-controller installs) could end in `.`, `_` or `--.`, and the API server refused every labelled object; `trimAll "-._"` now trims the whole run, and `helm/{MCP-NAME}/tests/chart_label_test.yaml` asserts it.
