#!/usr/bin/env swift
import Darwin
// Offline by default. --transport-test starts private hosts. --live opens a
// disposable Safari window and only touches the loopback fixture created here.
import Foundation
import Network

typealias Object = [String: Any]
enum Problem: Error { case unavailable, invalid, timeout, changed }
let flags = CommandLine.arguments.dropFirst()
let binary =
  ProcessInfo.processInfo.environment["SAFARI_BROWSER_BIN"] ?? FileManager.default
  .currentDirectoryPath + "/.build/debug/safari-browser"
let duration = 20.0
let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "")
let scratch = "/tmp/sb-" + nonce
let tracing = flags.contains("--trace")
let ns = "bench-" + String(nonce.prefix(10))
func now() -> Double { ProcessInfo.processInfo.systemUptime }

func process(_ args: [String], path: String = binary, daemon: Bool = false, trace: Bool = false)
  -> Process
{
  let p = Process()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("SAFARI_BROWSER_") }
  env["TMPDIR"] = scratch
  env["SAFARI_BROWSER_NAME"] = ns
  env["SAFARI_BROWSER_DAEMON"] = daemon ? "1" : "0"
  env["SAFARI_BROWSER_TRACE_TIMING"] = trace ? "1" : "0"
  p.environment = env
  p.standardInput = FileHandle.nullDevice
  p.standardError = FileHandle.nullDevice
  return p
}

struct Reply {
  let text: String
  let diagnostics: String
}

func invoke(_ args: [String], path: String = binary, daemon: Bool = false, trace: Bool = false)
  throws -> Reply
{
  let p = process(args, path: path, daemon: daemon, trace: trace)
  let out = Pipe()
  let err = Pipe()
  p.standardOutput = out
  p.standardError = err
  let done = DispatchSemaphore(value: 0)
  p.terminationHandler = { _ in done.signal() }
  try p.run()
  defer { if p.isRunning { p.terminate() } }
  let streams = [out.fileHandleForReading, err.fileHandleForReading]
  var data = [Data(), Data()]
  var fds = streams.map { pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0) }
  let deadline = now() + duration
  while fds.contains(where: { $0.fd >= 0 }) {
    guard now() < deadline else { throw Problem.timeout }
    let n = poll(&fds, 2, 100)
    if n < 0 && errno == EINTR { continue }
    guard n >= 0 else { throw Problem.unavailable }
    for i in fds.indices where fds[i].revents != 0 {
      let part = streams[i].availableData
      if part.isEmpty { fds[i].fd = -1 } else { data[i] += part }
      guard data[i].count < 8_388_608 else { throw Problem.invalid }
    }
  }
  guard done.wait(timeout: .now() + duration) == .success, p.terminationStatus == 0 else {
    throw Problem.unavailable
  }
  return Reply(
    text: String(decoding: data[0], as: UTF8.self),
    diagnostics: String(decoding: data[1], as: UTF8.self))
}

