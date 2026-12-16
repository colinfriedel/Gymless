import ContactsUI
import MessageUI
import SwiftUI

enum DeleteAccountText {
    static let message = "Your profile, photo, username, friend requests and kudos are deleted from iCloud and your friends list is cleared, so friends can no longer see you. Your own workout history stays on this phone. This can't be undone."
}

extension Friends {
    /// Set once Gymless is on the App Store, so invites include a download link.
    static let appStoreLink: String? = "https://apps.apple.com/app/id6843194548"

    func inviteMessage(code: String?) -> String {
        var lines = ["Let's keep each other on track in Gymless!"]
        if let u = myUsername { lines.append("Add me: @\(u)") }
        if let code {
            lines.append("Or enter my code \(code) in Gymless → Friends → Add friends, or tap: gymless://add/\(code)")
        }
        if let link = Self.appStoreLink { lines.append("Get Gymless: \(link)") }
        return lines.joined(separator: "\n\n")
    }
}

// MARK: - Username

/// "@" text field that checks availability as you type.
struct UsernameField: View {
    @Environment(Friends.self) private var friends
    @Binding var text: String
    @Binding var isOK: Bool
    @State private var status: Friends.UsernameStatus?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text("@").foregroundStyle(.secondary)
                TextField("username", text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .onChange(of: text) { _, new in
                        let n = new.lowercased().filter { !$0.isWhitespace && $0 != "@" }
                        if n != new { text = n }
                    }
                icon
            }
            if let line = statusLine {
                Text(line.text).font(.caption).foregroundStyle(line.color)
            }
        }
        .task(id: text) {
            isOK = false
            status = nil
            guard !text.isEmpty else { return }
            if let problem = NameRules.usernameProblem(NameRules.normalizeUsername(text)) {
                status = .invalid(problem.message)
                return
            }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let result = await friends.usernameStatus(text)
            guard !Task.isCancelled else { return }
            status = result
            isOK = result == .available || result == .yours
        }
    }

    @ViewBuilder private var icon: some View {
        switch status {
        case .available?, .yours?: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.done)
        case .taken?, .invalid?: Image(systemName: "xmark.circle.fill").foregroundStyle(.orange)
        case .unknown?: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case nil: if !text.isEmpty { ProgressView() }
        }
    }

    private var statusLine: (text: String, color: Color)? {
        switch status {
        case .available?: return ("@\(text) is available", Theme.done)
        case .yours?: return ("This is your username", Theme.done)
        case .taken?: return ("@\(text) is taken", .orange)
        case .invalid(let m)?: return (m, .orange)
        case .unknown(let m)?: return (m, .orange)
        case nil: return nil
        }
    }
}

struct UsernameSheet: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isOK = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    UsernameField(text: $text, isOK: $isOK)
                } footer: {
                    Text("Friends can search your exact username to send you a friend request. 3–20 letters, numbers, _ or .")
                }
                if let error { Text(error).foregroundStyle(.orange) }
            }
            .navigationTitle("Username")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!isOK || saving || text == friends.myUsername)
                }
            }
            .onAppear { text = friends.myUsername ?? "" }
        }
    }

    private func save() {
        saving = true
        Task {
            error = await friends.claimUsername(text)
            saving = false
            if error == nil {
                await friends.publishNow(store: store)
                dismiss()
            }
        }
    }
}

// MARK: - Requests and people

