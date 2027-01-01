# line-framing Specification

## Purpose

Find frame boundaries in binary input from daemon and MCP transports, including slices whose indices start above zero.

## Requirements

### Requirement: Bounded line feed search

Frame readers and validators SHALL find the first LF in the supplied Data slice and return its absolute index without scanning outside that slice.

#### Scenario: Bounded line feed search

- **WHEN** the underlying storage has LF before or after the visible slice or contains zero bytes
- **THEN** a match is reported only at the first in-slice LF and empty input returns nil.

<!-- @trace
source: idd-632-line-feed
updated: 2027-01-02
code:
  - Sources/SafariBrowser/MCP/MCPStdio.swift
  - Tests/SafariBrowserTests/LineFeedTests.swift
  - Tests/SafariBrowserTests/MCPRequestStdioTests.swift
  - Tests/SafariBrowserTests/MCPWorkerSupervisorTests.swift
  - Sources/SafariBrowser/Utilities/LineFeed.swift
  - Tests/SafariBrowserTests/MCPPersistentRunnerFailureTests.swift
  - Sources/SafariBrowser/MCP/MCPWorkerWire.swift
  - Sources/SafariBrowser/Daemon/DaemonServer.swift
  - Sources/SafariBrowser/Daemon/DaemonClient.swift
  - Sources/SafariBrowser/MCP/MCPPersistentRunner.swift
-->
