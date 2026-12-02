import SwiftUI
import AuthenticationServices

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @State private var url = Keychain.get("baseURL") ?? ""
    @State private var token = Keychain.get("token") ?? ""
    @State private var status = ""
    @State private var checking = false
    @State private var nightly = UserDefaults.standard.bool(forKey: "nightlyCheckin")
    @State private var nightlyNote = ""
    @FocusState private var focused: Field?
    @Environment(\.webAuthenticationSession) private var webAuth
    private enum Field { case url, token }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                BigTitle(text: "Settings")
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("agent address")
                    field(urlField.focused($focused, equals: .url)
                        .submitLabel(.next).onSubmit { focused = .token })
                    sectionLabel("token")
                    field(SecureField("bearer token", text: $token).focused($focused, equals: .token).submitLabel(.done))
                    HStack {
                        PillButton(label: checking ? "checking" : "save and test", primary: true,
                                   enabled: !checking && !url.trimmingCharacters(in: .whitespaces).isEmpty && !token.isEmpty) {
                            focused = nil
                            state.saveConnection(url: url, token: token)
                            url = Keychain.get("baseURL") ?? url  // show the cleaned up address
                            guard state.configured else { status = "that address does not look right."; return }
                            status = ""; checking = true
                            Task {
                                await state.refresh()
                                checking = false
                                status = state.problem ?? (state.offline ? "could not reach the agent." : "connected.")
                            }
                        }
                        if checking { ProgressView().controlSize(.small).tint(Theme.secondary) }
                        Text(status).font(.geist(size: 12.5)).foregroundStyle(Theme.secondary).contentTransition(.opacity)
                    }
                    Text("stored in the keychain on this phone only.").font(.geist(size: 12.5)).foregroundStyle(Theme.tertiary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("sync")
                    if state.syncLines.isEmpty {
                        Text("every source is up to date.").font(.geist(size: 13.5)).foregroundStyle(Theme.secondary)
                    }
                    ForEach(state.syncLines, id: \.self) { l in
                        Text(l).font(.geist(size: 13.5)).foregroundStyle(Theme.secondary)
                    }
                    PillButton(label: state.syncStatus == "syncing." ? "syncing" : "sync now",
                               enabled: state.syncStatus != "syncing.") { Task { await state.syncAll() } }
                    if let g = state.googleConnect, g.configured, let cid = g.clientId {
                        PillButton(label: "reconnect google") { Task { await reconnectGoogle(cid, g.scopes ?? []) } }
                    }
                    if !state.syncStatus.isEmpty {
                        Text(state.syncStatus).font(.geist(size: 12.5)).foregroundStyle(Theme.secondary)
                    }
                    Text("runs every source on the agent now: calendar, gmail, iCollege, notes, banks.")
                        .font(.geist(size: 12.5)).foregroundStyle(Theme.tertiary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("reminders")
                    Text("sends the title, due date and done state of your open reminders to the agent. nothing is changed in reminders.")
                        .font(.geist(size: 13.5)).foregroundStyle(Theme.secondary)
                    PillButton(label: "upload reminders") { Task { await state.uploadReminders() } }
                    Text(state.reminderStatus).font(.geist(size: 12.5)).foregroundStyle(Theme.secondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("nightly check-in")
                    Toggle(isOn: $nightly) {
                        Text("9 pm reminder: did #1 happen?").font(.geist(size: 15)).foregroundStyle(Theme.body)
                    }
                    .tint(Theme.toggle).frame(minHeight: 44)
                    .onChange(of: nightly) { _, on in
                        Task {
                            let ok = await state.setNightlyReminder(on)
                            if !ok { nightly = false; nightlyNote = "notifications are off for js ai. turn them on in iOS settings." }
                            else { nightlyNote = "" }
                        }
                    }
                    if !nightlyNote.isEmpty { Text(nightlyNote).font(.geist(size: 12.5)).foregroundStyle(Theme.secondary) }
                    Text("a local reminder on this phone. nothing is sent anywhere.").font(.geist(size: 12.5)).foregroundStyle(Theme.tertiary)
                }
                Text("js ai " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                    .font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
            }
            .page()
            .animation(Theme.ease, value: status)
        }
        .task { await state.loadGoogleConnect() }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Google's sign in in Apple's sheet, then only the code goes to the agent (spec 22).
    private func reconnectGoogle(_ cid: String, _ scopes: [String]) async {
        let verifier = (0..<2).map { _ in UUID().uuidString }.joined().replacingOccurrences(of: "-", with: "")
        let st = UUID().uuidString, scheme = googleScheme(cid)
        guard let url = googleAuthURL(clientId: cid, scopes: scopes, challenge: pkceChallenge(verifier), state: st) else { return }
        do {
            let cb = try await webAuth.authenticate(using: url, callbackURLScheme: scheme, preferredBrowserSession: .ephemeral)
            guard let code = oauthCode(cb, state: st) else { state.syncStatus = "google sign in did not finish."; return }
            await state.finishGoogle(code: code, verifier: verifier, redirect: scheme + ":/oauth2redirect")
        } catch {
            state.syncStatus = "google sign in was cancelled."
        }
    }

    private var urlField: some View {
        #if os(iOS)
        TextField("http://100.x.x.x:8000", text: $url).keyboardType(.URL)
        #else
        TextField("http://100.x.x.x:8000", text: $url)
        #endif
    }

    @ViewBuilder
    private func field<V: View>(_ v: V) -> some View {
        v.font(.geist(size: 16)).foregroundStyle(Theme.title)
            .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            #if os(iOS)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            #endif
    }
}
