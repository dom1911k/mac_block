import SwiftUI
import IntentCore

/// The small timer at the top right while a door is open.
struct CornerView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TestBanner(model: model, small: true)
            if let o = model.status?.open {
                HStack(alignment: .firstTextBaseline) {
                    Text(o.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer()
                    if o.paused { Text("paused").font(.system(size: 11)).foregroundColor(Look.soft) }
                    Text(countdown(o.remaining)).font(.system(size: 22, weight: .semibold).monospacedDigit())
                }
                if let p = o.purpose, !p.isEmpty { Text(p).font(.system(size: 11)).foregroundColor(Look.soft).lineLimit(2) }
                goOn(o)
                if let s = o.idleEndsIn { Text("Still there? This closes in \(s) s. Move the mouse to stay.").font(.system(size: 12, weight: .medium)) }
                waiting
                ClosedApps(model: model, apps: model.status?.closedApps ?? [], small: true)
                if model.showsMissing { missing }
                MessageLine(model: model, size: 11)
                HStack(spacing: 6) {
                    if o.door != "urgent" {
                        Button("I need this now") { model.urgent() }.buttonStyle(Soft(strong: true, color: Look.urgent, small: true))
                    }
                    if o.door != "maintenance" { Button("Not loading?") { model.toggleMissing() }.buttonStyle(Soft(strong: model.showsMissing, small: true)) }
                    Spacer(minLength: 0)
                    Button("Done") { model.send(IPCRequest("end")) }.buttonStyle(Soft(small: true))
                }.disabled(model.busy)
            }
        }
        .foregroundColor(.white)
        .padding(12)
        .frame(width: 300)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.12).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.status?.open?.warning == true ? Look.accent : Color.white.opacity(0.12), lineWidth: 1))
    }

    /// One tap in the last two minutes.
    @ViewBuilder private func goOn(_ o: Status.Open) -> some View {
        if let s = o.renewsIn {
            Text("Goes on in \(s) s").font(.system(size: 12, weight: .medium))
        } else if let w = o.renewWait {
            Button { model.send(IPCRequest("renew")) } label: { Text(w == 0 ? "Go on" : "Go on \(waitText(w))").frame(maxWidth: .infinity) }
                .buttonStyle(Soft(strong: true)).disabled(model.busy)
        }
    }

    @ViewBuilder private var waiting: some View {
        if let w = model.status?.waiting {
            HStack {
                Text(w.readyIn > 0 ? "\(w.name) in \(countdown(w.readyIn))" : "\(w.name) is ready").font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                if w.needsTap && w.readyIn == 0 { Button("Open") { model.send(IPCRequest("confirm")) }.buttonStyle(Soft(strong: true, small: true)) }
                Button("Cancel") { model.send(IPCRequest("cancel")) }.buttonStyle(Soft(small: true))
            }
        }
    }

    @ViewBuilder private var missing: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let p = model.page, !p.refused.isEmpty {
                Text("Refused just now. Add what this page needs, then load it again.").font(.system(size: 11)).foregroundColor(Look.soft)
                RefusedList(model: model, page: p, small: true)
            } else { Text("Nothing was refused in the last 10 minutes.").font(.system(size: 11)).foregroundColor(Look.soft) }
        }
    }
}
