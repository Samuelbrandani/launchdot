enum DeviceSorting {
    static func sorted(_ devices: [Device]) -> [Device] {
        devices.sorted { lhs, rhs in
            let left = lhs.name.lowercased()
            let right = rhs.name.lowercased()
            return left == right ? lhs.id < rhs.id : left < right
        }
    }

    static func merged(_ lists: [[Device]]) -> [Device] {
        var seen = Set<String>()
        return sorted(lists.flatMap { $0 }).filter { seen.insert($0.id).inserted }
    }
}
