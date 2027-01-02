"One call of a primitive in a tight loop, in short repetitions, so that little else is in the time:
 mayCallBack is a primitive of a plugin (the hash of a string of one character, called directly), hash the same
 through String>>hash, numbered a primitive that cannot call back (the change does not touch it), sends no primitive.
 Every time is in microseconds for 10000 calls."
| out text time |
out := Stdio stdout.
Object compile: 'lpHash: aString times: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + (aString hash bitAnd: 255) ].
	^ sum'.
Object compile: 'lpDirect: aClass with: aString times: n
	1 to: n do: [ :i | aClass stringHash: aString initialHash: 5 ]'.
Object compile: 'lpSend: n
	1 to: n do: [ :i | self lpA ]'.
Object compile: 'lpA
	^ self lpB + 1'.
Object compile: 'lpB
	^ self lpC + 1'.
Object compile: 'lpC
	^ 3'.
text := String new: 1 withAll: $a.
time := [ :name :block | | times |
	block value.
	times := (1 to: 200) collect: [ :k | | start |
		start := Time microsecondClockValue.
		block value.
		Time microsecondClockValue - start ].
	out nextPutAll: 'us '; nextPutAll: name; nextPutAll: ':'.
	times do: [ :t | out nextPutAll: ' '; print: t ].
	out lf; flush ].
Object compile: 'lpNumbered: n
	1 to: n do: [ :i | i asFloat sin ]'.
time value: 'mayCallBack' value: [ nil lpDirect: ByteString with: text times: 10000 ].
time value: 'hash1' value: [ nil lpHash: text times: 10000 ].
time value: 'numbered' value: [ nil lpNumbered: 10000 ].
time value: 'sends' value: [ nil lpSend: 10000 ].
