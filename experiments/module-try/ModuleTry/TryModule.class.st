"A throwaway of experiments/module-try. One making of a module: the classes made for it, by the name each has in the module's source, and the base class whose class variables are the module's names."
Class {
	#name : #TryModule,
	#superclass : #Object,
	#instVars : [
		'base',
		'classes'
	]
}

{ #category : #'instance creation' }
TryModule class >> base: aClass classes: aDictionary [
	^ self new setBase: aClass classes: aDictionary
]

{ #category : #accessing }
TryModule >> at: aName [
	"The class this making has under aName, the name in the module's source."
	^ classes at: aName asString ifAbsent: [self error: 'the module has no class ' , aName asString]
]

{ #category : #accessing }
TryModule >> base [
	^ base
]

{ #category : #accessing }
TryModule >> classNames [
	^ classes keys
]

{ #category : #initialization }
TryModule >> setBase: aClass classes: aDictionary [
	base := aClass.
	classes := aDictionary
]

{ #category : #removing }
TryModule >> unload [
	"Remove what this making defined: the subclasses first, the base last. A class that is another's superclass cannot go before it, so try until nothing is left or nothing moves."
	| left moved |
	"The names first: what was handed may hold objects of the module (a client keeps the blocks that listen to it), and a class with an instance is not removed."
	base classPoolBindings do: [:b | b value: nil].
	left := classes values asOrderedCollection.
	moved := true.
	[left isEmpty not and: [moved]] whileTrue: [
		moved := false.
		left copy do: [:each |
			"Removing a class that has a subclass signals a ClassDefinitionError and leaves it in place."
			[Smalltalk removeClass: each.
			 left remove: each.
			 moved := true] on: Error do: [:e | e return: nil]]].
	Smalltalk removeClass: base
]
