"A member of the resume list that notes how many Delays the kernel's Delay step re-armed when it was told (that step comes first in the list), then logs its name."
Class {
	#name : #ResumeMemberFirstTold,
	#superclass : #ResumeMember
}

{ #category : #resume }
ResumeMemberFirstTold class >> resumeAfterSnapshot [
	ResumeScenarios rearmedWhenTold: Delay rearmedCount.
	ResumeScenarios told: self name
]
