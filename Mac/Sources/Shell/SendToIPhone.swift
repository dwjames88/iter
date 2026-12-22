import AppKit
import Foundation
import IterFeatures

/// File ▸ Send to iPhone: writes an `.iter` v2 file and offers it to AirDrop. The file merges into the iPhone's library by id,
/// so a trip sent again updates in place. The file lives in a folder of its own, which is removed when the share ends, whether it was
/// shared, failed or was cancelled (A62 (10) (b)).
extension WindowShell {
    func sendCurrentTripToIPhone() {
        guard case .trip(let id) = route else { return }
        do {
            guard let url = try SendFile.trip(id, from: library, in: sendFileDirectory) else { notice = .exportFailed("That trip is no longer in your library."); return }
            offer(url)
        } catch {
            notice = .exportFailed(error.localizedDescription)
        }
    }

    /// Asks first: the library file holds booking links, confirmation numbers and stay notes (R18-8). Nothing is written until "Send".
    func sendLibraryToIPhone() { showsSendLibraryConfirmation = true }

    func confirmSendLibraryToIPhone() {
        showsSendLibraryConfirmation = false
        do { offer(try SendFile.library(library, in: sendFileDirectory)) } catch { notice = .exportFailed(error.localizedDescription) }
    }

    private func offer(_ url: URL) {
        if let offerSendFile { offerSendFile(url) } else { offerToAirDrop(url) }
    }

    /// The share of `url` is in flight: its folder is removed when it ends, however it ends. Held here until then.
    @discardableResult
    func trackSend(_ url: URL) -> SendFileCleanup {
        let cleanup = SendFileCleanup(url: url) { [weak self] done in self?.activeSends.removeAll { $0 === done } }
        activeSends.append(cleanup)
        return cleanup
    }

    private func offerToAirDrop(_ url: URL) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [url]) else {
            SendFile.remove(url)   // nothing will ever share it
            notice = .exportFailed("AirDrop isn't available on this Mac right now. Use Export instead and move the file yourself.")
            return
        }
        service.delegate = trackSend(url)
        service.perform(withItems: [url])
    }
}

/// Removes a share's send folder when the share ends: `didShareItems` after it went, `didFailToShareItems` when it failed or the user cancelled
/// (a cancel arrives as an error). Whichever comes, the folder goes, and a second report removes nothing.
@MainActor
final class SendFileCleanup: NSObject, NSSharingServiceDelegate {
    let url: URL
    private let ended: (SendFileCleanup) -> Void

    init(url: URL, ended: @escaping (SendFileCleanup) -> Void = { _ in }) {
        self.url = url
        self.ended = ended
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) { finish() }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) { finish() }

    private func finish() {
        SendFile.remove(url)
        ended(self)
    }
}
