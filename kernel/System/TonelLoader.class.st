"Loads one Tonel file into the running image (module 8e; Smalltalk readTonel:): defines the class or redefines the existing one through ClassBuilder, with the file's methods as the class's whole method set on both sides, made in the same primitive call that changes the shape, so a file that renames an instance variable and the methods that use it loads in one step; the file's class-level types become the class's (Types 1). An Extension's methods are compiled into their class one by one."
Class {
	#name : #TonelLoader,
	#superclass : #Object
}

{ #category : #loading }
TonelLoader class >> basicLoad: aDocument package: aPackageOrNil tag: aTagOrNil [
	| cls sup existing methods types old |
	aDocument isExtension ifTrue: [^ self loadExtension: aDocument].
	sup := aDocument superclassName ifNotNil: [:n | Smalltalk at: n asSymbol ifAbsent: [^ ClassDefinitionError new signal: aDocument name , ': no superclass ' , n]].
	existing := Smalltalk at: aDocument name asSymbol ifAbsent: [nil].
	cls := ClassBuilder define: aDocument name superclass: sup
		instanceVariableNames: (existing ifNil: [aDocument instVarNames] ifNotNil: [:c | c instVarNames])
		classVariableNames: (existing ifNil: [aDocument classVarNames] ifNotNil: [:c | c classVarNames])
		classInstanceVariableNames: (existing ifNil: [aDocument classInstVarNames] ifNotNil: [:c | c class instVarNames])
		package: aPackageOrNil tag: aTagOrNil kind: aDocument kind comment: aDocument comment.
	methods := IdentityDictionary new.
	methods at: cls put: OrderedCollection new; at: cls class put: OrderedCollection new.
	aDocument methods do: [:m |
		(methods at: ((m at: 1) ifTrue: [cls class] ifFalse: [cls])) add: (Array with: (m at: 3) with: ((m at: 2) isEmpty ifTrue: [nil] ifFalse: [(m at: 2) asSymbol]))].
	"Types 1: the file's types are the class's, none when it writes none. Types 2: with its signatures without a method; another package's signatures of the class stay while no method of their selector came with the file."
	old := Smalltalk typesOf: cls.
	types := aDocument classTypes ifNil: [ClassTypes new].
	types keepSignaturesOf: old except: (Smalltalk packageOf: cls).
	"The variables' types change with the variables, in one step (ClassBuilder); the signatures a method of the file takes the place of go when its methods are there."
	ClassBuilder redefine: cls instanceVariableNames: aDocument instVarNames classVariableNames: aDocument classVarNames
		classInstanceVariableNames: aDocument classInstVarNames methods: methods types: types.
	#(false true) do: [:meta | | b |
		b := meta ifTrue: [cls class] ifFalse: [cls].
		(types signatureSelectorsMeta: meta) do: [:sel | (b includesSelector: sel) ifTrue: [types removeSignatureAt: sel meta: meta]]].
	Smalltalk noteTypes: types of: cls.
	Smalltalk noteChange: #class of: nil in: cls.
	^ cls
]

{ #category : #loading }
TonelLoader class >> load: aDocument [
	"The file's class with no place of its own: an existing class keeps its package and tag, a new one gets the session's package or the default and no tag."
	^ self load: aDocument package: nil tag: nil
]

{ #category : #loading }
TonelLoader class >> load: aDocument package: aPackageOrNil tag: aTagOrNil [
	"Types 2: the whole load is one change to the change listener (Smalltalk changesDuring:)."
	^ Smalltalk changesDuring: [self basicLoad: aDocument package: aPackageOrNil tag: aTagOrNil]
]

{ #category : #loading }
TonelLoader class >> load: aDocument path: aPath [
	"The file at aPath, relative to its package's directory: the class takes its tag from the path (TonelReader tagOfPath:), in the package it has (an existing class), else the session's or the default one (tags as subdirectories)."
	| tag existing |
	tag := TonelReader tagOfPath: aPath.
	aDocument isExtension ifTrue: [^ self loadExtension: aDocument].
	existing := Smalltalk at: aDocument name asSymbol ifAbsent: [nil].
	^ self load: aDocument
		package: (existing ifNil: [ClassBuilder newClassPackage ifNil: [ClassBuilder defaultPackage]] ifNotNil: [:c | Smalltalk packageOf: c])
		tag: tag
]

{ #category : #loading }
TonelLoader class >> loadExtension: aDocument [
	"An Extension's methods compiled one by one, then its signatures without a method added (Types 2)."
	| cls |
	cls := Smalltalk at: aDocument name asSymbol ifAbsent: [^ ClassDefinitionError new signal: 'an extension of unknown class ' , aDocument name].
	aDocument methods do: [:m | | b |
		b := (m at: 1) ifTrue: [cls class] ifFalse: [cls].
		b compile: (m at: 3) classified: ((m at: 2) isEmpty ifTrue: [nil] ifFalse: [m at: 2])].
	aDocument signatures do: [:g | | b |
		b := (g at: 1) ifTrue: [cls class] ifFalse: [cls].
		b signature: (g at: 4) classified: ((g at: 2) isEmpty ifTrue: [nil] ifFalse: [g at: 2])].
	^ cls
]
