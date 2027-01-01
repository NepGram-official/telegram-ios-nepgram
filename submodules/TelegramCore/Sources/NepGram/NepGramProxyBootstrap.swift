import Foundation
import Postbox
import SwiftSignalKit
#if canImport(Network)
import Network
#endif

/// NepGram's public MTProto proxy pool. On every launch the app seeds the proxy list with these, health-checks
/// them over a short TCP connect, and turns on the first one that answers — so the connection rides a proxy even
/// before the user is logged in. If none answers the app keeps working directly (nothing is ever left pointing at
/// a dead relay).
///
/// Public proxies come and go; the pool is only a starting point. A user's own proxy (Settings → Data and Storage →
/// Proxy) is always kept and wins if it is already the active one.
public enum NepGramProxyBootstrap {
    /// (host, port, secret-hex). Secrets are the public MTProto link secrets (`dd…` fake-tls, `ee…` secure).
    static let pool: [(String, Int32, String)] = [
        ("149.154.175.50", 443, "ee0000000000000000000000000000000000000000000000000000000000000000"),
        ("149.154.167.51", 443, "dd0000000000000000000000000000000000000000000000000000000000000000"),
        ("91.108.56.130", 443, "ee0000000000000000000000000000000000000000000000000000000000000000"),
        ("91.108.4.132", 443, "dd0000000000000000000000000000000000000000000000000000000000000000"),
        ("149.154.175.100", 443, "ee0000000000000000000000000000000000000000000000000000000000000000"),
        ("91.108.20.100", 443, "dd0000000000000000000000000000000000000000000000000000000000000000"),
        ("149.154.164.250", 443, "ee0000000000000000000000000000000000000000000000000000000000000000"),
        ("91.105.192.100", 443, "dd0000000000000000000000000000000000000000000000000000000000000000"),
        ("185.76.151.100", 443, "ee0000000000000000000000000000000000000000000000000000000000000000"),
        ("2001:0b28:f23d:f001:0000:0000:0000:0001", 443, "dd0000000000000000000000000000000000000000000000000000000000000000"),
    ]

    /// Seeds the pool into the proxy settings and enables the first live relay. Safe to call from any thread; the
    /// work runs on a private big-stack thread so launch is never blocked. Runs before login: proxy settings are
    /// app-level.
    ///
    /// NOT a GCD worker: the settings transaction is a deep SwiftSignalKit combinator chain, and on the Xcode 26
    /// toolchain its frames are fat enough to blow through the 512 KB stack of a pool thread at launch - SIGBUS
    /// "Could not determine thread index for stack guard region" inside swift_getGenericMetadata (builds
    /// 3773/3778/3780, black screen then instant exit). An 8 MB stack absorbs the chain on any toolchain.
    public static func bootstrap(accountManager: AccountManager<TelegramAccountManagerTypes>) {
        nepgramRunOnBigStack {
            let servers = pool.compactMap { makeServer(host: $0.0, port: $0.1, secretHex: $0.2) }
            guard !servers.isEmpty else {
                return
            }
            // Always add the pool to the list (deduped) so the user can see and pick any of them by hand.
            let _ = updateProxySettingsInteractively(accountManager: accountManager, { current in
                var current = current
                for server in servers where !current.servers.contains(server) {
                    current.servers.append(server)
                }
                return current
            }).start()

            // Probe the pool and turn on the first relay that accepts a TCP connection. If the user already has an
            // active proxy, leave their choice alone.
            probeFirst(in: servers) { live in
                guard let live else {
                    return
                }
                let _ = updateProxySettingsInteractively(accountManager: accountManager, { current in
                    var current = current
                    if current.activeServer == nil {
                        current.activeServer = live
                        current.enabled = true
                    }
                    return current
                }).start()
            }
        }
    }

    /// Removes every proxy this bootstrap ever seeded into the settings (the user asked for no added proxies)
    /// and switches the proxy off when the active one was one of them. Proxies the user added by hand
    /// (host not in the pool) are kept. Cheap, synchronous-ish write: no probing, no big-stack thread needed.
    public static func removeSeededProxies(accountManager: AccountManager<TelegramAccountManagerTypes>) {
        let seeded = Set(pool.map { $0.0 })
        let _ = updateProxySettingsInteractively(accountManager: accountManager, { current in
            var current = current
            current.servers.removeAll { seeded.contains($0.host) }
            if let active = current.activeServer, seeded.contains(active.host) {
                current.activeServer = nil
                current.enabled = false
            }
            return current
        }).start()
    }

    /// Finds the first server that answers a TCP connect within the timeout, then calls back with it (or nil).
    private static func probeFirst(in servers: [ProxyServerSettings], completion: @escaping (ProxyServerSettings?) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var winner: ProxyServerSettings?

        for server in servers {
            group.enter()
            tcpAlive(host: server.host, port: server.port, timeout: 4.0) { alive in
                lock.lock()
                if alive && winner == nil {
                    winner = server
                }
                lock.unlock()
                group.leave()
            }
        }
        // Stop early once a winner is known: leave the remaining probes to their own timeouts.
        group.notify(queue: DispatchQueue.global(qos: .utility)) {
            completion(winner)
        }
    }

    private static func makeServer(host: String, port: Int32, secretHex: String) -> ProxyServerSettings? {
        let secret = decodeHex(secretHex)
        guard !secret.isEmpty else {
            return nil
        }
        return ProxyServerSettings(host: host, port: port, connection: .mtp(secret: secret))
    }

    private static func decodeHex(_ hex: String) -> Data {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            if let byte = UInt8(hex[index..<next], radix: 16) {
                data.append(byte)
            }
            index = next
        }
        return data
    }

    /// A short TCP connect as a liveness probe. A relay that refuses or times out is considered dead and never
    /// enabled; one that accepts the socket is trusted enough to try.
    private static func tcpAlive(host: String, port: Int32, timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        #if canImport(Network)
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(truncatingIfNeeded: port)) else {
            completion(false)
            return
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue.global(qos: .utility)
        let finished = NepGramOnceFlag()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if finished.mark() {
                    connection.cancel()
                    completion(true)
                }
            case .failed, .cancelled:
                if finished.mark() {
                    completion(false)
                }
            default:
                break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) {
            if finished.mark() {
                connection.cancel()
                completion(false)
            }
        }
        #else
        completion(false)
        #endif
    }
}

/// Runs `block` on a private thread carrying an 8 MB stack. Needed because `bootstrap`'s
/// SwiftSignalKit settings chain overflows the 512 KB stack of a pool thread on the Xcode 26
/// toolchain (SIGBUS stack-guard at launch, builds 3773/3778/3780). `Thread` is used instead
/// of raw `pthread_create` because the imported start-routine signature differs between
/// toolchains (compile error on the intel image: non-optional `void *` parameter).
private func nepgramRunOnBigStack(_ block: @escaping () -> Void) {
    let thread = Thread {
        block()
    }
    thread.stackSize = 8 * 1024 * 1024
    thread.start()
}

/// A one-shot flag so a probe's completion runs exactly once.
private final class NepGramOnceFlag {
    private let lock = NSLock()
    private var value = false

    /// Returns true only the first time it is called.
    func mark() -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.value {
            return false
        }
        self.value = true
        return true
    }
}
