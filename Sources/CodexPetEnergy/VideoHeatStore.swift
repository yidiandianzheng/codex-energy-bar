import Combine
import Foundation

@MainActor
final class VideoHeatStore: ObservableObject {
    static let shared = VideoHeatStore()
    private static let cacheKey = "videoWeeklyHeatSnapshot.v1"
    @Published private(set) var snapshot: VideoHeatSnapshot?
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private var lastSuccess: Date?

    private init() {
        let decoder = JSONDecoder()
        let cached = UserDefaults.standard.data(forKey: Self.cacheKey)
        let bundled = Bundle.main.url(forResource: "VideoHeatSnapshot", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
        snapshot = [cached, bundled].compactMap { data in
            data.flatMap { try? decoder.decode(VideoHeatSnapshot.self, from: $0) }
        }.filter { !$0.entries.isEmpty }.max { $0.through < $1.through }
    }

    func refresh(force: Bool) {
        guard !loading else { return }
        if !force, let lastSuccess, Date().timeIntervalSince(lastSuccess) < 3_600 { return }
        loading = true
        failed = false
        Task {
            defer { loading = false }
            do {
                let latest = try await VideoHeatSnapshot.fetch()
                guard !latest.entries.isEmpty, latest.through >= (snapshot?.through ?? "") else {
                    failed = true
                    return
                }
                snapshot = latest
                lastSuccess = Date()
                if let data = try? JSONEncoder().encode(latest) {
                    UserDefaults.standard.set(data, forKey: Self.cacheKey)
                }
            } catch {
                failed = true
            }
        }
    }
}
