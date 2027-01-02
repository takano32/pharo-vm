"What garbage collections cost, in the states an image can be in.  Nothing is compiled into the image before the part
 'after-compile', so the parts before it see the image as it starts.
 'us' lines: the microseconds of every repetition.  'gc' lines: what the VM counted over them: scavenges and
 milliseconds in them, full collections and milliseconds in them, milliseconds of marking and of compacting.
 Arguments: <all, or one part> <repetitions> <megabytes of the grown heap>."
| out args part reps grow wanted allocate time keep random next all n old parameters refer grown |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
part := args at: args size - 2. reps := (args at: args size - 1) asInteger. grow := args last asInteger.
parameters := [ #(9 10 7 8 72 18) collect: [ :i | Smalltalk vm parameterAt: i ] ].
wanted := [ :names | part = 'all' or: [ names includes: part ] ].
time := [ :name :count :block | | times before |
	(wanted value: { name }) ifTrue: [
		block value.
		before := parameters value.
		times := (1 to: count) collect: [ :k | | start |
			start := Time microsecondClockValue. block value. Time microsecondClockValue - start ].
		before := parameters value - before.
		out nextPutAll: 'us '; nextPutAll: name; nextPutAll: ':'.
		times do: [ :t | out nextPutAll: ' '; print: t ]. out lf; nextPutAll: 'gc '; nextPutAll: name; nextPutAll: ':'.
		before do: [ :t | out nextPutAll: ' '; print: t ]. out lf; flush ] ].
"about ten scavenges a repetition; nothing survives"
allocate := [ 1 to: 2000000 do: [ :i | Array new: 8 ] ].
time value: 'light' value: reps value: allocate.
"a list of 20000 small objects is replaced all the time: they are copied at every scavenge"
time value: 'survivors' value: reps value: [
	keep := Array new: 20000.
	1 to: 500000 do: [ :i | keep at: i \\ 20000 + 1 put: (Array with: (Array new: 2) with: i with: nil) ]. keep := nil ].
"a large old array of references, in no particular order, to old objects, and to a young one in every 1000th or 2nd slot"
random := 12345. next := [ :limit | random := random * 1103515245 + 12345 bitAnd: 16r7FFFFFFF. random // 64 \\ limit + 1 ].
(wanted value: #('old-to-old' 'old-to-young')) ifTrue: [
	all := OrderedCollection new.
	Smalltalk allClassesAndTraits do: [ :c | c methodsDo: [ :m | all add: m ] ].
	all := all asArray. n := 200000. old := Array new: n.
	refer := [ :every | 1 to: n do: [ :i | old at: i put: (i \\ every = 0 ifTrue: [ Array with: i ] ifFalse: [ all at: (next value: all size) ]) ] ].
	refer value: 1000.
	time value: 'old-to-old' value: reps value: allocate.
	refer value: 2.
	time value: 'old-to-young' value: reps value: allocate.
	old := nil. all := nil ].
time value: 'full' value: reps value: [ Smalltalk garbageCollect ].
"the grown heap, reached from rows of 8738 small arrays (a megabyte each)"
(wanted value: #('full-grown')) ifTrue: [
	grown := (1 to: grow) collect: [ :m | | row | row := Array new: 8738.
		1 to: 8738 do: [ :i | row at: i put: (Array new: 14 withAll: i) ]. row ].
	time value: 'full-grown' value: (reps // 2 max: 3) value: [ Smalltalk garbageCollect ] ].
"400000 objects that refer to each other in no particular order"
(wanted value: #('full-graph')) ifTrue: [
	n := 400000. grown := Array new: n. 1 to: n do: [ :i | grown at: i put: (Array new: 6) ].
	1 to: n do: [ :i | | o | o := grown at: i. 1 to: 6 do: [ :k | o at: k put: (grown at: (next value: n)) ] ].
	time value: 'full-graph' value: (reps // 2 max: 3) value: [ Smalltalk garbageCollect ] ].
grown := nil.
(wanted value: #('after-compile' 'after-compile-and-full')) ifTrue: [
	Smalltalk garbageCollect.
	Object compile: 'gcProbe ^ 42'.
	time value: 'after-compile' value: reps value: allocate.
	Smalltalk garbageCollect.
	time value: 'after-compile-and-full' value: reps value: allocate ].
