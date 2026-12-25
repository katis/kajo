"The second module of experiments/module-try, TestRunner, made with a FakeDevClient and with the tools' real DevClient. A headless image has no transport, so the real client's session, replies and events are given to it as the lines a target sends (receiveLine:), and what it sends goes nowhere. Start the test with the sources directory experiments/module-try/modules."
Class {
	#name : #TestRunnerModuleTest,
	#superclass : #TestCase,
	#instVars : [
		'made'
	]
}

{ #category : #running }
TestRunnerModuleTest >> setUp [
	made := OrderedCollection new
]

{ #category : #running }
TestRunnerModuleTest >> tearDown [
	made do: [:each | each unload]
]

{ #category : #private }
TestRunnerModuleTest >> entry: aName superclass: aSuperName [
	^ JsonObject new at: 'name' put: aName; at: 'superclass' put: aSuperName; yourself
]

{ #category : #private }
TestRunnerModuleTest >> hierarchy [
	^ {self entry: 'TestCase' superclass: 'Object'.
		self entry: 'FooTest' superclass: 'TestCase'.
		self entry: 'BarTest' superclass: 'FooTest'.
		self entry: 'Foo' superclass: 'Object'}
]

{ #category : #private }
TestRunnerModuleTest >> makeWith: aClient [
	| handed |
	handed := Dictionary new.
	handed at: 'Client' put: aClient; at: 'Dictionary' put: Dictionary; at: 'OrderedCollection' put: OrderedCollection.
	^ made add: (TryModuleLoader make: self runnerSource with: handed)
]

{ #category : #private }
TestRunnerModuleTest >> runnerSource [
	^ TryModuleSource
		named: 'TestRunner'
		imports: #('Client' 'Dictionary' 'OrderedCollection')
		classTexts: (#('TestRunner/ToolModel.class.st' 'TestRunner/TestRunnerModel.class.st') collect: [:path |
			(Smalltalk primReadFile: path)
				ifNil: [self fail: 'cannot read ' , path , ': start the test with the sources directory experiments/module-try/modules']])
]

{ #category : #tests }
TestRunnerModuleTest >> testWithAFakeClient [
	"The steps and the checks of the tools' own TestRunnerModelTest."
	| c m |
	c := FakeDevClient new.
	c setFake: [:kind :args |
		kind = 'class.hierarchy' ifTrue: [self hierarchy] ifFalse: [
		kind = 'test.run' ifTrue: [
			c event: 'test.started' with: {'test'. 'FooTest>>testA'}.
			c event: 'test.passed' with: {'test'. 'FooTest>>testA'}.
			c event: 'test.failed' with: {'test'. 'FooTest>>testB'. 'message'. 'Assertion failed'}.
			c event: 'test.errored' with: {'test'. 'FooTest>>testC'. 'message'. 'boom'}.
			JsonObject new at: 'failuresAndErrors' put: 2; yourself] ifFalse: [nil]]].
	m := ((self makeWith: c) at: 'TestRunnerModel') new.
	m loadClasses.
	self assert: m classes equals: #('BarTest' 'FooTest').
	m selectClass: 'FooTest'.
	m run.
	self assert: (c sent last last at: 'filter') equals: 'FooTest>>*'.
	self assert: (m results collect: [:r | r first]) asArray equals: #('passed' 'failed' 'errored').
	self assert: m counts equals: #(1 1 1).
	self deny: m isRunning.
	self assert: (m status includesSubstring: '1 passed').
	m debug: 2.
	self assert: (c sent last last at: 'source') equals: '(FooTest selector: #testB) runCase'.
	c event: 'test.passed' with: {'test'. 'Other>>testX'}.
	self assert: m results size equals: 3
]

{ #category : #tests }
TestRunnerModuleTest >> testWithTheRealClient [
	| c m |
	c := DevClient new.
	c receiveLine: '{"v":1,"kind":"reply","conn":1,"id":"session","ok":true,"result":{"protocol":1,"client":"developer"}}'.
	self assert: c isOpen.
	m := ((self makeWith: c) at: 'TestRunnerModel') new.
	m loadClasses.
	self assert: c pendingCount equals: 1.
	c receiveLine: '{"v":1,"kind":"reply","conn":1,"id":1,"ok":true,"result":[{"name":"TestCase","superclass":"Object"},{"name":"FooTest","superclass":"TestCase"},{"name":"Foo","superclass":"Object"}]}'.
	self assert: m classes equals: #('FooTest').
	m run.
	self assert: m isRunning.
	c receiveLine: '{"v":1,"kind":"test.passed","test":"FooTest>>testA"}'.
	c receiveLine: '{"v":1,"kind":"reply","conn":1,"id":2,"ok":true,"result":{"failuresAndErrors":0}}'.
	self deny: m isRunning.
	self assert: m counts equals: #(1 0 0).
	self assert: c pendingCount equals: 0.
	m closed.
	m run.
	c receiveLine: '{"v":1,"kind":"test.passed","test":"FooTest>>testA"}'.
	self assert: m results size equals: 0
]
