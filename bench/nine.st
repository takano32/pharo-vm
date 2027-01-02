"The nine tasks the VM's speed is judged by, timed in microseconds in small repetitions. Every time is printed,
 so that the smallest (the undisturbed run), a low quantile and the median can all be read.
 Arguments: <reps> <percent of the work per repetition>.  At the end: how much of the process lies in huge pages."
| out literals args reps percent scaled time bytes proc |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
reps := (args at: args size - 1) asInteger.
percent := args last asInteger.
scaled := [ :n | n * percent // 100 max: 1 ].
literals := String streamContents: [ :s | 1 to: 300 do: [ :i | s nextPutAll: 't := #lit'; print: i; nextPutAll: '. ' ] ].
Object compile: 'lpInterpretedLoop: n
	| sum t |
	sum := 0.
	1 to: n do: [ :i | sum := sum + (i bitAnd: 255) ].
	n < 0 ifTrue: [ ', literals, ' ].
	^ sum'.
Object compile: 'lpCompiledLoop: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + (i bitAnd: 255) ].
	^ sum'.
Object compile: 'lpFib: n
	^ n < 2 ifTrue: [ 1 ] ifFalse: [ (self lpFib: n - 1) + (self lpFib: n - 2) + 1 ]'.
Object compile: 'lpMemoryLoop: bytes
	| sum |
	sum := 0.
	0 to: bytes size - 4 by: 4 do: [ :offset |
		sum := sum + (bytes uint32AtOffset: offset) bitAnd: 16rFFFFFFFF.
		bytes uint32AtOffset: offset put: sum ].
	^ sum'.
bytes := ByteArray new: 4194304.
time := [ :name :count :block | | times |
	block value.
	times := (1 to: count) collect: [ :k | | start |
		start := Time microsecondClockValue.
		block value.
		Time microsecondClockValue - start ].
	out nextPutAll: 'us '; nextPutAll: name; nextPutAll: ':'.
	times do: [ :t | out nextPutAll: ' '; print: t ].
	out lf; flush ].
time value: 'interpreted' value: reps value: [ nil lpInterpretedLoop: (scaled value: 400000) ].
time value: 'compiled' value: reps value: [ nil lpCompiledLoop: (scaled value: 2500000) ].
time value: 'sends' value: reps value: [ nil lpFib: (percent < 100 ifTrue: [ 20 ] ifFalse: [ 30 ]) ].
time value: 'memory' value: reps value: [ nil lpMemoryLoop: bytes ].
time value: 'allocation' value: reps value: [ 1 to: (scaled value: 300000) do: [ :i | Array new: 8 ] ].
time value: 'integers' value: reps value: [ (scaled value: 10) timesRepeat: [ 2000 factorial ] ].
time value: 'collection' value: (reps // 4 max: 3) value: [ Smalltalk garbageCollect ].
time value: 'compiler' value: (reps // 4 max: 3) value: [ OrderedCollection recompile ].
time value: 'symbols' value: reps value: [ 1 to: (scaled value: 20000) do: [ :i | (i \\ 1000) printString asSymbol ] ].
proc := [ :name | [ | file text |
	file := (File named: name) readStream.
	text := String new writeStream.
	[ | piece | piece := file next: 65536. text nextPutAll: piece asString. piece size > 0 ] whileTrue.
	file close.
	text contents ] on: Error do: [ :e | 'unreadable ', name, ' ', e messageText ] ].
((proc value: '/proc/self/smaps_rollup') lines select: [ :l | #('Rss:' 'AnonHugePages:' 'Anonymous:') anySatisfy: [ :k | l beginsWith: k ] ])
	do: [ :l | out nextPutAll: 'mem '; nextPutAll: (l substrings: ' ') second; nextPutAll: ' kB '; nextPutAll: (l copyUpTo: $:); lf ].
out nextPutAll: 'vm scavenges '; print: (Smalltalk vm parameterAt: 9); nextPutAll: ' scavenge-ms '; print: (Smalltalk vm parameterAt: 10);
	nextPutAll: ' full '; print: (Smalltalk vm parameterAt: 7); nextPutAll: ' full-ms '; print: (Smalltalk vm parameterAt: 8);
	nextPutAll: ' code-compactions '; print: (Smalltalk vm parameterAt: 62); lf; flush.
