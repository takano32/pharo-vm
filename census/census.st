"One of the tasks of nine.st and more.st for stepcensus: the task is warmed up for <milliseconds>, the map of the
 JIT's code zone is written, the line CENSUS-START is printed, and then the task runs until the process is killed.
 Arguments: <task> <milliseconds> <file for the map>."
| out args task budget mapFile literals bytes counters blocks block times before after started constituents proc text other big numbers dictionary keys |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
proc := (1 to: args size) detect: [ :i | (args at: i) endsWith: 'census.st' ].
task := args at: proc + 1.
budget := (args at: proc + 2) asInteger.
mapFile := args size > (proc + 2) ifTrue: [ args at: proc + 3 ] ifFalse: [ nil ].
literals := String streamContents: [ :s | 1 to: 300 do: [ :i | s nextPutAll: 't := #lit'; print: i; nextPutAll: '. ' ] ].
Object compile: 'lpCogCodeConstituents
	<primitive: 253>
	^ nil'.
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
bytes := ByteArray new: 4194304.
blocks := Dictionary new.
"the tasks of more.st"
blocks at: 'hash' put: [ nil lpHash: text times: 100000 ].
blocks at: 'compare' put: [ nil lpCompare: text with: other times: 100000 ].
blocks at: 'multiply' put: [ nil lpMultiply: big times: 50000 ].
blocks at: 'copy' put: [ nil lpCopy: numbers times: 100000 ].
blocks at: 'divide' put: [ nil lpDivide: 300000 ].
blocks at: 'print' put: [ nil lpPrint: 30000 ].
blocks at: 'lookup' put: [ nil lpLookup: dictionary keys: keys times: 2000 ].
blocks at: 'none' put: nil.
blocks at: 'interpreted' put: [ nil lpInterpretedLoop: 400000 ].
blocks at: 'compiled' put: [ nil lpCompiledLoop: 2500000 ].
blocks at: 'sends' put: [ nil lpFib: 30 ].
blocks at: 'memory' put: [ nil lpMemoryLoop: bytes ].
blocks at: 'allocation' put: [ 1 to: 300000 do: [ :i | Array new: 8 ] ].
blocks at: 'integers' put: [ 10 timesRepeat: [ 2000 factorial ] ].
blocks at: 'collection' put: [ Smalltalk garbageCollect ].
blocks at: 'compiler' put: [ OrderedCollection recompile ].
blocks at: 'symbols' put: [ 1 to: 20000 do: [ :i | (i \\ 1000) printString asSymbol ] ].
block := blocks at: task.
started := Time microsecondClockValue.
times := 0.
[ times < 3 or: [ Time microsecondClockValue - started < (budget * 1000) ] ] whileTrue: [ block value. times := times + 1 ].
proc := [ :name | [ | file text |
	file := (File named: name) readStream.
	text := String new writeStream.
	[ | piece | piece := file next: 65536. text nextPutAll: piece asString. piece size > 0 ] whileTrue.
	file close.
	text contents ] on: Error do: [ :e | 'unreadable ', name, ' ', e messageText ] ].
constituents := nil lpCogCodeConstituents.
[ | map |
	map := (File named: mapFile) writeStream.
	map truncate.
	constituents ifNotNil: [
		1 to: constituents size - 1 by: 2 do: [ :i | | what name |
			what := constituents at: i.
			name := what isCompiledMethod
				ifTrue: [ what methodClass name , '>>' , what selector ]
				ifFalse: [ what isSymbol ifTrue: [ '#' , what ] ifFalse: [ what printString ] ].
			map nextPutAll: ('at ' , ((constituents at: i + 1) printStringRadix: 16) , ' ' , name , String lf) asByteArray ] ].
	(proc value: '/proc/self/maps') lines do: [ :l | map nextPutAll: ('map ' , l , String lf) asByteArray ].
	map close ] value.
constituents := nil.
out nextPutAll: 'warmed '; print: times; lf; nextPutAll: 'CENSUS-START'; lf; flush.
[ true ] whileTrue: [ block value ].
