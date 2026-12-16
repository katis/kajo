"The C library, as far as ExternalBytes needs it: memory made and freed, and copies between C memory and Kajo's bytes. A binding like any other (the process's own C library: the empty library name)."
Class {
	#name : #LibC,
	#superclass : #Object
}

{ #category : #accessing }
LibC class >> library [
	<library: ''>
]

{ #category : #memory }
LibC class >> copyInto: dst <InOutBytes> from: src <ExternalAddress> size: n <UInt64> ^<ExternalAddress> [
	<cfunction: 'memcpy'>
	<length: #n of: #dst>
	<length: #n of: #src>
]

{ #category : #memory }
LibC class >> copyTo: dst <ExternalAddress> from: src <ByteArray> size: n <UInt64> ^<ExternalAddress> [
	<cfunction: 'memcpy'>
	<length: #n of: #dst>
	<length: #n of: #src>
]

{ #category : #memory }
LibC class >> free: p <ExternalAddress> ^<Void> [
	<cfunction: 'free'>
]

{ #category : #memory }
LibC class >> malloc: n <UInt64> ^<ExternalAddress> [
	<cfunction: 'malloc'>
]
