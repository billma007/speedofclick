import SwiftUI

/// Onboarding screen shown while Accessibility permission is not granted.
struct PermissionsView: View {
    @ObservedObject var permissionsManager: PermissionsManager
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 60))
                .foregroundColor(.accentColor)
            
            Text(L10n.text("permissions.title"))
                .font(.title)
                .bold()
            
            Text(L10n.text("permissions.description"))
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            Button(action: {
                permissionsManager.requestAccessibilityPermissions()
                // Open the exact system pane to reduce setup friction.
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }) {
                Text(L10n.text("permissions.open_settings"))
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .padding(.horizontal, 40)
            
            Divider()
            
            HStack {
                Text(L10n.text("permissions.waiting"))
                    .foregroundColor(.secondary)
                ProgressView()
                    .scaleEffect(0.5)
            }
            .padding(.top, 10)
        }
        .padding(40)
        .frame(width: 450, height: 350)
    }
}
