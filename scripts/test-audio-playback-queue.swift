import Foundation

@main
struct AudioPlaybackQueueTests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let a = try track("A", in: folder)
        let b = try track("B", in: folder)
        let c = try track("C", in: folder)
        let d = try track("D", in: folder)
        let e = try track("E", in: folder)
        let missing = try track("Missing", in: folder, exists: false)

        var queue = AudioPlaybackQueue()
        queue.replace(with: [a, b, c, d], startingAt: 1)
        expect(queue.currentItem == b && upcoming(queue) == [c, d], "ordered queue starts after current")
        queue.insert(e, playNext: true)
        queue.insert(a, playNext: false)
        expect(upcoming(queue) == [e, c, d, a], "play next and append preserve the active song")
        expect(queue.moveUpcoming(at: 4, by: -1), "move an upcoming track earlier")
        expect(queue.removeUpcoming(at: 2), "remove an upcoming track")
        expect(!queue.removeUpcoming(at: 1), "protect current track")
        expect(queue.currentItem == b && upcoming(queue) == [d, c, a], "edits maintain actual play order")
        expect(queue.move(by: 1, wraps: false) && queue.currentItem == d, "ordered playback follows edits")

        expect(queue.restore(items: [a, b, c, d], currentIndex: 2, isShuffled: true, shuffledOrder: [3, 2, 0, 1]), "restore a valid shuffle")
        expect(queue.position == 1 && upcoming(queue) == [a, b], "shuffle excludes previous tracks")
        queue.insert(e, playNext: true)
        expect(upcoming(queue) == [e, a, b], "play next works with shuffle")
        expect(queue.moveUpcoming(at: 1, by: -1), "reorder shuffle independently of library indices")
        expect(queue.removeUpcoming(at: 0), "remove a shuffled track with a lower storage index")
        expect(queue.currentItem == c && upcoming(queue) == [e, b], "shuffle edits preserve the current song")
        expect(queue.move(by: 1, wraps: false) && queue.currentItem == e, "shuffled playback follows edits")
        expect(queue.move(by: 1, wraps: false) && queue.currentItem == b, "shuffled suffix remains intact")
        expect(queue.move(by: 1, wraps: true) && queue.currentItem == d, "repeat wraps to the first shuffled track")

        expect(queue.restore(items: [missing, a, b, c], currentIndex: 2, isShuffled: false, shuffledOrder: []), "surviving current track retains its saved progress")
        expect(queue.currentIndex == 1 && queue.currentItem == b, "missing earlier file remaps the current index")
        expect(queue.restore(items: [missing, a, b, c], currentIndex: 2, isShuffled: true, shuffledOrder: [3, 2, 0, 1]), "valid shuffle survives file removal")
        expect(queue.currentItem == b && upcoming(queue) == [a], "remapped shuffle preserves surviving relative order")
        expect(!queue.restore(items: [a, missing, b], currentIndex: 1, isShuffled: true, shuffledOrder: [0, 1, 2]), "replacement must start at zero")
        expect(queue.currentItem == b, "when saved track is gone resume the next surviving track")
        expect(!queue.restore(items: [missing], currentIndex: 0, isShuffled: true, shuffledOrder: [0]), "an empty restored queue has no saved selection")
        queue.insert(a, playNext: true)
        expect(queue.currentItem == a && upcoming(queue).isEmpty, "first insertion works in an empty shuffled queue")
        print("Audio playback queue tests passed.")
    }

    private static func track(_ name: String, in folder: URL, exists: Bool = true) throws -> LibraryItem {
        let url = folder.appendingPathComponent(name).appendingPathExtension("mp3")
        if exists { try Data().write(to: url) }
        return LibraryItem(url: url, name: name, kind: .music, byteCount: 0,
                           modifiedAt: .distantPast, isDirectory: false, relativePath: name)
    }

    private static func upcoming(_ queue: AudioPlaybackQueue) -> [LibraryItem] {
        queue.upcomingIndices.map { queue.items[$0] }
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        precondition(condition(), message)
    }
}
