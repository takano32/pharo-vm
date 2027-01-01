"The start of nine-bench.st, up to the loop whose launches fall into two groups, then the same loop called from
 other depths of the stack and a loop that calls nothing. The VM then waits until the file <ready> is gone.
 Arguments: <reps> <percent> <ready>. From nine-bench.st: the nine tasks the VM's speed is judged by, timed in microseconds in small repetitions. Every time is printed,
 so that the smallest (the undisturbed run), a low quantile and the median can all be read.
 Arguments: <reps> <percent of the work per repetition>."
| out literals args reps percent ready scaled time bytes |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
reps := (args at: args size - 2) asInteger.
percent := (args at: args size - 1) asInteger.
ready := args last.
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
Object compile: 'lpDeep: d times: n
	^ d = 0 ifTrue: [ self lpCompiledLoop: n ] ifFalse: [ self lpDeep: d - 1 times: n ]'.
3 timesRepeat: [ nil lpDeep: 20 times: 50 ].
0 to: 16 do: [ :d | time value: 'deep' , d printString value: 4 value: [ nil lpDeep: d times: (scaled value: 1000000) ] ].
Object compile: 'lpEmptyLoop: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + i ].
	^ sum'.
time value: 'empty' value: reps value: [ nil lpEmptyLoop: (scaled value: 3000000) ].
time value: 'again' value: reps value: [ nil lpCompiledLoop: (scaled value: 2500000) ].
ready asFileReference writeStreamDo: [ :str | str nextPutAll: 'ready' ].
[ ready asFileReference exists ] whileTrue: [ (Delay forMilliseconds: 50) wait ].
