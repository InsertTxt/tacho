import Foundation
import IOKit
import SwiftUI

/// Last je Kern und der GPU für das Kernraster. Misst nur, solange das Raster sichtbar ist.
@MainActor
final class CoreMonitor: ObservableObject {
    struct Series: Identifiable {
        let id: Int
        var values: [Double] = []
        var current: Double { values.last ?? 0 }
        var average: Double { values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count) }
    }

    static let interval: TimeInterval = 2
    /// 60 Sekunden Verlauf je Kern.
    static let capacity = 31

    @Published private(set) var performance: [Series] = []
    @Published private(set) var efficiency: [Series] = []
    @Published private(set) var gpu: Series?
    /// Bezeichnung der schnellen Kerne laut System („Super“ oder „Performance“).
    let performanceTitle: String

    private var timer: Timer?
    private var last: [(busy: UInt64, total: UInt64)] = []
    private var kinds: [Bool] = []   // true = Effizienzkern, je CPU-Nummer
    private let host = mach_host_self()

    init() {
        if let name = Self.sysctlString("hw.perflevel0.name") {
            performanceTitle = switch name {
            case "Performance": tr("Leistungskerne", "Performance cores")
            default: tr("\(name)-Kerne", "\(name) cores")
            }
        } else {
            // Intel-Macs haben keine P/E-Kernarten; alle Kerne landen in einer Gruppe.
            performanceTitle = tr("Kerne", "Cores")
        }
    }

    func start() {
        guard timer == nil else { return }
        sample()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        last = []
        performance = []
        efficiency = []
        gpu = nil
    }

    private func sample() {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        let cpus = Int(count)
        if kinds.count != cpus { kinds = Self.clusterKinds(count: cpus) }

        var ticks: [(busy: UInt64, total: UInt64)] = []
        var loads: [Double] = []
        for cpu in 0..<cpus {
            let base = cpu * Int(CPU_STATE_MAX)
            func state(_ index: Int32) -> UInt64 { UInt64(UInt32(bitPattern: info[base + Int(index)])) }
            let busy = state(CPU_STATE_USER) + state(CPU_STATE_SYSTEM) + state(CPU_STATE_NICE)
            let total = busy + state(CPU_STATE_IDLE)
            ticks.append((busy, total))
            if cpu < last.count, total > last[cpu].total, busy >= last[cpu].busy {
                loads.append(min(1, Double(busy - last[cpu].busy) / Double(total - last[cpu].total)))
            } else {
                loads.append(-1)   // erster Wert oder Zählerüberlauf
            }
        }
        last = ticks
        guard !loads.contains(-1) else { return }

        var nextPerformance = performance
        var nextEfficiency = efficiency
        if nextPerformance.isEmpty && nextEfficiency.isEmpty {
            for cpu in 0..<cpus {
                if kinds[cpu] { nextEfficiency.append(Series(id: cpu)) } else { nextPerformance.append(Series(id: cpu)) }
            }
        }
        func push(_ series: inout [Series]) {
            for index in series.indices {
                series[index].values.append(loads[series[index].id])
                if series[index].values.count > Self.capacity { series[index].values.removeFirst() }
            }
        }
        push(&nextPerformance)
        push(&nextEfficiency)
        performance = nextPerformance
        efficiency = nextEfficiency

        if let value = Self.gpuUtilization() {
            var series = gpu ?? Series(id: -1)
            series.values.append(value)
            if series.values.count > Self.capacity { series.values.removeFirst() }
            gpu = series
        }
    }

    /// Deutung der letzten 60 Sekunden in einem Satz.
    var reading: String {
        let all = performance + efficiency
        guard let samples = all.first?.values.count, samples >= 3 else { return tr("Wird gemessen …", "Measuring…") }
        func mean(_ series: [Series]) -> Double {
            series.isEmpty ? 0 : series.reduce(0) { $0 + $1.average } / Double(series.count)
        }
        let total = mean(all)
        let fast = mean(performance)
        let slow = mean(efficiency)
        let busiest = all.max { $0.average < $1.average }
        let rest = mean(all.filter { $0.id != busiest?.id })
        if total >= 0.9 {
            return tr("Alle Kerne sind ausgelastet. Neue Aufgaben müssen warten, deshalb reagiert der Mac langsamer.",
                      "All cores are busy. New tasks have to wait, so the Mac responds more slowly.")
        }
        if let busiest, busiest.average >= 0.85, rest < 0.25 {
            return tr("Ein Kern trägt fast die ganze Last. Das deutet auf einen einzelnen Prozess hin, "
                        + "der nicht parallel rechnet.",
                      "One core carries almost all the load. That points to a single process "
                        + "that doesn't run in parallel.")
        }
        if fast >= 0.6 {
            return tr("Die \(performanceTitle) arbeiten. Das ist typisch für rechenintensive Arbeit im Vordergrund.",
                      "The \(performanceTitle.lowercased()) are working. That's typical for demanding work "
                        + "in the foreground.")
        }
        if slow >= 0.6, fast < 0.3 {
            return tr("Vor allem die Effizienzkerne arbeiten. Das ist typisch für Hintergrundarbeit "
                        + "wie Indizierung oder Backups.",
                      "Mostly the efficiency cores are working. That's typical for background work "
                        + "like indexing or backups.")
        }
        if total < 0.15 { return tr("Die Kerne sind kaum ausgelastet.", "The cores are barely in use.") }
        return tr("Die Last ist über die Kerne verteilt.", "The load is spread across the cores.")
    }

    /// Kernart je CPU-Nummer aus dem Gerätebaum („cluster-type“ E oder P).
    private static func clusterKinds(count: Int) -> [Bool] {
        var result = [Bool?](repeating: nil, count: count)
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        if cpus != 0 {
            var iterator: io_iterator_t = 0
            if IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS {
                while case let entry = IOIteratorNext(iterator), entry != 0 {
                    func property(_ key: String) -> Any? {
                        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
                            .takeRetainedValue()
                    }
                    if let id = (property("logical-cpu-id") as? NSNumber)?.intValue, id >= 0, id < count,
                       let type = (property("cluster-type") as? Data)?.first {
                        result[id] = type == UInt8(ascii: "E")
                    }
                    IOObjectRelease(entry)
                }
                IOObjectRelease(iterator)
            }
            IOObjectRelease(cpus)
        }
        // Rückfall: Apple Silicon nummeriert die Effizienzkerne zuerst.
        let efficiency = sysctlInt("hw.perflevel1.logicalcpu") ?? 0
        return result.enumerated().map { $1 ?? ($0 < efficiency) }
    }

    private static func gpuUtilization() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
                                                          kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
              let value = (stats["Device Utilization %"] as? NSNumber)?.doubleValue else { return nil }
        return min(max(value / 100, 0), 1)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? Int(value) : nil
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

