"A subclass of Promise for PromiseCarrierTest: it notes each wait."
Class {
	#name : #PromiseCarrierProbe,
	#superclass : #Promise,
	#instVars : [
		'log'
	]
}

{ #category : #accessing }
PromiseCarrierProbe >> log: aCollection [
	log := aCollection
]

{ #category : #waiting }
PromiseCarrierProbe >> whileWaiting: aBlock [
	log add: #begin.
	super whileWaiting: aBlock.
	log add: #end
]
