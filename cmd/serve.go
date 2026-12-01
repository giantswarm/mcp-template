package cmd

import (
	"context"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	brandmcpgo "github.com/giantswarm/mcp-toolkit/brand/mcpgo"
	"github.com/giantswarm/mcp-toolkit/health"
	"github.com/giantswarm/mcp-toolkit/httpx"
	"github.com/giantswarm/mcp-toolkit/telemetry/logging"
	"github.com/giantswarm/mcp-toolkit/telemetry/metrics"
	"github.com/giantswarm/mcp-toolkit/telemetry/tracing"
	"github.com/giantswarm/mcp-toolkit/toolpolicy"
	policymcpgo "github.com/giantswarm/mcp-toolkit/toolpolicy/mcpgo"
	mcpsrv "github.com/mark3labs/mcp-go/server"
	"github.com/spf13/cobra"

	"github.com/giantswarm/mcp-template/internal/example"
	"github.com/giantswarm/mcp-template/internal/server"
	"github.com/giantswarm/mcp-template/internal/tools"
)

var (
	flagTransport string
	flagMCPAddr   string
	flagDebug     bool
)

var serveCmd = &cobra.Command{
	Use:   "serve",
	Short: "Run the MCP server",
	RunE:  runServe,
}

func init() {
	serveCmd.Flags().StringVar(&flagTransport, "transport", server.EnvOr("MCP_TRANSPORT", server.TransportStreamableHTTP),
		server.TransportStdio+" | "+server.TransportSSE+" | "+server.TransportStreamableHTTP)
	serveCmd.Flags().StringVar(&flagMCPAddr, "mcp-addr", server.EnvOr("MCP_ADDR", ":8080"),
		"listen address for the MCP HTTP transport, /healthz and /readyz")
	serveCmd.Flags().BoolVar(&flagDebug, "debug", false, "enable debug logging (overrides DEBUG env)")
}

func runServe(_ *cobra.Command, _ []string) error {
	if err := validateTransport(flagTransport); err != nil {
		return err
	}

	shutdownCtx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()

	cfg, err := server.LoadConfig()
	if err != nil {
		return fmt.Errorf("config: %w", err)
	}

	level := slog.LevelInfo
	if cfg.Debug || flagDebug {
		level = slog.LevelDebug
	}
	logger, shutdownLogging, err := logging.Init(shutdownCtx, logging.WithLevel(level))
	if err != nil {
		logger = slog.Default()
		logger.Warn("logging init failed; using default logger", "error", err)
	} else {
		defer func() {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = shutdownLogging(ctx)
		}()
	}

	shutdownTracing, err := tracing.Init(shutdownCtx, tracing.WithServiceName(serviceName), tracing.WithServiceVersion(rootCmd.Version))
	if err != nil {
		logger.Warn("otel init failed; continuing without tracing", "error", err)
	} else {
		defer func() {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			_ = shutdownTracing(ctx)
		}()
	}

	// OTEL_METRICS_EXPORTER=prometheus serves /metrics on
	// OTEL_EXPORTER_PROMETHEUS_PORT, including toolpolicy's tool durations;
	// unset, nothing is exported.
	shutdownMetrics, err := metrics.Init(shutdownCtx, metrics.WithServiceName(serviceName), metrics.WithServiceVersion(rootCmd.Version))
	if err != nil {
		return fmt.Errorf("metrics: %w", err)
	}
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = shutdownMetrics(ctx)
	}()

	// The tools declare openWorldHint false; set it true when this client
	// reaches beyond the server and its cluster.
	exClient := example.NewFakeClient()

	mcp := mcpsrv.NewMCPServer(
		serviceName, rootCmd.Version,
		mcpsrv.WithToolCapabilities(false),
		mcpsrv.WithRecovery(),
		mcpsrv.WithOutputSchemaValidation(),
		policymcpgo.New(toolpolicy.Options{
			Timeout:        30 * time.Second,
			MaxResultBytes: 128 << 10,
			Logger:         logger,
		}),
		brandmcpgo.WithGiantSwarmIcon(),
	)
	tools.Register(mcp, tools.Deps{Client: exClient, Log: logger})

	if flagTransport == server.TransportStdio {
		logger.Info("MCP serving on stdio", "transport", server.TransportStdio)
		logger.Warn("stdio transport bypasses OAuth — tool calls hit authz errors unless the session installs a caller identity")
		return mcpsrv.ServeStdio(mcp)
	}

	var auth *server.Auth
	if cfg.OAuthEnabled {
		auth, err = server.NewAuth(shutdownCtx, logger)
		if err != nil {
			return fmt.Errorf("oauth: %w", err)
		}
		defer func() { _ = auth.Shutdown(context.Background()) }()
	} else {
		logger.Warn("OAuth is DISABLED — set OAUTH_ENABLED=true plus OAUTH_ISSUER, OAUTH_PROVIDER, and the provider-specific OAUTH_* vars for production")
	}

	// The probes sit beside the MCP endpoint, outside OAuth and the
	// origin check.
	hc := health.New()
	mux := http.NewServeMux()
	hc.Mount(mux)
	mcpMux, err := server.BuildMCPMux(flagTransport, mcp, auth, httpx.OriginPolicyFromEnv())
	if err != nil {
		return fmt.Errorf("%s / %s: %w", httpx.EnvAllowedHosts, httpx.EnvAllowedOrigins, err)
	}
	mux.Handle("/", mcpMux)

	mcpServer := &http.Server{
		Addr:              flagMCPAddr,
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	mcpCtx, mcpCancel := context.WithCancel(context.Background())
	defer mcpCancel()

	mcpDone := runHTTP(mcpCtx, mcpServer, 10*time.Second, "MCP", logger, cancel)

	hc.SetReady(true)

	<-shutdownCtx.Done()
	logger.Info("shutdown requested")
	hc.SetReady(false)

	mcpCancel()
	if err := <-mcpDone; err != nil {
		logger.Error("MCP shutdown failed", "error", err)
	}
	return nil
}

func validateTransport(t string) error {
	switch t {
	case server.TransportStdio, server.TransportSSE, server.TransportStreamableHTTP:
		return nil
	default:
		return fmt.Errorf("transport %q is not supported (want one of: %s, %s, %s)",
			t, server.TransportStdio, server.TransportSSE, server.TransportStreamableHTTP)
	}
}

// runHTTP launches srv via httpx.Run in a goroutine. A bind failure or
// unexpected server error triggers abort so the parent shutdownCtx cancels
// and the rest of the lifecycle drains. The returned channel emits the
// final error (nil on graceful shutdown) once the server has stopped.
func runHTTP(ctx context.Context, srv *http.Server, drain time.Duration, label string, log *slog.Logger, abort context.CancelFunc) <-chan error {
	done := make(chan error, 1)
	go func() {
		log.Info(label+" listening", "addr", srv.Addr)
		err := httpx.Run(ctx, srv, drain)
		if err != nil {
			log.Error(label+" server failed", "error", err)
			abort()
		}
		done <- err
	}()
	return done
}
