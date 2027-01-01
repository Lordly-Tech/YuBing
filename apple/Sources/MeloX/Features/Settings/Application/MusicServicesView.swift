import SwiftUI

struct MusicServicesView: View {
    @Environment(LibraryStore.self) private var library
    @State private var discovery = MusicServiceDiscovery()
    @State private var visible = false
    @Environment(\.scenePhase) private var phase
    @State private var removing: MusicService?
    @State private var message: String?
    private var network: NetworkMusicStore { library.network }

    var body: some View {
        SettingsMenuPage(title: "ui.transfer.service") {
            if !network.services.isEmpty {
                heading("ui.service.saved")
                ForEach(network.services) { service in
                    savedRow(service)
                }
            }
            heading("ui.service.nearby")
            if discovery.results.isEmpty {
                HStack(spacing: 12) {
                    if discovery.searching { ProgressView() }
                    Text(discovery.denied ? "ui.service.local_denied" : (discovery.searching ? "ui.service.searching" : "ui.service.none"))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if !discovery.searching {
                        Button("ui.service.retry") { discovery.start() }.foregroundStyle(.tint)
                    }
                }.padding(18).serviceCard()
            }
            ForEach(discovery.results) { device in
                NavigationLink {
                    MusicConnectionView(kind: device.kind, nearby: device)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: device.kind.icon).font(.title3).foregroundStyle(.tint).frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(device.name).font(.body.weight(.semibold)).lineLimit(1)
                            Text(verbatim: "\(device.kind.title)  \(device.url.absoluteString)")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
                    }.padding(18).serviceCard()
                }
                .accessibilityIdentifier("nearby-" + device.kind.rawValue)
            }
            heading("ui.service.add")
            ForEach(MusicServiceKind.allCases) { kind in
                NavigationLink {
                    MusicConnectionView(kind: kind)
                } label: {
                    SettingsMenuLabel(title: kind.title, systemImage: kind.icon)
                        .serviceCard()
                }
            }
        }
        .onAppear { visible = true; discovery.start() }
        .onDisappear { visible = false; discovery.stop() }
        .onChange(of: phase) { _, next in
            guard visible else { return }
            if next == .background { discovery.stop() }
            else if next == .active { discovery.start() }
        }
        .confirmationDialog("ui.service.confirm_remove", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible, presenting: removing) { service in
            Button("ui.service.remove", role: .destructive) {
                do { try network.remove(service) } catch { message = error.localizedDescription }
            }
            Button("ui.common.cancel", role: .cancel) {}
        } message: { service in
            Text(L10n.format("ui.service.remove_detail", service.name))
        }
        .serviceAlert($message)
    }

    private func heading(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.top, 6)
    }

    private func savedRow(_ service: MusicService) -> some View {
        HStack(spacing: 10) {
            Button { network.select(service.id) } label: {
                HStack(spacing: 14) {
                    Image(systemName: service.kind.icon).font(.title3).foregroundStyle(.tint).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(service.name).font(.body.weight(.semibold)).lineLimit(1)
                        Text(L10n.format("ui.service.summary", service.kind.title, network.count(service.id)))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if service.id == network.selectedID {
                        Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(.tint)
                    }
                }.contentShape(.rect)
            }
            .accessibilityAddTraits(service.id == network.selectedID ? .isSelected : [])
            if network.busy.contains(service.id) {
                ProgressView().frame(width: 44)
            } else {
                Menu {
                    NavigationLink {
                        MusicConnectionView(kind: service.kind, existing: service)
                    } label: { Label("ui.service.edit", systemImage: "pencil") }
                    Button("ui.service.refresh", systemImage: "arrow.clockwise") {
                        Task {
                            do { try await network.refresh(service, local: library.localMusic) }
                            catch let limit as ServiceImportLimit { library.reportError(limit) }
                            catch { message = error.localizedDescription }
                        }
                    }
                    Divider()
                    Button("ui.service.remove", systemImage: "trash", role: .destructive) { removing = service }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(.tint)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }.accessibilityLabel("ui.service.manage")
            }
        }
        .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 12).serviceCard()
    }
}

