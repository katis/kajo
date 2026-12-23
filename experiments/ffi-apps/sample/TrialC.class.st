"The trial's bindings of the C library (the process itself) and its report on the Transcript: whether this VM calls C, and what each call answered."
Class {
	#name : #TrialC,
	#superclass : #Object
}

{ #category : #accessing }
TrialC class >> library [
	<library: ''>
]

{ #category : #calls }
TrialC class >> getpid ^<Int32> [
	<cfunction: 'getpid'>
]

{ #category : #calls }
TrialC class >> labs: n <Int64> ^<Int64> [
	<cfunction: 'labs'>
]

{ #category : #report }
TrialC class >> report [
	Transcript showLine: 'trial whyNot: ' , (Foreign whyNot ifNil: ['nil']).
	self show: 'labs(-42)' value: [self labs: -42].
	self show: 'getpid' value: [self getpid].
	self show: 'crc32(abc) by the z pragma' value: [TrialZ crc32: 0 bytes: 'abc' length: 3].
	self show: 'crc32(abc) by path' value: [TrialZPath crc32: 0 bytes: 'abc' length: 3]
]

{ #category : #report }
TrialC class >> show: aString value: aBlock [
	Transcript showLine: 'trial ' , aString , ': ' , ([aBlock value printString] on: Error do: [:e | e class name , ' ' , e messageText])
]
