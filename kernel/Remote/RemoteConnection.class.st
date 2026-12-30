"One side of a connection, over which eventual sends go (docs/modules/remote-and-isolates.md, part 1). Today both ends are in one image: pair makes two sides joined by a queue each way, loop makes one that is its own other side, and local is the loop that an eventual send to an object of this image takes, so that a fake in a test and a real peer cannot differ.

What passes by copy: nil, Booleans, numbers, Characters, Strings, Symbols, ByteArrays, and Arrays, OrderedCollections and Dictionaries of what passes. By reference: an instance of a class that says so (RemoteObject), a block, a Remote, a Promise. A key of a Dictionary passes by copy only. Everything else is refused at the send, before anything has left.

The calls that arrive are tasks of the connection's group, so a connection that ends leaves none behind. close ends both sides: each promise without an answer is broken with Disconnected, and so is every later send.

The tables, all inside lock: exports (objects given to the other side, by number; byObject finds them), imports (what each Remote here holds of the other side), questions (calls that left and have no answer), answers (calls that arrived, until the other side says that it names the answer no more), laters (promises of the other side, by number), given (this side's promises that the other side waits for). One side's numbers are positive and the other's negative. Inside lock nothing takes the lock of a promise that somebody else has, or a group's, and no code of a user's class runs.

A message is an Array: #call, #resolve, #reject, #finish (answers named no more), #cancel, #release, #settle, #fail (one of given), #abort. In it a collection is {#array. elements} and so on (flatten:into:), so an Array is never data."
Class {
	#name : #RemoteConnection,
	#superclass : #Object,
	#instVars : [
		'side',
		'lock',
		'incoming',
		'outgoing',
		'limit',
		'group',
		'exports',
		'byObject',
		'imports',
		'questions',
		'answers',
		'laters',
		'given',
		'after',
		'done',
		'watchers',
		'nextExport',
		'nextCall',
		'nextLater',
		'closed',
		'sweeping',
		'sent'
	],
	#classInstVars : [
		'local',
		'marks'
	]
}

