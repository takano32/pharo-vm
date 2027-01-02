"What a full collection costs: with nothing to remove from the class table, and with a class that died since the last one.
 The code zone is filled first, by compiling and by opening browsers. Times in microseconds."
| out time |
out := Stdio stdout.
#('Collections-Sequenceable') do: [ :each | (PackageOrganizer default packageNamed: each) definedClasses do: [ :class | class recompile ] ].
#(String Dictionary Integer) do: [ :each | ClyFullBrowserMorph openOnClass: (Smalltalk at: each). 3 timesRepeat: [ World doOneCycle ] ].
3 timesRepeat: [ Smalltalk garbageCollect ].
time := [ :name :before |
	out << 'us ' << name << ':'.
	1 to: 40 do: [ :i | | start |
		before value.
		start := Time microsecondClockValue.
		Smalltalk garbageCollect.
		out << ' ' << (Time microsecondClockValue - start) printString ].
	out lf; flush ].
time value: 'nothing-died' value: [ ].
time value: 'a-class-died' value: [ Object newAnonymousSubclass new ].
Smalltalk exit: 0
!
