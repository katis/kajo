"A member of the resume list that joins in its own class-side initialize, which the image build runs: it is on the list of every image built with this fixture, after the kernel's four."
Class {
	#name : #ResumeMemberInit,
	#superclass : #ResumeMember
}

{ #category : #resume }
ResumeMemberInit class >> initialize [
	Smalltalk joinResumeList: self
]
