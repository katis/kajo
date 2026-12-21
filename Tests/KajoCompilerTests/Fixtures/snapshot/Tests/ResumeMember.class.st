"A member of the resume list for the round trips (docs/modules/resume-list.md, ResumeListRoundTripTests): told after a resume, a class adds its name to ResumeScenarios' log. Its subclasses are the members; it joins nothing itself."
Class {
	#name : #ResumeMember,
	#superclass : #Object
}

{ #category : #resume }
ResumeMember class >> resumeAfterSnapshot [
	ResumeScenarios told: self name
]
