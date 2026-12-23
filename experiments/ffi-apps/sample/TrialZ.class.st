"The trial's binding of zlib's crc32, its library named by <library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>."
Class {
	#name : #TrialZ,
	#superclass : #Object
}

{ #category : #accessing }
TrialZ class >> library [
	<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>
]

{ #category : #calls }
TrialZ class >> crc32: crc <UInt64> bytes: buf <ByteArray> length: n <UInt32> ^<UInt64> [
	<cfunction: 'crc32'>
	<length: #n of: #buf>
]
