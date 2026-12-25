#!/bin/zsh
# Calling C from apps (docs/modules/ffi-apps.md): adds to a generated project
# the classes that call C and say what each call answered: a function of the
# process and one of a library named by its class, in the app's own classes,
# and one that does not exist, in a test class, which a Release app's table
# leaves out. The app prints them as one `c-probe` line when it opens.
# scripts/new-check.sh and scripts/foreign-device.sh read that line.
#
#   scripts/foreign-probe.sh <project dir>
set -euo pipefail
proj=${1:?<project dir>}
mkdir -p $proj/src/Tests
cat > $proj/src/CProbe.class.st <<'EOF'
"What the gates ask of a generated app that calls C."
Class { #name : #CProbe, #superclass : #Object }

{ #category : #calls }
CProbe class >> library [
	<library: ''>
]

{ #category : #calls }
CProbe class >> getpid ^<Int32> [
	<cfunction: 'getpid'>
]

{ #category : #asking }
CProbe class >> ask: aBlock [
	^ '[' , ([aBlock value printString] on: Error do: [:e | e class name , ': ' , e messageText]) , ']'
]

{ #category : #asking }
CProbe class >> report [
	Transcript show: 'c-probe whyNot=' , (self ask: [Foreign whyNot]) , ' getpid=' , (self ask: [self getpid])
		, ' crc32=' , (self ask: [CProbeZ crc32: 0 bytes: 'abc' length: 3]) , ' test=' , (self ask: [CProbeInTests missing]); cr
]
EOF
cat > $proj/src/CProbeZ.class.st <<'EOF'
"A binding of a library named by its class."
Class { #name : #CProbeZ, #superclass : #Object }

{ #category : #calls }
CProbeZ class >> library [
	<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>
]

{ #category : #calls }
CProbeZ class >> crc32: crc <UInt64> bytes: buf <ByteArray> length: n <UInt32> ^<UInt64> [
	<cfunction: 'crc32'>
	<length: #n of: #buf>
]
EOF
cat > $proj/src/Tests/CProbeInTests.class.st <<'EOF'
"A test class by its place: its binding is in no Release app's table."
Class { #name : #CProbeInTests, #superclass : #CProbe }

{ #category : #calls }
CProbeInTests class >> missing ^<Int32> [
	<cfunction: 'kajo_no_such_function'>
]
EOF
sed -i '' $'s/^\twindow show\\.$/\twindow show.\\\n\tCProbe report./' $proj/src/SampleApp.class.st
