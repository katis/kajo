"Calling C (docs/modules/ffi-structures.md): a C structure. A subclass declares the structure's fields as its typed instance variables, in C's order, those of a structure superclass first: #instVars : ['seconds <Int64>', 'microseconds <Int32>']. A field's type is Int8 to UInt64, Float32, Double, CBool, ExternalAddress, or another structure class, which lies inside. An instance is an ordinary object; a binding declares <TimeVal> to pass one by value and <Pointer[TimeVal]> to pass one by pointer (nil is NULL), and the VM packs its variables into C's layout before the call and writes them back after a call by pointer. The class keeps its layout for the VM (layout), made by the image build and anew whenever a structure is defined or changed; the VM trusts nothing in it. new answers one with every field 0, 0.0, false or nil."
Class {
	#name : #CStruct,
	#superclass : #Object,
	#classInstVars : [
		'layout'
	]
}

{ #category : #initialization }
CStruct >> initialize [
	"Every field as C's = {0}: 0, 0.0, false, nil for an address, a new structure for a nested one."
	| layout kinds variable nested depth |
	layout := self class layout.
	layout isArray ifFalse: [^ self].
	kinds := layout first.
	variable := 0.
	nested := 1.
	depth := 0.
	2 to: kinds size - 1 do: [:i | | k |
		k := kinds at: i.
		k = 13 ifTrue: [depth := depth - 1].
		depth = 0 ifTrue: [
			k = 12 ifTrue: [
				nested := nested + 1.
				self instVarAt: (variable := variable + 1) put: (layout at: nested) new].
			(k = 9 or: [k = 10]) ifTrue: [self instVarAt: (variable := variable + 1) put: 0.0].
			k <= 8 ifTrue: [self instVarAt: (variable := variable + 1) put: 0].
			k = 11 ifTrue: [self instVarAt: (variable := variable + 1) put: nil].
			k = 15 ifTrue: [self instVarAt: (variable := variable + 1) put: false]].
		k = 12 ifTrue: [depth := depth + 1]]
]

{ #category : #accessing }
CStruct class >> layout [
	"What the VM reads when it resolves a binding that names this class: an Array of the fields' kinds, a ByteArray, and then the class of each field that is a structure, in order; a String that says why the class is no structure; or nil while the class changes."
	^ layout
]

{ #category : #layout }
CStruct class >> fieldTypes: typesOf [
	"{class. name. type's text or nil} for each instance variable, those of the structure superclasses first. typesOf answers a class's ClassTypes or nil."
	| chain c |
	chain := OrderedCollection new.
	c := self.
	[c == CStruct] whileFalse: [
		chain addFirst: c.
		c := c superclass].
	^ chain inject: #() into: [:all :each | | types |
		types := typesOf value: each.
		all , ((Smalltalk definitionOf: each) instVarNames collect: [:n | {each. n. types ifNotNil: [types typeOf: n]}]) asArray]
]

{ #category : #layout }
CStruct class >> forgetLayoutsWith: aClass [
	"aClass's variables are about to change, or it is to go: it, its subclasses and every structure that holds one of them have no layout until refreshLayouts, so a call that passes one meanwhile is refused and none packs by the old layout. Sent by one that holds the registry's lock until it has sent refreshLayouts too, so no other Process makes a layout of a class half changed."
	| affected |
	affected := nil.
	affected := [:c | c == aClass or: [(c inheritsFrom: aClass)
		or: [c layout isArray and: [(c layout copyFrom: 2 to: c layout size) anySatisfy: [:n | affected value: n]]]]].
	Smalltalk registry: [
		(CStruct allSubclasses select: [:c | affected value: c]) do: [:c | c setLayout: nil]]
]

{ #category : #layout }
CStruct class >> kindOf: aString [
	"The byte of a field's C type, as the VM reads a layout, or nil. 12 opens a nested structure and 13 closes it; 15 is a CBool, a byte that is true or false here."
	| i |
	i := #('Int8' 'UInt8' 'Int16' 'UInt16' 'Int32' 'UInt32' 'Int64' 'UInt64' 'Float32' 'Double' 'ExternalAddress') indexOf: aString.
	i > 0 ifTrue: [^ i].
	^ aString = 'CBool' ifTrue: [15] ifFalse: [nil]
]

{ #category : #layout }
CStruct class >> layoutWith: typesOf inside: classes [
	"This class's layout made from its variables' types, or a String that says why it is no structure. classes are those this one is a field of, so none holds itself."
	| kinds nested no fields |
	no := [:why | ^ self name , ' is no C structure: ' , why].
	(classes includes: self) ifTrue: [no value: 'it holds itself'].
	fields := self fieldTypes: typesOf.
	fields isEmpty ifTrue: [no value: 'it has no variables'].
	kinds := OrderedCollection with: 12.
	nested := OrderedCollection new.
	fields do: [:f | | name type kind c inner |
		name := 'the variable ' , (f at: 2).
		type := f at: 3.
		type isNil ifTrue: [no value: name , ' has no type'].
		(type substrings size = 1) ifTrue: [type := type substrings first].
		kind := self kindOf: type.
		kind isNil
			ifFalse: [kinds add: kind]
			ifTrue: [
				c := Smalltalk classNamed: type.
				(c notNil and: [c inheritsFrom: CStruct]) ifFalse: [no value: name , ' has the type ' , type , ', which is no field''s'].
				inner := c layoutWith: typesOf inside: (classes copyWith: self).
				inner isString ifTrue: [no value: name , ': ' , inner].
				kinds addAll: inner first.
				nested add: c]].
	kinds add: 13.
	kinds size > 4096 ifTrue: [no value: 'it has too many fields'].
	^ ({(ByteArray withAll: kinds) beReadOnly} , nested asArray) beReadOnly
]

{ #category : #layout }
CStruct class >> recordLayouts: anArray [
	"The image build hands over every structure's variables' types, a release image's build too (which keeps no other type), in Smalltalk recordClassTypes:'s form: each structure class gets its layout before the image is sealed."
	| types |
	types := IdentityDictionary new.
	anArray do: [:s | types at: (Smalltalk at: (ClassTypes nameInRecord: s) asSymbol) put: (ClassTypes fromRecord: s)].
	CStruct refreshLayoutsWith: [:c | types at: c ifAbsent: [nil]]
]

{ #category : #layout }
CStruct class >> refreshLayouts [
	"A structure class was defined, changed or removed: each structure's layout made again from the types the image keeps, and put in its class when it is another than the one there. A binding resolved with the old one is resolved again at its next call: the VM compares the Array itself."
	self refreshLayoutsWith: [:c | Smalltalk typesOf: c]
]

{ #category : #layout }
CStruct class >> refreshLayoutsWith: typesOf [
	"Under the registry's lock: the types read and the layout made from them are of one moment, whatever other Process defines a class."
	Smalltalk registry: [
		CStruct allSubclasses do: [:c | | new |
			new := c layoutWith: typesOf inside: #().
			new = c layout ifFalse: [c setLayout: new]]]
]

{ #category : #layout }
CStruct class >> setLayout: anObject [
	layout := anObject
]
