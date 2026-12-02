public enum ProcessPreferences {
    public static let defaultMemoryWarningFraction = 0.5

    public static let memoryWarningFraction = PreferenceKey<Double>(
        name: "processes.memoryWarningFraction",
        defaultValue: defaultMemoryWarningFraction
    )
}
