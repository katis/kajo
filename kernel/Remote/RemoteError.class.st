"What value signals for a call that failed where it ran: the class name and the text of the error there. The error itself, its frames and its stack stay there."
Class {
	#name : #RemoteError,
	#superclass : #Error,
	#instVars : [
		'remoteClassName',
		'remoteText'
	]
}

{ #category : #accessing }
RemoteError >> messageText ^<String> [
	^ messageText ifNil: [remoteClassName , ': ' , remoteText]
]

{ #category : #accessing }
RemoteError >> remoteClassName ^<String> [
	^ remoteClassName
]

{ #category : #accessing }
RemoteError >> remoteText ^<String> [
	^ remoteText
]

{ #category : #accessing }
RemoteError >> setName: aString text: anotherString [
	remoteClassName := aString.
	remoteText := anotherString
]

{ #category : #'instance creation' }
RemoteError class >> from: anError <Exception> ^<RemoteError> [
	"One that came from further away stays as it was."
	(anError isKindOf: RemoteError) ifTrue: [^ self named: anError remoteClassName text: anError remoteText].
	^ self named: anError class name asString text: (([anError messageText] on: Error do: [:e | nil]) ifNil: ['']) asString
]

{ #category : #'instance creation' }
RemoteError class >> named: aString <String> text: anotherString <String> ^<RemoteError> [
	^ self new setName: aString text: anotherString; yourself
]
