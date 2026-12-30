import Charts
import SwiftUI

/// Free space over time: before and after every logged cleanup, up to now. One dot per day with
/// cleanups; pointing at the chart says what happened that day.
struct FreeSpaceChart: View {
    /// Newest first, as in History.
    var entries: [HistoryEntry]
    var freeNow: Int64
    @State private var reveal: CGFloat = 0
    @State private var picked: Date?

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let gb: Double
    }

    /// A day with cleanups, or now.
    private struct Stop: Identifiable {
        var id: Date { date }
        let date: Date
        let free: Int64
        var cleanups = 0
        var cleaned: Int64 = 0
        var isNow = false
        var gb: Double { Double(free) / 1e9 }
    }

    var body: some View {
        let now = Date()
        let log = entries.reversed().filter { $0.freeBefore > 0 && $0.freeAfter > 0 }
        let points = (log.flatMap { [($0.date.addingTimeInterval(-1), $0.freeBefore), ($0.date, $0.freeAfter)] } + [(now, freeNow)])
            .enumerated().map { Point(id: $0.offset, date: $0.element.0, gb: Double($0.element.1) / 1e9) }
        let days = Dictionary(grouping: log) { Calendar.current.startOfDay(for: $0.date) }.values.map { d in
            Stop(date: d.last!.date, free: d.last!.freeAfter, cleanups: d.count, cleaned: d.reduce(0) { $0 + $1.cleaned })
        }.sorted { $0.date < $1.date }
        let last = Stop(date: now, free: freeNow, isNow: true)
        // The nearest stop, so it stays put while "now" moves on.
        let shown = picked.flatMap { p in
            (days + [last]).min { abs($0.date.timeIntervalSince(p)) < abs($1.date.timeIntervalSince(p)) }
        }
        let start = points.first?.date ?? now
        let axis = Self.axis(from: start, to: now)
        let top = max(points.map(\.gb).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Free space").font(Theme.ui(13, .semibold))
                Spacer()
                Text(Calendar.current.isDate(start, inSameDayAs: now) ? "Today" : "\(Fmt.day(start)) – today")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            Chart {
                ForEach(points) { p in
                    AreaMark(x: .value("Date", p.date), y: .value("Free", p.gb))
                        .foregroundStyle(LinearGradient(colors: [Theme.mint.opacity(0.22), Theme.mint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Date", p.date), y: .value("Free", p.gb))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Theme.mint)
                }
                if days.count <= 40 {
                    ForEach(days) { dot($0) }
                }
                dot(last)
                if let s = shown {
                    RuleMark(x: .value("Date", s.date))
                        .lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Color(hex: 0x3A4060))
                }
            }
            .chartXScale(domain: start...now, range: .plotDimension(startPadding: 8, endPadding: 20))
            .chartYScale(domain: 0...(top * 1.12))
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color(hex: 0x1E2232))
                    AxisValueLabel { if let d = v.as(Double.self) { Text("\(d.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US")))) GB").font(Theme.ui(10)).foregroundStyle(Theme.muted) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: axis.ticks) { v in
                    AxisTick(length: 4, stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color(hex: 0x2A2F42))
                    AxisValueLabel(anchor: .top, collisionResolution: .greedy) {
                        if let d = v.as(Date.self) { Text(axis.format.string(from: d)).font(Theme.ui(10)).foregroundStyle(Theme.muted).fixedSize() }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard case .active(let at) = phase, let frame = proxy.plotFrame,
                                  let date: Date = proxy.value(atX: at.x - g[frame].minX) else { picked = nil; return }
                            picked = date
                        }
                    if let s = shown, let frame = proxy.plotFrame,
                       let x = proxy.position(forX: s.date), let y = proxy.position(forY: s.gb) {
                        // Beside the dot, on the side with room, so it never covers it.
                        let plot = g[frame], left = x > plot.width / 2, above = y > plot.height - 80
                        tip(s)
                            .frame(width: 220, height: 80, alignment: Alignment(horizontal: left ? .trailing : .leading, vertical: above ? .bottom : .top))
                            .offset(x: plot.minX + x + (left ? -232 : 12), y: plot.minY + y + (above ? -92 : 12))
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(minHeight: 220, maxHeight: .infinity)
            .mask(alignment: .leading) {
                GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) }
            }
            .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.6)) { reveal = 1 } }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }

    private func dot(_ s: Stop) -> some ChartContent {
        PointMark(x: .value("Date", s.date), y: .value("Free", s.gb))
            .symbol {
                Circle().fill(Theme.mint).frame(width: 8, height: 8)
                    .padding(2).background(Circle().fill(Theme.card))
            }
    }

    private func tip(_ s: Stop) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(Fmt.gb(s.free)) free").font(Theme.number(13)).foregroundStyle(Theme.text)
            Text(s.isNow ? "Now" : Fmt.day(s.date)).font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
            if !s.isNow {
                Text("\(s.cleanups) cleanup\(s.cleanups == 1 ? "" : "s") · \(Fmt.gb(s.cleaned)) cleaned").font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
            }
        }
        .fixedSize()
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x1C2030)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0x2F3550)))
    }

    /// At most six round points in time to label, and how to write them for the span shown.
    private static func axis(from start: Date, to end: Date) -> (ticks: [Date], format: DateFormatter) {
        let cal = Calendar.current
        let span = end.timeIntervalSince(start)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        var ticks: [Date] = []
        if span < 36 * 3600 {
            let steps: [TimeInterval] = [300, 900, 1800, 3600, 7200, 10800, 21600]
            let step = steps.first { span / $0 <= 5 } ?? 21600
            let day = cal.startOfDay(for: start)
            var t = day.addingTimeInterval((start.timeIntervalSince(day) / step).rounded(.up) * step)
            while t <= end { ticks.append(t); t += step }
            f.dateFormat = "HH:mm"
        } else {
            // Whole days counted back from today, so the newest one is always labelled.
            let step = max(1, Int((span / 86400 / 5).rounded(.up)))
            var t = cal.startOfDay(for: end)
            while t >= start, let earlier = cal.date(byAdding: .day, value: -step, to: t) { ticks.append(t); t = earlier }
            ticks.reverse()
            f.dateFormat = span > 330 * 86400 ? "MMM yyyy" : "MMM d"
        }
        return (ticks, f)
    }
}
