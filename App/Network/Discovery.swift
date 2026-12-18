import Foundation
import Network

@MainActor @Observable final class Discovery {
  nonisolated static let service = "_simwatch._tcp"
  nonisolated static let port: NWEndpoint.Port = 48172
  private var browser: NWBrowser?
  private(set) var hosts: [String: NWEndpoint] = [:]
  private(set) var message = "Looking for a sharing Mac…"

  func start() {
    let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: .tcp)
    self.browser = browser
    browser.stateUpdateHandler = { [weak self, weak browser] state in
      MainActor.assumeIsolated {
        guard let self, self.browser === browser else { return }
        switch state {
        case .waiting, .failed:
          self.message = "Discovery unavailable. Allow Simwatch in Privacy & Security → Local Network or enter the host address."
        default: break
        }
      }
    }
    browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
      MainActor.assumeIsolated {
        guard let self, self.browser === browser else { return }
        var found: [String: NWEndpoint] = [:]
        for result in results {
          if case .service(let name, _, _, _) = result.endpoint, !name.hasPrefix("Simwatch-") { found[name] = result.endpoint }
        }
        self.hosts = found
      }
    }
    browser.start(queue: .main)
  }

  func stop() {
    browser?.cancel()
    browser = nil
  }
}
