public enum EmulatorLaunchPolicy {
    public static func runningEmulators(in processes: [ManagedProcess]) -> [ManagedProcess] {
        processes.filter { $0.kind == .androidEmulator }
    }

    public static func requiresConfirmation(running processes: [ManagedProcess]) -> Bool {
        !runningEmulators(in: processes).isEmpty
    }
}

public enum EmulatorIdentity {
    private static let avdFlag = "-avd"
    private static let avdPrefix = "@"

    public static func avdName(fromCommand command: String) -> String? {
        let tokens = command.split(separator: " ").map(String.init)
        if let flagIndex = tokens.firstIndex(of: avdFlag), tokens.indices.contains(flagIndex + 1) {
            return tokens[flagIndex + 1]
        }
        return tokens.first { $0.hasPrefix(avdPrefix) && $0.count > avdPrefix.count }.map { String($0.dropFirst(avdPrefix.count)) }
    }
}
