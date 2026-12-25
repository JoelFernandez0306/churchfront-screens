// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import SwiftUI

extension BugfixSelfTest {
    /// The Playlists tab: its order, the arrow keys, Planning Center's songs into a playlist, and the service that
    /// was open coming back at the next launch.
    static func playlistsTab(_ check: (String, Bool) -> Void, pictures: URL) async {
        let store = Store.shared, ui = UIState.shared, live = Live.shared, arrows = PlaylistArrows.shared
        let keep = (store.show.playlists, store.show.playlistOrder, ui.playlistID, ui.sidebar, ui.mode, ui.editing)
        let before = Set(store.presentations.map(\.id))
        defer {
            for id in store.presentations.map(\.id) where !before.contains(id) { store.delete(id) }
            store.editShow { $0.playlists = keep.0; $0.playlistOrder = keep.1 }
            ui.playlistID = keep.2; ui.mode = keep.4; ui.sidebar = keep.3; ui.editing = keep.5
        }

        // The order: newest first until something is moved, and a new playlist never lands above the ones moved up.
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
        check("lists.newestFirst", Store.playlistOrder(newestFirst: [c, b, a], saved: []) == [c, b, a])
        check("lists.newBelowFavorite", Store.playlistOrder(newestFirst: [e, d, c, b, a], saved: [a, c, b]) == [a, e, d, c, b])
        check("lists.deletedAndDoubled", Store.playlistOrder(newestFirst: [c, a], saved: [a, b, a, c]) == [a, c])

        let made = (1...5).map { Playlist(name: "Order Test \($0)", date: $0 == 5 ? nil : Date(timeIntervalSinceNow: Double($0) * 86400)) }
        store.editShow { $0.playlists = made; $0.playlistOrder = [] }
        func names() -> String { store.orderedPlaylists.map { String($0.name.suffix(1)) }.joined() }
        let numbers = made.map { store.playlistNumber($0.id) }
        store.movePlaylists(from: IndexSet(integer: 4), to: 0)
        check("lists.dragged", names() == "15432")
        store.movePlaylists(from: IndexSet(integer: 2), to: 0, among: [made[4].id, made[2].id, made[1].id])
        check("lists.draggedAmongSome", names() == "12453")
        store.movePlaylistToTop(made[2].id)
        check("lists.toTop", names() == "31245")
        check("lists.endStays", !store.stepPlaylist(made[2].id, by: -1) && names() == "31245")
        check("lists.numbersKept", made.map { store.playlistNumber($0.id) } == numbers)
        let saved = (try? JSONEncoder().encode(store.show)).flatMap { try? JSONDecoder().decode(ShowConfig.self, from: $0) }
        check("lists.orderSaved", saved?.playlistOrder == store.show.playlistOrder && saved?.playlistOrder.isEmpty == false)

        // The arrow keys, in a window showing the tab.
        ui.editing = false; ui.mode = .operate; ui.sidebar = .lists
        let w = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 280, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.title = "Innovation Screens"
        w.contentView = NSHostingView(rootView: Sidebar().frame(width: 280, height: 520).preferredColorScheme(.dark))
        w.orderFront(nil)
        try? await Task.sleep(nanoseconds: 700_000_000)
        func click(_ y: CGFloat) {
            if let ev = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 140, y: y), modifierFlags: [], timestamp: 0,
                                           windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { arrows.mouseDown(ev) }
        }
        func key(_ code: UInt16) -> Bool {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0, windowNumber: w.windowNumber,
                             context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code).map(arrows.handle) ?? false
        }
        arrows.picked = made[3].id
        check("lists.keysNeedAClick", !key(126) && names() == "31245")
        click(260)
        check("lists.clickArms", arrows.ready)
        check("lists.upMoves", key(126) && names() == "31425")
        check("lists.downMoves", key(125) && key(125) && names() == "31254")
        check("lists.bottomSwallowed", key(125) && names() == "31254")
        check("lists.otherKeyGivesBack", !key(124) && !key(125) && names() == "31254")
        click(260); click(515)          // in the list, then on the tabs above it
        check("lists.clickElsewhereGivesBack", !key(125) && names() == "31254")
        w.close()

        // Pictures, taken in a window: a list outside one draws no rows.
        func rows(_ v: NSView?) -> Int {
            guard let v else { return 0 }
            return max((v as? NSTableView)?.numberOfRows ?? 0, v.subviews.map { rows($0) }.max() ?? 0)
        }
        func photo(_ view: some View, _ size: CGSize, _ name: String) async -> Int {
            let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: 60, y: 60), size: size), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Signal.surface).preferredColorScheme(.dark))
            w.orderFront(nil)
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            defer { w.close() }
            guard let v = w.contentView,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 0 }
            rep.size = size
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: pictures.appendingPathComponent(name))
            return rows(v)
        }
        let shown = [("Sunday Worship", 9), ("Walk-in Slides", 4), ("Youth Night", 7), ("Communion", 3), ("Christmas Eve", 11), ("Baptism Sunday", 6)].map { n, count in
            Playlist(name: n, items: (0..<count).map { _ in PlaylistItem(kind: .placeholder("Song")) })
        }
        store.editShow { $0.playlists = shown.reversed(); $0.playlistOrder = [] }
        ui.playlistID = shown[0].id
        ui.mode = .operate; ui.sidebar = .lists
        check("lists.everyPlaylistShown", await photo(Sidebar(), CGSize(width: 300, height: 400), "playlists_show.png") == 6)
        ui.mode = .program; ui.sidebar = .lists
        _ = await photo(Sidebar(), CGSize(width: 280, height: 400), "playlists_edit.png")
        _ = await photo(Sidebar(), CGSize(width: 460, height: 400), "playlists_edit_wide.png")
        store.editShow { $0.playlists = made }
        live.perform(.clearAll, source: "test")
        ui.playlistID = made[2].id
        var next = UIState(); next.openLastService()
        check("lists.lastServiceBack", next.playlistID == made[2].id)
        store.editShow { $0.playlists.removeAll { $0.id == made[2].id } }
        next = UIState(); next.openLastService()
        check("lists.deletedServiceFallsBack", next.playlistID == store.currentPlaylist?.id && next.playlistID != nil)

        // Planning Center: only the songs, at the end, once.
        var owned = Presentation(name: "Named Otherwise Here", kind: .song,
                                 groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("Lanterns on the hill")])])
        owned.ccli.songNumber = "7000001"
        store.update(owned)
        func item(_ n: Int, _ title: String, _ kind: String, _ song: String? = nil) -> [String: Any] {
            ["type": "Item", "id": "\(n)", "attributes": ["title": title, "item_type": kind, "sequence": n],
             "relationships": song.map { ["song": ["data": ["type": "Song", "id": $0]], "arrangement": ["data": ["type": "Arrangement", "id": $0]]] } ?? [:]]
        }
        let plan: [String: Any] = [
            "data": [item(4, "PCO Missing", "song", "3"), item(1, "Worship", "header"), item(2, "PCO Owned", "song", "1"),
                     item(3, "PCO New", "song", "2"), item(5, "Announcements", "item"), item(6, "PCO Owned", "song", "1")],
            "included": [["type": "Song", "id": "1", "attributes": ["title": "PCO Owned", "ccli_number": 7000001]],
                         ["type": "Song", "id": "2", "attributes": ["title": "PCO New", "ccli_number": NSNull()]],
                         ["type": "Arrangement", "id": "2", "attributes": ["name": "Default", "lyrics": "Verse 1\nRivers made of glass"]],
                         ["type": "Song", "id": "3", "attributes": ["title": "PCO Missing"]]],
        ]
        let into = made[0].id, header = PlaylistItem(kind: .header("Pre-service"))
        store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == into }) { s.playlists[i].items = [header] } }
        let lines = (try? PlanningCenter.addSongs(plan, to: into)) ?? []
        let built = store.presentations.first { $0.name == "PCO New" }?.id ?? UUID()
        func kinds() -> [PlaylistItemKind] { store.playlist(into)?.items.map(\.kind) ?? [] }
        check("pco.onlySongsAtTheEnd", kinds() == [.header("Pre-service"), .presentation(owned.id), .presentation(built), .placeholder("PCO Missing"), .presentation(owned.id)])
        check("pco.saysEach", lines.count == 4)
        _ = try? PlanningCenter.addSongs(plan, to: into)
        check("pco.againAddsNothing", kinds().count == 5)
        let found = Presentation(name: "PCO Missing", kind: .song, groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("Found")])])
        store.update(found)
        _ = try? PlanningCenter.addSongs(plan, to: into)
        check("pco.placeholderFilled", kinds().count == 5 && kinds()[3] == .presentation(found.id))
        check("pco.playlistGone", (try? PlanningCenter.addSongs(plan, to: UUID())) == nil)

        // The whole way, through the stand-in server run_selftests.sh starts.
        if PlanningCenter.testToken != nil {
            let plans = (try? await PlanningCenter.plans("111")) ?? [], past = (try? await PlanningCenter.recentPlans("111")) ?? []
            check("pco.plansListed", plans.map(\.id) == ["9001"] && past.map(\.id) == ["8990"])
            let count = kinds().count
            let got = try? await PlanningCenter.importSongs(serviceType: "111", plan: "9001", into: into)
            check("pco.importedFromServer", got?.count == 2 && kinds().count == count + 2)
            _ = await photo(PlanningCenterSheet(playlist: shown[0]), CGSize(width: 480, height: 420), "planning_center.png")
        }
    }
}
#endif
