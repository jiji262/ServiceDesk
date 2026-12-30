import SwiftUI

// Command Line Tools ships the State wrapper without the SwiftUI macro plugin.
typealias ViewState<Value> = SwiftUI.State<Value>

extension Color {
    static let sea = Color(nsColor: NSColor(name:nil) { appearance in
        let dark = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        return dark ? NSColor(red:0.34,green:0.86,blue:0.77,alpha:1) :
                      NSColor(red:0.0,green:0.42,blue:0.39,alpha:1)
    })
    static let subtle = Color(nsColor:.separatorColor).opacity(0.6)
    static let paper = Color(nsColor:.textBackgroundColor)
    static let surface = Color(nsColor:.windowBackgroundColor)
}

extension Service {
    var color: Color {
        if reclaimable { return .orange }
        switch kind {
        case .apple: return .secondary
        case .developer: return .indigo
        case .application, .shared, .daemon: return .blue
        case .personal: return job?.timed == true ? .purple : .sea
        }
    }

    var stateColor: Color {
        if !alerts.isEmpty { return suspect ? .orange : .red }
        if running { return .green }
        return job?.timed == true && registration.loaded == true ? .blue : .secondary
    }
    var subtitle: String {
        var fields = [binary]
        if !ports.isEmpty { fields.append(":" + String(ports[0]) + (ports.count > 1 ? " +\(ports.count - 1)" : "")) }
        if let pid { fields.append("PID \(pid)") }
        else if let job { fields.append(job.schedule.tr) }
        return fields.joined(separator:"  ·  ")
    }
}

struct Symbol: View {
    let row: Service
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: row.customIcon.isEmpty ? row.guide.icon : row.customIcon)
            .font(.system(size:size * 0.48, weight:.medium))
            .foregroundStyle(row.color)
            .frame(width:size,height:size)
            .background(row.color.opacity(0.11), in: RoundedRectangle(cornerRadius:size*0.27))
            .accessibilityHidden(true)
    }
}

struct Status: View {
    let row: Service
    let scope: Scope
    private var tint: Color {
        if scope == .residue { return .orange }
        if scope == .observing { return .sea }
        return row.stateColor
    }
    var body: some View {
        HStack(spacing:6) {
            Circle().fill(tint).frame(width:7,height:7)
            Text(scope.isInspection ? scope.inspectionName.tr : row.stateLabel).font(.system(size:12,weight:.medium))
            if !row.alerts.isEmpty { Image(systemName:"exclamationmark.triangle").help(row.alerts.joined(separator:" · ")) }
        }.lineLimit(2).help(row.stateLabel)
    }
}

struct MiniButton: View {
    let icon: String
    let help: String
    let tap: () -> Void
    var body: some View {
        Button(action:tap) {
            Image(systemName:icon).frame(width:22,height:22).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).help(help.tr).accessibilityLabel(help.tr)
    }
}
