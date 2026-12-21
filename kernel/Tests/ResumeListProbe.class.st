"Members of the resume list for ResumeListTest (docs/modules/resume-list.md): each class told after a resume adds its name to one log; ResumeListRaiser raises once it is logged. The test runs the list's engine (Smalltalk resumeMembers:) over these alone, never over the kernel's four."
Class {
	#name : #ResumeListProbe,
	#superclass : #Object,
	#classVars : [
		'Log'
	]
}

{ #category : #probes }
ResumeListProbe class >> log [
	^ Log ifNil: [Log := OrderedCollection new]
]

{ #category : #probes }
ResumeListProbe class >> resetLog [
	Log := OrderedCollection new
]

{ #category : #probes }
ResumeListProbe class >> resumeAfterSnapshot [
	self log add: self name
]
