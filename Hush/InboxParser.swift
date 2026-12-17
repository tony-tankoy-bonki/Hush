import Foundation

/// One DM conversation as read from Instagram's web inbox.
struct DMThread: Equatable {
    let threadID: String
    let title: String          // group name, or the other person's username
    let lastItemID: String
    let lastSenderID: String
    let lastItemType: String   // "text", "clip" (reel), "media_share" (post), "xma_*", ...
    let lastText: String?
    let isUnread: Bool
    var isMuted: Bool = false   // muted in Instagram: never alert
}

struct Inbox: Equatable {
    let viewerID: String
    let threads: [DMThread]
    var unreadCount: Int { threads.filter(\.isUnread).count }
}

/// Parses the JSON from https://www.instagram.com/api/v1/direct_v2/inbox/.
/// GUESS: field names follow the web app's current responses and may change; anything
/// missing makes that thread count as read rather than crash.
enum InboxParser {
    static func parse(_ data: Data) -> Inbox? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let inbox = root["inbox"] as? [String: Any],
              let rawThreads = inbox["threads"] as? [[String: Any]] else { return nil }
        let viewerID = idString((root["viewer"] as? [String: Any])?["pk"])
            ?? idString((root["viewer"] as? [String: Any])?["pk_id"]) ?? ""

        let threads: [DMThread] = rawThreads.compactMap { t in
            guard let threadID = idString(t["thread_id"]) else { return nil }
            let item = (t["last_permanent_item"] as? [String: Any]) ?? ((t["items"] as? [[String: Any]])?.first) ?? [:]
            let itemID = idString(item["item_id"]) ?? ""
            let sender = idString(item["user_id"]) ?? ""
            let users = (t["users"] as? [[String: Any]]) ?? []
            let title = (t["thread_title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (users.first?["username"] as? String) ?? "New message"

            // Unread: the newest message isn't ours, and either Instagram flags the thread
            // unread or our last-seen marker isn't on the newest message.
            var unread = false
            if !itemID.isEmpty, !sender.isEmpty, sender != viewerID {
                if let state = t["read_state"] as? Int { unread = state == 1 }
                if !unread, let seen = t["last_seen_at"] as? [String: Any],
                   let mine = seen[viewerID] as? [String: Any] {
                    unread = idString(mine["item_id"]) != itemID
                }
            }
            return DMThread(threadID: threadID, title: title, lastItemID: itemID, lastSenderID: sender,
                            lastItemType: item["item_type"] as? String ?? "", lastText: item["text"] as? String,
                            isUnread: unread,
                            isMuted: (t["muted"] as? Bool) == true || (t["is_muted"] as? Bool) == true)
        }
        return Inbox(viewerID: viewerID, threads: threads)
    }

    private static func idString(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }
}

/// Which messages still need an alert. Pure, so it can be unit tested.
enum AlertPlanner {
    struct Alert: Equatable {
        let threadID: String
        let itemID: String
        let title: String
        let body: String
    }

    /// `alerted` maps thread ID -> the last item ID we already alerted for.
    static func newAlerts(inbox: Inbox, alerted: [String: String]) -> [Alert] {
        inbox.threads.compactMap { t in
            guard t.isUnread, !t.isMuted, alerted[t.threadID] != t.lastItemID else { return nil }
            return Alert(threadID: t.threadID, itemID: t.lastItemID, title: t.title, body: body(for: t))
        }
    }

    /// One background check: which alerts to post, and the updated "already alerted" map.
    /// On the very first check (nothing remembered yet) nothing is posted: the inbox's
    /// current messages are remembered, so old messages never alert.
    static func step(inbox: Inbox, alerted: [String: String]) -> (post: [Alert], alerted: [String: String]) {
        var next = alerted
        let first = alerted.isEmpty
        var toPost: [Alert] = []
        for alert in newAlerts(inbox: inbox, alerted: alerted) {
            if !first { toPost.append(alert) }
            next[alert.threadID] = alert.itemID
        }
        if first { for t in inbox.threads { next[t.threadID] = t.lastItemID } }
        return (toPost, next)
    }

    static func body(for t: DMThread) -> String {
        switch t.lastItemType {
        case "text": return t.lastText.map { String($0.prefix(140)) } ?? "New message"
        case "clip", "xma_clip": return "Sent you a reel"
        case "media_share", "xma_media_share": return "Sent you a post"
        case "story_share", "reel_share", "xma_story_share", "xma_reel_share": return "Sent you a story"
        case "voice_media": return "Sent a voice message"
        case "media", "raven_media": return "Sent a photo or video"
        case "like": return "❤️"
        default: return "New message"
        }
    }
}
