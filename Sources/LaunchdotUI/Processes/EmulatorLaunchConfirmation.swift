import SwiftUI

private struct EmulatorLaunchConfirmation: ViewModifier {
    @Binding var isPresented: Bool
    let onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "An Android emulator is already running",
            isPresented: $isPresented,
            titleVisibility: .visible
        ) {
            Button("Start another emulator", action: onConfirm)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each Android emulator uses 2 to 4 GB of memory.")
        }
    }
}

extension View {
    public func emulatorLaunchConfirmation(isPresented: Binding<Bool>, onConfirm: @escaping () -> Void) -> some View {
        modifier(EmulatorLaunchConfirmation(isPresented: isPresented, onConfirm: onConfirm))
    }
}