private func corePercent(_ value: Double) -> String {
    "\(Int((value * 100).rounded()))\(percentSign)"
}

/// Kernraster: ein Feld je Kern, gruppiert nach Kernart, dazu die GPU. Jedes Feld zeigt
/// die Last der letzten 60 Sekunden als Fläche; die rechte Kante ist der aktuelle Wert.
/// Für die Spalte von 320 pt: Prozentwerte je Gruppe, der Einzelwert beim Überfahren.
struct CoreGridSection: View {
    @ObservedObject var monitor: CoreMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(tr("Kerne", "Cores")).font(.callout.weight(.semibold))
                Text(tr("letzte 60 Sekunden", "last 60 seconds")).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 10) {
                CoreGroup(title: monitor.performanceTitle, series: monitor.performance)
                    .layoutPriority(Double(monitor.performance.count))
                CoreGroup(title: tr("Effizienzkerne", "Efficiency cores"), series: monitor.efficiency)
                    .layoutPriority(Double(monitor.efficiency.count))
                if let gpu = monitor.gpu {
                    CoreGroup(title: tr("GPU", "GPU"), series: [gpu])
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(minHeight: 82, alignment: .top)
            Text(monitor.reading)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
    }
}

private struct CoreGroup: View {
    let title: String
    let series: [CoreMonitor.Series]

    private var average: Double {
        series.isEmpty ? 0 : series.reduce(0) { $0 + $1.current } / Double(series.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).lineLimit(1)
                Text(series.isEmpty ? "–" : (series.count > 1 ? tr("Ø\u{00A0}", "Avg\u{00A0}") : "") + corePercent(average))
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .monospacedDigit()
            HStack(spacing: 3) {
                ForEach(series) { CoreCell(values: $0.values) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(series.map { corePercent($0.current) }.joined(separator: ", "))
    }
}

private struct CoreCell: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            let shape = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4)
            context.fill(shape, with: .color(.primary.opacity(0.07)))
            guard values.count > 1 else { return }
            context.clip(to: shape)
            // Rechtsbündig: Ein noch kurzer Verlauf wächst von rechts herein.
            let step = size.width / CGFloat(CoreMonitor.capacity - 1)
            let offset = size.width - step * CGFloat(values.count - 1)
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: offset + step * CGFloat(index), y: size.height * (1 - CGFloat(value)))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: offset, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(.primary.opacity(0.22)))
            context.stroke(line, with: .color(.primary.opacity(0.55)), lineWidth: 1)
        }
        .frame(minWidth: 22, idealWidth: 26, maxWidth: 30)
        .frame(height: 44)
        .help(values.last.map(corePercent) ?? "–")
    }
}
