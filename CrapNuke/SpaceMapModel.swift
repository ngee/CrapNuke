import Foundation
import Observation

@MainActor
@Observable
final class SpaceMapModel {
    enum Phase { case idle, busy, results }

    private(set) var phase = Phase.idle
    /// Stops the running scan.
    private(set) var cancel: () -> Void = {}
    private(set) var root: SpaceNode?
    private(set) var blocked = 0
    private(set) var message: String?
    /// Share of the scan finished; nil when no scan is running.
    private(set) var progress: Double?
    /// Off until the user switches it on.
    var includeCloud = false
    /// Names of the folders opened so far, as item IDs.
    private(set) var trail: [String] = []

    var current: SpaceNode? {
        trail.reduce(root) { node, id in node?.children.first { $0.id == id } }
    }

    func scan() async {
        phase = .busy
        message = nil
        progress = 0
        let (updates, sender) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        let cloud = includeCloud
        let work = Task.detached {
            var engine = SpaceEngine()
            engine.includeCloud = cloud
            engine.progress = { sender.yield($0) }
            let result = engine.scan()
            sender.finish()
            return result
        }
        cancel = { work.cancel() }
        for await value in updates {
            progress = max(progress ?? 0, min(value, 1))
        }
        let result = await work.value
        progress = nil
        if work.isCancelled {
            phase = .idle
            return
        }
        root = result.root
        blocked = result.blocked
        trail = []
        phase = .results
    }

    /// Back to the start page, where the scan settings are.
    func startOver() {
        message = nil
        phase = .idle
    }

    func open(_ node: SpaceNode) {
        guard node.isFolder else { return }
        message = nil
        trail.append(node.id)
    }

    func back() {
        message = nil
        _ = trail.popLast()
    }

    /// Call only from the confirmation dialog.
    func trash(_ node: SpaceNode) async {
        guard phase == .results else { return }
        phase = .busy
        let moved = await Task.detached { (try? SpaceEngine().trash(node)) != nil }.value
        if moved {
            _ = root?.remove(node.id)
            message = "Moved \(node.name) to the Trash."
        } else {
            message = "Could not move \(node.name)."
        }
        phase = .results
    }
}
