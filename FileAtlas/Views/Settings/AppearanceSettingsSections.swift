//
//  AppearanceSettingsSections.swift
//  FileAtlas
//
//  Einstellungen: Darstellung und Sprache.
//

import SwiftUI

struct AppearanceSettingsSection: View {
    @Environment(IndexViewModel.self) private var vm
    @Environment(AppearanceManager.self) private var appearance
    @Environment(LanguageManager.self) private var language
    @Environment(MotionPreferences.self) private var motion
    @Environment(TooltipPreferences.self) private var tooltips
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// 100 % ist die durchsichtigste Stellung, 0 % ganz deckend.
    private var transparencyPercent: String {
        (1 - appearance.glassOpacity).formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: language.effectiveLanguage == .de ? "de_DE" : "en_US")))
    }

    var body: some View {
        @Bindable var appearance = appearance
        @Bindable var vm = vm
        @Bindable var motion = motion
        @Bindable var tooltips = tooltips

        return Form {
            Section(language.text("Darstellung", "Appearance")) {
                Picker(language.text("Darstellung", "Appearance"), selection: $appearance.mode) {
                    Text(language.text("Hell", "Light")).tag(AppearanceMode.light)
                    Text(language.text("Dunkel", "Dark")).tag(AppearanceMode.dark)
                    Text(language.text("System", "System")).tag(AppearanceMode.system)
                }

                Picker(language.text("Farbthema", "Color theme"), selection: $appearance.colorTheme) {
                    Text("Midnight Teal").tag(ColorTheme.midnightTeal)
                    Text("Retro").tag(ColorTheme.retro)
                    Text("Graphite Lime").tag(ColorTheme.graphiteLime)
                    Text(language.text("Herbst", "Autumn")).tag(ColorTheme.autumn)
                    Text("Winter").tag(ColorTheme.winter)
                    Text(language.text("Glas", "Glass")).tag(ColorTheme.glass)
                }

                if appearance.colorTheme == .glass {
                    LabeledContent(language.text("Transparenz", "Transparency")) {
                        HStack(spacing: 8) {
                            Slider(value: $appearance.glassOpacity, in: 0...1) {
                                Text(language.text("Transparenz", "Transparency"))
                            } minimumValueLabel: {
                                Text(language.text("Durchsichtig", "Clear")).font(.caption).foregroundStyle(AppTheme.theme.textSecondary)
                            } maximumValueLabel: {
                                Text(language.text("Deckend", "Opaque")).font(.caption).foregroundStyle(AppTheme.theme.textSecondary)
                            }
                            .labelsHidden()
                            .tint(AppTheme.theme.accentColor)
                            .accessibilityValue(transparencyPercent)
                            Text(verbatim: transparencyPercent)
                                .monospacedDigit()
                                .foregroundStyle(AppTheme.theme.textPrimary)
                                // Feste Breite, damit der Regler beim Ziehen nicht wandert.
                                .frame(width: 46, alignment: .trailing)
                                .accessibilityHidden(true)
                        }
                    }
                    .disabled(reduceTransparency)
                    if reduceTransparency {
                        Text(language.text("In macOS ist „Transparenz reduzieren“ eingeschaltet. Der Regler hat deshalb keine Wirkung.", "Reduce transparency is turned on in macOS, so this slider has no effect."))
                            .font(.caption)
                            .foregroundStyle(AppTheme.theme.textSecondary)
                    }
                }

                Picker(language.text("Zeilenhöhe", "Row height"), selection: $vm.rowDensity) {
                    ForEach(FileRowDensity.allCases) { density in
                        Text(LocalizedStringKey(density.title)).tag(density)
                    }
                }
                .pickerStyle(.segmented)

                Picker(language.text("Icon-Anzeige", "Icon display"), selection: $vm.iconDisplayMode) {
                    Text(language.text("Echte Symbole", "Real icons")).tag(IconDisplayMode.real)
                    Text(language.text("Schnelle Standardsymbole", "Fast generic icons")).tag(IconDisplayMode.generic)
                }
                .pickerStyle(.segmented)

                Toggle(language.text("Bewegungen reduzieren", "Reduce interface motion"), isOn: $motion.reduceMotion)
                    .tint(AppTheme.theme.accentColor)
                Text(language.text("Berücksichtigt auch die macOS-Bedienungshilfe „Bewegung reduzieren“.", "Also follows the macOS Reduce Motion accessibility setting."))
                    .font(.caption)
                    .foregroundStyle(AppTheme.theme.textSecondary)

                Toggle(language.text("Tooltips anzeigen", "Show tooltips"), isOn: $tooltips.showTooltips)
                    .tint(AppTheme.theme.accentColor)
            }
        }
        .formStyle(.grouped)
    }
}

struct LanguageSettingsSection: View {
    @Environment(LanguageManager.self) private var language

    var body: some View {
        @Bindable var language = language

        return Form {
            Section(language.text("Sprache", "Language")) {
                Picker(language.text("Sprache", "Language"), selection: $language.language) {
                    Text("Deutsch").tag(AppLanguage.de)
                    Text("English").tag(AppLanguage.en)
                    Text("System").tag(AppLanguage.auto)
                }
            }
        }
        .formStyle(.grouped)
    }
}
