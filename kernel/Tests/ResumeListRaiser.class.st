"A member of the resume list for ResumeListTest that raises an Error when told, after it added its name to ResumeListProbe's log."
Class {
	#name : #ResumeListRaiser,
	#superclass : #ResumeListProbe
}

{ #category : #probes }
ResumeListRaiser class >> resumeAfterSnapshot [
	self log add: self name.
	^ self error: 'probe failure'
]
