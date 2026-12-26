"A C type: Pointer[TimeVal] in a binding is a structure by pointer. An argument takes a TimeVal, whose fields C reads and may write (every one is written back after the call), or nil for NULL; C must not keep the pointer. A result answers a new TimeVal with the fields C's pointer led to, or nil for NULL; C's memory stays C's. See CStruct."
Class {
	#name : #Pointer,
	#superclass : #Object
}
