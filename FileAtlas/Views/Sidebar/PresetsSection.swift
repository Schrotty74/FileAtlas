//
//  PresetsSection.swift
//  FileAtlas
//

import SwiftUI

struct PresetsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(UIState.self) private var ui

    var body: some View {
        Section {
            ForEach(vm.presets) { preset in
                let isActive = vm.isPresetActive(preset)
                Button {
                    vm.setPreset(preset, active: !isActive)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isActive
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                        Text(preset.name)
                            .lineLimit(1)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isActive
                                 ? AppTheme.theme.accentColor : AppTheme.theme.textPrimary)
                .contextMenu {
                    Button {
                        ui.editingPreset = preset
                        ui.isPresentingPresetEditor = true
                    } label: { Label("Edit…", systemImage: "pencil") }
                    Divider()
                    PresetBackupMenuItems(preset: preset)
                    Divider()
                    Button(role: .destructive) {
                        vm.deletePreset(preset)
                    } label: { Label("Delete", systemImage: "trash") }
                }
            }

            Button {
                ui.editingPreset = nil
                ui.isPresentingPresetEditor = true
            } label: {
                Label("New Filter Set…", systemImage: "plus")
            }
            .buttonStyle(.plain)
            .foregroundStyle(AppTheme.theme.accentColor)
        } header: {
            Text("Filter Sets")
        }
    }
}
