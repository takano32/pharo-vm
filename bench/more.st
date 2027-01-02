"Small tasks that each lean on one thing: a primitive in a plugin (hash and comparison of strings, large
 integers), copying, division, printing a number, a dictionary with strings as keys.
 Timed like nine.st: <reps> <percent of the work per repetition>; every time is printed in microseconds."
| out args reps percent scaled time text other big numbers dictionary keys |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
reps := (args at: args size - 1) asInteger.
percent := args last asInteger.
scaled := [ :n | n * percent // 100 max: 1 ].
Object compile: 'lpHash: aString times: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + (aString hash bitAnd: 255) ].
	^ sum'.
Object compile: 'lpCompare: a with: b times: n
	| count |
	count := 0.
	1 to: n do: [ :i | a < b ifTrue: [ count := count + 1 ] ].
	^ count'.
Object compile: 'lpMultiply: big times: n
	| last |
	1 to: n do: [ :i | last := big * 3 ].
	^ last'.
Object compile: 'lpCopy: anArray times: n
	| last |
	1 to: n do: [ :i | last := anArray copy ].
	^ last'.
Object compile: 'lpDivide: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + (i \\ 7) + (i // 3) ].
	^ sum'.
Object compile: 'lpPrint: n
	| size |
	size := 0.
	1 to: n do: [ :i | size := size + i printString size ].
	^ size'.
Object compile: 'lpLookup: aDictionary keys: someKeys times: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | someKeys do: [ :key | sum := sum + (aDictionary at: key) ] ].
	^ sum'.
text := String new: 24 withAll: $a.
other := (String new: 24 withAll: $a) at: 24 put: $b; yourself.
big := 2 raisedTo: 100.
numbers := Array new: 8 withAll: 7.
keys := (1 to: 16) collect: [ :i | 'key number ' , i printString ].
dictionary := Dictionary new.
keys doWithIndex: [ :key :i | dictionary at: key copy put: i ].
time := [ :name :count :block | | times |
	block value.
	times := (1 to: count) collect: [ :k | | start |
		start := Time microsecondClockValue.
		block value.
		Time microsecondClockValue - start ].
	out nextPutAll: 'us '; nextPutAll: name; nextPutAll: ':'.
	times do: [ :t | out nextPutAll: ' '; print: t ].
	out lf; flush ].
time value: 'hash' value: reps value: [ nil lpHash: text times: (scaled value: 100000) ].
time value: 'compare' value: reps value: [ nil lpCompare: text with: other times: (scaled value: 100000) ].
time value: 'multiply' value: reps value: [ nil lpMultiply: big times: (scaled value: 50000) ].
time value: 'copy' value: reps value: [ nil lpCopy: numbers times: (scaled value: 100000) ].
time value: 'divide' value: reps value: [ nil lpDivide: (scaled value: 300000) ].
time value: 'print' value: reps value: [ nil lpPrint: (scaled value: 30000) ].
time value: 'lookup' value: reps value: [ nil lpLookup: dictionary keys: keys times: (scaled value: 4000) ].
"The image's SmallInteger>>printStringBase:nDigits: stores each digit with byteAt:put:, whose primitive wants an
 integer and fails for a Character: once a digit the VM goes to C and comes back with nothing done. The same two
 tasks once more with the digits stored by at:put:."
time value: 'symbols2' value: reps value: [ 1 to: (scaled value: 20000) do: [ :i | (i \\ 1000) printString asSymbol ] ].
SmallInteger compile: 'printStringBase: b nDigits: n
	| integer next result |
	result := String new: n.
	integer := self.
	n to: 1 by: -1 do: [:i |
		next := integer // b.
		result at: i put: (Character digitValue: (integer - (next * b))).
		integer := next].
	^result'.
time value: 'printfixed' value: reps value: [ nil lpPrint: (scaled value: 30000) ].
time value: 'symbolsfixed' value: reps value: [ 1 to: (scaled value: 20000) do: [ :i | (i \\ 1000) printString asSymbol ] ].
