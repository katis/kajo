"NEVER COMPILED OR RUN. A throwaway of experiments/module-try. It makes a module from its source and what it was handed, with nothing but today's kernel: each making defines the module's classes under names of its own, and gives them the module's names (the imports and the module's own class names) as class variables of a common base class. The compiler looks a name up in the class variables before the classes (docs/modules/kernel-live.md), so the module's code compiles as it is written. After each method is compiled its literals are read, and a class among them is refused: a module's names are all Bindings, so a class in the literals is a name the module was not handed. THIS IS NOT A BOUNDARY. It plays the rule the design gives the make primitive, in Smalltalk code that the module could reach."
Class {
	#name : #TryModuleLoader,
	#superclass : #Object
}

{ #category : #making }
TryModuleLoader class >> make: aSource with: handed [
	"A TryModule: aSource (a TryModuleSource) made with handed, a Dictionary from each import's name (a String) to the object handed for it."
	| prefix documents names base made |
	aSource imports do: [:each |
		(handed includesKey: each) ifFalse: [^ self error: aSource name , ' imports ' , each , ' and was not handed it']].
	handed keysDo: [:each |
		(aSource imports includes: each) ifFalse: [^ self error: aSource name , ' was handed ' , each , ' and does not import it']].
	documents := aSource classTexts collect: [:text | TonelReader read: text].
	names := aSource imports asOrderedCollection.
	documents do: [:d | names add: d name asString].
	prefix := self freePrefixFor: aSource name.
	"UNSURE: that a class variable may have the name of a class that exists (OrderedCollection, String). The class rules of the define primitive may refuse it. If they do, the try needs import names that are no class's, and says so in its results."
	"UNSURE: whether subclass: takes a Symbol or a String here; the kernel's own callers were not read."
	base := Object
		subclass: (prefix , 'Base') asSymbol
		instanceVariableNames: ''
		classVariableNames: (self spaced: names)
		package: 'ModuleTry'.
	made := Dictionary new.
	[self define: documents prefix: prefix base: base into: made.
	 aSource imports do: [:each | (base classVariableNamed: each) value: (handed at: each)].
	 made keysAndValuesDo: [:n :c | (base classVariableNamed: n) value: c].
	 self compile: documents into: made]
		ifCurtailed: [(TryModule base: base classes: made) unload].
	^ TryModule base: base classes: made
]

{ #category : #private }
TryModuleLoader class >> check: aMethod of: aClass [
	"The make's rule, played here: no class among the literals of aMethod or of its blocks. A module's names are class variables, which are Bindings in the literals; a class there was reached as a global."
	aMethod literals do: [:each |
		"UNSURE: whether a method keeps its own class among its literals (for super). If it does, this refuses every method that sends to super, and the test for aClass below is what lets it through."
		(each isBehavior and: [each ~~ aClass and: [each ~~ aClass class]])
			ifTrue: [^ self error: aClass name , '>>' , aMethod selector , ' names ' , each name , ', which the module was not handed'].
		each class == CompiledMethod ifTrue: [self check: each of: aClass]]
]

{ #category : #private }
TryModuleLoader class >> compile: documents into: made [
	documents do: [:d | | cls |
		cls := made at: d name asString.
		d methods do: [:m | | target selector |
			"A document's method is {class side. category. source}, as TonelLoader reads it."
			target := (m at: 1) ifTrue: [cls class] ifFalse: [cls].
			selector := target compile: (m at: 3) classified: ((m at: 2) isEmpty ifTrue: [nil] ifFalse: [m at: 2]).
			"UNSURE: that compile:classified: answers the selector (DevSession uses its answer so)."
			self check: (target compiledMethodAt: selector) of: cls]]
]

{ #category : #private }
TryModuleLoader class >> define: documents prefix: prefix base: base into: made [
	"Each class of the module under a name of this making, a superclass before its subclasses. A class whose superclass is Object becomes a subclass of the base, so that it sees the module's names."
	| pending |
	pending := documents asOrderedCollection.
	[pending isEmpty] whileFalse: [ | ready sup |
		ready := pending
			detect: [:d | d superclassName asString = 'Object' or: [made includesKey: d superclassName asString]]
			ifNone: [^ self error: 'a class of the module has a superclass that is neither Object nor a class of the module'].
		pending remove: ready.
		sup := ready superclassName asString = 'Object'
			ifTrue: [base]
			ifFalse: [made at: ready superclassName asString].
		made at: ready name asString put: (sup
			subclass: (prefix , ready name asString) asSymbol
			instanceVariableNames: (self spaced: ready instVarNames)
			classVariableNames: ''
			package: 'ModuleTry')]
]

{ #category : #private }
TryModuleLoader class >> freePrefixFor: aName [
	"A name no class has yet: the module's name and the number of this making. No class-side state: the numbers are tried in turn."
	| n |
	n := 1.
	[Smalltalk includesKey: (aName , n printString , 'Base') asSymbol] whileTrue: [n := n + 1].
	^ aName , n printString
]

{ #category : #private }
TryModuleLoader class >> spaced: names [
	| out |
	out := WriteStream on: String new.
	names do: [:each | out nextPutAll: each asString] separatedBy: [out nextPutAll: ' '].
	"UNSURE: that do:separatedBy: exists on these collections (Dictionary has associationsDo:separatedBy:). If not, write the blanks by hand."
	^ out contents
]
