// Shared by tui.ts and the tests. Plain functions only.

// The TUI permission prompt ignores a request's message, so tui.ts shows the
// one server.ts writes.
export function notices(requests: ReadonlyArray<unknown>) {
  return requests.flatMap((request: any) =>
    request?.action === "subagent" && typeof request.message === "string" && request.message.trim()
      ? [{ id: String(request.id), lines: request.message.trim().split("\n") }]
      : [])
}
