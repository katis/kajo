"Defines, redefines and removes classes in the running image (module 8e), over the VM's primitives 145 (define), 146 (redefine: reshape every instance, replace every method by its recompiled self, replace the class pool) and 147 (remove). The kernel computes the shape and compiles; the VM re-checks everything the image build checks and refuses what would break it, with a String this class signals as a ClassDefinitionError. A redefinition changes nothing until every method compiled against the new shape and the VM accepted the whole change. Refused in a release image (InstallForbidden)."
Class {
	#name : #ClassBuilder,
	#superclass : #Object
}

{ #category : #defining }
ClassBuilder class >> defaultPackage [
	"The package of a class made with none named outside a development session: Unclassified, as before tags as subdirectories (the category a class made with none got), so every class has a package its file can be written into and the browser lists it."
	^ 'Unclassified'
]

{ #category : #defining }
ClassBuilder class >> define: aName superclass: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars package: aPackageOrNil tag: aTagOrNil kind: aKindOrNil comment: aCommentOrNil [
	"The class aName with this shape: a new class, or the existing class of that name (same superclass) reshaped. Names are Strings or Symbols; aKindOrNil a format kind (nil: the superclass's, as Tonel's #type absent). A package given places the class in it with aTagOrNil as its tag (nil: none, at the package's root); none given keeps an existing class's package and tag and gives a new one the default package (ClassBuilder defaultPackage) and no tag (tags as subdirectories)."
	| existing kind |
	self checkWritable: aName.
	existing := Smalltalk at: aName asSymbol ifAbsent: [nil].
	civars isNil ifTrue: [
		^ self define: aName superclass: aClass instanceVariableNames: ivars classVariableNames: cvars
			classInstanceVariableNames: (existing ifNil: [#()] ifNotNil: [:c | (Smalltalk definitionOf: c) classInstVarNames])
			package: aPackageOrNil tag: aTagOrNil kind: aKindOrNil comment: aCommentOrNil].
	kind := aKindOrNil ifNil: [self inheritedKindFrom: aClass] ifNotNil: [:k | k asSymbol].
	existing ifNotNil: [:c |
		c superclass == aClass ifFalse: [
			^ ClassDefinitionError new signal: aName , ' exists with the superclass ' , c superclass printString , ': redefining it under another superclass is not done'].
		(self kindOf: c) == kind ifFalse: [
			^ ClassDefinitionError new signal: aName , ' is ' , (self kindOf: c) , ': changing its format kind is not done'].
		self checkTag: aTagOrNil.
		self redefine: c instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars.
		aPackageOrNil ifNotNil: [:p | self place: c package: p tag: aTagOrNil].
		aCommentOrNil ifNotNil: [:t | c comment: t].
		^ c].
	^ self newClass: aName superclass: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars package: aPackageOrNil tag: aTagOrNil kind: kind comment: aCommentOrNil
]

{ #category : #defining }
ClassBuilder class >> newClass: aName superclass: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars package: aPackageOrNil tag: aTagOrNil kind: kind comment: aCommentOrNil [
	| own ownC cv spec result inherited inheritedC definition |
	self checkTag: aTagOrNil.
	own := (ivars collect: [:n | n asSymbol]) asArray.
	ownC := (civars collect: [:n | n asSymbol]) asArray.
	cv := (cvars collect: [:n | n asSymbol]) asArray.
	inherited := Smalltalk instanceVariableNamesOf: aClass.
	inheritedC := Smalltalk instanceVariableNamesOf: aClass class.
	spec := Array new: 9.
	spec at: 1 put: aName asSymbol; at: 2 put: aClass; at: 3 put: inherited , own; at: 4 put: inheritedC , ownC;
		at: 5 put: cv; at: 6 put: kind; at: 7 put: Binding; at: 8 put: inherited size; at: 9 put: inheritedC size.
	definition := ClassDefinition instVarNames: own classInstVarNames: ownC
		package: (aPackageOrNil ifNil: [self newClassPackage ifNil: [self defaultPackage]] ifNotNil: [:p | p asString])
		tag: (aPackageOrNil ifNil: [nil] ifNotNil: [aTagOrNil]) kind: kind comment: (aCommentOrNil ifNil: ['']).
	"The primitive and the definition's record under the registry's lock: a Process that finds the new class and asks for its definition waits for it (the tools test's fault, docs/modules/tools-test-fault.md)."
	result := Smalltalk registry: [ | r |
		r := Smalltalk primDefineClass: spec.
		r isString ifFalse: [Smalltalk noteDefinition: definition of: r].
		r].
	result isString ifTrue: [^ ClassDefinitionError new signal: result].
	Smalltalk forgetClassNames.
	(result inheritsFrom: CStruct) ifTrue: [CStruct refreshLayouts].
	Smalltalk noteChange: #class of: nil in: result.
	^ result
]

{ #category : #defining }
ClassBuilder class >> newClassPackage [
	"The package a class defined now belongs to: the one the active Process's development session names (module 9b), else none."
	^ DevProtocol packageOfActiveSession
]

{ #category : #defining }
ClassBuilder class >> place: aClass package: aPackage tag: aTagOrNil [
	"Put aClass in aPackage under aTagOrNil (nil: at the package's root). Its file moves with it the next time it is written (DevSession answers the old path to remove)."
	| d |
	self checkWritable: aClass name.
	self checkTag: aTagOrNil.
	d := Smalltalk definitionOf: aClass.
	d isNil ifTrue: [^ ClassDefinitionError new signal: aClass name , ' has no definition in the image'].
	d package: aPackage asString; tag: aTagOrNil.
	^ aClass
]

{ #category : #defining }
ClassBuilder class >> redefine: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars [
	^ self redefine: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars methods: nil
]

{ #category : #defining }
ClassBuilder class >> redefine: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars methods: aDictionaryOrNil [
	"The same, the types those the image keeps (types: nil)."
	^ self redefine: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars methods: aDictionaryOrNil types: nil
]

{ #category : #defining }
ClassBuilder class >> redefine: aClass instanceVariableNames: ivars classVariableNames: cvars classInstanceVariableNames: civars methods: aDictionaryOrNil types: aClassTypesOrNil [
	"Change aClass's own instance variables, class variables and class-side instance variables to these, keeping every value by name: one primitive call reshapes the instances of aClass and its subclasses, makes every method of theirs again against the new shape and installs them all, and replaces the pool. aDictionaryOrNil maps aClass and its class side to their new methods ({source. category} each, the whole of them: a method not among them goes), compiled in place of the recorded sources (TonelLoader). A method that does not compile refuses the whole change, naming every such method; nothing changes. aClassTypesOrNil are the class's types from now on (nil: those it has, without the removed variables')."
	| d own ownC cv oldCv shapes methods pools sources pending kept added removed newBindings result failures overrides structure |
	self checkWritable: aClass name.
	d := Smalltalk definitionOf: aClass.
	d isNil ifTrue: [^ ClassDefinitionError new signal: aClass name , ' has no definition in the image'].
	own := (ivars collect: [:n | n asSymbol]) asArray.
	ownC := (civars collect: [:n | n asSymbol]) asArray.
	cv := (cvars collect: [:n | n asSymbol]) asArray.
	oldCv := aClass classVarNames asArray.
	overrides := aDictionaryOrNil ifNil: [IdentityDictionary new].
	shapes := OrderedCollection new.
	methods := OrderedCollection new.
	pools := OrderedCollection new.
	sources := IdentityDictionary new.
	failures := OrderedCollection new.
	"Class variables: the kept Bindings stay, the added are new (or a removed one of the same name, declared again), the removed become undeclared after the change."
	kept := aClass classPool.
	added := cv reject: [:n | kept includesKey: n].
	removed := oldCv reject: [:n | cv includes: n].
	newBindings := cv collect: [:n | (kept at: n ifAbsent: [nil]) ifNil: [Smalltalk undeclaredBinding: n in: aClass]].
	pending := Dictionary new.
	cv with: newBindings do: [:n :b | pending at: n asString put: b].
	cv = oldCv ifFalse: [pools add: (Array with: aClass with: newBindings asArray)].
	"Shapes and recompiled methods, instance side and class side; then the new methods of a side whose shape stays."
	own = d instVarNames asArray ifFalse: [
		self reshape: aClass own: own meta: false into: shapes methods: methods sources: sources pending: pending overrides: overrides failures: failures].
	ownC = d classInstVarNames asArray ifFalse: [
		self reshape: aClass class own: ownC meta: true into: shapes methods: methods sources: sources pending: pending overrides: overrides failures: failures].
	(Array with: aClass with: aClass class) do: [:b |
		((overrides includesKey: b) and: [(sources includesKey: b) not]) ifTrue: [
			self compile: b names: (Smalltalk instanceVariableNamesOf: b) into: methods sources: sources pending: pending overrides: overrides failures: failures]].
	failures isEmpty ifFalse: [
		^ ClassDefinitionError new signal: aClass name , ': ' , failures size printString , ' methods do not compile: ' , (failures inject: '' into: [:a :e | a isEmpty ifTrue: [e] ifFalse: [a , '; ' , e]])].
	(shapes isEmpty and: [pools isEmpty and: [methods isEmpty]]) ifTrue: [^ aClass].
	"The primitive and the records that follow the image (definitions, sources: the replaced methods were forwarded to their new selves, categories, the pragma index) under the registry's lock: the primitive installs the methods it made, and a Process that finds one and asks for its source waits for the record instead of reading the old table (the tools test's fault, docs/modules/tools-test-fault.md). The class variables follow outside it."
	"Calling C, structures: the variables, their types and the layouts made from them change in one hold of the lock: while the variables change no binding knows a layout of them (CStruct forgetLayoutsWith:), and a Process that makes the layouts again (any structure defined or removed) waits until they are whole. When the change is refused, each has the one it had."
	structure := aClass inheritsFrom: CStruct.
	result := Smalltalk registry: [[ | r |
		(structure and: [shapes notEmpty]) ifTrue: [CStruct forgetLayoutsWith: aClass].
		r := Smalltalk primRedefine: {shapes asArray. methods asArray. pools asArray. #methodRemovedByRedefinition. self namesAfter: aClass own: own ownMeta: ownC}.
		r isString ifFalse: [
			shapes do: [:s | | b | b := s first.
				b isMeta
					ifTrue: [b == aClass class ifTrue: [d classInstVarNames: ownC]]
					ifFalse: [b == aClass ifTrue: [d instVarNames: own]]].
			"Types 1: an instance variable that went takes its type with it."
			aClassTypesOrNil
				ifNil: [(Smalltalk typesOf: aClass) ifNotNil: [:t | t keepOnly: own. t isEmpty ifTrue: [Smalltalk noteTypes: nil of: aClass]]]
				ifNotNil: [:t | Smalltalk noteTypes: t of: aClass].
			sources keysAndValuesDo: [:b :srcs | Smalltalk replaceSources: (srcs collect: [:x | x first -> (x at: 2)]) of: b].
			overrides keysAndValuesDo: [:b :list |
				Smalltalk forgetCategoriesOf: b.
				(sources at: b) do: [:x | Smalltalk noteCategory: (x at: 3) of: x first in: b]].
			methods isEmpty ifFalse: [Pragma rebuildIndex]].
		r] ensure: [structure ifTrue: [CStruct refreshLayouts]]].
	result isString ifTrue: [^ ClassDefinitionError new signal: aClass name , ': ' , result].
	newBindings do: [:b | b isUndeclared ifTrue: [b beDeclared]].
	removed do: [:n | | b | b := kept at: n. b beUndeclared. Smalltalk noteUndeclared: b in: aClass].
	added do: [:n | Smalltalk forgetUndeclared: n in: aClass].
	Smalltalk noteChange: #class of: nil in: aClass.
	^ aClass
]

{ #category : #private }
ClassBuilder class >> checkTag: aTagOrNil [
	"A tag is the name of one directory under its package's: no / or NUL, not . or .., not hidden; nil or empty is none."
	| t |
	aTagOrNil isNil ifTrue: [^ self].
	t := aTagOrNil asString.
	t isEmpty ifTrue: [^ self].
	((t includes: $/) or: [(t includes: (Character value: 0)) or: [t first = $.]])
		ifTrue: [^ ClassDefinitionError new signal: '''' , t , ''' is not a tag (one directory name, no /, not hidden)']
]

{ #category : #private }
ClassBuilder class >> checkWritable: aName [
	Smalltalk isReleaseImage ifTrue: [^ InstallForbidden new behavior: nil selector: aName asSymbol; signal]
]

{ #category : #private }
ClassBuilder class >> compile: aBehavior names: instVarNames into: methods sources: sources pending: pending overrides: overrides failures: failures [
	"aBehavior's new methods made from their sources against instVarNames: the overriding ones if any, else every recorded source. Each source kept as {selector. source. category}."
	| list codes srcs |
	list := overrides at: aBehavior ifAbsent: [
		aBehavior selectors asArray collect: [:sel | Array with: (Smalltalk sourceOf: (aBehavior compiledMethodAt: sel)) with: (aBehavior categoryOf: sel) with: sel]].
	codes := OrderedCollection new.
	srcs := OrderedCollection new.
	list do: [:e | | src |
		src := e first.
		src isNil
			ifTrue: [failures add: aBehavior name , '>>' , (e at: 3) , ': no source']
			ifFalse: [
				[ | code |
				 code := Compiler compile: src in: aBehavior instanceVariableNames: instVarNames bindings: pending.
				 codes add: code.
				 srcs add: (Array with: code selector with: src with: ((e at: 2) ifNil: [Behavior defaultCategory]))]
					on: CompileError do: [:x | failures add: aBehavior name , '>>' , (e size > 2 ifTrue: [e at: 3] ifFalse: [(src copyFrom: 1 to: (Scanner patternEndIn: src))]) , ': ' , x messageText]]].
	methods add: (Array with: aBehavior with: codes asArray).
	sources at: aBehavior put: srcs
]

{ #category : #private }
ClassBuilder class >> inheritedKindFrom: aClass [
	"The kind a subclass of aClass takes when none is named: Tonel's rule (and the image build's)."
	| k |
	k := self kindOf: aClass.
	(#(#variable #bytes #words16 #words32 #words64) includes: k) ifTrue: [^ k].
	k == #weak ifTrue: [^ #variable].
	^ #fixed
]

{ #category : #private }
ClassBuilder class >> kindOf: aClass [
	^ (Smalltalk definitionOf: aClass) ifNil: [#fixed] ifNotNil: [:d | d kind]
]

{ #category : #private }
ClassBuilder class >> namesAfter: aClass own: own ownMeta: ownC [
	"{class. every instance variable name. every class-side instance variable name} (Symbols, inherited first) for aClass and every class below it, as they will be once aClass's own names are own and ownC (the review fixes, part 2, item 4): primitive 146 runs the image build's names rule over them against the pools the change leaves, and refuses a redefinition the written sources could not be built from."
	| rows queue all meta |
	rows := OrderedCollection new.
	all := IdentityDictionary new.
	meta := IdentityDictionary new.
	all at: aClass put: (Smalltalk instanceVariableNamesOf: aClass superclass) , own.
	meta at: aClass put: (aClass superclass isNil ifTrue: [#()] ifFalse: [Smalltalk instanceVariableNamesOf: aClass superclass class]) , ownC.
	queue := OrderedCollection with: aClass.
	[queue isEmpty] whileFalse: [ | c |
		c := queue removeFirst.
		rows add: {c. (all at: c) asArray. (meta at: c) asArray}.
		c subclasses do: [:sub |
			(Smalltalk definitionOf: sub) ifNotNil: [:d |
				all at: sub put: (all at: c) , d instVarNames asArray.
				meta at: sub put: (meta at: c) , d classInstVarNames asArray.
				queue add: sub]]].
	^ rows asArray
]

{ #category : #private }
ClassBuilder class >> namesProblemIn: classes [
	"nil when the image build's names rule holds for every class of classes as the image records their names, else the VM's reason (primitive 146 with an empty change: it only checks)."
	| r |
	r := Smalltalk primRedefine: {#(). #(). #(). nil. (classes collect: [:c | {c. (Smalltalk instanceVariableNamesOf: c) asArray. (Smalltalk instanceVariableNamesOf: c class) asArray}]) asArray}.
	^ r isString ifTrue: [r] ifFalse: [nil]
]

{ #category : #private }
ClassBuilder class >> reshape: aBehavior own: ownNames meta: isMeta into: shapes methods: methods sources: sources pending: pending overrides: overrides failures: failures [
	"Add the shape and the recompiled methods of aBehavior and of every subclass (their class sides for a class-side change), each layout by name from the old slots."
	| newNames |
	newNames := IdentityDictionary new.
	(isMeta ifTrue: [aBehavior theNonMetaClass withAllSubclasses] ifFalse: [aBehavior withAllSubclasses]) do: [:c | | b old new parent layout |
		b := isMeta ifTrue: [c class] ifFalse: [c].
		old := Smalltalk instanceVariableNamesOf: b.
		parent := b == aBehavior
			ifTrue: [(isMeta and: [b superclass isMeta not]) ifTrue: [ownNames] ifFalse: [(Smalltalk instanceVariableNamesOf: b superclass) , ownNames]]
			ifFalse: [(newNames at: b superclass) , (isMeta ifTrue: [(Smalltalk definitionOf: c) classInstVarNames] ifFalse: [(Smalltalk definitionOf: c) instVarNames])].
		new := parent asArray.
		newNames at: b put: new.
		new asSet size = new size ifFalse: [failures add: b name , ': an instance variable name twice'].
		layout := (isMeta ifTrue: [#(1 2 3 4 5)] ifFalse: [#()]) , (new collect: [:n | | i | i := old indexOf: n. i = 0 ifTrue: [0] ifFalse: [i + (isMeta ifTrue: [5] ifFalse: [0])]]).
		shapes add: (Array with: b with: layout size with: layout).
		self compile: b names: new into: methods sources: sources pending: pending overrides: overrides failures: failures]
]

{ #category : #removing }
ClassBuilder class >> remove: aClass [
	"Remove aClass from the image (Smalltalk removeClass:): refused while it has subclasses or instances, while a method outside it names it, or while a Process runs one of its methods. Its methods go, its class variables' Bindings are forgotten, Smalltalk forgets the name, the class leaves the resume list; the class object stays in the VM's class table, renamed AnObsolete<Name>."
	| methods result oldName structure |
	self checkWritable: aClass name.
	oldName := aClass name.
	aClass subclasses isEmpty ifFalse: [^ ClassDefinitionError new signal: aClass name , ' has subclasses'].
	methods := OrderedCollection new.
	aClass methodsDo: [:m | methods add: m].
	aClass class methodsDo: [:m | methods add: m].
	"Calling C, structures: a removed structure has no layout, so a binding resolved with it asks for its class by name again."
	structure := aClass inheritsFrom: CStruct.
	result := Smalltalk registry: [[ | r |
		structure ifTrue: [CStruct forgetLayoutsWith: aClass].
		r := Smalltalk primRemoveClass: aClass as: ('AnObsolete' , aClass name) asSymbol.
		r isString ifFalse: [
			methods do: [:m | Pragma noteRemoved: m].
			Smalltalk forgetClass: aClass].
		r] ensure: [structure ifTrue: [CStruct refreshLayouts]]].
	result isString ifTrue: [^ ClassDefinitionError new signal: result].
	Smalltalk leaveResumeList: aClass.
	"Types 2: the listener hears the name the class had (the class object is AnObsolete<Name> now)."
	Smalltalk noteChange: #classRemoved of: oldName in: aClass.
	^ aClass
]
