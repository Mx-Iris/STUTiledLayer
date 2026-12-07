import AppKit
import STUTiledLayer
import Testing

@Suite(.serialized)
@MainActor
struct MemoryPressureMonitorTests {
    /// libdispatch cancels a source once its last external reference is released, so the monitor
    /// must keep its source alive for memory pressure notifications to be delivered at all.
    @Test("The memory pressure source stays registered after the first tiled layer starts it")
    func memoryPressureSourceStaysRegistered() async throws {
        _ = STUTiledLayer()
        // Give libdispatch time to process a released source on its manager queue.
        try await Task.sleep(for: .milliseconds(200))

        let monitorClass = try #require(NSClassFromString("STUMemoryPressureMonitor") as? NSObject.Type)
        let isMonitoringSelector = NSSelectorFromString("isMonitoring")
        try #require(monitorClass.responds(to: isMonitoringSelector),
                     "The monitor must report whether its source is still registered.")
        #expect(monitorClass.value(forKey: "isMonitoring") as? Bool == true)
    }
}
