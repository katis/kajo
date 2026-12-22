"The resume list's follow-up (docs/modules/resume-list.md): a class that owns 16 bytes of C memory, joins the list and allocates again in its hook, run by kajo run and started again from the image it saved. The hook's allocation resolves a C binding in the resumed run, which is what kept such a run from ending."
Class {
	#name : #ResumeRunBuffer,
	#superclass : #Object,
	#classInstVars : [
		'bytes',
		'old'
	]
}

{ #category : #resume }
ResumeRunBuffer class >> resumeAfterSnapshot [
	"The memory of the old launch is not ours to use: allocate again."
	old := bytes.
	bytes := ExternalBytes new: 16
]

{ #category : #scenario }
ResumeRunBuffer class >> own [
	"Own 16 bytes of C memory and join the list."
	bytes := ExternalBytes new: 16.
	bytes at: 1 put: 7.
	old := nil.
	Smalltalk joinResumeList: self
]

{ #category : #scenario }
ResumeRunBuffer class >> use [
	"Write and read the memory the hook made; one line, and the value read."
	| r |
	bytes at: 1 put: 42.
	r := bytes at: 1.
	Transcript showLine: 'resume-run: resumed value=' , r printString , ' fresh=' , (bytes ~~ old) printString , ' resumeCount=' , Smalltalk resumeCount printString.
	^ r
]
