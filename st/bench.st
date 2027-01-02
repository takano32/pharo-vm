"CPU time of / and, as a control, of // on SmallIntegers, in milliseconds"
| loop |
loop := [ :op | | block |
	block := op = #/ ifTrue: [ [ :a :b | | r | 1 to: 100000000 do: [ :i | r := a / b ]. r ] ] ifFalse: [ [ :a :b | | r | 1 to: 100000000 do: [ :i | r := a // b ]. r ] ].
	block value: 84 value: 2. 
	(Time millisecondsToRun: [ block value: 84 value: 2 ]) ].
Stdio stdout nextPutAll: 'BENCH ', (loop value: #/) printString, ' ', (loop value: #//) printString; lf; flush.
