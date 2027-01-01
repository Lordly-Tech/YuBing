import SwiftUI

struct WatchPlaybackBehaviorSettingsView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator

    @AppStorage(WatchPreferenceKey.autoPlaySelection)
    private var autoPlaySelection = true
    @AppStorage(WatchPreferenceKey.previousButtonBehavior)
    private var previousBehaviorRawValue =
        WatchPreviousButtonBehavior.restartAfterFiveSeconds.rawValue
    @AppStorage(WatchPreferenceKey.restoresLastSession)
    private var restoresLastSession = true
    @AppStorage(WatchPreferenceKey.resumesAfterInterruption)
    private var resumesAfterInterruption = true

    var body: some View {
        Form {
            Section("ui.player.queue") {
                Picker(
                    "ui.watch.playback.repeat_mode",
                    selection: Binding(
                        get: { coordinator.repeatMode },
                        set: { coordinator.setRepeatMode($0) }
                    )
                ) {
                    ForEach(WatchRepeatMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Toggle(
                    "ui.player.shuffle",
                    isOn: Binding(
                        get: { coordinator.isShuffled },
                        set: { coordinator.setShuffleEnabled($0) }
                    )
                )
            }

            Section("ui.settings.playback.section.behavior") {
                Toggle("ui.watch.playback.auto_play_selection", isOn: $autoPlaySelection)

                Toggle("ui.settings.playback.previous_restarts", isOn: Binding(
                    get: { previousBehaviorRawValue != WatchPreviousButtonBehavior.alwaysPrevious.rawValue },
                    set: { restart in
                        previousBehaviorRawValue = restart
                            ? WatchPreviousButtonBehavior.restartAfterFiveSeconds.rawValue
                            : WatchPreviousButtonBehavior.alwaysPrevious.rawValue
                    }
                ))
            }

            Section {
                Toggle("ui.watch.playback.restore_session", isOn: $restoresLastSession)
                Toggle("ui.watch.playback.resume_interruption", isOn: $resumesAfterInterruption)
            } header: {
                Text("ui.watch.playback.restore")
            } footer: {
                Text("ui.watch.playback.restore.footer")
            }
        }
        .navigationTitle("ui.settings.playback.section.behavior")
        .onChange(of: restoresLastSession) { _, isEnabled in
            coordinator.setRestoresLastSession(isEnabled)
        }
    }
}
