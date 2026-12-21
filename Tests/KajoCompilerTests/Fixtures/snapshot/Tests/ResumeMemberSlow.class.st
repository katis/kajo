"A member of the resume list that gives the other Processes many turns before it logs its name (a Process that waits for the resume must still not see the list unfinished)."
Class {
	#name : #ResumeMemberSlow,
	#superclass : #ResumeMember
}

{ #category : #resume }
ResumeMemberSlow class >> resumeAfterSnapshot [
	200 timesRepeat: [ProcessorScheduler yield].
	ResumeScenarios told: self name
]
