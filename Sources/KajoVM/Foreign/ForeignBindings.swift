// Calling C from apps, part 3 (docs/modules/ffi-apps.md): the bindings of an
// image that no VM runs, read as `kajo aot` reads its methods. A Release
// app's build makes the app's table of C functions from them.

/// A method whose primitive is 173.
package struct ForeignBindingInfo: Equatable, Sendable {
    /// The class the method is in, without ` class`, and `Class>>selector`
    /// or `Class class>>selector`.
    package let className: String
    package let method: String
    package let function: String
    /// The library's file on the system asked about (`foreignLibraryFile`:
    /// empty for the process itself), as the VM looks it up there; nil when
    /// the class names none.
    package let library: String?

    package init(className: String, method: String, function: String, library: String?) {
        self.className = className
        self.method = method
        self.function = function
        self.library = library
    }
}

extension Image {
    /// Every binding of the image, by its method's name, each with its
    /// library's file on `system` (an app's build: its target's).
    package func foreignBindings(on system: ForeignSystem) -> [ForeignBindingInfo] {
        var methods: [Oop] = []
        var classes = [Bool](repeating: false, count: Int(WellKnown.method) + 1)
        classes[Int(WellKnown.method)] = true
        om.walkInstances(of: classes) { methods.append($0); return true }
        /// The pragmas of a method: each one's selector and arguments.
        func pragmas(_ m: Oop) -> [(selector: String, arguments: [Oop])] {
            let lits = om.load(m, MethodLayout.literals)
            return (0..<Int(om.count(of: lits))).compactMap { i in
                let p = om.load(lits, i)
                guard p.isObject, om.classIndex(of: p) == WellKnown.pragma, let s = symbolName(om.load(p, PragmaLayout.selector)) else { return nil }
                let a = om.load(p, PragmaLayout.arguments)
                guard a.isObject, om.classIndex(of: a) == WellKnown.array else { return (s, []) }
                return (s, (0..<Int(om.count(of: a))).map { om.load(a, $0) })
            }
        }
        let librarySelector = symbol("library")
        var out: [ForeignBindingInfo] = []
        for m in methods {
            let prim = om.load(m, MethodLayout.primitive)
            guard prim.isSmallInteger, prim.smallIntegerValue == 173, let name = methodName(m),
                  let types = pragmas(m).first(where: { $0.selector == "cfunction:types:" }), let first = types.arguments.first,
                  let function = symbolName(first) else { continue }
            // As `Foreign class>>libraryOf:`: the #library method the
            // binding's class answers to, its library pragma's arguments.
            var library: String? = nil
            let ci = om.load(om.load(m, MethodLayout.methodClass), ClassLayout.classIndex)
            if let librarySelector, ci.isSmallInteger, let l = lookup(UInt64(ci.smallIntegerValue), librarySelector),
               let p = pragmas(l).first(where: { $0.selector == "library:" || $0.selector == "library:macOS:linux:" }) {
                library = foreignLibraryFile(p.arguments.map { symbolName($0) }, on: system)
            }
            let holder = name.components(before: ">>")
            out.append(ForeignBindingInfo(className: holder.hasSuffix(" class") ? String(holder.dropLast(6)) : holder, method: name,
                                          function: function, library: library))
        }
        return out.sorted { $0.method < $1.method }
    }
}

private extension String {
    /// The text before the first `mark` (all of it when there is none).
    func components(before mark: String) -> String {
        firstRange(of: mark).map { String(self[..<$0.lowerBound]) } ?? self
    }
}
