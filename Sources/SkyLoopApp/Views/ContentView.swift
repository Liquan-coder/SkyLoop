import SkyLoopCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let l10n = state.l10n
        HSplitView {
            SlotGridView()
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)

            InspectorPanelView()
                .frame(minWidth: 360, idealWidth: 400, maxWidth: 460, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    state.reloadCatalog()
                } label: {
                    Label(l10n.toolbarRefresh, systemImage: "arrow.clockwise")
                }

                Button {
                    state.restartWallpaperServices()
                } label: {
                    Label(l10n.toolbarRestart, systemImage: "bolt.arrow.trianglehead.clockwise")
                }

                Button {
                    WallpaperService.openWallpaperSettings()
                } label: {
                    Label(l10n.toolbarOpenSettings, systemImage: "photo.on.rectangle.angled")
                }

                Picker("", selection: $state.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
            }
        }
    }
}
