"Calling C (docs/modules/ffi-call.md, ADR 0017). A binding is a method whose body is only a <cfunction: 'name'> pragma and whose pattern declares a C type for each argument and for the result; the compilers make its primitive 173. When the primitive does not answer (the function not resolved yet, a value that does not fit, a VM that calls no C) the method's body sends #foreignCall: to its Context, which comes here: the function is resolved through the library its class names (a class-side #library method with a <library: ... macOS: ... linux: ...> pragma), the values are checked, and the send is made again; or a ForeignError names the function and the reason."
Class {
	#name : #Foreign,
	#superclass : #Object
}

{ #category : #accessing }
Foreign class >> consumesPragmas [
	<consumesPragmas: #(#cfunction:types: #library: #library:macOS:linux:)>
	"A binding's pragma as the compilers keep it, and a binding class's library: declared here so the compiler does not warn."
	^ #(#cfunction:types: #library: #library:macOS:linux:)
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
	"Whether this VM calls C: a host that handed it the engine and allows it, on a development image."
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
Foreign class >> whyNot ^<String | Nil> [
	"Nil when this VM calls C, else why not."
	^ self primWhy: nil arguments: nil
]

{ #category : #calling }
Foreign class >> call: aMethod <CompiledMethod> receiver: anObject arguments: anArray <Array> ^<Dynamic> [
	"The body of a binding whose primitive did not answer. A second pass through here for the same send (the primitive failed again after every check passed) is an error, never a loop."
	| why r |
	ForeignRetry new signal ifNotNil: [:x | ^ self error: aMethod reason: 'the call could not be made'].
	why := self whyNot.
	why ifNotNil: [^ self error: aMethod reason: why].
	r := self primResolve: aMethod library: (self libraryOf: aMethod) addressClass: ExternalAddress.
	r == true ifFalse: [^ self error: aMethod reason: r].
	why := self primWhy: aMethod arguments: anArray.
	why ifNotNil: [^ self error: aMethod reason: why].
	^ [anObject perform: aMethod selector withArguments: anArray] on: ForeignRetry do: [:e | e resume: true]
]

{ #category : #calling }
Foreign class >> error: aMethod reason: aString [
	^ ForeignError new function: (self functionOf: aMethod); signal: aString
]

{ #category : #primitives }
Foreign class >> primResolve: aMethod library: names addressClass: aClass [
	"True, or why the binding's function was not resolved (a String)."
	<primitive: 174>
	^ 'this VM calls no C'
]

{ #category : #primitives }
Foreign class >> primWhy: aMethod arguments: anArray [
	"Nil, or what is wrong with calling aMethod with anArray (a String); with a nil method, why this VM calls no C, or nil."
	<primitive: 175>
	^ 'this VM calls no C'
]
