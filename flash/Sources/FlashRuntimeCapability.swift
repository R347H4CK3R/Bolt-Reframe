// A status-only boundary until an independently verified local runtime is wired in.
// Workspace data is never passed across this boundary.
protocol FlashRuntimeCapability {
    var status: String { get }
}

struct FlashWorkspaceOnlyRuntime: FlashRuntimeCapability {
    let status = "Workspace only. AI inference and guest tools are not connected in this build."
}
