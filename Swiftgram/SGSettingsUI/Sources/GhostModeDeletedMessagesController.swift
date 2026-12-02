import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import Postbox
import TelegramPresentationData
import ItemListUI
import SearchBarNode
import AccountContext
import PresentationDataUtils
import Biogram
import SGStrings

import ObjectiveC

private var ghostModeDeletedMessagesToggleTargetAssociationKey: UInt8 = 0
private var ghostModeArchivePreviewPresenterAssociationKey: UInt8 = 0

private final class GhostModeArchivePreviewPresenter: NSObject, UIDocumentInteractionControllerDelegate {
    private weak var presentingViewController: UIViewController?
    private var documentController: UIDocumentInteractionController?

    func open(_ message: GhostModeDeletedMessage, from viewController: UIViewController) {
        self.presentingViewController = viewController
        guard let path = message.localMediaPath,
              FileManager.default.fileExists(atPath: path) else {
            self.presentUnavailableMessage(message, from: viewController)
            return
        }

        let documentController = UIDocumentInteractionController(url: URL(fileURLWithPath: path))
        documentController.delegate = self
        self.documentController = documentController
        if !documentController.presentPreview(animated: true) {
            self.documentController = nil
            self.presentUnavailableMessage(message, from: viewController)
        }
    }

    func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
        return self.presentingViewController ?? UIViewController()
    }

    func documentInteractionControllerDidEndPreview(_ controller: UIDocumentInteractionController) {
        self.documentController = nil
    }

    private func presentUnavailableMessage(_ message: GhostModeDeletedMessage, from viewController: UIViewController) {
        var details: [String] = []
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            details.append(text)
        }
        if message.mediaType != nil {
            if let path = message.localMediaPath, FileManager.default.fileExists(atPath: path) {
                details.append("This file type cannot be previewed here.")
            } else {
                details.append("The media was not cached on this device before deletion, so no local preview is available.")
            }
        }
        if details.isEmpty {
            details.append("No local preview is available for this saved item.")
        }
        let alert = UIAlertController(
            title: "Deleted message",
            message: details.joined(separator: "\n\n"),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        viewController.present(alert, animated: true)
    }
}

private func ghostModeDeletedMessageIcon(_ message: GhostModeDeletedMessage) -> UIImage? {
    let summary = (message.mediaSummary ?? "").lowercased()
    let mediaType = message.mediaType
        ?? (summary.contains("image") ? "image" : (summary.contains("video") ? "video" : nil))

    if mediaType == "image" {
        if let path = message.localMediaPath,
           FileManager.default.fileExists(atPath: path),
           let image = UIImage(contentsOfFile: path) {
            let size = CGSize(width: 40.0, height: 40.0)
            let renderer = UIGraphicsImageRenderer(size: size)
            let thumbnail = renderer.image { _ in
                let imageSize = image.size
                let scale = min(
                    size.width / max(imageSize.width, 1.0),
                    size.height / max(imageSize.height, 1.0)
                )
                let fittedSize = CGSize(
                    width: imageSize.width * scale,
                    height: imageSize.height * scale
                )
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8.0).addClip()
                image.draw(in: CGRect(
                    x: (size.width - fittedSize.width) / 2.0,
                    y: (size.height - fittedSize.height) / 2.0,
                    width: fittedSize.width,
                    height: fittedSize.height
                ))
            }
            return thumbnail.withRenderingMode(.alwaysOriginal)
        }
        return UIImage(systemName: "photo")
    }

    if mediaType == "video" || mediaType == "round" {
        return UIImage(systemName: "video")
    }
    return nil
}

private final class GhostModeDeletedMessagesToggleTarget: NSObject {
    var onTap: (() -> Void)?

    @objc func tapped() {
        self.onTap?()
    }
}

private final class GhostModeDeletedMessagesSearchNode: ItemListControllerSearchNode {
    var onQueryUpdated: ((String) -> Void)?

    override func queryUpdated(_ query: String) {
        self.onQueryUpdated?(query)
    }
}

