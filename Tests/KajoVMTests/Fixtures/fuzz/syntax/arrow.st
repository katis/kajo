f: x with: y
	| t |
	t := x <- foo; <- at: 1 put: [:e | e <- + y]; bar.
	x <- profile <- name.
	x + y <- size.
	x foo: y <- bar baz: #(<- 1) with: #<-.
	[x <-1] <- whileTrue: [t := x <-- y].
	^ (x <- ifTrue: [^ 1] ifFalse: [2]) <- - 1
