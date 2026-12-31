import Foundation
import Display
import UIKit
import Postbox
import SwiftSignalKit
import TelegramCore

// A plain, user-confirmed personal message. No payment, draft or pasteboard.
public enum HolyVisualDirect {
    private static var active = Set<String>()

    public static func busy(_ account: Int64, _ card: HolyVisual.Card) -> Bool {
        return active.contains(String(account) + "/" + card.id.uuidString)
    }

    // Only an unmodified personal text can use this renderer. Never create a
    // TelegramMediaAction or grant any entitlement to a real collectible.
    public static func chatCard(account: Account, message: EngineRawMessage) -> HolyVisual.Card? {
        guard message.text.hasPrefix(HolyVisual.giftGreeting + "\n"),
              message.id.namespace == Namespaces.Message.Cloud,
              message.id.peerId.namespace == Namespaces.Peer.CloudUser,
              message.id.peerId != account.peerId, message.id.id > 0,
              message.media.isEmpty, message.forwardInfo == nil,
              !message.flags.contains(.Failed), !message.flags.contains(.Unsent),
              !message.attributes.contains(where: {
                  $0 is EditedMessageAttribute || $0 is PaidStarsMessageAttribute ||
                  $0 is InlineBotMessageAttribute || $0 is RestrictedContentMessageAttribute ||
                  $0 is ReplyMessageAttribute
              }) else { return nil }
        if message.flags.contains(.Incoming) {
            guard let author = message.author as? TelegramUser, author.id == message.id.peerId,
                  author.botInfo == nil else { return nil }
        } else {
            guard message.author?.id == account.peerId,
                  let target = message.peers[message.id.peerId] as? TelegramUser,
                  target.botInfo == nil else { return nil }
        }
        return HolyVisual.load(account.id.int64).visibleTransfer(message.text, timestamp: message.timestamp)
    }

