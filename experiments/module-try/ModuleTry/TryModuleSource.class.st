"NEVER COMPILED OR RUN. A throwaway of experiments/module-try (see its DESIGN.md). The source of one module: its name, the names it imports, and the text of each of its class files as Tonel. In the design the names come from a module file; here they are given in code."
Class {
	#name : #TryModuleSource,
	#superclass : #Object,
	#instVars : [
		'name',
		'imports',
		'classTexts'
	]
}

{ #category : #'instance creation' }
TryModuleSource class >> named: aString imports: anArray classTexts: texts [
	^ self new setName: aString imports: anArray classTexts: texts
]

{ #category : #accessing }
TryModuleSource >> classTexts [
	^ classTexts
]

{ #category : #accessing }
TryModuleSource >> imports [
	^ imports
]

{ #category : #accessing }
TryModuleSource >> name [
	^ name
]

{ #category : #initialization }
TryModuleSource >> setName: aString imports: anArray classTexts: texts [
	name := aString.
	imports := anArray.
	classTexts := texts
]
