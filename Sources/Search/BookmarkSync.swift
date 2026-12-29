import CryptoKit
import Foundation

/// Two bookmark trees made into one: a backup brought back beside what is
/// here (Settings › General › Restore Bookmarks…). Upstream's file of the
/// same name also carries the iCloud side, which this fork doesn't have.
enum BookmarkSync {
    private struct Entry: Equatable {
        var node: Bookmark
        var parent: UUID?
    }

    /// Keep a folder's placement separate from edits to its contents.
    private struct Tree {
        var entries: [UUID: Entry] = [:]
        var children: [UUID?: [UUID]] = [:]
        var order: [UUID] = []

        init(_ roots: [Bookmark]) { visit(roots, in: nil) }

        private mutating func visit(_ nodes: [Bookmark], in parent: UUID?) {
            for var node in nodes {
                let kids = node.children
                // The same folder twice is one, with what both hold.
                guard entries[node.id] == nil else {
                    if let kids, entries[node.id]?.node.url == nil { visit(kids, in: node.id) }
                    continue
                }
                node.children = nil
                entries[node.id] = Entry(node: node, parent: parent)
                children[parent, default: []].append(node.id)
                order.append(node.id)
                if let kids { visit(kids, in: node.id) }
            }
        }
    }

    /// Two different bookmarks here under one id: the second gets one of its
    /// own, worked out from what it is, so two devices with the same list
    /// give it the same one. The same bookmark twice is left to `Tree`. For
    /// this device's list only: in the records, a bookmark can be in two
    /// parts for a moment, as it was and as it is.
    static func distinct(_ roots: [Bookmark]) -> [Bookmark] {
        var seen: [UUID: String?] = [:]
        func walk(_ nodes: [Bookmark]) -> [Bookmark] {
            nodes.map { node in
                var node = node
                var salt = 0
                while let had = seen[node.id], had != node.url {
                    let hash = SHA256.hash(data: Data("\(node.id.uuidString) \(node.url ?? "folder") \(salt)".utf8))
                    node.id = hash.withUnsafeBytes { NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress!) as UUID }
                    salt += 1
                }
                if seen[node.id] == nil { seen[node.id] = .some(node.url) }
                if let kids = node.children { node.children = walk(kids) }
                return node
            }
        }
        return walk(roots)
    }

    /// First contact and recovery have no evidence of deletions. Match
    /// imported sites by address on first contact only.
    static func join(_ cloud: [Bookmark], _ mine: [Bookmark], importing: Bool = false) -> [Bookmark] {
        let known = Tree(cloud)
        let urls = Set(known.entries.values.compactMap { $0.node.url })
        func filter(_ nodes: [Bookmark]) -> [Bookmark] {
            nodes.compactMap { node in
                if let url = node.url {
                    return known.entries[node.id] == nil && urls.contains(url) ? nil : node
                }
                var folder = node
                let children = filter(node.children ?? [])
                if children.isEmpty, node.children?.isEmpty == false, known.entries[node.id] == nil { return nil }
                folder.children = children
                return folder
            }
        }
        return merge(base: [], local: importing ? filter(mine) : mine, remote: cloud, preferLocal: false)
    }

    /// Whether `tree` is far likelier a list that didn't read, or an old
    /// one, than bookmarks deleted one after another since `base`: nothing
    /// of `base` is left in it (when it held more than one thing: the only
    /// bookmark deleted is a deletion), or at least three sites and half of them
    /// are gone. Counted in sites, so a folder gone with all it held
    /// counts for what it held. Fewer gone are deletions, whatever was
    /// added beside them: another Mac in use for a day does both.
    static func wiped(_ base: [Bookmark], in tree: [Bookmark]) -> Bool {
        wiped(Tree(base), in: Tree(tree))
    }

    private static func wiped(_ before: Tree, in now: Tree) -> Bool {
        if (before.children[nil] ?? []).count > 1, before.order.allSatisfy({ now.entries[$0] == nil }) { return true }
        let sites = before.order.filter { before.entries[$0]?.node.url != nil }
        let gone = sites.filter { now.entries[$0] == nil }.count
        return gone >= 3 && gone * 2 >= sites.count
    }

    /// `complete`: `remote` is the whole of the other side's tree, so what
    /// isn't in it was deleted there.
    static func merge(base: [Bookmark], local: [Bookmark], remote: [Bookmark], preferLocal: Bool, complete: Bool = true) -> [Bookmark] {
        if local == remote { return local }
        let local = distinct(local)
        let before = Tree(base), here = Tree(local), there = Tree(remote)
        // Older phones can send a new site as the entire tree. Do not
        // interpret a replacement like that as a series of removals.
        let suspicious = !complete || wiped(before, in: there)
        let (first, second) = preferLocal ? (here, there) : (there, here)
        var chosen: [UUID: Entry] = [:]
        for id in first.order + second.order where chosen[id] == nil {
            let old = before.entries[id]
            switch (first.entries[id], second.entries[id]) {
            case (var a?, let b?):
                if let old {
                    if a.parent == old.parent { a.parent = b.parent }
                    if a.node.title == old.node.title { a.node.title = b.node.title }
                    if a.node.url == old.node.url { a.node.url = b.node.url }
                }
                chosen[id] = a
            case (let one?, nil), (nil, let one?):
                // An unchanged agreed item missing on one side was deleted.
                // Keep additions, edits and moves concurrent with a deletion.
                if old != one || (suspicious && there.entries[id] == nil) { chosen[id] = one }
            default: break
            }
        }

        var placed = Set<UUID>()
        func build(_ id: UUID) -> Bookmark? {
            guard var node = chosen[id]?.node, placed.insert(id).inserted else { return nil }
            if node.url == nil { node.children = children(id) }
            return node
        }
        func children(_ parent: UUID?) -> [Bookmark] {
            let a = first.children[parent] ?? [], b = second.children[parent] ?? []
            let order = a == (before.children[parent] ?? []) ? b + a : a + b
            return order.compactMap { id in
                guard chosen[id]?.parent == parent else { return nil }
                return build(id)
            }
        }
        var roots = children(nil)
        // A newly added child of a deleted folder, or conflicting moves
        // that form a cycle, must still be reachable.
        for id in first.order + second.order where !placed.contains(id) {
            if let node = build(id) { roots.append(node) }
        }
        return roots
    }

    /// How many sites of `current` are not in `next`; a folder of its own
    /// that goes counts too. An edit or a move loses nothing.
    static func lost(_ current: [Bookmark], _ next: [Bookmark]) -> Int {
        let kept = Tree(next).entries
        return Tree(current).order.filter { kept[$0] == nil }.count
    }
}
