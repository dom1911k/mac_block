import SwiftUI
import IntentCore

/// Everything personal. Stricter counts at once, looser after 24 hours while lock-down is on.
struct MyPageView: View {
    @ObservedObject var model: AppModel
    @State private var document = ""
    @State private var site = ""
    @State private var target = "everywhere"
    @State private var ext = ""
    @State private var appSearch = ""
    @State private var programs: [Status.Choice] = []
    @State private var asks = ""   // "lockdown_on" or "uninstall", while the password is asked

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("My page").font(.system(size: 26, weight: .semibold)).foregroundColor(.white)
            MessageLine(model: model)
            if let p = model.page {
                refused(p)
                sites(p)
                apps(p)
                extensions(p)
                documentCard(p)
                lockdown(p)
                uninstall
            } else { Text("One moment…").foregroundColor(Look.soft) }
        }
        .onAppear {
            DispatchQueue.global().async {
                let found = AppModel.installedPrograms()
                DispatchQueue.main.async { programs = found }
            }
        }
    }

    private func title(_ t: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 16, weight: .medium))
            Text(detail).font(.system(size: 12)).foregroundColor(Look.soft).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func row(_ e: MyPage.Entry, _ waiting: String = "opens in", remove: (() -> Void)?) -> some View {
        HStack {
            Text(e.name).font(.system(size: 13)).lineLimit(1)
            if let s = e.opensIn { Text("\(waiting) \(spoken(s))").font(.system(size: 11)).foregroundColor(Look.soft) }
            Spacer()
            if let remove { Button("Remove", action: remove).buttonStyle(Soft(small: true)).disabled(model.busy) }
        }
    }

    @ViewBuilder private func refused(_ p: MyPage) -> some View {
        if !p.refused.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    title("Refused just now", "Sites the last door asked for in the last 10 minutes.")
                    RefusedList(model: model, page: p)
                }
            }
        }
    }

    private func sites(_ p: MyPage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                title("Sites", "Paste an address and choose where it opens. The aimless list and the category filter can't be opened here.")
                Field(prompt: "example.com", text: $site) { addSite() }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(p.groups) { g in
                        Button { target = g.id } label: { Text(g.name).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity) }
                            .buttonStyle(Soft(strong: target == g.id, small: true))
                    }
                }
                Button(target == "closed" ? "Close this site" : "Add") { addSite() }.buttonStyle(Soft(strong: true)).disabled(site.isEmpty || model.busy)
                ForEach(p.groups.filter { !$0.sites.isEmpty }) { g in
                    Text(g.name).font(.system(size: 12, weight: .semibold)).foregroundColor(Look.soft).padding(.top, 4)
                    ForEach(g.sites) { e in
                        row(e) { model.change(IPCRequest("site_remove", place: g.id, id: e.id)) }
                    }
                }
            }
        }
    }
    private func addSite() {
        guard !site.isEmpty else { return }
        model.change(IPCRequest("site_add", text: site, place: target)) { if $0.ok { site = "" } }
    }

    private func apps(_ p: MyPage) -> some View {
        let have = Set(p.apps.map(\.id))
        let found = programs.filter { !have.contains($0.id) && $0.name.localizedCaseInsensitiveContains(appSearch) }.prefix(8)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                title("Programs", "Allowed all the time. Everything that comes with macOS is allowed already, and Anki too.")
                ForEach(p.apps) { e in row(e) { model.change(IPCRequest("app_remove", id: e.id)) } }
                Field(prompt: "Add a program: type its name", text: $appSearch)
                if !appSearch.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(Array(found)) { a in
                            Button { model.change(IPCRequest("app_add", text: a.name, id: a.id)) { if $0.ok { appSearch = "" } } } label: {
                                Text(a.name).lineLimit(1).frame(maxWidth: .infinity)
                            }.buttonStyle(Soft(small: true))
                        }
                    }
                    if found.isEmpty { Text("Nothing found.").font(.system(size: 12)).foregroundColor(Look.soft) }
                }
            }
        }
    }

    private func extensions(_ p: MyPage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                title("Chrome extensions", "Only these can be installed. Copy the link of the extension's page in the Chrome Web Store and paste it here.")
                ForEach(p.extensions) { e in row(e) { model.change(IPCRequest("extension_remove", id: e.id)) } }
                HStack {
                    Field(prompt: "https://chromewebstore.google.com/detail/…", text: $ext) { addExtension() }
                    Button("Allow") { addExtension() }.buttonStyle(Soft(strong: true)).disabled(ext.isEmpty || model.busy)
                }
            }
        }
    }
    private func addExtension() { model.change(IPCRequest("extension_add", text: ext)) { if $0.ok { ext = "" } } }

    private func documentCard(_ p: MyPage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                title("My document", "Gets its own button next to Mail, Docs and Sheets. The link stays on this Mac.")
                if let d = p.document {
                    row(.init(id: "document", name: d, opensIn: nil)) { model.change(IPCRequest("document_set", text: "")) }
                } else {
                    HStack {
                        Field(prompt: "https://docs.google.com/…", text: $document) { setDocument() }
                        Button("Save") { setDocument() }.buttonStyle(Soft(strong: true)).disabled(document.isEmpty || model.busy)
                    }
                }
            }
        }
    }
    private func setDocument() { model.change(IPCRequest("document_set", text: document)) { if $0.ok { document = "" } } }

    private func lockdown(_ p: MyPage) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                title("Lock-down", "While it's on, looser changes wait 24 hours, and so does removing Intent Mode. Emergency off keeps working. Leave it off for the first two weeks.")
                if p.updateRules > 0, let s = p.updateRulesIn {
                    Text("\(p.updateRules) looser \(p.updateRules == 1 ? "rule" : "rules") from an update: the next in \(spoken(s)).").font(.system(size: 12)).foregroundColor(Look.soft)
                }
                if model.status?.lockdown == true {
                    if let s = model.status?.lockdownEndsIn {
                        HStack {
                            Text("Ends in \(spoken(s)).").font(.system(size: 13))
                            Button("Keep it on") { model.change(IPCRequest("lockdown_keep")) }.buttonStyle(Soft(strong: true))
                        }
                    } else { Button("Turn off, after 24 hours") { model.change(IPCRequest("lockdown_off")) }.buttonStyle(Soft()) }
                } else if model.status?.testEndsIn == nil {
                    if asks == "lockdown_on" { AdminFields(model: model, button: "Turn lock-down on", cmd: "lockdown_on") }
                    else { Button("Turn on…") { asks = "lockdown_on" }.buttonStyle(Soft()) }
                }
            }
        }
    }

    private var uninstall: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                title("Remove Intent Mode", model.status?.lockdown == true ? "Lock-down is on, so this takes 24 hours." : "Takes effect at once.")
                if let s = model.status?.uninstallIn {
                    HStack {
                        Text("Removed in \(spoken(s)).").font(.system(size: 13))
                        Button("Keep Intent Mode") { model.change(IPCRequest("uninstall_cancel")) }.buttonStyle(Soft(strong: true))
                    }
                } else if asks == "uninstall" { AdminFields(model: model, button: "Remove", cmd: "uninstall") }
                else { Button("Remove…") { asks = "uninstall" }.buttonStyle(Soft()) }
            }
        }
    }
}

/// Refused names with one tap each, on "My page" and in the corner.
struct RefusedList: View {
    @ObservedObject var model: AppModel
    let page: MyPage
    var small = false
    var body: some View {
        ForEach(page.refused.prefix(small ? 6 : 20), id: \.self) { site in
            HStack(spacing: 6) {
                Text(site).font(.system(size: small ? 11 : 13)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if let door = page.refusedDoor {
                    Button(small ? "Add here" : "Add to \(page.refusedDoorName ?? "")") { add(site, door) }.buttonStyle(Soft(small: true))
                }
                Button("Everywhere") { add(site, "everywhere") }.buttonStyle(Soft(small: true))
            }.disabled(model.busy)
        }
    }
    private func add(_ site: String, _ target: String) { model.change(IPCRequest("site_add", text: site, place: target)) }
}
