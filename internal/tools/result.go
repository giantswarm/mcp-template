package tools

import (
	"encoding/json"

	"github.com/mark3labs/mcp-go/mcp"

	"github.com/giantswarm/mcp-template/internal/example"
)

// thingsResult is things_list's answer: structuredContent is an object, so
// the list sits under a field.
type thingsResult struct {
	Things []example.Thing `json:"things"`
}

// structuredResult answers with v as structuredContent, matching the tool's
// output schema, and the same JSON as text for clients that read only text.
func structuredResult(v any) *mcp.CallToolResult {
	body, err := json.Marshal(v)
	if err != nil {
		return mcp.NewToolResultError("marshal result: " + err.Error())
	}
	return mcp.NewToolResultStructured(v, string(body))
}
