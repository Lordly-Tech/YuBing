import SwiftUI

struct MoreView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(AppSettings.self) private var settings
    @AppStorage(AppLocalization.preferenceKey) private var appLanguageRaw = AppLanguage.system.rawValue

    var body: some View {
        List {
            identitySection
            featuresSection
            openSourceSection
            languageSection
            appearanceSection
            librarySection
            legalSection
        }
        .navigationTitle("更多")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
    }

    @ViewBuilder
    private var featuresSection: some View {
        Section("功能") {
            NavigationLink {
                LyricsEffectsSettingsView()
            } label: {
                MoreRowLabel(title: "歌词效果", systemImage: "quote.bubble", tint: .pink)
            }
            #if os(iOS)
            NavigationLink {
                WatchTransferView()
            } label: {
                MoreRowLabel(title: "传到 Watch", systemImage: "applewatch.radiowaves.left.and.right", tint: .orange)
            }
            #endif
        }
    }

    private var identitySection: some View {
        Section {
            HStack(spacing: 16) {
                Image("AppIconDisplay")
                    .resizable()
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 5)

                VStack(alignment: .leading, spacing: 5) {
                    Text("鱼饼")
                        .font(.title3.weight(.bold))
                    Text("本地音乐")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(versionString)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
        }
    }

    private var openSourceSection: some View {
        Section("开源") {
            NavigationLink {
                OpenSourceLicensesView()
            } label: {
                MoreRowLabel(
                    title: "开源与许可证",
                    subtitle: "Lordly-Tech/YuBing · GPL-3.0",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    tint: .indigo
                )
            }
        }
    }

    private var languageSection: some View {
        Section {
            Picker(selection: languageSelection) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.label).tag(language.rawValue)
                }
            } label: {
                MoreRowLabel(title: "应用语言", subtitle: languageSummary, systemImage: "globe", tint: .blue)
            }
            .pickerStyle(.menu)
        } header: {
            Text("语言")
        } footer: {
            Text("不在列表内的系统语言将使用 English。")
        }
    }

    private var librarySection: some View {
        Section("资料库") {
            LabeledContent {
                Text(store.totalBytes.formattedFileSize)
                    .foregroundStyle(.secondary)
            } label: {
                MoreRowLabel(title: "已用空间", systemImage: "internaldrive", tint: .orange)
            }

            LabeledContent {
                Text("\(store.items(of: .music).count)")
                    .foregroundStyle(.secondary)
            } label: {
                MoreRowLabel(title: "资料库项目", systemImage: "tray.full", tint: .green)
            }

        }
    }

    private var appearanceSection: some View {
        Section {
            Picker(selection: appearanceSelection) {
                ForEach(AppAppearance.allCases) { appearance in
                    Label(appearance.title, systemImage: appearance.systemImage)
                        .tag(appearance)
                }
            } label: {
                MoreRowLabel(
                    title: "外观",
                    subtitle: settings.appearance.title,
                    systemImage: settings.appearance.systemImage,
                    tint: .indigo
                )
            }
            .pickerStyle(.menu)
        } header: {
            Text("显示")
        } footer: {
            Text("可跟随系统自动切换，也可以始终使用浅色或深色外观。")
        }
    }

    private var legalSection: some View {
        Section("法律信息") {
            NavigationLink {
                LegalDocumentView(document: .privacyPolicy)
            } label: {
                MoreButtonRow(
                    title: "隐私协议",
                    systemImage: "hand.raised",
                    tint: .purple,
                    showsChevron: false
                )
            }

            NavigationLink {
                LegalDocumentView(document: .termsOfService)
            } label: {
                MoreButtonRow(
                    title: "用户协议",
                    systemImage: "doc.text",
                    tint: .teal,
                    showsChevron: false
                )
            }
        }
    }

    private var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var selectedLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguageRaw) ?? .system
    }

    private var languageSelection: Binding<String> {
        Binding(
            get: { appLanguageRaw },
            set: { newValue in
                appLanguageRaw = newValue
                UserDefaults.standard.set(newValue, forKey: AppLocalization.preferenceKey)
            }
        )
    }

    private var languageSummary: String {
        if selectedLanguage == .system {
            return "\(AppLocalization.string("当前使用"))：\(selectedLanguage.resolvedName)"
        }
        return selectedLanguage.resolvedName
    }

    private var appearanceSelection: Binding<AppAppearance> {
        Binding(
            get: { settings.appearance },
            set: { settings.appearance = $0 }
        )
    }
}

private struct MoreRowLabel: View {
    let title: LocalizedStringKey
    var subtitle: String? = nil
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(spacing: 12) {
            MoreIcon(systemImage: systemImage, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, subtitle == nil ? 2 : 4)
    }
}

private struct MoreButtonRow: View {
    let title: LocalizedStringKey
    var subtitle: String? = nil
    let systemImage: String
    let tint: Color
    var value: String? = nil
    var showsChevron: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            MoreIcon(systemImage: systemImage, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 10)
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, subtitle == nil ? 2 : 4)
    }
}

private struct MoreIcon: View {
    let systemImage: String
    let tint: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}
