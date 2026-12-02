# MacVitals design QA

The dashboard passed the first version criteria in [context.md](context.md). The native macOS window opened on the local desktop. The app bundle passed strict signature verification.

- Reviewed dark appearance at 900 × 674 and light appearance at the 760 × 650 minimum. Both have two analog dials, readable scales, separate CPU and RAM histories, and visible units.
- Rendered loading and unavailable states from the same SwiftUI views. Missing readings leave the dial and trend blank with a status label.
- Verified system sampling on this Mac. In a short local load test CPU went from about 25% to 75%, then went back to about 22%. Memory readings reported 24 GiB of total RAM.
- Checked that the code supplies accessibility labels for readings and trends and honors Reduce Motion for needles. A manual VoiceOver pass was not performed.

[Dark preview](preview.png) uses sample data to show a full 60-second chart.