private final class GhostModeDeletedMessagesSearchNavigationNode: NavigationBarContentNode, ItemListControllerSearchNavigationContentNode {
    private let searchBar: SearchBarNode
    private var queryUpdated: ((String) -> Void)?

    init(presentationData: ItemListPresentationData) {
        let theme = presentationData.theme
        let searchBarTheme = SearchBarNodeTheme(
            background: .clear,
            separator: .clear,
            inputFill: .clear,
            primaryText: theme.chat.inputPanel.panelControlColor,
            placeholder: theme.chat.inputPanel.inputPlaceholderColor,
            inputIcon: theme.chat.inputPanel.inputControlColor,
            inputClear: theme.chat.inputPanel.panelControlColor,
            accent: theme.chat.inputPanel.panelControlAccentColor,
            keyboard: theme.rootController.keyboardColor
        )
        self.searchBar = SearchBarNode(
            theme: searchBarTheme,
            presentationTheme: theme,
            strings: presentationData.strings,
            fieldStyle: .inlineNavigation,
            forceSeparator: false,
            displayBackground: false,
            cancelText: nil
        )

        super.init()

        self.searchBar.hasCancelButton = false
        self.searchBar.autocapitalization = .none
        self.searchBar.placeholderString = NSAttributedString(
            string: "Search chats or @username",
            font: Font.regular(17.0),
            textColor: theme.chat.inputPanel.inputPlaceholderColor
        )
        self.searchBar.textUpdated = { [weak self] query, _ in
            self?.queryUpdated?(query)
        }
        self.view.addSubview(self.searchBar.view)
    }

    override public var nominalHeight: CGFloat {
        return 44.0
    }

    func activate() {
        // Keep the list keyboard-free on first display; tapping the field focuses it.
    }

    func deactivate() {
        self.searchBar.deactivate(clear: false)
    }

    func setQueryUpdated(_ f: @escaping (String) -> Void) {
        self.queryUpdated = f
    }

    override public func updateLayout(size: CGSize, leftInset: CGFloat, rightInset: CGFloat, transition: ContainedViewLayoutTransition) -> CGSize {
        let frame = CGRect(
            x: leftInset,
            y: 0.0,
            width: max(1.0, size.width - leftInset - rightInset),
            height: size.height
        )
        self.searchBar.view.frame = frame
        self.searchBar.updateLayout(
            boundingSize: frame.size,
            leftInset: 0.0,
            rightInset: 0.0,
            transition: transition
        )
        return size
    }
}

private final class GhostModeDeletedMessagesSearchItem: ItemListControllerSearch {
    private let presentationData: ItemListPresentationData
    private let onQueryUpdated: (String) -> Void

    init(presentationData: ItemListPresentationData, onQueryUpdated: @escaping (String) -> Void) {
        self.presentationData = presentationData
        self.onQueryUpdated = onQueryUpdated
    }

    func isEqual(to other: ItemListControllerSearch) -> Bool {
        return self === (other as? GhostModeDeletedMessagesSearchItem)
    }

    func titleContentNode(current: (NavigationBarContentNode & ItemListControllerSearchNavigationContentNode)?) -> (NavigationBarContentNode & ItemListControllerSearchNavigationContentNode)? {
        let node = (current as? GhostModeDeletedMessagesSearchNavigationNode)
            ?? GhostModeDeletedMessagesSearchNavigationNode(presentationData: self.presentationData)
        node.setQueryUpdated(self.onQueryUpdated)
        return node
    }

    func node(current: ItemListControllerSearchNode?, titleContentNode: (NavigationBarContentNode & ItemListControllerSearchNavigationContentNode)?) -> ItemListControllerSearchNode {
        let node = (current as? GhostModeDeletedMessagesSearchNode) ?? GhostModeDeletedMessagesSearchNode()
        node.onQueryUpdated = self.onQueryUpdated
        return node
    }
}


private enum DeletedBrowserMode {
    case chats
    case tabs
}

private enum DeletedTab: Int {
    case media = 0
    case files = 1
    case voice = 2
    case rounds = 3
}

private enum DeletedSection: Int32 {
    case list = 0
    case actions = 1
}

