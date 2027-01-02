"The loop of nine-bench.st (sum := sum + (i bitAnd: 255), 2,500,000 passes a repetition), with the places of its
 machine code left to chance or chosen.

 Arguments: <mode> <fillers> <reps> <percent>.
   natural            nothing is steered; <fillers> small methods are compiled to machine code first, as shift.st does
   <loop>:<plus>      SmallInteger>>+ is thrown out of the code zone and compiled again where its address has the
                      remainder <plus> by 64, then the loop's method where its address has the remainder <loop>
 Lines: 'us compiled: <times>', 'where loop <address> plus <address>'.
 Then the same for a second loop (sum := sum + i), which is compiled to machine code only after the first has been timed:
 'us empty: <times>', 'where empty <address>'."
| out args mode shift reps percent scaled where addressOf free fillers fillerIndex nextFiller steer plusMethod poke hex times loopAt plusAt wanted |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
mode := args at: args size - 3.
shift := (args at: args size - 2) asInteger.
reps := (args at: args size - 1) asInteger.
percent := args last asInteger.
scaled := [ :n | n * percent // 100 max: 1 ].
Object compile: 'lpConstituents
	<primitive: 253>
	^ nil'.
Object compile: 'lpPoke: a with: b
	^ a + b'.
Object compile: 'lpCompiledLoop: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + (i bitAnd: 255) ].
	^ sum'.
Object compile: 'lpEmptyLoop: n
	| sum |
	sum := 0.
	1 to: n do: [ :i | sum := sum + i ].
	^ sum'.
fillers := (1 to: 700) collect: [ :k |
	Object compile: 'lpFiller' , k asString , ' | a | a := self. ' , (String streamContents: [ :s | k * 5 \\ 8 * 3 timesRepeat: [ s nextPutAll: ' a := a yourself.' ] ]) , ' ^ a'.
	('lpFiller' , k asString) asSymbol ].
fillerIndex := 0.
plusMethod := SmallInteger >> #+.
hex := [ :a | a ifNil: [ 'none' ] ifNotNil: [ a printStringRadix: 16 ] ].
where := [ nil lpConstituents ].
addressOf := [ :method | | c found |
	c := where value. found := nil.
	1 to: c size by: 2 do: [ :i | (c at: i) == method ifTrue: [ found := c at: i + 1 ] ].
	found ].
free := [ | c | c := where value. ((c at: c size - 2) + 7) // 8 * 8 ].
nextFiller := [ fillerIndex := fillerIndex + 1. 3 timesRepeat: [ nil perform: (fillers at: fillerIndex) ] ].
steer := [ :remainder | | tries |
	tries := 0.
	[ free value \\ 64 ~= remainder and: [ tries < 120 and: [ fillerIndex < fillers size ] ] ] whileTrue: [ nextFiller value. tries := tries + 1 ] ].
poke := [ 4 timesRepeat: [ nil lpPoke: 3 with: 4 ] ].
poke value.
mode = 'natural'
	ifTrue: [ shift timesRepeat: [ nextFiller value ] ]
	ifFalse: [ | tries |
		"twice over first, so that the blocks above are machine code themselves before anything is placed"
		steer value: 32. steer value: 40.
		wanted := (mode substrings: ':') collect: [ :each | each asInteger ].
		tries := 0.
		[ plusMethod voidCogVMState.
		  steer value: wanted second.
		  poke value.
		  plusAt := addressOf value: plusMethod.
		  tries := tries + 1.
		  (plusAt isNil or: [ plusAt \\ 64 ~= wanted second ]) and: [ tries < 6 ] ] whileTrue.
		tries := 0.
		[ steer value: wanted first.
		  3 timesRepeat: [ nil lpCompiledLoop: 50 ].
		  loopAt := addressOf value: Object >> #lpCompiledLoop:.
		  tries := tries + 1.
		  (loopAt isNil or: [ loopAt \\ 64 ~= wanted first ]) and: [ tries < 6 ] ] whileTrue: [ (Object >> #lpCompiledLoop:) voidCogVMState ] ].
nil lpCompiledLoop: (scaled value: 2500000).
times := (1 to: reps) collect: [ :k | | start |
	start := Time microsecondClockValue.
	nil lpCompiledLoop: (scaled value: 2500000).
	Time microsecondClockValue - start ].
out nextPutAll: 'us compiled:'.
times do: [ :t | out nextPutAll: ' '; print: t ].
out lf.
out nextPutAll: 'where loop '; nextPutAll: (hex value: (addressOf value: Object >> #lpCompiledLoop:)); nextPutAll: ' plus '; nextPutAll: (hex value: (addressOf value: plusMethod)); nextPutAll: ' fillers '; print: fillerIndex; lf; flush.
nil lpEmptyLoop: (scaled value: 3000000).
times := (1 to: reps) collect: [ :k | | start |
	start := Time microsecondClockValue.
	nil lpEmptyLoop: (scaled value: 3000000).
	Time microsecondClockValue - start ].
out nextPutAll: 'us empty:'.
times do: [ :t | out nextPutAll: ' '; print: t ].
out lf.
out nextPutAll: 'where empty '; nextPutAll: (hex value: (addressOf value: Object >> #lpEmptyLoop:)); lf; flush.