final class Client {
  let p = process(["mcp", "--worker-mode", "persistent"], trace: tracing)
  let input = Pipe(), output = Pipe()
  var serial = 0
  var pending = Data()
  func start() throws {
    p.standardInput = input
    p.standardOutput = output
    try p.run()
    _ = try request(
      "initialize",
      [
        "protocolVersion": "2025-11-25", "capabilities": Object(),
        "clientInfo": ["name": "roundtrips", "version": "1"],
      ])
    try send(["jsonrpc": "2.0", "method": "notifications/initialized"])
  }
  func stop() {
    try? input.fileHandleForWriting.close()
    for _ in 0..<100 where p.isRunning { usleep(10_000) }
    if p.isRunning { p.terminate() }
  }
  func send(_ value: Object) throws {
    try input.fileHandleForWriting.write(
      contentsOf: JSONSerialization.data(withJSONObject: value) + Data([10]))
  }
  func request(_ method: String, _ params: Object) throws -> Object {
    serial += 1
    try send(["jsonrpc": "2.0", "id": serial, "method": method, "params": params])
    let deadline = now() + duration
    while pending.firstIndex(of: 10) == nil {
      var fd = pollfd(
        fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
      guard now() < deadline, p.isRunning else { throw Problem.timeout }
      if poll(&fd, 1, 100) <= 0 { continue }
      let part = output.fileHandleForReading.availableData
      guard !part.isEmpty, pending.count + part.count <= 8_388_609 else { throw Problem.invalid }
      pending += part
    }
    let end = pending.firstIndex(of: 10)!
    let reply = try JSONSerialization.jsonObject(with: pending[..<end]) as? Object
    pending.removeSubrange(...end)
    guard reply?["id"] as? Int == serial, let result = reply?["result"] as? Object else {
      throw Problem.invalid
    }
    return result
  }
  func call(_ name: String, _ values: Object, options: Object) throws -> Reply {
    let result = try request(
      "tools/call",
      ["name": "safari." + name, "arguments": ["positionals": values, "options": options]])
    guard let fields = result["structuredContent"] as? Object,
      fields["capture_complete"] as? Bool == true,
      fields["exit_code"] as? Int == 0, let out = fields["stdout"] as? Object,
      let text = out["data"] as? String, let err = fields["stderr"] as? Object,
      let diagnostics = err["data"] as? String
    else { throw Problem.invalid }
    return Reply(text: text, diagnostics: diagnostics)
  }
}

struct Sample {
  let name: String
  let cli: [String]
  let tool: String
  let values: Object
  let expected: String
}
func fixtures() -> [Sample] {
  var result = [
    Sample(
      name: "click", cli: ["find", "role", "button", "click"], tool: "find",
      values: ["locator": "role", "value": "button", "action": "click"], expected: ""),
    Sample(
      name: "fill", cli: ["find", "placeholder", "bench", "fill", "ok"], tool: "find",
      values: ["locator": "placeholder", "value": "bench", "action": "fill", "action-text": "ok"],
      expected: ""),
    Sample(name: "snapshot", cli: ["snapshot"], tool: "snapshot", values: [:], expected: "@e1"),
  ]
  for kind in ["text", "html"] {
    for (id, size) in [("empty", 0), ("short", 20), ("large", 350000)] {
      result.append(
        Sample(
          name: kind + "-" + id, cli: ["get", kind, "#" + id], tool: "get." + kind,
          values: ["selector": "#" + id], expected: String(repeating: "x", count: size)))
    }
  }
  return result
}
let html = """
  <!doctype html><meta charset="utf-8"><title>roundtrip-\(nonce)</title>
  <button role="button" onclick="events.push('click')">test</button>
  <input placeholder="bench" oninput="events.push('input')" onchange="events.push('change')">
  <p id="empty"></p><p id="short"></p><p id="large"></p>
  <script>window.events=[];window.queries=0;
  document.getElementById('short').textContent='x'.repeat(20);
  document.getElementById('large').textContent='x'.repeat(350000);
  for(const key of ['querySelector','querySelectorAll']){
   const original=document[key].bind(document);document[key]=(...args)=>{queries++;return original(...args)}
  }
  </script>
  """
func serve() throws -> NWListener {
  let params = NWParameters.tcp
  params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
  let server = try NWListener(using: params)
  server.newConnectionHandler = { c in
    c.start(queue: .global())
    c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
      let ok =
        data.map { String(decoding: $0, as: UTF8.self).hasPrefix("GET /\(nonce)/ HTTP/") } ?? false
      let body = ok ? html : ""
      let response =
        "HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html\r\nConnection: close\r\nContent-Length: \(body.utf8.count)\r\n\r\n"
        + body
      c.send(content: Data(response.utf8), completion: .contentProcessed { _ in c.cancel() })
    }
  }
  server.start(queue: .global())
  for _ in 0..<200 where server.port == nil { usleep(10_000) }
  guard server.port != nil else { throw Problem.unavailable }
  return server
}

func native(_ body: String) throws -> String {
  try invoke(
    [
      "-e",
      "considering case\ntell application \"Safari\"\n" + body + "\nend tell\nend considering",
    ],
    path: "/usr/bin/osascript"
  ).text.trimmingCharacters(in: .whitespacesAndNewlines)
}