private enum DeletedEntryId: Hashable {
    case empty
    case chat(Int64)
    case item(String)
    case clear
    case tabHeader
}

private enum DeletedEntry: ItemListNodeEntry {
    case empty(String)
    case chat(peerId: Int64, count: Int, title: String)
    case item(GhostModeDeletedMessage)
    case clear
    case tabHeader(String)

    var section: ItemListSectionId {
        switch self {
        case .clear: return DeletedSection.actions.rawValue
        default: return DeletedSection.list.rawValue
        }
    }

    var stableId: DeletedEntryId {
        switch self {
        case .empty: return .empty
        case let .chat(peerId, _, _): return .chat(peerId)
        case let .item(m): return .item(m.id)
        case .clear: return .clear
        case .tabHeader: return .tabHeader
        }
    }

    static func < (lhs: DeletedEntry, rhs: DeletedEntry) -> Bool {
        return false
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! DeletedArguments
        let lang = presentationData.strings.baseLanguageCode
        switch self {
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .chat(peerId, count, title):
            return ItemListDisclosureItem(
                presentationData: presentationData,
                title: title,
                label: "\(count)",
                sectionId: self.section,
                style: .blocks,
                action: { arguments.openChat(peerId) }
            )
        case let .item(m):
            let summary = (m.mediaSummary ?? "").lowercased()
            let mediaType = m.mediaType
                ?? (summary.contains("image") ? "image" : (summary.contains("video") ? "video" : nil))
            let title: String
            if !m.text.isEmpty {
                title = m.text
            } else if mediaType == "image" {
                title = "Photo"
            } else if mediaType == "video" || mediaType == "round" {
                title = "Video"
            } else if mediaType == "voice" {
                title = "Voice message"
            } else if mediaType == "gif" {
                title = "GIF"
            } else if mediaType == "file" {
                title = m.fileName ?? "File"
            } else {
                title = m.mediaSummary ?? "Media"
            }
            let hasLocalMedia = m.localMediaPath.map { FileManager.default.fileExists(atPath: $0) } ?? false
            let label = (mediaType != nil && !hasLocalMedia) ? "Preview unavailable" : ""
            return ItemListDisclosureItem(
                presentationData: presentationData,
                icon: ghostModeDeletedMessageIcon(m),
                title: title,
                label: label,
                sectionId: self.section,
                style: .blocks,
                action: { arguments.openMessage(m) }
            )
        case .clear:
            return ItemListActionItem(
                presentationData: presentationData,
                title: "\("GhostMode.DeletedMessages.Clear".i18n(lang)) · hold 4.5s",
                kind: .destructive,
                alignment: .center,
                sectionId: self.section,
                style: .blocks,
                action: {},
                longTapAction: { arguments.clearAll() },
                longTapDuration: 4.5
            )
        case let .tabHeader(title):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: title, sectionId: self.section)
        }
    }
}

private final class DeletedArguments {
    let openChat: (Int64) -> Void
    let openMessage: (GhostModeDeletedMessage) -> Void
    let clearAll: () -> Void
    init(
        openChat: @escaping (Int64) -> Void,
        openMessage: @escaping (GhostModeDeletedMessage) -> Void,
        clearAll: @escaping () -> Void
    ) {
        self.openChat = openChat
        self.openMessage = openMessage
        self.clearAll = clearAll
    }
}

private func presentGhostModeArchiveClearConfirmation(
    context: AccountContext,
    from viewController: UIViewController,
    title: String,
    onConfirm: @escaping () -> Void
) {
    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let alert = UIAlertController(
        title: title,
        message: "This clears the local archive on this device. This action cannot be undone.",
        preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: strings.Common_Cancel, style: .cancel))
    alert.addAction(UIAlertAction(title: "Delete", style: .destructive, handler: { _ in
        onConfirm()
    }))
    viewController.present(alert, animated: true)
}

