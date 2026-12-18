import SwiftUI
import MessageUI

/// Settings > Report a bug. Bugs only; it says exactly what is sent.
struct BugReportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var whatWentWrong = ""
    @State private var whatWereYouDoing = ""
    @State private var showMail = false
    @State private var showThanks = false
    @State private var mailSent = false
    private let device = BugReport.DeviceInfo.current

    private var report: BugReport {
        BugReport(whatWentWrong: whatWentWrong, whatWereYouDoing: whatWereYouDoing, device: device)
    }

    /// Email when an address is set and Mail is set up; otherwise GitHub.
    private var mailAddress: String? {
        guard let address = BugReport.supportEmail, MFMailComposeViewController.canSendMail() else { return nil }
        return address
    }

    var body: some View {
        Form {
            Section {
                TextField("Describe the problem", text: $whatWentWrong, axis: .vertical)
                    .lineLimit(4...10)
            } header: {
                Text("What went wrong?")
            }

            Section {
                TextField("For example, opening a chat", text: $whatWereYouDoing, axis: .vertical)
                    .lineLimit(2...6)
            } header: {
                Text("What were you doing? (optional)")
            }

            Section {
                infoRow("App version", "\(device.appVersion) (build \(device.build))")
                infoRow("iOS version", device.systemVersion)
                infoRow("iPhone model", device.model)
            } header: {
                Text("Sent with your report")
            } footer: {
                Text("Only what you write and these three details are sent. No messages, posts, cookies, screenshots or account information.")
            }

            Section {
                Button {
                    send()
                } label: {
                    Text(mailAddress == nil ? "Continue on GitHub" : "Send report")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!report.canSend)
            } footer: {
                if mailAddress == nil {
                    Text("This opens a new issue on GitHub with your report filled in. Issues on GitHub are public, and posting one needs a GitHub account. You can review it before you post.")
                }
            }
        }
        .navigationTitle("Report a bug")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showMail, onDismiss: {
            // Thank the user only after the composer has fully gone.
            if mailSent { showThanks = true }
        }) {
            if let address = mailAddress {
                MailComposer(to: address, subject: report.title, body: report.body) { sent in
                    mailSent = sent
                    showMail = false
                }
                .ignoresSafeArea()
            }
        }
        .alert("Thanks for the report", isPresented: $showThanks) {
            Button("OK") { dismiss() }
        } message: {
            Text("It helps make Hush better.")
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func send() {
        guard report.canSend else { return }
        if mailAddress != nil {
            mailSent = false
            showMail = true
        } else {
            openURL(report.githubIssueURL())
        }
    }
}

/// The system mail composer, pre-filled. Calls `onFinish(true)` once the mail is sent.
private struct MailComposer: UIViewControllerRepresentable {
    let to: String
    let subject: String
    let body: String
    let onFinish: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients([to])
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void
        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish(result == .sent)
        }
    }
}
