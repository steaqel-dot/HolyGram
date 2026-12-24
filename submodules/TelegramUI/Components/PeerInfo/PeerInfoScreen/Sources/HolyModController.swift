import Foundation
import Display
import AccountContext
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit

private struct HolyModActions {
    let choose: (HolyVoiceEffect) -> Void
    let privacy: () -> Void
}

private struct HolyModEntry: ItemListNodeEntry {
    enum Row: Equatable {
        case header
        case effect(HolyVoiceEffect, Bool)
        case help
        case privacy
    }

    let stableId: Int
    let section: ItemListSectionId
    let row: Row
    let title: String

    static func < (lhs: HolyModEntry, rhs: HolyModEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let actions = arguments as! HolyModActions
        switch self.row {
        case .header:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: self.title, sectionId: self.section)
        case let .effect(effect, selected):
            return ItemListCheckboxItem(presentationData: presentationData, title: self.title, style: .right, checked: selected, zeroSeparatorInsets: false, sectionId: self.section, action: {
                actions.choose(effect)
            })
        case .help:
            return ItemListTextItem(presentationData: presentationData, text: .plain(self.title), sectionId: self.section)
        case .privacy:
            return ItemListActionItem(presentationData: presentationData, title: self.title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: actions.privacy)
        }
    }
}

func holyModController(context: AccountContext, privacy: @escaping () -> Void) -> ViewController {
    let selection = ValuePromise<HolyVoiceEffect>(HolyVoiceEffect.selected, ignoreRepeated: true)
    let actions = HolyModActions(choose: { effect in
        HolyVoiceEffect.selected = effect
        selection.set(effect)
    }, privacy: privacy)

    let state = combineLatest(context.sharedContext.presentationData, selection.get())
    |> deliverOnMainQueue
    |> map { data, selected -> (ItemListControllerState, (ItemListNodeState, HolyModActions)) in
        let presentation = ItemListPresentationData(data)
        let ru = data.strings.baseLanguageCode.hasPrefix("ru")
        var entries = [HolyModEntry(stableId: 0, section: 0, row: .header, title: ru ? "ГОЛОСОВЫЕ СООБЩЕНИЯ" : "VOICE MESSAGES")]
        for effect in HolyVoiceEffect.allCases {
            let title: String
            switch effect {
            case .original: title = ru ? "Без эффекта" : "Original"
            case .chipmunk: title = ru ? "Бурундук" : "Chipmunk"
            case .giant: title = ru ? "Великан" : "Giant"
            case .robot: title = ru ? "Робот" : "Robot"
            case .echo: title = ru ? "Эхо" : "Echo"
            }
            entries.append(HolyModEntry(stableId: entries.count, section: 0, row: .effect(effect, effect == selected), title: title))
        }
        entries.append(HolyModEntry(stableId: entries.count, section: 0, row: .help, title: ru ? "Эффект применяется к новым голосовым сообщениям во всех аккаунтах на этом устройстве. Собеседник услышит изменённый голос." : "Applies to new voice messages across all accounts on this device. Recipients hear the effect."))
        entries.append(HolyModEntry(stableId: entries.count, section: 1, row: .privacy, title: data.strings.Settings_PrivacySettings))
        let controller = ItemListControllerState(presentationData: presentation, title: .text("HolyMod"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let list = ItemListNodeState(presentationData: presentation, entries: entries, style: .blocks, animateChanges: false)
        return (controller, (list, actions))
    }
    return ItemListController(context: context, state: state)
}
