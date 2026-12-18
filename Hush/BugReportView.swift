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
    /// Hush's latest crash (last 14 days), kept on the phone by MetricKit.
    @State private var crash = CrashReports.shared.latest()
    /// On by default: the person is already choosing to send a report.
    @State private var includeCrash = true
    private let device = BugReport.DeviceInfo.current

    private var report: BugReport {
        BugReport(whatWentWrong: whatWentWrong, whatWereYouDoing: whatWereYouDoing, device: device,
                  crash: includeCrash ? crash : nil)
    }

    /// "yesterday", "3 days ago", …
    private func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.dateTimeStyle = .named
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: Date())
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
                Text(includeCrash && crash != nil
                     ? "Only what you write, these three details and the crash details below are sent. No messages, posts, cookies, screenshots or account information."
                     : "Only what you write and these three details are sent. No messages, posts, cookies, screenshots or account information.")
            }

            if let crash = crash {
                Section {
                    Toggle("Include crash details from \(relative(crash.date))", isOn: $includeCrash)
                } footer: {
                    Text("Crash details are technical lines from Hush only. Nothing from Instagram.")
                }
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
            if mailSent {
                reportHandedOff()
                showThanks = true
            }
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
            openURL(report.githubIssueURL()) { accepted in
                if accepted { reportHandedOff() }
            }
        }
    }

    /// Once crash details have gone with a report, forget them so the same
    /// crash isn't sent twice.
    private func reportHandedOff() {
        guard includeCrash, crash != nil else { return }
        CrashReports.shared.clear()
        crash = nil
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
