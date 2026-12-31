import Postbox
import SwiftSignalKit

// Keep personal-text delivery and contact validation inside TelegramCore.
// The app owns the HolyVisual-only data, confirmation, and rendering.
public extension TelegramEngine.Messages {
    func holyVisualCanSendPersonalText(peerId: EnginePeer.Id) -> Signal<Bool, NoError> {
        let account = self.account
        return account.postbox.transaction { transaction -> Bool in
            guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != account.peerId,
                  let stored = transaction.getPeer(peerId) as? TelegramUser,
                  stored.accessHash != nil, stored.botInfo == nil,
                  !stored.flags.contains(.requireStars) else { return false }
            return true
        }
    }

    /// Plain user-confirmed text only: no Stars payment or real gift action.
    /// Preserve the standalone sender's server result, not a local enqueue.
    func holyVisualSendPersonalText(peerId: EnginePeer.Id, text: String) -> Signal<StandaloneSendMessageStatus, StandaloneSendMessagesError> {
        let account = self.account
        let payload = StandaloneSendEnqueueMessage(content: .text(text: .init(string: text, entities: [])), replyToMessageId: nil)
        return standaloneSendEnqueueMessages(
            accountPeerId: account.peerId, postbox: account.postbox, network: account.network,
            stateManager: account.stateManager, auxiliaryMethods: account.auxiliaryMethods,
            peerId: peerId, threadId: nil, messages: [payload])
    }

    /// Re-read incoming messages from mutual contacts in their own cloud user
    /// dialog. The caller still validates payload and exact text before ingest.
    func holyVisualIncomingContactMessages(ids: [EngineMessage.Id]) -> Signal<[EngineMessage], NoError> {
        let account = self.account
        return account.postbox.transaction { transaction -> [EngineMessage] in
            var results: [EngineMessage] = []
            for key in ids {
                guard key.namespace == Namespaces.Message.Cloud, key.id > 0,
                      key.peerId.namespace == Namespaces.Peer.CloudUser, key.peerId != account.peerId,
                      let source = transaction.getMessage(key), source.flags.contains(.Incoming),
                      transaction.isPeerContact(peerId: key.peerId),
                      let user = source.author as? TelegramUser, user.id == key.peerId,
                      user.botInfo == nil, user.flags.contains(.mutualContact) else { continue }
                results.append(EngineMessage(source))
            }
            return results
        }
    }
}
