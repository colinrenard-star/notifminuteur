import SwiftUI
import UserNotifications
import ServiceManagement
import AppKit

// MARK: - Outils

func clock(_ t: TimeInterval) -> String {
    let s = Int(ceil(max(0, t)))
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%02d:%02d", s / 60, s % 60)
}

// MARK: - Minuteur

final class TimerModel: ObservableObject {
    static let shared = TimerModel()

    @Published var total: TimeInterval = 0
    @Published var remaining: TimeInterval = 0
    @Published var running = false

    private var endDate: Date?
    private var ticker: Timer?
    private let endID = "minuteur-fin"

    var progress: Double { total > 0 ? max(0, min(1, remaining / total)) : 0 }

    func start(minutes: Int) {
        cancel()
        total = Double(minutes) * 60
        remaining = total
        endDate = Date().addingTimeInterval(total)
        running = true

        // Notification de fin programmée : elle sonne même si l'appli est fermée
        let c = UNMutableNotificationContent()
        c.title = "⏰ Minuteur terminé"
        c.body = "Tes \(minutes) minutes sont écoulées."
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: total, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: endID, content: c, trigger: trigger))

        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.tick() }
        }
    }

    func cancel() {
        ticker?.invalidate(); ticker = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [endID])
        running = false; remaining = 0; endDate = nil
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 {
            ticker?.invalidate(); ticker = nil
            running = false; self.endDate = nil
        }
    }
}

// MARK: - Rappel au réveil

enum Reminder {
    static var last = Date.distantPast

    static func send(force: Bool) {
        let enabled = UserDefaults.standard.object(forKey: "remindOnWake") as? Bool ?? true
        guard force || enabled else { return }
        guard force || Date().timeIntervalSince(last) > 20 else { return }   // anti-doublon
        guard force || !TimerModel.shared.running else { return }            // déjà un minuteur en cours
        last = Date()

        let c = UNMutableNotificationContent()
        c.title = "⏱ Pense au minuteur !"
        c.body = "Choisis une durée (clic droit ou « Options » sur la notification)."
        c.sound = .default
        c.categoryIdentifier = "WAKE"
        c.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        let actions = [5, 10, 15, 30, 60].map {
            UNNotificationAction(identifier: "timer-\($0)", title: "\($0) min", options: [])
        }
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "WAKE", actions: actions, intentIdentifiers: [], options: [])
        ])

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        nc.addObserver(self, selector: #selector(didWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func didWake() { Reminder.send(force: false) }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.actionIdentifier
        if id.hasPrefix("timer-"), let minutes = Int(id.dropFirst(6)) {
            DispatchQueue.main.async { TimerModel.shared.start(minutes: minutes) }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - Liquid Glass (macOS 26+) avec repli élégant sur les anciens macOS

extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 28) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    func glassButton(prominent: Bool = false) -> some View {
        modifier(GlassButtonModifier(prominent: prominent))
    }
}

struct GlassButtonModifier: ViewModifier {
    let prominent: Bool
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent { content.buttonStyle(.glassProminent) } else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) } else { content.buttonStyle(.bordered) }
        }
    }
}

struct GlassGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 12) { content }
        } else {
            content
        }
    }
}

// MARK: - Vues

struct RingView: View {
    @EnvironmentObject var model: TimerModel
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 14)
            Circle()
                .trim(from: 0, to: model.progress)
                .stroke(.white, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.5), value: model.progress)
            VStack(spacing: 4) {
                Text(model.running ? clock(model.remaining) : "--:--")
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(model.running ? "en cours" : "aucun minuteur")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 190, height: 190)
        .padding(26)
        .glassCard(cornerRadius: 40)
    }
}

struct SettingsToggles: View {
    @AppStorage("remindOnWake") private var remindOnWake = true
    @State private var login = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Me rappeler à chaque réveil du Mac", isOn: $remindOnWake)
            Toggle("Lancer au démarrage", isOn: Binding(
                get: { login },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch { NSLog("Élément de connexion : \(error)") }
                    login = SMAppService.mainApp.status == .enabled
                }))
            Button("Tester la notification") { Reminder.send(force: true) }
                .buttonStyle(.link)
        }
    }
}

struct Controls: View {
    @EnvironmentObject var model: TimerModel
    @State private var custom = 20
    private let presets = [5, 10, 15, 30, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Lancer un minuteur").font(.headline)

            GlassGroup {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)], spacing: 10) {
                    ForEach(presets, id: \.self) { m in
                        Button("\(m) min") { model.start(minutes: m) }
                            .glassButton()
                    }
                }
            }

            HStack {
                Stepper("\(custom) min", value: $custom, in: 1...240)
                Button("Lancer") { model.start(minutes: custom) }
                    .glassButton(prominent: true)
            }

            if model.running {
                Button("Arrêter", role: .destructive) { model.cancel() }
                    .glassButton()
            }

            Divider()
            SettingsToggles()
        }
        .padding(22)
        .frame(maxWidth: 360)
        .glassCard(cornerRadius: 30)
    }
}

/// Fenêtre principale : s'adapte à sa taille (grand format horizontal ou compact vertical)
struct ContentView: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [.indigo.opacity(0.6), .cyan.opacity(0.4), .mint.opacity(0.3)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 28) { RingView(); Controls() }
                    .padding(28)
                    .frame(minWidth: 640)
                VStack(spacing: 20) { RingView(); Controls() }
                    .padding(24)
            }
        }
        .frame(minWidth: 340, minHeight: 400)
    }
}

/// Format barre de menus : petit panneau compact
struct QuickPanel: View {
    @EnvironmentObject var model: TimerModel
    var body: some View {
        VStack(spacing: 12) {
            Text(model.running ? clock(model.remaining) : "Minuteur")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            GlassGroup {
                HStack(spacing: 8) {
                    ForEach([5, 10, 15, 30], id: \.self) { m in
                        Button("\(m)") { model.start(minutes: m) }.glassButton()
                    }
                }
            }
            if model.running {
                Button("Arrêter", role: .destructive) { model.cancel() }.glassButton()
            }
            Divider()
            SettingsToggles()
            Button("Quitter") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(16)
        .frame(width: 290)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: TimerModel
    var body: some View {
        if model.running {
            Text(clock(model.remaining)).monospacedDigit()
        } else {
            Image(systemName: "timer")
        }
    }
}

// MARK: - App

@main
struct RappelMinuteurApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = TimerModel.shared

    var body: some Scene {
        WindowGroup("Rappel Minuteur") {
            ContentView().environmentObject(model)
        }
        .defaultSize(width: 700, height: 440)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            QuickPanel().environmentObject(model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}