private struct MusicConnectionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    let kind: MusicServiceKind
    let existing: MusicService?
    @State private var id: UUID
    @State private var name: String
    @State private var address: String
    @State private var port: String
    @State private var https: Bool
    @State private var username: String
    @State private var domain: String
    @State private var password = ""
    @State private var folder: [String]
    @State private var browser: MusicService?
    @State private var browserPassword = ""
    @State private var message: String?
    @State private var job: Task<Void, Never>?
    @FocusState private var focused: Bool

    init(kind: MusicServiceKind, existing: MusicService? = nil, nearby: NearbyMusicService? = nil) {
        self.kind = kind
        self.existing = existing
        _id = State(initialValue: existing?.id ?? UUID())
        _name = State(initialValue: existing?.name ?? nearby?.name ?? "")
        _username = State(initialValue: existing?.username ?? "")
        _domain = State(initialValue: existing?.domain ?? "")
        _folder = State(initialValue: existing?.folder ?? [])
        let url = existing?.url ?? nearby?.url
        _https = State(initialValue: url?.scheme != "http")
        _port = State(initialValue: kind == .smb ? url?.port.map { String($0) } ?? "" : "")
        let address = kind == .smb ? url?.host.map { "smb://" + $0 } : url?.absoluteString
        _address = State(initialValue: address ?? kind.addressPrefix)
    }

    private var feiniu: Bool { kind == .fnMusic || kind == .fnDrive }
    private var canConnect: Bool {
        (try? MusicService.make(id: id, kind: kind, name: name, address: address, port: port,
                                https: https, username: username, domain: domain)) != nil
    }

    var body: some View {
        SettingsMenuPage(title: LocalizedStringKey(kind.title)) {
            VStack(spacing: 18) {
                endpointFields
                loginFields
                if kind.isFileServer { folderButton }
            }
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .disabled(job != nil)
            if job == nil {
                Button { connect() } label: {
                    Label(existing == nil ? "ui.service.connect" : "ui.service.save", systemImage: "checkmark")
                        .font(.body.weight(.semibold)).foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, minHeight: 58).serviceCard()
                }.disabled(!canConnect).accessibilityIdentifier("service-connect")
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("ui.service.scanning")
                    Spacer()
                    Button("ui.common.cancel") { job?.cancel() }.foregroundStyle(.tint)
                }.padding(18).serviceCard()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $browser) { service in
            MusicFolderPicker(service: service, password: browserPassword) { folder = $0 }
        }
        .onDisappear { job?.cancel() }
        .serviceAlert($message)
    }

    private var endpointFields: some View {
        VStack(spacing: 0) {
            field("ui.service.name") { TextField("ui.service.optional", text: $name) }
            divider
            field(kind == .smb ? "ui.service.host" : "ui.service.address") {
                TextField(kind.addressPrefix, text: $address)
                    .accessibilityIdentifier("service-address")
                    .keyboardType(.URL)
                    .onChange(of: address) { _, value in
                        folder = []
                        let normalized = kind.normalizedAddress(value)
                        if value != normalized { address = normalized; return }
                        if value.lowercased().hasPrefix("https://") { https = true }
                        if value.lowercased().hasPrefix("http://") { https = false }
                    }
            }
            if kind == .smb {
                divider
                field("ui.service.port") { TextField("445", text: $port).keyboardType(.numberPad) }
                divider
                field("ui.service.protocol") { Text(verbatim: "SMB 2 / 3").foregroundStyle(.secondary) }
            }
            if feiniu {
                divider
                Toggle("HTTPS", isOn: $https).padding(.horizontal, 18).frame(minHeight: 54)
                    .onChange(of: https) { _, enabled in
                        if let range = address.range(of: "://") {
                            address = (enabled ? "https://" : "http://") + String(address[range.upperBound...])
                        }
                    }
            }
        }.serviceCard()
    }

    private var loginFields: some View {
        VStack(spacing: 0) {
            if kind == .smb {
                field("ui.service.domain") { TextField("ui.service.optional", text: $domain) }
                divider
            }
            field("ui.service.user") {
                TextField(kind == .smb || kind == .webDAV ? "ui.service.optional" : "ui.service.user", text: $username)
                    .textContentType(.username)
            }
            divider
            field("ui.service.password") {
                SecureField(existing == nil ? "ui.service.password" : "ui.service.unchanged", text: $password)
                    .textContentType(.password)
            }
        }.serviceCard()
    }

    private var folderButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { browse() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "folder").foregroundStyle(.tint)
                    Text("ui.service.folder").fontWeight(.medium)
                    Spacer(minLength: 4)
                    Text(folder.isEmpty ? "/" : "/" + folder.joined(separator: "/"))
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
                }.padding(18).serviceCard()
            }.disabled(!canConnect)
            if kind == .fnDrive {
                Text("ui.service.dav_hint").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
            }
        }
    }

    private var divider: some View { Divider().padding(.leading, 18) }
    private func field<Content: View>(_ label: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 16) {
            Text(label).fontWeight(.medium).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
            content().multilineTextAlignment(.trailing).focused($focused)
        }.padding(.horizontal, 18).frame(minHeight: 56)
    }

    private func configuration() throws -> MusicService {
        var service = try MusicService.make(id: id, kind: kind, name: name, address: address, port: port,
                                            https: https, username: username, domain: domain)
        if !folder.isEmpty { service.folder = folder }
        if let existing, password.isEmpty, existing.identity != service.identity, !service.username.isEmpty {
            throw ServiceError.reenter
        }
        return service
    }

    private func resolvedPassword(for service: MusicService) throws -> String {
        if password.isEmpty, existing?.identity == service.identity { return try MusicCredentials.password(id) }
        return password
    }

    private func browse() {
        focused = false
        do {
            let service = try configuration()
            browserPassword = try resolvedPassword(for: service)
            browser = service
        } catch { message = error.localizedDescription }
    }

    private func connect() {
        focused = false
        do {
            let service = try configuration()
            if kind == .smb, service.folder.isEmpty { browse(); return }
            let secret = try resolvedPassword(for: service)
            job = Task {
                defer { job = nil }
                do {
                    try await library.network.connect(service, password: secret, local: library.localMusic)
                    dismiss()
                } catch let limit as ServiceImportLimit {
                    if !Task.isCancelled { library.reportError(limit) }
                } catch {
                    if !Task.isCancelled { message = error.localizedDescription }
                }
            }
        } catch { message = error.localizedDescription }
    }
}

