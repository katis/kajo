"Calling C (docs/modules/ffi-call.md, ADR 0017). A binding is a method whose body is only a <cfunction: 'name'> pragma and whose pattern declares a C type for each argument and for the result; the compilers make its primitive 173. When the primitive does not answer (the function not resolved yet, a value that does not fit, a VM that calls no C) the method's body sends #foreignCall: to its Context, which comes here: the function is resolved through the library its class names (a class-side #library method with a <library: ... macOS: ... linux: ...> pragma), the values are checked, and the method is called by itself (primitive 176); or a ForeignError names the function and the reason."
Class {
	#name : #Foreign,
	#superclass : #Object
}

{ #category : #accessing }
Foreign class >> consumesPragmas [
	<consumesPragmas: #(#cfunction:types: #cfunction:lengths: #errno #mainThread #library: #library:macOS:linux:)>
	"A binding's pragma as the compilers keep it (and since calling C, part 4c, <errno>; since part 4d, <mainThread>), and a binding class's library: declared here so the compiler does not warn."
	^ #(#cfunction:types: #cfunction:lengths: #errno #mainThread #library: #library:macOS:linux:)
]

{ #category : #accessing }
Foreign class >> functionOf: aMethod [
	"The C name a binding calls, or nil."
	| p |
	p := aMethod pragmas detect: [:x | x selector == #cfunction:types:] ifNone: [^ nil].
	^ p arguments first
]

{ #category : #accessing }
Foreign class >> isAvailable ^<Boolean> [
	"Whether this VM calls C: a host that handed it the engine and allows it (a Release app's: the functions of its table alone)."
	^ self whyNot isNil
]

{ #category : #accessing }
Foreign class >> libraryOf: aMethod [
	"The library a binding's class names: the arguments of the <library:> or <library:macOS:linux:> pragma of its class-side #library method, or nil."
	| m p |
	m := aMethod methodClass lookupSelector: #library.
	m ifNil: [^ nil].
	p := m pragmas detect: [:x | x selector == #library: or: [x selector == #library:macOS:linux:]] ifNone: [^ nil].
	^ p arguments
]

{ #category : #accessing }
Foreign class >> structuresOf: aMethod [
	"For each argument of a binding and then its result, the structure's class its type names, by value or as Pointer[Name], or nil. A release image finds a class by its name as any image does."
	^ (aMethod pragmas detect: [:x | x selector == #cfunction:types:]) arguments last collect: [:t | | n c |
		n := t asString.
		(n beginsWith: 'Pointer[') ifTrue: [n := n copyFrom: 9 to: n scalarCount - 1].
		c := Smalltalk classNamed: n.
		(c notNil and: [c inheritsFrom: CStruct]) ifTrue: [c] ifFalse: [nil]]
]

{ #category : #accessing }
Foreign class >> whyNot ^<String | Nil> [
	"Nil when this VM calls C, else why not."
	^ self primWhy: nil arguments: nil
]

{ #category : #calling }
Foreign class >> call: aMethod <CompiledMethod> receiver: anObject <Object> arguments: anArray <Array> ^<Dynamic> [
	"The body of a binding whose primitive did not answer: resolve its function, then call the method itself (primitive 176), never by its selector, so a binding reached through super or perform: calls this method and runs no override again. anObject is the receiver the binding was sent to; a C function takes none."
	| why r |
	why := self whyNot.
	why ifNotNil: [^ self error: aMethod reason: why].
	r := self primResolve: aMethod library: (self libraryOf: aMethod) addressClass: ExternalAddress spanClass: ByteSpan structures: (self structuresOf: aMethod).
	r == true ifFalse: [^ self error: aMethod reason: r].
	^ self primCall: aMethod arguments: anArray
]

{ #category : #calling }
Foreign class >> error: aMethod reason: aString [
	^ ForeignError new function: (self functionOf: aMethod); signal: aString
]

{ #category : #primitives }
Foreign class >> errno ^<Integer> [
	"Calling C, part 4c (docs/modules/ffi-views-errno.md): the C library's error number the running Process's last call of a binding marked <errno> left, read on the calling thread right after its function returned; 0 before any such call, in a new Process and after an image is resumed. A binding without <errno> reads nothing and changes nothing. The number means something only after a call that failed (by the function's own convention, usually a result of -1 or nil): C sets it on a failure and does not clear it on a success, so after a call that succeeded it can hold anything (usleep leaves 60 on the Mac though it succeeds)."
	<primitive: 181>
	^ 0
]

{ #category : #primitives }
Foreign class >> primCall: aMethod arguments: anArray [
	"The binding aMethod called with anArray's values, each read once; fails having called nothing, and then says why."
	<primitive: 176>
	^ self error: aMethod reason: ((self primWhy: aMethod arguments: anArray) ifNil: ['the call could not be made'])
]

{ #category : #primitives }
Foreign class >> primCallOf: aProcess [
	"Calling C, part 3: the name of the C function aProcess is in a call of now, or nil."
	<primitive: 179>
	^ nil
]

{ #category : #primitives }
Foreign class >> primHeld: anObject [
	"Calling C, part 3: whether C holds anObject's body in a call now (a become: of it is refused)."
	<primitive: 180>
	^ false
]

{ #category : #primitives }
Foreign class >> primResolve: aMethod library: names addressClass: aClass [
	"True, or why the binding's function was not resolved (a String)."
	<primitive: 174>
	^ 'this VM calls no C'
]

{ #category : #primitives }
Foreign class >> primResolve: aMethod library: names addressClass: aClass spanClass: aSpanClass [
	"Calling C, part 4c: as primResolve:library:addressClass:, and an argument of the class aSpanClass (exactly) is read as a part of a byte object where a ByteArray, an InOutBytes or an ExternalAddress is declared."
	<primitive: 174>
	^ 'this VM calls no C'
]

{ #category : #primitives }
Foreign class >> primResolve: aMethod library: names addressClass: aClass spanClass: aSpanClass structures: classes [
	"Structures: as primResolve:library:addressClass:spanClass:, and classes is an Array of each argument's structure class and the result's (nil: none), whose layouts the VM checks and copies."
	<primitive: 174>
	^ 'this VM calls no C'
]

{ #category : #primitives }
Foreign class >> primTake: anAddress [
	"Set anAddress's stamp to 0 and answer the stamp it had (0: taken already), in one step that no other taker and no termination can split."
	<primitive: 177>
	^ self primitiveFailed
]

{ #category : #primitives }
Foreign class >> primUses: aCell [
	"Calling C, part 2, part 6: how many calls are in progress on the memory whose cell is aCell (an ExternalBytes' own, whose stamp free takes)."
	<primitive: 178>
	^ self primitiveFailed
]

{ #category : #primitives }
Foreign class >> primWhy: aMethod arguments: anArray [
	"Nil, or what is wrong with calling aMethod with anArray (a String); with a nil method, why this VM calls no C, or nil."
	<primitive: 175>
	^ 'this VM calls no C'
]
