"A Process stopped for the debugger (module 9b): why (error, step, suspended), the exception, its frames from where it stopped down (live Contexts: the Process runs nothing else while stopped), and the commands clients send it. The stopped Process itself waits on the semaphore and runs each command: a command answers its request; proceed and step let it go on (serve answers), restart, retry and terminate unwind its stack and never come back."
Class {
	#name : #DebugStop,
	#superclass : #Object,
	#instVars : [
		'process',
		'exception',
		'reason',
		'frames',
		'semaphore',
		'commands',
		'mutex',
		'resumeValue',
		'resuming',
		'atSend',
		'noted',
		'variables'
	]
}

{ #category : #accessing }
DebugStop >> atSend: aBoolean [
	"Whether the first frame's pc is at a send it is about to make (a step stopped at a poll) rather than after one."
	atSend := aBoolean
]

{ #category : #accessing }
DebugStop >> errorText [
	exception isNil ifTrue: [^ reason].
	^ [exception class name , ': ' , exception messageText] on: Error do: [:e | exception class name]
]

{ #category : #accessing }
DebugStop >> noteSummary [
	"Run by the stopped Process itself when it parks, where its Contexts are live: the summary another Process reads later (session.open's list of standing stops) is this one."
	noted := self summary
]

{ #category : #accessing }
DebugStop >> notedSummary [
	"The summary the stopped Process made when it parked (its frames read by itself); any Process may read it."
	^ noted ifNil: [(JsonObject new) at: 'process' put: process id; at: 'reason' put: reason; at: 'error' put: self errorText; yourself]
]

{ #category : #accessing }
DebugStop >> process [
	^ process
]

{ #category : #accessing }
DebugStop >> reason [
	^ reason
]

{ #category : #accessing }
DebugStop >> setProcess: aProcess exception: anException reason: aString frames: anArray [
	process := aProcess.
	exception := anException.
	reason := aString.
	frames := anArray.
	semaphore := Semaphore new.
	commands := OrderedCollection new.
	mutex := Mutex new.
	resuming := false.
	atSend := false
]

{ #category : #accessing }
DebugStop >> summary [
	"process.stopped's fields: the Process, why, the error, and each frame's method and source range."
	| o |
	o := JsonObject new.
	o at: 'process' put: process id; at: 'reason' put: reason; at: 'error' put: self errorText;
		at: 'frames' put: ((1 to: (frames size min: 32)) collect: [:i | self frameSummary: i]) asArray.
	^ o
]

{ #category : #commands }
DebugStop >> answer: aReplyTo with: anObject [
	"A command's answer: to a waiting request's holder (await:arguments:, terminate), else as the request's reply."
	(aReplyTo isKindOf: OrderedCollection) ifTrue: [^ aReplyTo add: anObject].
	anObject isString ifTrue: [^ DevProtocol reply: aReplyTo error: anObject].
	^ DevProtocol reply: aReplyTo result: anObject
]

{ #category : #commands }
DebugStop >> await: aSelector arguments: anArray [
	"From a request's Process (the development answers): queue a command whose answer the stopped Process puts in a holder once its unwinding has run (restart, retry), and wait for it at most about Process unwindBudgetMs. Answers what the request answers: whether the unwinding ran to its end and, if not, where it stands; a refusal is signalled as the error it was."
	| holder waited answer |
	holder := OrderedCollection new.
	mutex critical: [commands add: (Array with: aSelector with: anArray with: (Array with: holder with: nil))].
	semaphore signal.
	waited := 0.
	[holder notEmpty or: [waited >= Process unwindBudgetMs]] whileFalse: [
		(Delay forMilliseconds: 1) wait.
		waited := waited + 1].
	holder isEmpty ifTrue: [ | text |
		text := 'Process ' , process id printString , ' has not finished unwinding after ' , waited printString , ' ms: '
			, (Unwinding describe: (Unwinding blockOf: process)).
		Transcript showLine: text.
		^ self class unwound: text process: process].
	answer := holder first.
	(answer isString) ifTrue: [^ self error: answer].
	^ self class unwound: true process: process
]

{ #category : #commands }
DebugStop >> command: aSelector arguments: anArray replyTo: anEntry [
	"From a request's Process: queue a command for the stopped Process and wake it. anEntry is the request's {replyTo. session}, which the command answers."
	anEntry isNil ifTrue: [^ self].
	mutex critical: [commands add: (Array with: aSelector with: anArray with: anEntry)].
	semaphore signal
]

{ #category : #commands }
DebugStop >> evaluate: aString frame: anIndex replyTo: aReplyTo session: aSession [
	| value |
	value := Compiler evaluate: aString in: (self frameAt: anIndex).
	DevProtocol reply: aReplyTo result: (aSession describe: value)
]

{ #category : #commands }
DebugStop >> framesReplyTo: aReplyTo session: aSession [
	DevProtocol reply: aReplyTo result: ((1 to: frames size) collect: [:i | self frameDetail: i session: aSession]) asArray
]

{ #category : #commands }
DebugStop >> proceed: aValue replyTo: aReplyTo session: aSession [
	DevProtocol reply: aReplyTo result: true.
	resumeValue := aValue.
	resuming := true
]

{ #category : #commands }
DebugStop >> restart: anIndex replyTo: aReplyTo session: aSession [
	"Restart a frame: its sender runs again the send that made it, with the frame's receiver (a block frame's closure) and arguments; the frames above unwind."
	| f s send operands |
	f := self frameAt: anIndex.
	s := f sender.
	s isNil ifTrue: [^ self error: 'the bottom frame has no send to run again'].
	send := s sendBeforePc.
	send isNil ifTrue: [^ self error: 'the frame was not entered by a send'].
	operands := OrderedCollection new.
	f method isBlockMethod
		ifTrue: [operands add: f closure]
		ifFalse: [
			send first == f method selector ifFalse: [
				^ self error: 'the frame was entered by ' , send first printString , ', not by a send of its selector: restart its sender'].
			operands add: f receiver].
	1 to: f method numArgs do: [:i | operands add: (f tempAt: i)].
	operands size = (send last + 1) ifFalse: [^ self error: 'the send takes ' , send last printString , ' arguments, the frame ' , f method numArgs printString].
	self leave.
	s restartSendWith: operands asArray afterUnwinding: [self answer: aReplyTo with: true]
]

{ #category : #commands }
DebugStop >> retrySendReplyTo: aReplyTo session: aSession [
	"At doesNotUnderstand:, send the message again from where it was sent: looked up again, so a method defined since answers it."
	| dnu s send msg |
	(exception isKindOf: MessageNotUnderstood) ifFalse: [^ self error: 'the Process did not stop at doesNotUnderstand:'].
	dnu := exception signalerContext.
	(dnu notNil and: [dnu method selector == #doesNotUnderstand:]) ifFalse: [^ self error: 'no doesNotUnderstand: frame'].
	s := dnu sender.
	msg := exception message.
	send := s isNil ifTrue: [nil] ifFalse: [s sendBeforePc].
	(send notNil and: [send first == msg selector]) ifFalse: [^ self error: 'the message was not sent by a send of ' , msg selector printString].
	self leave.
	s restartSendWith: (Array with: exception receiver) , msg arguments afterUnwinding: [self answer: aReplyTo with: true]
]

{ #category : #commands }
DebugStop >> step: aMode frame: anIndex replyTo: aReplyTo session: aSession [
	"Let the Process go on and stop it again where the step ends: into, over or out of frame anIndex. A frame that is not at a send it is about to make goes on after its last send (after an error, into is over: the frame goes on after the send that failed)."
	| mode f |
	mode := (#('into' 'over' 'out') indexOf: aMode asString).
	mode = 0 ifTrue: [^ self error: 'a step is into, over or out'].
	f := self frameAt: anIndex.
	reason = 'error' ifTrue: [mode = 1 ifTrue: [mode := 2]].
	(anIndex = 1 and: [atSend]) ifFalse: [mode := mode + 4].
	DevProtocol reply: aReplyTo result: true.
	self leave.
	resumeValue := nil.
	resuming := true.
	process primStep: mode frame: f
]

{ #category : #commands }
DebugStop >> terminate [
	"From a request's Process: the stopped Process runs its unwind blocks and ends (terminateUnwinding, on its own stack), and this Process waits for that as Process>>terminate does, bounded the same way: past Process unwindBudgetMs the Process is ended where it stands, counted and reported. Answers whether its unwinding ran to its end."
	mutex critical: [commands add: (Array with: #terminateReplyTo:session: with: #() with: (Array with: OrderedCollection new with: nil))].
	semaphore signal.
	^ self class unwound: process awaitUnwinding process: process
]

{ #category : #commands }
DebugStop >> terminateReplyTo: aReplyTo session: aSession [
	"The stopped Process ends after its unwind blocks; the request's Process that queued this waits for it (terminate). An error that stopped a task of a TaskGroup counts from here: the developer lets the task go, and its group is told before the unwinding."
	self leave.
	exception ifNotNil: [:e | GroupTask active ifNotNil: [:t | t fail: e]].
	process unwindToEnd
]

{ #category : #frames }
DebugStop >> frameAt: anIndex [
	| i |
	i := anIndex ifNil: [1].
	(i isInteger and: [i between: 1 and: frames size]) ifFalse: [^ self error: 'no frame ' , i printString].
	^ frames at: i
]

{ #category : #frames }
DebugStop >> frameDetail: anIndex session: aSession [
	"A frame for the debugger: frameSummary and the receiver and variables described, and the source."
	| f o vars |
	f := frames at: anIndex.
	o := self frameSummary: anIndex.
	o at: 'receiver' put: (aSession describe: f receiver).
	vars := OrderedCollection new.
	(self variablesOf: f method) do: [:v | | value |
		value := [| x | x := f tempAt: (v at: 2). (v at: 3) isNil ifTrue: [x] ifFalse: [x isNil ifTrue: [nil] ifFalse: [x at: (v at: 3)]]]
			on: Error do: [:e | nil].
		vars add: ((aSession describe: value) at: 'name' put: v first; yourself)].
	o at: 'variables' put: vars asArray; at: 'source' put: f method sourceCode.
	^ o
]

{ #category : #frames }
DebugStop >> frameSummary: anIndex [
	"index, method, pc and the source range the pc is at ({start. end}, byte offsets from 1 in the method's source): the send the frame is in, or for the frame a step stopped, the send it is about to make."
	| f o pc range |
	f := frames at: anIndex.
	o := JsonObject new.
	pc := f pc.
	range := (anIndex = 1 and: [atSend])
		ifTrue: [f method sourceRangeAt: pc]
		ifFalse: [f method sourceRangeAt: pc - 1].
	o at: 'index' put: anIndex; at: 'method' put: f method printString; at: 'pc' put: pc; at: 'range' put: range.
	^ o
]

{ #category : #frames }
DebugStop >> variablesOf: aCompiledMethod [
	"Compiler frameVariablesOf: aCompiledMethod, found once per method for this stop. Finding them compiles the method's home source again, and that was nearly all of a frames reply (the failed sanitizer gate's part, docs/modules/review-3-small-fixes.md: 9 s alone under the sanitizer, 18 to 29.5 s in the suite, against the tools' 30 s request timeout, and a reconnect asks for the frames again, twice). A frame's method never changes while its Process is stopped (a fix compiles a new method; restart and step end this stop), and only the stopped Process runs the commands that read this table."
	variables isNil ifTrue: [variables := IdentityDictionary new].
	^ variables at: aCompiledMethod ifAbsent: [variables at: aCompiledMethod put: (Compiler frameVariablesOf: aCompiledMethod)]
]

{ #category : #serving }
DebugStop >> leave [
	Debugger unpark: self
]

{ #category : #serving }
DebugStop >> nextCommand [
	^ mutex critical: [commands isEmpty ifTrue: [nil] ifFalse: [commands removeFirst]]
]

{ #category : #serving }
DebugStop >> serve [
	"Wait for commands and run them, until one lets the Process go on: answer its value."
	[true] whileTrue: [ | cmd |
		semaphore wait.
		cmd := self nextCommand.
		cmd isNil ifFalse: [
			[self perform: cmd first withArguments: (cmd at: 2) , (Array with: (cmd at: 3) first with: (cmd at: 3) last)]
				on: Error do: [:e | self answer: (cmd at: 3) first with: e printString].
			resuming ifTrue: [
				(cmd first == #step:frame:replyTo:session:) ifFalse: [self leave].
				^ resumeValue]]]
]

{ #category : #'instance creation' }
DebugStop class >> process: aProcess exception: anException reason: aString frames: anArray [
	^ self new setProcess: aProcess exception: anException reason: aString frames: anArray
]

{ #category : #'instance creation' }
DebugStop class >> unwound: aReport process: aProcess [
	"process.terminate's, process.restart's and process.retrySend's answer (the development answers): whether the unwinding ran to its end (aReport true), and otherwise what aReport says of where it stood (cutOff)."
	| o |
	o := JsonObject new.
	o at: 'process' put: aProcess id; at: 'unwound' put: aReport == true.
	aReport == true ifFalse: [o at: 'cutOff' put: aReport asString].
	^ o
]
