import SwiftUI
#if os(iOS)
import Charts
#endif

struct ContentView: View {
    @ObservedObject private var manager = HRVManager.shared
    @Environment(\.scenePhase) private var scenePhase
    #if os(watchOS)
    @ObservedObject private var workout = WorkoutHeartRateMonitor.shared
    #endif

    @Environment(\.colorScheme) private var scheme

    #if os(watchOS)
    private let gaugeSize: CGFloat = 96
    #else
    private let gaugeSize: CGFloat = 150
    #endif

    var body: some View {
        let palette = SketchPalette(scheme)
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let current = manager.visibleSnapshot(at: context.date)
            let expired = manager.snapshot.relativeLoad != nil && current.relativeLoad == nil
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        HeartPulseLogo(size: 28)
                        Text("WatchHRV").font(.headline)
                        Spacer(minLength: 4)
                        if manager.isLoading {
                            ProgressView().controlSize(.small).tint(palette.coral)
                        }
                    }

                    Text("个人生理负荷 · 近期趋势")
                        .font(.caption).foregroundStyle(.secondary)

                    scoreCard(current, expired: expired, palette: palette)

                    HStack(alignment: .top, spacing: 12) {
                        metric("心率", number(current.heartRate), "bpm",
                               date: current.heartRateAt, now: context.date, seed: 2)
                        metric("HRV", number(current.hrv), "ms",
                               date: current.hrvAt, now: context.date, seed: 3,
                               note: current.latestHRVIsMindful == true ? "正念呼吸记录" :
                                    (current.latestHRVIsSleep == true ? "睡眠期间记录" : nil))
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        metric("HRV 基线", number(current.hrvBaseline), "ms",
                               date: nil, now: context.date, seed: 4)
                        metric("心率个人基线", number(current.sedentaryHRBaseline), "bpm",
                               date: nil, now: context.date, seed: 5)
                    }

                    #if os(iOS)
                    if !current.dailyHRV.isEmpty {
                        trendCard(current.dailyHRV, palette: palette)
                    }
                    #endif

                    manualHRVSection

                    #if os(watchOS)
                    liveWorkoutSection

