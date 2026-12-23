"The trial's binding of zlib's crc32, its library named by <library: '/usr/lib/libz.1.dylib'>."
Class {
	#name : #TrialZPath,
	#superclass : #Object
}

{ #category : #accessing }
TrialZPath class >> library [
	<library: '/usr/lib/libz.1.dylib'>
]

{ #category : #calls }
TrialZPath class >> crc32: crc <UInt64> bytes: buf <ByteArray> length: n <UInt32> ^<UInt64> [
	<cfunction: 'crc32'>
	<length: #n of: #buf>
]
