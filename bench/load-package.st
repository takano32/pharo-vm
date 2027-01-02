"Load a project of seven packages with Metacello from a directory (the last argument): many methods, most of them new."
| out phase |
out := Stdio stdout.
phase := [ :name | out nextPutAll: 'PHASE ' , name , ' ' , Time microsecondClockValue printString.
	#(9 10 7 8) do: [ :index | out nextPutAll: ' ' , (Smalltalk vm parameterAt: index) printString ]. out lf; flush ].
phase value: 'load'.
[ Metacello new baseline: 'LLVM2Pharo'; repository: 'tonel://' , Smalltalk commandLine arguments last; load ]
	on: MetacelloNotification do: [ :n | n resume ].
phase value: 'end'.