private struct MusicFolderPicker: View {
    @Environment(\.dismiss) private var dismiss
    let service: MusicService
    let password: String
    let choose: ([String]) -> Void
    @State private var path: [String]
    @State private var folders: [String] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var attempt = UUID()

    init(service: MusicService, password: String, choose: @escaping ([String]) -> Void) {
        self.service = service
        self.password = password
        self.choose = choose
        _path = State(initialValue: service.folder)
    }

    var body: some View {
        NavigationStack {
            List {
                if !path.isEmpty {
                    Button { changePath(Array(path.dropLast())) } label: {
                        Label("ui.service.parent", systemImage: "arrow.up.left")
                    }
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                else if let failure {
                    Text(failure).foregroundStyle(.secondary)
                    Button("ui.service.retry") { changePath(path) }
                }
                else if folders.isEmpty { Text("ui.service.no_folders").foregroundStyle(.secondary) }
                else {
                    ForEach(folders, id: \.self) { folder in
                        Button { changePath(path + [folder]) } label: {
                            Label { Text(folder).foregroundStyle(.primary) } icon: { Image(systemName: "folder") }
                        }
                    }
                }
            }
            .navigationTitle(path.last ?? service.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("ui.common.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("ui.service.choose") { choose(path); dismiss() }
                        .disabled(loading || failure != nil || (service.kind == .smb && path.isEmpty))
                }
            }
            .task(id: attempt) {
                do {
                    let items = try await MusicShare(service, password: password).entries(path)
                    try Task.checkCancellation()
                    folders = Set(items.filter { $0.directory && !$0.name.hasPrefix(".") }.map(\.name))
                        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                } catch {
                    guard !Task.isCancelled else { return }
                    failure = error.localizedDescription
                }
                loading = false
            }
        }.tint(Color("AccentColor"))
    }

    private func changePath(_ next: [String]) {
        loading = true
        failure = nil
        folders = []
        path = next
        attempt = UUID()
    }
}

private extension View {
    func serviceCard() -> some View {
        contentShape(.rect).background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }

    func serviceAlert(_ message: Binding<String?>) -> some View {
        alert("ui.error.operation_failed.title", isPresented: Binding(
            get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }
        )) { Button("ui.common.ok", role: .cancel) {} } message: { Text(message.wrappedValue ?? "") }
    }
}
