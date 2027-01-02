"Objects are changed by become: while scavenges and full collections go on, and everything is compared with a plain
 model of small integers.  An element is an Array {id. payload. link}. Arguments: <rounds> <seed>."
| out args rounds random next size old ids weak make check element big scavenges fulls table gone mourned |
out := Stdio stdout. args := Smalltalk commandLine arguments.
rounds := (args at: args size - 1) asInteger. random := args last asInteger.
next := [ :limit | random := random * 1103515245 + 12345 bitAnd: 16r7FFFFFFF. random // 64 \\ limit + 1 ].
scavenges := Smalltalk vm parameterAt: 9. fulls := Smalltalk vm parameterAt: 7.
size := 70000. "larger than what is ever allocated in new space"
old := Array new: size. ids := (1 to: size) asArray. weak := WeakArray new: size. table := WeakKeyDictionary new.
make := [ :id | Array with: id with: id printString with: nil ].
1 to: size do: [ :i | old at: i put: (make value: i). weak at: i put: (old at: i) ].
Smalltalk garbageCollect.
check := [ :r | 1 to: size do: [ :i | | e | e := old at: i.
	((e at: 1) = (ids at: i) and: [ (e at: 2) = (ids at: i) printString ]) ifFalse: [ out nextPutAll: 'BAD slot '; print: i; nextPutAll: ' round '; print: r; lf ].
	(weak at: i) == e ifFalse: [ out nextPutAll: 'BAD weak '; print: i; nextPutAll: ' round '; print: r; lf ].
	((e at: 3) isNil or: [ ((e at: 3) at: 1) isInteger ]) ifFalse: [ out nextPutAll: 'BAD link '; print: i; lf ] ] ].
gone := 0.
1 to: rounds do: [ :r |
	500 timesRepeat: [ | i j id from to |
		i := next value: size. id := r * 100000 + i.
		(next value: 6) caseOf: {
			[ 1 ] -> [ old at: i put: (make value: id). ids at: i put: id. weak at: i put: (old at: i) ].
			[ 2 ] -> [ "an old object becomes a forwarder to a young one"
				(old at: i) becomeForward: (make value: id). ids at: i put: id ].
			[ 3 ] -> [ "two-way, of different sizes, so that both become forwarders"
				to := Array new: 5. to at: 1 put: id; at: 2 put: id printString. (old at: i) become: to. ids at: i put: id. gone := gone + 1 ].
			[ 4 ] -> [ j := next value: size. i = j ifFalse: [ (old at: i) at: 3 put: (old at: j) ] ].
			[ 5 ] -> [ "a large young object in the place" big := Array new: 300. big at: 1 put: id; at: 2 put: id printString.
				(old at: i) becomeForward: big. ids at: i put: id ].
			[ 6 ] -> [ table at: (old at: i) put: i ] } ].
	(next value: 3) = 1 ifTrue: [ 1 to: 100000 do: [ :k | Array new: 8 ] ] ifFalse: [ Smalltalk garbageCollectMost ].
	r \\ 10 = 0 ifTrue: [ Smalltalk garbageCollect ].
	r \\ 5 = 0 ifTrue: [ check value: r ] ].
out nextPutAll: 'rounds '; print: rounds; nextPutAll: ' scavenges '; print: (Smalltalk vm parameterAt: 9) - scavenges; nextPutAll: ' full '; print: (Smalltalk vm parameterAt: 7) - fulls;
	nextPutAll: ' forwarded '; print: gone; nextPutAll: ' table '; print: table size; lf; flush.
