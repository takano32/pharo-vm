| divide out |
divide := [ :a :b | [ a / b ] on: ZeroDivide do: [ #ZeroDivide ] ].
1 to: 1000 do: [ :i | divide value: i value: 1 ].
Stdio stdout nextPutAll: (divide value: 0 value: 0) printString; lf; flush.
