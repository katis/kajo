"A member of the resume list that logs its name and then terminates the Process that tells the list (the resume list's follow-up, docs/modules/resume-list.md): the resume is still counted and the waiters go on; the members after it are not told."
Class {
	#name : #ResumeMemberTerminator,
	#superclass : #ResumeMember
}

{ #category : #resume }
ResumeMemberTerminator class >> resumeAfterSnapshot [
	ResumeScenarios told: self name.
	ProcessorScheduler activeProcess terminate
]
