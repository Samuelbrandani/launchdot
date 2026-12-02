@MainActor
public final class InterestRefCount<Key: Hashable> {
    private var counts: [Key: Int] = [:]

    public init() {}

    public func count(for key: Key) -> Int {
        counts[key] ?? 0
    }

    public func acquire(_ key: Key) -> Bool {
        let next = count(for: key) + 1
        counts[key] = next
        return next == 1
    }

    public func release(_ key: Key) -> Bool {
        let current = count(for: key)
        guard current > 0 else { return false }
        if current == 1 {
            counts[key] = nil
            return true
        }
        counts[key] = current - 1
        return false
    }
}
