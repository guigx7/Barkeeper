import SwiftUI

/// First-run tour: what Barkeeper does, its permissions, what to keep visible, how to use it.
struct WelcomeView: View {
    enum Step: Int, CaseIterable { case intro, permissions, choose, ready }

    @ObservedObject var permissions: PermissionsModel
    @ObservedObject var layout: LayoutModel
    @ObservedObject var prefs: Preferences
    @State var step: Step = .intro
    @State private var visible: Set<ItemIdentity> = []
    @State private var hasLoaded = false
    let finish: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch step {
                case .intro: intro
                case .permissions: permissionsStep
                case .choose: choose
                case .ready: ready
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 32)
            .padding(.top, 32)

            HStack {
                if step != .intro {
                    Button("Back") { go(-1) }.disabled(layout.status == .organizing)
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(Step.allCases, id: \.self) { s in
                        Circle().fill(s == step ? Color.accentColor : Color.primary.opacity(0.18)).frame(width: 6, height: 6)
                    }
                }
                .accessibilityHidden(true)
                Spacer()
                Button(step == .ready ? L("Start Using Barkeeper") : L("Continue")) { next() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canContinue)
            }
            .padding(20)
        }
        .frame(width: 540, height: 500)
        .onAppear { permissions.startPolling() }
        .onDisappear { permissions.stopPolling() }
        .task(id: step) { if step == .choose { await load() } }
    }

    private var canContinue: Bool {
        switch step {
        case .permissions: permissions.requiredGranted
        case .choose: hasLoaded && layout.status != .organizing
        default: true
        }
    }

    private func go(_ offset: Int) {
        if let s = Step(rawValue: step.rawValue + offset) { step = s }
    }

    private func next() {
        switch step {
        case .ready: finish()
        case .choose:
            Task {
                await layout.setVisible(visible)
                go(1)
            }
        default: go(1)
        }
    }

    // MARK: - Steps

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(L(text)).font(.system(size: 22, weight: .bold)).multilineTextAlignment(.center)
            Text(L(detail)).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var intro: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            title("Welcome to Barkeeper", "It tucks away the menu bar items you rarely need and brings them back in a click.")
            VStack(alignment: .leading, spacing: 14) {
                point("eye", "Shown", "Always visible.")
                point("eye.slash", "Hidden", "Shown when you click the Barkeeper icon.")
                point("eye.trianglebadge.exclamationmark", "Always Hidden", "Shown only with ⌥-click on the Barkeeper icon.")
            }
            .frame(maxWidth: 380, alignment: .leading)
        }
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(L(title)).font(.system(size: 13, weight: .semibold))
                Text(L(detail)).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var permissionsStep: some View {
        VStack(spacing: 20) {
            title("Permissions", "Barkeeper needs these permissions to manage your menu bar.")
            PermissionList(model: permissions)
            Text("After granting Screen Recording, macOS may ask you to quit and reopen Barkeeper.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var choose: some View {
        VStack(spacing: 16) {
            title("What do you want to see?", "Turn off what you rarely use. You can change this at any time.")
            if !hasLoaded {
                ProgressView().controlSize(.small).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(items) { entry in
                            Toggle(isOn: Binding(get: { visible.contains(entry.id) }, set: { on in
                                if on { visible.insert(entry.id) } else { visible.remove(entry.id) }
                            })) {
                                HStack(spacing: 12) {
                                    Group {
                                        if let image = entry.image {
                                            Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(maxHeight: 20)
                                        }
                                    }
                                    .frame(width: 60, height: 26)
                                    .background(Color.barStrip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    Text(verbatim: entry.item.displayName).font(.system(size: 13)).lineLimit(1)
                                    Spacer()
                                }
                            }
                            .toggleStyle(.switch)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            if entry.id != items.last?.id { Divider().padding(.horizontal, 12) }
                        }
                    }
                }
                .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Color.cardBorder))
                .disabled(layout.status == .organizing)
                if layout.status == .organizing {
                    Text("Your mouse may pause briefly while items move.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var ready: some View {
        VStack(spacing: 24) {
            title("You're all set", "A few things worth knowing:")
            VStack(alignment: .leading, spacing: 16) {
                point("cursorarrow.click", "Click the Barkeeper icon", "Shows the hidden items. Right-click it for settings.")
                if let search = prefs.shortcuts[ShortcutAction.search.id] {
                    point("magnifyingglass", L("Press %@", search.display), "Finds any menu bar item by name and opens it.")
                }
                point("menubar.rectangle", "Menu Bar Layout", "In settings, drag items to reorder, hide or group them.")
            }
            .frame(maxWidth: 400, alignment: .leading)
        }
    }

    // MARK: - Items

    /// Other apps' items that can be moved, in bar order.
    private var items: [LayoutEntry] {
        ([.alwaysHidden, .hidden, .shown] as [MenuBarSection]).flatMap { layout.entries(in: $0) }
            .filter { $0.isDraggable && !$0.item.isBarkeeper }
    }

    private func load() async {
        await layout.refresh()
        if !hasLoaded { visible = Set(layout.entries(in: .shown).map(\.id)) }
        hasLoaded = true
    }
}
