# HonestEQ app

The SwiftUI app. It edits profiles and device settings, and the daemon plays them. See [How it works](../docs/how-it-works.md).

```bash
./build.sh                           # build/HonestEQ.app
./build.sh debug                     # faster build
swift test --build-system native     # tests
open build/HonestEQ.app
```

The build is for the architecture of your Mac, and is signed ad hoc. It needs Xcode 26 or later. The app runs on macOS 14 (Sonoma) or later.