    public static func selectRecipient(context: AccountContext, navigation: NavigationController, card: HolyVisual.Card) {
        guard HolyVisual.load(context.account.id.int64).hasTransferSource(card) else { return }
        let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(
            context: context,
            filter: [.onlyWriteable, .onlyPrivateChats, .excludeSecretChats, .excludeSavedMessages, .excludeBots, .doNotSearchMessages],
            requestPeerType: [.user(.init(isBot: false, isPremium: nil))],
            title: "Передать подарок", hasCreation: false, excludedPeerIds: [context.account.peerId]
        ))
        picker.peerSelected = { [weak picker, weak navigation] peer, _ in
            guard let host = picker?.view.window?.rootViewController else { return }
            HolyVisualDirect.confirm(context: context, host: host, peer: peer, card: card) { [weak picker, weak navigation] in
                guard let navigation else { return }
                picker?.dismiss()
                context.sharedContext.navigateToChatController(NavigateToChatControllerParams(
                    navigationController: navigation, context: context, chatLocation: .peer(peer)))
            }
        }
        navigation.pushViewController(picker)
    }

    private static func allowed(_ user: TelegramUser) -> Bool {
        return user.botInfo == nil && !user.flags.contains(.requireStars)
    }

    private static func notice(_ host: UIViewController, _ text: String, done: (() -> Void)? = nil) {
        guard host.viewIfLoaded?.window != nil, host.presentedViewController == nil else { return }
        let dialog = UIAlertController(title: "HolyVisual", message: text, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "Готово", style: .default) { _ in done?() })
        host.present(dialog, animated: true)
    }

    public static func confirm(context: AccountContext, host: UIViewController, peer: EnginePeer, card: HolyVisual.Card, sent: (() -> Void)? = nil) {
        let account = context.account
        let id = account.id.int64
        guard case let .user(user) = peer, user.id != account.peerId,
              user.id.namespace == Namespaces.Peer.CloudUser, allowed(user) else {
            notice(host, "Выберите пользователя без платы за сообщения. Боты и собственный профиль недоступны.")
            return
        }
        guard HolyVisual.load(id).hasTransferSource(card), let text = HolyVisual.transferText(card) else {
            notice(host, "Подарок недоступен. Проверьте витрину и настройки HolyVisual.")
            return
        }
        let key = String(id) + "/" + card.id.uuidString
        guard !active.contains(key), host.presentedViewController == nil else { return }
        let handle = user.username.map { " (@" + $0 + ")" } ?? ""
        let description = "Получатель — " + user.nameOrPhone + handle + "\n\n" + text +
            "\n\nЭто личное сообщение видно в любом клиенте. Убедитесь, что у получателя включён HolyVisual. После отправки подарок исчезнет у вас, даже если получатель увидит только текст. Без оплаты."
        let dialog = UIAlertController(title: "Передать подарок?", message: description, preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        dialog.addAction(UIAlertAction(title: "Передать подарок", style: .default) { [weak host] _ in
            guard let host, HolyVisual.load(id).hasTransferSource(card), active.insert(key).inserted else { return }
            let check = account.postbox.transaction { transaction -> Bool in
                guard let stored = transaction.getPeer(user.id) as? TelegramUser,
                      stored.accessHash != nil, allowed(stored) else { return false }
                return true
            }
            let finish: (Bool) -> Void = { [weak host] success in
                guard active.remove(key) != nil else { return }
                var message = "Отправить не удалось. Подарок остался у вас."
                if success {
                    var latest = HolyVisual.load(id)
                    if latest.finishTransfer(card) {
                        latest.save(id)
                        message = "Подарок отправлен в личный чат. Получение на другом устройстве пока не подтверждено."
                    } else {
                        message = "Сообщение отправлено. Витрина успела измениться, проверьте её."
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak host, message] in
                    if let host { notice(host, message, done: success ? sent : nil) }
                }
            }
            let _ = (check |> deliverOnMainQueue).startStandalone(next: { ok in
                guard ok, HolyVisual.load(id).hasTransferSource(card) else { finish(false); return }
                let payload = StandaloneSendEnqueueMessage(content: .text(text: .init(string: text, entities: [])), replyToMessageId: nil)
                let delivery = standaloneSendEnqueueMessages(
                    accountPeerId: account.peerId, postbox: account.postbox, network: account.network,
                    stateManager: account.stateManager, auxiliaryMethods: account.auxiliaryMethods,
                    peerId: user.id, threadId: nil, messages: [payload])
                let _ = (delivery |> deliverOnMainQueue).startStandalone(next: { status in
                    if case .done = status { finish(true) }
                }, error: { _ in finish(false) }, completed: { finish(false) })
            })
        })
        host.present(dialog, animated: true)
    }

    // Only read candidate messages authored by a mutual contact in their own 1:1 cloud dialog.
    // Re-read the stored message, not any caller-supplied preview, before accepting it.
    public static func ingest(account: Account, ids: [EngineMessage.Id]) {
        let id = account.id.int64
        guard !ids.isEmpty, HolyVisual.load(id).acceptsTransfers else { return }
        let query = account.postbox.transaction { transaction -> [(Int64, Int32, Int32, String)] in
            var results: [(Int64, Int32, Int32, String)] = []
            for key in ids {
                guard let source = transaction.getMessage(key), source.flags.contains(.Incoming),
                      transaction.isPeerContact(peerId: key.peerId),
                      let user = source.author as? TelegramUser, user.flags.contains(.mutualContact),
                      chatCard(account: account, message: source) != nil else { continue }
                results.append((key.peerId.toInt64(), key.id, source.timestamp, source.text))
            }
            return results
        }
        let _ = (query |> deliverOnMainQueue).startStandalone(next: { records in
            guard !records.isEmpty else { return }
            var current = HolyVisual.load(id)
            var changed = false
            for (peer, message, timestamp, text) in records {
                if current.receiveTransfer(text, from: peer, message: message, timestamp: timestamp) { changed = true }
            }
            if changed { current.save(id) }
        })
    }
}
