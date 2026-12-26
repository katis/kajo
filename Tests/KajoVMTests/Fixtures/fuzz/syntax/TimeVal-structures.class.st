"A binding with structures (calling C, docs/modules/ffi-structures.md): by pointer, by value and as the result."
Class {
	#name : #FuzzStructures,
	#superclass : #Object,
	#instVars : [
		'seconds <Int64>',
		'microseconds <Int32>'
	]
}

{ #category : #accessing }
FuzzStructures class >> library [
	<library: ''>
]

{ #category : #calls }
FuzzStructures class >> divide: n <Int32> by: d <Int32> ^<DivResult> [
	<cfunction: 'div'>
]

{ #category : #calls }
FuzzStructures class >> localtime: seconds <InOutBytes> ^<Pointer[Tm]> [
	<cfunction: 'localtime'>
]

{ #category : #calls }
FuzzStructures class >> move: r <CRect> by: p <CPoint> now: tv <Pointer[TimeVal]> ^<CRect> [
	<cfunction: 'move'>
	<errno>
]

{ #category : #calls }
FuzzStructures class >> wrong: p <Pointer> ^<Pointer[A, B]> [
	<cfunction: 'wrong'>
]
