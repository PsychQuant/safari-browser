## REMOVED Requirements

### Requirement: MCP request processing

**Reason**: Its scenarios are the text of the issues. They describe the code as it was before the change and list what was to be measured, not what the server does.

**Migration**: None. The server answers every request as it did before #691, #692, #693 and #707, so a client notices nothing and no new requirement is needed. What a client can rely on is in mcp-cli-facade, "Stdio protocol" and "Isolated command worker".
