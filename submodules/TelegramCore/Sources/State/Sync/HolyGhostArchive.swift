import Foundation
import Postbox

/// Only incoming server updates enter this path. Explicit local deletion still erases the copy.
/// Keep the normal cloud delete, holes, counters and events intact. A local, non-sending row
/// has no server id, pending actions or global id to be matched by a replayed cloud deletion.
struct HolyGhostArchive {
    private let settings: HolyGhostSettings
    private var rows: [PeerId: [StoreMessage]] = [:]

    init(account: PeerId) {
        self.settings = HolyGhostSettings.load(account.toInt64())
    }

    mutating func capture(_ ids: [MessageId], transaction: Transaction) {
        guard self.settings.keepsHistory else { return }
        for id in Set(ids).sorted(by: { $0.id < $1.id }) where id.namespace == Namespaces.Message.Cloud {
            guard let message = transaction.getMessage(id) else { continue }
            self.capture(message, transaction: transaction)
        }
    }

    mutating func captureRange(through end: MessageId, transaction: Transaction) {
        guard self.settings.keepsHistory, end.namespace == Namespaces.Message.Cloud, end.id > 0 else { return }
        let lower = MessageIndex.lowerBound(peerId: end.peerId, namespace: end.namespace)
        var cursor = MessageIndex.upperBound(peerId: end.peerId, namespace: end.namespace)
        while true {
            let page = transaction.getMessages(peerId: end.peerId, namespace: end.namespace, from: cursor, includeFrom: false, to: lower, limit: 128)
            for message in page where message.id.id > 0 && message.id.id <= end.id {
                self.capture(message, transaction: transaction)
            }
            guard page.count == 128, let last = page.last, last.index < cursor else { break }
            cursor = last.index
        }
    }

    private mutating func capture(_ message: Message, transaction: Transaction) {
        let peerId = message.id.peerId
        guard let peer = transaction.getPeer(peerId) else { return }
        let temporary = message.attributes.contains {
            if $0 is AutoremoveTimeoutMessageAttribute || $0 is AutoclearTimeoutMessageAttribute { return true }
            return $0 is EphemeralMessageAttribute || $0 is EphemeralReplacementMessageAttribute || $0 is EphemeralOutgoingMessageAttribute
        }
        let cloud = peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel
        guard HolyGhostSettings.eligible(
            cloud: cloud && message.id.namespace == Namespaces.Message.Cloud,
            protected: peer.isCopyProtectionEnabled || message.flags.contains(.CopyProtected) || message.media.contains(where: { $0 is TelegramMediaPaidContent }),
            temporary: temporary,
            service: message.media.contains(where: { $0 is TelegramMediaAction })
        ) else { return }

        // Only ordinary attachments. Never replay live polls, invoices, keyboards, links to
        // other messages, or actions. Keep entity offsets valid by appending the badge.
        let media = message.media.filter { $0 is TelegramMediaImage || $0 is TelegramMediaFile }
        let badge = "🗑 Удалено"
        let text: String
        if !message.text.isEmpty {
            text = message.text + "\n\n" + badge
        } else if !media.isEmpty {
            text = badge
        } else if !message.media.isEmpty {
            text = "🗑 Удалено · вложение недоступно"
        } else {
            return
        }
        let copy = StoreMessage(
            peerId: peerId, namespace: Namespaces.Message.Local, customStableId: nil,
            globallyUniqueId: nil, groupingKey: nil, threadId: message.threadId,
            timestamp: message.timestamp, flags: message.flags.contains(.Incoming) ? [.Incoming] : [],
            tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: message.author?.id,
            text: text, attributes: message.attributes.filter { $0 is TextEntitiesMessageAttribute }, media: media
        )
        self.rows[peerId, default: []].append(copy)
    }

    /// Run in the same transaction after removing the originals. Decide per chat, since
    /// global-id batches may span several peers. Do not rejoin left groups or change folders.
    @discardableResult
    func restore(in transaction: Transaction, cleared: Bool = false) -> Set<MediaResourceId> {
        var resources: [MediaResourceId] = []
        for (peerId, copies) in self.rows {
            let top = transaction.getTopPeerMessageId(peerId: peerId, namespace: Namespaces.Message.Cloud)
            let lastMessage = top.flatMap { transaction.getMessage($0) }
            let empty = cleared || top == nil || lastMessage?.media.contains(where: holyGhostClearAction) == true
            guard self.settings.keepCopy(wholeChat: empty) else { continue }
            let _ = transaction.addMessages(copies.sorted { $0.timestamp < $1.timestamp }, location: .Random)
            if empty && self.settings.contains(.keepChats) {
                updatePeerChatInclusionWithMinTimestamp(transaction: transaction, id: peerId, minTimestamp: copies.map { $0.timestamp }.max() ?? 0, forceRootGroupIfNotExists: false)
            }
            for copy in copies {
                for item in copy.media {
                    addMessageMediaResourceIdsToRemove(media: item, resourceIds: &resources)
                }
            }
        }
        return Set(resources)
    }
}

func holyGhostClearAction(_ media: Media) -> Bool {
    if let action = media as? TelegramMediaAction, case .historyCleared = action.action { return true }
    return false
}
