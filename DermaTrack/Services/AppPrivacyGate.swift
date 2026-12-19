import SwiftUI
import UIKit
import Combine

// One privacy state shared by both account roles.
@MainActor
final class AppPrivacyGate: ObservableObject {
    @Published private(set) var isInactive = true
    @Published private(set) var isLocked = false
    @Published private(set) var isAuthenticating = false
    @Published private(set) var errorMessage: String?

    private var accountID: UUID?
    private var lockEnabled = false
    private var generation = UUID()
    private let biometrics = BiometricAuthService()

    var isBlocked: Bool { isInactive || isLocked }

    func configure(accountID: UUID?, enabled: Bool) {
        guard self.accountID != accountID || lockEnabled != enabled else { return }
        self.accountID = accountID
        lockEnabled = enabled
        generation = UUID()
        errorMessage = nil
        isLocked = accountID != nil && enabled
    }

    func becameInactive() { isInactive = true }

    func enteredBackground() {
        isInactive = true
        generation = UUID()
        errorMessage = nil
        isLocked = accountID != nil && lockEnabled
    }

    func becameActive() { isInactive = false }

    func unlock() async {
        guard isLocked, !isInactive, !isAuthenticating,
              let expectedAccount = accountID else { return }
        let expectedGeneration = generation
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }
        do {
            let authenticated = try await biometrics.authenticate()
            guard generation == expectedGeneration,
                  accountID == expectedAccount, lockEnabled else { return }
            if authenticated {
                isLocked = false
            } else {
                errorMessage = "Nie udało się potwierdzić tożsamości."
            }
        } catch {
            guard generation == expectedGeneration else { return }
            errorMessage = "Nie udało się odblokować aplikacji. Spróbuj ponownie."
        }
    }
}

// A separate window covers even sheets and full-screen presentations.
// It does not replace the TabView or NavigationStack.
struct PrivacyWindowHost: UIViewRepresentable {
    @ObservedObject var gate: AppPrivacyGate

    func makeUIView(context: Context) -> PrivacyWindowAnchor {
        PrivacyWindowAnchor(gate: gate)
    }

    func updateUIView(_ uiView: PrivacyWindowAnchor, context: Context) {
        uiView.render()
    }

    static func dismantleUIView(_ uiView: PrivacyWindowAnchor, coordinator: ()) {
        uiView.detach()
    }
}

@MainActor
final class PrivacyWindowAnchor: UIView {
    private let gate: AppPrivacyGate
    private weak var originalWindow: UIWindow?
    private weak var attachedScene: UIWindowScene?
    private var shieldWindow: UIWindow?
    private var previousAccessibilityHidden: Bool?

    init(gate: AppPrivacyGate) {
        self.gate = gate
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let host = window, let scene = host.windowScene else {
            detach()
            return
        }
        guard attachedScene !== scene || originalWindow !== host else { return }
        detach()
        originalWindow = host
        attachedScene = scene

        let shield = UIWindow(windowScene: scene)
        shield.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        let controller = UIHostingController(rootView: PrivacyWindowScreen(gate: gate))
        controller.view.backgroundColor = .systemBackground
        controller.view.accessibilityViewIsModal = true
        shield.rootViewController = controller
        shield.backgroundColor = .systemBackground
        shield.isHidden = true
        shieldWindow = shield

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(willDeactivate(_:)),
                           name: UIScene.willDeactivateNotification, object: scene)
        center.addObserver(self, selector: #selector(didEnterBackground(_:)),
                           name: UIScene.didEnterBackgroundNotification, object: scene)
        center.addObserver(self, selector: #selector(didActivate(_:)),
                           name: UIScene.didActivateNotification, object: scene)
        // Avoid publishing model changes during a SwiftUI view update.
        Task { @MainActor [weak self, weak scene] in
            guard let self, let scene, self.attachedScene === scene else { return }
            if scene.activationState == .foregroundActive {
                self.gate.becameActive()
            } else if scene.activationState == .background {
                self.gate.enteredBackground()
            } else {
                self.gate.becameInactive()
            }
            self.render()
        }
        render()
    }

    @objc private func willDeactivate(_ notification: Notification) {
        gate.becameInactive()
        // Render synchronously before the system captures the app snapshot.
        render()
    }

    @objc private func didEnterBackground(_ notification: Notification) {
        gate.enteredBackground()
        render()
    }

    @objc private func didActivate(_ notification: Notification) {
        gate.becameActive()
        render()
    }

    func render() {
        guard let shield = shieldWindow, let host = originalWindow else { return }
        if gate.isBlocked {
            if previousAccessibilityHidden == nil {
                previousAccessibilityHidden = host.accessibilityElementsHidden
            }
            host.accessibilityElementsHidden = true
            // Do not make the shield the key window: preserve the app's responder state.
            shield.isHidden = false
        } else {
            shield.isHidden = true
            restoreAccessibility()
        }
    }

    private func restoreAccessibility() {
        if let previousAccessibilityHidden {
            originalWindow?.accessibilityElementsHidden = previousAccessibilityHidden
        }
        previousAccessibilityHidden = nil
    }

    func detach() {
        NotificationCenter.default.removeObserver(self)
        shieldWindow?.isHidden = true
        shieldWindow?.rootViewController = nil
        shieldWindow = nil
        restoreAccessibility()
        originalWindow = nil
        attachedScene = nil
    }
}

private struct PrivacyWindowScreen: View {
    @ObservedObject var gate: AppPrivacyGate

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 66))
                    .foregroundStyle(.teal)
                Text("DermaTrack").font(.largeTitle.bold())
                if gate.isInactive {
                    Text("Ochrona prywatności").foregroundStyle(.secondary)
                } else {
                    Text("Aplikacja jest zablokowana").font(.headline)
                    Text("Potwierdź tożsamość, aby odblokować dokumentację.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    if let message = gate.errorMessage {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                    Button {
                        Task { await gate.unlock() }
                    } label: {
                        HStack {
                            if gate.isAuthenticating { ProgressView() }
                            Text(gate.isAuthenticating ? "Uwierzytelnianie..." : "Odblokuj")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .disabled(gate.isAuthenticating)
                    Text("Face ID, Touch ID lub kod urządzenia.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(32)
            .frame(maxWidth: 430)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
