"A heap that grows far beyond the image: <megabytes> of small arrays are kept, then read in no particular order and
 collected, then let go.  Argument: <megabytes>.  Times in milliseconds; 'mem' lines say what the process holds."
| out args megabytes time proc mem keep random sum count |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
megabytes := args last asInteger.
time := [ :name :block | | start | start := Time microsecondClockValue. block value.
	out nextPutAll: 'ms '; nextPutAll: name; nextPutAll: ' '; print: (Time microsecondClockValue - start) // 1000; lf; flush ].
proc := [ :name | | file text | file := (File named: name) readStream. text := String new writeStream.
	[ | piece | piece := file next: 65536. text nextPutAll: piece asString. piece size > 0 ] whileTrue. file close. text contents ].
mem := [ :when | ((proc value: '/proc/self/smaps_rollup') lines select: [ :l | #('Rss:' 'AnonHugePages:') anySatisfy: [ :k | l beginsWith: k ] ])
	do: [ :l | out nextPutAll: 'mem '; nextPutAll: when; nextPutAll: ' '; nextPutAll: (l copyUpTo: $:); nextPutAll: ' '; nextPutAll: (l substrings: ' ') second; lf ]. out flush ].
mem value: 'before'.
"an array of 14 slots is 120 bytes: 8738 of them a megabyte"
count := 8738.
keep := Array new: megabytes.
time value: 'fill' value: [ 1 to: megabytes do: [ :m | | row | row := Array new: count.
	1 to: count do: [ :i | row at: i put: (Array new: 14 withAll: i) ]. keep at: m put: row.
	(m \\ 4) = 0 ifTrue: [ out nextPutAll: 'held '; print: m; lf; flush ] ] ].
mem value: 'filled'.
time value: 'read' value: [ random := 12345. sum := 0.
	1 to: 3000000 do: [ :i | random := random * 1103515245 + 12345 bitAnd: 16r7FFFFFFF.
		sum := sum + (((keep at: random \\ megabytes + 1) at: random // 1024 \\ count + 1) at: 7) ] ].
time value: 'collect' value: [ 3 timesRepeat: [ Smalltalk garbageCollect ] ].
mem value: 'collected'.
keep := nil.
time value: 'let-go' value: [ 2 timesRepeat: [ Smalltalk garbageCollect ] ].
mem value: 'let-go'.
(Delay forSeconds: 2) wait.
mem value: 'rested'.