{ #category : #accessing }
RemoteConnection >> group ^<TaskGroup> [
	"The calls that arrived are its tasks."
	^ group
]

{ #category : #accessing }
RemoteConnection >> isClosed ^<Boolean> [
	^ closed
]

{ #category : #accessing }
RemoteConnection >> limit ^<Integer> [
	"Milliseconds within which each answer must have come."
	^ limit
]

{ #category : #accessing }
RemoteConnection >> setSide: anInteger limit: milliseconds [
	side := anInteger.
	limit := milliseconds.
	lock := Mutex new.
	group := TaskGroup outermost.
	nextExport := 0.
	nextCall := 0.
	nextLater := 0.
	sent := 0.
	closed := false.
	sweeping := false.
	after := OrderedCollection new.
	done := OrderedCollection new.
	self setTables
]

{ #category : #accessing }
RemoteConnection >> setTables [
	exports := Dictionary new.
	byObject := IdentityDictionary new.
	imports := Dictionary new.
	questions := Dictionary new.
	answers := Dictionary new.
	laters := Dictionary new.
	given := Dictionary new.
	watchers := OrderedCollection new
]

{ #category : #accessing }
RemoteConnection >> takesFrom: aQueue putsInto: anotherQueue [
	incoming := aQueue.
	outgoing := anotherQueue
]

{ #category : #beginning }
RemoteConnection >> root: anObject [
	"How a connection begins inside one image: anObject, of this side, as a message names it. The other side makes the Remote of that with theRoot:."
	| references raw |
	references := OrderedCollection new.
	raw := self flatten: anObject into: references.
	[] ensure: [
		lock critical: [references do: [:r | self name: r for: nil]].
		self startLaters].
	^ raw
]

{ #category : #beginning }
RemoteConnection >> theRoot: anArray [
	^ lock critical: [self decode: anArray into: nil at: nil holes: nil]
]

{ #category : #ending }
RemoteConnection >> close ^<Self> [
	"End the connection, here and on the other side. The calls it serves are stopped, their exit blocks run; this does not wait for them."
	self shut: true
]

{ #category : #ending }
RemoteConnection >> cut [
	"As if the connection were lost: the other side is told nothing. For tests."
	self shut: false
]

{ #category : #ending }
RemoteConnection >> shut: aBoolean [
	"Whole. The cancel of the group is last: the sender may be a call that this side serves, which ends in it."
	[] ensure: [ | broken told |
		lock critical: [closed ifFalse: [
			aBoolean ifTrue: [self put: {#abort}].
			closed := true.
			broken := questions values asArray , laters values asArray.
			told := watchers.
			self setTables]].
		broken isNil ifFalse: [
			broken do: [:p | p breakApartWith: Disconnected new].
			told do: [:b | [b cull: Disconnected new] fork].
			group cancel]]
]

{ #category : #ending }
RemoteConnection >> whenBroken: aBlock <[Exception, ^Dynamic]> ^<Self> [
	"Run aBlock with Disconnected when the connection ends, in a Process of its own; at once here when it has ended."
	| now |
	[] ensure: [lock critical: [(now := closed) ifFalse: [watchers add: aBlock]]].
	now ifTrue: [aBlock cull: Disconnected new]
]

{ #category : #inspecting }
RemoteConnection >> lineOf: anObject [
	^ lock critical: [byObject at: anObject ifAbsent: [nil]]
]

{ #category : #inspecting }
RemoteConnection >> sentCount [
	"How many messages have left."
	^ sent
]

{ #category : #inspecting }
RemoteConnection >> table [
	"How many of each are kept: exports, imports, questions, answers, laters."
	^ lock critical: [{exports size. imports size. questions size. answers size. laters size}]
]

{ #category : #'messages in' }
RemoteConnection >> arrive: m [
	"The arguments become objects now, in the order of the messages, and not when the call runs: a release behind this call cannot take one away."
	| call kind starts target |
	starts := OrderedCollection new.
	lock critical: [
		(m at: 7) do: [:k | answers removeKey: k ifAbsent: [nil]].
		call := RemoteCall basicNew setConnection: self id: (m at: 2) selector: (m at: 4) chain: (m at: 6); yourself.
		answers at: call id put: call.
		self decodeArguments: (m at: 5) of: call.
		target := m at: 3.
		kind := target at: 1.
		kind == #yours ifTrue: [self enter: call at: (exports at: (target at: 2) ifAbsent: [nil]) into: starts].
		kind == #local ifTrue: [self enter: call at: (self exportFor: (target at: 2) rule: (target at: 3)) into: starts].
		kind == #answer ifTrue: [ | before |
			before := answers at: (target at: 2) ifAbsent: [nil].
			before isNil
				ifTrue: [self enter: call at: nil into: starts]
				ifFalse: [before isSettled ifTrue: [self give: call its: before into: starts] ifFalse: [before addPending: call]]]].
	starts do: [:c | self start: c]
]

{ #category : #'messages in' }
RemoteConnection >> cancel: anInteger [
	"The other side wants the answer no more, and will not name it. What was sent to it is broken."
	| call task starts |
	starts := OrderedCollection new.
	lock critical: [
		call := answers removeKey: anInteger ifAbsent: [nil].
		call isNil ifFalse: [
			task := call cancel.
			(call export notNil and: [call export waiting includes: call]) ifTrue: [starts add: call].
			answers do: [:c | (c dropPending: call) ifTrue: [starts add: call]]]].
	task isNil ifFalse: [
		task cancel.
		task isSettled ifFalse: [self seeOut: task]].
	starts do: [:c | self over: c]
]

{ #category : #'messages in' }
RemoteConnection >> rejected: anInteger named: aName text: aText [
	| p |
	lock critical: [
		p := questions removeKey: anInteger ifAbsent: [nil].
		p isNil ifFalse: [
			p failure: (RemoteError named: aName text: aText).
			done addLast: anInteger]].
	p isNil ifFalse: [p breakApartWith: p failure]
]

{ #category : #'messages in' }
RemoteConnection >> released: anInteger count: aCount [
	lock critical: [(exports at: anInteger ifAbsent: [nil]) ifNotNil: [:e | e count: e count - aCount. self drop: e]]
]

{ #category : #'messages in' }
RemoteConnection >> resolved: anInteger with: raw [
	"An answer that is an object of this side is still named by the other side, for as long as the promise lives: what is sent to it goes there first, behind what was sent before."
	| p x |
	lock critical: [
		p := questions removeKey: anInteger ifAbsent: [nil].
		p isNil ifTrue: [self giveBack: raw] ifFalse: [ | home |
			x := self decodeAnswer: raw.
			home := raw class == Array and: [(raw at: 1) == #yours].
			(x isKindOf: RemoteError) ifTrue: [p failure: x. home := false] ifFalse: [p arrived: x home: home].
			home ifTrue: [Ephemeron key: p value: anInteger finalizer: [:i | self finish: i]] ifFalse: [done addLast: anInteger]]].
	p isNil ifTrue: [^ self].
	(x isKindOf: RemoteError) ifTrue: [p breakApartWith: x] ifFalse: [p resolveApart: x]
]

{ #category : #'messages in' }
RemoteConnection >> settledLater: m [
	| p x |
	lock critical: [
		p := laters removeKey: (m at: 2) ifAbsent: [nil].
		x := (m at: 1) == #fail
			ifTrue: [RemoteError named: (m at: 3) text: (m at: 4)]
			ifFalse: [p isNil ifTrue: [self giveBack: (m at: 3)] ifFalse: [self decodeAnswer: (m at: 3)]]].
	p isNil ifTrue: [^ self].
	(x isKindOf: RemoteError) ifTrue: [p breakApartWith: x] ifFalse: [p resolveApart: x]
]

{ #category : #'messages in' }
RemoteConnection >> take: m [
	"By the reader of incoming, one message after another. It waits for nothing but the lock, and nobody's block runs in it."
	| kind |
	closed ifTrue: [^ self].
	kind := m at: 1.
	kind == #call ifTrue: [^ self arrive: m].
	kind == #resolve ifTrue: [^ self resolved: (m at: 2) with: (m at: 3)].
	kind == #reject ifTrue: [^ self rejected: (m at: 2) named: (m at: 3) text: (m at: 4)].
	kind == #finish ifTrue: [^ lock critical: [(m at: 2) do: [:k | answers removeKey: k ifAbsent: [nil]]]].
	kind == #cancel ifTrue: [^ self cancel: (m at: 2)].
	kind == #release ifTrue: [^ self released: (m at: 2) count: (m at: 3)].
	kind == #abort ifTrue: [^ self shut: false].
	self settledLater: m
]

{ #category : #'messages out' }
RemoteConnection >> finish: anInteger [
	"The promise of an answer of this side was forgotten."
	[] ensure: [lock critical: [self put: {#finish. {anInteger}}]]
]

{ #category : #'messages out' }
RemoteConnection >> flush [
	"What waits for the next call or the clock goes now. For tests."
	[] ensure: [lock critical: [done isEmpty ifFalse: [self put: {#finish. self takeDone}]]]
]

{ #category : #'messages out' }
RemoteConnection >> heardOfEnd: aPromise [
	"aPromise is over: the other side is told of a cancel, whoever sent it. Here too when it was cancelled before it left: then it has no number yet, and leave: finds it settled."
	aPromise isCancelled ifTrue: [lock critical: [
		(aPromise id notNil and: [(questions removeKey: aPromise id ifAbsent: [nil]) notNil]) ifTrue: [self put: {#cancel. aPromise id}]]].
	aPromise forgetSources
]

{ #category : #'messages out' }
RemoteConnection >> put: aMessage [
	"Inside the lock, and in an exit block."
	closed ifTrue: [^ self].
	sent := sent + 1.
	outgoing nextPut: aMessage
]

{ #category : #'messages out' }
RemoteConnection >> startLaters [
	"In an exit block, outside the lock. A promise that the other side cannot know: a task waits for it and sends what came, which may hold others."
	| list |
	after isEmpty ifTrue: [^ self].
	list := lock critical: [ | all | all := after. after := OrderedCollection new. all].
	list do: [:each | group spawn: [ | references raw failure |
		references := OrderedCollection new.
		[raw := self flatten: each last value into: references] on: Error do: [:e | failure := RemoteError from: e].
		[] ensure: [
			lock critical: [
				given removeKey: each first ifAbsent: [nil].
				failure isNil
					ifTrue: [references do: [:r | self name: r for: nil]. self put: {#settle. each first. raw}]
					ifFalse: [self put: {#fail. each first. failure remoteClassName. failure remoteText}]].
			self startLaters].
		nil]]
]

{ #category : #'messages out' }
RemoteConnection >> takeDone [
	"Inside the lock: the answers this side names no more. The next call says so, or the clock."
	| all |
	done isEmpty ifTrue: [^ #()].
	all := done asArray.
	done := OrderedCollection new.
	^ all
]

{ #category : #passing }
RemoteConnection >> decode: raw into: aCollection at: aKey holes: holes [
	"Inside the lock: the object that raw stands for. A promise that belongs in aCollection at aKey is noted in holes, when there are any to fill."
	| tag x out p |
	raw class == Array ifFalse: [^ raw].
	tag := raw at: 1.
	x := raw at: 2.
	tag == #array ifTrue: [
		out := Array new: x size.
		1 to: x size do: [:i | out at: i put: (self decode: (x at: i) into: out at: i holes: holes)].
		^ out].
	tag == #ordered ifTrue: [
		out := OrderedCollection new.
		1 to: x size do: [:i | out addLast: (self decode: (x at: i) into: out at: i holes: holes)].
		^ out].
	tag == #dictionary ifTrue: [
		out := Dictionary new.
		1 to: x size by: 2 do: [:i | | k |
			k := self decode: (x at: i) into: nil at: nil holes: nil.
			out at: k put: (self decode: (x at: i + 1) into: out at: k holes: holes)].
		^ out].
	tag == #yours ifTrue: [^ (exports at: x ifAbsent: [^ self missing]) object].
	tag == #mine ifTrue: [^ self import: x].
	p := tag == #answer
		ifTrue: [(answers at: x ifAbsent: [^ self missing]) value]
		ifFalse: [laters at: x ifAbsentPut: [Promise new]].
	holes isNil ifFalse: [holes add: {aCollection. aKey. p}].
	^ p
]

{ #category : #passing }
RemoteConnection >> decodeAnswer: raw [
	"Inside the lock: what raw stands for, or a RemoteError when it names what is gone. No object that passes is a RemoteError."
	^ [self decode: raw into: nil at: nil holes: nil] on: RemoteRefused do: [:e | RemoteError from: e]
]

{ #category : #passing }
RemoteConnection >> decodeArguments: raw of: aCall [
	"Inside the lock."
	| holes |
	raw isEmpty ifTrue: [^ aCall arguments: raw holes: raw].
	holes := OrderedCollection new.
	[aCall arguments: (self decode: raw into: nil at: nil holes: holes) holes: holes]
		on: RemoteRefused do: [:e | aCall failure: (RemoteError from: e)]
]

{ #category : #passing }
RemoteConnection >> flatten: anObject into: references [
	^ self flatten: anObject into: references inside: OrderedCollection new
]

{ #category : #passing }
RemoteConnection >> flatten: x into: references inside: path [
	"Outside the lock: x as a message holds it, copied, so that nobody changes it afterwards; or RemoteRefused. What passes by reference is {#reference. x. its line's rule}, collected in references, and gets its number in the step in which the message leaves (name:for:). path holds the collections x is inside."
	| class out held |
	(x isNil or: [x == true or: [x == false or: [x isSymbol or: [x isInteger or: [x isCharacter or: [x isFloat or: [x isFraction]]]]]]]) ifTrue: [^ x].
	class := x class.
	class == String ifTrue: [^ x copyFrom: 1 to: x byteSize].
	class == ByteArray ifTrue: [^ x copy].
	(class == Array or: [class == OrderedCollection or: [class == Dictionary]]) ifFalse: [^ self refer: x into: references].
	(path anySatisfy: [:each | each == x]) ifTrue: [^ RemoteRefused signal: 'a collection that holds itself does not pass'].
	path addLast: x.
	class == Dictionary
		ifTrue: [
			out := OrderedCollection new.
			x keysAndValuesDo: [:k :v |
				held := references size.
				out addLast: (self flatten: k into: references inside: path).
				references size = held ifFalse: [^ RemoteRefused signal: 'a key of a Dictionary passes by copy only'].
				out addLast: (self flatten: v into: references inside: path)].
			out := {#dictionary. out asArray}]
		ifFalse: [
			out := x asArray collect: [:each | self flatten: each into: references inside: path].
			out := {class == Array ifTrue: [#array] ifFalse: [#ordered]. out}].
	path removeLast.
	^ out
]

{ #category : #passing }
RemoteConnection >> giveBack: raw [
	"Inside the lock: what came for a promise that nobody waits for any more. What it counted goes back."
	raw class == Array ifFalse: [^ self].
	(raw at: 1) == #mine ifTrue: [^ self put: {#release. raw at: 2. 1}].
	(raw at: 2) class == Array ifTrue: [(raw at: 2) do: [:each | self giveBack: each]]
]

{ #category : #passing }
RemoteConnection >> missing [
	^ RemoteRefused signal: 'an object of the message was released'
]

{ #category : #passing }
RemoteConnection >> name: aReference for: aCallIdOrNil [
	"Inside the lock, where the message leaves: what the other side finds x by."
	| x rule e |
	x := aReference at: 2.
	rule := aReference at: 3.
	aReference at: 3 put: nil.
	((x isKindOf: Remote) and: [x connection == self]) ifTrue: [^ aReference at: 1 put: #yours; at: 2 put: x number].
	(x isKindOf: Promise) ifTrue: [
		((x isKindOf: RemotePromise) and: [x connection == self and: [(x hasArrived and: [x isHome]) or: [questions includesKey: x id]]])
			ifTrue: [^ aReference at: 1 put: #answer; at: 2 put: x id].
		nextLater := nextLater + side.
		given at: nextLater put: aCallIdOrNil.
		after addLast: {nextLater. x}.
		^ aReference at: 1 put: #later; at: 2 put: nextLater].
	e := self exportFor: x rule: rule.
	e count: e count + 1.
	aReference at: 1 put: #mine; at: 2 put: e number
]

{ #category : #passing }
RemoteConnection >> refer: x into: references [
	"x does not pass by copy."
	| reference |
	(x isKindOf: Remote) ifTrue: [x isBroken ifTrue: [^ RemoteRefused signal: 'the Remote was released, or its connection has ended']] ifFalse: [
		((x isKindOf: RemotePromise) and: [x connection == self and: [x hasArrived and: [x isHome not]]])
			ifTrue: [^ self flatten: x arrivedValue into: references].
		(RemoteConnection isReference: x) ifFalse: [^ RemoteRefused signal: 'an instance of ' , x class name , ' does not pass: its class does not say how']].
	reference := {#reference. x. RemoteConnection ruleOf: x}.
	references addLast: reference.
	^ reference
]

{ #category : #references }
RemoteConnection >> drop: anExport [
	"Inside the lock: gone when nobody there holds it and no call is in its line."
	(anExport count = 0 and: [anExport isIdle]) ifTrue: [
		exports removeKey: anExport number ifAbsent: [nil].
		byObject removeKey: anExport object ifAbsent: [nil]]
]

{ #category : #references }
RemoteConnection >> exportFor: anObject rule: aSymbolOrNil [
	"Inside the lock."
	^ byObject at: anObject ifAbsent: [ | e |
		nextExport := nextExport + 1.
		e := RemoteExport new setObject: anObject number: nextExport rule: aSymbolOrNil; yourself.
		exports at: nextExport put: e.
		byObject at: anObject put: e.
		e]
]

{ #category : #references }
RemoteConnection >> import: anInteger [
	"Inside the lock: the Remote for the number, the same one as long as somebody has it."
	| hold remote |
	hold := imports at: anInteger ifAbsent: [nil].
	remote := hold isNil ifTrue: [nil] ifFalse: [hold remote].
	remote isNil ifTrue: [
		hold := RemoteHold new setNumber: anInteger; yourself.
		remote := Remote on: self hold: hold.
		hold setRemote: remote.
		hold count: 1.
		imports at: anInteger put: hold.
		self watch: remote.
		^ remote].
	hold count: hold count + 1.
	^ remote
]

{ #category : #references }
RemoteConnection >> mourn: aHold [
	"The Remote of aHold was found forgotten. If it came again after its Ephemeron was made, somebody may have it: it is watched again."
	[] ensure: [lock critical: [aHold isReleased ifFalse: [ | r |
		r := aHold remote.
		(r notNil and: [aHold count > aHold seen]) ifTrue: [self watch: r] ifFalse: [self release: aHold]]]]
]

{ #category : #references }
RemoteConnection >> release: aHold [
	"Once. The count goes back: one that is on its way here meanwhile makes a new Remote."
	[] ensure: [lock critical: [aHold isReleased ifFalse: [
		aHold release.
		(imports at: aHold number ifAbsent: [nil]) == aHold ifTrue: [imports removeKey: aHold number].
		self put: {#release. aHold number. aHold count}]]]
]

{ #category : #references }
RemoteConnection >> watch: aRemote [
	aRemote hold in: [:h |
		h seen: h count.
		Ephemeron key: aRemote value: h finalizer: [:each | self mourn: each]]
]

{ #category : #sending }
RemoteConnection >> leave: p to: aTarget selector: aSymbol arguments: raw references: references chain: anArray sources: sources [
	"In an exit block: the message leaves, or p is broken with what stands in the way. A promise that its group has cancelled already never leaves."
	| problem sweep |
	sweep := false.
	lock critical: [ | target |
		target := closed ifTrue: [Disconnected new] ifFalse: [(aTarget isKindOf: RemotePromise) ifTrue: [self targetFor: aTarget] ifFalse: [aTarget]].
		(target isKindOf: Exception) ifTrue: [problem := target] ifFalse: [p isSettled ifFalse: [
			nextCall := nextCall + side.
			p setConnection: self id: nextCall selector: aSymbol sources: sources.
			questions at: nextCall put: p.
			references do: [:r | self name: r for: nextCall].
			self put: {#call. nextCall. target. aSymbol. raw. anArray. self takeDone}.
			sweeping ifFalse: [sweeping := true. sweep := true]]]].
	self startLaters.
	sweep ifTrue: [[[self sweep] whileTrue] forkAt: ProcessorScheduler userSchedulingPriority].
	problem isNil ifFalse: [p breakWith: problem]
]

{ #category : #sending }
RemoteConnection >> receiver: aReceiver [
	"Outside the lock: how a message names aReceiver, or the promise it is, or the error for one that takes no message."
	(aReceiver isKindOf: RemotePromise) ifTrue: [(aReceiver connection == self) ifTrue: [^ aReceiver]].
	((aReceiver isKindOf: Remote) and: [aReceiver connection == self]) ifTrue: [
		aReceiver hold isReleased ifTrue: [^ RemoteRefused signal: 'the Remote was released'].
		^ {#yours. aReceiver number}].
	(RemoteConnection isReference: aReceiver) ifFalse: [
		^ RemoteError named: 'RemoteRefused' text: 'an instance of ' , aReceiver class name , ' takes no remote messages: its class does not pass by reference'].
	^ {#local. aReceiver. RemoteConnection ruleOf: aReceiver}
]

{ #category : #sending }
RemoteConnection >> send: aSymbol arguments: anArray to: aReceiver ^<Promise> [
	"An eventual send, aReceiver being a Remote or a promise of this connection or any object of this side. The call belongs to the group the sender runs in. All from the making of the promise on is one exit block: a group waits for what it owns, so its promise must leave or be broken."
	| references raw target owner call chain sources p |
	(aSymbol isSymbol and: [anArray class == Array]) ifFalse: [^ self error: 'an eventual send takes a Symbol and an Array of the arguments'].
	references := OrderedCollection new.
	raw := anArray isEmpty ifTrue: [#()] ifFalse: [self flatten: anArray into: references].
	target := self receiver: aReceiver.
	owner := TaskGroup enclosing.
	call := RemoteCall active.
	chain := (call notNil and: [call connection == self]) ifTrue: [call chainForSends] ifFalse: [#()].
	sources := OrderedCollection new.
	target == aReceiver ifTrue: [sources addLast: aReceiver].
	references do: [:r | (((r at: 2) isKindOf: RemotePromise) and: [(r at: 2) connection == self]) ifTrue: [sources addLast: (r at: 2)]].
	sources do: [:each | each beAsked].
	[] ensure: [
		p := RemotePromise ownedBy: owner.
		p hearOfEnd: [:x | self heardOfEnd: x].
		self leave: p to: target selector: aSymbol arguments: raw references: references chain: chain sources: sources].
	^ p
]

{ #category : #sending }
RemoteConnection >> takesNone: anAnswer [
	^ RemoteError named: 'RemoteRefused' text: 'the answer is ' , anAnswer class name , ', a copy: it takes no remote messages'
]

{ #category : #sending }
RemoteConnection >> targetFor: aPromise [
	"Inside the lock: how a message names what aPromise becomes, or the error it has."
	| x |
	aPromise hasArrived ifTrue: [
		aPromise isHome ifTrue: [^ {#answer. aPromise id}].
		x := aPromise arrivedValue.
		(x isKindOf: Remote) ifTrue: [^ {#yours. x number}].
		^ self takesNone: x].
	(questions includesKey: aPromise id) ifTrue: [^ {#answer. aPromise id}].
	^ aPromise failure ifNil: [TaskCancelled new]
]

{ #category : #serving }
RemoteConnection >> enter: aCall at: anExportOrNil into: starts [
	"Inside the lock: aCall has its object. It goes into the object's line, or into starts: to run now, or with its refusal."
	| refusal |
	refusal := anExportOrNil isNil ifTrue: ['no such object'] ifFalse: [
		aCall failure isNil ifTrue: [self refusalOf: aCall for: anExportOrNil object] ifFalse: [nil]].
	refusal isNil ifFalse: [aCall failure: (RemoteError named: 'RemoteRefused' text: refusal)].
	aCall failure isNil ifFalse: [
		anExportOrNil isNil ifFalse: [self drop: anExportOrNil].
		^ starts addLast: aCall].
	aCall target: anExportOrNil object.
	aCall export: anExportOrNil.
	(anExportOrNil admit: aCall) ifTrue: [starts addLast: aCall]
]

{ #category : #serving }
RemoteConnection >> give: aCall its: aSettledCall into: starts [
	"Inside the lock: aCall was sent to an answer that is known now."
	aSettledCall failure isNil ifFalse: [aCall failure: aSettledCall failure. ^ starts addLast: aCall].
	aSettledCall passes ifTrue: [^ self enter: aCall at: (self exportFor: aSettledCall result rule: aSettledCall rule) into: starts].
	aCall failure: (self takesNone: aSettledCall result).
	starts addLast: aCall
]

{ #category : #serving }
RemoteConnection >> leaveLine: aCall [
	"aCall answers with a promise, or was passed on: the next may come in. Whole, or an ask would lose the next one."
	[] ensure: [ | next |
		lock critical: [aCall export ifNotNil: [:e |
			next := e leave: aCall.
			aCall export: nil.
			self drop: e]].
		next isNil ifFalse: [self start: next]]
]

{ #category : #serving }
RemoteConnection >> over: aCall [
	"However aCall ended, and also when it never ran. What that ends in turn (a call sent to an answer that failed) is ended here too, one after another and not one inside the other: such a chain can be long."
	| ended |
	ended := OrderedCollection new add: aCall; yourself.
	[ended isEmpty] whileFalse: [
		(self settle: ended removeFirst) do: [:c |
			c isToRun ifTrue: [self start: c] ifFalse: [ended addLast: c]]]
]

{ #category : #serving }
RemoteConnection >> refusalOf: aCall for: anObject [
	"Inside the lock, before the call stands in a line: why it may not be made, or nil. What stands for another object asks there."
	| s m mark |
	s := aCall selector.
	((anObject isKindOf: Remote) or: [anObject isKindOf: Promise]) ifTrue: [^ nil].
	anObject isBlock ifTrue: [
		(#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: s) ifFalse: [^ 'a block takes value and its argument forms, not #' , s].
		^ s numArgs = aCall arguments size ifTrue: [nil] ifFalse: ['wrong number of arguments for #' , s]].
	m := anObject class lookupSelector: s.
	mark := m isNil ifTrue: [nil] ifFalse: [RemoteConnection markOf: m].
	mark isNil ifTrue: [^ '#' , s , ' of ' , anObject class name , ' is not marked <remote>'].
	m numArgs = aCall arguments size ifFalse: [^ 'wrong number of arguments for #' , s].
	aCall method: m needsNoLine: mark == #noLine.
	^ nil
]

{ #category : #serving }
RemoteConnection >> seeOut: aPromise [
	"The promise of a cancelled call's task. A task that died where it stood (a VM error) told nobody, and its group finds that out only when somebody waits: a Process waits here, or the call would keep its line for ever."
	[[aPromise value] on: Error do: [:e | nil]] forkAt: ProcessorScheduler userSchedulingPriority
]

{ #category : #serving }
RemoteConnection >> settle: aCall [
	"The answer goes out, what was sent to it goes into its line, and the line of aCall goes on, in one step. Answers the calls whose turn it is now."
	| starts failure value |
	starts := OrderedCollection new.
	failure := aCall outcome.
	lock critical: [
		aCall isSettled ifFalse: [
			aCall isCancelled ifFalse: [
				failure isNil
					ifTrue: [
						aCall references do: [:r | self name: r for: nil].
						self put: {#resolve. aCall id. aCall raw}]
					ifFalse: [self put: {#reject. aCall id. failure remoteClassName. failure remoteText}]].
			aCall settleWith: failure.
			value := aCall valueOrNil.
			aCall takePending do: [:c | self give: c its: aCall into: starts]].
		aCall export ifNotNil: [:e |
			(e leave: aCall) ifNotNil: [:next | starts addLast: next].
			aCall export: nil.
			self drop: e]].
	self startLaters.
	value isNil ifFalse: [failure isNil ifTrue: [value resolve: aCall result] ifFalse: [value breakWith: failure]].
	^ starts
]

{ #category : #serving }
RemoteConnection >> start: aCall [
	"Outside the lock. One that has failed already, or was cancelled in its line, is over without a beginning. However its task ends, and with no turn too, over: hears of it. When the connection has ended nobody waits for an answer, and the rest of a line is left where it is."
	| p cancelled |
	closed ifTrue: [^ self].
	aCall isToRun ifFalse: [^ self over: aCall].
	p := group spawn: [aCall evaluate].
	p hearOfEnd: [:x | self over: aCall].
	lock critical: [aCall task: p. cancelled := aCall isCancelled].
	cancelled ifTrue: [p cancel]
]

{ #category : #serving }
RemoteConnection >> step: aCall asideFor: aPromise [
	"aCall begins to wait for aPromise: the calls that make that answer may come in. Whole, or an ask would lose the one that starts."
	[] ensure: [ | next |
		lock critical: [
			aCall waitsOn: aPromise.
			aCall export ifNotNil: [:e | next := e stepAside: aCall]].
		next isNil ifFalse: [self start: next]]
]

{ #category : #serving }
RemoteConnection >> stepBack: aCall [
	"The wait is over. aCall goes on when the call it let in is."
	| waits |
	waits := false.
	[] ensure: [lock critical: [
		aCall waitsOn: nil.
		aCall export ifNotNil: [:e | waits := e stepBack: aCall]]].
	waits ifTrue: [aCall turn wait]
]

{ #category : #'the limit' }
RemoteConnection >> standing [
	"Inside the lock: which calls stand in which line, and behind what, as text."
	| list |
	list := OrderedCollection new.
	given keysAndValuesDo: [:n :call | call isNil ifFalse: [list addLast: 'call ' , call printString , ' waits for a promise of this side that nobody has settled']].
	exports do: [:e |
		((e active isNil ifTrue: [#()] ifFalse: [{e active}]) , e aside asArray) do: [:c | c waitsOn isNil ifFalse: [
			list addLast: c printString , ' has the line of ' , e object class name , ' and waits for the answer to call ' , c waitsOn id printString , ' #' , c waitsOn selector]].
		e waiting do: [:c | list addLast: c printString , ' waits for the line of ' , e object class name , ', behind ' , (e active ifNil: [e aside isEmpty ifTrue: [nil] ifFalse: [e aside last]]) printString]].
	^ list
]

{ #category : #'the limit' }
RemoteConnection >> sweep [
	"One turn of the connection's clock, a Process that is there while a call has no answer: whether it goes on."
	| late more tick |
	tick := (limit // 8 max: 1) min: 250.
	(Delay forMilliseconds: tick) wait.
	lock critical: [
		late := questions values asArray select: [:p | p isLateAfter: tick].
		late do: [:p | p failure: (TimedOut new after: p limit; messageText: (self whyLate: p); yourself)].
		late do: [:p |
			questions removeKey: p id.
			self put: {#cancel. p id}].
		done isEmpty ifFalse: [self put: {#finish. self takeDone}].
		sweeping := more := closed not and: [questions isEmpty not]].
	late do: [:p | p breakApartWith: p failure].
	^ more
]

{ #category : #'the limit' }
RemoteConnection >> waits [
	"For a person: which calls of this side stand in which line, and behind what."
	^ lock critical: [self standing asArray]
]

{ #category : #'the limit' }
RemoteConnection >> whyLate: aPromise [
	"Inside the lock: what this side knows of why the answer does not come. The other side's lines are its own."
	^ self standing inject: 'no answer to call ' , aPromise id printString , ' #' , aPromise selector , ' after ' , aPromise limit printString , ' ms' into: [:text :each | text , '; ' , each]
]

{ #category : #'instance creation' }
RemoteConnection class >> local ^<RemoteConnection> [
	"The loop that an eventual send to an object of this image takes, made when it is first needed, and again when it was closed."
	| c |
	c := local.
	(c isNil or: [c isClosed]) ifFalse: [^ c].
	^ Smalltalk registry: [
		(local isNil or: [local isClosed]) ifTrue: [local := self loop].
		local]
]

{ #category : #'instance creation' }
RemoteConnection class >> loop ^<RemoteConnection> [
	"A connection that is its own other side: what it sends arrives at itself."
	| c q |
	c := self basicNew setSide: 1 limit: 30 seconds; yourself.
	q := RemoteQueue for: c.
	c takesFrom: q putsInto: q.
	^ c
]

{ #category : #'instance creation' }
RemoteConnection class >> new [
	^ self error: 'RemoteConnection pair, or loop'
]

{ #category : #'instance creation' }
RemoteConnection class >> pair ^<Array[RemoteConnection]> [
	"Two sides in one image. An answer that has not come within 30 seconds is TimedOut."
	^ self pairWithLimit: 30 seconds
]

{ #category : #'instance creation' }
RemoteConnection class >> pairWithLimit: milliseconds <Integer> ^<Array[RemoteConnection]> [
	| a b ab ba |
	a := self basicNew setSide: 1 limit: milliseconds; yourself.
	b := self basicNew setSide: -1 limit: milliseconds; yourself.
	ab := RemoteQueue for: b.
	ba := RemoteQueue for: a.
	a takesFrom: ba putsInto: ab.
	b takesFrom: ab putsInto: ba.
	^ {a. b}
]

{ #category : #rules }
RemoteConnection class >> isReference: x ^<Boolean> [
	"Whether x passes by reference."
	(x isBlock or: [(x isKindOf: Remote) or: [x isKindOf: Promise]]) ifTrue: [^ true].
	^ (x class respondsTo: #passesByReference) and: [x class passesByReference]
]

{ #category : #rules }
RemoteConnection class >> markOf: aMethod [
	"nil, #line or #noLine: read from the method's pragmas once, and kept for the method, not for its name: one compiled again is another object. A place for a method is found by its hash and holds it weakly; two methods with one place read their marks more often, and nothing else."
	| i known mark |
	marks isNil ifTrue: [marks := Array new: 256].
	i := aMethod identityHash \\ 256 + 1.
	known := marks at: i.
	(known notNil and: [(known at: 1) == aMethod]) ifTrue: [^ known at: 2].
	mark := (aMethod hasPragma: #remote)
		ifTrue: [#line]
		ifFalse: [(aMethod pragmaAt: #remote:) ifNotNil: [:p | p arguments first == #noLine ifTrue: [#noLine] ifFalse: [#line]]].
	known := WeakArray new: 2.
	known at: 1 put: aMethod.
	known at: 2 put: mark.
	marks at: i put: known.
	^ mark
]

{ #category : #rules }
RemoteConnection class >> ruleOf: x [
	"The rule of x's line, asked where x is sent from: a method of its class, so never inside the lock."
	^ (x isKindOf: RemoteObject) ifTrue: [x lineRule] ifFalse: [nil]
]
