"An Error nobody handled. Its default action stops the Process for the debugger in a development image whose host said a debugger can still come (Debugger stopsErrors: the development answers), with or without a client, unless Debugger stopCap error stops stand; otherwise, and always in a release image or a batch host, it reports the error on the Transcript and ends the Process. An error in a task of a TaskGroup is the group's to raise, to hand to its onError:do: block or to report: the task is found from the frames here, so a Process that is no task pays one walk on this path and nothing on any other. An error the group has a block for is handled, and does not stop."
Class {
	#name : #UnhandledError,
	#superclass : #Exception,
	#instVars : [
		'exception',
		'task'
	]
}

{ #category : #accessing }
UnhandledError >> defaultAction [
	"In a development image whose host said a debugger can still come, the Process stops for the debugger (module 9b, the development answers) and what a client does decides the answer, unless the stops stand at their cap; otherwise, and always in a release image or a batch host, the error is reported on the Transcript and the Process ends."
	task := GroupTask active.
	(task notNil and: [task handles: exception]) ifTrue: [^ self reportAndEnd].
	Debugger stopsErrors ifTrue: [^ Debugger stop: exception ifFull: [self reportAndEnd]].
	^ self reportAndEnd
]

{ #category : #accessing }
UnhandledError >> exception [
	^ exception
]

{ #category : #accessing }
UnhandledError >> exception: anError [
	exception := anError
]

{ #category : #accessing }
UnhandledError >> isResumable [
	^ false
]

{ #category : #accessing }
UnhandledError >> reportAndEnd [
	(task notNil and: [task fail: exception]) ifFalse: [exception reportUnhandled].
	ProcessorScheduler terminateActive
]
