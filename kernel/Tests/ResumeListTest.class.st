"The resume list (docs/modules/resume-list.md): classes join and leave it, the image build starts it with the kernel's four, its engine tells each member in order with each send guarded and skips a removed class, a removed class leaves it, and a Process can wait for the next resume. The round trips (an image saved and resumed in a new VM) are the VM's tests (SnapshotScenarioTests, ResumeListRoundTripTests)."
Class {
	#name : #ResumeListTest,
	#superclass : #TestCase
}

{ #category : #running }
ResumeListTest >> defineSample [
	"A class defined in the running image whose class side is told: it logs #ResumeListLiveSample."
	| c |
	c := Object subclass: #ResumeListLiveSample instanceVariableNames: '' classVariableNames: '' package: 'Kernel' tag: 'Tests-Live'.
	c class compile: 'resumeAfterSnapshot ResumeListProbe log add: #ResumeListLiveSample'.
	^ c
]

{ #category : #running }
ResumeListTest >> reasonOf: anObject [
	"The text of the Error a join of anObject raised, or nil."
	^ [Smalltalk joinResumeList: anObject. nil] on: Error do: [:e | e return: e messageText]
]

{ #category : #running }
ResumeListTest >> setUp [
	ResumeListProbe resetLog
]

{ #category : #running }
ResumeListTest >> tearDown [
	{ResumeListProbeA. ResumeListProbeB. ResumeListRaiser} do: [:c | Smalltalk leaveResumeList: c].
	Smalltalk isReleaseImage ifTrue: [^ self].
	(Smalltalk at: #ResumeListLiveSample ifAbsent: [nil]) ifNotNil: [:c | Smalltalk removeClass: c]
]

{ #category : #tests }
ResumeListTest >> testAJoinAddsAClassOnceAtTheEnd [
	| before list |
	before := Smalltalk resumeList size.
	self assert: (Smalltalk joinResumeList: ResumeListProbeA) == ResumeListProbeA.
	Smalltalk joinResumeList: ResumeListProbeB.
	Smalltalk joinResumeList: ResumeListProbeA.
	list := Smalltalk resumeList.
	self assert: list size = (before + 2).
	self assert: (list at: before + 1) == ResumeListProbeA.
	self assert: (list at: before + 2) == ResumeListProbeB
]

{ #category : #tests }
ResumeListTest >> testALeaveRemovesAClassAndAnAbsentOneIsNothing [
	| before |
	before := Smalltalk resumeList size.
	Smalltalk joinResumeList: ResumeListProbeA.
	self assert: (Smalltalk leaveResumeList: ResumeListProbeA) == ResumeListProbeA.
	self deny: (Smalltalk resumeList includes: ResumeListProbeA).
	Smalltalk leaveResumeList: ResumeListProbeA.
	self assert: Smalltalk resumeList size = before
]

{ #category : #tests }
ResumeListTest >> testARaisingMemberIsCountedAndTheNextIsTold [
	"A member that raises is counted and kept as text, never stops the run: the members after it are told (without the guard the Error leaves resumeMembers: and ResumeListProbeA is not told)."
	| errors raised |
	errors := Smalltalk resumeErrors.
	raised := Smalltalk resumeMembers: {ResumeListProbeB. ResumeListRaiser. ResumeListProbeA}.
	self assert: raised = 1.
	self assert: ResumeListProbe log asArray = #(#ResumeListProbeB #ResumeListRaiser #ResumeListProbeA).
	self assert: Smalltalk resumeErrors = (errors + 1).
	self assert: Smalltalk lastResumeError = 'ResumeListRaiser: probe failure'
]

{ #category : #tests }
ResumeListTest >> testARemovedClassIsRefused [
	| c |
	Smalltalk isReleaseImage ifTrue: [^ self].
	c := self defineSample.
	Smalltalk removeClass: c.
	self assert: c isObsolete.
	self assert: ((self reasonOf: c) includesSubstring: 'no removed class')
]

{ #category : #tests }
ResumeListTest >> testARemovedClassLeavesTheList [
	"ClassBuilder remove: takes the class off the list (without it the list keeps AnObsoleteResumeListLiveSample)."
	| c |
	Smalltalk isReleaseImage ifTrue: [^ self].
	c := self defineSample.
	Smalltalk joinResumeList: c.
	self assert: (Smalltalk resumeList includes: c).
	Smalltalk removeClass: c.
	self deny: (Smalltalk resumeList includes: c)
]

{ #category : #tests }
ResumeListTest >> testAWaiterWaitsForTheNextResume [
	"waitUntilResumed: with the count of now does not answer in this image (no resume comes); with a count already past it answers at once."
	| count done p |
	count := Smalltalk resumeCount.
	self assert: (Smalltalk waitUntilResumed: count - 1) = count.
	done := false.
	p := [Smalltalk waitUntilResumed: count. done := true] fork.
	10 timesRepeat: [ProcessorScheduler yield].
	self deny: done.
	p terminate.
	self deny: done
]

{ #category : #tests }
ResumeListTest >> testAnObsoleteMemberIsSkipped [
	"The engine skips a removed class (without the skip it is sent resumeAfterSnapshot, which its class no longer has, and the error is counted)."
	| c errors |
	Smalltalk isReleaseImage ifTrue: [^ self].
	c := self defineSample.
	self assert: (Smalltalk resumeMembers: {c}) = 0.
	self assert: ResumeListProbe log asArray = #(#ResumeListLiveSample).
	ResumeListProbe resetLog.
	Smalltalk removeClass: c.
	errors := Smalltalk resumeErrors.
	self assert: (Smalltalk resumeMembers: {c}) = 0.
	self assert: ResumeListProbe log isEmpty.
	self assert: Smalltalk resumeErrors = errors
]

{ #category : #tests }
ResumeListTest >> testMembersAreToldInTheOrderGiven [
	self assert: (Smalltalk resumeMembers: {ResumeListProbeB. ResumeListProbeA}) = 0.
	self assert: ResumeListProbe log asArray = #(#ResumeListProbeB #ResumeListProbeA)
]

{ #category : #tests }
ResumeListTest >> testTheBuiltListStartsWithTheKernelsFour [
	| list |
	list := Smalltalk resumeList.
	self assert: (list copyFrom: 1 to: 4) = {Delay. Ephemeron. View. UIEventLoop}
]

{ #category : #tests }
ResumeListTest >> testTheJoinRefusesWithItsReason [
	| before |
	before := Smalltalk resumeList size.
	self assert: ((self reasonOf: ResumeListTest) includesSubstring: 'ResumeListTest does not understand resumeAfterSnapshot').
	self assert: ((self reasonOf: nil) includesSubstring: 'takes a class').
	self assert: ((self reasonOf: 42) includesSubstring: 'takes a class').
	self assert: ((self reasonOf: ResumeListProbeA class) includesSubstring: 'takes a class').
	self assert: ((self reasonOf: Smalltalk) includesSubstring: 'does not join').
	self assert: Smalltalk resumeList size = before
]

{ #category : #tests }
ResumeListTest >> testTheListAnsweredIsACopy [
	| list |
	list := Smalltalk resumeList.
	list at: 1 put: nil.
	self assert: Smalltalk resumeList first == Delay
]
