// The app's whole Swift, the same for every target: the bundled image
// to Kajo. Debug adds the development half, which serves the
// development protocol from launch, and on the Mac the compiler, which
// runs the hot JIT; Release links none of it.

import KajoApp
#if DEBUG
import KajoAppDevelopment
#if os(macOS)
import KajoAppJit
#endif
#endif

@main enum Main {
    static func main() {
        let app = KajoAppConfiguration(name: "Sample", appClass: "SampleApp")
        #if DEBUG && os(macOS)
        KajoApplication.main(app, development: Development(), compiler: KajoAppJit.compiler)
        #elseif DEBUG
        KajoApplication.main(app, development: Development())
        #else
        KajoApplication.main(app)
        #endif
    }
}
