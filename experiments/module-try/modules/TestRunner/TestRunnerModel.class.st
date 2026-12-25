"A class of the module TestRunner (experiments/module-try): tools/Models/TestRunnerModel.class.st as a class of the module. Two methods differ from the tool's: initialize listens to Client where client: did, and closed names Client. The target's TestCase classes, run one or all, the test.* events shown as they arrive, the counts, and a failing test run again without SUnit's handler for the debugger. Client, Dictionary and OrderedCollection are the module's imports; ToolModel is its own."
Class {
	#name : #TestRunnerModel,
	#superclass : #ToolModel,
	#instVars : [
		'classes',
		'selectedClass',
		'results',
		'running',
		'listener'
	]
}

{ #category : #accessing, #visibility : #public }
TestRunnerModel >> classes [
	^ classes ifNil: [#()]
]

{ #category : #accessing, #visibility : #public }
TestRunnerModel >> counts [
	"{passed. failed. errored}."
	| p f e |
	p := f := e := 0.
	self results do: [:r |
		r first = 'passed' ifTrue: [p := p + 1].
		r first = 'failed' ifTrue: [f := f + 1].
		r first = 'errored' ifTrue: [e := e + 1]].
	^ {p. f. e}
]

{ #category : #accessing, #visibility : #public }
TestRunnerModel >> isRunning [
	^ running == true
]

{ #category : #accessing, #visibility : #public }
TestRunnerModel >> results [
	"{status. test name. message} of each test of the last run, in order."
	^ results ifNil: [#()]
]

{ #category : #accessing, #visibility : #public }
TestRunnerModel >> selectedClass [
	^ selectedClass
]

{ #category : #closing, #visibility : #public }
TestRunnerModel >> closed [
	listener isNil ifFalse: [Client removeListener: listener]
]

{ #category : #initialization }
TestRunnerModel >> initialize [
	super initialize.
	listener := Client on: '*' do: [:e | self noteEvent: e]
]

{ #category : #running, #visibility : #public }
TestRunnerModel >> debug: anIndex [
	"Run a failing test again without SUnit's handler: its error stops it for the debugger (process.stopped)."
	| name i |
	(anIndex between: 1 and: self results size) ifFalse: [^ self].
	name := (results at: anIndex) at: 2.
	i := name indexOfSubstring: '>>'.
	i = 0 ifTrue: [^ self].
	self request: 'evaluate'
		args: {'source'. '(' , (name copyFrom: 1 to: i - 1) , ' selector: #' , (name copyFrom: i + 2 to: name byteSize) , ') runCase'}
		then: [:r | self status: name , ' passed this time']
]

{ #category : #running, #visibility : #public }
TestRunnerModel >> loadClasses [
	"Every concrete TestCase subclass of the target, by the class tree."
	self request: 'class.hierarchy' args: #() then: [:r | | sup out |
		sup := Dictionary new.
		r do: [:e | sup at: (e at: 'name') put: (e at: 'superclass')].
		out := OrderedCollection new.
		r do: [:e | | s |
			s := e at: 'superclass'.
			[s notNil and: [s ~= 'TestCase']] whileTrue: [s := sup at: s ifAbsent: [nil]].
			(s notNil and: [(e at: 'name') ~= 'TestCase']) ifTrue: [out add: (e at: 'name')]].
		classes := out asArray sort: [:a :b | a <= b].
		self changed: #classes]
]

{ #category : #running }
TestRunnerModel >> noteEvent: anEvent [
	| k |
	running == true ifFalse: [^ self].
	k := anEvent at: 'kind'.
	(k beginsWith: 'test.') ifFalse: [^ self].
	k = 'test.started' ifTrue: [^ self].
	results add: {k copyFrom: 6 to: k byteSize. anEvent at: 'test'. (anEvent at: 'message') ifNil: ['']}.
	self changed: #results
]

{ #category : #running, #visibility : #public }
TestRunnerModel >> run [
	"The selected class's tests, or all of them."
	self runFilter: (selectedClass ifNil: [nil] ifNotNil: [:c | c , '>>*'])
]

{ #category : #running }
TestRunnerModel >> runFilter: aFilterOrNil [
	results := OrderedCollection new.
	running := true.
	self status: 'running ' , (aFilterOrNil ifNil: ['every test']).
	self changed: #results.
	self request: 'test.run' args: {'filter'. aFilterOrNil} then: [:r | | c |
		running := false.
		c := self counts.
		self status: c first printString , ' passed, ' , (c at: 2) printString , ' failed, ' , (c at: 3) printString , ' errors'.
		self changed: #results]
]

{ #category : #running, #visibility : #public }
TestRunnerModel >> selectClass: aName [
	selectedClass := aName
]
