"The resume list's round trips (docs/modules/resume-list.md, ResumeListRoundTripTests): each scenario joins members, saves the image with Smalltalk snapshot: nil and is read again in the resumed image. The members log their names here in the order they were told."
Class {
	#name : #ResumeScenarios,
	#superclass : #Object,
	#classVars : [
		'Told',
		'Rearmed',
		'RearmedBefore',
		'Seen',
		'Stop'
	]
}

{ #category : #log }
ResumeScenarios class >> told [
	^ (Told ifNil: [Told := OrderedCollection new]) asArray
]

{ #category : #log }
ResumeScenarios class >> told: aName [
	Told isNil ifTrue: [Told := OrderedCollection new].
	Told add: aName
]

{ #category : #log }
ResumeScenarios class >> text: aCollection [
	"aCollection's elements as one String, separated by spaces."
	| s first |
	s := WriteStream on: String new.
	first := true.
	aCollection do: [:n |
		first ifFalse: [s nextPutAll: ' '].
		first := false.
		s nextPutAll: n asString].
	^ s contents
]

{ #category : #log }
ResumeScenarios class >> toldText [
	^ self text: self told
]

{ #category : #log }
ResumeScenarios class >> seenText [
	^ Seen isNil ifTrue: [nil] ifFalse: [self text: Seen]
]

{ #category : #log }
ResumeScenarios class >> toldCount: aName [
	^ (self told select: [:n | n = aName]) size
]

{ #category : #log }
ResumeScenarios class >> rearmedWhenTold: n [
	Rearmed := n
]

{ #category : #log }
ResumeScenarios class >> delayStepRanFirst [
	"Whether the Delay step re-armed the pending Delay before ResumeMemberFirstTold was told."
	^ Rearmed notNil and: [RearmedBefore notNil and: [Rearmed > RearmedBefore]]
]

{ #category : #log }
ResumeScenarios class >> seen [
	^ Seen
]

{ #category : #log }
ResumeScenarios class >> tail: n [
	"The last n classes of the resume list, by name."
	| list |
	list := Smalltalk resumeList.
	^ self text: ((list copyFrom: list size - n + 1 to: list size) collect: [:c | c name])
]

{ #category : #scenarios }
ResumeScenarios class >> settle [
	10 timesRepeat: [ProcessorScheduler yield].
	(Delay forMilliseconds: 20) wait
]

{ #category : #scenarios }
ResumeScenarios class >> joinInOrderAndSave [
	"Three members joined in the order C, FirstTold, B after the build's own (ResumeMemberInit), with a Delay pending at the save."
	Told := OrderedCollection new.
	Smalltalk joinResumeList: ResumeMemberC; joinResumeList: ResumeMemberFirstTold; joinResumeList: ResumeMemberB.
	[(Delay forMilliseconds: 3000) wait] fork.
	self settle.
	RearmedBefore := Delay rearmedCount.
	^ Smalltalk snapshot: nil
]

{ #category : #scenarios }
ResumeScenarios class >> raiseAndSave [
	"A member that raises, then one that does not."
	Told := OrderedCollection new.
	Smalltalk joinResumeList: ResumeMemberRaiser; joinResumeList: ResumeMemberA.
	^ Smalltalk snapshot: nil
]

{ #category : #scenarios }
ResumeScenarios class >> removeAndSave [
	"A class defined live, joined and removed before the save; then ResumeMemberA joins."
	| c |
	Told := OrderedCollection new.
	c := Object subclass: #ResumeLiveMember instanceVariableNames: '' classVariableNames: '' package: 'Snapshot' tag: 'Scenarios'.
	c class compile: 'resumeAfterSnapshot ResumeScenarios told: #ResumeLiveMember'.
	Smalltalk joinResumeList: c.
	c := nil.
	Smalltalk removeClass: (Smalltalk at: #ResumeLiveMember).
	Smalltalk joinResumeList: ResumeMemberA.
	^ Smalltalk snapshot: nil
]

{ #category : #scenarios }
ResumeScenarios class >> joinAfterResumeAndSaveAgain [
	"Saved twice. Where the first save resumes, ResumeMemberB joins before the second: only an image saved after the join tells it."
	| first second |
	Told := OrderedCollection new.
	first := Smalltalk snapshot: nil.
	first ifTrue: [Smalltalk joinResumeList: ResumeMemberB].
	second := Smalltalk snapshot: nil.
	^ (first ifTrue: [10] ifFalse: [1]) + (second ifTrue: [100] ifFalse: [0])
]

{ #category : #scenarios }
ResumeScenarios class >> waiterAndSave [
	"A Process of a higher priority than the saver waits for the resume and then reads the log: it must see ResumeMemberSlow, which gives every other Process turns before it logs."
	| count |
	Told := OrderedCollection new.
	Seen := nil.
	Smalltalk joinResumeList: ResumeMemberSlow.
	count := Smalltalk resumeCount.
	[Smalltalk waitUntilResumed: count. Seen := self told] forkAt: 2.
	self settle.
	^ Smalltalk snapshot: nil
]

{ #category : #scenarios }
ResumeScenarios class >> terminateAndSave [
	"A member that terminates the Process telling the list, then one after it; a Process waits for the resume and then reads the log."
	| count |
	Told := OrderedCollection new.
	Seen := nil.
	Smalltalk joinResumeList: ResumeMemberTerminator; joinResumeList: ResumeMemberA.
	count := Smalltalk resumeCount.
	[Smalltalk waitUntilResumed: count. Seen := self told] fork.
	self settle.
	^ Smalltalk snapshot: nil
]

{ #category : #scenarios }
ResumeScenarios class >> joinAndSpin [
	"Join ResumeMemberA, then spin until stopped: the host saves the image at a poll (kajo run --snapshot-at), where no kernel code runs. The loop sends no yield: a loop of ProcessorScheduler yield reached no slow poll in 20 s (slowPolls 0), and a save at a poll counts slow polls."
	Told := OrderedCollection new.
	Stop := false.
	Smalltalk joinResumeList: ResumeMemberA.
	[Stop] whileFalse: [Told size].
	^ 0
]

{ #category : #scenarios }
ResumeScenarios class >> pollReport [
	"After an image saved at a poll resumed: 100 times how many members were told, 10 times resumeCount, 1 when ResumeMemberA is on the list."
	^ (self told size * 100) + (Smalltalk resumeCount * 10) + ((Smalltalk resumeList includes: ResumeMemberA) ifTrue: [1] ifFalse: [0])
]