                    refreshButton
                        .frame(maxWidth: .infinity, alignment: .center)
                    #endif
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            #if os(iOS)
            // iPhone keeps the refresh button pinned; on the small Watch screen it
            // sits at the end of the list so the score stays fully visible.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                refreshButton
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.paper.opacity(0.94))
                    .overlay(alignment: .top) {
                        SketchUnderline(seed: 12)
                            .stroke(palette.ink.opacity(0.6),
                                    style: StrokeStyle(lineWidth: 1, lineCap: .round))
                            .frame(height: 3)
                            .padding(.horizontal, 24)
                    }
            }
            #endif
        }
        .foregroundStyle(palette.text)
        .fontDesign(.rounded)
        .tint(palette.coral)
        .background(palette.paper.ignoresSafeArea())
        .task(id: scenePhase) {
            // Foreground-only polling. This checks HealthKit for newly SAVED
            // samples; it does not instruct Apple Watch to take new readings.
            // Task cancellation stops the loop when the app leaves foreground.
            guard scenePhase == .active else { return }
            manager.refresh()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(120))
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                manager.refresh()
            }
        }
    }

    private var refreshButton: some View {
        Button {
            // Anchored queries update all metrics, baselines and trends,
            // including late arrivals, without re-reading 30 days each tap.
            manager.refresh()
        } label: {
            Label("读取最新记录", systemImage: "arrow.clockwise")
        }
        .buttonStyle(SketchButtonStyle(seed: 3))
        .disabled(manager.isLoading)
    }

    private func scoreCard(_ current: HRVSnapshot, expired: Bool,
                           palette: SketchPalette) -> some View {
        VStack(spacing: 8) {
            SketchGauge(value: current.relativeLoad, diameter: gaugeSize)
            Label(current.level, systemImage: "waveform.path.ecg")
                .font(.headline)
                .foregroundStyle(palette.loadColor(current.relativeLoad))
                .multilineTextAlignment(.center)
            if expired {
                Label("先前评分已失效", systemImage: "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(palette.peach)
            }
            Text(current.quality)
                .font(.caption2).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .sketchCard(seed: 1, padding: 14, cornerRadius: 20)
    }

    #if os(iOS)
    private func trendCard(_ points: [HRVDailyPoint], palette: SketchPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SketchHeading(title: "近 30 天 HRV 中位数", systemImage: "chart.xyaxis.line", seed: 6)
            Chart(points) { item in
                AreaMark(x: .value("日期", item.day), y: .value("HRV", item.value))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(colors: [palette.peach.opacity(0.3),
                                                             palette.peach.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("日期", item.day), y: .value("HRV", item.value))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(palette.warm)
                PointMark(x: .value("日期", item.day), y: .value("HRV", item.value))
                    .symbolSize(points.count > 14 ? 14 : 36)
                    .foregroundStyle(palette.coral)
            }
            .chartXAxis {
                // 30 daily points: a gridline per week keeps the axis readable.
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, lineCap: .round, dash: [2, 4]))
                        .foregroundStyle(palette.ink)
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, lineCap: .round, dash: [2, 4]))
                        .foregroundStyle(palette.ink)
                    AxisValueLabel()
                }
            }
            .frame(height: 170)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sketchCard(seed: 6)
    }
    #endif

    private var manualHRVSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SketchHeading(title: "手动 HRV 测量指引", systemImage: "waveform.path", seed: 7)
            Text("前往 Apple Watch「正念」→「呼吸」，坐姿完成约 1 分钟练习，再返回 WatchHRV 查看新 HRV 记录。")
                .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sketchCard(seed: 7)
    }

    #if os(watchOS)
    private var liveWorkoutSection: some View {
        let palette = SketchPalette(scheme)
        return VStack(alignment: .leading, spacing: 8) {
            SketchHeading(title: "运动时实时心率", systemImage: "heart.circle", seed: 8)
            Text("运动期间实时采集心率，结束后保存运动记录。")
                .font(.caption2).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(palette.coral)
                    .symbolEffect(.pulse, isActive: workout.isRunning)
                Text(workout.bpm.map { String(format: "%.0f", $0) } ?? "--")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("bpm").font(.caption2).foregroundStyle(.secondary)
            }
            Text(workout.message)
                .font(.caption2).foregroundStyle(.secondary)
            if workout.isBusy { ProgressView().controlSize(.small) }
            Button {
                if workout.isRunning { workout.stop() } else { workout.start() }
            } label: {
                Label(workout.isRunning ? "结束并保存运动" : "开始运动心率", systemImage:
                        workout.isRunning ? "stop.circle" : "play.circle")
            }
            .disabled(workout.isBusy)
            .buttonStyle(SketchButtonStyle(seed: 9, fullWidth: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sketchCard(seed: 8)
    }
    #endif

    private func metric(_ title: String, _ value: String, _ unit: String,
                        date: Date?, now: Date, seed: CGFloat, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title3.weight(.semibold)).monospacedDigit()
                Text(unit).font(.caption2).foregroundStyle(.secondary)
            }
            .minimumScaleFactor(0.65).lineLimit(1)
            if let date {
                Text(age(date, now: now))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let note {
                Text(note).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sketchCard(seed: seed, padding: 10, cornerRadius: 14)
    }

    private func number(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.1f", value)
    }

    private func age(_ date: Date?, now: Date) -> String {
        guard let date else { return "无记录" }
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 60 { return "不到 1 分钟前" }
        if elapsed < 3600 { return "\(Int(elapsed / 60)) 分钟前" }
        if elapsed < 86400 { return "\(Int(elapsed / 3600)) 小时前" }
        return "\(Int(elapsed / 86400)) 天前"
    }
}
