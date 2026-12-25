Class {
	#name : #CostC,
	#superclass : #Object
}

{ #category : #accessing }
CostC class >> library [
	<library: '@LIB@'>
]

{ #category : #calls }
CostC class >> cost_s4i: a <Int64> b: b <Int64> c: c <Int64> d: d <Int64> ^<Int64> [
	<cfunction: 'cost_s4i'>
]

{ #category : #calls }
CostC class >> cost_s4m: a <Int64> b: b <Int32> c: c <Double> d: d <Double> ^<Int64> [
	<cfunction: 'cost_s4m'>
]

{ #category : #calls }
CostC class >> cost_s2: a <Int64> b: b <Int32> ^<Int64> [
	<cfunction: 'cost_s2'>
]

{ #category : #calls }
CostC class >> cost_p4i: s <InOutBytes> ^<Int64> [
	<cfunction: 'cost_p4i'>
]

{ #category : #calls }
CostC class >> cost_p2: s <InOutBytes> ^<Int64> [
	<cfunction: 'cost_p2'>
]

{ #category : #calls }
CostC class >> cost_p20: s <InOutBytes> ^<Int64> [
	<cfunction: 'cost_p20'>
]
