"The tests' binding of zlib (calling C, docs/modules/ffi-call.md): what the person who binds a library writes, and nothing else."
Class {
	#name : #LibZ,
	#superclass : #Object
}

{ #category : #accessing }
LibZ class >> library [
	<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>
]

{ #category : #zlib }
LibZ class >> compress: dst <InOutBytes> length: lengthCell <InOutBytes> from: src <ByteArray> size: n <UInt64> ^<Int32> [
	<cfunction: 'compress'>
	<length: #lengthCell of: #dst>
	<length: #n of: #src>
]

{ #category : #zlib }
LibZ class >> compressBound: n <UInt64> ^<UInt64> [
	<cfunction: 'compressBound'>
]

{ #category : #zlib }
LibZ class >> crc32: crc <UInt64> bytes: buf <ByteArray> length: n <UInt32> ^<UInt64> [
	<cfunction: 'crc32'>
	<length: #n of: #buf>
]

{ #category : #zlib }
LibZ class >> noSuchFunction ^<Void> [
	<cfunction: 'kajo_no_such_function'>
]

{ #category : #zlib }
LibZ class >> uncompress: dst <InOutBytes> length: lengthCell <InOutBytes> from: src <ByteArray> size: n <UInt64> ^<Int32> [
	<cfunction: 'uncompress'>
	<length: #lengthCell of: #dst>
	<length: #n of: #src>
]
