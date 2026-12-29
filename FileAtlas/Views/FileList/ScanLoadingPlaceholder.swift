//
//  ScanLoadingPlaceholder.swift
//  FileAtlas
//
//  Platzhalter, solange ein Scan noch keine Einträge geliefert hat.
//

import SwiftUI

struct ScanLoadingPlaceholder: View {
    @Environment(MotionPreferences.self) private var motion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var highlightPosition = -0.8

    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<7, id: \.self) { index in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4)
                        .frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 5) {
                        RoundedRectangle(cornerRadius: 3)
                            .frame(width: index.isMultiple(of: 3) ? 172 : 230, height: 11)
                        RoundedRectangle(cornerRadius: 3)
                            .frame(width: 98, height: 8)
                    }
                    Spacer()
                    RoundedRectangle(cornerRadius: 3)
                        .frame(width: 52, height: 9)
                }
                .foregroundStyle(AppTheme.theme.textSecondary.opacity(0.16))
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background {
                    GeometryReader { proxy in
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.16), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: proxy.size.width * 0.55)
                        .offset(x: highlightPosition * proxy.size.width)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            guard isMotionEnabled else { return }
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                highlightPosition = 1.1
            }
        }
    }

    private var isMotionEnabled: Bool {
        !motion.reduceMotion && !systemReduceMotion
    }
}