private func buildEntries(
    mode: DeletedBrowserMode,
    tab: DeletedTab,
    items: [GhostModeDeletedMessage],
    lang: String,
    peerNames: [PeerId: String],
    peerUsernames: [PeerId: String],
    searchQuery: String
) -> [DeletedEntry] {
    var entries: [DeletedEntry] = []
    if items.isEmpty {
        entries.append(.empty("GhostMode.DeletedMessages.Empty".i18n(lang)))
        return entries
    }

    switch mode {
    case .chats:
        var counts: [Int64: Int] = [:]
        for message in items {
            counts[message.peerId, default: 0] += 1
        }

        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let sortedChats = counts.sorted(by: { $0.key < $1.key })
        let filteredChats = sortedChats.filter { entry in
            guard !query.isEmpty else {
                return true
            }

            let peerId = PeerId(entry.key)
            let name = peerNames[peerId] ?? "Unknown"
            let username = peerUsernames[peerId] ?? ""
            let searchableUsername = username.isEmpty ? "" : (username.hasPrefix("@") ? username : "@\(username)")
            return name.localizedCaseInsensitiveContains(query)
                || searchableUsername.localizedCaseInsensitiveContains(query)
        }

        if filteredChats.isEmpty {
            entries.append(.empty(query.isEmpty ? "GhostMode.DeletedMessages.Empty".i18n(lang) : "No chats found"))
        } else {
            for entry in filteredChats {
                let peerId = entry.key
                let count = entry.value
                let title = peerNames[PeerId(peerId)] ?? "Unknown"
                entries.append(.chat(peerId: peerId, count: count, title: title))
            }
        }
        entries.append(.clear)

    case .tabs:
        let filtered: [GhostModeDeletedMessage]
        filtered = items.filter { message in
            let type = (message.mediaType ?? "").lowercased()
            let summary = (message.mediaSummary ?? "").lowercased()
            switch tab {
            case .media:
                return ["image", "video", "gif", "round"].contains(type)
                    || summary.contains("image")
                    || summary.contains("video")
                    || summary.contains("gif")
                    || summary.contains("round")
                    || summary.contains("instant")
            case .files:
                return type == "file"
                    || (type.isEmpty && (summary.contains("file") || summary.contains("document")))
            case .voice:
                return type == "voice" || summary.contains("voice") || summary.contains("audio")
            case .rounds:
                return type == "round" || summary.contains("round") || summary.contains("instant")
            }
        }

        if filtered.isEmpty {
            entries.append(.empty("GhostMode.DeletedMessages.Empty".i18n(lang)))
        } else {
            for message in filtered {
                entries.append(.item(message))
            }
        }
        entries.append(.clear)
    }

    return entries
}

