Extension { #name : #UndefinedObject }

{ #category : #try }
UndefinedObject >> costS4i: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (CostC cost_s4i: i b: 3 c: 4 d: 5)].
	^ s
]

{ #category : #try }
UndefinedObject >> costS4m: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (CostC cost_s4m: i b: 2 c: 2.5 d: 3.5)].
	^ s
]

{ #category : #try }
UndefinedObject >> costS2: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (CostC cost_s2: i b: 2)].
	^ s
]

{ #category : #try }
UndefinedObject >> costBytes4: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (CostC cost_p4i: b32)].
	^ s
]

{ #category : #try }
UndefinedObject >> costBytes2: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (CostC cost_p2: b16)].
	^ s
]

{ #category : #try }
UndefinedObject >> costBytes20: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (CostC cost_p20: b144)].
	^ s
]

{ #category : #try }
UndefinedObject >> costPrim: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (Foreign errno)].
	^ s
]

{ #category : #try }
UndefinedObject >> costRead: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (o a)].
	^ s
]

{ #category : #try }
UndefinedObject >> costWrite: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + ((o a: i) c)].
	^ s
]

{ #category : #try }
UndefinedObject >> costBase: n with: o with: b16 with: b32 with: b144 [
	| s |
	s := 0.
	1 to: n do: [:i | s := s + (i)].
	^ s
]

{ #category : #try }
UndefinedObject >> run: w of: workers [
	"Each row twice, the second read; microseconds, the empty loop's beside it."
	| n o b16 b32 b144 |
	w = 0 ifFalse: [^ 0].
	n := 2000000.
	o := Cost4i new. o a: 1; c: 3.
	b16 := ByteArray new: 16. b32 := ByteArray new: 32. b144 := ByteArray new: 144.
	#(#costS4i:with:with:with:with: #costS4m:with:with:with:with: #costS2:with:with:with:with: #costBytes4:with:with:with:with: #costBytes2:with:with:with:with: #costBytes20:with:with:with:with: #costPrim:with:with:with:with: #costRead:with:with:with:with: #costWrite:with:with:with:with: #costBase:with:with:with:with:) do: [:sel | | t r |
		1 to: 2 do: [:k |
			t := Smalltalk microsecondClock.
			r := self perform: sel withArguments: {n. o. b16. b32. b144}.
			t := Smalltalk microsecondClock - t].
		Transcript showLine: 'cost ' , sel asString , ' us=' , t printString , ' n=' , n printString , ' sum=' , r printString].
	^ 1
]
