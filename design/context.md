# MacVitals

A personal native macOS dashboard that answers two questions at a glance: how busy the whole Mac is, and whether the load is a short spike or persistent. Build with SwiftUI and the available Apple Command Line Tools.

The user requested the look of a car dashboard. The first version uses two original instrument faces with physical-style needles, distinct cyan and amber accents, and a compact telemetry panel below. The window follows the system's light and dark appearance. Use one sample per second, a 60-second time window, and an explicit state when readings are missing.

Acceptance: launch a standalone app, read live CPU and memory, show units and scale, and render useful, legible instruments and trends in both appearances. Use two columns at the minimum window size. CPU covers all cores as a single percentage. Memory reports an estimate that excludes reclaimable file cache.
