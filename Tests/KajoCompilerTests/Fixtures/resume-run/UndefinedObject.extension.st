Extension { #name : #UndefinedObject }

{ #category : #'resume-run' }
UndefinedObject >> run: w of: workers [
	"Worker 0 owns C memory, joins the resume list and saves resume-run.img; with two workers a Process left waiting on a Semaphore for good is saved too (and terminated in the run that saved, which would otherwise not end). In the resumed run the saver writes and reads the memory the hook made and answers what it read."
	| count saved sem p |
	w = 0 ifFalse: [^ 0].
	count := Smalltalk resumeCount.
	ResumeRunBuffer own.
	workers = 2 ifTrue: [sem := Semaphore new. p := [sem wait] fork].
	saved := Smalltalk snapshot: 'resume-run.img'.
	saved ifFalse: [
		p isNil ifFalse: [p terminate].
		Transcript showLine: 'resume-run: saved'.
		^ 1].
	Smalltalk waitUntilResumed: count.
	^ ResumeRunBuffer use
]
