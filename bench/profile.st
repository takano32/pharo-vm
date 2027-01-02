"The VM samples the process that runs (primitiveProfileStart) while a method calls a primitive that may call back
 (the hash of a string) again and again.  Which primitive do the samples name?  It is the code that the primitive
 returns into which records this sample."
| out sem text samples total |
out := Stdio stdout.
Object compile: 'lpProfileSemaphore: aSemaphore
	<primitive: ''primitiveProfileSemaphore''>
	^ self primitiveFailed'.
Object compile: 'lpProfileStart: ticks
	<primitive: ''primitiveProfileStart''>
	^ self primitiveFailed'.
Object compile: 'lpProfilePrimitive
	<primitive: ''primitiveProfilePrimitive''>
	^ self primitiveFailed'.
Object compile: 'lpProfileMethod
	<primitive: ''primitiveProfileSample''>
	^ self primitiveFailed'.
sem := Semaphore new.
nil lpProfileSemaphore: sem.
Object compile: 'lpHashes: aString times: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + ((ByteString stringHash: aString initialHash: i) bitAnd: 255) ].
	^ sum'.
"Made again after the semaphore is there, so that the machine code of the method takes samples."
(ByteString class >> #stringHash:initialHash:) flushCache.
ByteString class compile: (ByteString class >> #stringHash:initialHash:) sourceCode.
text := String new: 4000 withAll: $a.
samples := Bag new.
total := 0.
1 to: 400 do: [ :k |
	nil lpProfileStart: 200000 + (k * 37).
	nil lpHashes: text times: 4000.
	nil lpProfileMethod ifNotNil: [
		total := total + 1.
		samples add: (nil lpProfilePrimitive ifNil: [ 'none' ] ifNotNil: [ :m | m printString ]) ] ].
nil lpProfileSemaphore: nil.
out nextPutAll: 'samples '; print: total; lf.
samples asSet do: [ :each | out nextPutAll: 'sample '; nextPutAll: each; nextPutAll: ' '; print: (samples occurrencesOf: each); lf ].
out flush.
