"A TaskGroup for TaskGroupTest that counts its looks at every task, and keeps the errors of the tasks it found dead that it would report."
Class {
	#name : #TaskGroupThatKeepsItsReports,
	#superclass : #TaskGroup,
	#instVars : [
		'looks',
		'reports'
	]
}

{ #category : #accessing }
TaskGroupThatKeepsItsReports >> looks [
	"How often a wait looked at every task for one that died."
	^ looks ifNil: [0]
]

{ #category : #accessing }
TaskGroupThatKeepsItsReports >> reports [
	^ reports ifNil: [reports := OrderedCollection new]
]

{ #category : #errors }
TaskGroupThatKeepsItsReports >> seeTo: aDeadTask [
	(super seeTo: aDeadTask) ifNotNil: [:e | self reports add: e].
	^ nil
]

{ #category : #errors }
TaskGroupThatKeepsItsReports >> seeToTheDead [
	looks := self looks + 1.
	super seeToTheDead
]
