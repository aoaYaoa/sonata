import SwiftUI

/// 调试控制台，对应 `frontend/lib/presentation/debug/debug_console.dart`。
/// 只在设置里打开「调试模式」后出现在迷你播放器下方。
struct DebugConsole: View {
    @ObservedObject var bus: DebugLogBus
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("调试日志")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(.white.opacity(0.55))
                Text("\(bus.entries.count)")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.35))
                Spacer(minLength: 0)
                Button("清空") { bus.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if bus.entries.isEmpty {
                        Text("暂无日志")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.35))
                            .padding(.horizontal, 12)
                    }
                    ForEach(Array(bus.entries.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .textSelection(.enabled)
                    }
                }
                .padding(.bottom, 8)
            }
            .sonataHideScrollIndicators()
        }
        .frame(height: 180)
        .background(Color.black.opacity(0.85))
    }
}
