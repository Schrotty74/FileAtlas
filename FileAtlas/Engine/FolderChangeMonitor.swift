//
//  FolderChangeMonitor.swift
//  FileAtlas
//
//  Meldet Änderungen in den überwachten Ordnern über FSEvents.
//

import CoreServices
import Foundation

final class FolderChangeMonitor {
    let roots: [URL]
    private let onChange: @MainActor () -> Void
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "FileAtlas.FolderChangeMonitor")

    init(roots: [URL], onChange: @escaping @MainActor () -> Void) {
        self.roots = roots
        self.onChange = onChange
    }

    @MainActor
    deinit { stop() }

    func start() {
        stop()
        let paths = roots.map { $0.path(percentEncoded: false) } as CFArray
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let monitor = Unmanaged<FolderChangeMonitor>.fromOpaque(info).takeUnretainedValue()
            let onChange = monitor.onChange
            Task { @MainActor in onChange() }
        }
        stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.0,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        )
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        // Eine schon laufende Meldung greift noch auf diesen Monitor zu. Erst wenn sie
        // fertig ist, darf er freigegeben werden. Der Callback wartet nie auf den Main Actor.
        queue.sync {}
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
