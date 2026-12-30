"Something that does not pass or may not be called. Signalled at the send, before anything has left, for an argument that does not pass and for a Remote that was released. What only the called side can know (no such method, no mark) breaks the promise, with a RemoteError that names this class."
Class {
	#name : #RemoteRefused,
	#superclass : #Error
}
