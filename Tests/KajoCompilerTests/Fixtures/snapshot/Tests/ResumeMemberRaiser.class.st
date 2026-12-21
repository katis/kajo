"A member of the resume list that raises an Error when told, after it logged its name."
Class {
	#name : #ResumeMemberRaiser,
	#superclass : #ResumeMember
}

{ #category : #resume }
ResumeMemberRaiser class >> resumeAfterSnapshot [
	ResumeScenarios told: self name.
	^ self error: 'raised on resume'
]