func live(_ client: Client, samples: Int) throws {
  let server = try serve()
  defer { server.cancel() }
  let url = "http://127.0.0.1:\(server.port!.rawValue)/\(nonce)/"
  func clear() -> Bool {
    (try? invoke(["dialog", "list"]).text.trimmingCharacters(in: .whitespacesAndNewlines))
      == "no blocking dialog found"
  }
  guard clear() else { throw Problem.unavailable }
  guard
    let id = Int(
      try native("make new document with properties {URL:\"\(url)\"}\nreturn id of front window")),
    id > 0
  else { throw Problem.changed }
  let check = """
    set w to window id \(id)
    if (count tabs of w) is not 1 then return "changed"
    if (URL of tab 1 of w) is not "\(url)" then return "changed"
    if (name of tab 1 of w) is not "roundtrip-\(nonce)" then return "changed"
    """
  func owned() -> Bool { (try? native(check + "\nreturn \"ok\"")) == "ok" }
  defer {
    if !clear() || (try? native(check + "\nclose w\nreturn \"closed\"")) != "closed" {
      print("Fixture retained: ownership or dialog state changed.")
    }
  }
  for _ in 0..<40 {
    if owned() { break }
    usleep(50_000)
  }
  guard owned() else { throw Problem.changed }
  let modes = ["cli", "daemon", "mcp"]
  let target = ["--url-exact", url]
  func js(_ code: String) throws -> String {
    try invoke(["js", code] + target).text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  let all = fixtures()
  for item in all {
    var results = [[Double](), [Double](), [Double]()]
    var counts = [[Int](), [Int](), [Int]()]
    var spans = [[String: Int](), [String: Int](), [String: Int]()]
    var first = [Double?](repeating: nil, count: 3)
    for i in 0...samples {
      for offset in 0..<3 {
        let k = (i + offset) % 3
        guard owned(), clear() else { throw Problem.changed }
        guard try js("(window.events=[],window.queries=0,'reset')") == "reset" else {
          throw Problem.changed
        }
        let started = now()
        let reply: Reply
        do {
          reply =
            try k == 2
            ? client.call(item.tool, item.values, options: ["url-exact": url])
            : invoke(item.cli + target, daemon: k == 1, trace: tracing)
        } catch {
          // Never repeat a failed action on an unknown page.
          if k == 2 || item.tool == "find" { throw error }
          continue
        }
        let elapsed = (now() - started) * 1000
        guard owned() else { throw Problem.changed }
        let actual = reply.text.hasSuffix("\n") ? String(reply.text.dropLast()) : reply.text
        let ok =
          item.tool == "snapshot"
          ? actual.contains("@e1") && actual.contains("@e2") : actual == item.expected
        let evidence = try js("window.queries+'|'+window.events.join(',')")
        let expected = item.name == "click" ? "click" : item.name == "fill" ? "input,change" : ""
        let parts = evidence.split(separator: "|", omittingEmptySubsequences: false)
        guard ok, parts.count == 2, parts[1] == expected, let q = Int(parts[0]), q > 0 else {
          throw Problem.invalid
        }
        if i == 0 {
          first[k] = elapsed
          continue
        }
        results[k].append(elapsed)
        counts[k].append(q)
        for line in reply.diagnostics.split(separator: "\n")
        where line.hasPrefix("[safari-browser timing] ") {
          let bytes = Data(line.dropFirst("[safari-browser timing] ".count).utf8)
          if let obj = try? JSONSerialization.jsonObject(with: bytes) as? Object,
            let trace = obj["spans"] as? [Object]
          {
            for s in trace {
              if let phase = s["phase"] as? String,
                [
                  "process.spawn", "target.resolve", "target.native", "applescript.direct",
                  "applescript.daemon", "applescript.inprocess",
                ].contains(phase)
              {
                spans[k][phase, default: 0] += 1
              }
            }
          }
        }
      }
    }
    for k in 0..<3 {
      let a = results[k].sorted()
      var row: Object = [
        "operation": item.name, "mode": modes[k], "samples": samples, "failures": samples - a.count,
        "selectorCalls": counts[k], "spanCounts": spans[k], "traced": tracing,
      ]
      if let value = first[k] { row["firstMs"] = value }
      if !a.isEmpty {
        row["medianMs"] = a[(a.count - 1) / 2]
        row["p95Ms"] = a[Int(ceil(Double(a.count) * 0.95)) - 1]
      }
      print(
        String(
          decoding: try JSONSerialization.data(withJSONObject: row, options: .sortedKeys),
          as: UTF8.self))
    }
  }
}

func main() throws {
  guard flags.allSatisfy({ ["--trace", "--live", "--transport-test"].contains($0) }) else {
    throw Problem.invalid
  }
  if !flags.contains("--live") && !flags.contains("--transport-test") {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["swift", "test", "--filter", "PageRoundTripTests"]
    try p.run()
    p.waitUntilExit()
    exit(p.terminationStatus)
  }
  try FileManager.default.createDirectory(
    atPath: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
  defer { try? FileManager.default.removeItem(atPath: scratch) }
  let client = Client()
  defer { client.stop() }
  let start = now()
  try client.start()
  print("MCP startup ms", (now() - start) * 1000)
  let began = now()
  _ = try invoke(["daemon", "start", "--name", ns])
  defer { _ = try? invoke(["daemon", "stop", "--name", ns]) }
  print("Daemon startup ms", (now() - began) * 1000)
  if flags.contains("--transport-test") {
    _ = try client.call("wait", ["milliseconds": "0"], options: [:])
    _ = try invoke(["wait", "0"])
    _ = try invoke(["daemon", "status", "--name", ns])
    return
  }
  try live(client, samples: 7)
}
do { try main() } catch {
  print("Benchmark failed. No raw output is reported.")
  exit(1)
}