struct PersonLabel: View {
    let card: PersonCard

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: card.name, profileID: nil, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.name).font(.headline).lineLimit(1)
                if let u = card.username {
                    Text("@\(u)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

/// An incoming request with Accept and Decline.
struct RequestRow: View {
    @Environment(Friends.self) private var friends
    let card: PersonCard
    let onError: (String) -> Void
    @State private var working = false

    var body: some View {
        HStack {
            PersonLabel(card: card)
            Spacer(minLength: 8)
            Button("Decline") { friends.decline(card) }
                .buttonStyle(.bordered)
            Button("Accept") {
                working = true
                Task {
                    if let e = await friends.accept(card) { onError(e) }
                    working = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(working)
        }
        .font(.subheadline)
        .controlSize(.small)
    }
}

/// A search result with the right button for how you're connected.
struct PersonRow: View {
    @Environment(Friends.self) private var friends
    let card: PersonCard
    let onError: (String) -> Void
    @State private var working = false

    var body: some View {
        HStack {
            PersonLabel(card: card)
            Spacer(minLength: 8)
            switch friends.relation(to: card.id) {
            case .me:
                Text("You").foregroundStyle(.secondary)
            case .friend:
                Label("Friends", systemImage: "checkmark").foregroundStyle(Theme.done)
            case .requested:
                Text("Requested").foregroundStyle(.secondary)
            case .incoming:
                Button("Accept") { act() }.buttonStyle(.borderedProminent).disabled(working)
            case .none:
                Button("Add") { act() }
                    .buttonStyle(.borderedProminent).disabled(working)
            }
        }
        .font(.subheadline)
        .controlSize(.small)
    }

    private func act() {
        working = true
        Task {
            if let e = await friends.sendRequest(to: card) { onError(e) }
            working = false
        }
    }
}

// MARK: - Add friends

struct AddFriendsView: View {
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [PersonCard] = []
    @State private var searchError: String?
    @State private var searching = false
    @State private var message: String?
    @State private var showInvite = false
    @State private var showEnterCode = false
    @State private var codeText = ""

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                if trimmed.count >= 2 {
                    Section("Results") {
                        if results.isEmpty {
                            if searching {
                                HStack { Spacer(); ProgressView(); Spacer() }
                            } else {
                                Text(searchError ?? "No one found. Check the username, or invite them below.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ForEach(results) { PersonRow(card: $0) { message = $0 } }
                    }
                } else {
                    if !friends.incoming.isEmpty {
                        Section("Friend requests") {
                            ForEach(friends.incoming) { RequestRow(card: $0) { message = $0 } }
                        }
                    }
                    let sent = friends.outgoing.values.sorted { $0.name < $1.name }
                    if !sent.isEmpty {
                        Section {
                            ForEach(sent) { card in
                                PersonRow(card: card) { message = $0 }
                                    .swipeActions {
                                        Button("Cancel request", role: .destructive) {
                                            Task { await friends.cancelRequest(to: card.id) }
                                        }
                                    }
                            }
                        } header: {
                            Text("Sent requests")
                        } footer: {
                            Text("Swipe left on a request to cancel it.")
                        }
                    }
                }

                Section {
                    Button("Invite from Contacts", systemImage: "person.crop.circle.badge.plus") { inviteFromContacts() }
                    Button("Share an invite code", systemImage: "square.and.arrow.up") { showInvite = true }
                    Button("Enter a code", systemImage: "keyboard") { codeText = ""; showEnterCode = true }
                } header: {
                    Text("Invite")
                } footer: {
                    if let u = friends.myUsername {
                        Text("Your username is @\(u). Friends who enter your invite code are added right away, no request needed.")
                    } else {
                        Text("Friends who enter your invite code are added right away, no request needed.")
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Username or name")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .task(id: trimmed) { await runSearch() }
            .navigationTitle("Add friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $showInvite) { InviteSheet().presentationDetents([.medium, .large]) }
            .alert("Enter a friend's code", isPresented: $showEnterCode) {
                TextField("ABC123", text: $codeText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Add friend") { redeem(codeText) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Ask your friend for the code from Add friends → Share an invite code.")
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func runSearch() async {
        let text = trimmed
        guard text.count >= 2 else {
            results = []
            searchError = nil
            return
        }
        searching = true
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let (found, error) = await friends.search(text)
        guard !Task.isCancelled else { return }
        results = found
        searchError = error
        searching = false
    }

    private func redeem(_ code: String) {
        Task {
            if let error = await friends.redeem(code) { message = error }
            else { message = "Friend added! They'll see you too." }
        }
    }

    private func inviteFromContacts() {
        Task {
            let code = await friends.inviteCode()
            guard code != nil || friends.myUsername != nil else {
                message = friends.lastError ?? "Couldn't create an invite. Try again."
                return
            }
            ContactInviter.shared.start(message: friends.inviteMessage(code: code))
        }
    }
}

// MARK: - Contacts

/// Pick a contact, then send them an invite by Messages or Mail. Uses the system contact picker,
/// so Gymless never gets access to your contacts and nothing is uploaded.
@MainActor
final class ContactInviter: NSObject, CNContactPickerDelegate, MFMessageComposeViewControllerDelegate,
    MFMailComposeViewControllerDelegate {
    static let shared = ContactInviter()
    private var message = ""

    func start(message: String) {
        self.message = message
        let picker = CNContactPickerViewController()
        picker.delegate = self
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey, CNContactEmailAddressesKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0 OR emailAddresses.@count > 0")
        // One phone number and no email: picking the contact is enough. Otherwise pick which number or email.
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1 AND emailAddresses.@count == 0")
        Self.top()?.present(picker, animated: true)
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let phone = contact.phoneNumbers.first?.value.stringValue
        MainActor.assumeIsolated { self.send(phone: phone, email: nil) }
    }

    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
        let phone = (property.value as? CNPhoneNumber)?.stringValue
        let email = property.value as? String
        MainActor.assumeIsolated { self.send(phone: phone, email: phone == nil ? email : nil) }
    }

    private func send(phone: String?, email: String?) {
        // The picker dismisses itself; wait for it before showing the next screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            guard let top = Self.top() else { return }
            if let phone, MFMessageComposeViewController.canSendText() {
                let vc = MFMessageComposeViewController()
                vc.recipients = [phone]
                vc.body = message
                vc.messageComposeDelegate = self
                top.present(vc, animated: true)
            } else if let email, MFMailComposeViewController.canSendMail() {
                let vc = MFMailComposeViewController()
                vc.setToRecipients([email])
                vc.setSubject("Join me on Gymless")
                vc.setMessageBody(message, isHTML: false)
                vc.mailComposeDelegate = self
                top.present(vc, animated: true)
            } else {
                top.present(UIActivityViewController(activityItems: [message], applicationActivities: nil), animated: true)
            }
        }
    }

    nonisolated func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                                  didFinishWith result: MessageComposeResult) {
        MainActor.assumeIsolated { controller.dismiss(animated: true) }
    }

    nonisolated func mailComposeController(_ controller: MFMailComposeViewController,
                                           didFinishWith result: MFMailComposeResult, error: Error?) {
        MainActor.assumeIsolated { controller.dismiss(animated: true) }
    }

    private static func top() -> UIViewController? {
        let root = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        var top = root
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
