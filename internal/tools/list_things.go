package tools

import (
	"context"

	tooldescmcpgo "github.com/giantswarm/mcp-toolkit/tooldesc/mcpgo"
	"github.com/mark3labs/mcp-go/mcp"
	mcpsrv "github.com/mark3labs/mcp-go/server"
)

func registerListThings(s *mcpsrv.MCPServer, deps Deps) {
	tool := mcp.NewTool("things_list",
		tooldescmcpgo.Describe("List every thing the server knows about.", ""),
		readOnly(),
		mcp.WithOpenWorldHintAnnotation(false),
		mcp.WithOutputSchema[thingsResult](),
	)
	s.AddTool(tool, listThingsHandler(deps))
}

func listThingsHandler(deps Deps) mcpsrv.ToolHandlerFunc {
	return func(ctx context.Context, _ mcp.CallToolRequest) (*mcp.CallToolResult, error) {
		things, err := deps.Client.List(ctx)
		if err != nil {
			return mcp.NewToolResultError("list things: " + err.Error()), nil
		}
		return structuredResult(thingsResult{Things: things}), nil
	}
}
