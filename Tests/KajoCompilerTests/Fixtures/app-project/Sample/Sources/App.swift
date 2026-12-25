// The app's whole Swift, the same for every target: the bundled image
// to Kajo. Debug adds the development half, which serves the
// development protocol from launch, and on the Mac the compiler, which
// runs the hot JIT; Release links none of it. With the project's
// KAJO_FOREIGN every build adds what calls C.

import KajoApp
#if DEBUG
import KajoAppDevelopment
#if os(macOS)
import KajoAppJit
#endif
#endif
#if KAJO_FOREIGN
import KajoForeign
#endif

@main enum Main {
    static func main() {
        let app = KajoAppConfiguration(name: "Sample", appClass: "SampleApp")
        #if DEBUG && os(macOS) && KAJO_FOREIGN
        KajoApplication.main(app, development: Development(), compiler: KajoAppJit.compiler, foreign: KajoForeign.engine)
        #elseif DEBUG && os(macOS)
        KajoApplication.main(app, development: Development(), compiler: KajoAppJit.compiler)
        #elseif DEBUG && KAJO_FOREIGN
        KajoApplication.main(app, development: Development(), foreign: KajoForeign.engine)
        #elseif DEBUG
        KajoApplication.main(app, development: Development())
        #elseif KAJO_FOREIGN
        KajoApplication.main(app, foreign: KajoForeign.engine)
        #else
        KajoApplication.main(app)
        #endif
    }
}
