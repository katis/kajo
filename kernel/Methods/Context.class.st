"A frame made into an object on demand (ADR 0009 section 3): live while its frame runs, detached (a copy of its temps) once it returns. Sealed; read through primitives."
Class {
	#name : #Context,
	#superclass : #Object,
	#instVars : [
		'frame',
		'process',
		'method',
		'receiver',
		'closure',
		'pc',
		'marker'
	],
	#type : #variable
}

{ #category : #accessing }
Context >> aboutToReturn: value through: firstUnwindContext [
	"The VM sends this to the home Context of a non-local return that crosses an unwind mark."
	^ self sender resume: value through: firstUnwindContext
]

{ #category : #accessing }
Context >> closure [
	<primitive: 106>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> findNextHandlerContextStarting [
	<primitive: 110>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> findNextUnwindContextUpTo: aContext [
	<primitive: 109>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> foreignCall: anArray [
	"Calling C (docs/modules/ffi-call.md): the body of a binding, a method with a <cfunction:> pragma, whose primitive did not answer."
	^ Foreign call: self method receiver: self receiver arguments: anArray
]

{ #category : #accessing }
Context >> isContext [
	^ true
]

{ #category : #accessing }
Context >> isDead [
	<primitive: 107>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> leaveExit [
	"The receiver, an exit frame that has begun or is done, is left for good by a return or a restart: it is marked so first (temp 3), then asked whether a termination waits for it. A termination that came before the mark is found here; one that comes after it does not wait for the receiver (Process>>terminateUnwinding), whose block will never end. Answers when no termination waited, or when one now waits for an exit further out."
	self tempAt: 3 put: Unwinding leftMarker.
	(self tempAt: 2) == #terminate ifTrue: [
		self tempAt: 2 put: false.
		ProcessorScheduler activeProcess terminateUnwinding]
]

{ #category : #accessing }
Context >> method [
	<primitive: 104>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> pc [
	<primitive: 103>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> printOn: aStream [
	aStream print: self method
]

{ #category : #accessing }
Context >> receiver [
	<primitive: 105>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> resume: value through: firstUnwindContext [
	"Unwind thisContext to the receiver, running each pending unwind block from firstUnwindContext on (Context>>runExit:), then answer value as the receiver's last send's result. An exit frame that is not pending is left for good by this return (Context>>leaveExit): when a termination waited for it, the Process goes on terminating there, or, when an exit further out has begun and must end first, this return goes on to it."
	| ctx unwindBlock |
	ctx := firstUnwindContext.
	[ctx isNil] whileFalse: [
		(ctx tempAt: 2) isNil
			ifTrue: [
				unwindBlock := ctx tempAt: 1.
				thisContext terminateTo: ctx.
				ctx runExit: unwindBlock]
			ifFalse: [ctx leaveExit].
		ctx := ctx findNextUnwindContextUpTo: self].
	thisContext terminateTo: self.
	^ value
]

{ #category : #accessing }
Context >> return: value [
	"Return value from the receiver's frame to its sender, unwinding."
	^ self sender resume: value through: (thisContext findNextUnwindContextUpTo: self)
]

{ #category : #accessing }
Context >> runExit: aBlock [
	"Run aBlock, the receiver's exit block (an ensure: or ifCurtailed: frame an unwinder found pending), as an exit that has begun (calling C, part 2, step 0 a): this frame is marked as ensure:'s own is (temp 1 the block, temp 2 true while it runs, temp 3 for leaveExit; so it takes no second argument), so a termination that lands inside lets the block run to its end and goes on from here. The receiver is marked done (false) only after this frame is marked, so a termination before that finds it pending and runs the block itself: once either way."
	<unwind>
	| complete left |
	complete := true.
	self tempAt: 2 put: false.
	aBlock value.
	complete == true ifFalse: [
		complete := false.
		ProcessorScheduler activeProcess terminateUnwinding].
	^ left
]

{ #category : #accessing }
Context >> runExitTerminating: aBlock [
	"runExit: for a Process that unwinds to its end (Process>>unwindToEnd): marked from the start as an exit a termination waits for, so the Process goes on terminating however aBlock is left, by a return too."
	<unwind>
	| complete left |
	complete := #terminate.
	self tempAt: 2 put: false.
	aBlock value.
	complete := false.
	ProcessorScheduler activeProcess terminateUnwinding.
	^ left
]

{ #category : #accessing }
Context >> sender [
	<primitive: 100>
	^ self primitiveFailed
]

{ #category : #accessing }
Context >> size [
	<primitive: 111>
	^ 0
]

{ #category : #accessing }
Context >> stack [
	| out ctx |
	out := OrderedCollection new.
	ctx := self.
	[ctx notNil] whileTrue: [out add: ctx. ctx := ctx sender].
	^ out
]

{ #category : #accessing }
Context >> tempAt: index [
	<primitive: 101>
	^ self indexError: index
]

{ #category : #accessing }
Context >> tempAt: index put: anObject [
	<primitive: 102>
	^ self indexError: index
]

{ #category : #accessing }
Context >> terminateTo: aContext [
	<primitive: 108>
	^ self error: 'cannot cut the stack to ' , aContext printString
]

{ #category : #debugging }
Context >> primResend: anArray [
	"Primitive 156: the receiver, the caller of the running frame, runs again from the send its pc is after, with anArray (the send's receiver, then its arguments) as the operands; the running frame goes."
	<primitive: 156>
	^ self error: 'cannot re-execute the send of ' , self printString
]

{ #category : #debugging }
Context >> restartSendWith: anArray [
	"Unwind to the receiver, running every pending ensure: and ifCurtailed: block above it, then run the send the receiver's pc is after again with anArray (its receiver, then its arguments): a frame restart re-enters the current version of the method, a send retried after doesNotUnderstand: is looked up again (module 9b). Never returns here."
	^ self restartSendWith: anArray afterUnwinding: nil
]

{ #category : #debugging }
Context >> restartSendWith: anArray afterUnwinding: aBlockOrNil [
	"restartSendWith:, and aBlockOrNil runs once the blocks above have run, before the send (the debugger's restart and retry answer then: the development answers). Each unwind block is noted (Unwinding note:for:) so a Process waiting for this one can say where it stands."
	| ctx unwindBlock me |
	me := ProcessorScheduler activeProcess.
	ctx := thisContext findNextUnwindContextUpTo: self.
	[ctx isNil] whileFalse: [
		(ctx tempAt: 2) isNil
			ifTrue: [
				unwindBlock := ctx tempAt: 1.
				thisContext terminateTo: ctx.
				Unwinding note: unwindBlock for: me.
				ctx runExit: unwindBlock]
			ifFalse: [ctx leaveExit].
		ctx := ctx findNextUnwindContextUpTo: self].
	Unwinding forget: me.
	thisContext terminateTo: self.
	aBlockOrNil isNil ifFalse: [aBlockOrNil value].
	^ self primResend: anArray
]

{ #category : #debugging }
Context >> sendBeforePc [
	"{selector. argc} of the send the receiver's pc is just after, or nil."
	<primitive: 157>
	^ nil
]
