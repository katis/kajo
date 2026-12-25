"A class of the module TestRunner (experiments/module-try): tools/Models/ToolModel.class.st as a class of the module, less its client: the module is handed one as Client and every class of it sees that name. What the tool shows and asks its target: the window showing it (nil when tested headless) and a status line."
Class {
	#name : #ToolModel,
	#superclass : #Object,
	#instVars : [
		'view',
		'status'
	]
}

{ #category : #accessing, #visibility : #public }
ToolModel >> status [
	^ status ifNil: ['']
]

{ #category : #accessing }
ToolModel >> status: aString [
	status := aString.
	self changed: #status
]

{ #category : #accessing, #visibility : #public }
ToolModel >> view: aToolWindow [
	view := aToolWindow
]

{ #category : #requests }
ToolModel >> request: aKind args: anArray then: aBlock [
	"Send a request through the client (anArray: its arguments as name, value pairs); its error goes to this tool's status line."
	^ Client request: aKind args: anArray then: aBlock else: [:e | self failed: e]
]

{ #category : #updating }
ToolModel >> changed: anAspect [
	view isNil ifFalse: [view update: anAspect]
]

{ #category : #updating }
ToolModel >> failed: aString [
	"A request's error: the status line."
	self status: aString
]