public func ghostModeDeletedMessagesController(context: AccountContext) -> ViewController {
    var mode: DeletedBrowserMode = .chats
    var tab: DeletedTab = .media
    var pushImpl: ((ViewController) -> Void)?

    var latestItems: [GhostModeDeletedMessage] = []
    var peerNames: [PeerId: String] = [:]
    var peerUsernames: [PeerId: String] = [:]
    var pendingPeerNameRequests: Set<PeerId> = []
    var searchQuery = ""

    let statePromise = Promise<[GhostModeDeletedMessage]>([])

    let updateState: () -> Void = {
        statePromise.set(.single(latestItems))
    }

    let searchItem = GhostModeDeletedMessagesSearchItem(
        presentationData: ItemListPresentationData(context.sharedContext.currentPresentationData.with { $0 }),
        onQueryUpdated: { query in
            searchQuery = query
            updateState()
        }
    )

    let loadPeerName: (PeerId) -> Void = { peerId in
        guard peerNames[peerId] == nil,
              pendingPeerNameRequests.insert(peerId).inserted else {
            return
        }

        Task { @MainActor in
            let peer = await context.engine.data.get(
                TelegramEngine.EngineData.Item.Peer.Peer(id: peerId)
            ).get()

            let username = peer?.addressName ?? ""
            let indexedTitle = peer?.indexName.stringRepresentation(lastNameFirst: false)
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let fallbackTitle = peer?.debugDisplayTitle
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let displayName: String
            if !username.isEmpty {
                displayName = username.hasPrefix("@") ? username : "@\(username)"
            } else if !indexedTitle.isEmpty {
                displayName = indexedTitle
            } else if !fallbackTitle.isEmpty {
                displayName = fallbackTitle
            } else {
                displayName = "Unknown"
            }

            peerNames[peerId] = displayName
            peerUsernames[peerId] = username
            pendingPeerNameRequests.remove(peerId)
            updateState()
        }
    }

    let reload: () -> Void = {
        GhostModeDeletedMessagesStorage.shared.fetchAll { items in
            DispatchQueue.main.async {
                latestItems = items
                statePromise.set(.single(items))

                let peerIds = Set(items.map { PeerId($0.peerId) })
                for peerId in peerIds {
                    loadPeerName(peerId)
                }
            }
        }
    }
    reload()

    let previewPresenter = GhostModeArchivePreviewPresenter()
    var openMessageImpl: ((GhostModeDeletedMessage) -> Void)?
    var clearAllImpl: (() -> Void)?
    let arguments = DeletedArguments(
        openChat: { peerId in
            pushImpl?(ghostModeDeletedChatController(context: context, peerId: peerId))
        },
        openMessage: { message in openMessageImpl?(message) },
        clearAll: { clearAllImpl?() }
    )

    let signal: Signal<(ItemListControllerState, (ItemListNodeState, DeletedArguments)), NoError> = combineLatest(
        queue: .mainQueue(),
        context.sharedContext.presentationData,
        statePromise.get()
    )
    |> map { presentationData, items -> (ItemListControllerState, (ItemListNodeState, DeletedArguments)) in
        let lang = presentationData.strings.baseLanguageCode
        let entries = buildEntries(
            mode: mode,
            tab: tab,
            items: items,
            lang: lang,
            peerNames: peerNames,
            peerUsernames: peerUsernames,
            searchQuery: searchQuery
        )

        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text("GhostMode.DeletedMessages.Title".i18n(lang)),
            leftNavigationButton: nil,
            rightNavigationButton: ItemListNavigationButton(
                content: .icon(.action),
                style: .regular,
                enabled: true,
                action: {
                    // Mode toggle is wired after controller creation via bar button.
                }
            ),
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back),
            animateChanges: false
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks,
            emptyStateItem: nil,
            searchItem: mode == .chats ? searchItem : nil,
            animateChanges: false
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    clearAllImpl = { [weak controller] in
        guard let controller else { return }
        presentGhostModeArchiveClearConfirmation(
            context: context,
            from: controller,
            title: "Clear Ghost Archive?"
        ) {
            GhostModeDeletedMessagesStorage.shared.clear { reload() }
        }
    }
    openMessageImpl = { [weak controller] message in
        guard let controller else { return }
        previewPresenter.open(message, from: controller)
    }
    objc_setAssociatedObject(
        controller,
        &ghostModeArchivePreviewPresenterAssociationKey,
        previewPresenter,
        .OBJC_ASSOCIATION_RETAIN_NONATOMIC
    )
    pushImpl = { [weak controller] viewController in
        (controller?.navigationController as? NavigationController)?.pushViewController(viewController)
    }

    // Three-dots style: toggle chats <-> tabs (iOS 13-compatible target/action).
    let toggleTarget = GhostModeDeletedMessagesToggleTarget()
    toggleTarget.onTap = { [weak controller] in
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if mode == .chats {
            sheet.addAction(UIAlertAction(
                title: "GhostMode.DeletedMessages.ShowTabs".i18n(context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode),
                style: .default,
                handler: { _ in
                    mode = .tabs
                    searchQuery = ""
                    reload()
                }
            ))
        } else {
            sheet.addAction(UIAlertAction(
                title: "GhostMode.DeletedMessages.ShowChats".i18n(context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode),
                style: .default,
                handler: { _ in
                    mode = .chats
                    reload()
                }
            ))
            for (title, selectedTab) in [
                ("Media", DeletedTab.media),
                ("Files", DeletedTab.files),
                ("Voice", DeletedTab.voice),
                ("Rounds", DeletedTab.rounds)
            ] {
                sheet.addAction(UIAlertAction(title: title, style: .default, handler: { _ in
                    tab = selectedTab
                    mode = .tabs
                    reload()
                }))
            }
        }
        sheet.addAction(UIAlertAction(
            title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_Cancel,
            style: .cancel
        ))
        controller?.view.window?.rootViewController?.present(sheet, animated: true)
    }

    let toggleButton = UIBarButtonItem(
        image: UIImage(systemName: "ellipsis"),
        style: .plain,
        target: toggleTarget,
        action: #selector(GhostModeDeletedMessagesToggleTarget.tapped)
    )
    objc_setAssociatedObject(
        toggleButton,
        &ghostModeDeletedMessagesToggleTargetAssociationKey,
        toggleTarget,
        .OBJC_ASSOCIATION_RETAIN_NONATOMIC
    )
    controller.navigationItem.rightBarButtonItem = toggleButton

    return controller
}
public func ghostModeDeletedChatController(context: AccountContext, peerId: Int64) -> ViewController {
    let statePromise = Promise<[GhostModeDeletedMessage]>([])
    let reload: () -> Void = {
        GhostModeDeletedMessagesStorage.shared.fetchAll(peerId: peerId) { items in
            statePromise.set(.single(items))
        }
    }
    reload()

    let peerTitlePromise = Promise<String>("Loading…")
    Task { @MainActor in
        let peer = await context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.Peer(id: PeerId(peerId))
        ).get()

        let username = peer?.addressName ?? ""
        let indexedTitle = peer?.indexName.stringRepresentation(lastNameFirst: false)
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallbackTitle = peer?.debugDisplayTitle
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let displayTitle: String
        if !username.isEmpty {
            displayTitle = username.hasPrefix("@") ? username : "@\(username)"
        } else if !indexedTitle.isEmpty {
            displayTitle = indexedTitle
        } else if !fallbackTitle.isEmpty {
            displayTitle = fallbackTitle
        } else {
            displayTitle = "Unknown"
        }
        peerTitlePromise.set(.single(displayTitle))
    }

    let previewPresenter = GhostModeArchivePreviewPresenter()
    var openMessageImpl: ((GhostModeDeletedMessage) -> Void)?
    var clearAllImpl: (() -> Void)?
    let arguments = DeletedArguments(
        openChat: { _ in },
        openMessage: { message in openMessageImpl?(message) },
        clearAll: { clearAllImpl?() }
    )

    let signal = combineLatest(
        queue: .mainQueue(),
        context.sharedContext.presentationData,
        combineLatest(statePromise.get(), peerTitlePromise.get())
    )
    |> map { presentationData, state -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let items = state.0
        let peerTitle = state.1
        let lang = presentationData.strings.baseLanguageCode
        var entries: [DeletedEntry] = []
        if items.isEmpty {
            entries.append(.empty("GhostMode.DeletedMessages.Empty".i18n(lang)))
        } else {
            for m in items { entries.append(.item(m)) }
            entries.append(.clear)
        }
        let controllerState = ItemListControllerState(
            presentationData: ItemListPresentationData(presentationData),
            title: .text(peerTitle),
            leftNavigationButton: nil,
            rightNavigationButton: nil,
            backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back),
            animateChanges: false
        )
        let listState = ItemListNodeState(
            presentationData: ItemListPresentationData(presentationData),
            entries: entries,
            style: .blocks,
            emptyStateItem: nil,
            animateChanges: false
        )
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    clearAllImpl = { [weak controller] in
        guard let controller else { return }
        presentGhostModeArchiveClearConfirmation(
            context: context,
            from: controller,
            title: "Clear this chat's archive?"
        ) {
            GhostModeDeletedMessagesStorage.shared.clear(peerId: peerId) {
                reload()
            }
        }
    }
    openMessageImpl = { [weak controller] message in
        guard let controller else { return }
        previewPresenter.open(message, from: controller)
    }
    objc_setAssociatedObject(
        controller,
        &ghostModeArchivePreviewPresenterAssociationKey,
        previewPresenter,
        .OBJC_ASSOCIATION_RETAIN_NONATOMIC
    )
    return controller
}
