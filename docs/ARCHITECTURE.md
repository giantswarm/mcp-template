# Architecture

Top-to-bottom on the request path.

```
client (Claude Desktop / mcp-inspector / Cursor / …)
   │  bearer token
   ▼
HTTP listener  cmd/{MCP-NAME}/serve.go
   │
   ▼
otelhttp wrapper  internal/server/transport.go
   │
   ▼
mux  internal/server/transport.go
 ├── Handler.RegisterOAuthRoutes     /oauth/* + /.well-known/oauth-*
 │                                   (mcp-oauth bundle: flow, discovery, RFC 8414/9728)
 ├── /mcp  (streamable-HTTP)         mcp-oauth ValidateToken → mcp-go transport
 └── /sse, /message  (SSE)           mcp-oauth ValidateToken → mcp-go transport
   │
   ▼
mcp-go server  cmd/{MCP-NAME}/serve.go
   │  WithHTTPContextFunc(PromoteOAuthCaller)
   ▼
tool handler  internal/tools/*.go
   │  CallerFromContext(ctx) → server.Caller
   ▼
domain client  internal/<domain>/client.go
```

`/healthz` and `/readyz` share the MCP listener, outside OAuth and the
origin check. Metrics are OpenTelemetry (mcp-toolkit `telemetry/metrics`):
with `OTEL_METRICS_EXPORTER=prometheus` the exporter serves `/metrics` on
its own listener (`OTEL_EXPORTER_PROMETHEUS_PORT`, `observability.metrics.port` in the chart, 9464),
including the tool durations `toolpolicy` records.

## Why this shape

- **Metrics on their own listener.** The MCP listener carries long-lived
  streaming responses, so it sets no `WriteTimeout`; the Prometheus
  exporter's listener is separate, and a route or the OAuth guard never
  covers it.
- **The shared library, not copies.** OAuth comes from mcp-oauth's
  `oauthconfig` (`SettingsFromEnv`, `Setup`); health, `httpx`, logging,
  tracing, metrics and the tool policy (timeout, result cap, tool
  durations) come from mcp-toolkit. `internal/server/` keeps only what is
  specific to this server, so a fix in the library reaches it with a
  version bump.
- **Stateless.** The streamable-HTTP endpoint keeps no transport session,
  so any replica answers any request and no session store is needed.
