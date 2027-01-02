"An image that is used lightly for a long time: every half a second it does a little of what an image does, and
 something of it stays for a while.  Argument: <seconds>.  The process is watched from outside."
| args until held turn |
args := Smalltalk commandLine arguments.
until := Time microsecondClockValue + (args last asInteger * 1000000).
held := OrderedCollection new.
turn := 0.
[ Time microsecondClockValue < until ] whileTrue: [
	turn := turn + 1.
	held addLast: ((1 to: 20000) collect: [ :i | (i * turn) printString ]).
	held size > 12 ifTrue: [ held removeFirst ].
	(turn \\ 10) = 0 ifTrue: [ OrderedCollection recompile. Dictionary recompile ].
	(turn \\ 120) = 0 ifTrue: [ Smalltalk garbageCollect ].
	"once every five minutes, a burst of 100 megabytes that goes away again"
	(turn \\ 600) = 300 ifTrue: [ | burst | burst := (1 to: 100) collect: [ :i | ByteArray new: 1000000 ]. burst := nil ].
	(Delay forMilliseconds: 500) wait ].
Stdio stdout nextPutAll: 'turns '; print: turn; lf; flush.
