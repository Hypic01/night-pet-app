// The morning report card that pops up above the cat when the screens wake after a night.
// Look is a placeholder until the report gets its own pick board.
import SwiftUI

struct MorningView: View {
    let report: NightReport; let icon: NSImage; let night: Int; let close: () -> Void
    let bg = Color(red: 0x1F / 255, green: 0x1E / 255, blue: 0x1D / 255)
    let fg = Color(red: 0xE8 / 255, green: 0xE4 / 255, blue: 0xDC / 255)
    let soft = Color(red: 0xA8 / 255, green: 0xA2 / 255, blue: 0x98 / 255)
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(nsImage: icon).interpolation(.none).resizable().aspectRatio(contentMode: .fit).frame(width: 44, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Good morning").font(.system(size: 15, weight: .medium))
                    Text("You slept \(report.slept). Night \(night) together.").font(.system(size: 12)).foregroundColor(soft)
                }
            }
            if report.projects.isEmpty {
                Text("Quiet night. No AI work while you slept.").font(.system(size: 13))
            } else {
                Text(report.projects.count == 1 ? "While you slept, AI took \(report.actions) steps in 1 project." : "While you slept, AI took \(report.actions) steps in \(report.projects.count) projects.")
                    .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(report.projects.prefix(5).enumerated()), id: \.offset) { _, p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.system(size: 13, weight: .medium))
                            Text(report.detail(p)).font(.system(size: 12)).foregroundColor(soft)
                            if let c = p.commits.first { Text("Last commit: \(c)").font(.system(size: 12)).foregroundColor(soft).lineLimit(1) }
                        }
                    }
                    if report.projects.count > 5 { Text("And \(report.projects.count - 5) more").font(.system(size: 12)).foregroundColor(soft) }
                }
            }
            HStack { Spacer(); Button("Got it", action: close).keyboardShortcut(.defaultAction) }
        }
        .padding(16).frame(width: 320, alignment: .leading)
        .foregroundColor(fg)
        .background(RoundedRectangle(cornerRadius: 12).fill(bg))
    }
}
