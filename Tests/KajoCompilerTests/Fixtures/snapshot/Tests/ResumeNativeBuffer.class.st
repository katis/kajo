"The resume list's example with calling C (docs/modules/resume-list.md, part 3): a class that owns C memory joins the list and allocates it again in its hook, because nothing of C memory is saved with the image. old keeps the ExternalBytes of the launch that saved, whose use is a ForeignError in the next launch."
Class {
	#name : #ResumeNativeBuffer,
	#superclass : #Object,
	#classInstVars : [
		'bytes',
		'old',
		'result'
	]
}

{ #category : #resume }
ResumeNativeBuffer class >> resumeAfterSnapshot [
	"The memory of the old launch is not ours to use: allocate again."
	old := bytes.
	bytes := ExternalBytes new: 16
]

{ #category : #scenario }
ResumeNativeBuffer class >> bytes [
	^ bytes
]

{ #category : #scenario }
ResumeNativeBuffer class >> dropOld [
	old := nil.
	^ 0
]

{ #category : #scenario }
ResumeNativeBuffer class >> oldAddress [
	^ old address
]

{ #category : #scenario }
ResumeNativeBuffer class >> oldUse [
	"1 when a read of the old launch's memory is a ForeignError."
	[old at: 1] on: ForeignError do: [:e | ^ 1].
	^ 0
]

{ #category : #scenario }
ResumeNativeBuffer class >> result [
	^ result
]

{ #category : #scenario }
ResumeNativeBuffer class >> saveWithAWaiter [
	"Own 16 bytes of C memory, join, fork a Process that waits for the resume and then writes and reads the memory the hook made, and save. Answers false in the run that saved."
	| count |
	bytes := ExternalBytes new: 16.
	bytes at: 1 put: 7.
	result := nil.
	Smalltalk joinResumeList: self.
	count := Smalltalk resumeCount.
	[Smalltalk waitUntilResumed: count.
	 bytes at: 1 put: 42.
	 result := (bytes at: 1) + (bytes == old ifTrue: [1000] ifFalse: [0])] fork.
	ResumeScenarios settle.
	^ Smalltalk snapshot: nil
]
