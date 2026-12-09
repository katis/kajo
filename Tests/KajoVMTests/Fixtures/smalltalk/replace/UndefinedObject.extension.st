Extension { #name : #UndefinedObject }

{ #category : #bench }
UndefinedObject >> run: w of: n [
	"Process 0 recompiles the ring's six methods from their sources thirty times, collecting after each round, and runs the ring once a round; the others run the ring meanwhile. The answer does not depend on the schedule."
	| ring sum reps |
	ring := ReplaceRing basicNew.
	sum := 0.
	w = 0 ifTrue: [
		1 to: 30 do: [:i |
			#('r0: n n < 2 ifTrue: [^ n]. ^ (self r1: n - 1) + (self r2: n - 2)' 'r1: n n < 2 ifTrue: [^ n]. ^ (self r2: n - 1) + (self r3: n - 2)' 'r2: n n < 2 ifTrue: [^ n]. ^ (self r3: n - 1) + (self r4: n - 2)' 'r3: n n < 2 ifTrue: [^ n]. ^ (self r4: n - 1) + (self r5: n - 2)' 'r4: n n < 2 ifTrue: [^ n]. ^ (self r5: n - 1) + (self r0: n - 2)' 'r5: n n < 2 ifTrue: [^ n]. ^ (self r0: n - 1) + (self r1: n - 2)') do: [:s | ReplaceRing compile: s].
			Smalltalk garbageCollect.
			sum := sum + (ring r0: 16)].
		^ sum].
	reps := 240 // n.
	[reps > 0] whileTrue: [
		sum := sum + (ring r0: 18).
		reps := reps - 1].
	^ sum
]
